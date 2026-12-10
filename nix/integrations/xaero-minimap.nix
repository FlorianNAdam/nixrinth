# Mappings checked against Fabric Xaero's Minimap 26.6.2, Minecraft 26.3.
{ lib, pkgs, ... }@args:
let
  common = import ./xaero-common.nix { inherit lib; };
  inherit (common) entry boolean;
in
common.mkIntegration {
  name = "xaeroMinimap";
  title = "Xaero's Minimap";
  id = "xaero-minimap";
  category = "waypoints";
  # Retain waypoint merge history from the former combined integration.
  stateDirectoryName = "xaero";
  configPath = "xaero/minimap/profiles/default.cfg";
  settings = [
    (
      (entry [ "shape" ] "minimap_shape" (lib.types.enum [
        "square"
        "circle"
      ]) "Minimap shape.")
      // {
        encode = value: if value == "square" then 0 else 1;
      }
    )
    (boolean [ "radar" "enable" ] "display_radar" "Show the entity radar.")
    (boolean [ "deathpoints" "enable" ] "deathpoints" "Create deathpoints.")
    (boolean [ "deathpoints" "showOld" ] "old_deathpoints" "Show older deathpoints.")
    (boolean [
      "deathpoints"
      "deleteReached"
    ] "delete_reached_deathpoints" "Delete reached deathpoints.")
    (boolean [ "flowers" ] "minimap_display_flowers" "Render flowers on the minimap.")
  ];
  bindings = {
    openSettings = "gui.xaero_minimap_settings";
    enlargeMap = "gui.xaero_enlarge_map";
    instantWaypoint = "gui.xaero_instant_waypoint";
    newWaypoint = "gui.xaero_new_waypoint";
    waypoints = "gui.xaero_waypoints_key";
    zoomIn = "gui.xaero_zoom_in";
    zoomOut = "gui.xaero_zoom_out";
    toggleMap = "gui.xaero_toggle_map";
  };
} args
