use super::cli::Listing;
use crate::{fsutil::write_atomic, Result};
use serde::{Deserialize, Serialize};
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
};

pub(super) const MARKER: &str = ".nixrinth.json";
pub(super) const MARKER_SCHEMA: u32 = 1;

#[derive(Clone, Deserialize, Serialize)]
pub(super) struct Marker {
    #[serde(rename = "schemaVersion")]
    pub(super) schema_version: u32,
    pub(super) key: String,
    pub(super) digest: String,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub(super) symlinks: BTreeMap<String, PathBuf>,
}

pub(super) fn read_markers(listing: &[Listing]) -> Vec<(Listing, Marker)> {
    listing
        .iter()
        .filter_map(|entry| read_marker(entry).map(|marker| (entry.clone(), marker)))
        .collect()
}

fn read_marker(entry: &Listing) -> Option<Marker> {
    let marker: Marker =
        serde_json::from_slice(&fs::read(entry.path.as_ref()?.join(MARKER)).ok()?).ok()?;
    (marker.schema_version == MARKER_SCHEMA && !marker.key.is_empty()).then_some(marker)
}

#[cfg(test)]
pub(super) fn write_marker(path: &Path, key: &str, digest: &str) -> Result<()> {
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

pub(super) fn save_marker(path: &Path, value: &Marker) -> Result<()> {
    let bytes = serde_json::to_vec(value)?;
    let marker = path.join(MARKER);
    if fs::read(&marker).ok().as_deref() == Some(bytes.as_slice()) {
        return Ok(());
    }
    write_atomic(&marker, &bytes)
}
