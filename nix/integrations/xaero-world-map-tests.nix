# Run with: nix eval --offline --impure --json --file nix/integrations/xaero-world-map-tests.nix
let
  inherit (import ./xaero-test-lib.nix)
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
        openingAnimation = false;
        flowers = false;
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
      settings.openingAnimation = false;
      keybindings.openMap = "key.keyboard.o";
      sync.group = "missing";
    };
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  independentEnableFlags = check {
    instances.test.integrations = {
      xaeroMinimap = {
        settings.shape = "circle";
        keybindings.enlargeMap = null;
      };
      xaeroWorldMap = {
        enable = true;
        settings.openingAnimation = false;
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
        settings.flowers = false;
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
        settings.flowers = false;
      };
      config.${file}.format = "json";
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
        { settings.openingAnimation = "false"; }
        { settings.flowers = null; }
        { keybindings.openMap = "O"; }
        { keybindings.missing = null; }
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
