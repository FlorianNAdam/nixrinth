{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixrinth;
  minecraft = import ./minecraft-options.nix { inherit lib; };
  relativePath =
    path: lib.all (part: part != "" && part != "." && part != "..") (lib.splitString "/" path);
  overlaps = a: b: a == b || lib.hasPrefix "${a}/" b || lib.hasPrefix "${b}/" a;
  resolvedLinks =
    instance:
    lib.mapAttrs
      (_: destination: {
        kind = "directory";
        inherit destination;
      })
      (
        instance.symlinks
        // lib.mapAttrs (path: group: "${cfg.sharedDirectory}/${group}/${path}") instance.sharedDirs
      )
    // lib.mapAttrs (path: group: {
      kind = "file";
      destination = "${cfg.sharedDirectory}/${group}/${path}";
    }) instance.sharedFiles;
  fileType = lib.types.either lib.types.path lib.types.package;
  configFileType = lib.types.submodule (
    { config, ... }: {
      options = {
        format = lib.mkOption {
          type = lib.types.enum [
            "json"
            "toml"
            "properties"
          ];
          description = "Config file syntax; selected explicitly rather than inferred from the filename.";
        };
        settings = lib.mkOption {
          type = lib.types.attrsOf (
            if config.format == "properties" then
              lib.types.oneOf [
                lib.types.bool
                lib.types.int
                lib.types.float
                lib.types.str
              ]
            else if config.format == "toml" then
              (pkgs.formats.toml { }).type
            else
              (pkgs.formats.json { }).type
          );
          default = { };
          description = "Freeform values to enforce. Objects/tables merge recursively; arrays replace whole values. Properties keys are flat. Removing a declaration leaves its existing value alone.";
        };
      };
    }
  );
  modType = lib.types.coercedTo lib.types.str (version: { inherit version; }) (
    lib.types.submodule (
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
    )
  );
  instanceType = lib.types.submodule (
    { name, config, ... }: {
      options = {
        directory = lib.mkOption {
          type = lib.types.str;
          default = name;
          description = "Exact directory name below instancesDirectory. Defaults to the declaration key, independently of the display name. For existing instances, set this to their current folder name; directories are never moved automatically.";
        };
        path = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "${cfg.instancesDirectory}/${config.directory}";
          description = "Absolute instance-root path derived from instancesDirectory and directory.";
        };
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
          description = "Top-level Modrinth projects; required dependencies are resolved automatically. A string is shorthand for { version = \"...\"; }, with the project defaulting to the attribute name.";
        };
        shaderpacks = lib.mkOption {
          type = lib.types.attrsOf modType;
          default = { };
          description = "Modrinth shaderpacks installed into shaderpacks/; versions are selected for Iris. A string is shorthand for { version = \"...\"; }.";
        };
        resourcepacks = lib.mkOption {
          type = lib.types.attrsOf modType;
          default = { };
          description = "Modrinth resourcepacks installed into resourcepacks/. A string is shorthand for { version = \"...\"; }.";
        };
        options = lib.mkOption {
          type = minecraft.optionsType;
          default = { };
          description = "Typed vanilla Minecraft settings, with names and encodings based on Java 26.3. Only explicitly declared settings are managed. Use extraOptions for raw or version-specific entries.";
        };
        keybindings = lib.mkOption {
          type = minecraft.keybindingsType;
          default = { };
          description = "Vanilla Minecraft keybindings (Java 26.3), using action names without the key. prefix, such as forward or debug.reloadChunk. Omitted bindings remain unmanaged; null unbinds an action. Use full input identifiers such as key.keyboard.w. Nested and quoted flat binding names are supported. Use extraKeybindings for mod bindings.";
          example = lib.literalExpression ''
            {
              forward = "key.keyboard.w";
              jump = "key.keyboard.space";
              attack = "key.mouse.left";
              sprint = null;
            }
          '';
        };
        extraOptions = lib.mkOption {
          type = minecraft.extraOptionsType;
          default = { };
          description = "Raw options.txt entries for mods or other Minecraft versions. Strings are written verbatim (include any required JSON quotes); lists are JSON arrays. Duplicate output keys across options, keybindings, extraOptions and extraKeybindings are rejected.";
        };
        extraKeybindings = lib.mkOption {
          type = minecraft.extraKeybindingsType;
          default = { };
          description = "Additional keybindings, using full binding names without the key_ file prefix. Nested attribute names are joined with dots. Values are written verbatim; null writes key.keyboard.unknown. Duplicate flattened names are rejected.";
          example = lib.literalExpression ''
            {
              gui.xaero_open_map = "key.keyboard.o";
              iris.keybind.reload = null;
            }
          '';
        };
        files = lib.mkOption {
          type = lib.types.attrsOf fileType;
          default = { };
          description = "Local mods and baseline config, shaderpack and resourcepack files, relative to the instance root.";
        };
        sharedDirs = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            saves = "main";
            screenshots = "default";
          };
          description = "Instance-relative directories to share. Values are single-component group names; destinations are sharedDirectory/<group>/<path>. Missing destinations are created. Existing empty directories are replaced; nonempty directories and unexpected links are preserved and reported. Removing an entry removes its unchanged managed link, never its destination data.";
        };
        sharedFiles = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            "command_history.txt" = "default";
            "servers.dat" = "main";
          };
          description = "Instance-relative mutable files to share. Values are single-component group names; destinations are sharedDirectory/<group>/<path>. Destination parent directories are created, but missing files are left for the game to initialize through the link. Existing local files and unexpected links are preserved and reported. Existing destinations must be regular files. Removing an entry removes its unchanged managed link, never its destination data. Paths must not overlap other links or managed files.";
        };
        symlinks = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            screenshots = "/storage/minecraft/screenshots";
          };
          description = "Instance-relative directory paths to link to absolute mutable destinations. Uses the same creation, conflict and removal behavior as sharedDirs. Paths must not overlap sharedDirs, sharedFiles or other managed files.";
        };
        config = lib.mkOption {
          type = lib.types.attrsOf configFileType;
          default = { };
          description = "Files relative to the instance config/ directory. Declared settings are reconciled on every run, preserving undeclared settings and files. Missing files are created; empty settings do nothing. Invalid existing files are left untouched and reported. JSON formatting may change; TOML and properties preserve unrelated formatting and comments. Paths must not overlap files overrides.";
          example = lib.literalExpression ''
            {
              "sodium-options.json" = {
                format = "json";
                settings.quality.weather_quality = "FAST";
              };
              "example.toml" = {
                format = "toml";
                settings.general.enabled = true;
              };
              "iris.properties" = {
                format = "properties";
                settings.enableShaders = true;
              };
            }
          '';
        };
      };
    }
  );
  manifest = pkgs.writeText "nixrinth-instances.json" (
    builtins.toJSON {
      inherit (cfg) prune settings;
      instances = lib.mapAttrs (_: instance: {
        inherit (instance)
          name
          path
          loader
          config
          ;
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
        options = minecraft.encode instance;
        files = lib.mapAttrs (_: source: toString source) instance.files;
        symlinks = resolvedLinks instance;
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
      description = "Package providing modrinth-cli.";
    };
    appPackage = lib.mkOption {
      type = lib.types.package;
      default = pkgs.modrinth-app;
      defaultText = lib.literalExpression "pkgs.modrinth-app";
      description = "Modrinth App launcher package to install.";
    };
    instances = lib.mkOption {
      type = lib.types.attrsOf instanceType;
      default = { };
      description = "Managed instances; removing a declaration does not delete the launcher instance unless prune is enabled.";
    };
    instancesDirectory = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.dataHome}/ModrinthApp/profiles";
      description = "Absolute Modrinth profiles directory. Must match the launcher's storage location.";
    };
    instancePaths = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      readOnly = true;
      default = lib.mapAttrs (_: instance: instance.path) cfg.instances;
      description = "Nix-generated mapping of declaration keys to instance paths, suitable for services.xaero-sync.instances.";
    };
    sharedDirectory = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.stateHome}/nixrinth/shared";
      description = "Absolute root for sharedDirs and sharedFiles storage. Contains persistent user data and is never deleted by nixrinth.";
    };
    prune = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Delete instances marked as managed by nixrinth when their declaration is removed. Destructive: also deletes their local worlds and configuration. Symlink destinations and sharedDirs/sharedFiles storage are retained.";
    };
    settings = lib.mkOption {
      type = lib.types.attrsOf ((pkgs.formats.json { }).type);
      default = { };
      description = "Top-level launcher settings to keep in sync. Undeclared settings are left alone.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "/" cfg.instancesDirectory;
        message = "programs.nixrinth.instancesDirectory must be absolute";
      }
      {
        assertion =
          lib.length (lib.unique (builtins.attrValues cfg.instancePaths))
          == lib.length (builtins.attrNames cfg.instances);
        message = "programs.nixrinth instances must use distinct directories";
      }
      {
        assertion = lib.hasPrefix "/" cfg.sharedDirectory;
        message = "programs.nixrinth.sharedDirectory must be absolute";
      }
    ]
    ++ lib.concatLists (
      lib.mapAttrsToList (
        key: instance:
        [
          {
            assertion =
              relativePath instance.directory
              && !(lib.hasInfix "/" instance.directory)
              && !(lib.hasSuffix "." instance.directory)
              && !(lib.hasSuffix " " instance.directory)
              && builtins.match ".*[\\\\?*:'\"|<>!\n\r\t].*" instance.directory == null;
            message = "programs.nixrinth.instances.${key}.directory must be a single directory name without reserved characters or trailing dots/spaces";
          }
          {
            assertion = (instance.loader == "vanilla") == (instance.loaderVersion == null);
            message = "programs.nixrinth.instances.${key}: a non-vanilla loader requires loaderVersion; vanilla must omit it";
          }
        ]
        ++
          lib.concatMap
            (
              kind:
              lib.mapAttrsToList (path: group: {
                assertion = relativePath group && !(lib.hasInfix "/" group);
                message = "programs.nixrinth.instances.${key}.${kind}.${path}: group must be a single path component";
              }) instance.${kind}
            )
            [
              "sharedDirs"
              "sharedFiles"
            ]
        ++ lib.mapAttrsToList (path: link: {
          assertion =
            let
              paths =
                (builtins.attrNames instance.symlinks)
                ++ (builtins.attrNames instance.sharedDirs)
                ++ (builtins.attrNames instance.sharedFiles);
              protected =
                (builtins.attrNames instance.files)
                ++ (map (name: "config/${name}") (builtins.attrNames instance.config))
                ++ [
                  "options.txt"
                  ".nixrinth.json"
                ];
            in
            relativePath path
            && lib.hasPrefix "/" link.destination
            && lib.length (lib.filter (other: overlaps path other) paths) == 1
            && !(lib.any (other: overlaps path other) protected);
          message = "programs.nixrinth.instances.${key}: link ${path} must be relative, have an absolute destination, and not overlap other links or managed files";
        }) (resolvedLinks instance)
        ++ lib.mapAttrsToList (path: _: {
          assertion =
            let
              parts = lib.splitString "/" path;
              target = "config/${path}";
              overlaps = a: b: a == b || lib.hasPrefix "${a}/" b || lib.hasPrefix "${b}/" a;
            in
            lib.all (part: part != "" && part != "." && part != "..") parts
            && !(lib.any (other: overlaps target other) (builtins.attrNames instance.files))
            && !(lib.any (other: other != path && overlaps path other) (builtins.attrNames instance.config));
          message = "programs.nixrinth.instances.${key}.config.${path}: paths must be relative to config/, without empty, . or .. components, and must not overlap other config declarations or files overrides";
        }) instance.config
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

    home.packages = [
      cfg.package
      cfg.cliPackage
      cfg.appPackage
    ];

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
