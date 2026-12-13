use crate::{config::OptionValue, pack::temporary_path, Result};
use anyhow::anyhow;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    io::ErrorKind,
    path::Path,
};

pub(crate) fn patch(instance_dir: &Path, options: &BTreeMap<String, OptionValue>) -> Result<()> {
    if options.is_empty() {
        return Ok(());
    }
    let file = instance_dir.join("options.txt");
    let current = match fs::read_to_string(&file) {
        Ok(text) => text,
        Err(error) if error.kind() == ErrorKind::NotFound => String::new(),
        Err(error) => {
            return Err(anyhow!("failed to read {}: {error}", file.display()));
        }
    };
    let newline = if current.contains("\r\n") {
        "\r\n"
    } else {
        "\n"
    };
    let mut lines = current
        .lines()
        .map(|line| line.trim_end_matches('\r').to_owned())
        .collect::<Vec<_>>();
    let mut seen = BTreeSet::new();
    for line in &mut lines {
        let Some((key, _)) = line.split_once(':') else {
            continue;
        };
        let key = key.to_owned();
        let Some(value) = options.get(&key) else {
            continue;
        };
        *line = format!("{key}:{}", value.as_text());
        seen.insert(key);
    }
    for (key, value) in options {
        if !seen.contains(key) {
            lines.push(format!("{key}:{}", value.as_text()));
        }
    }
    let mut output = lines.join(newline);
    if !output.is_empty() {
        output.push_str(newline);
    }
    if output == current {
        return Ok(());
    }
    let tmp = temporary_path(&file)?;
    fs::write(&tmp, output)?;
    fs::rename(&tmp, &file)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn setup() -> Result<std::path::PathBuf> {
        let dir = std::env::temp_dir().join(format!(
            "nixrinth-options-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&dir)?;
        Ok(dir)
    }

    fn options(entries: &[(&str, OptionValue)]) -> BTreeMap<String, OptionValue> {
        entries
            .iter()
            .map(|(key, value)| ((*key).to_string(), value.clone()))
            .collect()
    }

    #[test]
    fn creates_file_and_appends_missing_keys() -> Result<()> {
        let dir = setup()?;
        patch(
            &dir,
            &options(&[
                ("renderDistance", OptionValue::Integer(12)),
                ("ao", OptionValue::Bool(true)),
            ]),
        )?;
        assert_eq!(
            fs::read_to_string(dir.join("options.txt"))?,
            "ao:true\nrenderDistance:12\n"
        );
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn replaces_declared_keys_and_preserves_everything_else() -> Result<()> {
        let dir = setup()?;
        fs::write(
            dir.join("options.txt"),
            "fov:80\nrenderDistance:4\nkey_key.attack:key.mouse.left\n",
        )?;
        patch(
            &dir,
            &options(&[
                ("renderDistance", OptionValue::Integer(16)),
                ("ao", OptionValue::Bool(false)),
            ]),
        )?;
        assert_eq!(
            fs::read_to_string(dir.join("options.txt"))?,
            "fov:80\nrenderDistance:16\nkey_key.attack:key.mouse.left\nao:false\n"
        );
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn writes_lists_as_json_arrays_and_floats_as_numbers() -> Result<()> {
        let dir = setup()?;
        patch(
            &dir,
            &options(&[
                (
                    "resourcePacks",
                    OptionValue::List(vec!["vanilla".into(), "fabric".into()]),
                ),
                ("gamma", OptionValue::Float(1.0)),
            ]),
        )?;
        assert_eq!(
            fs::read_to_string(dir.join("options.txt"))?,
            "gamma:1.0\nresourcePacks:[\"vanilla\",\"fabric\"]\n"
        );
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn preserves_crlf_and_accepts_colons_in_values() -> Result<()> {
        let dir = setup()?;
        fs::write(dir.join("options.txt"), "lastServer:old\r\nfov:80\r\n")?;
        patch(
            &dir,
            &options(&[("lastServer", OptionValue::Text("example.test:25565".into()))]),
        )?;
        assert_eq!(
            fs::read_to_string(dir.join("options.txt"))?,
            "lastServer:example.test:25565\r\nfov:80\r\n"
        );
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
