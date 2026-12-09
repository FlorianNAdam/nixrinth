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
    for (key, instance) in &config.instances {
        let digest = instance_digest(instance)?;
        if state
            .instances
            .get(key)
            .is_some_and(|applied| applied.digest == digest)
        {
            continue;
        }
        fs::create_dir_all(&cache)?;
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
                return Err(format!("{key}: managed instance {} is missing", previous.id).into());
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
                    "{key}: instance named {:?} exists; refusing to adopt or duplicate it",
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
            key.clone(),
            Applied {
                id: id.into(),
                digest,
            },
        );
        write_state(&state_path, &state)?;
    }
    settings::reconcile(&config.settings, cli)
}

pub(crate) fn cli_call(cli: &str, args: &[&str]) -> Result<Value> {
    let output = Command::new(cli).args(args).output()?;
    if !output.status.success() {
        return Err(format!("modrinth-cli: {}", String::from_utf8_lossy(&output.stderr)).into());
    }
    let response: Value = serde_json::from_slice(&output.stdout)?;
    if response["schemaVersion"] != 1 {
        return Err("unsupported modrinth-cli schema version".into());
    }
    Ok(response["data"].clone())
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
        os::unix::fs::PermissionsExt,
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
        fs::write(
            &curl,
            r##"#!/bin/sh
case "$*" in
  *project/sodium/version*) printf '%s' '[{"id":"v1","version_number":"1"}]' ;;
  *version/v1*) printf '%s' '{"project_id":"AANobbMI","files":[{"filename":"sodium.jar","url":"https://example.test/sodium.jar","hashes":{"sha512":"abc","sha1":"def"},"size":3,"primary":true}],"dependencies":[]}' ;;
  *) exit 1 ;;
esac
"##,
        )?;
        let cli = dir.join("cli");
        fs::write(
            &cli,
            format!(
                r#"#!/bin/sh
printf '%s\n' "$*" >> '{log}'
if [ "$2" = list ]; then
  if [ -f '{state}' ]; then
    printf '%s\n' '{{"schemaVersion":1,"data":[{{"id":"id-1","name":"Fabric Nix"}}]}}'
  else
    printf '%s\n' '{{"schemaVersion":1,"data":[]}}'
  fi
elif [ "$2" = update ] && [ -f '{fail}' ]; then
  exit 1
else
  printf '%s\n' '{{"schemaVersion":1,"data":{{"instanceId":"id-1"}}}}'
fi
"#,
                log = dir.join("calls").display(),
                state = dir.join("state.json").display(),
                fail = dir.join("fail").display()
            ),
        )?;
        for script in [&curl, &cli] {
            fs::set_permissions(script, fs::Permissions::from_mode(0o755))?;
        }
        let mut config = Config {
            settings: BTreeMap::new(),
            instances: BTreeMap::from([(
                "fabric".into(),
                Instance {
                    name: "Fabric Nix".into(),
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
                    files: BTreeMap::new(),
                },
            )]),
        };
        let cli = cli.to_str().ok_or("non-UTF8 test path")?;
        let curl = curl.to_str().ok_or("non-UTF8 test path")?;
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
}
