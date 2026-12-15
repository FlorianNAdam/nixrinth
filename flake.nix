{
  description = "Declarative Modrinth instance baselines";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    modrinth-cli = {
      url = "github:FlorianNAdam/modrinth-cli";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    xaero-sync = {
      url = "github:FlorianNAdam/xaero-sync";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      modrinth-cli,
      xaero-sync,
    }:
    flake-utils.lib.eachSystem
      [
        "x86_64-linux"
        "aarch64-linux"
      ]
      (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          packages = {
            modrinth-cli = modrinth-cli.packages.${system}.default;
            xaero-sync = xaero-sync.packages.${system}.default;
            nixrinth = pkgs.callPackage ./nix/package.nix {
              modrinth-cli = self.packages.${system}.modrinth-cli;
            };
            default = self.packages.${system}.nixrinth;
          };
          devShells.default = pkgs.mkShell {
            packages = with pkgs; [
              cargo
              cargo-edit
              rustc
              rustfmt
            ];
          };
        }
      )
    // {
      homeManagerModules = {
        default =
          {
            pkgs,
            lib,
            ...
          }:
          {
            imports = [
              ./nix/home-manager.nix
            ];
            programs.nixrinth =
              let
                system = pkgs.stdenv.hostPlatform.system;
              in
              {
                package = lib.mkDefault self.packages.${system}.default;
                cliPackage = lib.mkDefault self.packages.${system}.modrinth-cli;
                integrations.xaeroMinimap.sync.package = lib.mkDefault self.packages.${system}.xaero-sync;
                integrations.xaeroWorldMap.sync.package = lib.mkDefault self.packages.${system}.xaero-sync;
              };
          };
      };
    };
}
