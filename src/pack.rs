use crate::{
    config::{safe_path, Instance},
    fsutil::temporary_path,
    modrinth::ResolvedProject,
    Result,
};
use anyhow::{anyhow, Context};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, HashSet},
    fs,
    io::{self, Write},
    path::Path,
};
use zip::{write::SimpleFileOptions, ZipWriter};

pub(crate) fn generate(
    instance: &Instance,
    versions: &BTreeMap<String, ResolvedProject>,
    dest: &Path,
    digest: &str,
) -> Result<()> {
    let (files, names) = index_files(versions)?;
    validate_overrides(instance, &names)?;
    let index = json!({
        "game": "minecraft",
        "formatVersion": 1,
        "name": format!("Nixrinth | {}", instance.name),
        "versionId": format!("nixrinth-{}", &digest[..16]),
        "files": files,
        "dependencies": index_dependencies(instance)
    });
    write_archive(instance, &index, dest)
}

fn index_files(
    versions: &BTreeMap<String, ResolvedProject>,
) -> Result<(Vec<Value>, HashSet<String>)> {
    let mut files = Vec::new();
    let mut names = HashSet::new();
    for resolved in versions.values() {
        let version = &resolved.version;
        let file = version
            .files
            .iter()
            .find(|file| file.primary)
            .or_else(|| version.files.first())
            .context("Modrinth version has no file")?;
        let destination = format!("{}/{}", resolved.kind.directory(), file.filename);
        if !file.filename.ends_with(resolved.kind.extension())
            || file.filename.contains('/')
            || file.filename.contains('\\')
            || file.filename == "."
            || file.filename == ".."
            || !file.url.starts_with("https://")
            || !names.insert(destination.clone())
        {
            return Err(anyhow!(
                "invalid or duplicate Modrinth content file: {}",
                file.filename
            ));
        }
        let sha512 = file
            .hashes
            .get("sha512")
            .context("Modrinth file has no sha512")?;
        let sha1 = file
            .hashes
            .get("sha1")
            .context("Modrinth file has no sha1")?;
        files.push(json!({
            "path": destination,
            "hashes": {"sha512": sha512, "sha1": sha1},
            "downloads": [&file.url], "fileSize": file.size,
            "env": {"client": "required", "server": "unsupported"}
        }));
    }
    files.sort_by(|a, b| a["path"].as_str().cmp(&b["path"].as_str()));
    Ok((files, names))
}

fn validate_overrides(instance: &Instance, names: &HashSet<String>) -> Result<()> {
    for name in instance.files.keys() {
        safe_path(name)?;
        if names.contains(name) {
            return Err(anyhow!("override conflicts with Modrinth mod: {name}"));
        }
    }
    Ok(())
}

fn index_dependencies(instance: &Instance) -> serde_json::Map<String, Value> {
    let mut dependencies = serde_json::Map::new();
    dependencies.insert("minecraft".into(), json!(instance.game_version));
    if let Some(version) = &instance.loader_version {
        let loader = match instance.loader.as_str() {
            "fabric" => "fabric-loader",
            "quilt" => "quilt-loader",
            "forge" => "forge",
            "neoforge" => "neoforge",
            _ => unreachable!(),
        };
        dependencies.insert(loader.into(), json!(version));
    }
    dependencies
}

fn write_archive(instance: &Instance, index: &Value, dest: &Path) -> Result<()> {
    let tmp = temporary_path(dest)?;
    let result = (|| -> Result<()> {
        let out = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&tmp)?;
        let mut archive = ZipWriter::new(out);
        archive.start_file("modrinth.index.json", SimpleFileOptions::default())?;
        archive.write_all(&serde_json::to_vec_pretty(index)?)?;
        if let Some(icon) = &instance.icon {
            archive.start_file("icon.png", SimpleFileOptions::default())?;
            io::copy(&mut fs::File::open(icon)?, &mut archive)?;
        }
        for (name, source) in &instance.files {
            archive.start_file(format!("overrides/{name}"), SimpleFileOptions::default())?;
            io::copy(&mut fs::File::open(source)?, &mut archive)?;
        }
        archive.finish()?;
        fs::rename(&tmp, dest)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        config::ModChoice,
        modrinth::{ProjectKind, ResolvedProject, Version, VersionFile},
    };
    use serde_json::Value;
    use std::{
        io::Read,
        time::{SystemTime, UNIX_EPOCH},
    };

    #[test]
    fn generates_pack_with_mods_and_overrides() -> Result<()> {
        let dir = std::env::temp_dir().join(format!(
            "nixrinth-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir(&dir)?;
        let config_file = dir.join("iris.properties");
        fs::write(&config_file, "shaderPack=none")?;
        let icon = dir.join("instance.png");
        let icon_bytes: [u8; 70] = [
            137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1,
            8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84, 120, 156, 99, 248, 207,
            192, 240, 31, 0, 5, 0, 1, 255, 137, 153, 61, 29, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66,
            96, 130,
        ];
        fs::write(&icon, icon_bytes)?;
        let mut instance = Instance {
            path: None,
            name: "Fabric Nix".into(),
            icon: Some(icon.clone()),
            game_version: "26.3".into(),
            loader: "fabric".into(),
            loader_version: Some("0.20.1".into()),
            mods: BTreeMap::from([(
                "sodium".into(),
                ModChoice {
                    project: "sodium".into(),
                    version: None,
                    version_id: None,
                },
            )]),
            shaderpacks: BTreeMap::from([(
                "example-shader".into(),
                ModChoice {
                    project: "example-shader".into(),
                    version: None,
                    version_id: None,
                },
            )]),
            resourcepacks: BTreeMap::from([(
                "example-resource".into(),
                ModChoice {
                    project: "example-resource".into(),
                    version: None,
                    version_id: None,
                },
            )]),
            files: BTreeMap::from([("config/iris.properties".into(), config_file)]),
            options: BTreeMap::new(),
            config: BTreeMap::new(),
            symlinks: BTreeMap::new(),
        };
        crate::config::validate(&instance)?;
        let initial_digest = crate::config::instance_digest(&instance)?;
        let version = Version {
            project_id: "AANobbMI".into(),
            dependencies: vec![],
            files: vec![VersionFile {
                filename: "sodium.jar".into(),
                url: "https://example.test/sodium.jar".into(),
                hashes: BTreeMap::from([
                    ("sha512".into(), "a".repeat(128)),
                    ("sha1".into(), "b".repeat(40)),
                ]),
                size: 12,
                primary: true,
            }],
        };
        let archive_version = |project: &str, filename: &str| Version {
            project_id: project.into(),
            dependencies: vec![],
            files: vec![VersionFile {
                filename: filename.into(),
                url: format!("https://example.test/{filename}"),
                hashes: BTreeMap::from([
                    ("sha512".into(), "a".repeat(128)),
                    ("sha1".into(), "b".repeat(40)),
                ]),
                size: 12,
                primary: true,
            }],
        };
        let versions = BTreeMap::from([
            (
                "AANobbMI".into(),
                ResolvedProject {
                    version,
                    kind: ProjectKind::Mod,
                },
            ),
            (
                "shader".into(),
                ResolvedProject {
                    version: archive_version("shader", "example-shader.zip"),
                    kind: ProjectKind::Shaderpack,
                },
            ),
            (
                "resource".into(),
                ResolvedProject {
                    version: archive_version("resource", "example-resource.zip"),
                    kind: ProjectKind::Resourcepack,
                },
            ),
        ]);
        let output = dir.join("pack.mrpack");
        generate(&instance, &versions, &output, &"0".repeat(64))?;
        let mut zip = zip::ZipArchive::new(fs::File::open(&output)?)?;
        let index: Value = serde_json::from_reader(zip.by_name("modrinth.index.json")?)?;
        assert_eq!(index["dependencies"]["fabric-loader"], "0.20.1");
        assert_eq!(index["name"], "Nixrinth | Fabric Nix");
        assert_eq!(index["files"][0]["path"], "mods/sodium.jar");
        assert_eq!(
            index["files"][1]["path"],
            "resourcepacks/example-resource.zip"
        );
        assert_eq!(index["files"][2]["path"], "shaderpacks/example-shader.zip");
        let mut packed_icon = Vec::new();
        zip.by_name("icon.png")?.read_to_end(&mut packed_icon)?;
        assert_eq!(packed_icon, icon_bytes);
        let mut contents = String::new();
        zip.by_name("overrides/config/iris.properties")?
            .read_to_string(&mut contents)?;
        assert_eq!(contents, "shaderPack=none");
        instance
            .files
            .insert("shaderpacks/example-shader.zip".into(), icon.clone());
        assert!(generate(
            &instance,
            &versions,
            &dir.join("conflict.mrpack"),
            &"0".repeat(64)
        )
        .is_err());
        instance.files.remove("shaderpacks/example-shader.zip");
        fs::write(&icon, b"\x89PNG\r\n\x1a\nupdated icon")?;
        assert_ne!(initial_digest, crate::config::instance_digest(&instance)?);
        fs::write(&icon, b"<svg></svg>")?;
        assert!(crate::config::validate(&instance).is_err());
        assert!(safe_path("config/../saves/world").is_err());
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
