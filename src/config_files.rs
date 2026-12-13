use crate::{fsutil::write_atomic, Result};
use anyhow::anyhow;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::{
    collections::BTreeMap,
    fs,
    io::ErrorKind,
    path::{Component, Path, PathBuf},
};

mod json;
mod properties;
#[cfg(test)]
mod tests;
mod toml;

#[derive(Deserialize, Serialize)]
pub(crate) struct ConfigFile {
    pub(crate) format: Format,
    #[serde(default)]
    pub(crate) settings: Map<String, Value>,
    #[serde(default, skip_serializing_if = "Map::is_empty")]
    pub(crate) initial_settings: Map<String, Value>,
}

#[derive(Clone, Copy, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub(crate) enum Format {
    Json,
    Json5,
    Toml,
    Properties,
}

trait ConfigFormat: Sync {
    fn supports_initial_settings(&self) -> bool {
        false
    }

    fn validate_settings(&self, _settings: &Map<String, Value>) -> Result<()> {
        Ok(())
    }

    fn validate(&self, file: &ConfigFile) -> Result<()> {
        if !self.supports_initial_settings() && !file.initial_settings.is_empty() {
            return Err(anyhow!("initial settings require JSON"));
        }
        self.validate_settings(&file.settings)
    }

    fn render(&self, current: Option<&[u8]>, file: &ConfigFile) -> Result<Option<Vec<u8>>>;
}

impl Format {
    fn handler(self) -> &'static dyn ConfigFormat {
        match self {
            Format::Json => json::JSON,
            Format::Json5 => json::JSON5,
            Format::Toml => toml::TOML,
            Format::Properties => properties::PROPERTIES,
        }
    }

    fn validate(self, file: &ConfigFile) -> Result<()> {
        self.handler().validate(file)
    }

    fn render(self, current: Option<&[u8]>, file: &ConfigFile) -> Result<Option<Vec<u8>>> {
        self.handler().render(current, file)
    }
}

pub(crate) fn validate(
    files: &BTreeMap<String, ConfigFile>,
    overrides: &BTreeMap<String, PathBuf>,
) -> Result<()> {
    let paths = files.keys().map(Path::new).collect::<Vec<_>>();
    for (name, file) in files {
        let path = Path::new(name);
        if name.is_empty()
            || name
                .split('/')
                .any(|part| part.is_empty() || part == "." || part == "..")
            || path
                .components()
                .any(|part| !matches!(part, Component::Normal(_)))
        {
            return Err(anyhow!("invalid config path: {name:?}"));
        }
        let target = Path::new("config").join(path);
        if overrides.keys().any(|other| {
            let other = Path::new(other);
            target.starts_with(other) || other.starts_with(&target)
        }) || paths
            .iter()
            .any(|other| *other != path && other.starts_with(path))
        {
            return Err(anyhow!("conflicting config path: config/{name}"));
        }
        file.format
            .validate(file)
            .map_err(|error| anyhow!("config/{name}: {error}"))?;
    }
    Ok(())
}

pub(crate) fn patch(instance_dir: &Path, files: &BTreeMap<String, ConfigFile>) -> Result<()> {
    let mut failures = Vec::new();
    for (name, file) in files {
        if file.settings.is_empty() && file.initial_settings.is_empty() {
            continue;
        }
        if let Err(error) = patch_file(&instance_dir.join("config").join(name), file) {
            failures.push(format!("config/{name}: {error}"));
        }
    }
    if failures.is_empty() {
        Ok(())
    } else {
        Err(anyhow!("{}", failures.join("; ")))
    }
}

fn patch_file(path: &Path, file: &ConfigFile) -> Result<()> {
    let current = match fs::read(path) {
        Ok(bytes) => Some(bytes),
        Err(error) if error.kind() == ErrorKind::NotFound => None,
        Err(error) => return Err(error.into()),
    };
    let Some(output) = file.format.render(current.as_deref(), file)? else {
        return Ok(());
    };
    if current.as_deref() == Some(output.as_slice()) {
        return Ok(());
    }
    write_atomic(path, &output)
}
