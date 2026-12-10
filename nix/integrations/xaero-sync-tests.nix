# Run with: nix eval --offline --impure --json --file nix/integrations/xaero-sync-tests.nix
let
  inherit (import ./xaero-test-lib.nix)
    lib
    evaluate
    check
    rejects
    finish
    ;
  minimapService = "nixrinth-xaero-minimap-sync";
  worldMapService = "nixrinth-xaero-world-map-sync";
  noSync =
    args:
    let
      c = evaluate args;
      services = c.systemd.user.services or { };
    in
    !(services ? ${minimapService}) && !(services ? ${worldMapService});
in
finish {
  settingsOnlyDoNotEnableSync = noSync {
    instances.test.integrations = {
      xaeroMinimap.enable = true;
      xaeroWorldMap.enable = true;
    };
  };
  unusedGroupsDoNotEnableSync = noSync {
    integrations = {
      xaeroMinimap.sync.groups.unused = { };
      xaeroWorldMap.sync.groups.unused = { };
    };
  };
  disabledGroupDoesNotEnableSync = noSync {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      sync.group = "main";
    };
    integrations.xaeroMinimap.sync.groups.main.enable = false;
  };
  nixrinthDisabledDoesNotEnableSync = noSync {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      sync.group = "main";
    };
    integrations.xaeroMinimap.sync.groups.main = { };
    modules = [ { programs.nixrinth.enable = lib.mkForce false; } ];
  };
  unknownGroupsRejected =
    lib.all
      (
        name:
        !(check {
          instances.test.integrations.${name} = {
            enable = true;
            sync.group = "missing";
          };
        })
      )
      [
        "xaeroMinimap"
        "xaeroWorldMap"
      ];
  otherIntegrationGroupDoesNotCount =
    !(check {
      instances.test.integrations.xaeroMinimap = {
        enable = true;
        sync.group = "main";
      };
      integrations.xaeroWorldMap.sync.groups.main = { };
    });
  invalidGroupNamesRejected =
    lib.all
      (
        name:
        !(check {
          integrations.${name}.sync.groups."../bad" = { };
        })
      )
      [
        "xaeroMinimap"
        "xaeroWorldMap"
      ];
  invalidStateDirectoryRejected =
    !(check { integrations.xaeroMinimap.sync.stateDirectory = "relative/state"; });
  invalidPoliciesRejected = rejects {
    instances.test.integrations.xaeroWorldMap = {
      enable = true;
      sync.group = "main";
    };
    integrations.xaeroWorldMap.sync.groups.main.conflictPolicy = "merge-regions";
  };
  independentPoliciesMembershipAndState = check {
    instances = {
      first = {
        directory = "Existing first";
        integrations = {
          xaeroMinimap = {
            enable = true;
            sync.group = "main";
          };
          xaeroWorldMap = {
            enable = true;
            sync.group = "main";
          };
        };
      };
      second.integrations.xaeroMinimap = {
        enable = true;
        sync.group = "main";
      };
      third.integrations.xaeroWorldMap = {
        enable = true;
        sync.group = "main";
      };
      fourth = { };
    };
    integrations = {
      xaeroMinimap.sync = {
        groups = {
          main.conflictPolicy = "newest-wins";
          unused = { };
        };
        interval = "2min";
        logLevel = "debug";
      };
      xaeroWorldMap.sync.groups.main = { };
    };
    checkSync =
      name: m:
      if name == "${minimapService}.json" then
        m == {
          state_directory = "/home/test/.local/state/nixrinth/xaero";
          instances = {
            first = "/home/test/.local/share/ModrinthApp/profiles/Existing first";
            second = "/home/test/.local/share/ModrinthApp/profiles/second";
          };
          groups.main = {
            instances = [
              "first"
              "second"
            ];
            waypoints = {
              enable = true;
              conflict_policy = "newest_wins";
            };
            world_map = {
              enable = false;
              conflict_policy = "newest_wins";
            };
          };
        }
      else if name == "${worldMapService}.json" then
        m == {
          state_directory = "/home/test/.local/state/nixrinth/xaero-world-map";
          instances = {
            first = "/home/test/.local/share/ModrinthApp/profiles/Existing first";
            third = "/home/test/.local/share/ModrinthApp/profiles/third";
          };
          groups.main = {
            instances = [
              "first"
              "third"
            ];
            waypoints = {
              enable = false;
              conflict_policy = "preserve";
            };
            world_map = {
              enable = true;
              conflict_policy = "preserve";
            };
          };
        }
      else
        false;
  };
  differentGroupNamesAreIndependent = check {
    instances.test.integrations = {
      xaeroMinimap = {
        enable = true;
        sync.group = "waypoints";
      };
      xaeroWorldMap = {
        enable = true;
        sync.group = "maps";
      };
    };
    integrations = {
      xaeroMinimap.sync.groups.waypoints = { };
      xaeroWorldMap.sync.groups.maps = { };
    };
  };
  worldMapOnlyJobNeverEnablesWaypoints = check {
    instances.test.integrations.xaeroWorldMap = {
      enable = true;
      sync.group = "main";
    };
    integrations.xaeroWorldMap.sync.groups.main = { };
    checkSync =
      name: m:
      name == "${worldMapService}.json"
      && !m.groups.main.waypoints.enable
      && m.groups.main.world_map.enable;
  };
  minimapOnlyJobNeverEnablesMaps = check {
    instances.test.integrations.xaeroMinimap = {
      enable = true;
      sync.group = "main";
    };
    integrations.xaeroMinimap.sync.groups.main = { };
    checkSync =
      name: m:
      name == "${minimapService}.json"
      && m.groups.main.waypoints.enable
      && !m.groups.main.world_map.enable;
  };
  serviceAndTimerWiring =
    let
      c = evaluate {
        instances.test.integrations = {
          xaeroMinimap = {
            enable = true;
            sync.group = "main";
          };
          xaeroWorldMap = {
            enable = true;
            sync.group = "main";
          };
        };
        integrations = {
          xaeroMinimap.sync = {
            groups.main = { };
            interval = "2min";
            logLevel = "debug";
          };
          xaeroWorldMap.sync.groups.main = { };
        };
      };
    in
    c.systemd.user.services.${minimapService}.Unit.After == [ "nixrinth.service" ]
    && c.systemd.user.services.${worldMapService}.Unit.After == [ "nixrinth.service" ]
    && c.systemd.user.services.${minimapService}.Service.Environment == [ "RUST_LOG=debug" ]
    && c.systemd.user.timers.${minimapService}.Timer.OnUnitActiveSec == "2min"
    && c.systemd.user.timers.${worldMapService}.Timer.OnUnitActiveSec == "1min";
}
