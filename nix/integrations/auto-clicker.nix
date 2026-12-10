# Mappings and initial values verified against Auto Clicker Fabric 26.3.0.1.
# Covers all 14 persisted Config fields and both Minecraft keybindings.
{ lib, pkgs, ... }:
let
  inherit (lib) types;
  inherit (import ./lib.nix { inherit lib; })
    entry
    boolean
    binding
    declaredType
    merge
    ;
  actionSettings = action: [
    (boolean [ action "enable" ] [ action "active" ]
      "Include ${action} when Auto Clicker is toggled on. This does not activate the mod on startup."
    )
    (boolean [ action "spamming" ] [ action "spamming" ]
      "Repeatedly press ${action} instead of holding it. For left click, spamming takes precedence over cooldown mode."
    )
    (entry [ action "intervalTicks" ] [ action "cpt" ] (types.ints.between 0 2147483647)
      "Spam timeout in game ticks, stored as cpt; not clicks per second. Used only when spamming. Zero uses the mod's fastest alternating press/release behavior."
    )
  ];
  settings =
    lib.concatMap actionSettings [
      "leftClick"
      "rightClick"
      "jump"
    ]
    ++ [
      (boolean [ "leftClick" "respectCooldown" ] [ "leftClick" "respectCooldown" ]
        "Wait for the attack cooldown in non-spamming mode."
      )
      (boolean [ "leftClick" "respectShield" ] [ "leftClick" "respectShield" ]
        "Skip entity attacks while using a shield."
      )
      (boolean [ "leftClick" "mobMode" ] [ "leftClick" "mobMode" ]
        "In cooldown mode, attack only when aiming at a living, attackable entity."
      )
      (boolean [ "hud" "enable" ] [ "hudConfig" "enabled" ] "Show the Auto Clicker HUD.")
      (entry [ "hud" "location" ] [ "hudConfig" "location" ] (types.enum [
        "top-left"
        "top-right"
        "bottom-left"
        "bottom-right"
      ]) "HUD corner.")
    ];
  bindings = lib.mapAttrsToList binding {
    toggleHold = "keybinding.toggle-hold";
    openSettings = "keybinding.open-gui";
  };
  # Auto Clicker deserializes a full Config and dereferences the click/jump
  # objects on startup. A new HUD-only config would leave those objects null.
  initialSettings = {
    leftClick = {
      active = false;
      spamming = false;
      cpt = 0;
      respectCooldown = false;
      respectShield = false;
      mobMode = false;
    };
    rightClick = {
      active = false;
      spamming = false;
      cpt = 0;
    };
    jump = {
      active = false;
      spamming = false;
      cpt = 0;
    };
    hudConfig = {
      enabled = true;
      location = "top-left";
    };
  };
  instanceModule =
    { config, ... }:
    let
      cfg = config.integrations.autoClicker;
      values = merge "Auto Clicker settings" cfg.settings._serialized cfg.extraSettings;
    in
    {
      options.integrations.autoClicker = {
        enable = lib.mkEnableOption "typed Auto Clicker settings and keybindings";
        settings = lib.mkOption {
          type = declaredType settings;
          default = { };
          description = "Complete persisted settings schema for Auto Clicker Fabric 26.3.0.1: leftClick, rightClick and jump behavior, plus HUD visibility and location. Only declared settings are managed; enabling the integration does not install the mod.";
          example = lib.literalExpression ''
            {
              leftClick = {
                enable = true;
                spamming = false;
                respectCooldown = true;
                respectShield = true;
                mobMode = true;
              };
              rightClick = {
                enable = true;
                spamming = true;
                intervalTicks = 4;
              };
              jump.enable = false;
              hud = {
                enable = true;
                location = "top-right";
              };
            }
          '';
        };
        extraSettings = lib.mkOption {
          type = types.attrsOf ((pkgs.formats.json { }).type);
          default = { };
          description = "Additional raw JSON settings. Objects merge recursively; arrays replace whole values. Must not duplicate typed settings or generic config declarations.";
        };
        keybindings = lib.mkOption {
          type = declaredType bindings;
          default = { };
          description = "Auto Clicker bindings. Use full Minecraft input identifiers; null unbinds. Omitted bindings remain unmanaged.";
        };
      };
      config = lib.mkIf cfg.enable {
        _integrationConfig = lib.optionalAttrs (values != { }) {
          "auto-clicker-fabric.json" = {
            format = "json";
            settings = values;
            inherit initialSettings;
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
