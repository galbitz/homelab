{ config, lib, ... }:

# Tailscale node, optionally an exit node and subnet router. Not an ansible role: it was set up by hand
# on thin.
#
# Not logged in automatically: after install run `sudo tailscale login` once. Logging in resets the
# node's settings to defaults, so the ones below are applied with `tailscale set` at boot and again
# every few minutes (tailscaled-set), which also undoes changes made by hand.
let
  cfg = config.homelab.tailscale;
in
{
  options.homelab.tailscale = {
    enable = lib.mkEnableOption "Tailscale";

    exitNode = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Offer this host as an exit node (still needs approving in the admin console)";
    };

    routes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "192.168.1.0/24" ];
      description = "Subnets to advertise to the tailnet (still need approving in the admin console)";
    };

    ssh = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run Tailscale SSH, so tailnet ACLs decide who can log in";
    };
  };

  config = lib.mkIf cfg.enable {
    services.tailscale = {
      enable = true;
      openFirewall = true; # udp port for direct connections
      useRoutingFeatures = if cfg.exitNode || cfg.routes != [ ] then "server" else "client";
      extraSetFlags = [
        "--operator=gabor"
        "--ssh=${lib.boolToString cfg.ssh}"
        "--advertise-exit-node=${lib.boolToString cfg.exitNode}"
        "--advertise-routes=${lib.concatStringsSep "," cfg.routes}"
      ];
    };

    systemd.timers.tailscaled-set = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitInactiveSec = "5min";
        Unit = "tailscaled-set.service";
      };
    };
  };
}
