# Run with: nix eval --offline --impure --json --file nix/integrations/xaero-world-map-tests.nix
let
  inherit (import ./test-lib.nix)
    lib
    check
    rejects
    finish
    ;
  file = "xaero/world-map/profiles/default.cfg";
in
finish {
  enabledWithoutMinimap = check {
    instances.test.integrations.xaeroWorldMap = {
      enable = true;
      settings = {
        radar.enable = false;
        display.openingAnimation = false;
        rendering.flowers = false;
      };
      keybindings = {
        openMap = "key.keyboard.o";
        openSettings = null;
      };
    };
    checkManifest =
      m:
      m.instances.test.config == {
        ${file} = {
          format = "properties";
          settings = {
            display_minimap_radar = false;
            opening_animation = false;
            display_flowers = false;
          };
        };
      }
      &&
        m.instances.test.options == {
          "key_gui.xaero_open_map" = "key.keyboard.o";
          "key_gui.xaero_open_settings" = "key.keyboard.unknown";
        };
  };
  enabledWithoutDeclarations = check {
    instances.test.integrations.xaeroWorldMap.enable = true;
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  disabledIgnoresDeclarations = check {
    instances.test.integrations.xaeroWorldMap = {
      settings.display.openingAnimation = false;
      keybindings.openMap = "key.keyboard.o";
      sync.group = "missing";
    };
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  independentEnableFlags = check {
    instances.test.integrations = {
      xaeroMinimap = {
        settings.display.shape = "circle";
        keybindings.enlargeMap = null;
      };
      xaeroWorldMap = {
        enable = true;
        settings.display.openingAnimation = false;
      };
    };
    checkManifest =
      m:
      m.instances.test.config == {
        ${file} = {
          format = "properties";
          settings.opening_animation = false;
        };
      }
      && m.instances.test.options == { };
  };
  duplicateRawOptionRejected = rejects {
    instances.test = {
      integrations.xaeroWorldMap = {
        enable = true;
        keybindings.openMap = null;
      };
      extraOptions."key_gui.xaero_open_map" = "key.keyboard.unknown";
    };
  };
  duplicateExtraBindingRejected = rejects {
    instances.test = {
      integrations.xaeroWorldMap = {
        enable = true;
        keybindings.openMap = null;
      };
      extraKeybindings.gui.xaero_open_map = null;
    };
  };
  duplicateGenericConfigRejected = rejects {
    instances.test = {
      integrations.xaeroWorldMap = {
        enable = true;
        settings.rendering.flowers = false;
      };
      config.${file} = {
        format = "properties";
        settings.display_flowers = false;
      };
    };
  };
  configFormatConflictRejected = rejects {
    instances.test = {
      integrations.xaeroWorldMap = {
        enable = true;
        settings.rendering.flowers = false;
      };
      config.${file}.format = "json";
    };
  };
  extendedSettingsAndBindings = check {
    instances.test.integrations.xaeroWorldMap = {
      enable = true;
      settings = {
        display.coordinates = true;
        waypoints.render = false;
        caveMode.allowed = true;
        teleport.partialY = false;
        display.serverChunkRadius = true;
      };
      keybindings = {
        toggleDimension = null;
        togglePacChunkClaims = "key.keyboard.c";
        worldMapServerSettings = "key.keyboard.p";
      };
    };
    checkManifest =
      m:
      m.instances.test.config.${file}.settings == {
        display_coordinates = true;
        render_waypoints = false;
        cave_mode_allowed = true;
        partial_y_teleport = false;
        display_server_chunk_radius = true;
      }
      &&
        m.instances.test.options == {
          "key_gui.xaero_toggle_dimension" = "key.keyboard.unknown";
          "key_gui.xaero_toggle_pac_chunk_claims" = "key.keyboard.c";
          "key_gui.xaero_world_map_server_settings" = "key.keyboard.p";
        };
  };
  typedSettings = check {
    instances.test.integrations.xaeroWorldMap = {
      enable = true;
      settings = {
        caveMode.allowedDimensions = [
          "minecraft:overworld"
          "minecraft:the_end"
        ];
        caveMode.auto = -1;
        caveMode.defaultType = "full";
        display.arrowColor = "minimap";
        display.convertDistancesToKmAt = 10000;
        display.distancePrecision = 2;
        display.writingDistance = -1;
        opacClaims.borderOpacity = 80;
        rendering.blockColors = "vanilla";
        rendering.terrainSlopes = "default_3d";
        teleport.commandFormat = "/tp @s {x} {y} {z}";
        waypoints.minimumLocalZoom = 1.5;
        waypoints.scale = 2.0;
      };
    };
    checkManifest =
      m:
      m.instances.test.config.${file}.settings == {
        cave_mode_allowed_dimensions = "[minecraft:overworld,minecraft:the_end]";
        auto_cave_mode = -1;
        default_cave_mode_type = 2;
        arrow_color = -2;
        convert_map_distances_to_km_at = 10000;
        map_distance_precision = 2;
        map_writing_distance = -1;
        opac_claims_border_opacity = 80;
        block_colors = 1;
        terrain_slopes = 2;
        default_map_teleport_command_format = "/tp @s {x} {y} {z}";
        minimum_zoom_for_local_waypoints = 1.5;
        waypoint_scale = 2.0;
      };
  };
  invalidValuesRejected =
    lib.all
      (
        integration:
        rejects {
          instances.test.integrations.xaeroWorldMap = integration // {
            enable = true;
          };
        }
      )
      [
        { settings.display.openingAnimation = "false"; }
        { settings.rendering.flowers = null; }
        { keybindings.openMap = "O"; }
        { keybindings.missing = null; }
        { settings.caveMode.auto = 4; }
        { settings.display.writingDistance = 33; }
        { settings.display.arrowColor = "red2"; }
        { settings.waypoints.minimumLocalZoom = 4.0; }
        { settings.teleport.commandFormat = 3; }
        { extraSettings.nested.value = true; }
      ];
  samePhysicalKeyAllowed = check {
    instances.test.integrations = {
      xaeroMinimap = {
        enable = true;
        keybindings.openSettings = "key.keyboard.o";
      };
      xaeroWorldMap = {
        enable = true;
        keybindings.openMap = "key.keyboard.o";
      };
    };
    checkManifest =
      m:
      m.instances.test.options == {
        "key_gui.xaero_minimap_settings" = "key.keyboard.o";
        "key_gui.xaero_open_map" = "key.keyboard.o";
      };
  };
}
