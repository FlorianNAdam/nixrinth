use crate::{
    config::{valid_id, Instance},
    Result,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, HashSet, VecDeque},
    process::Command,
};

#[derive(Clone, Deserialize)]
pub(crate) struct Version {
    pub(crate) project_id: String,
    pub(crate) files: Vec<VersionFile>,
    #[serde(default)]
    pub(crate) dependencies: Vec<Dependency>,
}

#[derive(Clone, Deserialize)]
pub(crate) struct VersionFile {
    pub(crate) filename: String,
    pub(crate) url: String,
    pub(crate) hashes: BTreeMap<String, String>,
    pub(crate) size: u64,
    #[serde(default)]
    pub(crate) primary: bool,
}

#[derive(Clone, Deserialize)]
pub(crate) struct Dependency {
    project_id: Option<String>,
    version_id: Option<String>,
    dependency_type: String,
}

fn api(curl: &str, url: &str, filters: Option<(&str, &str)>) -> Result<Value> {
    let mut command = Command::new(curl);
    command.args([
        "--fail",
        "--silent",
        "--show-error",
        "--location",
        "--retry",
        "2",
        "--max-time",
        "30",
        "--user-agent",
        "nixrinth/0.1.0",
    ]);
    if let Some((loader, game_version)) = filters {
        command.args([
            "--get",
            "--data-urlencode",
            &format!("loaders={}", json!([loader])),
            "--data-urlencode",
            &format!("game_versions={}", json!([game_version])),
        ]);
    }
    let output = command.arg(url).output()?;
    if !output.status.success() {
        return Err(format!(
            "Modrinth API request {url} failed: {}",
            String::from_utf8_lossy(&output.stderr)
        )
        .into());
    }
    Ok(serde_json::from_slice(&output.stdout)?)
}

fn find_version(
    instance: &Instance,
    curl: &str,
    project: &str,
    requested: Option<&str>,
) -> Result<String> {
    compatible_version(instance, curl, project, requested)?
        .ok_or_else(|| format!("no compatible version of {project} matching {requested:?}").into())
}

fn compatible_version(
    instance: &Instance,
    curl: &str,
    project: &str,
    requested: Option<&str>,
) -> Result<Option<String>> {
    let loader = if instance.loader == "vanilla" {
        "minecraft"
    } else {
        &instance.loader
    };
    let candidates = api(
        curl,
        &format!("https://api.modrinth.com/v2/project/{project}/version"),
        Some((loader, &instance.game_version)),
    )?;
    let id = candidates
        .as_array()
        .ok_or("invalid Modrinth project versions response")?
        .iter()
        .find(|candidate| requested.is_none_or(|version| candidate["version_number"] == version))
        .and_then(|version| version["id"].as_str());
    match id {
        Some(id) if valid_id(id) => Ok(Some(id.into())),
        Some(_) => Err("invalid Modrinth version ID".into()),
        None => Ok(None),
    }
}

fn dependency_version(instance: &Instance, curl: &str, project: &str) -> Result<Option<String>> {
    if let Some(id) = compatible_version(instance, curl, project, None)? {
        return Ok(Some(id));
    }

    let metadata = api(
        curl,
        &format!("https://api.modrinth.com/v2/project/{project}"),
        None,
    )?;
    let loaders = metadata["loaders"]
        .as_array()
        .ok_or("invalid Modrinth project loaders response")?;
    let loader = if instance.loader == "vanilla" {
        "minecraft"
    } else {
        &instance.loader
    };
    if !loaders.iter().any(|entry| entry.as_str() == Some(loader)) {
        eprintln!("Skipping {project}: required only by another loader, not {loader}");
        return Ok(None);
    }

    Err(format!(
        "no {loader} version of required dependency {project} for Minecraft {}",
        instance.game_version
    )
    .into())
}

pub(crate) fn resolve(instance: &Instance, curl: &str) -> Result<BTreeMap<String, Version>> {
    let mut versions = BTreeMap::new();
    let mut pending: VecDeque<String> = instance
        .mods
        .values()
        .map(|choice| match &choice.version_id {
            Some(id) => Ok(id.clone()),
            None => find_version(instance, curl, &choice.project, choice.version.as_deref()),
        })
        .collect::<Result<_>>()?;
    let mut visited = HashSet::new();
    while let Some(version_id) = pending.pop_front() {
        if !visited.insert(version_id.clone()) {
            continue;
        }
        let version: Version = serde_json::from_value(api(
            curl,
            &format!("https://api.modrinth.com/v2/version/{version_id}"),
            None,
        )?)?;
        if !valid_id(&version.project_id) {
            return Err(format!("invalid project ID from Modrinth for {version_id}").into());
        }
        if versions.contains_key(&version.project_id) {
            continue;
        }
        versions.insert(version.project_id.clone(), version.clone());
        for dependency in &version.dependencies {
            if dependency.dependency_type != "required" {
                continue;
            }
            if let Some(id) = &dependency.version_id {
                if !valid_id(id) {
                    return Err("invalid dependency version ID".into());
                }
                pending.push_back(id.clone());
            } else if let Some(project) = &dependency.project_id {
                if !valid_id(project) {
                    return Err("invalid dependency project ID".into());
                }
                if !versions.contains_key(project) {
                    if let Some(id) = dependency_version(instance, curl, project)? {
                        pending.push_back(id);
                    }
                }
            }
        }
    }
    Ok(versions)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::ModChoice;
    use std::{
        fs,
        os::unix::fs::symlink,
        path::Path,
        time::{SystemTime, UNIX_EPOCH},
    };

    #[test]
    fn resolves_release_numbers_and_required_dependencies() -> Result<()> {
        let dir = std::env::temp_dir().join(format!(
            "nixrinth-api-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&dir)?;
        let curl = dir.join("curl");
        let fixture =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("src/test-fixtures/modrinth-curl.sh");
        symlink(fixture, &curl)?;
        let instance = Instance {
            name: "Fabric".into(),
            icon: None,
            game_version: "26.3".into(),
            loader: "fabric".into(),
            loader_version: Some("0.20.1".into()),
            mods: BTreeMap::from([(
                "sodium".into(),
                ModChoice {
                    project: "sodium".into(),
                    version: Some("1.0".into()),
                    version_id: None,
                },
            )]),
            files: BTreeMap::new(),
        };
        let versions = resolve(&instance, curl.to_str().ok_or("non-UTF8 path")?)?;
        assert_eq!(versions.len(), 2);
        assert!(versions.contains_key("sodium"));
        assert!(versions.contains_key("fabric-api"));
        assert!(!versions.contains_key("1vrSzlao"));

        // A missing Minecraft release is still an error when the dependency supports Fabric.
        fs::write(dir.join("supports-fabric"), "")?;
        assert!(resolve(&instance, curl.to_str().ok_or("non-UTF8 path")?)
            .is_err_and(|error| error.to_string().contains("required dependency 1vrSzlao")));
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
