mod config;
mod config_files;
mod fsutil;
mod modrinth;
mod options;
mod pack;
mod properties;
mod reconcile;
mod settings;
mod symlinks;

use anyhow::Context;
use clap::Parser;
use config::Config;
use std::{env, fs, path::PathBuf};

type Result<T> = anyhow::Result<T>;

pub(crate) fn hex_digest(bytes: impl AsRef<[u8]>) -> String {
    bytes
        .as_ref()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

#[derive(Parser)]
#[command(version, about = "Reconcile declarative Modrinth instances")]
struct Args {
    /// Path to the generated JSON instance manifest.
    #[arg(long)]
    config: PathBuf,
    /// Path to the modrinth-cli executable.
    #[arg(long)]
    cli: String,
    /// Path to the curl executable.
    #[arg(long)]
    curl: String,
}

fn main() {
    if let Err(error) = run() {
        eprintln!("nixrinth: {error:#}");
        std::process::exit(1);
    }
}

fn run() -> Result<()> {
    let args = Args::parse();
    let config: Config = serde_json::from_slice(
        &fs::read(&args.config)
            .with_context(|| format!("failed to read config {}", args.config.display()))?,
    )
    .with_context(|| format!("failed to parse config {}", args.config.display()))?;
    let home = PathBuf::from(env::var_os("HOME").context("HOME is unset")?);
    let state_dir = env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".local/state"))
        .join("nixrinth");
    fs::create_dir_all(&state_dir)?;
    reconcile::run(&config, &state_dir, &args.cli, &args.curl)
}
