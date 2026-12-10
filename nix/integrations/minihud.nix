# Mappings verified against MiniHUD 0.41.3 and MaLiLib 0.30.3 for Minecraft 26.3.
{ lib, pkgs, ... }:
let
  inherit (lib) types;
  inherit (import ./lib.nix { inherit lib; }) boolean declaredType merge;
  malilib = import ./malilib.nix { inherit lib; };
  settings = [
    (boolean [ "info" "timeIRL" ] [ "InfoTypeToggles" "infoTimeIRL" ]
      "Show the real-world time info line."
    )
    (boolean [ "info" "coordinates" ] [ "InfoTypeToggles" "infoCoordinates" ]
      "Show the coordinates info line."
    )
    (boolean [ "info" "facing" ] [ "InfoTypeToggles" "infoFacing" ]
      "Show the facing-direction info line."
    )
    (boolean [ "rendering" "enable" ] [ "Generic" "mainRenderingToggle" "enabled" ]
      "Enable MiniHUD rendering, including info lines and overlays."
    )
    (boolean [ "overlays" "lightLevel" "enable" ] [ "RendererToggles" "overlayLightLevel" ]
      "Enable the light-level overlay."
    )
  ];
  bindings = [
    (malilib.binding [ "toggleRendering" ] [ "Generic" "mainRenderingToggle" "hotkey" ]
      "Toggle all MiniHUD rendering."
    )
    (malilib.binding [ "toggleLightLevel" ] [ "RendererHotkeys" "overlayLightLevel" ]
      "Toggle the light-level overlay."
    )
    (malilib.binding [ "openSettings" ] [ "GenericHotkeys" "openConfigGui" ]
      "Open MiniHUD's settings screen."
    )
  ];
  instanceModule =
    { config, ... }:
    let
      cfg = config.integrations.minihud;
      values = merge "MiniHUD settings" (merge "MiniHUD settings" cfg.settings._serialized
        cfg.keybindings._serialized
      ) cfg.extraSettings;
    in
    {
      options.integrations.minihud = {
        enable = lib.mkEnableOption "typed MiniHUD settings and MaLiLib hotkeys";
        settings = lib.mkOption {
          type = declaredType settings;
          default = { };
          description = "Typed MiniHUD settings. Only declared settings are managed; enabling the integration does not install MiniHUD or MaLiLib.";
        };
        keybindings = lib.mkOption {
          type = declaredType bindings;
          default = { };
          description = "MiniHUD hotkeys, stored in minihud.json rather than options.txt. Values are MaLiLib keyboard/mouse names, ordered lists of names, or null to unbind. Omitted hotkeys and existing activation/context settings remain unmanaged.";
          example = lib.literalExpression ''
            {
              toggleRendering = null;
              toggleLightLevel = "L";
              openSettings = [ "H" "C" ];
            }
          '';
        };
        extraSettings = lib.mkOption {
          type = types.attrsOf ((pkgs.formats.json { }).type);
          default = { };
          description = "Additional raw MiniHUD JSON settings, including other hotkeys and their behavior settings. Objects merge recursively. Must not duplicate typed declarations or generic config declarations.";
        };
      };
      config = lib.mkIf cfg.enable {
        _integrationConfig = lib.optionalAttrs (values != { }) {
          "minihud.json" = {
            format = "json";
            settings = values;
          };
        };
      };
    };
in
{
  options.programs.nixrinth.instances = lib.mkOption {
    type = types.attrsOf (types.submodule instanceModule);
  };
}
