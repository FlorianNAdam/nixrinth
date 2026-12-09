{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixrinth;
  fileType = lib.types.either lib.types.path lib.types.package;
  modType = lib.types.submodule (
    { name, ... }: {
      options = {
        project = lib.mkOption {
          type = lib.types.str;
          default = name;
          description = "Modrinth project slug or ID; defaults to the attribute name.";
        };
        versionId = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional pinned Modrinth version ID for ambiguous version numbers.";
        };
        version = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional Modrinth version number, matched among compatible releases.";
        };
      };
    }
  );
  instanceType = lib.types.submodule (
    { name, ... }: {
      options = {
        name = lib.mkOption {
          type = lib.types.str;
          default = name;
          description = "Launcher display name; used when creating the instance.";
        };
        icon = lib.mkOption {
          type = lib.types.nullOr fileType;
          default = null;
          description = "PNG icon for the launcher instance and generated local modpack.";
        };
        gameVersion = lib.mkOption {
          type = lib.types.str;
          description = "Minecraft version for this instance.";
        };
        loader = lib.mkOption {
          type = lib.types.enum [
            "vanilla"
            "fabric"
            "forge"
            "quilt"
            "neoforge"
          ];
          default = "vanilla";
          description = "Mod loader.";
        };
        loaderVersion = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Pinned mod-loader version, when applicable.";
        };
        mods = lib.mkOption {
          type = lib.types.attrsOf modType;
          default = { };
          description = "Top-level Modrinth projects; required dependencies are resolved automatically.";
        };
        files = lib.mkOption {
          type = lib.types.attrsOf fileType;
          default = { };
          description = "Local mods and baseline config, shaderpack and resourcepack files, relative to the instance root.";
        };
      };
    }
  );
  manifest = pkgs.writeText "nixrinth-instances.json" (
    builtins.toJSON {
      inherit (cfg) settings;
      instances = lib.mapAttrs (_: instance: {
        inherit (instance) name loader;
        icon = if instance.icon == null then null else toString instance.icon;
        game_version = instance.gameVersion;
        loader_version = instance.loaderVersion;
        mods = lib.mapAttrs (_: mod: {
          inherit (mod) project;
          inherit (mod) version;
          version_id = mod.versionId;
        }) instance.mods;
        files = lib.mapAttrs (_: source: toString source) instance.files;
      }) cfg.instances;
    }
  );
in
{
  options.programs.nixrinth = {
    enable = lib.mkEnableOption "Nix-managed Modrinth instances and settings";
    package = lib.mkOption {
      type = lib.types.package;
      description = "Package providing the nixrinth reconciler.";
    };
    cliPackage = lib.mkOption {
      type = lib.types.package;
      description = "Package providing modrinth-cli (from modrinth-test).";
    };
    instances = lib.mkOption {
      type = lib.types.attrsOf instanceType;
      default = { };
      description = "Managed instances; removing a declaration does not delete the launcher instance.";
    };
    settings = lib.mkOption {
      type = lib.types.attrsOf ((pkgs.formats.json { }).type);
      default = { };
      description = "Top-level launcher settings to keep in sync. Undeclared settings are left alone.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = lib.concatLists (
      lib.mapAttrsToList (
        key: instance:
        [
          {
            assertion = (instance.loader == "vanilla") == (instance.loaderVersion == null);
            message = "programs.nixrinth.instances.${key}: a non-vanilla loader requires loaderVersion; vanilla must omit it";
          }
        ]
        ++ lib.mapAttrsToList (modName: mod: {
          assertion = mod.version == null || mod.versionId == null;
          message = "programs.nixrinth.instances.${key}.mods.${modName}: set version or versionId, not both";
        }) instance.mods
      ) cfg.instances
    );

    home.packages = [ cfg.package ];

    systemd.user.services.nixrinth = {
      Unit.Description = "Reconcile Modrinth instances and settings";
      Service = {
        Type = "oneshot";
        ExecStart = lib.escapeShellArgs [
          (lib.getExe' cfg.package "nixrinth")
          "--config"
          (toString manifest)
          "--cli"
          (lib.getExe' cfg.cliPackage "modrinth-cli")
          "--curl"
          (lib.getExe' pkgs.curl "curl")
        ];
      };
    };
    systemd.user.timers.nixrinth = {
      Unit.Description = "Retry Modrinth reconciliation";
      Timer = {
        OnStartupSec = "2min";
        OnUnitActiveSec = "5min";
        Unit = "nixrinth.service";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
