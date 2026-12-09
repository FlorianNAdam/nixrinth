use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashSet},
    env, fs,
    io::{self, Read},
    path::{Path, PathBuf},
    process::Command,
};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(Deserialize)]
struct Config {
    instances: BTreeMap<String, Instance>,
    #[serde(default)]
    settings: BTreeMap<String, Value>,
}

#[derive(Deserialize)]
struct Instance {
    name: String,
    pack: Option<PathBuf>,
    packwiz: Option<PathBuf>,
}

#[derive(Default, Deserialize, Serialize)]
struct State {
    instances: BTreeMap<String, Applied>,
}

#[derive(Deserialize, Serialize)]
struct Applied {
    id: String,
    digest: String,
}

fn main() {
    if let Err(error) = run() {
        eprintln!("nixrinth: {error}");
        std::process::exit(1);
    }
}

fn run() -> Result<()> {
    let mut args = env::args().skip(1);
    let mut flags = BTreeMap::new();
    while let Some(flag) = args.next() {
        let value = args.next().ok_or(format!("missing value for {flag}"))?;
        if !matches!(flag.as_str(), "--config" | "--cli" | "--packwiz") {
            return Err(format!("unknown argument {flag}").into());
        }
        flags.insert(flag, value);
    }
    let required = |key| -> Result<&str> {
        flags
            .get(key)
            .map(String::as_str)
            .ok_or_else(|| format!("missing {key}").into())
    };
    let config: Config = serde_json::from_slice(&fs::read(required("--config")?)?)?;
    let cli = required("--cli")?;
    let packwiz = required("--packwiz")?;
    let state_dir = match env::var_os("XDG_STATE_HOME") {
        Some(path) => PathBuf::from(path).join("nixrinth"),
        None => {
            PathBuf::from(env::var_os("HOME").ok_or("HOME is unset")?).join(".local/state/nixrinth")
        }
    };
    fs::create_dir_all(&state_dir)?;
    reconcile(&config, &state_dir, cli, packwiz)
}

fn reconcile(config: &Config, state_dir: &Path, cli: &str, packwiz: &str) -> Result<()> {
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
        if instance.pack.is_some() == instance.packwiz.is_some() {
            return Err(format!("{key}: set exactly one of pack or packwiz").into());
        }
    }

    // Nothing to do when declarations are removed: the launcher owns its instances.
    for (key, instance) in &config.instances {
        let pack = if let Some(path) = &instance.pack {
            path.clone()
        } else {
            export_packwiz(key, instance.packwiz.as_ref().unwrap(), state_dir, packwiz)?
        };
        let digest = hash_file(&pack)?;
        if state
            .instances
            .get(key)
            .is_some_and(|applied| applied.digest == digest)
        {
            continue;
        }

        let listing = cli_call(cli, &["instances", "list"])?;
        let listing = listing
            .as_array()
            .ok_or("CLI list response is not an array")?;
        let applied = if let Some(previous) = state.instances.get(key) {
            if !listing.iter().any(|entry| entry["id"] == previous.id) {
                return Err(format!(
                    "{key}: managed instance {} is missing; refusing to create a replacement",
                    previous.id
                )
                .into());
            }
            println!("Updating instance {key}");
            cli_call(
                cli,
                &[
                    "instances",
                    "update",
                    &previous.id,
                    "--pack",
                    &pack.to_string_lossy(),
                ],
            )?
        } else {
            if listing.iter().any(|entry| entry["name"] == instance.name) {
                return Err(format!(
                    "{key}: instance named {:?} already exists; refusing to adopt or duplicate it",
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
                    &pack.to_string_lossy(),
                    "--name",
                    &instance.name,
                ],
            )?
        };
        let id = applied["instanceId"]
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
    reconcile_settings(&config.settings, cli)
}

fn reconcile_settings(settings: &BTreeMap<String, Value>, cli: &str) -> Result<()> {
    if settings.is_empty() {
        return Ok(());
    }
    for key in settings.keys() {
        if matches!(
            key.as_str(),
            "version" | "migrated" | "custom_dir" | "prev_custom_dir"
        ) {
            return Err(format!("setting {key} cannot be managed").into());
        }
    }
    let args: Vec<&str> = ["settings", "get-many"]
        .into_iter()
        .chain(settings.keys().map(String::as_str))
        .collect();
    let current = cli_call(cli, &args)?;
    let current = current
        .as_object()
        .ok_or("CLI settings response is not an object")?;
    let mut changes = serde_json::Map::new();
    for (key, value) in settings {
        let actual = current
            .get(key)
            .ok_or(format!("unknown launcher setting {key}"))?;
        if actual != value {
            changes.insert(key.clone(), value.clone());
        }
    }
    if !changes.is_empty() {
        println!("Updating {} launcher settings", changes.len());
        cli_call(
            cli,
            &["settings", "set-many", &serde_json::to_string(&changes)?],
        )?;
    }
    Ok(())
}

fn cli_call(cli: &str, args: &[&str]) -> Result<Value> {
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

fn hash_file(path: &Path) -> Result<String> {
    let mut file = fs::File::open(path)?;
    let mut hash = Sha256::new();
    io::copy(&mut file, &mut hash)?;
    Ok(format!("{:x}", hash.finalize()))
}

fn hash_tree(path: &Path) -> Result<String> {
    fn walk(path: &Path, root: &Path, hash: &mut Sha256) -> Result<()> {
        let mut entries = fs::read_dir(path)?.collect::<io::Result<Vec<_>>>()?;
        entries.sort_by_key(|entry| entry.file_name());
        for entry in entries {
            let path = entry.path();
            let kind = entry.file_type()?;
            if kind.is_symlink() {
                return Err(
                    format!("packwiz source contains a symlink: {}", path.display()).into(),
                );
            }
            if kind.is_dir() {
                walk(&path, root, hash)?;
            } else if kind.is_file() {
                hash.update(path.strip_prefix(root)?.as_os_str().as_encoded_bytes());
                hash.update([0]);
                let mut file = fs::File::open(&path)?;
                let mut bytes = [0; 8192];
                loop {
                    let count = file.read(&mut bytes)?;
                    if count == 0 {
                        break;
                    }
                    hash.update(&bytes[..count]);
                }
                hash.update([0]);
            }
        }
        Ok(())
    }
    let mut hash = Sha256::new();
    walk(path, path, &mut hash)?;
    Ok(format!("{:x}", hash.finalize()))
}

fn copy_tree(source: &Path, dest: &Path) -> Result<()> {
    fs::create_dir_all(dest)?;
    for entry in fs::read_dir(source)? {
        let entry = entry?;
        let target = dest.join(entry.file_name());
        if entry.file_type()?.is_dir() {
            copy_tree(&entry.path(), &target)?;
        } else if entry.file_type()?.is_file() {
            fs::copy(entry.path(), &target)?;
            let mut permissions = fs::metadata(&target)?.permissions();
            permissions.set_readonly(false);
            fs::set_permissions(&target, permissions)?;
        } else {
            return Err(format!(
                "unsupported packwiz source entry: {}",
                entry.path().display()
            )
            .into());
        }
    }
    Ok(())
}

fn export_packwiz(key: &str, source: &Path, state_dir: &Path, packwiz: &str) -> Result<PathBuf> {
    if !source.join("pack.toml").is_file() {
        return Err(format!("{key}: missing pack.toml in {}", source.display()).into());
    }
    let digest = hash_tree(source)?;
    let packs = state_dir.join("packs");
    fs::create_dir_all(&packs)?;
    // Hash the key as well, so arbitrary declaration keys cannot escape the cache directory.
    let key_hash = format!("{:x}", Sha256::digest(key.as_bytes()));
    let output = packs.join(format!("{key_hash}-{digest}.mrpack"));
    if output.is_file() {
        return Ok(output);
    }
    let work = packs.join(format!(".work-{}-{}", std::process::id(), key_hash));
    if work.exists() {
        return Err(format!("stale export work directory: {}", work.display()).into());
    }
    copy_tree(source, &work)?;
    let exported = work.join("export.mrpack");
    let result = Command::new(packwiz)
        .current_dir(&work)
        .args(["modrinth", "export", "--output", "export.mrpack"])
        .output()?;
    if !result.status.success() {
        let _ = fs::remove_dir_all(&work);
        return Err(format!(
            "packwiz export for {key}: {}",
            String::from_utf8_lossy(&result.stderr)
        )
        .into());
    }
    if !exported.is_file() {
        return Err(format!("packwiz did not produce {}", exported.display()).into());
    }
    fs::rename(exported, &output)?;
    fs::remove_dir_all(work)?;
    Ok(output)
}

fn write_state(path: &Path, state: &State) -> Result<()> {
    let temp = path.with_extension(format!("{}.tmp", std::process::id()));
    fs::write(&temp, serde_json::to_vec_pretty(state)?)?;
    fs::rename(temp, path)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        os::unix::fs::PermissionsExt,
        time::{SystemTime, UNIX_EPOCH},
    };

    fn temp_dir() -> Result<PathBuf> {
        let dir = env::temp_dir().join(format!(
            "nixrinth-test-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&dir)?;
        Ok(dir)
    }

    #[test]
    fn source_hash_changes_with_file_contents() -> Result<()> {
        let dir = temp_dir()?;
        let file = dir.join("pack.toml");
        fs::write(&file, "version = '1'")?;
        let before = hash_tree(&dir)?;
        fs::write(&file, "version = '2'")?;
        assert_ne!(before, hash_tree(&dir)?);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn creates_once_and_only_records_successful_updates() -> Result<()> {
        let dir = temp_dir()?;
        let pack = dir.join("base.mrpack");
        fs::write(&pack, "first version")?;
        let cli = dir.join("fake-cli");
        let script = format!(
            r#"#!/bin/sh
printf '%s\n' "$*" >> '{log}'
if [ "$2" = list ]; then
  if [ -f '{state}' ]; then
    printf '%s\n' '{{"schemaVersion":1,"data":[{{"id":"id-1","name":"Fabric"}}]}}'
  else
    printf '%s\n' '{{"schemaVersion":1,"data":[]}}'
  fi
elif [ "$2" = update ] && [ -f '{fail}' ]; then
  printf '%s\n' 'update failed' >&2
  exit 1
else
  printf '%s\n' '{{"schemaVersion":1,"data":{{"instanceId":"id-1"}}}}'
fi
"#,
            log = dir.join("calls").display(),
            fail = dir.join("fail").display(),
            state = dir.join("state.json").display(),
        );
        fs::write(&cli, script)?;
        fs::set_permissions(&cli, fs::Permissions::from_mode(0o755))?;
        let config = Config {
            settings: BTreeMap::new(),
            instances: BTreeMap::from([(
                "fabric".into(),
                Instance {
                    name: "Fabric".into(),
                    pack: Some(pack.clone()),
                    packwiz: None,
                },
            )]),
        };
        let cli = cli.to_str().ok_or("non-UTF8 test path")?;
        reconcile(&config, &dir, cli, "unused")?;
        let initial_digest = hash_file(&pack)?;
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 2);
        reconcile(&config, &dir, cli, "unused")?;
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 2);

        fs::write(&pack, "second version")?;
        fs::write(dir.join("fail"), "")?;
        assert!(reconcile(&config, &dir, cli, "unused").is_err());
        let before: State = serde_json::from_slice(&fs::read(dir.join("state.json"))?)?;
        assert_eq!(before.instances["fabric"].digest, initial_digest);
        fs::remove_file(dir.join("fail"))?;
        reconcile(&config, &dir, cli, "unused")?;
        let after: State = serde_json::from_slice(&fs::read(dir.join("state.json"))?)?;
        assert_eq!(after.instances["fabric"].digest, hash_file(&pack)?);
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 6);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn packwiz_export_uses_writable_copy_and_caches_by_source() -> Result<()> {
        let dir = temp_dir()?;
        let source = dir.join("source");
        fs::create_dir(&source)?;
        fs::write(source.join("pack.toml"), "version = '1'")?;
        let packwiz = dir.join("fake-packwiz");
        let script = format!(
            "#!/bin/sh\nprintf '%s\\n' \"$*\" >> '{}'\nprintf 'pack data' > export.mrpack\nprintf 'changed' >> pack.toml\n",
            dir.join("exports").display()
        );
        fs::write(&packwiz, script)?;
        fs::set_permissions(&packwiz, fs::Permissions::from_mode(0o755))?;
        let state_dir = dir.join("state");
        let command = packwiz.to_str().ok_or("non-UTF8 test path")?;
        let first = export_packwiz("fabric", &source, &state_dir, command)?;
        assert_eq!(fs::read(&first)?, b"pack data");
        assert_eq!(
            fs::read_to_string(source.join("pack.toml"))?,
            "version = '1'"
        );
        assert_eq!(
            export_packwiz("fabric", &source, &state_dir, command)?,
            first
        );
        assert_eq!(fs::read_to_string(dir.join("exports"))?.lines().count(), 1);
        fs::write(source.join("pack.toml"), "version = '2'")?;
        assert_ne!(
            export_packwiz("fabric", &source, &state_dir, command)?,
            first
        );
        assert_eq!(fs::read_to_string(dir.join("exports"))?.lines().count(), 2);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn settings_reconcile_only_differences_and_retry_failures() -> Result<()> {
        let dir = temp_dir()?;
        let cli = dir.join("fake-cli");
        let script = format!(
            r#"#!/bin/sh
printf '%s\n' "$*" >> '{log}'
if [ "$2" = get-many ]; then
  if [ -f '{changed}' ]; then
    printf '%s\n' '{{"schemaVersion":1,"data":{{"theme":"light","telemetry":false}}}}'
  else
    printf '%s\n' '{{"schemaVersion":1,"data":{{"theme":"dark","telemetry":false}}}}'
  fi
elif [ "$2" = set-many ]; then
  if [ -f '{fail}' ]; then exit 1; fi
  printf '%s' "$3" > '{changed}'
  printf '%s\n' '{{"schemaVersion":1,"data":{{}}}}'
fi
"#,
            log = dir.join("calls").display(),
            changed = dir.join("changed").display(),
            fail = dir.join("fail").display(),
        );
        fs::write(&cli, script)?;
        fs::set_permissions(&cli, fs::Permissions::from_mode(0o755))?;
        let settings = BTreeMap::from([
            ("theme".into(), Value::String("light".into())),
            ("telemetry".into(), Value::Bool(false)),
        ]);
        let cli = cli.to_str().ok_or("non-UTF8 test path")?;
        reconcile_settings(&settings, cli)?;
        assert_eq!(
            fs::read_to_string(dir.join("changed"))?,
            r#"{"theme":"light"}"#
        );
        reconcile_settings(&settings, cli)?;
        assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
        fs::remove_file(dir.join("changed"))?;
        fs::write(dir.join("fail"), "")?;
        assert!(reconcile_settings(&settings, cli).is_err());
        assert!(!dir.join("changed").exists());
        fs::remove_file(dir.join("fail"))?;
        reconcile_settings(&settings, cli)?;
        assert!(dir.join("changed").exists());
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
