# Run with: nix eval --offline --impure --json --file nix/integrations/xaero-tests.nix
let
  flake = builtins.getFlake "git+file://${toString ../..}";
  pkgs = import flake.inputs.nixpkgs { system = builtins.currentSystem; };
  inherit (pkgs) lib;
  baseInstance = {
    gameVersion = "26.3";
    icon = null;
  };
  evaluate =
    {
      instances ? {
        test = { };
      },
      groups ? { },
      checkManifest ? (_: true),
      modules ? [ ],
    }:
    (lib.evalModules {
      specialArgs.pkgs = pkgs // {
        writeText =
          name: text:
          assert
            name != "nixrinth-instances.json"
            || (
              let
                manifest = builtins.fromJSON text;
              in
              builtins.deepSeq manifest (checkManifest manifest)
            );
          "/test/${name}";
      };
      modules = [
        ../home-manager.nix
        flake.inputs.xaero-sync.homeManagerModules.default
        {
          options = {
            assertions = lib.mkOption {
              type = lib.types.listOf lib.types.attrs;
              default = [ ];
            };
            home = lib.mkOption { type = lib.types.attrs; };
            systemd = lib.mkOption { type = lib.types.attrsOf lib.types.anything; };
            xdg.stateHome = lib.mkOption {
              type = lib.types.str;
              default = "/home/test/.local/state";
            };
            xdg.dataHome = lib.mkOption {
              type = lib.types.str;
              default = "/home/test/.local/share";
            };
          };
          config.programs.nixrinth = {
            enable = true;
            package = pkgs.hello;
            cliPackage = pkgs.hello;
            appPackage = pkgs.hello;
            instances = lib.mapAttrs (_: instance: baseInstance // instance) instances;
            integrations.xaero.sync.groups = groups;
          };
        }
      ]
      ++ modules;
    }).config;
  check =
    args:
    let
      c = evaluate args;
    in
    builtins.deepSeq c.systemd (lib.all (a: a.assertion) c.assertions);
  rejects = args: !(builtins.tryEval (check args)).success;
  minimapFile = "xaero/minimap/profiles/default.cfg";
  worldMapFile = "xaero/world-map/profiles/default.cfg";
  enabled = {
    integrations.xaero.enable = true;
  };
  tests = {
    unmanagedDefaults = check {
      checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
    };
    enabledWithoutDeclarations = check {
      instances.test = enabled;
      checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
    };
    disabledIgnoresDeclarations = check {
      instances.test.integrations.xaero = {
        minimap.settings.shape = "circle";
        worldMap.keybindings.openMap = "key.keyboard.o";
        sync.group = "undeclared";
      };
      checkManifest = m: m.instances.test.config == { } && m.instances.test.options == { };
    };
    encodedSettingsAndBindings = check {
      instances.test.integrations.xaero = {
        enable = true;
        minimap = {
          settings = {
            shape = "circle";
            radar.enable = false;
            deathpoints = {
              enable = true;
              showOld = false;
              deleteReached = true;
            };
            flowers = false;
          };
          extraSettings.custom_setting = 42;
          keybindings = {
            enlargeMap = null;
            instantWaypoint = "key.mouse.4";
            openSettings = null;
          };
        };
        worldMap = {
          settings = {
            openingAnimation = false;
            flowers = false;
            minimapRadar.enable = false;
          };
          keybindings = {
            openMap = "key.keyboard.o";
            openSettings = null;
          };
        };
      };
      checkManifest =
        m:
        m.instances.test.config == {
          ${minimapFile} = {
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
          ${worldMapFile} = {
            format = "properties";
            settings = {
              opening_animation = false;
              display_flowers = false;
              display_minimap_radar = false;
            };
          };
        }
        &&
          m.instances.test.options == {
            "key_gui.xaero_enlarge_map" = "key.keyboard.unknown";
            "key_gui.xaero_instant_waypoint" = "key.mouse.4";
            "key_gui.xaero_minimap_settings" = "key.keyboard.unknown";
            "key_gui.xaero_open_map" = "key.keyboard.o";
            "key_gui.xaero_open_settings" = "key.keyboard.unknown";
          };
    };
    moduleMerging = check {
      instances.test = enabled // {
        integrations.xaero = {
          enable = true;
          minimap.settings.shape = lib.mkDefault "circle";
        };
      };
      modules = [
        {
          programs.nixrinth.instances.test.integrations.xaero.minimap.settings.shape = lib.mkForce "square";
        }
      ];
      checkManifest = m: m.instances.test.config.${minimapFile}.settings == { minimap_shape = 0; };
    };
    genericConfigMergesUnrelatedKeys = check {
      instances.test = {
        integrations.xaero = {
          enable = true;
          minimap.settings.shape = "square";
        };
        config.${minimapFile} = {
          format = "properties";
          settings.other = true;
        };
      };
      checkManifest =
        m:
        m.instances.test.config.${minimapFile}.settings == {
          minimap_shape = 0;
          other = true;
        };
    };
    duplicateGenericConfigRejected = rejects {
      instances.test = {
        integrations.xaero = {
          enable = true;
          minimap.settings.shape = "square";
        };
        config.${minimapFile} = {
          format = "properties";
          settings.minimap_shape = 0;
        };
      };
    };
    duplicateExtraSettingsRejected = rejects {
      instances.test.integrations.xaero = {
        enable = true;
        minimap.settings.shape = "square";
        minimap.extraSettings.minimap_shape = 0;
      };
    };
    duplicateExtraBindingRejected = rejects {
      instances.test = {
        integrations.xaero = {
          enable = true;
          worldMap.keybindings.openMap = null;
        };
        extraKeybindings.gui.xaero_open_map = null;
      };
    };
    duplicateRawOptionRejected = rejects {
      instances.test = {
        integrations.xaero = {
          enable = true;
          worldMap.keybindings.openMap = null;
        };
        extraOptions."key_gui.xaero_open_map" = "key.keyboard.unknown";
      };
    };
    configFormatConflictRejected = rejects {
      instances.test = {
        integrations.xaero = {
          enable = true;
          minimap.settings.shape = "square";
        };
        config.${minimapFile}.format = "json";
      };
    };
    invalidValuesRejected =
      lib.all
        (
          xaero:
          rejects {
            instances.test.integrations.xaero = xaero // {
              enable = true;
            };
          }
        )
        [
          { minimap.settings.shape = "triangle"; }
          { minimap.settings.radar.enable = "false"; }
          { minimap.settings.flowers = null; }
          { worldMap.keybindings.openMap = "O"; }
          { worldMap.keybindings.missing = null; }
          { minimap.extraSettings.nested.value = true; }
        ];
    generatedConfigProtectedFromFiles =
      !(check {
        instances.test = {
          integrations.xaero = {
            enable = true;
            minimap.settings.shape = "square";
          };
          files."config/${minimapFile}" = ./xaero.nix;
        };
      });
    generatedConfigProtectedFromLinks =
      !(check {
        instances.test = {
          integrations.xaero = {
            enable = true;
            minimap.settings.shape = "square";
          };
          symlinks."config/xaero" = "/shared/config";
        };
      });
    unknownGroupRejected =
      !(check {
        instances.test.integrations.xaero = {
          enable = true;
          sync.group = "missing";
        };
      });
    unusedGroupsDoNotEnableSync = !(evaluate { groups.unused = { }; }).services.xaero-sync.enable;
    settingsOnlyDoNotEnableSync = !(evaluate { instances.test = enabled; }).services.xaero-sync.enable;
    nixrinthDisabledDoesNotEnableSync =
      !(evaluate {
        instances.test.integrations.xaero = {
          enable = true;
          sync.group = "main";
        };
        groups.main = { };
        modules = [ { programs.nixrinth.enable = lib.mkForce false; } ];
      }).services.xaero-sync.enable;
    generatedSyncGroups =
      let
        c = evaluate {
          instances = {
            first = {
              directory = "Existing first";
              integrations.xaero = {
                enable = true;
                sync.group = "main";
              };
            };
            second.integrations.xaero = {
              enable = true;
              sync.group = "main";
            };
            third.integrations.xaero = {
              enable = true;
              sync.group = "other";
            };
            unmanaged = { };
          };
          groups = {
            main.waypoints.conflictPolicy = "newest-wins";
            other.worldMap.enable = false;
            unused = { };
          };
        };
      in
      lib.all (a: a.assertion) c.assertions
      && c.services.xaero-sync.enable
      && c.services.xaero-sync.instanceRegistry == null
      && c.services.xaero-sync.stateDirectory == "/home/test/.local/state/nixrinth/xaero"
      &&
        c.services.xaero-sync.instances == {
          first = "/home/test/.local/share/ModrinthApp/profiles/Existing first";
          second = "/home/test/.local/share/ModrinthApp/profiles/second";
          third = "/home/test/.local/share/ModrinthApp/profiles/third";
        }
      &&
        builtins.attrNames c.services.xaero-sync.groups == [
          "main"
          "other"
        ]
      &&
        c.services.xaero-sync.groups.main.instances == [
          "first"
          "second"
        ]
      && c.services.xaero-sync.groups.main.waypoints.conflictPolicy == "newest-wins"
      && c.services.xaero-sync.groups.main.worldMap.conflictPolicy == "preserve"
      && !c.services.xaero-sync.groups.other.worldMap.enable
      && c.systemd.user.services.xaero-sync.Unit.After == [ "nixrinth.service" ];
    invalidGroupNameRejected = !(check { groups."../bad" = { }; });
  };
in
assert lib.assertMsg (lib.all lib.id (builtins.attrValues tests))
  "Failed Xaero tests: ${
    lib.concatStringsSep ", " (builtins.attrNames (lib.filterAttrs (_: passed: !passed) tests))
  }";
tests
