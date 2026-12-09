use crate::{
    config::{instance_digest, validate, Config},
    modrinth::resolve,
    pack::{generate, temporary_path},
    settings, Result,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashSet},
    fs,
    path::Path,
    process::Command,
};

#[derive(Default, Deserialize, Serialize)]
struct State {
    instances: BTreeMap<String, Applied>,
}

#[derive(Deserialize, Serialize)]
struct Applied {
    id: String,
    digest: String,
}

pub(crate) fn run(config: &Config, state_dir: &Path, cli: &str, curl: &str) -> Result<()> {
    let state_path = state_dir.join("state.json");
    let mut state: State = if state_path.exists() {
        serde_json::from_slice(&fs::read(&state_path)?)?
    } else {
        State::default()
    };
    let mut names = HashSet::new();
    for (key, instance) in &config.instances {
        if !names.insert(&instance.name) {
            return Err(format!("duplicate launcher name: {}", instance.name).into());
        }
        validate(instance).map_err(|error| format!("{key}: {error}"))?;
    }
    let cache = state_dir.join("packs");
    let mut failures = Vec::new();
    for (key, instance) in &config.instances {
        if let Err(error) =
            reconcile_instance(key, instance, &mut state, &state_path, &cache, cli, curl)
        {
            eprintln!("nixrinth: {key}: {error}");
            failures.push(format!("{key}: {error}"));
        }
    }
    if let Err(error) = settings::reconcile(&config.settings, cli) {
        eprintln!("nixrinth: settings: {error}");
        failures.push(format!("settings: {error}"));
    }
    if failures.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "{} operation(s) failed: {}",
            failures.len(),
            failures.join("; ")
        )
        .into())
    }
}

fn reconcile_instance(
    key: &str,
    instance: &crate::config::Instance,
    state: &mut State,
    state_path: &Path,
    cache: &Path,
    cli: &str,
    curl: &str,
) -> Result<()> {
    let digest = instance_digest(instance)?;
    if state
        .instances
        .get(key)
        .is_some_and(|applied| applied.digest == digest)
    {
        return Ok(());
    }
    fs::create_dir_all(cache)?;
    let key_hash = format!("{:x}", Sha256::digest(key.as_bytes()));
    let file = cache.join(format!("{key_hash}-{digest}.mrpack"));
    if !file.is_file() {
        println!("Resolving mods for {key}");
        generate(instance, &resolve(instance, curl)?, &file, &digest)?;
    }
    let response = if let Some(previous) = state.instances.get(key) {
        let listing = cli_call(cli, &["instances", "list"])?;
        if !listing
            .as_array()
            .ok_or("invalid CLI instance listing")?
            .iter()
            .any(|entry| entry["id"] == previous.id)
        {
            return Err(format!("managed instance {} is missing", previous.id).into());
        }
        println!("Updating instance {key}");
        cli_call(
            cli,
            &[
                "instances",
                "update",
                &previous.id,
                "--pack",
                &file.to_string_lossy(),
            ],
        )?
    } else {
        let listing = cli_call(cli, &["instances", "list"])?;
        if listing
            .as_array()
            .ok_or("invalid CLI instance listing")?
            .iter()
            .any(|entry| entry["name"] == instance.name)
        {
            return Err(format!(
                "instance named {:?} exists; refusing to adopt or duplicate it",
                instance.name
            )
            .into());
        }
        println!("Creating instance {key}");
        cli_call(
            cli,
            &[
                "instances",
                "create",
                "--pack",
                &file.to_string_lossy(),
                "--name",
                &instance.name,
            ],
        )?
    };
    let id = response["instanceId"]
        .as_str()
        .ok_or("CLI did not return an instanceId")?;
    state.instances.insert(
        key.to_owned(),
        Applied {
            id: id.into(),
            digest,
        },
    );
    write_state(state_path, state)
}

pub(crate) fn cli_call(cli: &str, args: &[&str]) -> Result<Value> {
    let command = std::iter::once(cli)
        .chain(args.iter().copied())
        .collect::<Vec<_>>()
        .join(" ");
    let output = Command::new(cli)
        .args(args)
        .env("RUST_LOG", "error")
        .output()
        .map_err(|error| format!("failed to run {command}: {error}"))?;
    let response = parse_envelope(&output.stdout).or_else(|| parse_envelope(&output.stderr));
    if !output.status.success() {
        let detail = response
            .as_ref()
            .and_then(|response| response["error"]["message"].as_str())
            .map(str::to_owned)
            .unwrap_or_else(|| command_detail(&output));
        return Err(format!("{command}: {detail}").into());
    }
    let response = response.ok_or_else(|| {
        format!(
            "{command}: no JSON response (stdout: {})",
            summarize(&output.stdout)
        )
    })?;
    if response["schemaVersion"] != 1 {
        return Err(format!("{command}: unsupported modrinth-cli schema version").into());
    }
    Ok(response["data"].clone())
}

fn parse_envelope(bytes: &[u8]) -> Option<Value> {
    String::from_utf8_lossy(bytes)
        .lines()
        .rev()
        .find_map(|line| {
            let value: Value = serde_json::from_str(line.trim()).ok()?;
            (value["schemaVersion"] == 1).then_some(value)
        })
}

fn command_detail(output: &std::process::Output) -> String {
    let stderr = summarize(&output.stderr);
    if stderr != "no output" {
        return stderr;
    }
    let stdout = summarize(&output.stdout);
    if stdout != "no output" {
        return stdout;
    }
    format!("exited with {}", output.status)
}

fn summarize(bytes: &[u8]) -> String {
    let text = String::from_utf8_lossy(bytes);
    let text = text.trim();
    if text.is_empty() {
        "no output".into()
    } else {
        text.chars().take(500).collect()
    }
}

fn write_state(path: &Path, state: &State) -> Result<()> {
    let tmp = temporary_path(path)?;
    fs::write(&tmp, serde_json::to_vec_pretty(state)?)?;
    fs::rename(tmp, path)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::{Instance, ModChoice};
    use std::{
        os::unix::fs::symlink,
        time::{SystemTime, UNIX_EPOCH},
    };

    #[test]
    fn creates_once_and_preserves_state_after_failed_update() -> Result<()> {
        let dir = std::env::temp_dir().join(format!(
            "nixrinth-reconcile-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&dir)?;
        let curl = dir.join("curl");
        let cli = dir.join("cli");
        let fixtures = Path::new(env!("CARGO_MANIFEST_DIR")).join("src/test-fixtures");
        symlink(fixtures.join("reconcile-curl.sh"), &curl)?;
        symlink(fixtures.join("cli.sh"), &cli)?;
        let mut config = Config {
            settings: BTreeMap::new(),
            instances: BTreeMap::from([(
                "fabric".into(),
                Instance {
                    name: "Fabric Nix".into(),
                    icon: None,
                    game_version: "26.3".into(),
                    loader: "fabric".into(),
                    loader_version: Some("0.20.1".into()),
                    mods: BTreeMap::from([(
                        "sodium".into(),
                        ModChoice {
                            project: "sodium".into(),
                            version: None,
                            version_id: None,
                        },
                    )]),
                    shaderpacks: BTreeMap::new(),
                    resourcepacks: BTreeMap::new(),
                    files: BTreeMap::new(),
                },
            )]),
        };
        let cli = cli.to_str().ok_or("non-UTF8 test path")?;
        let curl = curl.to_str().ok_or("non-UTF8 test path")?;
        fs::write(dir.join("noise"), "")?;
        run(&config, &dir, cli, curl)?;
        let initial: State = serde_json::from_slice(&fs::read(dir.join("state.json"))?)?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 2);
        config.instances.get_mut("fabric").unwrap().name = "Renamed".into();
        fs::write(dir.join("fail"), "")?;
        assert!(run(&config, &dir, cli, curl).is_err());
        let after: State = serde_json::from_slice(&fs::read(dir.join("state.json"))?)?;
        assert_eq!(
            after.instances["fabric"].digest,
            initial.instances["fabric"].digest
        );
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn applies_other_instances_after_one_fails() -> Result<()> {
        let dir = std::env::temp_dir().join(format!(
            "nixrinth-reconcile-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&dir)?;
        let curl = dir.join("curl");
        let cli = dir.join("cli");
        let fixtures = Path::new(env!("CARGO_MANIFEST_DIR")).join("src/test-fixtures");
        symlink(fixtures.join("reconcile-curl.sh"), &curl)?;
        symlink(fixtures.join("cli.sh"), &cli)?;
        let instance = |name: &str| Instance {
            name: name.into(),
            icon: None,
            game_version: "26.3".into(),
            loader: "fabric".into(),
            loader_version: Some("0.20.1".into()),
            mods: BTreeMap::from([(
                "sodium".into(),
                ModChoice {
                    project: "sodium".into(),
                    version: None,
                    version_id: None,
                },
            )]),
            shaderpacks: BTreeMap::new(),
            resourcepacks: BTreeMap::new(),
            files: BTreeMap::new(),
        };
        let config = Config {
            settings: BTreeMap::new(),
            instances: BTreeMap::from([
                ("first".into(), instance("First")),
                ("second".into(), instance("Second")),
            ]),
        };
        fs::write(dir.join("fail"), "Second")?;
        let cli = cli.to_str().ok_or("non-UTF8 test path")?;
        let curl = curl.to_str().ok_or("non-UTF8 test path")?;
        assert!(run(&config, &dir, cli, curl).is_err());
        let after: State = serde_json::from_slice(&fs::read(dir.join("state.json"))?)?;
        assert!(after.instances.contains_key("first"));
        assert!(!after.instances.contains_key("second"));
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
