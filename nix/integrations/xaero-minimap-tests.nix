# Run with: nix eval --offline --impure --json --file nix/integrations/xaero-minimap-tests.nix
let
  inherit (import ./test-lib.nix)
    lib
    check
    rejects
    finish
    ;
  file = "xaero/minimap/profiles/default.cfg";
in
finish {
  unmanagedDefaults = check {
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  enabledWithoutDeclarations = check {
    instances.test.integrations.xaeroMinimap.enable = true;
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  disabledIgnoresDeclarations = check {
    instances.test.integrations.xaeroMinimap = {
      settings.display.shape = "circle";
      keybindings.enlargeMap = null;
      sync.group = "missing";
    };
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  encodedSettingsAndBindings = check {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      settings = {
        display.shape = "circle";
        radar.enable = false;
        deathpoints = {
          enable = true;
          showOld = false;
          deleteReached = true;
        };
        rendering.flowers = false;
      };
      extraSettings.custom_setting = 42;
      keybindings = {
        enlargeMap = null;
        instantWaypoint = "key.mouse.4";
        openSettings = null;
      };
    };
    checkManifest =
      m:
      m.instances.test.config == {
        ${file} = {
          format = "properties";
          settings = {
            minimap_shape = 1;
            display_radar = false;
            deathpoints = true;
            old_deathpoints = false;
            delete_reached_deathpoints = true;
            minimap_display_flowers = false;
            custom_setting = 42;
          };
        };
      }
      &&
        m.instances.test.options == {
          "key_gui.xaero_enlarge_map" = "key.keyboard.unknown";
          "key_gui.xaero_instant_waypoint" = "key.mouse.4";
          "key_gui.xaero_minimap_settings" = "key.keyboard.unknown";
        };
  };
  moduleMerging = check {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      settings.display.shape = lib.mkDefault "circle";
    };
    modules = [
      {
        programs.nixrinth.instances.test.integrations.xaeroMinimap.settings.display.shape =
          lib.mkForce "square";
      }
    ];
    checkManifest = m: m.instances.test.config.${file}.settings == { minimap_shape = 0; };
  };
  unrelatedConfigMerges = check {
    instances.test = {
      integrations.xaeroMinimap = {
        enable = true;
        settings.display.shape = "square";
      };
      config.${file} = {
        format = "properties";
        settings.other = true;
      };
    };
    checkManifest =
      m:
      m.instances.test.config.${file}.settings == {
        minimap_shape = 0;
        other = true;
      };
  };
  duplicateGenericConfigRejected = rejects {
    instances.test = {
      integrations.xaeroMinimap = {
        enable = true;
        settings.display.shape = "square";
      };
      config.${file} = {
        format = "properties";
        settings.minimap_shape = 0;
      };
    };
  };
  duplicateExtraSettingsRejected = rejects {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      settings.display.shape = "square";
      extraSettings.minimap_shape = 0;
    };
  };
  duplicateExtraBindingRejected = rejects {
    instances.test = {
      integrations.xaeroMinimap = {
        enable = true;
        keybindings.enlargeMap = null;
      };
      extraKeybindings.gui.xaero_enlarge_map = null;
    };
  };
  extendedSettingsAndBindings = check {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      settings = {
        display.enable = true;
        radar.smoothDots = false;
        waypoints.allSets = true;
        caveMode.allowed = false;
        slimeChunks.openScreen = true;
        waystones.discovered = false;
      };
      keybindings = {
        toggleWaypoints = null;
        toggleEntityRadar = "key.keyboard.r";
        minimapServerProfiles = "key.keyboard.p";
        zoomIn = "key.keyboard.equal";
      };
    };
    checkManifest =
      m:
      m.instances.test.config.${file}.settings == {
        display_minimap = true;
        radar_smooth_dots = false;
        waypoints_all_sets = true;
        minimap_cave_mode_allowed = false;
        minimap_open_slime_chunks_screen = true;
        discovered_waystone_waypoints = false;
      }
      &&
        m.instances.test.options == {
          "key_gui.xaero_toggle_waypoints" = "key.keyboard.unknown";
          "key_gui.xaero_toggle_entity_radar" = "key.keyboard.r";
          "key_gui.xaero_minimap_server_profiles" = "key.keyboard.p";
          "key_gui.xaero_zoom_in" = "key.keyboard.equal";
        };
  };
  typedSettings = check {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      settings = {
        caveMode.allowedDimensions = [
          "minecraft:overworld"
          "minecraft:the_nether"
        ];
        caveMode.manualStart = -57;
        display.arrowColor = "team";
        display.arrowScale = 1.8;
        display.chunkGrid = "off";
        display.frameColor = "gold";
        display.size = 250;
        display.uiScale = 4;
        lightOverlay.type = -3;
        waypoints.convertDistanceToKmAt = 1000;
        waypoints.maxDistance = 2147483647;
        zoom.level = 4;
      };
    };
    checkManifest =
      m:
      m.instances.test.config.${file}.settings == {
        minimap_cave_mode_allowed_dimensions = "[minecraft:overworld,minecraft:the_nether]";
        minimap_manual_cave_mode_start = -57;
        minimap_arrow_color = -1;
        minimap_arrow_scale = 1.8;
        minimap_chunk_grid = -1;
        minimap_frame_color = 6;
        minimap_size = 250;
        minimap_ui_scale = 4;
        minimap_light_overlay_type = -3;
        waypoint_convert_distance_to_km_at = 1000;
        waypoint_max_distance = 2147483647;
        minimap_zoom = 4;
      };
  };
  invalidValuesRejected =
    lib.all
      (
        settings:
        rejects {
          instances.test.integrations.xaeroMinimap = {
            enable = true;
            inherit settings;
          };
        }
      )
      [
        { display.shape = "triangle"; }
        { radar.enable = "false"; }
        { rendering.flowers = null; }
        { display.size = 54; }
        { caveMode.manualStart = -56; }
        { display.arrowColor = "minimap"; }
        { caveMode.allowedDimensions = "minecraft:overworld"; }
        { display.chunkGrid = "not_a_color"; }
        { lightOverlay.type = 4; }
        { display.arrowScale = 2.1; }
      ];
  invalidBindingRejected = rejects {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      keybindings.enlargeMap = "Z";
    };
  };
  generatedConfigProtectedFromFiles =
    !(check {
      instances.test = {
        integrations.xaeroMinimap = {
          enable = true;
          settings.display.shape = "square";
        };
        files."config/${file}" = ./xaero-minimap.nix;
      };
    });
  generatedConfigProtectedFromLinks =
    !(check {
      instances.test = {
        integrations.xaeroMinimap = {
          enable = true;
          settings.display.shape = "square";
        };
        symlinks."config/xaero" = "/shared/config";
      };
    });
}
