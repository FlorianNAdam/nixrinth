# Run with: nix eval --offline --impure --json --file nix/tests.nix
let
  flake = builtins.getFlake "git+file://${toString ../.}";
  pkgs = import flake.inputs.nixpkgs { system = builtins.currentSystem; };
  inherit (pkgs) lib;
  declarations = {
    "nested/mod.json" = {
      format = "json";
      settings = {
        general.enabled = true;
        values = [
          1
          "two"
          null
        ];
      };
    };
    "mod.toml" = {
      format = "toml";
      settings.general = {
        enabled = true;
        distance = 16;
      };
    };
    "quick_hotkeys.json5" = {
      format = "json5";
      settings.autoSwapEnabled = true;
    };
    "mod.properties" = {
      format = "properties";
      settings = {
        enabled = true;
        "literal.key" = "value";
        count = 4;
      };
    };
  };
  evaluateWithManifest =
    checkManifest: settings: expectedLinks: instance:
    (lib.evalModules {
      specialArgs.pkgs = pkgs // {
        writeText =
          _: text:
          assert (builtins.fromJSON text).instances.fabric.config == declarations;
          assert (builtins.fromJSON text).instances.fabric.symlinks == expectedLinks;
          assert checkManifest (builtins.fromJSON text).instances.fabric;
          "/nixrinth-manifest";
      };
      modules = [
        ./home-manager.nix
        {
          options = {
            assertions = lib.mkOption {
              type = lib.types.listOf lib.types.attrs;
              default = [ ];
            };
            home = lib.mkOption { type = lib.types.attrs; };
            xdg.stateHome = lib.mkOption {
              type = lib.types.str;
              default = "/home/test/.local/state";
            };
            xdg.dataHome = lib.mkOption {
              type = lib.types.str;
              default = "/home/test/.local/share";
            };
            systemd = lib.mkOption { type = lib.types.attrs; };
            services = lib.mkOption {
              type = lib.types.attrs;
              default = { };
            };
          };
          config.programs.nixrinth = {
            enable = true;
            package = pkgs.hello;
            cliPackage = pkgs.hello;
            instances.fabric = {
              gameVersion = "1.21.1";
              icon = null;
            }
            // instance;
          }
          // settings;
        }
      ];
    }).config;
  evaluateWithSettings = evaluateWithManifest (_: true);
  evaluateWithLinks = evaluateWithSettings { };
  evaluate = evaluateWithLinks { };
  valid = evaluate { config = declarations; };
  assertionsPass = instance: lib.all (item: item.assertion) (evaluate instance).assertions;
  typeChecks =
    config:
    (builtins.tryEval (
      builtins.deepSeq (evaluate { inherit config; }).programs.nixrinth.instances.fabric.config true
    )).success;
  tests = {
    versionShorthand =
      builtins.deepSeq
        (evaluateWithManifest
          (
            instance:
            instance.mods == {
              lithium = {
                project = "lithium";
                version = "mc26.3-0.26.4-fabric";
                version_id = null;
              };
              sodium = {
                project = "sodium";
                version = null;
                version_id = "pinned";
              };
              renamed = {
                project = "other-project";
                version = "1.2.3";
                version_id = null;
              };
            }
            &&
              instance.shaderpacks == {
                shader = {
                  project = "shader";
                  version = "2.0";
                  version_id = null;
                };
              }
            &&
              instance.resourcepacks == {
                resources = {
                  project = "resources";
                  version = "3.0";
                  version_id = null;
                };
              }
          )
          { }
          { }
          {
            config = declarations;
            mods = {
              lithium = "mc26.3-0.26.4-fabric";
              sodium.versionId = "pinned";
              renamed = {
                project = "other-project";
                version = "1.2.3";
              };
            };
            shaderpacks.shader = "2.0";
            resourcepacks.resources = "3.0";
          }
        ).systemd
        true;
    customSharedRoot =
      builtins.deepSeq
        (evaluateWithSettings
          {
            sharedDirectory = "/storage/minecraft";
          }
          {
            saves = {
              kind = "directory";
              destination = "/storage/minecraft/main/saves";
            };
          }
          {
            config = declarations;
            sharedDirs.saves = "main";
          }
        ).systemd
        true;
    declarativePaths =
      valid.programs.nixrinth.instancePaths.fabric
      == "/home/test/.local/share/ModrinthApp/profiles/fabric";
    customDirectory =
      (evaluate { directory = "Fabric 26.3 - Nix"; }).programs.nixrinth.instancePaths.fabric
      == "/home/test/.local/share/ModrinthApp/profiles/Fabric 26.3 - Nix";
    invalidDirectories = lib.all (directory: !assertionsPass { inherit directory; }) [
      ""
      "."
      ".."
      "../outside"
      "/absolute"
      "nested/path"
      "a\\b"
      "name."
      "name "
      "a:b"
      "a\nb"
    ];
    relativeSharedRoot =
      !(lib.all (item: item.assertion)
        (evaluateWithSettings {
          sharedDirectory = "relative";
        } { } { }).assertions
      );
    sharedLinksManifest =
      builtins.deepSeq
        (evaluateWithLinks
          {
            saves = {
              kind = "directory";
              destination = "/home/test/.local/state/nixrinth/shared/main/saves";
            };
            screenshots = {
              kind = "directory";
              destination = "/home/test/.local/state/nixrinth/shared/default/screenshots";
            };
            "resourcepacks/shared" = {
              kind = "directory";
              destination = "/storage/packs";
            };
          }
          {
            config = declarations;
            sharedDirs = {
              saves = "main";
              screenshots = "default";
            };
            symlinks."resourcepacks/shared" = "/storage/packs";
          }
        ).systemd
        true;
    invalidLinkPaths =
      lib.all
        (
          path:
          !assertionsPass {
            symlinks.${path} = "/storage";
          }
        )
        [
          ""
          "/absolute"
          "../outside"
          "./saves"
          "nested//saves"
          "saves/"
        ];
    invalidGroups =
      lib.all
        (
          group:
          !assertionsPass {
            sharedDirs.saves = group;
          }
        )
        [
          ""
          "."
          ".."
          "nested/group"
          "/absolute"
        ];
    relativeDestination = !assertionsPass { symlinks.saves = "relative"; };
    sharedFilesManifest =
      builtins.deepSeq
        (evaluateWithSettings { sharedDirectory = "/storage/minecraft"; }
          {
            "servers.dat" = {
              kind = "file";
              destination = "/storage/minecraft/main/servers.dat";
            };
            "nested/history.txt" = {
              kind = "file";
              destination = "/storage/minecraft/default/nested/history.txt";
            };
          }
          {
            config = declarations;
            sharedFiles = {
              "servers.dat" = "main";
              "nested/history.txt" = "default";
            };
          }
        ).systemd
        true;
    invalidSharedFiles = lib.all (entry: !assertionsPass entry) [
      { sharedFiles."../outside" = "main"; }
      { sharedFiles."servers.dat" = "nested/group"; }
      { sharedFiles."servers.dat" = ""; }
      { sharedFiles."options.txt" = "main"; }
      { sharedFiles.".nixrinth.json" = "main"; }
      {
        sharedFiles."config/mod.json" = "main";
        config."mod.json".format = "json";
      }
      {
        sharedFiles."resourcepacks/pack.zip" = "main";
        files."resourcepacks/pack.zip" = ./home-manager.nix;
      }
      {
        sharedFiles."servers.dat" = "main";
        sharedDirs."servers.dat" = "main";
      }
      {
        sharedFiles."servers.dat" = "main";
        symlinks."servers.dat" = "/storage/servers.dat";
      }
      {
        sharedFiles."nested/file" = "main";
        sharedDirs.nested = "main";
      }
    ];
    duplicateLink =
      !assertionsPass {
        sharedDirs.saves = "main";
        symlinks.saves = "/storage";
      };
    overlappingLinks =
      !assertionsPass {
        sharedDirs.resourcepacks = "main";
        symlinks."resourcepacks/shared" = "/storage";
      };
    linkFileConflict =
      !assertionsPass {
        sharedDirs.resourcepacks = "main";
        files."resourcepacks/pack.zip" = ./home-manager.nix;
      };
    linkConfigConflict =
      !assertionsPass {
        symlinks.config = "/storage";
        config."mod.json".format = "json";
      };
    linkProtectedPaths =
      lib.all
        (
          path:
          !assertionsPass {
            symlinks.${path} = "/storage";
          }
        )
        [
          "options.txt"
          ".nixrinth.json"
          ".nixrinth.json/nested"
        ];
    manifest = builtins.deepSeq valid.systemd true;
    activationStartsService =
      lib.hasInfix "systemctl --user show-environment >/dev/null 2>&1; then" valid.home.activation.nixrinth.data
      && lib.hasInfix "systemctl --user start --no-block nixrinth.service" valid.home.activation.nixrinth.data
      && builtins.elem "reloadSystemd" valid.home.activation.nixrinth.after;
    validPaths = lib.all (item: item.assertion) valid.assertions;
    invalidPaths =
      lib.all
        (
          path:
          !assertionsPass {
            config.${path} = {
              format = "json";
            };
          }
        )
        [
          "/absolute"
          "../outside"
          "./mod.json"
          "nested//mod.json"
          "nested/"
        ];
    overrideConflict =
      !assertionsPass {
        config."mod.json".format = "json";
        files."config/mod.json" = ./home-manager.nix;
      };
    ancestorConflict =
      !assertionsPass {
        config = {
          nested.format = "json";
          "nested/mod.json".format = "json";
        };
      };
    propertiesRejectNested =
      !typeChecks {
        "mod.properties" = {
          format = "properties";
          settings.nested.key = true;
        };
      };
    tomlRejectNull =
      !typeChecks {
        "mod.toml" = {
          format = "toml";
          settings.key = null;
        };
      };
    json5Settings =
      valid.programs.nixrinth.instances.fabric.config."quick_hotkeys.json5".format == "json5";
  };
in
assert lib.all (value: value) (builtins.attrValues tests);
tests
