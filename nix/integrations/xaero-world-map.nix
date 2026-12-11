# Mappings checked against Fabric Xaero's World Map 1.47.2, Minecraft 26.3.
{ lib, pkgs, ... }@args:
let
  common = import ./xaero-common.nix { inherit lib; };
  inherit (common)
    boolean
    enum
    integer
    numberRange
    rawInteger
    stringList
    text
    ;
  arrowColors = {
    minimap = -2;
    team = -1;
    red = 0;
    green = 1;
    blue = 2;
    yellow = 3;
    purple = 4;
    white = 5;
    black = 6;
    legacy = 7;
  };
  blockColors = {
    accurate = 0;
    vanilla = 1;
  };
  terrainSlopes = {
    off = 0;
    legacy = 1;
    default_3d = 2;
    default_2d = 3;
  };
  caveModeType = {
    off = 0;
    layered = 1;
    full = 2;
  };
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
  ]
  ++ [
    (boolean [ "caveMode" "allowed" ] "cave_mode_allowed" "Allow cave mode.")
    (stringList [
      "caveMode"
      "allowedDimensions"
    ] "cave_mode_allowed_dimensions" "Dimensions where cave mode is allowed.")
    (integer [ "caveMode" "auto" ] "auto_cave_mode" (-1) 3 "Automatic cave mode threshold.")
    (integer [ "caveMode" "depth" ] "cave_mode_depth" 1 64 "Cave mode depth.")
    (enum [
      "caveMode"
      "defaultType"
    ] "default_cave_mode_type" caveModeType "Default cave mode type.")
    (boolean [ "caveMode" "legibleMaps" ] "legible_cave_maps" "Render legible cave maps.")
    (boolean [ "caveMode" "showStart" ] "display_cave_mode_start" "Show where cave mode started.")
    (numberRange [
      "caveMode"
      "toggleTimer"
    ] "cave_mode_toggle_timer" 0.0 10.0 "Cave mode toggle timer in seconds.")
  ]
  ++ [
    (boolean [ "chunks" "loadNew" ] "load_new_chunks" "Load newly generated chunks.")
    (boolean [ "chunks" "update" ] "update_chunks" "Update changed chunks.")
  ]
  ++ [
    (enum [ "display" "arrowColor" ] "arrow_color" arrowColors "Player arrow color.")
    (boolean [ "display" "coordinates" ] "display_coordinates" "Show coordinates.")
    (rawInteger [
      "display"
      "convertDistancesToKmAt"
    ] "convert_map_distances_to_km_at" "Distance at which map distances are shown in kilometers.")
    (integer [
      "display"
      "distancePrecision"
    ] "map_distance_precision" 0 10 "Map distance precision.")
    (boolean [ "display" "distances" ] "display_map_distances" "Show map distances.")
    (boolean [ "display" "footsteps" ] "footsteps" "Show footsteps on the world map.")
    (boolean [ "display" "hoveredBiome" ] "display_hovered_biome" "Show the hovered biome.")
    (boolean [ "display" "openingAnimation" ] "opening_animation" "Animate opening the world map.")
    (boolean [
      "display"
      "playerAsArrow"
    ] "display_player_as_arrow" "Render the player as an arrow.")
    (boolean [
      "display"
      "serverChunkRadius"
    ] "display_server_chunk_radius" "Show the server chunk radius.")
    (integer [
      "display"
      "writingDistance"
    ] "map_writing_distance" (-1) 32 "Maximum distance for writing the map; -1 disables the limit.")
  ]
  ++ [
    (integer [
      "opacClaims"
      "borderOpacity"
    ] "opac_claims_border_opacity" 1 100 "Open Parties and Claims border opacity.")
    (boolean [ "opacClaims" "enable" ] "display_opac_claims" "Show Open Parties and Claims claims.")
    (integer [
      "opacClaims"
      "fillOpacity"
    ] "opac_claims_fill_opacity" 1 100 "Open Parties and Claims fill opacity.")
  ]
  ++ [ (boolean [ "performance" "fastWriting" ] "force_fast_map_writing" "Force fast map writing.") ]
  ++ [
    (boolean [
      "radar"
      "enable"
    ] "display_minimap_radar" "Show the minimap's entity radar on the world map.")
  ]
  ++ [
    (boolean [
      "rendering"
      "adjustHeightForShortBlocks"
    ] "adjust_height_for_short_blocks" "Adjust height for short blocks.")
    (enum [ "rendering" "blockColors" ] "block_colors" blockColors "Block color mode.")
    (boolean [ "rendering" "flowers" ] "display_flowers" "Render flowers on the world map.")
    (boolean [ "rendering" "lighting" ] "lighting" "Render lighting on the world map.")
    (boolean [ "rendering" "skipWorld" ] "skip_world_render" "Skip rendering the world map background.")
    (boolean [
      "rendering"
      "stainedGlass"
    ] "display_stained_glass" "Show stained glass on the world map.")
    (boolean [ "rendering" "terrainDepth" ] "terrain_depth" "Render terrain depth.")
    (enum [ "rendering" "terrainSlopes" ] "terrain_slopes" terrainSlopes "Terrain slope mode.")
  ]
  ++ [
    (boolean [ "teleport" "allowed" ] "map_teleport_allowed" "Allow teleporting from the world map.")
    (text [
      "teleport"
      "commandFormat"
    ] "default_map_teleport_command_format" "Default world map teleport command format.")
    (text
      [
        "teleport"
        "commandDimensionFormat"
      ]
      "default_map_teleport_command_dimension_format"
      "Default cross-dimension teleport command format."
    )
    (text [
      "teleport"
      "commandPlayerFormat"
    ] "default_player_teleport_command_format" "Default player teleport command format.")
    (boolean [ "teleport" "detectAmbiguousY" ] "detect_ambiguous_y" "Detect ambiguous Y coordinates.")
    (boolean [ "teleport" "partialY" ] "partial_y_teleport" "Allow partial Y teleport.")
  ]
  ++ [
    (boolean [ "trackedPlayers" "enable" ] "display_tracked_players" "Show tracked players.")
  ]
  ++ [
    (boolean [ "waypoints" "backgrounds" ] "waypoint_backgrounds" "Render waypoint backgrounds.")
    (boolean [ "waypoints" "enable" ] "waypoints" "Show waypoints on the world map.")
    (numberRange [
      "waypoints"
      "minimumLocalZoom"
    ] "minimum_zoom_for_local_waypoints" 0.0 3.0 "Minimum zoom for local waypoints.")
    (boolean [ "waypoints" "render" ] "render_waypoints" "Render waypoints.")
    (numberRange [ "waypoints" "scale" ] "waypoint_scale" 0.5 5.0 "Waypoint scale.")
  ]
  ++ [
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
