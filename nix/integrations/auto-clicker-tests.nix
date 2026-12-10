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
  actions = [
    "leftClick"
    "rightClick"
    "jump"
  ];
  behaviorBooleans =
    lib.concatMap (action: [
      [
        action
        "enable"
      ]
      [
        action
        "spamming"
      ]
    ]) actions
    ++ [
      [
        "leftClick"
        "respectCooldown"
      ]
      [
        "leftClick"
        "respectShield"
      ]
      [
        "leftClick"
        "mobMode"
      ]
    ];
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
  completePersistedSchema = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings = {
        leftClick = {
          enable = true;
          spamming = false;
          intervalTicks = 0;
          respectCooldown = true;
          respectShield = false;
          mobMode = true;
        };
        rightClick = {
          enable = false;
          spamming = true;
          intervalTicks = 11;
        };
        jump = {
          enable = true;
          spamming = false;
          intervalTicks = 4;
        };
        hud = {
          enable = false;
          location = "bottom-right";
        };
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        leftClick = {
          active = true;
          spamming = false;
          cpt = 0;
          respectCooldown = true;
          respectShield = false;
          mobMode = true;
        };
        rightClick = {
          active = false;
          spamming = true;
          cpt = 11;
        };
        jump = {
          active = true;
          spamming = false;
          cpt = 4;
        };
        hudConfig = {
          enabled = false;
          location = "bottom-right";
        };
      }
      && initialized m
      && m.instances.test.options == { };
  };
  actionEnableStaysPartial = lib.all (
    action:
    lib.all
      (
        value:
        check {
          instances.test.integrations.autoClicker = {
            enable = true;
            settings.${action}.enable = value;
          };
          checkManifest = m: settingsAt m == { ${action}.active = value; } && initialized m;
        }
      )
      [
        true
        false
      ]
  ) actions;
  spammingStaysPartial = lib.all (
    action:
    lib.all
      (
        value:
        check {
          instances.test.integrations.autoClicker = {
            enable = true;
            settings.${action}.spamming = value;
          };
          checkManifest = m: settingsAt m == { ${action}.spamming = value; };
        }
      )
      [
        true
        false
      ]
  ) actions;
  leftClickFlagsStayIndependent =
    lib.all
      (
        flag:
        lib.all
          (
            value:
            check {
              instances.test.integrations.autoClicker = {
                enable = true;
                settings.leftClick.${flag} = value;
              };
              checkManifest = m: settingsAt m == { leftClick.${flag} = value; };
            }
          )
          [
            true
            false
          ]
      )
      [
        "respectCooldown"
        "respectShield"
        "mobMode"
      ];
  nonnegativeJavaIntIntervals = lib.all (
    action:
    lib.all
      (
        value:
        check {
          instances.test.integrations.autoClicker = {
            enable = true;
            settings.${action}.intervalTicks = value;
          };
          checkManifest = m: settingsAt m == { ${action}.cpt = value; };
        }
      )
      [
        0
        1
        10
        11
        2147483647
      ]
  ) actions;
  invalidIntervalsRejected = lib.all (
    action:
    lib.all
      (
        value:
        rejects {
          instances.test.integrations.autoClicker = {
            enable = true;
            settings.${action}.intervalTicks = value;
          };
        }
      )
      [
        (-1)
        (-2147483648)
        2147483648
        1.5
        "4"
        true
        null
      ]
  ) actions;
  invalidBehaviorBooleansRejected = lib.all (
    path:
    lib.all
      (
        value:
        rejects {
          instances.test.integrations.autoClicker = {
            enable = true;
            settings = lib.setAttrByPath path value;
          };
        }
      )
      [
        "true"
        1
        null
      ]
  ) behaviorBooleans;
  leftOnlyFlagsRejectedOnOtherActions =
    lib.all
      (
        action:
        lib.all
          (
            flag:
            rejects {
              instances.test.integrations.autoClicker = {
                enable = true;
                settings.${action}.${flag} = true;
              };
            }
          )
          [
            "respectCooldown"
            "respectShield"
            "mobMode"
          ]
      )
      [
        "rightClick"
        "jump"
      ];
  rawBehaviorNamesAreNotTypedOptions =
    lib.all
      (
        settings:
        rejects {
          instances.test.integrations.autoClicker = {
            enable = true;
            inherit settings;
          };
        }
      )
      [
        { leftClick.active = true; }
        { rightClick.cpt = 4; }
      ];
  renamedBehaviorCollisionsRejected = rejects {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.leftClick.enable = true;
      extraSettings.leftClick.active = true;
    };
  };
  intervalCollisionsRejected = rejects {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        settings.jump.intervalTicks = 4;
      };
      config.${file} = {
        format = "json";
        settings.jump.cpt = 4;
      };
    };
  };
  unrelatedBehaviorLeavesCanUseRawConfig = check {
    instances.test = {
      integrations.autoClicker = {
        enable = true;
        settings.leftClick.respectCooldown = true;
        extraSettings.leftClick.cpt = 11;
      };
      config.${file} = {
        format = "json";
        settings.leftClick.spamming = false;
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        leftClick = {
          respectCooldown = true;
          cpt = 11;
          spamming = false;
        };
      };
  };
  behaviorSupportsModulePriorities = check {
    instances.test.integrations.autoClicker = {
      enable = true;
      settings.leftClick = {
        enable = lib.mkDefault true;
        intervalTicks = lib.mkDefault 0;
      };
    };
    modules = [
      {
        programs.nixrinth.instances.test.integrations.autoClicker.settings.leftClick = {
          enable = lib.mkForce false;
          intervalTicks = lib.mkForce 20;
        };
      }
    ];
    checkManifest =
      m:
      settingsAt m == {
        leftClick = {
          active = false;
          cpt = 20;
        };
      };
  };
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
