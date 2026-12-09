{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixrinth;
  fileType = lib.types.either lib.types.path lib.types.package;
  keybindingType =
    (lib.types.nullOr (lib.types.either lib.types.str (lib.types.attrsOf keybindingType)))
    // {
      description = "key identifier, null, or nested keybindings";
    };
  flattenKeybindings =
    bindings:
    let
      flatten =
        prefix: acc: attrs:
        lib.foldlAttrs (
          acc: name: value:
          let
            path = prefix ++ [ name ];
            key = lib.concatStringsSep "." path;
          in
          if lib.isAttrs value then
            flatten path acc value
          else if builtins.hasAttr key acc then
            throw "nixrinth: duplicate flattened keybinding ${key}"
          else
            acc // { "${key}" = value; }
        ) acc attrs;
    in
    flatten [ ] { } bindings;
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
          type = lib.types.nullOr (lib.types.either fileType lib.types.str);
          default = "${pkgs.nixos-icons}/share/icons/hicolor/1024x1024/apps/nix-snowflake.png";
          description = "PNG icon file or store path for the launcher instance and generated local modpack.";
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
        shaderpacks = lib.mkOption {
          type = lib.types.attrsOf modType;
          default = { };
          description = "Modrinth shaderpacks installed into shaderpacks/; versions are selected for Iris.";
        };
        resourcepacks = lib.mkOption {
          type = lib.types.attrsOf modType;
          default = { };
          description = "Modrinth resourcepacks installed into resourcepacks/.";
        };
        options = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.oneOf [
              lib.types.bool
              lib.types.int
              lib.types.float
              lib.types.str
              (lib.types.listOf lib.types.str)
            ]
          );
          default = { };
          description = "Minecraft options.txt entries; lists are written as JSON arrays, and declared keys are patched on every reconciliation while all other options are preserved.";
        };
        keybindings = lib.mkOption {
          type = lib.types.attrsOf keybindingType;
          default = { };
          description = "Minecraft keybindings, using full binding names such as key.forward and unquoted key identifiers as values. Nested attribute names are joined with dots. Use null to unbind a key (key.keyboard.unknown). Each name is prefixed with key_ in options.txt. Duplicate flattened names and collisions with options are rejected.";
          example = lib.literalExpression ''
            {
              key.forward = "key.keyboard.w";
              key.jump = "key.keyboard.space";
              key.attack = "key.mouse.left";
              key.sprint = null;
            }
          '';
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
      inherit (cfg) prune settings;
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
        shaderpacks = lib.mapAttrs (_: pack: {
          inherit (pack) project version;
          version_id = pack.versionId;
        }) instance.shaderpacks;
        resourcepacks = lib.mapAttrs (_: pack: {
          inherit (pack) project version;
          version_id = pack.versionId;
        }) instance.resourcepacks;
        options =
          let
            keybindings = lib.mapAttrs' (
              name: value:
              lib.nameValuePair "key_${name}" (if value == null then "key.keyboard.unknown" else value)
            ) (flattenKeybindings instance.keybindings);
            collisions = builtins.attrNames (builtins.intersectAttrs instance.options keybindings);
          in
          if collisions != [ ] then
            throw "nixrinth: options and keybindings define the same keys: ${lib.concatStringsSep ", " collisions}"
          else
            instance.options // keybindings;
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
      description = "Managed instances; removing a declaration does not delete the launcher instance unless prune is enabled.";
    };
    prune = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Delete instances marked as managed by nixrinth when their declaration is removed. Destructive: also deletes their worlds and configuration.";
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
        ++ lib.concatLists (
          lib.mapAttrsToList
            (
              category: projects:
              lib.mapAttrsToList (projectName: project: {
                assertion = project.version == null || project.versionId == null;
                message = "programs.nixrinth.instances.${key}.${category}.${projectName}: set version or versionId, not both";
              }) projects
            )
            {
              inherit (instance) mods shaderpacks resourcepacks;
            }
        )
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
