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
        .and_then(|list| {
            list.iter().find(|candidate| {
                requested.is_none_or(|version| candidate["version_number"] == version)
            })
        })
        .and_then(|version| version["id"].as_str())
        .ok_or(format!(
            "no compatible version of {project} matching {requested:?}"
        ))?;
    if !valid_id(id) {
        return Err("invalid Modrinth version ID".into());
    }
    Ok(id.into())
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
                    pending.push_back(find_version(instance, curl, project, None)?);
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
        os::unix::fs::PermissionsExt,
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
        fs::write(
            &curl,
            r##"#!/bin/sh
case "$*" in
  *project/sodium/version*) printf '%s' '[{"id":"new","version_number":"new"},{"id":"root","version_number":"1.0"}]' ;;
  *project/fabric-api/version*) printf '%s' '[{"id":"dep","version_number":"2.0"}]' ;;
  *version/root*) printf '%s' '{"project_id":"sodium","files":[],"dependencies":[{"project_id":"fabric-api","dependency_type":"required"},{"project_id":"optional","dependency_type":"optional"}]}' ;;
  *version/dep*) printf '%s' '{"project_id":"fabric-api","files":[],"dependencies":[]}' ;;
  *) exit 1 ;;
esac
"##,
        )?;
        fs::set_permissions(&curl, fs::Permissions::from_mode(0o755))?;
        let instance = Instance {
            name: "Fabric".into(),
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
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
