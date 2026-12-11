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
    (boolean [ "biomes" "blending" ] "minimap_biome_blending" "Blend biome colors.")
    (boolean [
      "biomes"
      "vanillaColors"
    ] "minimap_biomes_in_vanilla_colors" "Use vanilla biome colors.")
    (boolean [ "caveMode" "allowed" ] "minimap_cave_mode_allowed" "Allow cave mode.")
    (boolean [ "caveMode" "legibleMaps" ] "minimap_legible_cave_maps" "Render legible cave maps.")
    (boolean [
      "compass"
      "overEverything"
    ] "minimap_compass_over_everything" "Render the compass over everything.")
    (boolean [
      "deathpoints"
      "deleteReached"
    ] "delete_reached_deathpoints" "Delete reached deathpoints.")
    (boolean [ "deathpoints" "enable" ] "deathpoints" "Create deathpoints.")
    (boolean [ "deathpoints" "showOld" ] "old_deathpoints" "Show older deathpoints.")
    (boolean [ "display" "enable" ] "display_minimap" "Show the minimap.")
    (boolean [
      "display"
      "hideUnderF3"
    ] "hide_minimap_under_f3" "Hide the minimap while the debug screen is open.")
    (boolean [
      "display"
      "hideUnderScreen"
    ] "hide_minimap_under_screen" "Hide the minimap under screens.")
    (boolean [ "display" "northLocked" ] "minimap_north_locked" "Keep the minimap north-locked.")
    (boolean [ "display" "safeMode" ] "minimap_safe_mode" "Keep the minimap in safe mode.")
    (
      (entry [ "display" "shape" ] "minimap_shape" (lib.types.enum [
        "square"
        "circle"
      ]) "Minimap shape.")
      // {
        encode = value: if value == "square" then 0 else 1;
      }
    )
    (boolean [
      "display"
      "worldMapChunks"
    ] "minimap_display_world_map_chunks" "Show world map chunks on the minimap.")
    (boolean [
      "enlarged"
      "centered"
    ] "minimap_centered_when_enlarged" "Center the minimap when enlarged.")
    (boolean [
      "enlarged"
      "keepUnlocked"
    ] "keep_enlarged_minimap_unlocked" "Keep the enlarged minimap unlocked.")
    (boolean [
      "enlarged"
      "toggled"
    ] "minimap_toggled_enlarged" "Keep the minimap enlarged when toggled.")
    (boolean [
      "opacClaims"
      "current"
    ] "minimap_display_opac_current_claim" "Show the current Open Parties and Claims claim.")
    (boolean [
      "opacClaims"
      "enable"
    ] "minimap_display_opac_claims" "Show Open Parties and Claims claims.")
    (boolean [ "radar" "enable" ] "display_radar" "Show the entity radar.")
    (boolean [
      "radar"
      "hideInvisibleEntities"
    ] "radar_hide_invisible_entities" "Hide invisible entities from the radar.")
    (boolean [ "radar" "smoothDots" ] "radar_smooth_dots" "Smooth entity radar dots.")
    (boolean [
      "rendering"
      "adjustHeightForShortBlocks"
    ] "minimap_adjust_height_for_short_blocks" "Adjust height for short blocks.")
    (boolean [ "rendering" "antiAliasing" ] "minimap_anti_aliasing" "Enable anti-aliasing.")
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
    (boolean [ "slimeChunks" "enable" ] "minimap_slime_chunks" "Show slime chunks.")
    (boolean [
      "slimeChunks"
      "openScreen"
    ] "minimap_open_slime_chunks_screen" "Open the slime chunks screen.")
    (boolean [
      "trackedPlayers"
      "inWorld"
    ] "tracked_players_in_world" "Show tracked players in the world.")
    (boolean [
      "trackedPlayers"
      "onMinimap"
    ] "tracked_players_on_minimap" "Show tracked players on the minimap.")
    (boolean [ "waypoints" "allSets" ] "waypoints_all_sets" "Show waypoints from all sets.")
    (boolean [
      "waypoints"
      "distanceInMenu"
    ] "waypoint_distance_in_menu" "Show waypoint distances in the menu.")
    (boolean [ "waypoints" "hideCoordinates" ] "hide_waypoint_coordinates" "Hide waypoint coordinates.")
    (boolean [ "waypoints" "inWorld" ] "waypoints_in_world" "Show waypoints in the world.")
    (boolean [
      "waypoints"
      "maxDistanceDimensionScale"
    ] "waypoint_max_distance_dimension_scale" "Scale the waypoint maximum distance by dimension.")
    (boolean [
      "waypoints"
      "nameInWorld"
    ] "waypoint_name_in_world" "Show waypoint names in the world.")
    (boolean [
      "waypoints"
      "newToBottom"
    ] "new_waypoints_to_bottom" "Add new waypoints to the bottom of the list.")
    (boolean [ "waypoints" "onMinimap" ] "waypoints_on_minimap" "Show waypoints on the minimap.")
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
    (boolean [
      "waypoints"
      "temporaryGlobal"
    ] "temporary_waypoints_global" "Show temporary waypoints globally.")
    (boolean [
      "waystones"
      "discovered"
    ] "discovered_waystone_waypoints" "Show discovered waystone waypoints.")
    (boolean [ "waystones" "other" ] "other_waystone_waypoints" "Show other waystone waypoints.")
    (boolean [ "zoom" "furtherOut" ] "minimap_further_zoomout" "Allow further zoom out.")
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
