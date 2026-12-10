# Run with: nix eval --offline --impure --json --file nix/options-tests.nix
let
  flake = builtins.getFlake "git+file://${toString ../.}";
  pkgs = import flake.inputs.nixpkgs { system = builtins.currentSystem; };
  inherit (pkgs) lib;
  minecraft = import ./minecraft-options.nix { inherit lib; };
  evaluate =
    instance: expected: modules:
    let
      evaluated = lib.evalModules {
        specialArgs.pkgs = pkgs // {
          writeText =
            _: text:
            assert expected == null || (builtins.fromJSON text).instances.test.options == expected;
            assert builtins.deepSeq (builtins.fromJSON text) true;
            "/nixrinth-manifest";
        };
        modules = [
          ./home-manager.nix
          {
            options = {
              assertions = lib.mkOption {
                type = lib.types.listOf lib.types.attrs;
                default = [ ];
              };
              home = lib.mkOption { type = lib.types.attrs; };
              xdg.stateHome = lib.mkOption {
                type = lib.types.str;
                default = "/home/test/.local/state";
              };
              xdg.dataHome = lib.mkOption {
                type = lib.types.str;
                default = "/home/test/.local/share";
              };
              systemd = lib.mkOption { type = lib.types.attrs; };
              services = lib.mkOption {
                type = lib.types.attrs;
                default = { };
              };
            };
            config.programs.nixrinth = {
              enable = true;
              package = pkgs.hello;
              cliPackage = pkgs.hello;
              instances.test = {
                gameVersion = "26.3";
                icon = null;
              }
              // instance;
            };
          }
        ]
        ++ modules;
      };
    in
    builtins.deepSeq evaluated.config.systemd true;
  check = instance: expected: evaluate instance expected [ ];
  rejects = instance: !(builtins.tryEval (check instance null)).success;
  tests = {
    unmanagedDefaults = check { } { };
    emptyGroups = check {
      options.soundCategory = { };
      keybindings.debug = { };
    } { };
    serialization =
      check
        {
          options = {
            tutorialStep = "none";
            musicToast = "pause_and_toast";
            musicFrequency = "CONSTANT";
            preferredGraphicsBackend = "opengl";
            graphicsPreset = "custom";
            inactivityFpsLimit = "minimized";
            mainHand = "left";
            sharePresence = "limited";
            soundDevice = ''Device "A"\B'';
            lastServer = "example.test:25565";
            lang = "en_gb";
            resourcePacks = [
              "vanilla"
              "file/My Pack.zip"
            ];
            incompatibleResourcePacks = [ ];
            fov = 90;
            renderClouds = "fancy";
            renderDistance = 16;
            exclusiveFullscreen = true;
            enableVsync = false;
            gamma = 0.75;
            soundCategory.master = 0.5;
            soundCategory.ui = 0;
            modelPart.cape = false;
          };
          keybindings = {
            forward = "key.keyboard.w";
            command = null;
            attack = "key.mouse.left";
            debug.reloadChunk = "key.keyboard.a";
            hotbar."9" = "key.keyboard.9";
          };
          extraOptions = {
            custom = true;
            customQuoted = ''"custom"'';
            customList = [
              "one"
              "two"
            ];
          };
          extraKeybindings = {
            gui.xaero_open_map = "key.keyboard.o";
            "iris.keybind.reload" = null;
          };
        }
        {
          tutorialStep = "none";
          musicToast = ''"pause_and_toast"'';
          musicFrequency = ''"CONSTANT"'';
          preferredGraphicsBackend = ''"opengl"'';
          graphicsPreset = ''"custom"'';
          inactivityFpsLimit = ''"minimized"'';
          mainHand = ''"left"'';
          sharePresence = ''"limited"'';
          soundDevice = ''"Device \"A\"\\B"'';
          lastServer = "example.test:25565";
          lang = "en_gb";
          resourcePacks = [
            "vanilla"
            "file/My Pack.zip"
          ];
          incompatibleResourcePacks = [ ];
          fov = 0.5;
          renderClouds = ''"true"'';
          renderDistance = 16;
          exclusiveFullscreen = true;
          enableVsync = false;
          gamma = 0.75;
          soundCategory_master = 0.5;
          soundCategory_ui = 0;
          modelPart_cape = false;
          "key_key.forward" = "key.keyboard.w";
          "key_key.command" = "key.keyboard.unknown";
          "key_key.attack" = "key.mouse.left";
          "key_key.debug.reloadChunk" = "key.keyboard.a";
          "key_key.hotbar.9" = "key.keyboard.9";
          custom = true;
          customQuoted = ''"custom"'';
          customList = [
            "one"
            "two"
          ];
          "key_gui.xaero_open_map" = "key.keyboard.o";
          "key_iris.keybind.reload" = "key.keyboard.unknown";
        };
    numericEnums = lib.all (value: value) (
      lib.concatMap
        (
          spec:
          lib.imap0 (
            index: value: check { options.${spec.name} = value; } { ${spec.name} = index; }
          ) spec.values
        )
        [
          {
            name = "prioritizeChunkUpdates";
            values = [
              "none"
              "player_affected"
              "nearby"
            ];
          }
          {
            name = "textureFiltering";
            values = [
              "none"
              "rgss"
              "anisotropic"
            ];
          }
          {
            name = "narrator";
            values = [
              "off"
              "all"
              "chat"
              "system"
            ];
          }
          {
            name = "particles";
            values = [
              "all"
              "decreased"
              "minimal"
            ];
          }
          {
            name = "chatVisibility";
            values = [
              "full"
              "system"
              "hidden"
            ];
          }
          {
            name = "attackIndicator";
            values = [
              "off"
              "crosshair"
              "hotbar"
            ];
          }
        ]
    );
    cloudModes =
      check { options.renderClouds = "off"; } { renderClouds = ''"false"''; }
      && check { options.renderClouds = "fast"; } { renderClouds = ''"fast"''; };
    fovLimits =
      check { options.fov = 30; } { fov = -1.0; } && check { options.fov = 110; } { fov = 1.0; };
    flatBinding = check { keybindings."debug.reloadChunk" = "key.keyboard.a"; } {
      "key_key.debug.reloadChunk" = "key.keyboard.a";
    };
    moduleMerging =
      evaluate
        {
          options.gamma = lib.mkDefault 0.5;
          keybindings.forward = lib.mkDefault "key.keyboard.w";
        }
        {
          gamma = 1.0;
          "key_key.forward" = "key.keyboard.up";
          "key_key.command" = "key.keyboard.unknown";
        }
        [
          { programs.nixrinth.instances.test.options.gamma = lib.mkForce 1.0; }
          { programs.nixrinth.instances.test.keybindings.forward = "key.keyboard.up"; }
          { programs.nixrinth.instances.test.keybindings.command = null; }
          { programs.nixrinth.instances.test.options.fov = lib.mkIf false 100; }
        ];
    typedOptionCollision = rejects {
      options.gamma = 0.5;
      extraOptions.gamma = 1.0;
    };
    typedBindingCollision = rejects {
      keybindings.forward = null;
      extraKeybindings.key.forward = "key.keyboard.w";
    };
    rawBindingCollision = rejects {
      extraOptions."key_mod.binding" = "key.keyboard.w";
      extraKeybindings.mod.binding = null;
    };
    typedRawBindingCollision = rejects {
      keybindings.forward = null;
      extraOptions."key_key.forward" = "key.keyboard.w";
    };
    flattenedCollision = rejects {
      extraKeybindings = {
        "mod.binding" = null;
        mod.binding = null;
      };
    };
    unknownOption = rejects { options.someModOption = true; };
    unknownBinding = rejects { keybindings.mod.binding = null; };
    invalidTypesAndRanges = lib.all rejects [
      { options.renderDistance = "16"; }
      { options.renderDistance = 33; }
      { options.fov = 0; }
      { options.gamma = 1.1; }
      { options.soundCategory.master = -0.1; }
      { options.modelPart.cape = "false"; }
      { options.musicToast = ''"never"''; }
      { options.musicFrequency = "default"; }
      { options.tutorialStep = "invalid"; }
      { options.particles = 0; }
      { options.enableVsync = null; }
      { keybindings.forward = true; }
      { keybindings.forward = "keyboard.w"; }
      { options.lastServer = "server\ninjected:true"; }
      { extraOptions."bad:key" = true; }
      { extraKeybindings."bad\nkey" = null; }
      { extraOptions.bad = "value\ninjected:true"; }
    ];
    schemaCoverage =
      builtins.length minecraft.bindings == 62
      && builtins.length minecraft.settings >= 130
      &&
        lib.length (lib.unique (map (item: item.key) minecraft.settings)) == lib.length minecraft.settings;
  };
in
assert lib.all lib.id (builtins.attrValues tests);
tests
