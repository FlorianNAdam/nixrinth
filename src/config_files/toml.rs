use super::{ConfigFile, ConfigFormat};
use crate::Result;
use anyhow::{anyhow, Context};
use serde_json::{Map, Value};

pub(super) static TOML: &'static dyn ConfigFormat = &TomlFormat;

struct TomlFormat;

impl ConfigFormat for TomlFormat {
    fn validate_settings(&self, settings: &Map<String, Value>) -> Result<()> {
        for value in settings.values() {
            toml_value(value)?;
        }
        Ok(())
    }

    fn render(&self, current: Option<&[u8]>, file: &ConfigFile) -> Result<Option<Vec<u8>>> {
        let text = std::str::from_utf8(current.unwrap_or_default())?;
        let mut document = text.parse::<toml_edit::DocumentMut>()?;
        merge_toml(document.as_table_mut(), &file.settings)?;
        Ok(Some(document.to_string().into_bytes()))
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
