use crate::Result;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs,
    io::{self, Read},
    path::{Component, Path, PathBuf},
};

#[derive(Deserialize)]
pub(crate) struct Config {
    pub(crate) instances: BTreeMap<String, Instance>,
    #[serde(default)]
    pub(crate) prune: bool,
    #[serde(default)]
    pub(crate) settings: BTreeMap<String, Value>,
}

#[derive(Deserialize, Serialize)]
pub(crate) struct Instance {
    pub(crate) name: String,
    #[serde(default)]
    pub(crate) icon: Option<PathBuf>,
    pub(crate) game_version: String,
    pub(crate) loader: String,
    pub(crate) loader_version: Option<String>,
    pub(crate) mods: BTreeMap<String, ModChoice>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub(crate) shaderpacks: BTreeMap<String, ModChoice>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub(crate) resourcepacks: BTreeMap<String, ModChoice>,
    pub(crate) files: BTreeMap<String, PathBuf>,
}

#[derive(Deserialize, Serialize)]
pub(crate) struct ModChoice {
    pub(crate) project: String,
    pub(crate) version: Option<String>,
    pub(crate) version_id: Option<String>,
}

pub(crate) fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || byte == b'-' || byte == b'_')
}

pub(crate) fn safe_path(name: &str) -> Result<()> {
    let path = Path::new(name);
    if name.is_empty()
        || path
            .components()
            .any(|part| !matches!(part, Component::Normal(_)))
        || !matches!(path.components().next(), Some(Component::Normal(first))
            if first == "mods" || first == "config" || first == "shaderpacks" || first == "resourcepacks")
        || path.components().count() < 2
    {
        return Err(format!("invalid override path: {name:?}").into());
    }
    Ok(())
}

pub(crate) fn validate(instance: &Instance) -> Result<()> {
    if instance.name.is_empty()
        || instance.game_version.is_empty()
        || !matches!(
            instance.loader.as_str(),
            "vanilla" | "fabric" | "forge" | "quilt" | "neoforge"
        )
        || (instance.loader == "vanilla") != instance.loader_version.is_none()
    {
        return Err("invalid name, game version or loader/version combination".into());
    }
    for (category, projects) in [
        ("mod", &instance.mods),
        ("shaderpack", &instance.shaderpacks),
        ("resourcepack", &instance.resourcepacks),
    ] {
        for (name, choice) in projects {
            if !valid_id(&choice.project)
                || choice.version_id.as_deref().is_some_and(|id| !valid_id(id))
                || (choice.version.is_some() && choice.version_id.is_some())
            {
                return Err(
                    format!("{category} {name} has an invalid project or version choice").into(),
                );
            }
        }
    }
    for (name, path) in &instance.files {
        safe_path(name)?;
        if !path.is_file() {
            return Err(format!("missing override file: {}", path.display()).into());
        }
    }
    if let Some(icon) = &instance.icon {
        let metadata = fs::metadata(icon)?;
        if !metadata.is_file() || metadata.len() < 8 || metadata.len() >= 4 * 1024 * 1024 {
            return Err(format!(
                "instance icon must be a PNG smaller than 4 MiB: {}",
                icon.display()
            )
            .into());
        }
        let mut signature = [0; 8];
        fs::File::open(icon)?.read_exact(&mut signature)?;
        if signature != *b"\x89PNG\r\n\x1a\n" {
            return Err(format!("instance icon is not a PNG: {}", icon.display()).into());
        }
    }
    Ok(())
}

pub(crate) fn instance_digest(instance: &Instance) -> Result<String> {
    let mut hash = Sha256::new();
    hash.update(b"nixrinth-pack-v2");
    hash.update(serde_json::to_vec(instance)?);
    for (name, source) in &instance.files {
        hash.update(name.as_bytes());
        let mut file_hash = Sha256::new();
        io::copy(&mut fs::File::open(source)?, &mut file_hash)?;
        hash.update(file_hash.finalize());
    }
    if let Some(icon) = &instance.icon {
        let mut icon_hash = Sha256::new();
        io::copy(&mut fs::File::open(icon)?, &mut icon_hash)?;
        hash.update(icon_hash.finalize());
    }
    Ok(format!("{:x}", hash.finalize()))
}
