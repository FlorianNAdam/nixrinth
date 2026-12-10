# Evaluation fixture for mod integrations and their generated manifests.
let
  flake = builtins.getFlake "git+file://${toString ../..}";
  pkgs = import flake.inputs.nixpkgs { system = builtins.currentSystem; };
  inherit (pkgs) lib;
  evaluate =
    {
      instances ? {
        test = { };
      },
      integrations ? { },
      checkManifest ? (_: true),
      checkSync ? (_: _: true),
      modules ? [ ],
    }:
    (lib.evalModules {
      specialArgs.pkgs = pkgs // {
        writeText =
          name: text:
          let
            manifest = builtins.fromJSON text;
          in
          assert builtins.deepSeq manifest (
            if name == "nixrinth-instances.json" then checkManifest manifest else checkSync name manifest
          );
          "/test/${name}";
      };
      modules = [
        ../home-manager.nix
        {
          options = {
            assertions = lib.mkOption {
              type = lib.types.listOf lib.types.attrs;
              default = [ ];
            };
            home = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
            };
            systemd = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
            };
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
            instances = lib.mapAttrs (
              _: instance:
              {
                gameVersion = "26.3";
                icon = null;
              }
              // instance
            ) instances;
            integrations = {
              xaeroMinimap.sync.package = lib.mkDefault pkgs.hello;
              xaeroWorldMap.sync.package = lib.mkDefault pkgs.hello;
            };
          };
        }
        { programs.nixrinth.integrations = integrations; }
      ]
      ++ modules;
    }).config;
  check =
    args:
    let
      c = evaluate args;
    in
    builtins.deepSeq c.systemd (lib.all (a: a.assertion) c.assertions);
in
{
  inherit lib evaluate check;
  rejects = args: !(builtins.tryEval (check args)).success;
  finish =
    tests:
    assert lib.assertMsg (lib.all lib.id (builtins.attrValues tests))
      "Failed integration tests: ${
        lib.concatStringsSep ", " (builtins.attrNames (lib.filterAttrs (_: passed: !passed) tests))
      }";
    tests;
}
