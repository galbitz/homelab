{ config, lib, ... }:

# Nix equivalent of ansible role: containers/newt
#
# Tunnel client for Pangolin. Every host is its own Pangolin site with its own id and secret, kept in
# secrets/newt/<hostname>.yaml (keys `id` and `secret`), encrypted only to that host and admin.
# Never reuse another host's file: two newt clients with the same id take the site from each other.
let
  cfg = config.homelab.newt;
in
{
  options.homelab.newt = {
    enable = lib.mkEnableOption "Newt tunnel client for Pangolin";

    endpoint = lib.mkOption {
      type = lib.types.str;
      default = "https://pangolin.pa.04a.ca";
      description = "URL of the Pangolin server";
    };

    sopsFile = lib.mkOption {
      type = lib.types.path;
      default = ../secrets/newt + "/${config.networking.hostName}.yaml";
      defaultText = lib.literalExpression ''../secrets/newt/''${config.networking.hostName}.yaml'';
      description = "sops file holding this host's site credentials (keys `id` and `secret`)";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets.newt_id = {
      inherit (cfg) sopsFile;
      key = "id";
    };
    sops.secrets.newt_secret = {
      inherit (cfg) sopsFile;
      key = "secret";
    };

    # Read by systemd as root before newt (a DynamicUser) starts, so root-only is fine
    sops.templates."newt.env" = {
      content = ''
        NEWT_ID=${config.sops.placeholder.newt_id}
        NEWT_SECRET=${config.sops.placeholder.newt_secret}
      '';
      restartUnits = [ "newt.service" ];
    };

    services.newt = {
      enable = true;
      settings.endpoint = cfg.endpoint;
      environmentFile = config.sops.templates."newt.env".path;
    };
  };
}
