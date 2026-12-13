use crate::{pack::temporary_path, Result};
use anyhow::{anyhow, Context};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    io::{ErrorKind, Write},
    path::{Component, Path, PathBuf},
};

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
        match file.format {
            Format::Json | Format::Json5 => {}
            Format::Toml => {
                if !file.initial_settings.is_empty() {
                    return Err(anyhow!("config/{name}: initial settings require JSON"));
                }
                toml_value(&Value::Object(file.settings.clone()))
                    .map_err(|error| anyhow!("config/{name}: {error}"))?;
            }
            Format::Properties => {
                if !file.initial_settings.is_empty() {
                    return Err(anyhow!("config/{name}: initial settings require JSON"));
                }
                for value in file.settings.values() {
                    property_text(value).map_err(|error| anyhow!("config/{name}: {error}"))?;
                }
            }
        }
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
    let output = match file.format {
        Format::Json | Format::Json5 => {
            let mut value = match &current {
                Some(bytes) => match file.format {
                    Format::Json => serde_json::from_slice::<Value>(bytes)?,
                    Format::Json5 => json5::from_str::<Value>(std::str::from_utf8(bytes)?)?,
                    _ => unreachable!(),
                },
                None => Value::Object(file.initial_settings.clone()),
            };
            if !value.is_object() {
                return Err(anyhow!("existing JSON/JSON5 config must contain an object"));
            }
            let before = value.clone();
            merge_json(&mut value, &Value::Object(file.settings.clone()));
            if current.is_some() && value == before {
                return Ok(());
            }
            let mut bytes = serde_json::to_vec_pretty(&value)?;
            bytes.push(b'\n');
            bytes
        }
        Format::Toml => {
            let text = std::str::from_utf8(current.as_deref().unwrap_or_default())?;
            let mut document = text.parse::<toml_edit::DocumentMut>()?;
            merge_toml(document.as_table_mut(), &file.settings)?;
            document.to_string().into_bytes()
        }
        Format::Properties => {
            patch_properties(current.as_deref().unwrap_or_default(), &file.settings)?
        }
    };
    if current.as_deref() == Some(output.as_slice()) {
        return Ok(());
    }
    fs::create_dir_all(
        path.parent()
            .context("config file has no parent directory")?,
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
        out.write_all(&output)?;
        fs::rename(&tmp, path)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    result
}

fn merge_json(current: &mut Value, desired: &Value) {
    if let Value::Object(settings) = desired {
        if !current.is_object() {
            *current = Value::Object(Map::new());
        }
        let object = current.as_object_mut().expect("object initialized above");
        for (key, value) in settings {
            merge_json(object.entry(key).or_insert(Value::Null), value);
        }
    } else {
        *current = desired.clone();
    }
}

fn toml_value(value: &Value) -> Result<toml_edit::Value> {
    Ok(match value {
        Value::Null => return Err(anyhow!("TOML settings cannot contain null")),
        Value::Bool(value) => (*value).into(),
        Value::Number(value) => {
            if let Some(value) = value.as_i64() {
                value.into()
            } else if value.is_f64() {
                value.as_f64().context("invalid TOML float")?.into()
            } else {
                return Err(anyhow!("TOML integer is outside the signed 64-bit range"));
            }
        }
        Value::String(value) => value.as_str().into(),
        Value::Array(values) => {
            let mut array = toml_edit::Array::new();
            for value in values {
                array.push(toml_value(value)?);
            }
            toml_edit::Value::Array(array)
        }
        Value::Object(values) => {
            let mut table = toml_edit::InlineTable::new();
            for (key, value) in values {
                table.insert(key, toml_value(value)?);
            }
            toml_edit::Value::InlineTable(table)
        }
    })
}

fn toml_matches(current: &toml_edit::Value, desired: &Value) -> bool {
    match desired {
        Value::Bool(value) => current.as_bool() == Some(*value),
        Value::String(value) => current.as_str() == Some(value.as_str()),
        Value::Number(value) if value.is_f64() => current.as_float() == value.as_f64(),
        Value::Number(value) => current
            .as_integer()
            .is_some_and(|n| Some(n) == value.as_i64()),
        Value::Array(values) => current.as_array().is_some_and(|array| {
            array.len() == values.len() && array.iter().zip(values).all(|(a, b)| toml_matches(a, b))
        }),
        Value::Object(values) => current.as_inline_table().is_some_and(|table| {
            table.len() == values.len()
                && values.iter().all(|(key, value)| {
                    table
                        .get(key)
                        .is_some_and(|actual| toml_matches(actual, value))
                })
        }),
        _ => false,
    }
}

fn merge_toml(table: &mut dyn toml_edit::TableLike, settings: &Map<String, Value>) -> Result<()> {
    for (key, value) in settings {
        if let Value::Object(values) = value {
            if table
                .get(key)
                .and_then(toml_edit::Item::as_table_like)
                .is_none()
            {
                table.insert(key, toml_edit::Item::Table(toml_edit::Table::new()));
            }
            merge_toml(
                table
                    .get_mut(key)
                    .and_then(toml_edit::Item::as_table_like_mut)
                    .context("cannot merge TOML table")?,
                values,
            )?;
        } else {
            let old = table.get(key).and_then(toml_edit::Item::as_value);
            if old.is_some_and(|old| toml_matches(old, value)) {
                continue;
            }
            let mut replacement = toml_value(value)?;
            if let Some(old) = old {
                *replacement.decor_mut() = old.decor().clone();
            }
            table.insert(key, toml_edit::Item::Value(replacement));
        }
    }
    Ok(())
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

fn patch_properties(current: &[u8], settings: &Map<String, Value>) -> Result<Vec<u8>> {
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

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn setup() -> Result<PathBuf> {
        let path = std::env::temp_dir().join(format!(
            "nixrinth-config-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&path)?;
        Ok(path)
    }

    fn declaration(format: Format, settings: Value) -> ConfigFile {
        ConfigFile {
            format,
            settings: settings.as_object().unwrap().clone(),
            initial_settings: Map::new(),
        }
    }

    #[test]
    fn json_merges_objects_replaces_arrays_and_leaves_matching_bytes_alone() -> Result<()> {
        let dir = setup()?;
        let path = dir.join("nested/mod.json");
        let file = declaration(
            Format::Json,
            json!({"general":{"enabled":true}, "list":[1,2], "optional":null}),
        );
        patch_file(&path, &file)?;
        fs::write(
            &path,
            r#"{"general":{"enabled":false,"other":42},"list":[9],"untouched":true}"#,
        )?;
        patch_file(&path, &file)?;
        assert_eq!(
            serde_json::from_slice::<Value>(&fs::read(&path)?)?,
            json!({"general":{"enabled":true,"other":42}, "list":[1,2], "optional":null, "untouched":true})
        );
        let compact = r#"{"general":{"enabled":true,"other":42},"list":[1,2],"optional":null}"#;
        fs::write(&path, compact)?;
        let modified = fs::metadata(&path)?.modified()?;
        patch_file(&path, &file)?;
        assert_eq!(fs::read_to_string(&path)?, compact);
        assert_eq!(fs::metadata(&path)?.modified()?, modified);
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn json_initial_settings_seed_missing_files_without_managing_them_later() -> Result<()> {
        let dir = setup()?;
        let path = dir.join("config/clicker.json");
        let mut file = declaration(Format::Json, json!({"hudConfig": {"enabled": true}}));
        file.initial_settings = json!({
            "leftClick": {"active": false, "cpt": 0},
            "hudConfig": {"enabled": false, "location": "top-left"}
        })
        .as_object()
        .unwrap()
        .clone();
        patch_file(&path, &file)?;
        assert_eq!(
            serde_json::from_slice::<Value>(&fs::read(&path)?)?,
            json!({
                "leftClick": {"active": false, "cpt": 0},
                "hudConfig": {"enabled": true, "location": "top-left"}
            })
        );
        fs::write(
            &path,
            r#"{"leftClick":{"active":true,"cpt":5},"hudConfig":{"enabled":false,"location":"bottom-right"}}"#,
        )?;
        patch_file(&path, &file)?;
        assert_eq!(
            serde_json::from_slice::<Value>(&fs::read(&path)?)?,
            json!({
                "leftClick": {"active": true, "cpt": 5},
                "hudConfig": {"enabled": true, "location": "bottom-right"}
            })
        );
        // Initial settings do not refill values removed from an existing file.
        fs::write(&path, r#"{"hudConfig":{"enabled":true}}"#)?;
        patch_file(&path, &file)?;
        assert_eq!(
            fs::read_to_string(&path)?,
            r#"{"hudConfig":{"enabled":true}}"#
        );
        fs::write(&path, "invalid JSON")?;
        assert!(patch_file(&path, &file).is_err());
        assert_eq!(fs::read_to_string(&path)?, "invalid JSON");
        file.settings.clear();
        let files = BTreeMap::from([("new.json".into(), file)]);
        patch(&dir, &files)?;
        assert!(dir.join("config/new.json").is_file());
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn json5_patches_unquoted_keys_preserving_unmanaged_values_and_matching_bytes() -> Result<()> {
        let dir = setup()?;
        let path = dir.join("config/quick_hotkeys.json5");
        let file = declaration(Format::Json5, json!({"autoSwapEnabled": false}));
        let original = "// mod config\n{ autoSwapEnabled: false, other: ['minecraft:elytra'], }\n";
        fs::create_dir(dir.join("config"))?;
        fs::write(&path, original)?;
        patch_file(&path, &file)?;
        assert_eq!(fs::read_to_string(&path)?, original);
        let changed = declaration(Format::Json5, json!({"autoSwapEnabled": true}));
        patch_file(&path, &changed)?;
        assert_eq!(
            json5::from_str::<Value>(&fs::read_to_string(&path)?)?,
            json!({"autoSwapEnabled": true, "other": ["minecraft:elytra"]})
        );
        fs::write(&path, "{ autoSwapEnabled: ")?;
        assert!(patch_file(&path, &changed).is_err());
        assert_eq!(fs::read_to_string(&path)?, "{ autoSwapEnabled: ");
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn toml_preserves_comments_tables_inline_tables_and_array_values() -> Result<()> {
        let dir = setup()?;
        let path = dir.join("mod.toml");
        fs::write(&path, "# header\ninline = { enabled = false, other = 42 } # inline\n[general] # table\nenabled = false # keep comment\nother = 'unchanged'\nlist = [9]\n")?;
        let file = declaration(
            Format::Toml,
            json!({"inline":{"enabled":true,"nested":{"new":1}}, "general":{"enabled":true,"list":[{"name":"new"}]}}),
        );
        patch_file(&path, &file)?;
        let output = fs::read_to_string(&path)?;
        assert!(output.contains("# header"));
        assert!(output.contains("# inline"));
        assert!(output.contains("[general] # table"));
        assert!(output.contains("enabled = true # keep comment"));
        assert!(output.contains("other = 'unchanged'"));
        let doc = output.parse::<toml_edit::DocumentMut>()?;
        assert_eq!(doc["inline"]["other"].as_integer(), Some(42));
        assert_eq!(doc["inline"]["nested"]["new"].as_integer(), Some(1));
        let modified = fs::metadata(&path)?.modified()?;
        patch_file(&path, &file)?;
        assert_eq!(fs::read_to_string(&path)?, output);
        assert_eq!(fs::metadata(&path)?.modified()?, modified);
        // Also exercise creating tables and arrays in a missing file.
        patch_file(&dir.join("new.toml"), &file)?;
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn properties_handles_java_escaping_duplicates_continuations_and_crlf() -> Result<()> {
        let current = b"# keep comment\\\r\nuntouched : hello\\\r\n  world\r\nescaped\\ key = old\r\nescaped\\ key: duplicate\r\nunicode=\\u00e9\r\nraw=\xe9\r\n";
        let settings = json!({"escaped key":"new\nvalue", "unicode":"é", "new:key":" leading 😀"});
        let output = patch_properties(current, settings.as_object().unwrap())?;
        assert!(output.starts_with(b"# keep comment\\\r\nuntouched : hello\\\r\n  world\r\n"));
        assert!(output
            .windows(b"unicode=\\u00e9\r\nraw=\xe9\r\n".len())
            .any(|part| part == b"unicode=\\u00e9\r\nraw=\xe9\r\n"));
        let parsed = output
            .split_inclusive(|byte| *byte == b'\n')
            .filter_map(|line| crate::properties::parse_entry(line).transpose())
            .collect::<Result<BTreeMap<_, _>>>()?;
        assert_eq!(parsed["escaped key"], "new\nvalue");
        assert_eq!(parsed["new:key"], " leading 😀");
        assert!(output
            .windows(b"untouched : hello\\\r\n  world\r\n".len())
            .any(|part| part == b"untouched : hello\\\r\n  world\r\n"));
        assert_eq!(
            patch_properties(&output, settings.as_object().unwrap())?,
            output
        );
        let appended =
            patch_properties(b"old=value\\", json!({"new":"value"}).as_object().unwrap())?;
        assert!(appended.ends_with(b"\n\nnew=value\n"));
        Ok(())
    }

    #[test]
    fn reports_invalid_files_preserves_bytes_and_continues_other_files() -> Result<()> {
        let dir = setup()?;
        fs::create_dir(dir.join("config"))?;
        let files = BTreeMap::from([
            (
                "bad.json".into(),
                declaration(Format::Json, json!({"enabled":true})),
            ),
            (
                "bad.toml".into(),
                declaration(Format::Toml, json!({"enabled":true})),
            ),
            (
                "bad.properties".into(),
                declaration(Format::Properties, json!({"enabled":true})),
            ),
            (
                "good.json".into(),
                declaration(Format::Json, json!({"enabled":true})),
            ),
        ]);
        for (name, bytes) in [
            ("bad.json", "[]"),
            ("bad.toml", "[broken"),
            ("bad.properties", "bad=\\uZZZZ"),
        ] {
            fs::write(dir.join("config").join(name), bytes)?;
        }
        let error = patch(&dir, &files).unwrap_err().to_string();
        for (name, bytes) in [
            ("bad.json", "[]"),
            ("bad.toml", "[broken"),
            ("bad.properties", "bad=\\uZZZZ"),
        ] {
            assert!(error.contains(name));
            assert_eq!(fs::read_to_string(dir.join("config").join(name))?, bytes);
        }
        assert!(dir.join("config/good.json").exists());
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn validates_paths_conflicts_and_format_value_constraints() {
        let file = || declaration(Format::Json, json!({"enabled":true}));
        for name in [
            "",
            "/absolute",
            "../outside",
            "nested/../outside",
            "./mod.json",
            "nested//mod.json",
            "nested/",
        ] {
            assert!(
                validate(&BTreeMap::from([(name.into(), file())]), &BTreeMap::new()).is_err(),
                "{name}"
            );
        }
        let files = BTreeMap::from([("mod.json".into(), file())]);
        assert!(validate(
            &files,
            &BTreeMap::from([("config/mod.json".into(), PathBuf::new())])
        )
        .is_err());
        assert!(validate(
            &BTreeMap::from([
                ("nested".into(), file()),
                ("nested/mod.json".into(), file())
            ]),
            &BTreeMap::new()
        )
        .is_err());
        for (format, value) in [
            (Format::Toml, json!({"bad":[null]})),
            (Format::Properties, json!({"bad":{"nested":true}})),
            (Format::Properties, json!({"bad":null})),
        ] {
            assert!(validate(
                &BTreeMap::from([("mod".into(), declaration(format, value))]),
                &BTreeMap::new()
            )
            .is_err());
        }
    }
}
