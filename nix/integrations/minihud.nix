# Mappings verified against MiniHUD 0.41.3 and MaLiLib 0.30.3 for Minecraft 26.3.
{ lib, pkgs, ... }:
let
  inherit (lib) types;
  inherit (import ./lib.nix { inherit lib; })
    boolean
    declaredType
    entry
    merge
    ;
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

  genericBools = [
    "axolotlTooltips"
    "beaconRangeOverlayCheckPrimaryEffect"
    "beeTooltips"
    "biomeOverlayFixed"
    "biomeOverlaySingleColor"
    "bundleDisplayBgColor"
    "bundleDisplayRequireShift"
    "bundlePreview"
    "bundleTooltips"
    "conduitRangeOverlayOutlines"
    "conduitRangeOverlayThrough"
    "customModelTooltips"
    "disableVanillaBeeTooltips"
    "displayEndClock"
    "displayFileOpsFeedback"
    "dontClearStoredSeedOnDimensionChange"
    "entityDataSyncBackup"
    "entityDataSyncBackupOpenToLan"
    "foodTooltips"
    "honeyTooltips"
    "inventoryPreviewEnabled"
    "inventoryPreviewVillagerBGColor"
    "itemModelTooltips"
    "itemModelTooltipsShowVanilla"
    "lightLevelAutoHeight"
    "lightLevelCollisionCheck"
    "lightLevelColoredNumbers"
    "lightLevelNumberRotation"
    "lightLevelRenderThrough"
    "lightLevelSkipBlockCheck"
    "lightLevelUnderWater"
    "lightningRodRangeOverlayCombineQuads"
    "lodestoneTooltips"
    "mapPreview"
    "mapPreviewRequireShift"
    "offsetSubtitleHud"
    "requireSneak"
    "shulkerBoxPreview"
    "shulkerDisplayBgColor"
    "shulkerDisplayEnderChest"
    "shulkerDisplayRequireShift"
    "slimeChunkRenderThrough"
    "slimeChunkTopToPlayer"
    "sortLinesByLength"
    "sortLinesReversed"
    "spawnPlayerOuterOverlayEnabled"
    "spawnPlayerRedstoneOverlayEnabled"
    "spawnRealOuterOverlayEnabled"
    "spawnRealRedstoneOverlayEnabled"
    "structuresRenderOutlines"
    "structuresRenderOutlinesWhite"
    "structuresRenderThrough"
    "useCustomizedCoordinateFormat"
    "useFontShadow"
    "useTextBackground"
    "villagerConversionTicks"
    "villagerOfferEnchantmentBooks"
    "villagerOfferHighestLevelOnly"
    "villagerOfferLowestPriceNearby"
    "villagerOfferPriceRange"
  ];

  genericIntegers = [
    {
      key = "biomeOverlayRange";
      min = 0;
      max = 32;
    }
    {
      key = "biomeOverlayRangeVertical";
      min = 0;
      max = 32;
    }
    {
      key = "blockGridOverlayRadius";
      min = 0;
      max = 128;
    }
    {
      key = "bundleDisplayRowWidth";
      min = 6;
      max = 9;
    }
    {
      key = "bundleTooltipsFillLevel";
      min = 1;
      max = 64;
    }
    {
      key = "lightLevelRange";
      min = 1;
      max = 64;
    }
    {
      key = "lightLevelThresholdDim";
      min = 0;
      max = 15;
    }
    {
      key = "lightLevelThresholdSafe";
      min = 0;
      max = 15;
    }
    {
      key = "mapPreviewSize";
      min = 16;
      max = 512;
    }
    {
      key = "slimeChunkOverlayRadius";
      min = -1;
      max = 40;
    }
    {
      key = "spawnableColumnHeightsOverlayRadius";
      min = 0;
      max = 128;
    }
  ];

  genericNumbers = [
    {
      key = "defaultLineWidth";
      min = 0.5;
      max = 10.0;
    }
    {
      key = "fontScale";
      min = 0.01;
      max = 100.0;
    }
    {
      key = "lightLevelMarkerSize";
      min = 0.0;
      max = 1.0;
    }
    {
      key = "lightLevelNumberOffsetBlockX";
      min = 0.0;
      max = 1.0;
    }
    {
      key = "lightLevelNumberOffsetBlockY";
      min = 0.0;
      max = 1.0;
    }
    {
      key = "lightLevelNumberOffsetSkyX";
      min = 0.0;
      max = 1.0;
    }
    {
      key = "lightLevelNumberOffsetSkyY";
      min = 0.0;
      max = 1.0;
    }
    {
      key = "lightLevelRenderOffset";
      min = 0.0;
      max = 1.0;
    }
    {
      key = "villagerOfferPriceThreshold";
      min = 0.0;
      max = 1.0;
    }
    {
      key = "villagerTextScale";
      min = 0.5;
      max = 5.0;
    }
  ];

  genericEnums = [
    {
      key = "blockGridOverlayMode";
      values = [
        "all"
        "non_air"
        "adjacent"
      ];
    }
    {
      key = "copperAgingMode";
      values = [
        "none"
        "mc_time"
        "real_time"
        "ticks"
        "mc_real"
        "mc_ticks"
        "real_ticks"
        "all"
      ];
    }
    {
      key = "dateFormatType";
      values = [
        "regular"
        "iso_local"
        "iso_offset"
        "formatted"
        "rfc1123"
        "time_only"
        "time_am_pm"
        "day_am_pm"
        "date_am_pm"
        "date_only"
      ];
    }
    {
      key = "durationFormatType";
      values = [
        "regular"
        "pretty"
        "iso_extended"
        "formatted"
      ];
    }
    {
      key = "hudAlignment";
      values = [
        "top_left"
        "top_center"
        "top_right"
        "center_left"
        "center"
        "center_right"
        "bottom_left"
        "bottom_center"
        "bottom_right"
      ];
    }
    {
      key = "lightLevelMarkerCondition";
      values = [
        "always"
        "never"
        "safe"
        "dim"
        "spawnable"
      ];
    }
    {
      key = "lightLevelMarkers";
      values = [
        "none"
        "cross"
        "square"
      ];
    }
    {
      key = "lightLevelNumberCondition";
      values = [
        "always"
        "never"
        "safe"
        "dim"
        "spawnable"
      ];
    }
    {
      key = "lightLevelNumbers";
      values = [
        "none"
        "block"
        "sky"
        "both"
      ];
    }
    {
      key = "speedUnits";
      values = [
        "mps"
        "kmph"
        "fps"
        "mph"
        "c"
        "mach"
      ];
    }
    {
      key = "translationMode";
      values = [
        "vanilla"
        "malilib"
        "independent"
        "off"
      ];
    }
  ];

  genericStrings = [
    "blockPosFormat"
    "coordinateFormat"
    "dateFormatMinecraft"
    "dateFormatString"
    "durationFormatString"
    "translationLanguage"
  ];

  genericToggles = [
    "entityDataSync"
    "hudDataSync"
    "hudDisplayChat"
    "hudDisplayInventory"
    "hudStatusEffectsShift"
  ];

  colorKeys = [
    "beaconRangeLvl1"
    "beaconRangeLvl2"
    "beaconRangeLvl3"
    "beaconRangeLvl4"
    "blockGridOverlayColor"
    "conduitRange"
    "conduitRangeOutlines"
    "lightLevelMarkerBlockLit"
    "lightLevelMarkerDark"
    "lightLevelMarkerDim"
    "lightLevelMarkerSkyLit"
    "lightLevelNumberBlockDark"
    "lightLevelNumberBlockDim"
    "lightLevelNumberBlockLit"
    "lightLevelNumberSkyDark"
    "lightLevelNumberSkyDim"
    "lightLevelNumberSkyLit"
    "lightningRodDamageZone"
    "lightningRodRange"
    "randomTicksFixedOverlayColor"
    "randomTicksPlayerOverlayColor"
    "regionOverlayColor"
    "shapeAdjustableSpawnSphere"
    "shapeBox"
    "shapeCanDespawnSphere"
    "shapeCanSpawnSphere"
    "shapeCircle"
    "shapeCone"
    "shapeDespawnSphere"
    "shapeDiamondPyramid"
    "shapeLineBlocky"
    "shapeOctagonPyramid"
    "shapePyramid"
    "shapeRhombus"
    "shapeSphereBlocky"
    "shapeSquare"
    "slimeChunksOverlayColor"
    "spawnPlayerEntityOverlayColor"
    "spawnPlayerLazyOverlayColor"
    "spawnPlayerOuterOverlayColor"
    "spawnPlayerRedstoneOverlayColor"
    "spawnRealEntityOverlayColor"
    "spawnRealLazyOverlayColor"
    "spawnRealOuterOverlayColor"
    "spawnRealRedstoneOverlayColor"
    "spawnableColumnHeightsOverlayColor"
    "textBackgroundColor"
    "textColor"
  ];

  colorType = types.strMatching "#[0-9A-Fa-f]{8}";
  numberRange =
    path: key: min: max: description:
    entry path key (types.addCheck types.number (value: value >= min && value <= max)) description;
  integerRange =
    path: key: min: max: description:
    entry path key (types.ints.between min max) description;

  genericSettings =
    map (key: boolean [ "generic" key ] [ "Generic" key ] "Toggle the ${key} setting.") genericBools
    ++ map (
      item:
      integerRange [ "generic" item.key ] [ "Generic" item.key ] item.min item.max "Set ${item.key}."
    ) genericIntegers
    ++ map (
      item: numberRange [ "generic" item.key ] [ "Generic" item.key ] item.min item.max "Set ${item.key}."
    ) genericNumbers
    ++ map (
      item:
      entry [ "generic" item.key ] [ "Generic" item.key ] (types.enum item.values) "Select ${item.key}."
    ) genericEnums
    ++ map (key: entry [ "generic" key ] [ "Generic" key ] types.str "Set ${key}.") genericStrings
    ++ map (
      name: entry [ "generic" name "enable" ] [ "Generic" name "enabled" ] types.bool "Enable ${name}."
    ) genericToggles;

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
  structureColorSettings = lib.concatMap (
    name:
    map
      (
        part:
        entry
          [ "structureColor" (camelCase name) (lib.toLower part) ]
          [ "StructureColors" "${name} ${part}" ]
          colorType
          "Set the ${name} ${lib.toLower part} color as #AARRGGBB."
      )
      [
        "Main"
        "Components"
      ]
  ) structureNames;

  colorSettings = map (
    key: entry [ "color" key ] [ "Colors" key ] colorType "Set the ${key} color as #AARRGGBB."
  ) colorKeys;
  infoOrderSettings = map (
    key:
    integerRange [ "infoLineOrder" (infoName key) ] [ "InfoLineOrders" key ] 0 63
      "Set the ${infoName key} info line order."
  ) infoKeys;

  settings = [
    (boolean [ "renderer" "enable" ] [ "Generic" "mainRenderingToggle" "enabled" ]
      "Enable MiniHUD rendering, including info lines and overlays."
    )
  ]
  ++ genericSettings
  ++ colorSettings
  ++ infoSettings
  ++ infoOrderSettings
  ++ rendererSettings
  ++ structureSettings
  ++ structureColorSettings;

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
  genericToggleBindings = map (
    name: malilib.binding [ "generic" name ] [ "Generic" name "hotkey" ] "Toggle ${name}."
  ) genericToggles;

  bindings =
    baseBindings
    ++ infoBindings
    ++ rendererBindings
    ++ structureBindings
    ++ genericBindings
    ++ genericToggleBindings;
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
          description = "Complete MiniHUD 0.41.3 info, renderer, structure, structure-color, Generic, color and info-line-order settings, plus the main rendering toggle. Info options drop the info prefix (fps, timeIRL); renderer options keep the config key; structure options are camelCased; structure colors use camelCased names with main/components; Generic options keep the config key; colors and line orders use their config keys. Only declared settings are managed.";
          example = lib.literalExpression ''
            {
              renderer.enable = true;
              info.coordinates = true;
              renderer.overlayLightLevel = true;
              structure.ancientCity = false;
              structureColor.ancientCity.main = "#FF00FF00";
            }
          '';
        };
        keybindings = lib.mkOption {
          type = declaredType bindings;
          default = { };
          description = "Complete MiniHUD MaLiLib hotkeys, stored in minihud.json. Top-level entries cover rendering, light level and settings; info/renderer/structure groups cover their toggles; generic covers the remaining MaLiLib actions and the remaining Generic toggle hotkeys. Values are key names, ordered chords, or null to unbind.";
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
          description = "Additional raw MiniHUD JSON settings and hotkey behavior. Objects merge recursively. Must not duplicate typed declarations or generic config declarations.";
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
