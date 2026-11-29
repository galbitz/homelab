{ config, lib, ... }:

let
  cfg = config.homelab.dockhand;
in
{
  options.homelab.dockhand = {
    enable = lib.mkEnableOption "Dockhand docker management UI";

    version = lib.mkOption {
      type = lib.types.str;
      # renovate: datasource=docker depName=fnsys/dockhand
      default = "v1.0.59";
      description = "fnsys/dockhand image tag";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3000;
      description = "Host port for the web UI";
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers.dockhand = {
      image = "fnsys/dockhand:${cfg.version}";
      ports = [ "${toString cfg.port}:3000" ];
      volumes = [
        "/var/run/docker.sock:/var/run/docker.sock"
        "dockhand_data:/app/data"
      ];
      extraOptions = [
        # let the non-root container user read the docker socket
        "--group-add=${toString config.ids.gids.docker}"
      ];
    };

    networking.firewall.allowedTCPPorts = [ cfg.port ];
  };
}
