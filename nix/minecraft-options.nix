# Names and encodings checked against Minecraft Java 26.3's Options class.
# Defaults are documentation only: no Minecraft value is managed implicitly.
{ lib }:
let
  inherit (lib) types;
  singleLine = types.addCheck types.str (
    value: !(lib.hasInfix "\n" value || lib.hasInfix "\r" value)
  );
  number = types.either types.int types.float;
  range = min: max: types.addCheck number (value: value >= min && value <= max);
  unit = range 0 1;
  rawType = types.oneOf [
    types.bool
    types.int
    types.float
    singleLine
    (types.listOf types.str)
  ];
  entry = key: type: description: vanillaDefault: {
    inherit
      key
      type
      description
      vanillaDefault
      ;
    path = [ key ];
    encode = lib.id;
  };
  bool =
    key: description: default:
    entry key types.bool description default;
  int =
    key: min: max: description: default:
    entry key (types.ints.between min max) description default;
  scalar =
    key: type: description: default:
    entry key type description default;
  jsonEnum =
    key: values: description: default:
    (entry key (types.enum values) description default) // { encode = builtins.toJSON; };
  numericEnum =
    key: values: description: default:
    (entry key (types.enum values) description default)
    // {
      encode = value: lib.lists.findFirstIndex (name: name == value) null values;
    };
  settings = [
    (bool "ao" "Ambient occlusion." "true")
    (int "biomeBlendRadius" 0 7 "Biome color blending radius." "2")
    (scalar "chunkSectionFadeInTime" (range 0 2) "Chunk-section fade-in time in seconds (26.3)." "0.75")
    (bool "cutoutLeaves" "Use cutout leaves (26.3)." "true")
    (bool "enableVsync" "Synchronize frames to the display refresh rate." "true")
    (scalar "entityDistanceScaling" (range 0.5 5) "Entity render-distance multiplier." "1.0")
    (bool "entityShadows" "Render entity shadows." "true")
    (bool "forceUnicodeFont" "Force the uniform Unicode font." "false")
    (bool "japaneseGlyphVariants" "Use Japanese glyph variants." "locale-dependent")
    (
      (int "fov" 30 110 "Field of view in degrees; encoded as (degrees - 70) / 40 in options.txt." "70")
      // {
        encode = value: (value - 70) / 40.0;
      }
    )
    (scalar "fovEffectScale" unit "Field-of-view effect strength." "1.0")
    (scalar "darknessEffectScale" unit "Darkness effect strength." "1.0")
    (scalar "glintSpeed" unit "Enchantment glint animation speed." "0.5")
    (scalar "glintStrength" unit "Enchantment glint strength." "0.75")
    (jsonEnum "preferredGraphicsBackend" [
      "default"
      "opengl"
      "vulkan"
    ] "Preferred graphics backend (26.3)." ''"default"'')
    (jsonEnum "graphicsPreset" [
      "fast"
      "fancy"
      "fabulous"
      "custom"
    ] "Graphics preset (26.3)." ''"fancy"'')
    (numericEnum "prioritizeChunkUpdates" [
      "none"
      "player_affected"
      "nearby"
    ] "Chunk update priority; encoded as 0, 1, or 2." "none")
    (bool "fullscreen" "Start in fullscreen mode." "false")
    (bool "exclusiveFullscreen" "Use exclusive fullscreen (26.3)." "false")
    (bool "macFullscreenMenuVisibility" "Show the macOS fullscreen menu (26.3)." "false")
    (scalar "gamma" unit "Brightness." "0.5")
    (scalar "guiScale" types.ints.unsigned "GUI scale; 0 selects automatic scaling." "0")
    (scalar "debugGuiScale" (types.addCheck types.int (
      value: value >= -1
    )) "Debug GUI scale; -1 follows the main GUI scale, 0 is automatic (26.3)." "0")
    (int "maxAnisotropyBit" 1 3 "Anisotropic filtering exponent: 1 = 2x, 2 = 4x, 3 = 8x (26.3)." "2")
    (numericEnum "textureFiltering" [
      "none"
      "rgss"
      "anisotropic"
    ] "Texture filtering; encoded as 0, 1, or 2 (26.3)." "none")
    (int "maxFps" 10 260 "Frame rate limit; 260 means unlimited." "120")
    (bool "improvedTransparency" "Enable improved transparency (26.3)." "false")
    (jsonEnum "inactivityFpsLimit" [
      "minimized"
      "afk"
    ] "When to reduce the frame rate while inactive." ''"afk"'')
    (int "mipmapLevels" 0 4 "Mipmap level." "4")
    (numericEnum "narrator" [
      "off"
      "all"
      "chat"
      "system"
    ] "Narrator mode; encoded as 0 through 3." "off")
    (numericEnum "particles" [
      "all"
      "decreased"
      "minimal"
    ] "Particle detail; encoded as 0, 1, or 2." "all")
    (bool "reducedDebugInfo" "Reduce information shown by the debug screen." "false")
    (
      (scalar "renderClouds" (types.enum [
        "off"
        "fast"
        "fancy"
      ]) "Cloud rendering mode; encoded as the JSON strings false, fast, or true." "fancy")
      // {
        encode =
          value:
          builtins.toJSON (
            {
              off = "false";
              fast = "fast";
              fancy = "true";
            }
            .${value}
          );
      }
    )
    (int "cloudRange" 2 128 "Cloud rendering distance in chunks (26.3)." "128")
    (int "renderDistance" 2 32
      "Render distance in chunks; the game may impose a lower memory-dependent limit."
      "12"
    )
    (int "simulationDistance" 5 32
      "Simulation distance in chunks; the game may impose a lower memory-dependent limit."
      "12"
    )
    (scalar "screenEffectScale" unit "Screen distortion effect strength." "1.0")
    (
      (scalar "soundDevice" singleLine "Audio output device; an empty string uses the system default."
        ''""''
      )
      // {
        encode = builtins.toJSON;
      }
    )
    (bool "vignette" "Render the screen vignette (26.3)." "true")
    (int "weatherRadius" 3 10 "Weather rendering radius (26.3)." "10")
    (bool "autoJump" "Automatically jump over obstacles." "false")
    (bool "rotateWithMinecart" "Rotate the camera with minecarts." "false")
    (bool "operatorItemsTab" "Show the operator items creative tab." "false")
    (bool "autoSuggestions" "Show command suggestions automatically." "true")
    (bool "chatColors" "Show chat colors." "true")
    (bool "chatLinks" "Allow clickable links in chat." "true")
    (bool "chatLinksPrompt" "Ask before opening chat links." "true")
    (bool "discrete_mouse_scroll" "Use discrete mouse scrolling." "false")
    (bool "invertXMouse" "Invert horizontal mouse movement (26.3)." "false")
    (bool "invertYMouse" "Invert vertical mouse movement (26.3)." "false")
    (bool "realmsNotifications" "Show Realms notifications." "true")
    (bool "showSubtitles" "Show sound subtitles." "false")
    (bool "directionalAudio" "Enable directional audio." "false")
    (bool "bobView" "Enable view bobbing." "true")
    (bool "toggleCrouch" "Toggle sneaking rather than holding the binding." "false")
    (bool "toggleSprint" "Toggle sprinting rather than holding the binding." "false")
    (bool "toggleAttack" "Toggle attacking rather than holding the binding (26.3)." "false")
    (bool "toggleUse" "Toggle using items rather than holding the binding (26.3)." "false")
    (int "sprintWindow" 0 10 "Double-tap sprint activation window (26.3)." "7")
    (bool "darkMojangStudiosBackground" "Use a dark loading-screen background." "false")
    (bool "hideLightningFlashes" "Hide lightning flashes." "false")
    (bool "hideSplashTexts" "Hide title-screen splash text." "false")
    (scalar "mouseSensitivity" unit "Mouse sensitivity." "0.5")
    (scalar "damageTiltStrength" unit "Damage camera tilt strength." "1.0")
    (bool "highContrast" "Enable the high-contrast resource pack." "false")
    (bool "highContrastBlockOutline" "Use high-contrast block outlines." "false")
    (bool "narratorHotkey" "Enable the narrator hotkey." "true")
    (scalar "resourcePacks" (types.listOf types.str) "Selected resource-pack IDs in options.txt order."
      "an initially empty list; populated by the resource-pack repository"
    )
    (scalar "incompatibleResourcePacks" (types.listOf types.str)
      "Resource packs whose incompatibility has been accepted."
      "[]"
    )
    (scalar "lastServer" singleLine "Last server address, written as bare text." "empty")
    (scalar "lang" singleLine "Language identifier, written as bare text." "en_us")
    (numericEnum "chatVisibility" [
      "full"
      "system"
      "hidden"
    ] "Chat visibility; encoded as 0, 1, or 2." "full")
    (scalar "chatOpacity" unit "Chat text opacity." "1.0")
    (scalar "chatLineSpacing" unit "Chat line spacing." "0.0")
    (scalar "textBackgroundOpacity" unit "Text background opacity." "0.5")
    (bool "backgroundForChatOnly" "Limit text backgrounds to chat." "true")
    (bool "hideServerAddress" "Hide server addresses." "false")
    (bool "advancedItemTooltips" "Show advanced item tooltips." "false")
    (bool "pauseOnLostFocus" "Pause singleplayer when the window loses focus." "true")
    (scalar "overrideWidth" types.ints.unsigned "Override window width; 0 leaves it unspecified." "0")
    (scalar "overrideHeight" types.ints.unsigned "Override window height; 0 leaves it unspecified." "0")
    (scalar "chatHeightFocused" unit "Focused chat height." "1.0")
    (scalar "chatDelay" (range 0 6) "Chat message delay in seconds." "0.0")
    (scalar "chatHeightUnfocused" unit "Unfocused chat height." "0.4375")
    (scalar "chatScale" unit "Chat scale." "1.0")
    (scalar "chatWidth" unit "Chat width." "1.0")
    (scalar "notificationDisplayTime" (range 0.5 10) "Notification display-time multiplier." "1.0")
    (bool "useNativeTransport" "Use native networking transport." "true")
    (jsonEnum "mainHand" [ "left" "right" ] "Main hand." ''"right"'')
    (numericEnum "attackIndicator" [
      "off"
      "crosshair"
      "hotbar"
    ] "Attack indicator; encoded as 0, 1, or 2." "crosshair")
    (scalar "tutorialStep" (types.enum [
      "movement"
      "find_tree"
      "punch_tree"
      "open_inventory"
      "craft_planks"
      "none"
    ]) "Tutorial stage; none disables the tutorial. Written as bare text." "movement")
    (scalar "mouseWheelSensitivity" (range 0.01 10) "Mouse-wheel sensitivity multiplier." "1.0")
    (bool "allowCursorChanges" "Allow the game to change the mouse cursor (26.3)." "true")
    (bool "quitShortcuts" "Enable operating-system quit shortcuts (26.3)." "true")
    (bool "ctrlClickEmulatesRightClick" "Emulate right-click with Control-click (26.3)." "false")
    (int "glDebugVerbosity" 0 4 "OpenGL debug logging verbosity." "1")
    (bool "skipMultiplayerWarning" "Skip the multiplayer warning." "false")
    (bool "hideMatchedNames" "Hide matched names in chat." "true")
    (bool "joinedFirstServer" "Remember that a first multiplayer server has been joined." "false")
    (bool "syncChunkWrites" "Synchronously write chunks." "true on Windows; false elsewhere")
    (bool "showAutosaveIndicator" "Show the autosave indicator." "true")
    (bool "allowServerListing" "Allow servers to list the player." "true")
    (bool "inGameNotification" "Enable in-game social notifications (26.3)." "false")
    (jsonEnum "sharePresence" [
      "none"
      "limited"
      "all"
    ] "Presence-sharing visibility (26.3)." ''"all"'')
    (bool "onlyShowSecureChat" "Only show signed chat messages." "false")
    (bool "saveChatDrafts" "Save chat drafts (26.3)." "false")
    (scalar "panoramaScrollSpeed" unit "Title-screen panorama scrolling speed." "1.0")
    (bool "telemetryOptInExtra" "Opt into additional telemetry." "false")
    (bool "onboardAccessibility" "Show accessibility onboarding." "true")
    (int "menuBackgroundBlurriness" 0 10 "Menu background blur strength." "5")
    (bool "startedCleanly" "Saved clean-start marker; normally maintained by Minecraft." "true")
    (jsonEnum "musicToast" [
      "never"
      "pause"
      "pause_and_toast"
    ] "Where to show the current music track." ''"never"'')
    (jsonEnum "musicFrequency" [
      "DEFAULT"
      "FREQUENT"
      "CONSTANT"
    ] "Music playback frequency; enum names are case-sensitive." ''"DEFAULT"'')
  ]
  ++
    map
      (
        name:
        (scalar "soundCategory_${name}" unit "Volume for the ${name} sound category." "1.0")
        // {
          path = [
            "soundCategory"
            name
          ];
        }
      )
      [
        "master"
        "music"
        "record"
        "weather"
        "block"
        "hostile"
        "neutral"
        "player"
        "ambient"
        "voice"
        "ui"
      ]
  ++
    map
      (
        name:
        (bool "modelPart_${name}" "Show the ${name} skin layer." "true")
        // {
          path = [
            "modelPart"
            name
          ];
        }
      )
      [
        "cape"
        "jacket"
        "left_sleeve"
        "right_sleeve"
        "left_pants_leg"
        "right_pants_leg"
        "hat"
      ];

  inputType = types.nullOr (
    types.addCheck singleLine (
      value: builtins.match "key\\.(keyboard|mouse)\\.[a-z0-9._-]+" value != null
    )
  );
  binding = name: default: {
    key = "key_${name}";
    path = lib.splitString "." (lib.removePrefix "key." name);
    type = inputType;
    description = "Input for vanilla binding ${name}. Use null to unbind it. Names follow Minecraft Java 26.3; availability can differ in other versions.";
    vanillaDefault = default;
    encode = value: if value == null then "key.keyboard.unknown" else value;
  };
  keyboard = name: key: binding "key.${name}" "key.keyboard.${key}";
  bindings = [
    (binding "key.attack" "key.mouse.left")
    (binding "key.use" "key.mouse.right")
    (keyboard "forward" "w")
    (keyboard "left" "a")
    (keyboard "back" "s")
    (keyboard "right" "d")
    (keyboard "jump" "space")
    (keyboard "sneak" "left.shift")
    (keyboard "sprint" "left.control")
    (keyboard "drop" "q")
    (keyboard "inventory" "e")
    (keyboard "chat" "t")
    (keyboard "playerlist" "tab")
    (binding "key.pickItem" "key.mouse.middle")
    (keyboard "command" "slash")
    (keyboard "friends" "o")
    (keyboard "socialInteractions" "p")
    (keyboard "toggleGui" "f1")
    (keyboard "toggleSpectatorShaderEffects" "f4")
    (keyboard "screenshot" "f2")
    (keyboard "togglePerspective" "f5")
    (keyboard "smoothCamera" "unknown")
    (keyboard "fullscreen" "f11")
    (keyboard "spectatorOutlines" "unknown")
    (binding "key.spectatorHotbar" "key.mouse.middle")
    (keyboard "swapOffhand" "f")
    (keyboard "saveToolbarActivator" "c")
    (keyboard "loadToolbarActivator" "x")
    (keyboard "advancements" "l")
    (keyboard "quickActions" "g")
    (keyboard "debug.overlay" "f3")
    (keyboard "debug.modifier" "f3")
    (keyboard "debug.reloadChunk" "a")
    (keyboard "debug.showHitboxes" "b")
    (keyboard "debug.clearChat" "d")
    (keyboard "debug.crash" "c")
    (keyboard "debug.showChunkBorders" "g")
    (keyboard "debug.showAdvancedTooltips" "h")
    (keyboard "debug.copyRecreateCommand" "i")
    (keyboard "debug.spectate" "n")
    (keyboard "debug.switchGameMode" "f4")
    (keyboard "debug.debugOptions" "f6")
    (keyboard "debug.focusPause" "p")
    (keyboard "debug.dumpDynamicTextures" "s")
    (keyboard "debug.reloadResourcePacks" "t")
    (keyboard "debug.profiling" "l")
    (keyboard "debug.copyLocation" "c")
    (keyboard "debug.dumpVersion" "v")
    (keyboard "debug.profilingChart" "1")
    (keyboard "debug.fpsCharts" "2")
    (keyboard "debug.networkCharts" "3")
    (keyboard "debug.lightmapTexture" "4")
    (keyboard "debug.improvedTransparency" "x")
  ]
  ++ lib.genList (index: keyboard "hotbar.${toString (index + 1)}" (toString (index + 1))) 9;

  # No leaf has a Nix default. isDefined distinguishes omission from explicit
  # null, including through mkIf, mkDefault and mkForce definitions.
  moduleFor = entries: { config, options, ... }: {
    options =
      lib.foldl' lib.recursiveUpdate
        {
          _serialized = lib.mkOption {
            type = types.attrsOf rawType;
            internal = true;
            visible = false;
            readOnly = true;
            description = "Explicitly declared options, encoded for the reconciler.";
          };
        }
        (
          map (
            item:
            lib.setAttrByPath item.path (
              lib.mkOption {
                inherit (item) type;
                defaultText = lib.literalExpression "unmanaged";
                description = "${item.description} Vanilla 26.3 default: ${item.vanillaDefault}. Omit this option to leave the existing value unmanaged.";
              }
            )
          ) entries
        );
    config._serialized = builtins.listToAttrs (
      lib.concatMap (
        item:
        lib.optional (lib.getAttrFromPath item.path options).isDefined (
          lib.nameValuePair item.key (item.encode (lib.getAttrFromPath item.path config))
        )
      ) entries
    );
  };
  extraBindingType = (types.nullOr (types.either singleLine (types.attrsOf extraBindingType))) // {
    description = "key identifier, null, or nested keybindings";
  };
  flatten =
    prefix: acc: attrs:
    lib.foldlAttrs (
      acc: name: value:
      let
        path = prefix ++ [ name ];
        key = lib.concatStringsSep "." path;
      in
      if lib.isAttrs value then
        flatten path acc value
      else if builtins.hasAttr key acc then
        throw "nixrinth: duplicate flattened keybinding ${key}"
      else
        acc // { "${key}" = value; }
    ) acc attrs;
  merge =
    left: right:
    let
      duplicates = builtins.attrNames (builtins.intersectAttrs left right);
    in
    if duplicates != [ ] then
      throw "nixrinth: duplicate options.txt keys: ${lib.concatStringsSep ", " duplicates}"
    else
      left // right;
in
{
  inherit settings bindings inputType;
  optionsType = types.submodule (moduleFor settings);
  keybindingsType = types.submodule {
    imports = [
      (moduleFor bindings)
    ]
    ++ map (item: lib.mkAliasOptionModule [ (lib.concatStringsSep "." item.path) ] item.path) (
      lib.filter (item: builtins.length item.path > 1) bindings
    );
  };
  extraOptionsType = types.attrsOf rawType;
  extraKeybindingsType = types.attrsOf extraBindingType;
  encode =
    instance:
    let
      extraBindings = lib.mapAttrs' (
        name: value:
        lib.nameValuePair "key_${name}" (if value == null then "key.keyboard.unknown" else value)
      ) (flatten [ ] { } instance.extraKeybindings);
      result = lib.foldl' merge { } [
        instance.options._serialized
        instance.keybindings._serialized
        instance.extraOptions
        extraBindings
        (instance._integrationOptions or { })
      ];
      invalid = lib.filter (
        key:
        key == ""
        || lib.any (character: lib.hasInfix character key) [
          ":"
          "\n"
          "\r"
        ]
      ) (builtins.attrNames result);
    in
    if invalid != [ ] then
      throw "nixrinth: invalid options.txt keys: ${builtins.toJSON invalid}"
    else
      result;
}
