{ config, lib, ... }:

# Tailscale node, optionally an exit node and subnet router. Not an ansible role: it was set up by hand
# on thin.
#
# With `tags` set, the host logs itself in on first boot with the OAuth client secret in
# secrets/tailscale.yaml (key `oauth_client_secret`), as a tagged device. The tailnet policy's
# autoApprovers then approve its routes and exit node, so a reinstall needs no clicking. Without
# `tags`, run `sudo tailscale login` once and approve routes in the admin console.
#
# Logging in by hand resets the node's settings to defaults, so the ones below are also applied with
# `tailscale set` at boot and again every few minutes (tailscaled-set), which also undoes changes
# made by hand.
let
  cfg = config.homelab.tailscale;

  settingFlags = [
    "--operator=gabor"
    "--ssh=${lib.boolToString cfg.ssh}"
    "--advertise-exit-node=${lib.boolToString cfg.exitNode}"
    "--advertise-routes=${lib.concatStringsSep "," cfg.routes}"
  ]
  ++ lib.optional cfg.acceptRoutes "--accept-routes=true";
in
{
  options.homelab.tailscale = {
    enable = lib.mkEnableOption "Tailscale";

    exitNode = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Offer this host as an exit node (approved by autoApprovers, or in the admin console)";
    };

    routes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "192.168.1.0/24" ];
      description = "Subnets to advertise to the tailnet (approved by autoApprovers, or in the admin console)";
    };

    acceptRoutes = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Use the subnets other nodes advertise. Setting it back to false doesn't undo it on the host: run `tailscale set --accept-routes=false` there";
    };

    ssh = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run Tailscale SSH, so tailnet ACLs decide who can log in";
    };

    tags = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "tag:server" ];
      description = ''
        Tags to log in with, using the OAuth client secret in secrets/tailscale.yaml; the OAuth client
        must be allowed to assign them. Empty: no automatic login.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Hosts with tags must be recipients of secrets/tailscale.yaml in .sops.yaml.
    sops.secrets.tailscale_oauth_client_secret = lib.mkIf (cfg.tags != [ ]) {
      sopsFile = ../secrets/tailscale.yaml;
      key = "oauth_client_secret";
    };

    services.tailscale = {
      enable = true;
      openFirewall = true; # udp port for direct connections
      useRoutingFeatures = if cfg.exitNode || cfg.routes != [ ] then "server" else "client";
      extraSetFlags = settingFlags;
    }
    // lib.optionalAttrs (cfg.tags != [ ]) {
      # tailscaled-autoconnect: runs `tailscale up` with these only while the node is logged out
      authKeyFile = config.sops.secrets.tailscale_oauth_client_secret.path;
      authKeyParameters = {
        ephemeral = false; # keep the device when the host is off
        preauthorized = true; # skip device approval, if the tailnet requires it
      };
      # --reset: `up` otherwise refuses when earlier settings are not all repeated
      extraUpFlags = [
        "--reset"
        "--advertise-tags=${lib.concatStringsSep "," cfg.tags}"
      ]
      ++ settingFlags;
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
