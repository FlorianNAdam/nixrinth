# Mappings checked against Fabric Xaero's Minimap 26.6.2, Minecraft 26.3.
{ lib, pkgs, ... }@args:
let
  common = import ./xaero-common.nix { inherit lib; };
  inherit (common)
    boolean
    checkedInteger
    enum
    integer
    numberRange
    palette
    rawInteger
    stringList
    text
    ;
  paletteOff = palette // {
    off = -1;
  };
  arrowColors = {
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
  shape = {
    square = 0;
    circle = 1;
  };
  pushBox = {
    off = 0;
    normal = 1;
    screen_height = 2;
  };
  frame = {
    default = 0;
    colored_thick = 1;
    colored_thin = 2;
    off = 3;
  };
  dotsStyle = {
    default = 0;
    legacy = 1;
  };
  mainEntity = {
    crosshair = 0;
    dot = 1;
    arrow = 2;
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
  compassLocation = {
    off = 0;
    inside_frame = 1;
    on_frame = 2;
  };
  infoDisplayAlignment = {
    center = 0;
    left = 1;
    right = 2;
  };
  multipleWaypointsInfo = {
    off = 0;
    while_sneaking = 1;
    always = 2;
  };
  waypointDistanceInWorld = {
    off = 0;
    looking_at = 1;
    all = 2;
  };
  hideWorldNames = {
    off = 0;
    partial = 1;
    full = 2;
  };
  minimapSize = value: value == 0 || (value >= 55 && value <= 250);
  manualCaveModeStart =
    value: value == 2147483647 || (value >= -57 && value <= 319 && lib.mod (value + 65) 8 == 0);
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
    (boolean [ "biomes" "blending" ] "minimap_biome_blending" "Blend biome colors.")
    (boolean [
      "biomes"
      "vanillaColors"
    ] "minimap_biomes_in_vanilla_colors" "Use vanilla biome colors.")
  ]
  ++ [
    (boolean [ "caveMode" "allowed" ] "minimap_cave_mode_allowed" "Allow cave mode.")
    (stringList [
      "caveMode"
      "allowedDimensions"
    ] "minimap_cave_mode_allowed_dimensions" "Dimensions where cave mode is allowed.")
    (integer [ "caveMode" "auto" ] "minimap_auto_cave_mode" 0 3 "Automatic cave mode threshold.")
    (integer [ "caveMode" "depth" ] "minimap_cave_mode_depth" 0 64 "Cave mode depth.")
    (integer [ "caveMode" "extraZoom" ] "minimap_cave_mode_extra_zoom" 1 4 "Extra cave mode zoom.")
    (boolean [ "caveMode" "legibleMaps" ] "minimap_legible_cave_maps" "Render legible cave maps.")
    (checkedInteger [
      "caveMode"
      "manualStart"
    ] "minimap_manual_cave_mode_start" manualCaveModeStart "Manual cave mode start height.")
    (numberRange [
      "caveMode"
      "toggleTimer"
    ] "minimap_cave_mode_toggle_timer" 1000 10000 "Cave mode toggle timer in milliseconds.")
  ]
  ++ [
    (enum [ "compass" "location" ] "minimap_compass_location" compassLocation "Compass location.")
    (enum [
      "compass"
      "northShadowColor"
    ] "minimap_compass_north_shadow_color" paletteOff "North compass shadow color.")
    (boolean [
      "compass"
      "overEverything"
    ] "minimap_compass_over_everything" "Render the compass over everything.")
    (integer [ "compass" "scale" ] "minimap_compass_scale" 0 17 "Compass scale.")
    (enum [ "compass" "shadowColor" ] "minimap_compass_shadow_color" palette "Compass shadow color.")
  ]
  ++ [
    (boolean [
      "deathpoints"
      "deleteReached"
    ] "delete_reached_deathpoints" "Delete reached deathpoints.")
    (boolean [ "deathpoints" "enable" ] "deathpoints" "Create deathpoints.")
    (boolean [ "deathpoints" "showOld" ] "old_deathpoints" "Show older deathpoints.")
  ]
  ++ [
    (enum [ "display" "arrowColor" ] "minimap_arrow_color" arrowColors "Player arrow color.")
    (integer [ "display" "arrowOpacity" ] "minimap_arrow_opacity" 1 100 "Player arrow opacity.")
    (numberRange [ "display" "arrowScale" ] "minimap_arrow_scale" 1.5 2.0 "Player arrow scale.")
    (enum [
      "display"
      "bossHealthPushBox"
    ] "boss_health_push_box" pushBox "Boss health push-box mode.")
    (enum [ "display" "chunkGrid" ] "minimap_chunk_grid" paletteOff "Chunk grid color.")
    (integer [
      "display"
      "chunkGridLineWidth"
    ] "minimap_chunk_grid_line_width" 1 8 "Chunk grid line width.")
    (boolean [ "display" "enable" ] "display_minimap" "Show the minimap.")
    (enum [ "display" "frame" ] "minimap_frame" frame "Minimap frame style.")
    (enum [ "display" "frameColor" ] "minimap_frame_color" palette "Minimap frame color.")
    (boolean [
      "display"
      "hideUnderF3"
    ] "hide_minimap_under_f3" "Hide the minimap while the debug screen is open.")
    (boolean [
      "display"
      "hideUnderScreen"
    ] "hide_minimap_under_screen" "Hide the minimap under screens.")
    (enum [
      "display"
      "infoDisplayAlignment"
    ] "minimap_info_display_alignment" infoDisplayAlignment "Info display alignment.")
    (integer [
      "display"
      "infoDisplayBackgroundOpacity"
    ] "minimap_info_display_background_opacity" 1 100 "Info display background opacity.")
    (boolean [ "display" "northLocked" ] "minimap_north_locked" "Keep the minimap north-locked.")
    (integer [ "display" "opacity" ] "minimap_opacity" 30 100 "Minimap opacity.")
    (enum [
      "display"
      "potionEffectPushBox"
    ] "potion_effect_push_box" pushBox "Potion effect push-box mode.")
    (integer [ "display" "renderLayer" ] "hud_render_layer" 0 100 "HUD render layer.")
    (enum [ "display" "shape" ] "minimap_shape" shape "Minimap shape.")
    (checkedInteger [
      "display"
      "size"
    ] "minimap_size" minimapSize "Minimap size in pixels; 0 selects auto.")
    (integer [ "display" "uiScale" ] "minimap_ui_scale" 1 11 "Minimap UI scale.")
    (integer [
      "display"
      "undiscoveredOpacity"
    ] "minimap_undiscovered_opacity" 0 100 "Undiscovered area opacity.")
    (boolean [
      "display"
      "worldMapChunks"
    ] "minimap_display_world_map_chunks" "Show world map chunks on the minimap.")
  ]
  ++ [
    (boolean [
      "enlarged"
      "centered"
    ] "minimap_centered_when_enlarged" "Center the minimap when enlarged.")
    (boolean [
      "enlarged"
      "keepUnlocked"
    ] "keep_enlarged_minimap_unlocked" "Keep the enlarged minimap unlocked.")
    (integer [ "enlarged" "zoom" ] "minimap_enlarged_zoom" 0 6 "Enlarged minimap zoom; 0 selects auto.")
  ]
  ++ [
    (enum [ "lightOverlay" "color" ] "minimap_light_overlay_color" palette "Light overlay color.")
    (integer [
      "lightOverlay"
      "maxLight"
    ] "minimap_light_overlay_max_light" 0 15 "Maximum light level.")
    (integer [
      "lightOverlay"
      "minLight"
    ] "minimap_light_overlay_min_light" 0 15 "Minimum light level.")
    (integer [ "lightOverlay" "type" ] "minimap_light_overlay_type" (
      -3
    ) 3 "Light overlay type; negative values are allowed by the mod.")
  ]
  ++ [
    (integer [
      "opacClaims"
      "borderOpacity"
    ] "minimap_opac_claim_border_opacity" 1 100 "Open Parties and Claims border opacity.")
    (boolean [
      "opacClaims"
      "current"
    ] "minimap_display_opac_current_claim" "Show the current Open Parties and Claims claim.")
    (boolean [
      "opacClaims"
      "enable"
    ] "minimap_display_opac_claims" "Show Open Parties and Claims claims.")
    (integer [
      "opacClaims"
      "fillOpacity"
    ] "minimap_opac_claim_fill_opacity" 1 100 "Open Parties and Claims fill opacity.")
  ]
  ++ [
    (enum [ "radar" "dotsStyle" ] "radar_dots_style" dotsStyle "Radar dot style.")
    (boolean [ "radar" "enable" ] "display_radar" "Show the entity radar.")
    (boolean [
      "radar"
      "hideInvisibleEntities"
    ] "radar_hide_invisible_entities" "Hide invisible entities from the radar.")
    (integer [ "radar" "mainDotSize" ] "radar_main_dot_size" 1 4 "Main entity dot size.")
    (enum [ "radar" "mainEntity" ] "radar_main_entity" mainEntity "Main entity indicator style.")
    (numberRange [ "radar" "nameScale" ] "radar_name_scale" 1.0 3.0 "Radar name scale.")
    (boolean [ "radar" "smoothDots" ] "radar_smooth_dots" "Smooth entity radar dots.")
  ]
  ++ [
    (boolean [
      "rendering"
      "adjustHeightForShortBlocks"
    ] "minimap_adjust_height_for_short_blocks" "Adjust height for short blocks.")
    (boolean [ "rendering" "antiAliasing" ] "minimap_anti_aliasing" "Enable anti-aliasing.")
    (enum [ "rendering" "blockColors" ] "minimap_block_colors" blockColors "Block color mode.")
    (boolean [
      "rendering"
      "blockTransparency"
    ] "minimap_block_transparency" "Render block transparency.")
    (boolean [ "rendering" "flowers" ] "minimap_display_flowers" "Render flowers on the minimap.")
    (boolean [ "rendering" "lighting" ] "minimap_lighting" "Render lighting on the minimap.")
    (boolean [ "rendering" "redstone" ] "minimap_display_redstone" "Show redstone on the minimap.")
    (boolean [
      "rendering"
      "stainedGlass"
    ] "minimap_display_stained_glass" "Show stained glass on the minimap.")
    (boolean [ "rendering" "terrainDepth" ] "minimap_terrain_depth" "Render terrain depth.")
    (enum [ "rendering" "terrainSlopes" ] "minimap_terrain_slopes" terrainSlopes "Terrain slope mode.")
  ]
  ++ [
    (boolean [ "slimeChunks" "enable" ] "minimap_slime_chunks" "Show slime chunks.")
    (boolean [
      "slimeChunks"
      "openScreen"
    ] "minimap_open_slime_chunks_screen" "Open the slime chunks screen.")
  ]
  ++ [
    (boolean [
      "trackedPlayers"
      "inWorld"
    ] "tracked_players_in_world" "Show tracked players in the world.")
    (integer [
      "trackedPlayers"
      "minimapIconScale"
    ] "tracked_player_minimap_icon_scale" 0 17 "Tracked player minimap icon scale.")
    (boolean [
      "trackedPlayers"
      "onMinimap"
    ] "tracked_players_on_minimap" "Show tracked players on the minimap.")
    (integer [
      "trackedPlayers"
      "worldIconScale"
    ] "tracked_player_world_icon_scale" 0 17 "Tracked player world icon scale.")
    (integer [
      "trackedPlayers"
      "worldNameScale"
    ] "tracked_player_world_name_scale" 0 17 "Tracked player world name scale.")
  ]
  ++ [
    (boolean [ "waypoints" "allSets" ] "waypoints_all_sets" "Show waypoints from all sets.")
    (numberRange [
      "waypoints"
      "closeScaleInWorld"
    ] "waypoint_close_scale_in_world" 0.125 8.0 "Waypoint close scale in the world.")
    (rawInteger [
      "waypoints"
      "convertDistanceToKmAt"
    ] "waypoint_convert_distance_to_km_at" "Threshold for converting waypoint distances to kilometers.")
    (boolean [
      "waypoints"
      "distanceInMenu"
    ] "waypoint_distance_in_menu" "Show waypoint distances in the menu.")
    (enum [
      "waypoints"
      "distanceInWorld"
    ] "waypoint_distance_in_world" waypointDistanceInWorld "Waypoint distance display in the world.")
    (integer [
      "waypoints"
      "distancePrecision"
    ] "waypoint_distance_precision" 0 10 "Waypoint distance precision.")
    (integer [
      "waypoints"
      "distanceScaleInWorld"
    ] "waypoint_distance_scale_in_world" 0 17 "Waypoint distance scale in the world.")
    (boolean [ "waypoints" "hideCoordinates" ] "hide_waypoint_coordinates" "Hide waypoint coordinates.")
    (enum [
      "waypoints"
      "hideWorldNames"
    ] "hide_world_names" hideWorldNames "Hide waypoint names in the world.")
    (integer [
      "waypoints"
      "horizontalPointingAngle"
    ] "waypoint_horizontal_pointing_angle" 1 180 "Waypoint horizontal pointing angle.")
    (integer [
      "waypoints"
      "iconScaleInWorld"
    ] "waypoint_icon_scale_in_world" 0 17 "Waypoint icon scale in the world.")
    (integer [
      "waypoints"
      "iconScaleOnMinimap"
    ] "waypoint_icon_scale_on_minimap" 0 17 "Waypoint icon scale on the minimap.")
    (boolean [ "waypoints" "inWorld" ] "waypoints_in_world" "Show waypoints in the world.")
    (rawInteger [ "waypoints" "maxDistance" ] "waypoint_max_distance" "Maximum waypoint distance.")
    (boolean [
      "waypoints"
      "maxDistanceDimensionScale"
    ] "waypoint_max_distance_dimension_scale" "Scale the waypoint maximum distance by dimension.")
    (numberRange [
      "waypoints"
      "minDistanceInWorld"
    ] "waypoint_min_distance_in_world" 1.0 100.0 "Minimum waypoint distance in the world.")
    (enum [
      "waypoints"
      "multipleInfo"
    ] "multiple_waypoints_info" multipleWaypointsInfo "Multiple waypoint info display.")
    (boolean [
      "waypoints"
      "nameInWorld"
    ] "waypoint_name_in_world" "Show waypoint names in the world.")
    (integer [
      "waypoints"
      "nameScaleInWorld"
    ] "waypoint_name_scale_in_world" 0 17 "Waypoint name scale in the world.")
    (boolean [
      "waypoints"
      "newToBottom"
    ] "new_waypoints_to_bottom" "Add new waypoints to the bottom of the list.")
    (boolean [ "waypoints" "onMinimap" ] "waypoints_on_minimap" "Show waypoints on the minimap.")
    (integer [
      "waypoints"
      "opacityInWorld"
    ] "waypoint_opacity_in_world" 10 100 "Waypoint opacity in the world.")
    (integer [
      "waypoints"
      "opacityOnMinimap"
    ] "waypoint_opacity_on_minimap" 10 100 "Waypoint opacity on the minimap.")
    (boolean [
      "waypoints"
      "partialYTeleport"
    ] "waypoint_partial_y_teleport" "Allow partial Y waypoint teleport.")
    (boolean [
      "waypoints"
      "shortDistanceInWorld"
    ] "waypoint_short_distance_in_world" "Show short waypoint distances in the world.")
    (boolean [
      "waypoints"
      "switchAutoOnDeath"
    ] "switch_auto_waypoints_on_death" "Switch to automatic waypoints on death.")
    (boolean [
      "waypoints"
      "teleportCrossDimension"
    ] "waypoint_teleport_cross_dimension" "Allow waypoint teleport across dimensions.")
    (text [
      "waypoints"
      "teleportFormat"
    ] "default_waypoint_teleport_format" "Default waypoint teleport command format.")
    (text [
      "waypoints"
      "teleportRotationFormat"
    ] "default_waypoint_teleport_rotation_format" "Default waypoint teleport rotation format.")
    (boolean [
      "waypoints"
      "temporaryGlobal"
    ] "temporary_waypoints_global" "Show temporary waypoints globally.")
    (integer [
      "waypoints"
      "verticalPointingAngle"
    ] "waypoint_vertical_pointing_angle" 1 180 "Waypoint vertical pointing angle.")
  ]
  ++ [
    (boolean [
      "waystones"
      "discovered"
    ] "discovered_waystone_waypoints" "Show discovered waystone waypoints.")
    (boolean [ "waystones" "other" ] "other_waystone_waypoints" "Show other waystone waypoints.")
  ]
  ++ [
    (boolean [ "zoom" "furtherOut" ] "minimap_further_zoomout" "Allow further zoom out.")
    (integer [ "zoom" "level" ] "minimap_zoom" 1 6 "Minimap zoom level.")
  ];
  bindings = {
    alternativeListPlayers = "gui.xaero_alternative_list_players";
    displayAllSets = "gui.xaero_display_all_sets";
    enlargeMap = "gui.xaero_enlarge_map";
    instantWaypoint = "gui.xaero_instant_waypoint";
    minimapServerProfiles = "gui.xaero_minimap_server_profiles";
    newWaypoint = "gui.xaero_new_waypoint";
    openSettings = "gui.xaero_minimap_settings";
    quickConfirm = "gui.xaero_quick_confirm";
    reverseEntityRadar = "gui.xaero_reverse_entity_radar";
    switchWaypointSet = "gui.xaero_switch_waypoint_set";
    toggleEntityRadar = "gui.xaero_toggle_entity_radar";
    toggleGrid = "gui.xaero_toggle_grid";
    toggleLightOverlay = "gui.xaero_toggle_light_overlay";
    toggleManualCaveMode = "gui.xaero_toggle_manual_cave_mode";
    toggleMap = "gui.xaero_toggle_map";
    toggleMapWaypoints = "gui.xaero_toggle_map_waypoints";
    toggleSlime = "gui.xaero_toggle_slime";
    toggleWaypoints = "gui.xaero_toggle_waypoints";
    waypoints = "gui.xaero_waypoints_key";
    zoomIn = "gui.xaero_zoom_in";
    zoomOut = "gui.xaero_zoom_out";
  };
} args
