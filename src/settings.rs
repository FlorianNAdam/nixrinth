use crate::{reconcile::cli_call, Result};
use anyhow::{anyhow, Context};
use serde_json::Value;
use std::collections::BTreeMap;

pub(crate) fn reconcile(settings: &BTreeMap<String, Value>, cli: &str) -> Result<()> {
    if settings.is_empty() {
        return Ok(());
    }
    for key in settings.keys() {
        if matches!(
            key.as_str(),
            "version" | "migrated" | "custom_dir" | "prev_custom_dir"
        ) {
            return Err(anyhow!("setting {key} cannot be managed"));
        }
    }
    let args: Vec<&str> = ["settings", "get-many"]
        .into_iter()
        .chain(settings.keys().map(String::as_str))
        .collect();
    let current = cli_call(cli, &args)?;
    let current = current
        .as_object()
        .context("CLI settings response is not an object")?;
    let mut changes = serde_json::Map::new();
    for (key, value) in settings {
        let actual = current
            .get(key)
            .ok_or_else(|| anyhow!("unknown launcher setting {key}"))?;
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
