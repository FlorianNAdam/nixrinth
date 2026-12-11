# Private implementation shared by the independent Xaero integrations.
{ lib }:
let
  inherit (lib) types;
  inherit (import ./lib.nix { inherit lib; })
    entry
    boolean
    binding
    declaredType
    merge
    ;
  scalar = types.oneOf [
    types.bool
    types.int
    types.float
    types.str
  ];
  enum =
    path: key: values: description:
    (entry path key (types.enum (builtins.attrNames values)) description)
    // {
      encode = value: values.${value};
    };
  integer =
    path: key: min: max: description:
    entry path key (types.ints.between min max) description;
  rawInteger =
    path: key: description:
    entry path key types.int description;
  checkedInteger =
    path: key: check: description:
    entry path key (types.addCheck types.int check) description;
  number =
    path: key: description:
    entry path key types.number description;
  numberRange =
    path: key: min: max: description:
    entry path key (types.addCheck types.number (value: value >= min && value <= max)) description;
  text =
    path: key: description:
    entry path key types.str description;
  stringList =
    path: key: description:
    (entry path key (types.listOf types.str) description)
    // {
      encode = values: "[" + lib.concatStringsSep "," values + "]";
    };
  palette = {
    black = 0;
    dark_blue = 1;
    dark_green = 2;
    dark_aqua = 3;
    dark_red = 4;
    dark_purple = 5;
    gold = 6;
    gray = 7;
    dark_gray = 8;
    blue = 9;
    green = 10;
    aqua = 11;
    red = 12;
    purple = 13;
    yellow = 14;
    white = 15;
  };
  identifier = name: name != "" && name != "." && name != ".." && !(lib.hasInfix "/" name);
  absolute =
    path:
    lib.hasPrefix "/" path && lib.all (part: part != "." && part != "..") (lib.splitString "/" path);
in
{
  inherit
    entry
    boolean
    binding
    enum
    integer
    rawInteger
    checkedInteger
    number
    numberRange
    text
    stringList
    palette
    ;
  mkIntegration =
    {
      name,
      title,
      id,
      configPath,
      settings,
      bindings,
      category,
      stateDirectoryName ? id,
    }:
    { config, pkgs, ... }:
    let
      cfg = config.programs.nixrinth;
      sync = cfg.integrations.${name}.sync;
      serviceName = "nixrinth-${id}-sync";
      members = lib.filterAttrs (
        _: instance:
        instance.integrations.${name}.enable && instance.integrations.${name}.sync.group != null
      ) cfg.instances;
      groups = lib.mapAttrs (group: policy: {
        instances = builtins.attrNames (
          lib.filterAttrs (_: instance: instance.integrations.${name}.sync.group == group) members
        );
        inherit (policy) enable conflictPolicy;
      }) sync.groups;
      activeGroups = lib.filterAttrs (_: group: group.enable && group.instances != [ ]) groups;
      activeMembers = lib.filterAttrs (
        _: instance: builtins.hasAttr instance.integrations.${name}.sync.group activeGroups
      ) members;
      manifest = pkgs.writeText "${serviceName}.json" (
        builtins.toJSON {
          state_directory = sync.stateDirectory;
          instances = lib.mapAttrs (_: instance: instance.path) activeMembers;
          groups = lib.mapAttrs (_: group: {
            inherit (group) instances;
            # Separate invocations let groups and memberships vary independently
            # despite the backend allowing only one group per instance per run.
            waypoints = {
              enable = category == "waypoints";
              conflict_policy = lib.replaceStrings [ "-" ] [ "_" ] group.conflictPolicy;
            };
            world_map = {
              enable = category == "world_map";
              conflict_policy = lib.replaceStrings [ "-" ] [ "_" ] group.conflictPolicy;
            };
          }) activeGroups;
        }
      );
      instanceModule =
        { config, ... }:
        let
          integration = config.integrations.${name};
          values = merge "${title} settings" integration.settings._serialized integration.extraSettings;
        in
        {
          options.integrations.${name} = {
            enable = lib.mkEnableOption "${title} settings, keybindings and optional synchronization";
            sync.group = lib.mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "Group from programs.nixrinth.integrations.${name}.sync.groups to join. Null disables synchronization for this mod.";
            };
            settings = lib.mkOption {
              type = declaredType settings;
              default = { };
              description = "Typed ${title} settings for the default profile; only declared values are managed. Does not install the mod.";
            };
            extraSettings = lib.mkOption {
              type = types.attrsOf scalar;
              default = { };
              description = "Additional raw properties for the default profile. Must not duplicate typed settings or generic config declarations.";
            };
            keybindings = lib.mkOption {
              type = declaredType (lib.mapAttrsToList binding bindings);
              default = { };
              description = "Typed ${title} bindings. Omitted bindings are unmanaged; null unbinds. Other actions can use the instance's extraKeybindings.";
            };
          };
          config = lib.mkIf integration.enable {
            _integrationConfig = lib.optionalAttrs (values != { }) {
              ${configPath} = {
                format = "properties";
                settings = values;
              };
            };
            _integrationOptions = integration.keybindings._serialized;
          };
        };
    in
    {
      options.programs.nixrinth = {
        instances = lib.mkOption { type = types.attrsOf (types.submodule instanceModule); };
        integrations.${name}.sync = {
          groups = lib.mkOption {
            type = types.attrsOf (
              types.submodule {
                options = {
                  enable = lib.mkOption {
                    type = types.bool;
                    default = true;
                    description = "Synchronize this group.";
                  };
                  conflictPolicy = lib.mkOption {
                    type = types.enum [
                      "preserve"
                      "newest-wins"
                    ];
                    default = "preserve";
                    description = "Preserve conflicting edits and existing files, or choose the newest whole file. Map regions are not merged.";
                  };
                };
              }
            );
            default = { };
            description = "${title} synchronization policies. Instances join via integrations.${name}.sync.group; unused groups do not start a service.";
          };
          package = lib.mkOption {
            type = types.package;
            description = "Package providing the xaero-sync backend.";
          };
          stateDirectory = lib.mkOption {
            type = types.str;
            default = "${config.xdg.stateHome}/nixrinth/${stateDirectoryName}";
            description = "Absolute directory for this integration's synchronization lock and merge history. Retain across runs.";
          };
          interval = lib.mkOption {
            type = types.str;
            default = "1min";
            description = "How often to check for ${title} data changes.";
          };
          logLevel = lib.mkOption {
            type = types.enum [
              "error"
              "warn"
              "info"
              "debug"
              "trace"
            ];
            default = "warn";
            description = "Sync service log level.";
          };
        };
      };
      config = lib.mkMerge [
        (lib.mkIf cfg.enable {
          assertions = [
            {
              assertion = lib.all identifier (builtins.attrNames groups);
              message = "programs.nixrinth.integrations.${name}.sync.groups names must be single path components";
            }
            {
              assertion = lib.all identifier (builtins.attrNames members);
              message = "${title} synchronization requires instance IDs without slashes";
            }
            {
              assertion = absolute sync.stateDirectory;
              message = "programs.nixrinth.integrations.${name}.sync.stateDirectory must be absolute without . or .. components";
            }
          ]
          ++ lib.mapAttrsToList (key: instance: {
            assertion = builtins.hasAttr instance.integrations.${name}.sync.group groups;
            message = "programs.nixrinth.instances.${key}.integrations.${name}.sync.group must reference a declared ${title} sync group";
          }) members;
        })
        (lib.mkIf (cfg.enable && activeGroups != { }) {
          home.packages = [ sync.package ];
          systemd.user.services.${serviceName} = {
            Unit = {
              Description = "Synchronize ${title} data";
              After = [ "nixrinth.service" ];
            };
            Service = {
              Type = "oneshot";
              Environment = [ "RUST_LOG=${sync.logLevel}" ];
              ExecStart = lib.escapeShellArgs [
                (lib.getExe' sync.package "xaero-sync")
                "--config"
                (toString manifest)
              ];
            };
            Install.WantedBy = [ "default.target" ];
          };
          systemd.user.timers.${serviceName} = {
            Unit.Description = "Check ${title} data";
            Timer = {
              OnStartupSec = sync.interval;
              OnUnitActiveSec = sync.interval;
              Unit = "${serviceName}.service";
            };
            Install.WantedBy = [ "timers.target" ];
          };
        })
      ];
    };
}
