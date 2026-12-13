use super::{ConfigFile, ConfigFormat};
use crate::Result;
use anyhow::anyhow;
use serde_json::{Map, Value};

pub(super) static JSON: &'static dyn ConfigFormat = &JsonFormat;
pub(super) static JSON5: &'static dyn ConfigFormat = &Json5Format;

struct JsonFormat;

impl ConfigFormat for JsonFormat {
    fn supports_initial_settings(&self) -> bool {
        true
    }

    fn render(&self, current: Option<&[u8]>, file: &ConfigFile) -> Result<Option<Vec<u8>>> {
        render_json(current, file, |bytes| Ok(serde_json::from_slice(bytes)?))
    }
}

struct Json5Format;

impl ConfigFormat for Json5Format {
    fn supports_initial_settings(&self) -> bool {
        true
    }

    fn render(&self, current: Option<&[u8]>, file: &ConfigFile) -> Result<Option<Vec<u8>>> {
        render_json(current, file, |bytes| {
            Ok(json5::from_str(std::str::from_utf8(bytes)?)?)
        })
    }
}

fn render_json(
    current: Option<&[u8]>,
    file: &ConfigFile,
    parse: impl Fn(&[u8]) -> Result<Value>,
) -> Result<Option<Vec<u8>>> {
    let mut value = match current {
        Some(bytes) => parse(bytes)?,
        None => Value::Object(file.initial_settings.clone()),
    };
    if !value.is_object() {
        return Err(anyhow!("existing JSON/JSON5 config must contain an object"));
    }
    let before = value.clone();
    merge_json(&mut value, &Value::Object(file.settings.clone()));
    if current.is_some() && value == before {
        return Ok(None);
    }
    let mut bytes = serde_json::to_vec_pretty(&value)?;
    bytes.push(b'\n');
    Ok(Some(bytes))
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
