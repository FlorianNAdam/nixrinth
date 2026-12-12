# Run with: nix eval --offline --impure --json --file nix/integrations/quickelytra-tests.nix
let
  inherit (import ./test-lib.nix)
    lib
    check
    rejects
    finish
    ;
  file = "quick_hotkeys.json5";
in
finish {
  enablingAloneLeavesInstanceUnmanaged = check {
    instances.test.integrations.quickElytra.enable = true;
    checkManifest =
      m:
      m.instances.test.config == { } && m.instances.test.options == { } && m.instances.test.mods == { };
  };
  disabledIgnoresDeclarations = check {
    instances.test.integrations.quickElytra = {
      settings.elytra.autoSwap = true;
      keybindings.equipElytra = "key.keyboard.g";
    };
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  settingsEncodeToJson5 = check {
    instances.test.integrations.quickElytra = {
      enable = true;
      settings = {
        elytra = {
          autoSwap = true;
          fireworkOffhand = false;
          restockFireworks = true;
        };
        alerts = {
          chat = false;
          sound = true;
        };
        items = {
          elytra = [ "minecraft:elytra" ];
          groundedOffhand = [ "minecraft:totem_of_undying" ];
          offhand = [ ];
          flyingOffhand = [ "minecraft:firework_rocket" ];
        };
      };
    };
    checkManifest =
      m:
      m.instances.test.config == {
        ${file} = {
          format = "json5";
          settings = {
            autoSwapEnabled = true;
            fireworkSwapEnabled = false;
            fireworkRestockEnabled = true;
            chatAlertsEnabled = false;
            soundAlertsEnabled = true;
            elytraSwapItems = [ "minecraft:elytra" ];
            groundedOffhandItems = [ "minecraft:totem_of_undying" ];
            offhandSwapItems = [ ];
            flyingOffhandItems = [ "minecraft:firework_rocket" ];
          };
        };
      };
  };
  allBindings = check {
    instances.test.integrations.quickElytra = {
      enable = true;
      keybindings = {
        equipElytra = "key.keyboard.g";
        swapOffhand = null;
        toggleAutoSwap = "key.mouse.4";
      };
    };
    checkManifest =
      m:
      m.instances.test.config == { }
      &&
        m.instances.test.options == {
          "key_key.glitchifyed.quickelytra.equip_elytra" = "key.keyboard.g";
          "key_key.glitchifyed.quickelytra.equip_totem" = "key.keyboard.unknown";
          "key_key.glitchifyed.quickelytra.automatic_elytra" = "key.mouse.4";
        };
  };
  rawAndGenericSettingsMerge = check {
    instances.test = {
      integrations.quickElytra = {
        enable = true;
        settings.elytra.autoSwap = true;
        extraSettings.chatAlertsEnabled = false;
      };
      config.${file} = {
        format = "json5";
        settings.soundAlertsEnabled = true;
      };
    };
    checkManifest =
      m:
      m.instances.test.config.${file}.settings == {
        autoSwapEnabled = true;
        chatAlertsEnabled = false;
        soundAlertsEnabled = true;
      };
  };
  duplicateRawSettingRejected = rejects {
    instances.test.integrations.quickElytra = {
      enable = true;
      settings.elytra.autoSwap = true;
      extraSettings.autoSwapEnabled = true;
    };
  };
  duplicateGenericSettingRejected = rejects {
    instances.test = {
      integrations.quickElytra = {
        enable = true;
        settings.elytra.autoSwap = true;
      };
      config.${file} = {
        format = "json5";
        settings.autoSwapEnabled = true;
      };
    };
  };
  duplicateRawBindingRejected = rejects {
    instances.test = {
      integrations.quickElytra = {
        enable = true;
        keybindings.equipElytra = "key.keyboard.g";
      };
      extraKeybindings.key.glitchifyed.quickelytra.equip_elytra = "key.keyboard.g";
    };
  };
  invalidValuesRejected =
    lib.all
      (
        settings:
        rejects {
          instances.test.integrations.quickElytra = {
            enable = true;
            inherit settings;
          };
        }
      )
      [
        { elytra.autoSwap = "true"; }
        { items.elytra = "minecraft:elytra"; }
        { items.elytra = [ 1 ]; }
        { alerts.sound = null; }
      ];
  wrongFormatRejected = rejects {
    instances.test = {
      integrations.quickElytra = {
        enable = true;
        settings.elytra.autoSwap = true;
      };
      config.${file}.format = "json";
    };
  };
}
