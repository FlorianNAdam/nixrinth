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

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum ProjectKind {
    Mod,
    Shaderpack,
    Resourcepack,
}

impl ProjectKind {
    pub(crate) fn directory(self) -> &'static str {
        match self {
            Self::Mod => "mods",
            Self::Shaderpack => "shaderpacks",
            Self::Resourcepack => "resourcepacks",
        }
    }

    pub(crate) fn extension(self) -> &'static str {
        match self {
            Self::Mod => ".jar",
            Self::Shaderpack | Self::Resourcepack => ".zip",
        }
    }

    fn loader(self, instance: &Instance) -> &str {
        match self {
            Self::Mod if instance.loader == "vanilla" => "minecraft",
            Self::Mod => &instance.loader,
            Self::Shaderpack => "iris",
            Self::Resourcepack => "minecraft",
        }
    }
}

pub(crate) struct ResolvedProject {
    pub(crate) version: Version,
    pub(crate) kind: ProjectKind,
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
    kind: ProjectKind,
) -> Result<String> {
    compatible_version(instance, curl, project, requested, kind)?
        .ok_or_else(|| format!("no compatible version of {project} matching {requested:?}").into())
}

fn compatible_version(
    instance: &Instance,
    curl: &str,
    project: &str,
    requested: Option<&str>,
    kind: ProjectKind,
) -> Result<Option<String>> {
    let candidates = api(
        curl,
        &format!("https://api.modrinth.com/v2/project/{project}/version"),
        Some((kind.loader(instance), &instance.game_version)),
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
    if let Some(id) = compatible_version(instance, curl, project, None, ProjectKind::Mod)? {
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

pub(crate) fn resolve(
    instance: &Instance,
    curl: &str,
) -> Result<BTreeMap<String, ResolvedProject>> {
    let mut versions: BTreeMap<String, ResolvedProject> = BTreeMap::new();
    let mut pending: VecDeque<(String, ProjectKind)> = VecDeque::new();
    for (kind, projects) in [
        (ProjectKind::Mod, &instance.mods),
        (ProjectKind::Shaderpack, &instance.shaderpacks),
        (ProjectKind::Resourcepack, &instance.resourcepacks),
    ] {
        for choice in projects.values() {
            let id = match &choice.version_id {
                Some(id) => id.clone(),
                None => find_version(
                    instance,
                    curl,
                    &choice.project,
                    choice.version.as_deref(),
                    kind,
                )?,
            };
            pending.push_back((id, kind));
        }
    }
    let mut visited = HashSet::new();
    while let Some((version_id, kind)) = pending.pop_front() {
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
        if let Some(existing) = versions.get(&version.project_id) {
            if existing.kind != kind {
                return Err(format!(
                    "project {} is declared in multiple categories",
                    version.project_id
                )
                .into());
            }
            continue;
        }
        versions.insert(
            version.project_id.clone(),
            ResolvedProject {
                version: version.clone(),
                kind,
            },
        );
        for dependency in &version.dependencies {
            if dependency.dependency_type != "required" {
                continue;
            }
            if let Some(id) = &dependency.version_id {
                if !valid_id(id) {
                    return Err("invalid dependency version ID".into());
                }
                pending.push_back((id.clone(), ProjectKind::Mod));
            } else if let Some(project) = &dependency.project_id {
                if !valid_id(project) {
                    return Err("invalid dependency project ID".into());
                }
                if !versions.contains_key(project) {
                    if let Some(id) = dependency_version(instance, curl, project)? {
                        pending.push_back((id, ProjectKind::Mod));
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
            path: None,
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
            shaderpacks: BTreeMap::from([(
                "shader".into(),
                ModChoice {
                    project: "shader".into(),
                    version: Some("1.0".into()),
                    version_id: None,
                },
            )]),
            resourcepacks: BTreeMap::from([(
                "resource".into(),
                ModChoice {
                    project: "resource".into(),
                    version: Some("1.0".into()),
                    version_id: None,
                },
            )]),
            files: BTreeMap::new(),
            options: BTreeMap::new(),
            config: BTreeMap::new(),
            symlinks: BTreeMap::new(),
        };
        let versions = resolve(&instance, curl.to_str().ok_or("non-UTF8 path")?)?;
        assert_eq!(versions.len(), 4);
        assert!(versions.contains_key("sodium"));
        assert!(versions.contains_key("fabric-api"));
        assert_eq!(versions["shader"].kind, ProjectKind::Shaderpack);
        assert_eq!(versions["resource"].kind, ProjectKind::Resourcepack);
        assert!(!versions.contains_key("1vrSzlao"));

        // A missing Minecraft release is still an error when the dependency supports Fabric.
        fs::write(dir.join("supports-fabric"), "")?;
        assert!(resolve(&instance, curl.to_str().ok_or("non-UTF8 path")?)
            .is_err_and(|error| error.to_string().contains("required dependency 1vrSzlao")));
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
