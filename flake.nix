{
  description = "Declarative Modrinth instance baselines";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    modrinth-cli = {
      url = "github:FlorianNAdam/modrinth-cli";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    modrinth-sync = {
      url = "github:FlorianNAdam/modrinth-sync";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      modrinth-cli,
      modrinth-sync,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
    in
    {
      packages = forSystems (pkgs: {
        modrinth-cli = modrinth-cli.packages.${pkgs.stdenv.hostPlatform.system}.default;
        modrinth-sync = modrinth-sync.packages.${pkgs.stdenv.hostPlatform.system}.default;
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
          ];
        };
      });

      homeManagerModules = {
        default =
          { pkgs, lib, ... }:
          {
            imports = [ ./nix/home-manager.nix ];
            programs.nixrinth = {
              package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.default;
              cliPackage = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.modrinth-cli;
            };
          };
        sync = modrinth-sync.homeManagerModules.default;
      };
    };
}
