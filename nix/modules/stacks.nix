{ config, lib, pkgs, utils, ... }:

# Docker compose stacks from stacks/ at the repo root, one systemd unit each (stack-<name>.service).
#
# The compose files are plain compose, without nix or ansible, so they also run on a machine without
# nix (see stacks/README.md). Values that differ per host (DATA_DIR, domains, TZ) come from
# stacks/<hostname>.env, secrets from nix/secrets/stacks/<name>.env (sops dotenv), both passed with
# --env-file, so compose uses them for ${VAR} in the compose file.
#
# Each stack folder is copied to the store on its own: the flake's source is the whole repo, so a
# path into it would change with every commit and reload every stack. Changes to a stack's folder
# or env files reload only that stack: `compose up -d` then recreates only the containers whose
# definition changed. The folder is read-only in the store, so data goes under ${DATA_DIR}.
let
  cfg = config.homelab.stacks;
  host = config.networking.hostName;

  dockerBin = "${config.virtualisation.docker.package}/bin/docker";

  hostEnv = builtins.path {
    path = cfg.dir + "/${host}.env";
    name = "stacks-${host}.env";
  };

  stackDir = name: builtins.path {
    path = cfg.dir + "/${name}";
    name = "stack-${name}";
  };

  compose = name: s: lib.escapeShellArgs ([
    dockerBin "compose"
    "--project-name" name
    "--project-directory" (stackDir name)
    "--env-file" hostEnv
  ] ++ lib.optionals s.secrets [ "--env-file" config.sops.secrets."stack-${name}.env".path ]);
in
{
  options.homelab.stacks = {
    enable = lib.mkEnableOption "docker compose stacks from stacks/";

    dir = lib.mkOption {
      type = lib.types.path;
      default = ../../stacks;
      description = "Folder with one subfolder per stack (compose.yaml) and <hostname>.env";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/opt/docker";
      description = ''
        Where the stacks keep their data: DATA_DIR in stacks/<hostname>.env must be the same. Docker
        and the stacks only start once it is mounted, so a missing data disk never leaves them
        writing fresh, empty data onto the root disk.
      '';
    };

    networks = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "proxy" ];
      description = "Shared docker networks, created before the stacks start (external: true in compose)";
    };

    stacks = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          secrets = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Whether the stack has secrets in nix/secrets/stacks/<name>.env (sops dotenv)";
          };
          requiresMounts = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            example = [ "/mnt/movies" ];
            description = "Mounts (beyond dataDir) the stack needs; it doesn't start without them";
          };
          dirs = lib.mkOption {
            type = lib.types.attrsOf (lib.types.strMatching "[0-9]+:[0-9]+");
            default = { };
            example = { "jellyfin/cache" = "2001:2001"; };
            description = ''
              Folders under dataDir to create (with this owner, uid:gid) before the stack starts, for
              apps that run as a user and can't create their own folders. For folders that aren't
              copied or backed up, like caches.
            '';
          };
          stopForBackup = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Stop the stack during homelab.backup, for data (SQLite) that must not change while copied";
          };
        };
      });
      default = { };
      description = "Stacks to run, by folder name in dir";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.virtualisation.docker.enable;
        message = "homelab.stacks needs docker (modules/docker.nix)";
      }
      {
        assertion = builtins.pathExists (cfg.dir + "/${host}.env");
        message = "homelab.stacks: stacks/${host}.env is missing (is it tracked by git?)";
      }
    ] ++ lib.mapAttrsToList (name: _: {
      assertion = builtins.pathExists (cfg.dir + "/${name}/compose.yaml");
      message = "homelab.stacks: stacks/${name}/compose.yaml is missing (is it tracked by git?)";
    }) cfg.stacks;

    systemd.services = lib.mkMerge ([
      {
        # Docker restarts containers with a restart policy by itself when it starts, before any
        # stack unit runs: so docker waits for the data disk, and for the network shares (ordering
        # only, so a TrueNAS outage delays docker by the mount timeout instead of keeping it down).
        docker = {
          unitConfig.RequiresMountsFor = [ cfg.dataDir ];
          after = map (fs: "${utils.escapeSystemdPath fs.mountPoint}.mount")
            (lib.filter (fs: fs.fsType == "cifs") (lib.attrValues config.fileSystems));
        };

        docker-networks = {
          description = "Shared docker networks of the stacks";
          after = [ "docker.service" ];
          requires = [ "docker.service" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = lib.concatMapStrings (net: ''
            ${dockerBin} network inspect ${lib.escapeShellArg net} >/dev/null 2>&1 ||
              ${dockerBin} network create ${lib.escapeShellArg net}
          '') cfg.networks;
        };
      }
    ] ++ lib.mapAttrsToList (name: s: {
      "stack-${name}" = {
        description = "Docker compose stack ${name}";
        after = [ "docker.service" "docker-networks.service" "network-online.target" ];
        requires = [ "docker.service" "docker-networks.service" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        unitConfig.RequiresMountsFor = [ cfg.dataDir ] ++ s.requiresMounts;
        # A changed stack is reloaded (up -d: only changed containers are recreated), not restarted
        reloadIfChanged = true;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          TimeoutStartSec = "15min"; # image pulls
          # "+": as root
          ExecStartPre = lib.mapAttrsToList (dir: owner:
            let ug = lib.splitString ":" owner; in
            "+${pkgs.coreutils}/bin/install -d -o ${builtins.elemAt ug 0} -g ${builtins.elemAt ug 1} ${lib.escapeShellArg "${cfg.dataDir}/${dir}"}"
          ) s.dirs;
          ExecStart = "${compose name s} up --detach --remove-orphans";
          ExecReload = "${compose name s} up --detach --remove-orphans";
          # down, not stop: removed containers can't be restarted by docker itself (at the next boot
          # before the mounts, or after the stack was taken out of the config)
          ExecStop = "${compose name s} down";
        };
      };
    }) cfg.stacks);

    sops.secrets = lib.mkMerge (lib.mapAttrsToList (name: s: lib.mkIf s.secrets {
      "stack-${name}.env" = {
        sopsFile = ../secrets/stacks + "/${name}.env";
        format = "dotenv";
        key = "";
        reloadUnits = [ "stack-${name}.service" ];
      };
    }) cfg.stacks);

    homelab.backup.stopUnits = lib.mapAttrsToList (name: _: "stack-${name}.service")
      (lib.filterAttrs (_: s: s.stopForBackup) cfg.stacks);
  };
}
