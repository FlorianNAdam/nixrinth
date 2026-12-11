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
    (boolean [ "biomes" "blending" ] "biome_blending" "Blend biome colors.")
    (boolean [ "biomes" "vanillaColors" ] "biome_colors_in_vanilla" "Use vanilla biome colors.")
    (boolean [ "caveMode" "allowed" ] "cave_mode_allowed" "Allow cave mode.")
    (boolean [ "caveMode" "legibleMaps" ] "legible_cave_maps" "Render legible cave maps.")
    (boolean [ "caveMode" "showStart" ] "display_cave_mode_start" "Show where cave mode started.")
    (boolean [ "chunks" "loadNew" ] "load_new_chunks" "Load newly generated chunks.")
    (boolean [ "chunks" "update" ] "update_chunks" "Update changed chunks.")
    (boolean [ "display" "coordinates" ] "display_coordinates" "Show coordinates.")
    (boolean [ "display" "distances" ] "display_map_distances" "Show map distances.")
    (boolean [ "display" "footsteps" ] "footsteps" "Show footsteps on the world map.")
    (boolean [ "display" "hoveredBiome" ] "display_hovered_biome" "Show the hovered biome.")
    (boolean [ "display" "openingAnimation" ] "opening_animation" "Animate opening the world map.")
    (boolean [ "display" "playerAsArrow" ] "display_player_as_arrow" "Render the player as an arrow.")
    (boolean [
      "display"
      "serverChunkRadius"
    ] "display_server_chunk_radius" "Show the server chunk radius.")
    (boolean [ "opacClaims" "enable" ] "display_opac_claims" "Show Open Parties and Claims claims.")
    (boolean [ "performance" "fastWriting" ] "force_fast_map_writing" "Force fast map writing.")
    (boolean [
      "radar"
      "enable"
    ] "display_minimap_radar" "Show the minimap's entity radar on the world map.")
    (boolean [
      "rendering"
      "adjustHeightForShortBlocks"
    ] "adjust_height_for_short_blocks" "Adjust height for short blocks.")
    (boolean [ "rendering" "flowers" ] "display_flowers" "Render flowers on the world map.")
    (boolean [ "rendering" "lighting" ] "lighting" "Render lighting on the world map.")
    (boolean [ "rendering" "skipWorld" ] "skip_world_render" "Skip rendering the world map background.")
    (boolean [
      "rendering"
      "stainedGlass"
    ] "display_stained_glass" "Show stained glass on the world map.")
    (boolean [ "rendering" "terrainDepth" ] "terrain_depth" "Render terrain depth.")
    (boolean [ "teleport" "allowed" ] "map_teleport_allowed" "Allow teleporting from the world map.")
    (boolean [ "teleport" "detectAmbiguousY" ] "detect_ambiguous_y" "Detect ambiguous Y coordinates.")
    (boolean [ "teleport" "partialY" ] "partial_y_teleport" "Allow partial Y teleport.")
    (boolean [ "trackedPlayers" "enable" ] "display_tracked_players" "Show tracked players.")
    (boolean [ "waypoints" "backgrounds" ] "waypoint_backgrounds" "Render waypoint backgrounds.")
    (boolean [ "waypoints" "enable" ] "waypoints" "Show waypoints on the world map.")
    (boolean [ "waypoints" "render" ] "render_waypoints" "Render waypoints.")
    (boolean [ "zoom" "buttons" ] "zoom_buttons" "Show zoom buttons.")
    (boolean [ "zoom" "display" ] "display_zoom" "Show the zoom level.")
    (boolean [ "zoom" "unlimitedIn" ] "unlimited_zoom_in" "Allow unlimited zoom in.")
    (boolean [ "zoom" "unlimitedOut" ] "unlimited_zoom_out" "Allow unlimited zoom out.")
  ];
  bindings = {
    openMap = "gui.xaero_open_map";
    openSettings = "gui.xaero_open_settings";
    toggleDimension = "gui.xaero_toggle_dimension";
    togglePacChunkClaims = "gui.xaero_toggle_pac_chunk_claims";
    toggleTrackedPlayersInWorld = "gui.xaero_toggle_tracked_players_in_world";
    toggleTrackedPlayersOnMap = "gui.xaero_toggle_tracked_players_on_map";
    worldMapServerSettings = "gui.xaero_world_map_server_settings";
    zoomIn = "gui.xaero_map_zoom_in";
    zoomOut = "gui.xaero_map_zoom_out";
  };
} args
