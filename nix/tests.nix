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
    "mod.properties" = {
      format = "properties";
      settings = {
        enabled = true;
        "literal.key" = "value";
        count = 4;
      };
    };
  };
  evaluateWithSettings =
    settings: expectedLinks: instance:
    (lib.evalModules {
      specialArgs.pkgs = pkgs // {
        writeText =
          _: text:
          assert (builtins.fromJSON text).instances.fabric.config == declarations;
          assert (builtins.fromJSON text).instances.fabric.symlinks == expectedLinks;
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
            systemd = lib.mkOption { type = lib.types.attrs; };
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
    customSharedRoot =
      builtins.deepSeq
        (evaluateWithSettings
          {
            sharedDirectory = "/storage/minecraft";
          }
          {
            saves = "/storage/minecraft/main/saves";
          }
          {
            config = declarations;
            sharedDirs.saves = "main";
          }
        ).systemd
        true;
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
            saves = "/home/test/.local/state/nixrinth/shared/main/saves";
            screenshots = "/home/test/.local/state/nixrinth/shared/default/screenshots";
            "resourcepacks/shared" = "/storage/packs";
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
  };
in
assert lib.all (value: value) (builtins.attrValues tests);
tests
