{
  lib,
  makeWrapper,
  rustPlatform,
  modrinth-cli,
  curl,
}:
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
  nativeBuildInputs = [ makeWrapper ];
  postInstall = ''
    wrapProgram $out/bin/nixrinth \
      --prefix PATH : ${
        lib.makeBinPath [
          modrinth-cli
          curl
        ]
      }
  '';
}
