# Run with: nix eval --offline --impure --json --file nix/integrations/minihud-tests.nix
let
  inherit (import ./test-lib.nix)
    lib
    check
    rejects
    finish
    ;
  file = "minihud.json";
  settingsAt = m: m.instances.test.config.${file}.settings;
in
finish {
  unmanagedDefaults = check {
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  enablingAloneDoesNotWriteOrInstallAnything = check {
    instances.test.integrations.minihud.enable = true;
    checkManifest =
      m:
      m.instances.test.config == { } && m.instances.test.options == { } && m.instances.test.mods == { };
  };
  disabledIgnoresDeclarations = check {
    instances.test.integrations.minihud = {
      settings.info.timeIRL = false;
      keybindings.toggleLightLevel = "L";
      extraSettings.Generic.useFontShadow = true;
    };
    checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
  };
  consumerSettingsAndBindings = check {
    instances.test.integrations.minihud = {
      enable = true;
      settings.info = {
        timeIRL = false;
        coordinates = false;
        facing = false;
      };
      keybindings = {
        toggleRendering = null;
        toggleLightLevel = "L";
      };
    };
    checkManifest =
      m:
      m.instances.test.config == {
        ${file} = {
          format = "json";
          settings = {
            InfoTypeToggles = {
              infoTimeIRL = false;
              infoCoordinates = false;
              infoFacing = false;
            };
            Generic.mainRenderingToggle.hotkey.keys = "";
            RendererHotkeys.overlayLightLevel.keys = "L";
          };
        };
      }
      && m.instances.test.options == { };
  };
  settingsRemainPartial = check {
    instances.test.integrations.minihud = {
      enable = true;
      settings.info.coordinates = true;
    };
    checkManifest = m: settingsAt m == { InfoTypeToggles.infoCoordinates = true; };
  };
  rendererSettingsAndHotkeysAreIndependent = check {
    instances.test.integrations.minihud = {
      enable = true;
      settings = {
        renderer.enable = false;
        renderer.overlayLightLevel = true;
      };
      keybindings = {
        toggleRendering = "HOME";
        toggleLightLevel = null;
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        Generic.mainRenderingToggle = {
          enabled = false;
          hotkey.keys = "HOME";
        };
        RendererToggles.overlayLightLevel = true;
        RendererHotkeys.overlayLightLevel.keys = "";
      };
  };
  fullToggleCoverage = check {
    instances.test.integrations.minihud = {
      enable = true;
      settings = {
        info.fps = true;
        info.serverTPS = false;
        renderer.debugChunkBorder = true;
        structure.ancientCity = true;
        structure.trialChambers = false;
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        InfoTypeToggles.infoFPS = true;
        InfoTypeToggles.infoServerTPS = false;
        RendererToggles.debugChunkBorder = true;
        StructureToggles."Ancient City" = true;
        StructureToggles."Trial Chambers" = false;
      };
  };
  fullHotkeyCoverage = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings = {
        info.serverTPS = "F3";
        renderer.debugChunkBorder = [
          "LEFT_CONTROL"
          "B"
        ];
        structure.ancientCity = null;
        generic.shapeEditor = "G";
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        InfoHotkeys.infoServerTPS.keys = "F3";
        RendererHotkeys.debugChunkBorder.keys = "LEFT_CONTROL,B";
        StructureHotkeys."Toggle Ancient City".keys = "";
        GenericHotkeys.shapeEditor.keys = "G";
      };
  };
  rawStructureNameIsNotAnOption = rejects {
    instances.test.integrations.minihud = {
      enable = true;
      settings.structure."Ancient City" = true;
    };
  };
  rendererLightLevelHotkeyIsTopLevelOnly = rejects {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.renderer.overlayLightLevel = "L";
    };
  };
  orderedModifierChord = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.toggleLightLevel = [
        "LEFT_SHIFT"
        "L"
      ];
    };
    checkManifest = m: settingsAt m == { RendererHotkeys.overlayLightLevel.keys = "LEFT_SHIFT,L"; };
  };
  nonModifierChord = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.openSettings = [
        "H"
        "C"
      ];
    };
    checkManifest = m: settingsAt m == { GenericHotkeys.openConfigGui.keys = "H,C"; };
  };
  chordOrderIsPreserved = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.openSettings = [
        "C"
        "H"
      ];
    };
    checkManifest = m: settingsAt m == { GenericHotkeys.openConfigGui.keys = "C,H"; };
  };
  keyboardAndMouseChord = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.toggleLightLevel = [
        "LEFT_CONTROL"
        "MOUSE_MIDDLE"
      ];
    };
    checkManifest =
      m: settingsAt m == { RendererHotkeys.overlayLightLevel.keys = "LEFT_CONTROL,MOUSE_MIDDLE"; };
  };
  singleElementList = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.toggleRendering = [ "F20" ];
    };
    checkManifest = m: settingsAt m == { Generic.mainRenderingToggle.hotkey.keys = "F20"; };
  };
  unbindingOnlyChangesKeys = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings = {
        toggleRendering = null;
        toggleLightLevel = null;
        openSettings = null;
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        Generic.mainRenderingToggle.hotkey.keys = "";
        RendererHotkeys.overlayLightLevel.keys = "";
        GenericHotkeys.openConfigGui.keys = "";
      };
  };
  moduleMerging = check {
    instances.test.integrations.minihud = {
      enable = true;
      settings.info.facing = lib.mkDefault false;
      keybindings.openSettings = lib.mkDefault [
        "H"
        "C"
      ];
    };
    modules = [
      {
        programs.nixrinth.instances.test.integrations.minihud = {
          settings.info.facing = lib.mkForce true;
          keybindings.openSettings = lib.mkForce null;
        };
      }
    ];
    checkManifest =
      m:
      settingsAt m == {
        InfoTypeToggles.infoFacing = true;
        GenericHotkeys.openConfigGui.keys = "";
      };
  };
  rawBehaviorSettingsCanCoexist = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.toggleRendering = null;
      extraSettings.Generic.mainRenderingToggle = {
        enabled = false;
        hotkey.settings = {
          activate_on = "RELEASE";
          exclusive = true;
          order_sensitive = false;
        };
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        Generic.mainRenderingToggle = {
          enabled = false;
          hotkey = {
            keys = "";
            settings = {
              activate_on = "RELEASE";
              exclusive = true;
              order_sensitive = false;
            };
          };
        };
      };
  };
  genericConfigPreservesHotkeySiblings = check {
    instances.test = {
      integrations.minihud = {
        enable = true;
        keybindings.toggleRendering = "HOME";
      };
      config.${file} = {
        format = "json";
        settings = {
          Generic.mainRenderingToggle = {
            enabled = false;
            hotkey.settings.cancel = true;
          };
          Colors.textColor = "#FFFFFFFF";
        };
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        Generic.mainRenderingToggle = {
          enabled = false;
          hotkey = {
            keys = "HOME";
            settings.cancel = true;
          };
        };
        Colors.textColor = "#FFFFFFFF";
      };
  };
  duplicateRawSettingRejected = rejects {
    instances.test.integrations.minihud = {
      enable = true;
      settings.info.facing = false;
      extraSettings.InfoTypeToggles.infoFacing = false;
    };
  };
  duplicateRawBindingRejected = rejects {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.toggleRendering = null;
      extraSettings.Generic.mainRenderingToggle.hotkey.keys = "";
    };
  };
  duplicateGenericSettingRejected = rejects {
    instances.test = {
      integrations.minihud = {
        enable = true;
        settings.info.facing = false;
      };
      config.${file} = {
        format = "json";
        settings.InfoTypeToggles.infoFacing = false;
      };
    };
  };
  duplicateGenericBindingRejected = rejects {
    instances.test = {
      integrations.minihud = {
        enable = true;
        keybindings.toggleLightLevel = "L";
      };
      config.${file} = {
        format = "json";
        settings.RendererHotkeys.overlayLightLevel.keys = "L";
      };
    };
  };
  rawObjectConflictRejected = rejects {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.toggleRendering = null;
      extraSettings.Generic.mainRenderingToggle = false;
    };
  };
  formatConflictRejected = rejects {
    instances.test = {
      integrations.minihud = {
        enable = true;
        settings.info.facing = false;
      };
      config.${file}.format = "toml";
    };
  };
  invalidSettingsRejected =
    lib.all
      (
        settings:
        rejects {
          instances.test.integrations.minihud = {
            enable = true;
            inherit settings;
          };
        }
      )
      [
        { info.coordinates = "false"; }
        { info.timeIRL = null; }
        { info.unknown = true; }
        { renderer.overlayLightLevel = 1; }
      ];
  invalidHotkeysRejected =
    lib.all
      (
        key:
        rejects {
          instances.test.integrations.minihud = {
            enable = true;
            keybindings.openSettings = key;
          };
        }
      )
      [
        ""
        "key.keyboard.l"
        "LeftShift"
        "LEFT_SHIFT,L"
        [ ]
        [
          "L"
          "L"
        ]
        [
          "L"
          null
        ]
        [ "NOT_A_KEY" ]
        3
        { keys = "L"; }
      ];
  unknownBindingRejected = rejects {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.missing = null;
    };
  };
  duplicateKeysAfterModuleMergingRejected = rejects {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings.openSettings = [
        "H"
        "C"
      ];
    };
    modules = [
      { programs.nixrinth.instances.test.integrations.minihud.keybindings.openSettings = [ "H" ]; }
    ];
  };
  sameKeysOnDifferentActionsAllowed = check {
    instances.test.integrations.minihud = {
      enable = true;
      keybindings = {
        toggleRendering = "L";
        toggleLightLevel = "L";
      };
    };
    checkManifest =
      m:
      settingsAt m == {
        Generic.mainRenderingToggle.hotkey.keys = "L";
        RendererHotkeys.overlayLightLevel.keys = "L";
      };
  };
  generatedConfigProtectedFromFiles =
    !(check {
      instances.test = {
        integrations.minihud = {
          enable = true;
          settings.info.facing = false;
        };
        files."config/${file}" = ./minihud.nix;
      };
    });
  generatedConfigProtectedFromLinks =
    !(check {
      instances.test = {
        integrations.minihud = {
          enable = true;
          keybindings.toggleRendering = null;
        };
        sharedFiles."config/${file}" = "main";
      };
    });
}
