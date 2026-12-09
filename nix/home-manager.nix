{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixrinth;
  instanceType = lib.types.submodule (
    { name, ... }: {
      options = {
        name = lib.mkOption {
          type = lib.types.str;
          default = name;
          description = "Launcher display name; used when creating the instance.";
        };
        pack = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = "Existing exported .mrpack file.";
        };
        packwiz = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = "Packwiz project directory containing pack.toml.";
        };
      };
    }
  );
  manifest = pkgs.writeText "nixrinth-instances.json" (
    builtins.toJSON {
      inherit (cfg) settings;
      instances = lib.mapAttrs (_: instance: {
        inherit (instance) name;
        pack = if instance.pack == null then null else toString instance.pack;
        packwiz = if instance.packwiz == null then null else toString instance.packwiz;
      }) cfg.instances;
    }
  );
in
{
  options.programs.nixrinth = {
    enable = lib.mkEnableOption "declarative Modrinth instance baselines";
    package = lib.mkOption {
      type = lib.types.package;
      description = "Package providing the nixrinth reconciler.";
    };
    cliPackage = lib.mkOption {
      type = lib.types.package;
      description = "Package providing the modrinth-cli executable (from modrinth-test).";
    };
    packwizPackage = lib.mkOption {
      type = lib.types.package;
      default = pkgs.packwiz;
      description = "Package providing packwiz for exporting project directories.";
    };
    instances = lib.mkOption {
      type = lib.types.attrsOf instanceType;
      default = { };
      description = "Managed instance baselines; removing a declaration does not delete the launcher instance.";
    };
    settings = lib.mkOption {
      type = lib.types.attrsOf ((pkgs.formats.json { }).type);
      default = { };
      description = "Top-level launcher settings to keep in sync. Undeclared settings are left alone.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = lib.mapAttrsToList (key: instance: {
      assertion = (instance.pack == null) != (instance.packwiz == null);
      message = "programs.nixrinth.instances.${key}: set exactly one of pack or packwiz";
    }) cfg.instances;

    home.packages = [
      cfg.package
      cfg.packwizPackage
    ];

    systemd.user.services.nixrinth = {
      Unit.Description = "Reconcile Modrinth instance baselines";
      Service = {
        Type = "oneshot";
        ExecStart = lib.escapeShellArgs [
          (lib.getExe' cfg.package "nixrinth")
          "--config"
          (toString manifest)
          "--cli"
          (lib.getExe' cfg.cliPackage "modrinth-cli")
          "--packwiz"
          (lib.getExe' cfg.packwizPackage "packwiz")
        ];
      };
    };
    systemd.user.timers.nixrinth = {
      Unit.Description = "Retry Modrinth baseline reconciliation";
      Timer = {
        OnStartupSec = "2min";
        OnUnitActiveSec = "5min";
        Unit = "nixrinth.service";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
