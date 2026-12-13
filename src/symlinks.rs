use crate::{config::Instance, fsutil::temporary_path, Result};
use anyhow::{anyhow, Context};
use serde::{Deserialize, Serialize};
use std::{
    collections::BTreeMap,
    fs,
    io::ErrorKind,
    os::unix::fs::symlink,
    path::{Path, PathBuf},
};

#[derive(Clone, Deserialize, Serialize)]
#[serde(tag = "kind", content = "destination", rename_all = "snake_case")]
pub(crate) enum Link {
    Directory(PathBuf),
    File(PathBuf),
}

impl Link {
    fn destination(&self) -> &Path {
        match self {
            Self::Directory(path) | Self::File(path) => path,
        }
    }
}

pub(crate) fn relative_path(name: &str) -> Result<()> {
    if name
        .split('/')
        .any(|part| part.is_empty() || part == "." || part == "..")
    {
        return Err(anyhow!("invalid link path: {name:?}"));
    }
    Ok(())
}

pub(crate) fn validate(instance: &Instance) -> Result<()> {
    let protected = instance
        .files
        .keys()
        .cloned()
        .chain(instance.config.keys().map(|name| format!("config/{name}")))
        .chain(["options.txt".into(), ".nixrinth.json".into()])
        .collect::<Vec<_>>();
    for (name, link) in &instance.symlinks {
        relative_path(name)?;
        if !link.destination().is_absolute() {
            return Err(anyhow!("link {name}: destination must be absolute"));
        }
        let path = Path::new(name);
        if protected
            .iter()
            .any(|other| overlaps(path, Path::new(other)))
            || instance
                .symlinks
                .keys()
                .any(|other| other != name && overlaps(path, Path::new(other)))
        {
            return Err(anyhow!(
                "link {name}: overlaps another link or managed file"
            ));
        }
    }
    Ok(())
}

fn overlaps(a: &Path, b: &Path) -> bool {
    a.starts_with(b) || b.starts_with(a)
}

// Inspect each parent without following links into other storage.
fn parents(root: &Path, name: &str, create: bool) -> Result<bool> {
    relative_path(name)?;
    let mut path = root.to_path_buf();
    for part in Path::new(name)
        .parent()
        .into_iter()
        .flat_map(Path::components)
    {
        path.push(part);
        match fs::symlink_metadata(&path) {
            Ok(metadata) if metadata.is_dir() => {}
            Ok(_) => {
                return Err(anyhow!(
                    "{}: link parent is not a real directory",
                    path.display()
                ))
            }
            Err(error) if error.kind() == ErrorKind::NotFound => {
                if create {
                    fs::create_dir(&path)?;
                } else {
                    return Ok(false);
                }
            }
            Err(error) => return Err(error.into()),
        }
    }
    Ok(true)
}

pub(crate) fn reconcile(
    root: &Path,
    declared: &BTreeMap<String, Link>,
    owned: &mut BTreeMap<String, PathBuf>,
) -> Result<()> {
    let mut failures = Vec::new();
    for (name, destination) in owned.clone() {
        if declared.contains_key(&name) {
            continue;
        }
        let result = (|| -> Result<()> {
            if parents(root, &name, false)? {
                let path = root.join(&name);
                match fs::symlink_metadata(&path) {
                    Ok(metadata)
                        if metadata.is_symlink() && fs::read_link(&path)? == destination =>
                    {
                        fs::remove_file(path)?;
                    }
                    Ok(_) => {
                        return Err(anyhow!(
                            "previously managed link was replaced; leaving it untouched"
                        ))
                    }
                    Err(error) if error.kind() == ErrorKind::NotFound => {}
                    Err(error) => return Err(error.into()),
                }
            }
            owned.remove(&name);
            Ok(())
        })();
        if let Err(error) = result {
            failures.push(format!("link {name}: {error}"));
        }
    }
    for (name, link) in declared {
        let result = install(root, name, link, owned.get(name));
        match result {
            Ok(()) => {
                owned.insert(name.clone(), link.destination().to_path_buf());
            }
            Err(error) => failures.push(format!("link {name}: {error}")),
        }
    }
    if failures.is_empty() {
        Ok(())
    } else {
        Err(anyhow!("{}", failures.join("; ")))
    }
}

fn install(root: &Path, name: &str, link: &Link, previous: Option<&PathBuf>) -> Result<()> {
    let destination = link.destination();
    let file = matches!(link, Link::File(_));
    parents(root, name, true)?;
    if !destination.is_absolute() {
        return Err(anyhow!("destination must be absolute"));
    }
    let path = root.join(name);
    let existing = match fs::symlink_metadata(&path) {
        Ok(metadata) => Some(metadata),
        Err(error) if error.kind() == ErrorKind::NotFound => None,
        Err(error) => return Err(error.into()),
    };
    let mut matching = false;
    if let Some(metadata) = &existing {
        if metadata.is_symlink() {
            let current = fs::read_link(&path)?;
            matching = current == destination;
            if !matching && previous != Some(&current) {
                return Err(anyhow!("unexpected symlink; leaving it untouched"));
            }
        } else if previous.is_some() {
            return Err(anyhow!(
                "previously managed link was replaced; leaving it untouched"
            ));
        } else if file || !metadata.is_dir() || fs::read_dir(&path)?.next().is_some() {
            return Err(anyhow!(
                "instance path contains data; move it to {}, then remove the instance path and retry",
                destination.display()
            ));
        }
    }
    // Reject destinations inside the instance (including aliases) to avoid loops
    // and ensure deleting an instance cannot delete its shared storage.
    let root = fs::canonicalize(root)?;
    let mut ancestor = destination.to_path_buf();
    while !ancestor.exists() {
        if !ancestor.pop() {
            return Err(anyhow!("destination has no existing ancestor"));
        }
    }
    if fs::canonicalize(&ancestor)?.starts_with(&root) {
        return Err(anyhow!("destination must be outside the instance"));
    }
    if file {
        match fs::metadata(destination) {
            Ok(metadata) if metadata.is_file() => {}
            Ok(_) => return Err(anyhow!("destination must be a regular file")),
            Err(error) if error.kind() == ErrorKind::NotFound => {}
            Err(error) => return Err(error.into()),
        }
        fs::create_dir_all(destination.parent().context("destination has no parent")?)?;
    } else {
        fs::create_dir_all(destination)?;
    }
    if destination.exists() && overlaps(&root, &fs::canonicalize(destination)?) {
        return Err(anyhow!(
            "destination must not contain or be inside the instance"
        ));
    }
    if matching {
        return Ok(());
    }
    if existing.as_ref().is_some_and(|metadata| metadata.is_dir()) {
        fs::remove_dir(&path)?;
    }
    let temporary = temporary_path(&path)?;
    symlink(destination, &temporary)?;
    if let Err(error) = fs::rename(&temporary, &path) {
        let _ = fs::remove_file(temporary);
        return Err(error.into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn setup() -> Result<PathBuf> {
        let dir = std::env::temp_dir().join(format!(
            "nixrinth-links-{}-{}",
            std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
        ));
        fs::create_dir_all(dir.join("instance"))?;
        Ok(dir)
    }

    #[test]
    fn shared_files_initialize_through_links_and_preserve_data() -> Result<()> {
        let dir = setup()?;
        let root = dir.join("instance");
        let destination = dir.join("shared/main/servers.dat");
        let mut files = BTreeMap::from([("servers.dat".into(), Link::File(destination.clone()))]);
        let mut owned = BTreeMap::new();
        let dirs = BTreeMap::new();
        reconcile(&root, &files, &mut owned)?;
        assert!(destination.parent().unwrap().is_dir());
        assert!(!destination.exists());
        fs::write(root.join("servers.dat"), "server data")?;
        assert_eq!(fs::read_to_string(&destination)?, "server data");
        owned.clear();
        reconcile(&root, &files, &mut owned)?;
        assert_eq!(owned["servers.dat"], destination);
        let next = dir.join("shared/other/servers.dat");
        fs::create_dir_all(next.parent().unwrap())?;
        fs::write(&next, "other servers")?;
        files.insert("servers.dat".into(), Link::File(next.clone()));
        reconcile(&root, &files, &mut owned)?;
        assert_eq!(
            fs::read_to_string(root.join("servers.dat"))?,
            "other servers"
        );
        reconcile(&root, &dirs, &mut owned)?;
        assert!(owned.is_empty());
        assert!(fs::symlink_metadata(root.join("servers.dat")).is_err());
        assert_eq!(fs::read_to_string(&destination)?, "server data");
        assert_eq!(fs::read_to_string(&next)?, "other servers");
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn shared_files_reject_conflicts_and_invalid_destinations() -> Result<()> {
        let dir = setup()?;
        let root = dir.join("instance");
        let destination = dir.join("shared/servers.dat");
        let files = BTreeMap::from([("servers.dat".into(), Link::File(destination.clone()))]);
        let mut owned = BTreeMap::new();
        fs::write(root.join("servers.dat"), "local data")?;
        assert!(reconcile(&root, &files, &mut owned).is_err());
        assert_eq!(fs::read_to_string(root.join("servers.dat"))?, "local data");
        fs::remove_file(root.join("servers.dat"))?;
        symlink(dir.join("modrinth/servers.dat"), root.join("servers.dat"))?;
        assert!(reconcile(&root, &files, &mut owned).is_err());
        assert_eq!(
            fs::read_link(root.join("servers.dat"))?,
            dir.join("modrinth/servers.dat")
        );
        fs::remove_file(root.join("servers.dat"))?;
        fs::create_dir_all(&destination)?;
        assert!(reconcile(&root, &files, &mut owned).is_err());
        assert!(owned.is_empty());
        assert!(fs::symlink_metadata(root.join("servers.dat")).is_err());
        for destination in [root.join("new.dat"), dir.clone()] {
            let files = BTreeMap::from([("servers.dat".into(), Link::File(destination))]);
            assert!(reconcile(&root, &files, &mut owned).is_err());
        }
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn creates_adopts_retargets_and_removes_without_deleting_data() -> Result<()> {
        let dir = setup()?;
        let root = dir.join("instance");
        let destination = dir.join("shared/main/saves");
        let mut declared = BTreeMap::from([("saves".into(), Link::Directory(destination.clone()))]);
        let mut owned = BTreeMap::new();
        fs::create_dir(root.join("saves"))?;
        reconcile(&root, &declared, &mut owned)?;
        assert!(destination.is_dir());
        assert_eq!(fs::read_link(root.join("saves"))?, destination);
        fs::write(destination.join("world"), "world data")?;
        owned.clear();
        reconcile(&root, &declared, &mut owned)?;
        assert_eq!(owned["saves"], destination);
        let next = dir.join("shared/modded/saves");
        declared.insert("saves".into(), Link::Directory(next.clone()));
        reconcile(&root, &declared, &mut owned)?;
        assert_eq!(fs::read_link(root.join("saves"))?, next);
        reconcile(&root, &BTreeMap::new(), &mut owned)?;
        assert!(owned.is_empty());
        assert!(fs::symlink_metadata(root.join("saves")).is_err());
        assert_eq!(fs::read_to_string(destination.join("world"))?, "world data");
        assert!(next.is_dir());
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn preserves_conflicts_and_records_successful_links() -> Result<()> {
        let dir = setup()?;
        let root = dir.join("instance");
        fs::create_dir(root.join("saves"))?;
        fs::write(root.join("saves/world"), "existing")?;
        let declared = BTreeMap::from([
            ("saves".into(), Link::Directory(dir.join("shared/saves"))),
            (
                "screenshots".into(),
                Link::Directory(dir.join("shared/screenshots")),
            ),
        ]);
        let mut owned = BTreeMap::new();
        assert!(reconcile(&root, &declared, &mut owned).is_err());
        assert_eq!(owned.len(), 1);
        assert_eq!(fs::read_to_string(root.join("saves/world"))?, "existing");
        fs::remove_file(root.join("screenshots"))?;
        symlink(dir.join("user-choice"), root.join("screenshots"))?;
        assert!(reconcile(&root, &declared, &mut owned).is_err());
        assert!(reconcile(&root, &BTreeMap::new(), &mut owned).is_err());
        assert_eq!(
            fs::read_link(root.join("screenshots"))?,
            dir.join("user-choice")
        );
        fs::remove_file(root.join("screenshots"))?;
        fs::create_dir(root.join("screenshots"))?;
        assert!(reconcile(&root, &declared, &mut owned).is_err());
        assert!(root.join("screenshots").is_dir());
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn does_not_follow_link_parents_or_link_back_into_the_instance() -> Result<()> {
        let dir = setup()?;
        let root = dir.join("instance");
        let external = dir.join("external");
        fs::create_dir(&external)?;
        symlink(&external, root.join("parent"))?;
        let declared =
            BTreeMap::from([("parent/nested".into(), Link::Directory(dir.join("shared")))]);
        let mut owned = BTreeMap::new();
        assert!(reconcile(&root, &declared, &mut owned).is_err());
        assert!(!external.join("nested").exists());
        owned = BTreeMap::from([("parent/nested".into(), dir.join("shared"))]);
        assert!(reconcile(&root, &BTreeMap::new(), &mut owned).is_err());
        symlink(&root, dir.join("alias"))?;
        for destination in [root.join("new"), dir.join("alias/new"), dir.clone()] {
            let declared = BTreeMap::from([("saves".into(), Link::Directory(destination))]);
            assert!(reconcile(&root, &declared, &mut BTreeMap::new()).is_err());
            assert!(fs::symlink_metadata(root.join("saves")).is_err());
        }
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
