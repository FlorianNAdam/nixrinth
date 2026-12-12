# Settings and bindings checked against QuickElytra 1.3.1 for Minecraft 26.3.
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
  items = types.listOf types.str;
  settings = [
    (boolean [ "elytra" "autoSwap" ] [ "autoSwapEnabled" ]
      "Swap to an elytra automatically on double jump."
    )
    (boolean [ "elytra" "fireworkOffhand" ] [ "fireworkSwapEnabled" ]
      "Move fireworks to the offhand when swapping to an elytra."
    )
    (boolean [ "elytra" "restockFireworks" ] [ "fireworkRestockEnabled" ]
      "Restock offhand fireworks from the inventory."
    )
    (boolean [ "alerts" "chat" ] [ "chatAlertsEnabled" ] "Show chat alerts.")
    (boolean [ "alerts" "sound" ] [ "soundAlertsEnabled" ] "Play sound alerts.")
    (entry [ "items" "elytra" ] [ "elytraSwapItems" ] items "Item IDs considered elytras for swapping.")
    (entry [ "items" "groundedOffhand" ] [ "groundedOffhandItems" ] items
      "Offhand item IDs used while grounded."
    )
    (entry [ "items" "offhand" ] [ "offhandSwapItems" ] items
      "Offhand item IDs used by the quick offhand swap."
    )
    (entry [ "items" "flyingOffhand" ] [ "flyingOffhandItems" ] items
      "Offhand item IDs used while flying."
    )
  ];
  bindings = lib.mapAttrsToList binding {
    equipElytra = "key.glitchifyed.quickelytra.equip_elytra";
    swapOffhand = "key.glitchifyed.quickelytra.equip_totem";
    toggleAutoSwap = "key.glitchifyed.quickelytra.automatic_elytra";
  };
  instanceModule =
    { config, ... }:
    let
      cfg = config.integrations.quickElytra;
      values = merge "QuickElytra settings" cfg.settings._serialized cfg.extraSettings;
    in
    {
      options.integrations.quickElytra = {
        enable = lib.mkEnableOption "typed QuickElytra settings and keybindings";
        settings = lib.mkOption {
          type = declaredType settings;
          default = { };
          description = "Selected settings in quick_hotkeys.json5. Only declared settings are managed; enabling this integration does not install the mod.";
        };
        extraSettings = lib.mkOption {
          type = types.attrsOf ((pkgs.formats.json { }).type);
          default = { };
          description = "Additional raw QuickElytra settings. Must not duplicate typed settings or generic config declarations.";
        };
        keybindings = lib.mkOption {
          type = declaredType bindings;
          default = { };
          description = "QuickElytra bindings. Use full Minecraft input identifiers; null unbinds. Omitted bindings remain unmanaged.";
        };
      };
      config = lib.mkIf cfg.enable {
        _integrationConfig = lib.optionalAttrs (values != { }) {
          "quick_hotkeys.json5" = {
            format = "json5";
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
