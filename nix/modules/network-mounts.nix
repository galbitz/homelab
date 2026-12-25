{ config, lib, pkgs, ... }:

# Nix equivalent of ansible role: network-mounts
#
# CIFS shares from TrueNAS. Each share's username and password are <name>_username and
# <name>_password in secrets/network-mounts.yaml (copies of TRUENAS_<NAME>_{USERNAME,PASSWORD} in
# .env.json, used by ansible), turned into a credentials file that only root can read.
#
# Mounted at boot, not with x-systemd.automount: docker bind mounts an automount point as the empty
# autofs directory, and the share mounted later never shows up inside the container. nofail keeps a
# TrueNAS outage from stopping the boot; units that need a share must say so with RequiresMountsFor.
let
  cfg = config.homelab.network-mounts;
in
{
  options.homelab.network-mounts = {
    enable = lib.mkEnableOption "CIFS shares from TrueNAS";

    server = lib.mkOption {
      type = lib.types.str;
      default = "truenas.04a.ca";
      description = "Host serving the shares";
    };

    mounts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule ({ name, ... }: {
        options = {
          share = lib.mkOption {
            type = lib.types.str;
            default = name;
            description = "Share name on the server";
          };
          path = lib.mkOption {
            type = lib.types.str;
            default = "/mnt/${name}";
            description = "Local mount point";
          };
          mode = lib.mkOption {
            type = lib.types.strMatching "0[0-7]{3}";
            default = "0777";
            description = "file_mode and dir_mode of the mount (the share has no unix permissions)";
          };
        };
      }));
      default = { };
      example = lib.literalExpression ''{ music.mode = "0755"; backup.share = "filebackup"; }'';
      description = "Shares to mount, by name; the name is also the prefix of its keys in the sops file";
    };
  };

  config = lib.mkIf (cfg.enable && cfg.mounts != { }) {
    # Hosts enabling this module must be recipients of secrets/network-mounts.yaml in .sops.yaml.
    sops.secrets = lib.mkMerge (lib.mapAttrsToList (name: _: {
      "network-mounts/${name}_username" = { sopsFile = ../secrets/network-mounts.yaml; key = "${name}_username"; };
      "network-mounts/${name}_password" = { sopsFile = ../secrets/network-mounts.yaml; key = "${name}_password"; };
    }) cfg.mounts);

    sops.templates = lib.mapAttrs' (name: _: lib.nameValuePair "network-mounts/${name}.credentials" {
      content = ''
        username=${config.sops.placeholder."network-mounts/${name}_username"}
        password=${config.sops.placeholder."network-mounts/${name}_password"}
      '';
    }) cfg.mounts;

    fileSystems = lib.mapAttrs' (name: m: lib.nameValuePair m.path {
      device = "//${cfg.server}/${m.share}";
      fsType = "cifs";
      options = [
        "credentials=${config.sops.templates."network-mounts/${name}.credentials".path}"
        "file_mode=${m.mode}"
        "dir_mode=${m.mode}"
        "_netdev"
        "nofail"
        "x-systemd.mount-timeout=30s"
      ];
    }) cfg.mounts;

    environment.systemPackages = [ pkgs.cifs-utils ];
  };
}
