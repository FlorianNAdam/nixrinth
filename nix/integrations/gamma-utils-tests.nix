# Run with: nix eval --offline --impure --json --file nix/integrations/gamma-utils-tests.nix
let
  inherit (import ./test-lib.nix)
    lib
    check
    rejects
    finish
    ;
  file = "gammautils.json";
in
finish {
  enablingAloneLeavesInstanceUnmanaged = check {
    instances.test.integrations.gammaUtils.enable = true;
    checkManifest =
      m:
      m.instances.test.config == { } && m.instances.test.options == { } && m.instances.test.mods == { };
  };
  disabledIgnoresDeclarations = check {
    instances.test.integrations.gammaUtils = {
      settings.gamma.toggleStrength = 1500;
      keybindings.gammaToggle = null;
    };
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  typedSettingsStayPartial = check {
    instances.test.integrations.gammaUtils = {
      enable = true;
      settings = {
        gamma.toggleStrength = 1500;
        gamma.step = 10;
        gamma.resetOnClose = true;
        nightVision.toggleStrength = 100;
        nightVision.step = 2;
        nightVision.brightenFog = false;
        nightVision.resetOnClose = true;
        commands.namespaced = true;
      };
    };
    checkManifest =
      m:
      m.instances.test.config == {
        ${file} = {
          format = "json";
          settings = {
            gamma = {
              toggledGamma = 1500;
              gammaStep = 10;
              resetOnClose = true;
            };
            nightVision = {
              toggledNightVision = 100;
              nightVisionStep = 2;
              brightenFogColor = false;
              resetOnClose = true;
            };
            other.namespacedCommands = true;
          };
        };
      };
  };
  allBindings = check {
    instances.test.integrations.gammaUtils = {
      enable = true;
      keybindings = {
        gammaToggle = null;
        increaseGamma = null;
        decreaseGamma = null;
        maxGamma = null;
        minGamma = null;
        nightVisionToggle = "key.keyboard.h";
        increaseNightVision = null;
        decreaseNightVision = null;
      };
    };
    checkManifest =
      m:
      m.instances.test.config == { }
      &&
        m.instances.test.options == {
          "key_key.gammautils.gammaToggle" = "key.keyboard.unknown";
          "key_key.gammautils.increaseGamma" = "key.keyboard.unknown";
          "key_key.gammautils.decreaseGamma" = "key.keyboard.unknown";
          "key_key.gammautils.maxGamma" = "key.keyboard.unknown";
          "key_key.gammautils.minGamma" = "key.keyboard.unknown";
          "key_key.gammautils.nightVisionToggle" = "key.keyboard.h";
          "key_key.gammautils.increaseNightVision" = "key.keyboard.unknown";
          "key_key.gammautils.decreaseNightVision" = "key.keyboard.unknown";
        };
  };
  rawAndGenericSettingsMerge = check {
    instances.test = {
      integrations.gammaUtils = {
        enable = true;
        settings.gamma.toggleStrength = 1500;
        extraSettings.gamma.dynamic.enabled = true;
      };
      config.${file} = {
        format = "json";
        settings.nightVision.dynamic.enabled = false;
      };
    };
    checkManifest =
      m:
      m.instances.test.config.${file}.settings == {
        gamma = {
          toggledGamma = 1500;
          dynamic.enabled = true;
        };
        nightVision.dynamic.enabled = false;
      };
  };
  duplicateRawSettingRejected = rejects {
    instances.test.integrations.gammaUtils = {
      enable = true;
      settings.gamma.toggleStrength = 1500;
      extraSettings.gamma.toggledGamma = 1500;
    };
  };
  duplicateGenericSettingRejected = rejects {
    instances.test = {
      integrations.gammaUtils = {
        enable = true;
        settings.gamma.toggleStrength = 1500;
      };
      config.${file} = {
        format = "json";
        settings.gamma.toggledGamma = 1500;
      };
    };
  };
  duplicateRawBindingRejected = rejects {
    instances.test = {
      integrations.gammaUtils = {
        enable = true;
        keybindings.nightVisionToggle = "key.keyboard.h";
      };
      extraKeybindings.key.gammautils.nightVisionToggle = "key.keyboard.h";
    };
  };
  invalidValuesRejected =
    lib.all
      (
        value:
        rejects {
          instances.test.integrations.gammaUtils = {
            enable = true;
            settings.gamma.toggleStrength = value;
          };
        }
      )
      [
        "1500"
        true
        null
      ];
  invalidBindingRejected = rejects {
    instances.test.integrations.gammaUtils = {
      enable = true;
      keybindings.gammaToggle = "H";
    };
  };
  modulePriorities = check {
    instances.test.integrations.gammaUtils = {
      enable = true;
      settings.gamma.toggleStrength = lib.mkDefault 1500;
    };
    modules = [
      {
        programs.nixrinth.instances.test.integrations.gammaUtils.settings.gamma.toggleStrength =
          lib.mkForce 1000;
      }
    ];
    checkManifest = m: m.instances.test.config.${file}.settings == { gamma.toggledGamma = 1000; };
  };
}
