use crate::{
    config::{instance_digest, validate, Config, Instance},
    hex_digest,
    modrinth::resolve,
    pack::{generate, temporary_path},
    settings, Result,
};
use anyhow::{anyhow, Context};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashSet},
    fmt, fs,
    path::{Path, PathBuf},
    process::Command,
};

const MARKER: &str = ".nixrinth.json";
const MARKER_SCHEMA: u32 = 1;

#[derive(Clone, Deserialize, Serialize)]
struct Marker {
    #[serde(rename = "schemaVersion")]
    schema_version: u32,
    key: String,
    digest: String,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    symlinks: BTreeMap<String, PathBuf>,
}

#[derive(Clone, Deserialize)]
struct Listing {
    id: String,
    name: String,
    path: Option<PathBuf>,
}

#[derive(Debug)]
struct CliError {
    command: String,
    detail: String,
    code: Option<String>,
}

impl fmt::Display for CliError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(formatter, "{}: {}", self.command, self.detail)
    }
}

impl std::error::Error for CliError {}

fn launcher_running(error: &anyhow::Error) -> bool {
    error
        .downcast_ref::<CliError>()
        .is_some_and(|error| error.code.as_deref() == Some("launcher_running"))
}

fn skip_if_launcher_running(error: &anyhow::Error) -> bool {
    if launcher_running(error) {
        println!("Modrinth App is running; skipping reconcile");
        return true;
    }
    false
}

pub(crate) fn run(config: &Config, state_dir: &Path, cli: &str, curl: &str) -> Result<()> {
    let mut names = HashSet::new();
    for (key, instance) in &config.instances {
        if !names.insert(&instance.name) {
            return Err(anyhow!("duplicate launcher name: {}", instance.name));
        }
        validate(instance).map_err(|error| anyhow!("{key}: {error}"))?;
    }
    let listing = match read_listing(cli) {
        Ok(listing) => listing,
        Err(error) if skip_if_launcher_running(&error) => return Ok(()),
        Err(error) => {
            eprintln!("nixrinth: failed to list instances; skipping reconcile: {error}");
            return Ok(());
        }
    };
    let markers = read_markers(&listing);
    let mut marked: BTreeMap<String, Vec<(&Listing, &Marker)>> = BTreeMap::new();
    for (entry, marker) in &markers {
        marked
            .entry(marker.key.clone())
            .or_default()
            .push((entry, marker));
    }
    for (key, found) in &marked {
        if found.len() > 1 {
            return Err(anyhow!(
                "multiple instances are marked as nixrinth instance {key}"
            ));
        }
    }
    let mut failures = Vec::new();
    let mut deleted = HashSet::new();
    for (entry, marker) in &markers {
        if config.instances.contains_key(&marker.key) {
            continue;
        }
        if !marker.symlinks.is_empty() {
            let result = (|| -> Result<()> {
                let path = entry
                    .path
                    .as_ref()
                    .context("CLI did not return an instance path")?;
                let mut marker = marker.clone();
                let result =
                    crate::symlinks::reconcile(path, &BTreeMap::new(), &mut marker.symlinks);
                save_marker(path, &marker)?;
                result
            })();
            if let Err(error) = result {
                eprintln!("nixrinth: {}: {error}", marker.key);
                failures.push(format!("{}: {error}", marker.key));
                continue;
            }
        }
        if config.prune {
            println!("Deleting stale instance {} ({})", marker.key, entry.id);
            match cli_call(cli, &["instances", "delete", &entry.id]) {
                Ok(_) => {
                    deleted.insert(entry.id.clone());
                }
                Err(error) => {
                    if skip_if_launcher_running(&error) {
                        return Ok(());
                    }
                    eprintln!("nixrinth: {}: {error}", marker.key);
                    failures.push(format!("{}: {error}", marker.key));
                }
            }
        } else {
            eprintln!(
                "nixrinth: {}: instance {} is no longer declared; set prune = true to delete it",
                marker.key, entry.id
            );
        }
    }
    let cache = state_dir.join("packs");
    for (key, instance) in &config.instances {
        let existing = marked
            .get(key)
            .and_then(|found| found.first())
            .map(|(entry, marker)| (*entry, *marker));
        let collision = if existing.is_none() {
            listing
                .iter()
                .find(|entry| entry.name == instance.name && !deleted.contains(&entry.id))
        } else {
            None
        };
        let result = if let Some(collision) = collision {
            let managed_as = markers
                .iter()
                .find(|(entry, _)| entry.id == collision.id)
                .map(|(_, marker)| format!(" (managed as {})", marker.key))
                .unwrap_or_default();
            Err(anyhow!(
                "instance named {:?} exists{managed_as} but is not managed by this declaration; refusing to adopt or duplicate it",
                instance.name
            ))
        } else {
            reconcile_instance(key, instance, existing, &cache, cli, curl)
        };
        if let Err(error) = result {
            if skip_if_launcher_running(&error) {
                return Ok(());
            }
            eprintln!("nixrinth: {key}: {error}");
            failures.push(format!("{key}: {error}"));
        }
    }
    if let Err(error) = settings::reconcile(&config.settings, cli) {
        if skip_if_launcher_running(&error) {
            return Ok(());
        }
        eprintln!("nixrinth: settings: {error}");
        failures.push(format!("settings: {error}"));
    }
    if !failures.is_empty() {
        eprintln!(
            "nixrinth: {} operation(s) failed: {}",
            failures.len(),
            failures.join("; ")
        );
    }
    Ok(())
}

fn set_instance_name(cli: &str, id: &str, name: &str) -> Result<()> {
    cli_call(cli, &["instances", "edit", id, "--name", name])?;
    Ok(())
}

fn reconcile_instance(
    key: &str,
    instance: &Instance,
    existing: Option<(&Listing, &Marker)>,
    cache: &Path,
    cli: &str,
    curl: &str,
) -> Result<()> {
    if let (Some(expected), Some((entry, _))) = (&instance.path, existing) {
        let actual = entry
            .path
            .as_ref()
            .context("CLI did not return an instance path")?;
        let expected = fs::canonicalize(expected).unwrap_or_else(|_| expected.clone());
        if fs::canonicalize(actual)? != expected {
            return Err(anyhow!(
                "instance {key} is at {}, expected {}; changing an existing instance directory is not supported",
                actual.display(), expected.display()
            ));
        }
    }
    let digest = instance_digest(instance)?;
    let path = if existing.is_some_and(|(_, marker)| marker.digest == digest) {
        if let Some((entry, _)) = existing {
            if entry.name != instance.name {
                set_instance_name(cli, &entry.id, &instance.name)?;
            }
        }
        existing.and_then(|(entry, _)| entry.path.clone())
    } else {
        fs::create_dir_all(cache)?;
        let key_hash = hex_digest(Sha256::digest(key.as_bytes()));
        let file = cache.join(format!("{key_hash}-{digest}.mrpack"));
        if !file.is_file() {
            println!("Resolving mods for {key}");
            generate(instance, &resolve(instance, curl)?, &file, &digest)?;
        }
        let response = if let Some((entry, _)) = existing {
            println!("Updating instance {key}");
            cli_call(
                cli,
                &[
                    "instances",
                    "update",
                    &entry.id,
                    "--pack",
                    &file.to_string_lossy(),
                ],
            )?
        } else {
            println!("Creating instance {key}");
            let mut args = vec![
                "instances",
                "create",
                "--pack",
                file.to_str().context("non-UTF8 pack path")?,
                "--name",
                &instance.name,
            ];
            if let Some(path) = &instance.path {
                args.extend([
                    "--path",
                    path.file_name()
                        .and_then(|name| name.to_str())
                        .context("invalid instance path")?,
                ]);
            }
            cli_call(cli, &args)?
        };
        let id = response["instanceId"]
            .as_str()
            .context("CLI did not return an instanceId")?;
        let path = response["path"]
            .as_str()
            .map(PathBuf::from)
            .or_else(|| existing.and_then(|(entry, _)| entry.path.clone()))
            .context("CLI did not return an instance path")?;
        if let Some(expected) = &instance.path {
            if fs::canonicalize(&path)? != fs::canonicalize(expected)? {
                return Err(anyhow!(
                    "CLI returned unexpected instance path: {}",
                    path.display()
                ));
            }
        }
        // A pack install renames the instance after the pack title, so reapply
        // the declared name after every update.
        if existing.is_some() {
            set_instance_name(cli, id, &instance.name)?;
        }
        save_marker(
            &path,
            &Marker {
                schema_version: MARKER_SCHEMA,
                key: key.into(),
                digest: digest.clone(),
                symlinks: existing
                    .map(|(_, marker)| marker.symlinks.clone())
                    .unwrap_or_default(),
            },
        )?;
        Some(path)
    };
    if instance.options.is_empty()
        && instance.config.is_empty()
        && instance.symlinks.is_empty()
        && !existing.is_some_and(|(_, marker)| !marker.symlinks.is_empty())
    {
        return Ok(());
    }
    let path = path.context("CLI did not return an instance path")?;
    let mut failures = Vec::new();
    let mut marker: Marker = serde_json::from_slice(&fs::read(path.join(MARKER))?)?;
    if let Err(error) = crate::symlinks::reconcile(&path, &instance.symlinks, &mut marker.symlinks)
    {
        failures.push(error.to_string());
    }
    save_marker(&path, &marker)?;
    if let Err(error) = crate::options::patch(&path, &instance.options) {
        failures.push(format!("options.txt: {error}"));
    }
    if let Err(error) = crate::config_files::patch(&path, &instance.config) {
        failures.push(error.to_string());
    }
    if failures.is_empty() {
        Ok(())
    } else {
        Err(anyhow!("{}", failures.join("; ")))
    }
}

fn read_listing(cli: &str) -> Result<Vec<Listing>> {
    let listing = cli_call(cli, &["instances", "list"])?;
    serde_json::from_value(listing)
        .map_err(|error| anyhow!("invalid CLI instance listing: {error}"))
}

fn read_markers(listing: &[Listing]) -> Vec<(&Listing, Marker)> {
    listing
        .iter()
        .filter_map(|entry| read_marker(entry).map(|marker| (entry, marker)))
        .collect()
}

fn read_marker(entry: &Listing) -> Option<Marker> {
    let marker: Marker =
        serde_json::from_slice(&fs::read(entry.path.as_ref()?.join(MARKER)).ok()?).ok()?;
    (marker.schema_version == MARKER_SCHEMA && !marker.key.is_empty()).then_some(marker)
}

#[cfg(test)]
fn write_marker(path: &Path, key: &str, digest: &str) -> Result<()> {
    let symlinks = match fs::read(path.join(MARKER)) {
        Ok(bytes) => serde_json::from_slice::<Marker>(&bytes)?.symlinks,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => BTreeMap::new(),
        Err(error) => return Err(error.into()),
    };
    save_marker(
        path,
        &Marker {
            schema_version: MARKER_SCHEMA,
            key: key.into(),
            digest: digest.into(),
            symlinks,
        },
    )
}

fn save_marker(path: &Path, value: &Marker) -> Result<()> {
    let bytes = serde_json::to_vec(value)?;
    let marker = path.join(MARKER);
    if fs::read(&marker).ok().as_deref() == Some(bytes.as_slice()) {
        return Ok(());
    }
    let tmp = temporary_path(&marker)?;
    fs::write(&tmp, bytes)?;
    fs::rename(tmp, marker)?;
    Ok(())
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
        .map_err(|error| anyhow!("failed to run {command}: {error}"))?;
    let response = parse_envelope(&output.stdout).or_else(|| parse_envelope(&output.stderr));
    if !output.status.success() {
        let detail = response
            .as_ref()
            .and_then(|response| response["error"]["message"].as_str())
            .map(str::to_owned)
            .unwrap_or_else(|| command_detail(&output));
        let code = response
            .as_ref()
            .and_then(|response| response["error"]["code"].as_str())
            .map(str::to_owned);
        return Err(CliError {
            command,
            detail,
            code,
        }
        .into());
    }
    let response = response.ok_or_else(|| {
        anyhow!(
            "{command}: no JSON response (stdout: {})",
            summarize(&output.stdout)
        )
    })?;
    if response["schemaVersion"] != 1 {
        return Err(anyhow!(
            "{command}: unsupported modrinth-cli schema version"
        ));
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::{Instance, ModChoice, OptionValue};
    use crate::symlinks::Link;
    use std::{
        os::unix::fs::symlink,
        time::{SystemTime, UNIX_EPOCH},
    };

    fn setup() -> Result<PathBuf> {
        let dir = std::env::temp_dir().join(format!(
            "nixrinth-reconcile-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&dir)?;
        let fixtures = Path::new(env!("CARGO_MANIFEST_DIR")).join("src/test-fixtures");
        symlink(fixtures.join("reconcile-curl.sh"), dir.join("curl"))?;
        symlink(fixtures.join("cli.sh"), dir.join("cli"))?;
        Ok(dir)
    }

    fn instance(name: &str) -> Instance {
        Instance {
            name: name.into(),
            path: None,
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
            options: BTreeMap::new(),
            config: BTreeMap::new(),
            symlinks: BTreeMap::new(),
        }
    }

    fn config(name: &str, prune: bool) -> Config {
        Config {
            prune,
            settings: BTreeMap::new(),
            instances: BTreeMap::from([("fabric".into(), instance(name))]),
        }
    }

    fn marker(dir: &Path) -> Result<Marker> {
        Ok(serde_json::from_slice(&fs::read(
            dir.join("instances/id-1").join(MARKER),
        )?)?)
    }

    #[test]
    fn uses_declared_path_without_a_runtime_registry_and_rejects_path_changes() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let mut config = config("Fabric Nix", false);
        config.instances.get_mut("fabric").unwrap().path = Some(dir.join("instances/id-1"));
        run(&config, &dir, cli, curl)?;
        assert!(fs::read_to_string(dir.join("calls"))?.contains("--path id-1"));
        assert!(!dir.join("instances.json").exists());
        let digest = marker(&dir)?.digest;
        let wrong_path = dir.join("other");
        fs::create_dir(&wrong_path)?;
        config.instances.get_mut("fabric").unwrap().path = Some(wrong_path);
        config.instances.get_mut("fabric").unwrap().name = "Changed".into();
        run(&config, &dir, cli, curl)?;
        assert_eq!(marker(&dir)?.digest, digest);
        assert!(!fs::read_to_string(dir.join("calls"))?.contains("instances update"));
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn corrects_drifted_instance_name_without_updating_pack() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let config = config("Fabric Nix", false);
        run(&config, &dir, cli, curl)?;
        let digest = marker(&dir)?.digest;
        fs::write(dir.join("instance-name"), "Nixrinth | Fabric Nix")?;
        fs::write(dir.join("calls"), "")?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(fs::read_to_string(dir.join("instance-name"))?, "Fabric Nix");
        assert_eq!(marker(&dir)?.digest, digest);
        let calls = fs::read_to_string(dir.join("calls"))?;
        assert!(calls.contains("instances edit id-1 --name Fabric Nix"));
        assert!(!calls.contains("instances update"));
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn reapplies_declared_name_after_pack_update_renames_instance() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let mut config = config("Fabric Nix", false);
        run(&config, &dir, cli, curl)?;
        config.instances.get_mut("fabric").unwrap().name = "Custom".into();
        fs::write(dir.join("calls"), "")?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(fs::read_to_string(dir.join("instance-name"))?, "Custom");
        let calls = fs::read_to_string(dir.join("calls"))?;
        assert!(calls.contains("instances update"));
        assert!(calls.contains("instances edit id-1 --name Custom"));
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn reconciles_links_without_pack_updates_and_preserves_ownership_across_updates() -> Result<()>
    {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let mut config = config("Fabric Nix", false);
        // Create with an old-style marker, then introduce link declarations.
        run(&config, &dir, cli, curl)?;
        let initial_digest = marker(&dir)?.digest;
        let destination = dir.join("shared/main/saves");
        let shared_file = dir.join("shared/main/servers.dat");
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .symlinks
            .insert("servers.dat".into(), Link::File(shared_file.clone()));
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .symlinks
            .insert("saves".into(), Link::Directory(destination.clone()));
        run(&config, &dir, cli, curl)?;
        assert_eq!(marker(&dir)?.digest, initial_digest);
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
        fs::write(destination.join("world"), "data")?;
        fs::write(dir.join("instances/id-1/servers.dat"), "servers")?;
        let next = dir.join("shared/modded/saves");
        let instance = config.instances.get_mut("fabric").unwrap();
        instance
            .symlinks
            .insert("saves".into(), Link::Directory(next.clone()));
        instance.name = "Renamed".into();
        run(&config, &dir, cli, curl)?;
        assert_ne!(marker(&dir)?.digest, initial_digest);
        assert_eq!(marker(&dir)?.symlinks["saves"], next);
        assert_eq!(fs::read_link(dir.join("instances/id-1/saves"))?, next);
        assert_eq!(marker(&dir)?.symlinks["servers.dat"], shared_file);
        config.instances.get_mut("fabric").unwrap().symlinks.clear();
        run(&config, &dir, cli, curl)?;
        assert!(marker(&dir)?.symlinks.is_empty());
        assert!(fs::symlink_metadata(dir.join("instances/id-1/saves")).is_err());
        assert_eq!(fs::read_to_string(destination.join("world"))?, "data");
        assert!(next.is_dir());
        assert_eq!(fs::read_to_string(shared_file)?, "servers");
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn instance_removal_keeps_shared_storage_with_and_without_pruning() -> Result<()> {
        for prune in [false, true] {
            let dir = setup()?;
            let cli = dir.join("cli");
            let curl = dir.join("curl");
            let cli = cli.to_str().context("non-UTF8 test path")?;
            let curl = curl.to_str().context("non-UTF8 test path")?;
            let mut config = config("Fabric Nix", prune);
            let destination = dir.join("shared/saves");
            let shared_file = dir.join("shared/servers.dat");
            config
                .instances
                .get_mut("fabric")
                .unwrap()
                .symlinks
                .insert("servers.dat".into(), Link::File(shared_file.clone()));
            config
                .instances
                .get_mut("fabric")
                .unwrap()
                .symlinks
                .insert("saves".into(), Link::Directory(destination.clone()));
            run(&config, &dir, cli, curl)?;
            fs::write(destination.join("world"), "data")?;
            fs::write(dir.join("instances/id-1/servers.dat"), "servers")?;
            config.instances.clear();
            run(&config, &dir, cli, curl)?;
            assert_eq!(fs::read_to_string(destination.join("world"))?, "data");
            assert_eq!(fs::read_to_string(shared_file)?, "servers");
            assert_eq!(dir.join("instances/id-1").exists(), !prune);
            assert!(fs::symlink_metadata(dir.join("instances/id-1/saves")).is_err());
            assert!(fs::symlink_metadata(dir.join("instances/id-1/servers.dat")).is_err());
            fs::remove_dir_all(dir)?;
        }
        Ok(())
    }

    #[test]
    fn validates_link_destinations_and_managed_path_conflicts() -> Result<()> {
        let mut instance = instance("Fabric Nix");
        for name in [
            "",
            "/absolute",
            "../outside",
            "nested//saves",
            "saves/",
            "options.txt",
            ".nixrinth.json",
        ] {
            for link in [
                Link::Directory(PathBuf::from("/storage")),
                Link::File(PathBuf::from("/storage")),
            ] {
                instance.symlinks = BTreeMap::from([(name.into(), link)]);
                assert!(validate(&instance).is_err(), "accepted {name:?}");
            }
        }
        instance.symlinks =
            BTreeMap::from([("saves".into(), Link::Directory(PathBuf::from("relative")))]);
        assert!(validate(&instance).is_err());
        instance.symlinks = BTreeMap::from([
            ("saves".into(), Link::Directory(PathBuf::from("/storage"))),
            ("saves/nested".into(), Link::File(PathBuf::from("/other"))),
        ]);
        assert!(validate(&instance).is_err());
        instance.symlinks.remove("saves/nested");
        assert!(validate(&instance).is_ok());
        Ok(())
    }

    #[test]
    fn creates_once_and_keeps_old_marker_after_failed_update() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        fs::write(dir.join("noise"), "")?;
        let mut config = config("Fabric Nix", false);
        run(&config, &dir, cli, curl)?;
        let initial = marker(&dir)?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
        config.instances.get_mut("fabric").unwrap().name = "Renamed".into();
        fs::write(dir.join("fail"), "update")?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(marker(&dir)?.digest, initial.digest);
        assert!(!dir.join("state.json").exists());
        fs::remove_file(dir.join("fail"))?;
        run(&config, &dir, cli, curl)?;
        assert_ne!(marker(&dir)?.digest, initial.digest);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn applies_other_instances_after_one_fails() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let config = Config {
            prune: false,
            settings: BTreeMap::new(),
            instances: BTreeMap::from([
                ("first".into(), instance("First")),
                ("second".into(), instance("Second")),
            ]),
        };
        fs::write(dir.join("fail"), "First")?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(marker(&dir)?.key, "second");
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn patches_options_without_reinstalling_or_overwriting_other_keys() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let mut config = config("Fabric Nix", false);
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .options
            .insert("renderDistance".into(), OptionValue::Integer(12));
        run(&config, &dir, cli, curl)?;
        let file = dir.join("instances/id-1/options.txt");
        assert_eq!(fs::read_to_string(&file)?, "renderDistance:12\n");
        fs::write(&file, "renderDistance:4\nfov:80\n")?;
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .options
            .insert("renderDistance".into(), OptionValue::Integer(16));
        run(&config, &dir, cli, curl)?;
        assert_eq!(fs::read_to_string(&file)?, "renderDistance:16\nfov:80\n");
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn reconciles_config_without_pack_updates_and_keeps_removed_settings() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let mut config = config("Fabric Nix", false);
        let declaration = |value| crate::config_files::ConfigFile {
            format: crate::config_files::Format::Json,
            initial_settings: serde_json::Map::new(),
            settings: serde_json::from_value(serde_json::json!({"general": {"enabled": value}}))
                .unwrap(),
        };
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .config
            .insert("mod.json".into(), declaration(true));
        run(&config, &dir, cli, curl)?;
        let initial_digest = marker(&dir)?.digest;
        let file = dir.join("instances/id-1/config/mod.json");
        fs::write(&file, r#"{"general":{"enabled":true,"other":42}}"#)?;
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .config
            .insert("mod.json".into(), declaration(false));
        run(&config, &dir, cli, curl)?;
        assert_eq!(
            serde_json::from_slice::<Value>(&fs::read(&file)?)?,
            serde_json::json!({"general":{"enabled":false,"other":42}})
        );
        assert_eq!(marker(&dir)?.digest, initial_digest);
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
        fs::write(&file, r#"{"general":{"enabled":true,"other":42}}"#)?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(
            serde_json::from_slice::<Value>(&fs::read(&file)?)?,
            serde_json::json!({"general":{"enabled":false,"other":42}})
        );
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 4);
        config.instances.get_mut("fabric").unwrap().config.clear();
        let before = fs::read(&file)?;
        run(&config, &dir, cli, curl)?;
        assert_eq!(fs::read(&file)?, before);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn skips_when_listing_fails() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        fs::write(dir.join("fail"), "list")?;
        run(&config("Fabric Nix", true), &dir, cli, curl)?;
        assert!(!dir.join("instances/id-1").exists());
        assert_eq!(fs::read_to_string(dir.join("calls"))?, "instances list\n");
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn skips_when_launcher_is_running() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        fs::write(dir.join("launcher-running"), "")?;
        run(&config("Fabric Nix", false), &dir, cli, curl)?;
        assert!(!dir.join("instances/id-1").exists());
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 1);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn prunes_and_recreates_when_a_declaration_key_changes() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let path = dir.join("instances/id-1");
        fs::create_dir_all(&path)?;
        write_marker(&path, "old", "digest")?;
        run(&config("Fabric Nix", true), &dir, cli, curl)?;
        assert_eq!(marker(&dir)?.key, "fabric");
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn reports_or_prunes_instances_that_are_no_longer_declared() -> Result<()> {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let path = dir.join("instances/id-1");
        fs::create_dir_all(&path)?;
        write_marker(&path, "old", "digest")?;
        let mut config = config("Fabric Nix", false);
        config.instances.clear();
        run(&config, &dir, cli, curl)?;
        assert!(path.is_dir());
        config.prune = true;
        run(&config, &dir, cli, curl)?;
        assert!(!path.exists());
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
