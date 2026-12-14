use super::marker::{write_marker, Marker, MARKER};
use super::*;
use crate::config::{Instance, ModChoice, OptionValue};
use crate::symlinks::Link;
use serde_json::Value;
use std::{
    os::unix::fs::symlink,
    time::{SystemTime, UNIX_EPOCH},
};

fn setup() -> Result<PathBuf> {
    let dir = std::env::temp_dir().join(format!(
        "nixrinth-reconcile-{}-{}",
        std::process::id(),
        SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos()
    ));
    fs::create_dir(&dir)?;
    let fixtures = Path::new(env!("CARGO_MANIFEST_DIR")).join("src/test-fixtures");
    symlink(fixtures.join("reconcile-curl.sh"), dir.join("curl"))?;
    symlink(fixtures.join("cli.sh"), dir.join("cli"))?;
    Ok(dir)
}

fn instance(name: &str) -> Instance {
    Instance {
        name: name.into(),
        path: None,
        icon: None,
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
        shaderpacks: BTreeMap::new(),
        resourcepacks: BTreeMap::new(),
        files: BTreeMap::new(),
        options: BTreeMap::new(),
        config: BTreeMap::new(),
        symlinks: BTreeMap::new(),
    }
}

fn config(name: &str, prune: bool) -> Config {
    Config {
        prune,
        settings: BTreeMap::new(),
        instances: BTreeMap::from([("fabric".into(), instance(name))]),
    }
}

fn marker(dir: &Path) -> Result<Marker> {
    Ok(serde_json::from_slice(&fs::read(
        dir.join("instances/id-1").join(MARKER),
    )?)?)
}

#[test]
fn uses_declared_path_without_a_runtime_registry_and_rejects_path_changes() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let mut config = config("Fabric Nix", false);
    config.instances.get_mut("fabric").unwrap().path = Some(dir.join("instances/id-1"));
    run(&config, &dir, cli, curl)?;
    assert!(fs::read_to_string(dir.join("calls"))?.contains("--path id-1"));
    assert!(!dir.join("instances.json").exists());
    let digest = marker(&dir)?.digest;
    let wrong_path = dir.join("other");
    fs::create_dir(&wrong_path)?;
    config.instances.get_mut("fabric").unwrap().path = Some(wrong_path);
    config.instances.get_mut("fabric").unwrap().name = "Changed".into();
    assert!(run(&config, &dir, cli, curl).is_err());
    assert_eq!(marker(&dir)?.digest, digest);
    assert!(!fs::read_to_string(dir.join("calls"))?.contains("instances update"));
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn corrects_drifted_instance_name_without_updating_pack() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let config = config("Fabric Nix", false);
    run(&config, &dir, cli, curl)?;
    let digest = marker(&dir)?.digest;
    fs::write(dir.join("instance-name"), "Nixrinth | Fabric Nix")?;
    fs::write(dir.join("calls"), "")?;
    run(&config, &dir, cli, curl)?;
    assert_eq!(fs::read_to_string(dir.join("instance-name"))?, "Fabric Nix");
    assert_eq!(marker(&dir)?.digest, digest);
    let calls = fs::read_to_string(dir.join("calls"))?;
    assert!(calls.contains("instances edit id-1 --name Fabric Nix"));
    assert!(!calls.contains("instances update"));
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn reapplies_declared_name_after_pack_update_renames_instance() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let mut config = config("Fabric Nix", false);
    run(&config, &dir, cli, curl)?;
    config.instances.get_mut("fabric").unwrap().name = "Custom".into();
    fs::write(dir.join("calls"), "")?;
    run(&config, &dir, cli, curl)?;
    assert_eq!(fs::read_to_string(dir.join("instance-name"))?, "Custom");
    let calls = fs::read_to_string(dir.join("calls"))?;
    assert!(calls.contains("instances update"));
    assert!(calls.contains("instances edit id-1 --name Custom"));
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn reconciles_links_without_pack_updates_and_preserves_ownership_across_updates() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let mut config = config("Fabric Nix", false);
    // Create with an old-style marker, then introduce link declarations.
    run(&config, &dir, cli, curl)?;
    let initial_digest = marker(&dir)?.digest;
    let destination = dir.join("shared/main/saves");
    let shared_file = dir.join("shared/main/servers.dat");
    config
        .instances
        .get_mut("fabric")
        .unwrap()
        .symlinks
        .insert("servers.dat".into(), Link::File(shared_file.clone()));
    config
        .instances
        .get_mut("fabric")
        .unwrap()
        .symlinks
        .insert("saves".into(), Link::Directory(destination.clone()));
    run(&config, &dir, cli, curl)?;
    assert_eq!(marker(&dir)?.digest, initial_digest);
    assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
    fs::write(destination.join("world"), "data")?;
    fs::write(dir.join("instances/id-1/servers.dat"), "servers")?;
    let next = dir.join("shared/modded/saves");
    let instance = config.instances.get_mut("fabric").unwrap();
    instance
        .symlinks
        .insert("saves".into(), Link::Directory(next.clone()));
    instance.name = "Renamed".into();
    run(&config, &dir, cli, curl)?;
    assert_ne!(marker(&dir)?.digest, initial_digest);
    assert_eq!(marker(&dir)?.symlinks["saves"], next);
    assert_eq!(fs::read_link(dir.join("instances/id-1/saves"))?, next);
    assert_eq!(marker(&dir)?.symlinks["servers.dat"], shared_file);
    config.instances.get_mut("fabric").unwrap().symlinks.clear();
    run(&config, &dir, cli, curl)?;
    assert!(marker(&dir)?.symlinks.is_empty());
    assert!(fs::symlink_metadata(dir.join("instances/id-1/saves")).is_err());
    assert_eq!(fs::read_to_string(destination.join("world"))?, "data");
    assert!(next.is_dir());
    assert_eq!(fs::read_to_string(shared_file)?, "servers");
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn instance_removal_keeps_shared_storage_with_and_without_pruning() -> Result<()> {
    for prune in [false, true] {
        let dir = setup()?;
        let cli = dir.join("cli");
        let curl = dir.join("curl");
        let cli = cli.to_str().context("non-UTF8 test path")?;
        let curl = curl.to_str().context("non-UTF8 test path")?;
        let mut config = config("Fabric Nix", prune);
        let destination = dir.join("shared/saves");
        let shared_file = dir.join("shared/servers.dat");
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .symlinks
            .insert("servers.dat".into(), Link::File(shared_file.clone()));
        config
            .instances
            .get_mut("fabric")
            .unwrap()
            .symlinks
            .insert("saves".into(), Link::Directory(destination.clone()));
        run(&config, &dir, cli, curl)?;
        fs::write(destination.join("world"), "data")?;
        fs::write(dir.join("instances/id-1/servers.dat"), "servers")?;
        config.instances.clear();
        run(&config, &dir, cli, curl)?;
        assert_eq!(fs::read_to_string(destination.join("world"))?, "data");
        assert_eq!(fs::read_to_string(shared_file)?, "servers");
        assert_eq!(dir.join("instances/id-1").exists(), !prune);
        assert!(fs::symlink_metadata(dir.join("instances/id-1/saves")).is_err());
        assert!(fs::symlink_metadata(dir.join("instances/id-1/servers.dat")).is_err());
        fs::remove_dir_all(dir)?;
    }
    Ok(())
}

#[test]
fn validates_link_destinations_and_managed_path_conflicts() -> Result<()> {
    let mut instance = instance("Fabric Nix");
    for name in [
        "",
        "/absolute",
        "../outside",
        "nested//saves",
        "saves/",
        "options.txt",
        ".nixrinth.json",
    ] {
        for link in [
            Link::Directory(PathBuf::from("/storage")),
            Link::File(PathBuf::from("/storage")),
        ] {
            instance.symlinks = BTreeMap::from([(name.into(), link)]);
            assert!(validate(&instance).is_err(), "accepted {name:?}");
        }
    }
    instance.symlinks =
        BTreeMap::from([("saves".into(), Link::Directory(PathBuf::from("relative")))]);
    assert!(validate(&instance).is_err());
    instance.symlinks = BTreeMap::from([
        ("saves".into(), Link::Directory(PathBuf::from("/storage"))),
        ("saves/nested".into(), Link::File(PathBuf::from("/other"))),
    ]);
    assert!(validate(&instance).is_err());
    instance.symlinks.remove("saves/nested");
    assert!(validate(&instance).is_ok());
    Ok(())
}

#[test]
fn creates_once_and_keeps_old_marker_after_failed_update() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    fs::write(dir.join("noise"), "")?;
    let mut config = config("Fabric Nix", false);
    run(&config, &dir, cli, curl)?;
    let initial = marker(&dir)?;
    run(&config, &dir, cli, curl)?;
    assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
    config.instances.get_mut("fabric").unwrap().name = "Renamed".into();
    fs::write(dir.join("fail"), "update")?;
    assert!(run(&config, &dir, cli, curl).is_err());
    assert_eq!(marker(&dir)?.digest, initial.digest);
    assert!(!dir.join("state.json").exists());
    fs::remove_file(dir.join("fail"))?;
    run(&config, &dir, cli, curl)?;
    assert_ne!(marker(&dir)?.digest, initial.digest);
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn applies_other_instances_after_one_fails() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let config = Config {
        prune: false,
        settings: BTreeMap::new(),
        instances: BTreeMap::from([
            ("first".into(), instance("First")),
            ("second".into(), instance("Second")),
        ]),
    };
    fs::write(dir.join("fail"), "First")?;
    assert!(run(&config, &dir, cli, curl).is_err());
    assert_eq!(marker(&dir)?.key, "second");
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn patches_options_without_reinstalling_or_overwriting_other_keys() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let mut config = config("Fabric Nix", false);
    config
        .instances
        .get_mut("fabric")
        .unwrap()
        .options
        .insert("renderDistance".into(), OptionValue::Integer(12));
    run(&config, &dir, cli, curl)?;
    let file = dir.join("instances/id-1/options.txt");
    assert_eq!(fs::read_to_string(&file)?, "renderDistance:12\n");
    fs::write(&file, "renderDistance:4\nfov:80\n")?;
    config
        .instances
        .get_mut("fabric")
        .unwrap()
        .options
        .insert("renderDistance".into(), OptionValue::Integer(16));
    run(&config, &dir, cli, curl)?;
    assert_eq!(fs::read_to_string(&file)?, "renderDistance:16\nfov:80\n");
    assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn reconciles_config_without_pack_updates_and_keeps_removed_settings() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let mut config = config("Fabric Nix", false);
    let declaration = |value| crate::config_files::ConfigFile {
        format: crate::config_files::Format::Json,
        initial_settings: serde_json::Map::new(),
        settings: serde_json::from_value(serde_json::json!({"general": {"enabled": value}}))
            .unwrap(),
    };
    config
        .instances
        .get_mut("fabric")
        .unwrap()
        .config
        .insert("mod.json".into(), declaration(true));
    run(&config, &dir, cli, curl)?;
    let initial_digest = marker(&dir)?.digest;
    let file = dir.join("instances/id-1/config/mod.json");
    fs::write(&file, r#"{"general":{"enabled":true,"other":42}}"#)?;
    config
        .instances
        .get_mut("fabric")
        .unwrap()
        .config
        .insert("mod.json".into(), declaration(false));
    run(&config, &dir, cli, curl)?;
    assert_eq!(
        serde_json::from_slice::<Value>(&fs::read(&file)?)?,
        serde_json::json!({"general":{"enabled":false,"other":42}})
    );
    assert_eq!(marker(&dir)?.digest, initial_digest);
    assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 3);
    fs::write(&file, r#"{"general":{"enabled":true,"other":42}}"#)?;
    run(&config, &dir, cli, curl)?;
    assert_eq!(
        serde_json::from_slice::<Value>(&fs::read(&file)?)?,
        serde_json::json!({"general":{"enabled":false,"other":42}})
    );
    assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 4);
    config.instances.get_mut("fabric").unwrap().config.clear();
    let before = fs::read(&file)?;
    run(&config, &dir, cli, curl)?;
    assert_eq!(fs::read(&file)?, before);
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn reports_when_listing_fails() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    fs::write(dir.join("fail"), "list")?;
    assert!(run(&config("Fabric Nix", true), &dir, cli, curl).is_err());
    assert!(!dir.join("instances/id-1").exists());
    assert_eq!(fs::read_to_string(dir.join("calls"))?, "instances list\n");
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn waits_for_launcher_to_release_its_lock() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    fs::write(dir.join("launcher-running"), "")?;
    run(&config("Fabric Nix", false), &dir, cli, curl)?;
    assert!(dir.join("instances/id-1").exists());
    assert_eq!(fs::read_to_string(dir.join("calls"))?.lines().count(), 4);
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn prunes_and_recreates_when_a_declaration_key_changes() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let path = dir.join("instances/id-1");
    fs::create_dir_all(&path)?;
    write_marker(&path, "old", "digest")?;
    run(&config("Fabric Nix", true), &dir, cli, curl)?;
    assert_eq!(marker(&dir)?.key, "fabric");
    fs::remove_dir_all(dir)?;
    Ok(())
}

#[test]
fn reports_or_prunes_instances_that_are_no_longer_declared() -> Result<()> {
    let dir = setup()?;
    let cli = dir.join("cli");
    let curl = dir.join("curl");
    let cli = cli.to_str().context("non-UTF8 test path")?;
    let curl = curl.to_str().context("non-UTF8 test path")?;
    let path = dir.join("instances/id-1");
    fs::create_dir_all(&path)?;
    write_marker(&path, "old", "digest")?;
    let mut config = config("Fabric Nix", false);
    config.instances.clear();
    run(&config, &dir, cli, curl)?;
    assert!(path.is_dir());
    config.prune = true;
    run(&config, &dir, cli, curl)?;
    assert!(!path.exists());
    fs::remove_dir_all(dir)?;
    Ok(())
}
