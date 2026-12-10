{ lib, rustPlatform }:
rustPlatform.buildRustPackage {
  pname = "nixrinth";
  version = "0.1.0";
  src = lib.cleanSourceWith {
    src = ../.;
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
  cargoLock.lockFile = ../Cargo.lock;
}
