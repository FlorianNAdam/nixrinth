use super::{ConfigFile, ConfigFormat};
use crate::Result;
use anyhow::anyhow;
use serde_json::{Map, Value};
use std::collections::BTreeSet;

pub(super) static PROPERTIES: &'static dyn ConfigFormat = &PropertiesFormat;

struct PropertiesFormat;

impl ConfigFormat for PropertiesFormat {
    fn validate_settings(&self, settings: &Map<String, Value>) -> Result<()> {
        for value in settings.values() {
            property_text(value)?;
        }
        Ok(())
    }

    fn render(&self, current: Option<&[u8]>, file: &ConfigFile) -> Result<Option<Vec<u8>>> {
        Ok(Some(patch_properties(
            current.unwrap_or_default(),
            &file.settings,
        )?))
    }
}

fn property_text(value: &Value) -> Result<String> {
    match value {
        Value::String(text) => Ok(text.clone()),
        Value::Bool(_) | Value::Number(_) => Ok(value.to_string()),
        _ => Err(anyhow!(
            "properties settings must be flat strings, booleans or numbers"
        )),
    }
}

pub(super) fn patch_properties(current: &[u8], settings: &Map<String, Value>) -> Result<Vec<u8>> {
    // Keep original physical lines, including continuations and their encoding,
    // for every undeclared or already matching entry. The parser handles Java
    // separators and escaping; only changed entries go through the writer.
    let newline: &[u8] = if current.windows(2).any(|pair| pair == b"\r\n") {
        b"\r\n"
    } else {
        b"\n"
    };
    let mut output = Vec::new();
    let mut seen = BTreeSet::new();
    let mut start = 0;
    let mut end = 0;
    while end < current.len() {
        let line_start = end;
        while end < current.len() && !matches!(current[end], b'\r' | b'\n') {
            end += 1;
        }
        let line = &current[line_start..end];
        if end < current.len() {
            let cr = current[end] == b'\r';
            end += 1;
            if cr && current.get(end) == Some(&b'\n') {
                end += 1;
            }
        }
        let trimmed = line
            .iter()
            .position(|byte| !matches!(byte, b' ' | b'\t' | b'\x0c'))
            .map(|index| &line[index..])
            .unwrap_or_default();
        let comment = start == line_start && matches!(trimmed.first(), Some(b'#' | b'!'));
        let continued =
            !comment && line.iter().rev().take_while(|byte| **byte == b'\\').count() % 2 == 1;
        if continued && end < current.len() {
            continue;
        }
        let raw = &current[start..end];
        let parsed = crate::properties::parse_entry(raw)?;
        let mut replaced = false;
        if let Some((key, actual)) = parsed {
            if let Some(value) = settings.get(&key) {
                seen.insert(key.clone());
                let desired = property_text(value)?;
                if actual != desired {
                    crate::properties::write_entry(&mut output, &key, &desired, newline);
                    replaced = true;
                }
            }
        }
        if !replaced {
            output.extend(raw);
        }
        start = end;
    }
    for (key, value) in settings {
        if seen.contains(key) {
            continue;
        }
        if !output.is_empty() && !matches!(output.last(), Some(b'\r' | b'\n')) {
            output.extend(newline);
        }
        // A final continuation must not consume the newly appended entry.
        let tail = output
            .iter()
            .rev()
            .skip_while(|byte| matches!(byte, b'\r' | b'\n'));
        if tail.take_while(|byte| **byte == b'\\').count() % 2 == 1 {
            output.extend(newline);
        }
        crate::properties::write_entry(&mut output, key, &property_text(value)?, newline);
    }
    Ok(output)
}
