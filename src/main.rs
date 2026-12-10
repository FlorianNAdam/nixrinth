mod config;
mod config_files;
mod modrinth;
mod options;
mod pack;
mod properties;
mod reconcile;
mod settings;
mod symlinks;

use config::Config;
use std::{collections::BTreeMap, env, fs, path::PathBuf};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn main() {
    if let Err(error) = run() {
        eprintln!("nixrinth: {error}");
        std::process::exit(1);
    }
}

fn run() -> Result<()> {
    let mut args = env::args().skip(1);
    let mut flags = BTreeMap::new();
    while let Some(flag) = args.next() {
        let value = args.next().ok_or(format!("missing value for {flag}"))?;
        if !matches!(flag.as_str(), "--config" | "--cli" | "--curl") {
            return Err(format!("unknown argument {flag}").into());
        }
        flags.insert(flag, value);
    }
    let required = |key| -> Result<&str> {
        flags
            .get(key)
            .map(String::as_str)
            .ok_or_else(|| format!("missing {key}").into())
    };
    let config: Config = serde_json::from_slice(&fs::read(required("--config")?)?)?;
    let cli = required("--cli")?;
    let curl = required("--curl")?;
    let home = PathBuf::from(env::var_os("HOME").ok_or("HOME is unset")?);
    let state_dir = env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".local/state"))
        .join("nixrinth");
    fs::create_dir_all(&state_dir)?;
    reconcile::run(&config, &state_dir, cli, curl)
}
