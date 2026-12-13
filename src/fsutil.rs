use crate::Result;
use anyhow::Context;
use std::{
    fs,
    io::Write,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

pub(crate) fn temporary_path(path: &Path) -> Result<PathBuf> {
    let nonce = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
    Ok(path.with_file_name(format!(".nixrinth-{}-{nonce}.tmp", std::process::id())))
}

pub(crate) fn write_atomic(path: &Path, output: &[u8]) -> Result<()> {
    fs::create_dir_all(
        path.parent()
            .context("output file has no parent directory")?,
    )?;
    let tmp = temporary_path(path)?;
    let result = (|| -> Result<()> {
        let mut out = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&tmp)?;
        if let Ok(metadata) = fs::metadata(path) {
            out.set_permissions(metadata.permissions())?;
        }
        out.write_all(output)?;
        fs::rename(&tmp, path)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    result
}
