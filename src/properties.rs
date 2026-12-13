//! Java properties codec. Raw files use ISO-8859-1; non-ASCII values written
//! here use UTF-16 Unicode escapes, independent of the platform's encoding.
use crate::Result;
use anyhow::{anyhow, Context};

fn whitespace(byte: u8) -> bool {
    matches!(byte, b' ' | b'\t' | b'\x0c')
}

pub(crate) fn parse_entry(raw: &[u8]) -> Result<Option<(String, String)>> {
    let mut logical = Vec::new();
    let mut index = 0;
    let mut first = true;
    while index < raw.len() {
        let start = index;
        while index < raw.len() && !matches!(raw[index], b'\r' | b'\n') {
            index += 1;
        }
        let mut line = &raw[start..index];
        if index < raw.len() {
            let cr = raw[index] == b'\r';
            index += 1;
            if cr && raw.get(index) == Some(&b'\n') {
                index += 1;
            }
        }
        line = &line[line
            .iter()
            .position(|byte| !whitespace(*byte))
            .unwrap_or(line.len())..];
        if first && (line.is_empty() || matches!(line.first(), Some(b'#' | b'!'))) {
            return Ok(None);
        }
        first = false;
        let continued = line.iter().rev().take_while(|byte| **byte == b'\\').count() % 2 == 1;
        if continued {
            line = &line[..line.len() - 1];
        }
        logical.extend(line);
        if !continued {
            break;
        }
    }
    if first {
        return Ok(None);
    }
    let mut end = 0;
    while end < logical.len() {
        match logical[end] {
            b'\\' => end = (end + 2).min(logical.len()),
            byte if whitespace(byte) || matches!(byte, b'=' | b':') => break,
            _ => end += 1,
        }
    }
    let mut value_start = end;
    while logical
        .get(value_start)
        .is_some_and(|byte| whitespace(*byte))
    {
        value_start += 1;
    }
    if matches!(logical.get(value_start), Some(b'=' | b':')) {
        value_start += 1;
    }
    while logical
        .get(value_start)
        .is_some_and(|byte| whitespace(*byte))
    {
        value_start += 1;
    }
    Ok(Some((
        decode(&logical[..end])?,
        decode(&logical[value_start..])?,
    )))
}

fn decode(bytes: &[u8]) -> Result<String> {
    let mut units = Vec::new();
    let mut index = 0;
    while index < bytes.len() {
        let byte = bytes[index];
        index += 1;
        if byte != b'\\' {
            units.push(u16::from(byte));
            continue;
        }
        let escaped = *bytes.get(index).context("incomplete properties escape")?;
        index += 1;
        units.push(match escaped {
            b't' => u16::from(b'\t'),
            b'n' => u16::from(b'\n'),
            b'r' => u16::from(b'\r'),
            b'f' => u16::from(b'\x0c'),
            b'u' => {
                let hex = bytes
                    .get(index..index + 4)
                    .context("incomplete properties Unicode escape")?;
                let hex = std::str::from_utf8(hex)?;
                if !hex.bytes().all(|byte| byte.is_ascii_hexdigit()) {
                    return Err(anyhow!("invalid properties Unicode escape"));
                }
                index += 4;
                u16::from_str_radix(hex, 16)?
            }
            other => u16::from(other),
        });
    }
    Ok(String::from_utf16(&units)?)
}

fn encode(text: &str, key: bool, output: &mut Vec<u8>) {
    for (index, unit) in text.encode_utf16().enumerate() {
        match unit {
            9 => output.extend(b"\\t"),
            10 => output.extend(b"\\n"),
            12 => output.extend(b"\\f"),
            13 => output.extend(b"\\r"),
            32 if key || index == 0 => output.extend(b"\\ "),
            33 | 35 | 58 | 61 | 92 => {
                output.push(b'\\');
                output.push(unit as u8);
            }
            32..=126 => output.push(unit as u8),
            other => output.extend(format!("\\u{other:04x}").as_bytes()),
        }
    }
}

pub(crate) fn write_entry(output: &mut Vec<u8>, key: &str, value: &str, newline: &[u8]) {
    encode(key, true, output);
    output.push(b'=');
    encode(value, false, output);
    output.extend(newline);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_java_syntax_and_utf16_escapes() -> Result<()> {
        for (raw, key, value) in [
            (
                b"  key \\ value :  text".as_slice(),
                "key",
                " value :  text",
            ),
            (
                b"escaped\\ key\\:part = \\ leading\\ntext",
                "escaped key:part",
                " leading\ntext",
            ),
            (b"key:one\\\r\n  two", "key", "onetwo"),
            (b"key=\\uD83D\\uDE00", "key", "😀"),
            (b"key=\xe9", "key", "é"),
            (b"no-value", "no-value", ""),
            (b"=empty-key", "", "empty-key"),
            (b"key=\\z", "key", "z"),
        ] {
            assert_eq!(parse_entry(raw)?, Some((key.into(), value.into())));
        }
        assert_eq!(parse_entry(b"  # ignored\\")?, None);
        assert_eq!(parse_entry(b"\t\x0c")?, None);
        assert!(parse_entry(b"key=\\uZZZZ").is_err());
        assert!(parse_entry(b"key=\\uD83D").is_err());
        Ok(())
    }

    #[test]
    fn writes_portable_ascii_with_surrogate_pairs() -> Result<()> {
        let mut output = Vec::new();
        write_entry(&mut output, "spaced key:=", " leading é😀\n\\", b"\r\n");
        assert_eq!(
            output,
            b"spaced\\ key\\:\\==\\ leading \\u00e9\\ud83d\\ude00\\n\\\\\r\n"
        );
        assert_eq!(
            parse_entry(&output)?,
            Some(("spaced key:=".into(), " leading é😀\n\\".into()))
        );
        Ok(())
    }
}
