{ config, lib, pkgs, ... }:

# Nix equivalent of ansible role: mta (outgoing mail only)
let
  cfg = config.homelab.mta;
in
{
  options.homelab.mta = {
    enable = lib.mkEnableOption "nullmailer relay-only MTA";

    defaultDomain = lib.mkOption {
      type = lib.types.str;
      default = "home";
      description = "Domain appended to host names without a period";
    };
  };

  config = lib.mkIf cfg.enable {
    # Contents of /etc/nullmailer/remotes. Contains smtp credentials, so it must not end up in
    # the world-readable nix store. Hosts enabling this module must be recipients in .sops.yaml.
    sops.secrets.mta_remotes = {
      sopsFile = ../secrets/mta.yaml;
      owner = config.services.nullmailer.user;
      group = config.services.nullmailer.group;
      restartUnits = [ "nullmailer.service" ];
    };

    services.nullmailer = {
      enable = true;
      remotesFile = config.sops.secrets.mta_remotes.path;
      config = {
        # debian takes this from /etc/mailname; without it mail is sent as user@me
        me = config.networking.hostName;
        defaultdomain = cfg.defaultDomain;
      };
    };

    environment.systemPackages = [ pkgs.mailutils ];
  };
}
