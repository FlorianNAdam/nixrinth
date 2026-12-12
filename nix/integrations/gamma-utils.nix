# Settings and bindings checked against Gamma Utils Fabric 3.2.2 for Minecraft 26.3.
{ lib, pkgs, ... }:
let
  inherit (lib) types;
  inherit (import ./lib.nix { inherit lib; })
    binding
    boolean
    declaredType
    entry
    merge
    ;
  settings = [
    (entry [ "gamma" "toggleStrength" ] [ "gamma" "toggledGamma" ] types.int
      "Gamma strength selected by the toggle."
    )
    (entry [ "gamma" "step" ] [ "gamma" "gammaStep" ] types.int "Gamma adjustment per key press.")
    (boolean [ "gamma" "resetOnClose" ] [ "gamma" "resetOnClose" ] "Reset gamma when closing the game.")
    (entry [ "nightVision" "toggleStrength" ] [ "nightVision" "toggledNightVision" ] types.int
      "Night-vision strength selected by the toggle."
    )
    (entry [ "nightVision" "step" ] [ "nightVision" "nightVisionStep" ] types.int
      "Night-vision adjustment per key press."
    )
    (boolean [ "nightVision" "brightenFog" ] [ "nightVision" "brightenFogColor" ]
      "Brighten fog to match night vision."
    )
    (boolean [ "nightVision" "resetOnClose" ] [ "nightVision" "resetOnClose" ]
      "Reset night vision when closing the game."
    )
    (boolean [ "commands" "namespaced" ] [ "other" "namespacedCommands" ]
      "Use namespaced Gamma Utils commands; requires a restart."
    )
  ];
  bindings = lib.mapAttrsToList binding {
    gammaToggle = "key.gammautils.gammaToggle";
    increaseGamma = "key.gammautils.increaseGamma";
    decreaseGamma = "key.gammautils.decreaseGamma";
    maxGamma = "key.gammautils.maxGamma";
    minGamma = "key.gammautils.minGamma";
    nightVisionToggle = "key.gammautils.nightVisionToggle";
    increaseNightVision = "key.gammautils.increaseNightVision";
    decreaseNightVision = "key.gammautils.decreaseNightVision";
  };
  instanceModule =
    { config, ... }:
    let
      cfg = config.integrations.gammaUtils;
      values = merge "Gamma Utils settings" cfg.settings._serialized cfg.extraSettings;
    in
    {
      options.integrations.gammaUtils = {
        enable = lib.mkEnableOption "typed Gamma Utils settings and keybindings";
        settings = lib.mkOption {
          type = declaredType settings;
          default = { };
          description = "Selected persistent settings in gammautils.json. Only declared values are managed; runtime values remain unmanaged. Enabling this integration does not install the mod.";
        };
        extraSettings = lib.mkOption {
          type = types.attrsOf ((pkgs.formats.json { }).type);
          default = { };
          description = "Additional raw Gamma Utils JSON settings. Must not duplicate typed settings or generic config declarations.";
        };
        keybindings = lib.mkOption {
          type = declaredType bindings;
          default = { };
          description = "Gamma Utils bindings. Use full Minecraft input identifiers; null unbinds. Omitted bindings remain unmanaged.";
        };
      };
      config = lib.mkIf cfg.enable {
        _integrationConfig = lib.optionalAttrs (values != { }) {
          "gammautils.json" = {
            format = "json";
            settings = values;
          };
        };
        _integrationOptions = cfg.keybindings._serialized;
      };
    };
in
{
  options.programs.nixrinth.instances = lib.mkOption {
    type = types.attrsOf (types.submodule instanceModule);
  };
}
