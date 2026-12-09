{
  description = "Declarative Modrinth instance baselines";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
    in
    {
      packages = forSystems (pkgs: {
        default = pkgs.rustPlatform.buildRustPackage {
          pname = "nixrinth";
          version = "0.1.0";
          src = pkgs.lib.cleanSourceWith {
            src = ./.;
            filter =
              path: type:
              !(
                type == "directory"
                && builtins.elem (baseNameOf path) [
                  ".git"
                  ".direnv"
                  "target"
                  "result"
                ]
              );
          };
          cargoLock.lockFile = ./Cargo.lock;
        };
      });

      devShells = forSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.cargo
            pkgs.rustc
            pkgs.rustfmt
            pkgs.packwiz
          ];
        };
      });

      homeManagerModules.default =
        { pkgs, lib, ... }:
        {
          imports = [ ./nix/home-manager.nix ];
          programs.nixrinth.package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
    };
}
