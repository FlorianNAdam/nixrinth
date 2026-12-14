use crate::Result;
use anyhow::anyhow;
use serde::Deserialize;
use serde_json::Value;
use std::{fmt, path::PathBuf, process::Command, thread, time::Duration};

#[cfg(not(test))]
const LOCK_RETRY_INTERVAL: Duration = Duration::from_secs(10);
#[cfg(test)]
const LOCK_RETRY_INTERVAL: Duration = Duration::from_millis(10);

#[derive(Clone, Deserialize)]
pub(super) struct Listing {
    pub(super) id: String,
    pub(super) name: String,
    pub(super) path: Option<PathBuf>,
}

#[derive(Debug)]
struct CliError {
    command: String,
    detail: String,
    code: Option<String>,
}

impl fmt::Display for CliError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(formatter, "{}: {}", self.command, self.detail)
    }
}

impl std::error::Error for CliError {}

fn launcher_running(error: &anyhow::Error) -> bool {
    error
        .downcast_ref::<CliError>()
        .is_some_and(|error| error.code.as_deref() == Some("launcher_running"))
}

pub(super) fn read_listing(cli: &str) -> Result<Vec<Listing>> {
    let listing = cli_call(cli, &["instances", "list"])?;
    serde_json::from_value(listing)
        .map_err(|error| anyhow!("invalid CLI instance listing: {error}"))
}

pub(crate) fn cli_call(cli: &str, args: &[&str]) -> Result<Value> {
    let mut waiting = false;
    loop {
        match cli_call_once(cli, args) {
            Err(error) if launcher_running(&error) => {
                if !waiting {
                    eprintln!("Modrinth App is running; waiting for it to close");
                    waiting = true;
                }
                thread::sleep(LOCK_RETRY_INTERVAL);
            }
            result => return result,
        }
    }
}

fn cli_call_once(cli: &str, args: &[&str]) -> Result<Value> {
    let command = std::iter::once(cli)
        .chain(args.iter().copied())
        .collect::<Vec<_>>()
        .join(" ");
    let output = Command::new(cli)
        .args(args)
        .env("RUST_LOG", "error")
        .output()
        .map_err(|error| anyhow!("failed to run {command}: {error}"))?;
    let response = parse_envelope(&output.stdout).or_else(|| parse_envelope(&output.stderr));
    if !output.status.success() {
        let detail = response
            .as_ref()
            .and_then(|response| response["error"]["message"].as_str())
            .map(str::to_owned)
            .unwrap_or_else(|| command_detail(&output));
        let code = response
            .as_ref()
            .and_then(|response| response["error"]["code"].as_str())
            .map(str::to_owned);
        return Err(CliError {
            command,
            detail,
            code,
        }
        .into());
    }
    let response = response.ok_or_else(|| {
        anyhow!(
            "{command}: no JSON response (stdout: {})",
            summarize(&output.stdout)
        )
    })?;
    if response["schemaVersion"] != 1 {
        return Err(anyhow!(
            "{command}: unsupported modrinth-cli schema version"
        ));
    }
    Ok(response["data"].clone())
}

fn parse_envelope(bytes: &[u8]) -> Option<Value> {
    String::from_utf8_lossy(bytes)
        .lines()
        .rev()
        .find_map(|line| {
            let value: Value = serde_json::from_str(line.trim()).ok()?;
            (value["schemaVersion"] == 1).then_some(value)
        })
}

fn command_detail(output: &std::process::Output) -> String {
    let stderr = summarize(&output.stderr);
    if stderr != "no output" {
        return stderr;
    }
    let stdout = summarize(&output.stdout);
    if stdout != "no output" {
        return stdout;
    }
    format!("exited with {}", output.status)
}

fn summarize(bytes: &[u8]) -> String {
    let text = String::from_utf8_lossy(bytes);
    let text = text.trim();
    if text.is_empty() {
        "no output".into()
    } else {
        text.chars().take(500).collect()
    }
}
