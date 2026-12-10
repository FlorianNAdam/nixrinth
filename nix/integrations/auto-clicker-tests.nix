# Run with: nix eval --offline --impure --json --file nix/integrations/auto-clicker-tests.nix
let
  inherit (import ./test-lib.nix)
    lib
    check
    rejects
    finish
    ;
  file = "auto-clicker-fabric.json";
  settingsAt = m: m.instances.test.config.${file}.settings;
  initialized =
    m:
    let
      initial = m.instances.test.config.${file}.initial_settings;
    in
    builtins.attrNames initial == [
      "hudConfig"
      "jump"
      "leftClick"
      "rightClick"
    ]
    &&
      initial.leftClick == {
        active = false;
        spamming = false;
        cpt = 0;
        respectCooldown = false;
        respectShield = false;
        mobMode = false;
      }
    &&
      initial.rightClick == {
        active = false;
        spamming = false;
        cpt = 0;
      }
    &&
      initial.jump == {
        active = false;
        spamming = false;
        cpt = 0;
      }
    &&
      initial.hudConfig == {
        enabled = true;
        location = "top-left";
      };
in
finish {
  unmanagedDefaults = check {
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  enablingAloneDoesNotSeedOrManageAnything = check {
    instances.test.integrations.autoClicker.enable = true;
    checkManifest =
      m:
      m.instances.test.config == { } && m.instances.test.options == { } && m.instances.test.mods == { };
  };
  disabledIgnoresDeclarations = check {
    instances.test.integrations.autoClicker = {
      settings.hud.enable = true;
      extraSettings.leftClick.active = true;
      keybindings.toggleHold = null;
    };
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  encodedHudAndBindings = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.hud = {
        enable = true;
        location = "top-right";
      };
      keybindings = {
        toggleHold = "key.keyboard.left.bracket";
        openSettings = "key.keyboard.f20";
      };
    };
    checkManifest =
      m:
      builtins.attrNames m.instances.test.config == [ file ]
      && m.instances.test.config.${file}.format == "json"
      &&
        settingsAt m == {
          hudConfig = {
            enabled = true;
            location = "top-right";
          };
        }
      && initialized m
      &&
        m.instances.test.options == {
          "key_keybinding.toggle-hold" = "key.keyboard.left.bracket";
          "key_keybinding.open-gui" = "key.keyboard.f20";
        };
  };
  allHudLocations =
    lib.all
      (
        location:
        check {
          instances.test.integrations.autoClicker = {
            enable = true;
            settings.hud = {
              enable = false;
              inherit location;
            };
          };
          checkManifest =
            m:
            settingsAt m == {
              hudConfig = {
                enabled = false;
                inherit location;
              };
            };
        }
      )
      [
        "top-left"
        "top-right"
        "bottom-left"
        "bottom-right"
      ];
  partialSettingsStayPartial = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.hud.location = "bottom-right";
    };
    checkManifest = m: settingsAt m == { hudConfig.location = "bottom-right"; } && initialized m;
  };
  explicitNullUnbinds = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      keybindings = {
        toggleHold = null;
        openSettings = null;
      };
    };
    checkManifest =
      m:
      m.instances.test.config == { }
      &&
        m.instances.test.options == {
          "key_keybinding.toggle-hold" = "key.keyboard.unknown";
          "key_keybinding.open-gui" = "key.keyboard.unknown";
        };
  };
  mouseBinding = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      keybindings.toggleHold = "key.mouse.4";
    };
    checkManifest = m: m.instances.test.options == { "key_keybinding.toggle-hold" = "key.mouse.4"; };
  };
  moduleMerging = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.hud.location = lib.mkDefault "top-left";
    };
    modules = [
      {
        programs.nixrinth.instances.test.integrations.autoClicker.settings.hud.location =
          lib.mkForce "top-right";
      }
    ];
    checkManifest = m: settingsAt m == { hudConfig.location = "top-right"; };
  };
  rawSettingsMergeAtLeafLevel = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.hud.enable = true;
      extraSettings = {
        hudConfig.location = "bottom-right";
        leftClick.active = true;
        custom = [
          1
          2
        ];
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        hudConfig = {
          enabled = true;
          location = "bottom-right";
        };
        leftClick.active = true;
        custom = [
          1
          2
        ];
      };
  };
  genericConfigMergesAtLeafLevel = check {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        settings.hud.enable = true;
      };
      config.${file} = {
        format = "json";
        settings = {
          hudConfig.location = "top-right";
          rightClick.spamming = true;
        };
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        hudConfig = {
          enabled = true;
          location = "top-right";
        };
        rightClick.spamming = true;
      }
      && initialized m;
  };
  rawLeafCollisionRejected = rejects {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.hud.enable = true;
      extraSettings.hudConfig.enabled = true;
    };
  };
  rawObjectCollisionRejected = rejects {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.hud.enable = true;
      extraSettings.hudConfig = false;
    };
  };
  genericLeafCollisionRejected = rejects {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        settings.hud.enable = true;
      };
      config.${file} = {
        format = "json";
        settings.hudConfig.enabled = true;
      };
    };
  };
  genericObjectCollisionRejected = rejects {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        settings.hud.enable = true;
      };
      config.${file} = {
        format = "json";
        settings.hudConfig = null;
      };
    };
  };
  formatConflictRejected = rejects {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        settings.hud.enable = true;
      };
      config.${file}.format = "toml";
    };
  };
  duplicateRawBindingRejected = rejects {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        keybindings.openSettings = null;
      };
      extraKeybindings.keybinding.open-gui = null;
    };
  };
  duplicateRawOptionRejected = rejects {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        keybindings.toggleHold = null;
      };
      extraOptions."key_keybinding.toggle-hold" = "key.keyboard.unknown";
    };
  };
  invalidValuesRejected =
    lib.all
      (
        integration:
        rejects {
          instances.test.integrations.autoClicker = integration // {
            enable = true;
          };
        }
      )
      [
        { settings.hud.enable = "true"; }
        { settings.hud.enable = null; }
        { settings.hud.location = "middle"; }
        { settings.hud.location = null; }
        { settings.unknown = true; }
        { keybindings.openSettings = "F20"; }
        { keybindings.unknown = null; }
      ];
  generatedConfigProtectedFromFiles =
    !(check {
      instances.test = {
        integrations.autoClicker = {
          enable = true;
          settings.hud.enable = true;
        };
        files."config/${file}" = ./auto-clicker.nix;
      };
    });
  generatedConfigProtectedFromLinks =
    !(check {
      instances.test = {
        integrations.autoClicker = {
          enable = true;
          settings.hud.enable = true;
        };
        sharedFiles."config/${file}" = "main";
      };
    });
  jsonOnlyInitialSettings =
    !(check {
      instances.test.config."test.properties" = {
        format = "properties";
        initialSettings.other = true;
      };
    });
}
