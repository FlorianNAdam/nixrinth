# Mappings checked against Fabric Minimap 26.6.2 and World Map 1.47.2,
# Minecraft 26.3. No setting or binding is managed implicitly.
{ config, lib, ... }:
let
  inherit (lib) types;
  cfg = config.programs.nixrinth;
  minecraft = import ../minecraft-options.nix { inherit lib; };
  scalar = types.oneOf [
    types.bool
    types.int
    types.float
    types.str
  ];
  entry = path: key: type: description: {
    inherit
      path
      key
      type
      description
      ;
    encode = lib.id;
  };
  boolean =
    path: key: description:
    entry path key types.bool description;
  binding = name: key: {
    path = [ name ];
    key = "key_${key}";
    type = minecraft.inputType;
    description = "Input for ${key}. Use a full key.keyboard.* or key.mouse.* identifier; null unbinds it.";
    encode = value: if value == null then "key.keyboard.unknown" else value;
  };
  minimapSettings = [
    (
      (entry [ "shape" ] "minimap_shape" (types.enum [
        "square"
        "circle"
      ]) "Minimap shape.")
      // {
        encode = value: if value == "square" then 0 else 1;
      }
    )
    (boolean [ "radar" "enable" ] "display_radar" "Show the entity radar.")
    (boolean [ "deathpoints" "enable" ] "deathpoints" "Create deathpoints.")
    (boolean [ "deathpoints" "showOld" ] "old_deathpoints" "Show older deathpoints.")
    (boolean [
      "deathpoints"
      "deleteReached"
    ] "delete_reached_deathpoints" "Delete reached deathpoints.")
    (boolean [ "flowers" ] "minimap_display_flowers" "Render flowers on the minimap.")
  ];
  worldMapSettings = [
    (boolean [
      "minimapRadar"
      "enable"
    ] "display_minimap_radar" "Show the minimap's entity radar on the world map.")
    (boolean [ "openingAnimation" ] "opening_animation" "Animate opening the world map.")
    (boolean [ "flowers" ] "display_flowers" "Render flowers on the world map.")
  ];
  minimapBindings = lib.mapAttrsToList binding {
    openSettings = "gui.xaero_minimap_settings";
    enlargeMap = "gui.xaero_enlarge_map";
    instantWaypoint = "gui.xaero_instant_waypoint";
    newWaypoint = "gui.xaero_new_waypoint";
    waypoints = "gui.xaero_waypoints_key";
    zoomIn = "gui.xaero_zoom_in";
    zoomOut = "gui.xaero_zoom_out";
    toggleMap = "gui.xaero_toggle_map";
  };
  worldMapBindings = lib.mapAttrsToList binding {
    openMap = "gui.xaero_open_map";
    openSettings = "gui.xaero_open_settings";
    zoomIn = "gui.xaero_map_zoom_in";
    zoomOut = "gui.xaero_map_zoom_out";
  };
  declaredType =
    entries:
    types.submodule (
      { config, options, ... }: {
        options =
          lib.foldl' lib.recursiveUpdate
            {
              _serialized = lib.mkOption {
                type = types.attrsOf scalar;
                internal = true;
                readOnly = true;
                description = "Explicitly declared values encoded for the reconciler.";
              };
            }
            (
              map (
                item:
                lib.setAttrByPath item.path (
                  lib.mkOption {
                    inherit (item) type;
                    description = "${item.description} Omit to leave unmanaged.";
                    defaultText = lib.literalExpression "unmanaged";
                  }
                )
              ) entries
            );
        config._serialized = builtins.listToAttrs (
          lib.concatMap (
            item:
            lib.optional (lib.getAttrFromPath item.path options).isDefined (
              lib.nameValuePair item.key (item.encode (lib.getAttrFromPath item.path config))
            )
          ) entries
        );
      }
    );
  merge =
    context: left: right:
    let
      duplicates = builtins.attrNames (builtins.intersectAttrs left right);
    in
    if duplicates != [ ] then
      throw "nixrinth: duplicate ${context} keys: ${lib.concatStringsSep ", " duplicates}"
    else
      left // right;
  componentType =
    settings: bindings:
    types.submodule {
      options = {
        settings = lib.mkOption {
          type = declaredType settings;
          default = { };
          description = "Typed Xaero settings for the default profile; only declared values are managed.";
        };
        extraSettings = lib.mkOption {
          type = types.attrsOf scalar;
          default = { };
          description = "Additional raw properties for the default profile. Must not duplicate typed settings or generic config declarations.";
        };
        keybindings = lib.mkOption {
          type = declaredType bindings;
          default = { };
          description = "Typed Xaero bindings. Omitted bindings are unmanaged; null unbinds. Other actions can use the instance's extraKeybindings.";
        };
      };
    };
  instanceModule =
    { config, ... }:
    let
      xaero = config.integrations.xaero;
      files = {
        "xaero/minimap/profiles/default.cfg" = xaero.minimap;
        "xaero/world-map/profiles/default.cfg" = xaero.worldMap;
      };
    in
    {
      options.integrations.xaero = {
        enable = lib.mkEnableOption "typed Xaero settings, keybindings and optional synchronization";
        sync.group = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Group from programs.nixrinth.integrations.xaero.sync.groups to join. Null disables synchronization for this instance.";
        };
        minimap = lib.mkOption {
          type = componentType minimapSettings minimapBindings;
          default = { };
          description = "Xaero's Minimap integration. Does not install the mod.";
        };
        worldMap = lib.mkOption {
          type = componentType worldMapSettings worldMapBindings;
          default = { };
          description = "Xaero's World Map integration. Does not install the mod.";
        };
      };
      config = lib.mkIf xaero.enable {
        _integrationConfig =
          lib.mapAttrs
            (_: settings: {
              format = "properties";
              settings = merge "Xaero settings" settings.settings._serialized settings.extraSettings;
            })
            (
              lib.filterAttrs (
                _: settings: settings.settings._serialized != { } || settings.extraSettings != { }
              ) files
            );
        _integrationOptions =
          merge "Xaero bindings" xaero.minimap.keybindings._serialized
            xaero.worldMap.keybindings._serialized;
      };
    };
  syncPolicyType = types.submodule {
    options = {
      enable = lib.mkOption {
        type = types.bool;
        default = true;
        description = "Synchronize this category within the group.";
      };
      conflictPolicy = lib.mkOption {
        type = types.enum [
          "preserve"
          "newest-wins"
        ];
        default = "preserve";
        description = "Preserve conflicting waypoint edits and existing map files, or choose the newest whole file. Map regions are not merged.";
      };
    };
  };
  members = lib.filterAttrs (
    _: instance: instance.integrations.xaero.enable && instance.integrations.xaero.sync.group != null
  ) cfg.instances;
  groups = lib.mapAttrs (
    name: policies:
    policies
    // {
      instances = builtins.attrNames (
        lib.filterAttrs (_: instance: instance.integrations.xaero.sync.group == name) members
      );
    }
  ) cfg.integrations.xaero.sync.groups;
  activeGroups = lib.filterAttrs (_: group: group.instances != [ ]) groups;
  identifier = name: name != "" && name != "." && name != ".." && !(lib.hasInfix "/" name);
in
{
  options.programs.nixrinth = {
    instances = lib.mkOption { type = types.attrsOf (types.submodule instanceModule); };
    integrations.xaero.sync.groups = lib.mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            waypoints = lib.mkOption {
              type = syncPolicyType;
              default = { };
              description = "Waypoint synchronization policy.";
            };
            worldMap = lib.mkOption {
              type = syncPolicyType;
              default = { };
              description = "World-map synchronization policy.";
            };
          };
        }
      );
      default = { };
      description = "Xaero sync policies. Instances join via integrations.xaero.sync.group; unused groups do not start a service.";
    };
  };
  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = lib.all identifier (builtins.attrNames groups);
          message = "programs.nixrinth.integrations.xaero.sync.groups names must be single path components";
        }
      ]
      ++ lib.mapAttrsToList (key: instance: {
        assertion = builtins.hasAttr instance.integrations.xaero.sync.group groups;
        message = "programs.nixrinth.instances.${key}.integrations.xaero.sync.group must reference a declared Xaero sync group";
      }) members;
    })
    (lib.mkIf (cfg.enable && activeGroups != { }) {
      services.xaero-sync = {
        enable = true;
        instances = lib.mapAttrs (_: instance: instance.path) members;
        groups = activeGroups;
        stateDirectory = lib.mkDefault "${config.xdg.stateHome}/nixrinth/xaero";
      };
      systemd.user.services.xaero-sync.Unit.After = [ "nixrinth.service" ];
    })
  ];
}
