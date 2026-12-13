use crate::{
    config::{instance_digest, validate, Config, Instance},
    hex_digest,
    modrinth::resolve,
    pack::generate,
    settings, Result,
};
use anyhow::{anyhow, Context};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashSet},
    fs,
    path::{Path, PathBuf},
};

mod cli;
mod marker;
#[cfg(test)]
mod tests;

pub(crate) use cli::cli_call;

use cli::{read_listing, skip_if_launcher_running, Listing};
use marker::{read_markers, save_marker, Marker, MARKER, MARKER_SCHEMA};

enum Flow {
    Continue,
    LauncherRunning,
}

struct DeclaredContext<'a> {
    listing: &'a [Listing],
    markers: &'a [(Listing, Marker)],
    marked: &'a BTreeMap<String, (&'a Listing, &'a Marker)>,
    deleted: &'a HashSet<String>,
    cache: &'a Path,
    cli: &'a str,
    curl: &'a str,
}

pub(crate) fn run(config: &Config, state_dir: &Path, cli: &str, curl: &str) -> Result<()> {
    validate_declarations(config)?;
    let listing = match read_listing(cli) {
        Ok(listing) => listing,
        Err(error) if skip_if_launcher_running(&error) => return Ok(()),
        Err(error) => {
            eprintln!("nixrinth: failed to list instances; skipping reconcile: {error}");
            return Ok(());
        }
    };
    let markers = read_markers(&listing);
    let marked = group_markers(&markers)?;
    let mut failures = Vec::new();
    let mut deleted = HashSet::new();
    if matches!(
        remove_stale(config, cli, &markers, &mut deleted, &mut failures),
        Flow::LauncherRunning
    ) {
        return Ok(());
    }
    let cache = state_dir.join("packs");
    if matches!(
        reconcile_declared(
            config,
            DeclaredContext {
                listing: &listing,
                markers: &markers,
                marked: &marked,
                deleted: &deleted,
                cache: &cache,
                cli,
                curl,
            },
            &mut failures
        ),
        Flow::LauncherRunning
    ) {
        return Ok(());
    }
    if let Err(error) = settings::reconcile(&config.settings, cli) {
        if skip_if_launcher_running(&error) {
            return Ok(());
        }
        eprintln!("nixrinth: settings: {error}");
        failures.push(format!("settings: {error}"));
    }
    report_failures(&failures);
    Ok(())
}

fn validate_declarations(config: &Config) -> Result<()> {
    let mut names = HashSet::new();
    for (key, instance) in &config.instances {
        if !names.insert(&instance.name) {
            return Err(anyhow!("duplicate launcher name: {}", instance.name));
        }
        validate(instance).map_err(|error| anyhow!("{key}: {error}"))?;
    }
    Ok(())
}

fn group_markers(markers: &[(Listing, Marker)]) -> Result<BTreeMap<String, (&Listing, &Marker)>> {
    let mut marked = BTreeMap::new();
    for (entry, marker) in markers {
        if marked.insert(marker.key.clone(), (entry, marker)).is_some() {
            return Err(anyhow!(
                "multiple instances are marked as nixrinth instance {}",
                marker.key
            ));
        }
    }
    Ok(marked)
}

fn record_failure(error: anyhow::Error, label: &str, failures: &mut Vec<String>) -> Flow {
    if skip_if_launcher_running(&error) {
        return Flow::LauncherRunning;
    }
    eprintln!("nixrinth: {label}: {error}");
    failures.push(format!("{label}: {error}"));
    Flow::Continue
}

fn remove_stale(
    config: &Config,
    cli: &str,
    markers: &[(Listing, Marker)],
    deleted: &mut HashSet<String>,
    failures: &mut Vec<String>,
) -> Flow {
    for (entry, marker) in markers {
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
                    if matches!(
                        record_failure(error, &marker.key, failures),
                        Flow::LauncherRunning
                    ) {
                        return Flow::LauncherRunning;
                    }
                }
            }
        } else {
            eprintln!(
                "nixrinth: {}: instance {} is no longer declared; set prune = true to delete it",
                marker.key, entry.id
            );
        }
    }
    Flow::Continue
}

fn reconcile_declared(
    config: &Config,
    context: DeclaredContext<'_>,
    failures: &mut Vec<String>,
) -> Flow {
    for (key, instance) in &config.instances {
        let existing = context.marked.get(key).copied();
        let collision = if existing.is_none() {
            context
                .listing
                .iter()
                .find(|entry| entry.name == instance.name && !context.deleted.contains(&entry.id))
        } else {
            None
        };
        let result = if let Some(collision) = collision {
            let managed_as = context
                .markers
                .iter()
                .find(|(entry, _)| entry.id == collision.id)
                .map(|(_, marker)| format!(" (managed as {})", marker.key))
                .unwrap_or_default();
            Err(anyhow!(
                "instance named {:?} exists{managed_as} but is not managed by this declaration; refusing to adopt or duplicate it",
                instance.name
            ))
        } else {
            reconcile_instance(
                key,
                instance,
                existing,
                context.cache,
                context.cli,
                context.curl,
            )
        };
        if let Err(error) = result {
            if matches!(record_failure(error, key, failures), Flow::LauncherRunning) {
                return Flow::LauncherRunning;
            }
        }
    }
    Flow::Continue
}

fn report_failures(failures: &[String]) {
    if !failures.is_empty() {
        eprintln!(
            "nixrinth: {} operation(s) failed: {}",
            failures.len(),
            failures.join("; ")
        );
    }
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
    ensure_path(key, instance, existing)?;
    let digest = instance_digest(instance)?;
    let path = if existing.is_some_and(|(_, marker)| marker.digest == digest) {
        reapply_name(instance, existing, cli)?;
        existing.and_then(|(entry, _)| entry.path.clone())
    } else {
        Some(install_or_update(
            key, instance, existing, &digest, cache, cli, curl,
        )?)
    };
    let needs_patch = !instance.options.is_empty()
        || !instance.config.is_empty()
        || !instance.symlinks.is_empty()
        || existing.is_some_and(|(_, marker)| !marker.symlinks.is_empty());
    if !needs_patch {
        return Ok(());
    }
    let path = path.context("CLI did not return an instance path")?;
    patch_instance(instance, &path)
}

fn ensure_path(
    key: &str,
    instance: &Instance,
    existing: Option<(&Listing, &Marker)>,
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
    Ok(())
}

fn reapply_name(
    instance: &Instance,
    existing: Option<(&Listing, &Marker)>,
    cli: &str,
) -> Result<()> {
    if let Some((entry, _)) = existing {
        if entry.name != instance.name {
            set_instance_name(cli, &entry.id, &instance.name)?;
        }
    }
    Ok(())
}

fn install_or_update(
    key: &str,
    instance: &Instance,
    existing: Option<(&Listing, &Marker)>,
    digest: &str,
    cache: &Path,
    cli: &str,
    curl: &str,
) -> Result<PathBuf> {
    let file = ensure_pack(key, instance, digest, cache, curl)?;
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
            digest: digest.into(),
            symlinks: existing
                .map(|(_, marker)| marker.symlinks.clone())
                .unwrap_or_default(),
        },
    )?;
    Ok(path)
}

fn ensure_pack(
    key: &str,
    instance: &Instance,
    digest: &str,
    cache: &Path,
    curl: &str,
) -> Result<PathBuf> {
    fs::create_dir_all(cache)?;
    let key_hash = hex_digest(Sha256::digest(key.as_bytes()));
    let file = cache.join(format!("{key_hash}-{digest}.mrpack"));
    if !file.is_file() {
        println!("Resolving mods for {key}");
        generate(instance, &resolve(instance, curl)?, &file, digest)?;
    }
    Ok(file)
}

fn patch_instance(instance: &Instance, path: &Path) -> Result<()> {
    let mut failures = Vec::new();
    let mut marker: Marker = serde_json::from_slice(&fs::read(path.join(MARKER))?)?;
    if let Err(error) = crate::symlinks::reconcile(path, &instance.symlinks, &mut marker.symlinks) {
        failures.push(error.to_string());
    }
    save_marker(path, &marker)?;
    if let Err(error) = crate::options::patch(path, &instance.options) {
        failures.push(format!("options.txt: {error}"));
    }
    if let Err(error) = crate::config_files::patch(path, &instance.config) {
        failures.push(error.to_string());
    }
    if failures.is_empty() {
        Ok(())
    } else {
        Err(anyhow!("{}", failures.join("; ")))
    }
}
