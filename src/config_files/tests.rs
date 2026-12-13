use super::properties::patch_properties;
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
    let appended = patch_properties(b"old=value\\", json!({"new":"value"}).as_object().unwrap())?;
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
