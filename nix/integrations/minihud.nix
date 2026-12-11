# Mappings verified against MiniHUD 0.41.3 and MaLiLib 0.30.3 for Minecraft 26.3.
{ lib, pkgs, ... }:
let
  inherit (lib) types;
  inherit (import ./lib.nix { inherit lib; }) boolean declaredType merge;
  malilib = import ./malilib.nix { inherit lib; };

  firstLower =
    value:
    lib.toLower (builtins.substring 0 1 value)
    + builtins.substring 1 (builtins.stringLength value) value;
  firstUpper =
    value:
    lib.toUpper (builtins.substring 0 1 value)
    + builtins.substring 1 (builtins.stringLength value) value;
  camelCase =
    name:
    let
      words = lib.splitString " " name;
    in
    lib.concatStrings (
      lib.imap0 (index: word: if index == 0 then lib.toLower word else firstUpper word) words
    );
  # "infoTimeIRL" -> "timeIRL"; the one acronym suffix is lowercased as a unit.
  infoName =
    key:
    let
      suffix = lib.removePrefix "info" key;
    in
    if suffix == "FPS" then "fps" else firstLower suffix;

  # Every InfoTypeToggles key; option names drop the "info" prefix.
  infoKeys = [
    "infoFPS"
    "infoMemoryUsage"
    "infoTimeIRL"
    "infoTimeWorld"
    "infoWorldTimeFormatted"
    "infoCoordinates"
    "infoCoordinatesScaled"
    "infoBlockPosition"
    "infoChunkPosition"
    "infoBlockInChunk"
    "infoDimensionId"
    "infoFacing"
    "infoRotationYaw"
    "infoRotationPitch"
    "infoBlockBreakSpeed"
    "infoPlayerExperience"
    "infoSneaking"
    "infoSpeed"
    "infoSpeedAxis"
    "infoSpeedHV"
    "infoSprinting"
    "infoSculkWarningLevel"
    "infoServerTPS"
    "infoServux"
    "infoPing"
    "infoWeather"
    "infoTimeTotalModulo"
    "infoTimeDayModulo"
    "infoMobCaps"
    "infoParticleCount"
    "infoDifficulty"
    "infoEntities"
    "infoEntitiesClientWorld"
    "infoTileEntities"
    "infoLightLevel"
    "infoBiome"
    "infoBiomeRegistryName"
    "infoDistance"
    "infoLoadedChunksCount"
    "infoChunkSections"
    "infoChunkSectionsLine"
    "infoChunkUpdates"
    "infoRegionFile"
    "infoSlimeChunk"
    "infoLookingAtBlock"
    "infoLookingAtBlockInChunk"
    "infoBlockProperties"
    "infoBeeCount"
    "infoComparatorOutput"
    "infoHoneyLevel"
    "infoFurnaceXp"
    "infoEntityRegistryName"
    "infoLookingAtEntity"
    "infoLookingAtEffects"
    "infoLookingAtPlayerExp"
    "infoZombieConversion"
    "infoHorseSpeed"
    "infoHorseJump"
    "infoHorseMaxHealth"
    "infoPandaGene"
    "infoDolphinTreasure"
    "infoEntityVariant"
    "infoEntityHomePos"
    "infoEntityCopperAging"
  ];

  # Every RendererToggles key; option names keep the full key.
  rendererKeys = [
    "overlayBeaconRange"
    "overlayBiomeBorder"
    "overlayBlockGrid"
    "overlayConduitRange"
    "overlayLightningRodRange"
    "overlayLightLevel"
    "overlayRandomTicksFixed"
    "overlayRandomTicksPlayer"
    "overlayRegionFile"
    "overlaySlimeChunks"
    "overlaySpawnableColumnHeights"
    "overlaySpawnChunkReal"
    "overlaySpawnChunkPlayer"
    "overlayStructureMainToggle"
    "overlayVillagerInfo"
    "shapeRenderer"
    "debugChunkBorder"
    "debugEntityHitboxes"
    "debugBlockOutline"
    "debugWaterEnabled"
    "debugLavaEnabled"
    "debugHeightmapEnabled"
    "debugCollisionBoxEnabled"
    "debugSupportingBlock"
    "debugBlockLightEnabled"
    "debugSkyLightEnabled"
    "debugSkylightSectionsEnabled"
    "debugChunkLoading"
    "debugChunkSectionOctree"
    "debugChunkSectionPaths"
    "debugChunkSectionVisibility"
    "debugDataMainToggle"
    "debugPathfindingEnabled"
    "debugNeighborsUpdateEnabled"
    "debugRedstoneUpdateOrder"
    "debugStructuresEnabled"
    "debugVillageSectionsEnabled"
    "debugBrainEnabled"
    "debugPoiEnabled"
    "debugBeeDataEnabled"
    "debugRaidCenterEnabled"
    "debugGoalSelectorEnabled"
    "debugGameEventsEnabled"
    "debugBreezeJumpEnabled"
    "debugEntityBlockIntersectionEnabled"
  ];

  # Every StructureToggles key; option names are camelCased.
  structureNames = [
    "Abandoned Camp"
    "Ancient City"
    "Bastion Remnant"
    "Buried Treasure"
    "Desert Pyramid"
    "End City"
    "Igloo"
    "Jungle Temple"
    "Mansion"
    "Mineshaft"
    "Nether Fortress"
    "Nether Fossil"
    "Ocean Monument"
    "Ocean Ruin"
    "Pillager Outpost"
    "Ruined Portal"
    "Shipwreck"
    "Stronghold"
    "Trial Chambers"
    "Village"
    "Witch Hut"
    "Trail Ruins"
    "Unknown"
  ];

  infoSettings = map (
    key:
    boolean [ "info" (infoName key) ] [ "InfoTypeToggles" key ] "Show the ${infoName key} info line."
  ) infoKeys;
  rendererSettings = map (
    key: boolean [ "renderer" key ] [ "RendererToggles" key ] "Enable the ${key} renderer."
  ) rendererKeys;
  structureSettings = map (
    name:
    boolean [ "structure" (camelCase name) ] [ "StructureToggles" name ] "Show ${name} structures."
  ) structureNames;

  settings = [
    (boolean [ "renderer" "enable" ] [ "Generic" "mainRenderingToggle" "enabled" ]
      "Enable MiniHUD rendering, including info lines and overlays."
    )
  ]
  ++ infoSettings
  ++ rendererSettings
  ++ structureSettings;

  baseBindings = [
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
  infoBindings = map (
    key:
    malilib.binding [ "info" (infoName key) ] [ "InfoHotkeys" key ]
      "Toggle the ${infoName key} info line."
  ) infoKeys;
  # The light-level hotkey is the top-level toggleLightLevel binding.
  rendererBindings = map (
    key: malilib.binding [ "renderer" key ] [ "RendererHotkeys" key ] "Toggle the ${key} renderer."
  ) (lib.remove "overlayLightLevel" rendererKeys);
  structureBindings = map (
    name:
    malilib.binding
      [ "structure" (camelCase name) ]
      [
        "StructureHotkeys"
        ("Toggle " + name)
      ]
      "Toggle ${name} structures."
  ) structureNames;
  # openConfigGui is the top-level openSettings binding.
  genericBindings =
    map (key: malilib.binding [ "generic" key ] [ "GenericHotkeys" key ] "Trigger the ${key} action.")
      [
        "shapeEditor"
        "inventoryPreview"
        "inventoryPreviewToggleScreen"
        "moveShapeToPlayer"
        "requiredKey"
        "setDistanceReferencePoint"
      ];

  bindings = baseBindings ++ infoBindings ++ rendererBindings ++ structureBindings ++ genericBindings;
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
          description = "Complete MiniHUD 0.41.3 info, renderer and structure toggles, plus the main rendering toggle. Info options drop the info prefix (fps, timeIRL); renderer options keep the config key; structure options are camelCased. Colors, line orders and Generic scalar settings remain available through extraSettings. Only declared settings are managed.";
          example = lib.literalExpression ''
            {
              renderer.enable = true;
              info.coordinates = true;
              renderer.overlayLightLevel = true;
              structure.ancientCity = false;
            }
          '';
        };
        keybindings = lib.mkOption {
          type = declaredType bindings;
          default = { };
          description = "Complete MiniHUD MaLiLib hotkeys, stored in minihud.json. Top-level entries cover rendering, light level and settings; info/renderer/structure groups cover their toggles; generic covers the remaining MaLiLib actions. Values are key names, ordered chords, or null to unbind.";
          example = lib.literalExpression ''
            {
              toggleRendering = null;
              toggleLightLevel = "L";
              openSettings = [ "H" "C" ];
              info.coordinates = "C";
              renderer.debugChunkBorder = [ "LEFT_CONTROL" "B" ];
              structure.ancientCity = null;
            }
          '';
        };
        extraSettings = lib.mkOption {
          type = types.attrsOf ((pkgs.formats.json { }).type);
          default = { };
          description = "Additional raw MiniHUD JSON settings, including colors, line orders and hotkey behavior. Objects merge recursively. Must not duplicate typed declarations or generic config declarations.";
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
