# Mappings checked against Fabric Xaero's World Map 1.47.2, Minecraft 26.3.
{ lib, pkgs, ... }@args:
let
  common = import ./xaero-common.nix { inherit lib; };
  inherit (common) boolean;
in
common.mkIntegration {
  name = "xaeroWorldMap";
  title = "Xaero's World Map";
  id = "xaero-world-map";
  category = "world_map";
  configPath = "xaero/world-map/profiles/default.cfg";
  settings = [
    (boolean [
      "radar"
      "enable"
    ] "display_minimap_radar" "Show the minimap's entity radar on the world map.")
    (boolean [ "openingAnimation" ] "opening_animation" "Animate opening the world map.")
    (boolean [ "flowers" ] "display_flowers" "Render flowers on the world map.")
  ];
  bindings = {
    openMap = "gui.xaero_open_map";
    openSettings = "gui.xaero_open_settings";
    zoomIn = "gui.xaero_map_zoom_in";
    zoomOut = "gui.xaero_map_zoom_out";
  };
} args
