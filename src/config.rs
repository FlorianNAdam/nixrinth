use crate::{hex_digest, Result};
use anyhow::{anyhow, Context};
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
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) path: Option<PathBuf>,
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
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub(crate) options: BTreeMap<String, OptionValue>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub(crate) config: BTreeMap<String, crate::config_files::ConfigFile>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub(crate) symlinks: BTreeMap<String, crate::symlinks::Link>,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(untagged)]
pub(crate) enum OptionValue {
    Bool(bool),
    Integer(i64),
    Float(f64),
    Text(String),
    List(Vec<String>),
}

impl OptionValue {
    pub(crate) fn as_text(&self) -> String {
        match self {
            Self::Bool(value) => value.to_string(),
            Self::Integer(value) => value.to_string(),
            Self::Float(value) => {
                serde_json::to_string(value).unwrap_or_else(|_| value.to_string())
            }
            Self::Text(value) => value.clone(),
            Self::List(values) => {
                serde_json::to_string(values).expect("option lists are JSON-serializable")
            }
        }
    }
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
        return Err(anyhow!("invalid override path: {name:?}"));
    }
    Ok(())
}

pub(crate) fn validate(instance: &Instance) -> Result<()> {
    if let Some(path) = &instance.path {
        let directory = path
            .file_name()
            .and_then(|name| name.to_str())
            .context("invalid instance path")?;
        if !path.is_absolute()
            || path
                .components()
                .any(|part| matches!(part, Component::ParentDir | Component::CurDir))
            || directory.ends_with(['.', ' '])
            || directory
                .chars()
                .any(|c| c.is_control() || "/\\?*:'\"|<>!".contains(c))
        {
            return Err(anyhow!("invalid instance path"));
        }
    }
    if instance.name.is_empty()
        || instance.game_version.is_empty()
        || !matches!(
            instance.loader.as_str(),
            "vanilla" | "fabric" | "forge" | "quilt" | "neoforge"
        )
        || (instance.loader == "vanilla") != instance.loader_version.is_none()
    {
        return Err(anyhow!(
            "invalid name, game version or loader/version combination"
        ));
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
                return Err(anyhow!(
                    "{category} {name} has an invalid project or version choice"
                ));
            }
        }
    }
    for (name, path) in &instance.files {
        safe_path(name)?;
        if !path.is_file() {
            return Err(anyhow!("missing override file: {}", path.display()));
        }
    }
    for (name, value) in &instance.options {
        if name.is_empty()
            || name.contains([':', '\n', '\r'])
            || value.as_text().contains(['\n', '\r'])
        {
            return Err(anyhow!("invalid options.txt entry: {name:?}"));
        }
    }
    crate::config_files::validate(&instance.config, &instance.files)?;
    crate::symlinks::validate(instance)?;
    if let Some(icon) = &instance.icon {
        let metadata = fs::metadata(icon)?;
        if !metadata.is_file() || metadata.len() < 8 || metadata.len() >= 4 * 1024 * 1024 {
            return Err(anyhow!(
                "instance icon must be a PNG smaller than 4 MiB: {}",
                icon.display()
            ));
        }
        let mut signature = [0; 8];
        fs::File::open(icon)?.read_exact(&mut signature)?;
        if signature != *b"\x89PNG\r\n\x1a\n" {
            return Err(anyhow!("instance icon is not a PNG: {}", icon.display()));
        }
    }
    Ok(())
}

#[derive(Serialize)]
struct DigestInstance<'a> {
    name: &'a str,
    icon: &'a Option<PathBuf>,
    game_version: &'a str,
    loader: &'a str,
    loader_version: &'a Option<String>,
    mods: &'a BTreeMap<String, ModChoice>,
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    shaderpacks: &'a BTreeMap<String, ModChoice>,
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    resourcepacks: &'a BTreeMap<String, ModChoice>,
    files: &'a BTreeMap<String, PathBuf>,
}

pub(crate) fn instance_digest(instance: &Instance) -> Result<String> {
    let mut hash = Sha256::new();
    hash.update(b"nixrinth-pack-v2");
    hash.update(serde_json::to_vec(&DigestInstance {
        name: &instance.name,
        icon: &instance.icon,
        game_version: &instance.game_version,
        loader: &instance.loader,
        loader_version: &instance.loader_version,
        mods: &instance.mods,
        shaderpacks: &instance.shaderpacks,
        resourcepacks: &instance.resourcepacks,
        files: &instance.files,
    })?);
    for (name, source) in &instance.files {
        hash.update(name.as_bytes());
        let mut file_hash = Sha256::new();
        hash_reader(&mut fs::File::open(source)?, &mut file_hash)?;
        hash.update(file_hash.finalize());
    }
    if let Some(icon) = &instance.icon {
        let mut icon_hash = Sha256::new();
        hash_reader(&mut fs::File::open(icon)?, &mut icon_hash)?;
        hash.update(icon_hash.finalize());
    }
    Ok(hex_digest(hash.finalize()))
}

fn hash_reader(reader: &mut impl Read, hash: &mut Sha256) -> io::Result<()> {
    let mut buffer = [0u8; 8192];
    loop {
        let read = reader.read(&mut buffer)?;
        if read == 0 {
            return Ok(());
        }
        hash.update(&buffer[..read]);
    }
}
