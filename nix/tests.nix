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
  evaluate =
    instance:
    (lib.evalModules {
      specialArgs.pkgs = pkgs // {
        writeText =
          _: text:
          assert (builtins.fromJSON text).instances.fabric.config == declarations;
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
          };
        }
      ];
    }).config;
  valid = evaluate { config = declarations; };
  assertionsPass = instance: lib.all (item: item.assertion) (evaluate instance).assertions;
  typeChecks =
    config:
    (builtins.tryEval (
      builtins.deepSeq (evaluate { inherit config; }).programs.nixrinth.instances.fabric.config true
    )).success;
  tests = {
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
