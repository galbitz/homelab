{ config, lib, pkgs, ... }:

# Beszel monitoring agent, reporting to the hub (stacks/beszel, on services3). Not an ansible role: it was installed
# by hand on thin with the hub's install script.
#
# Each host is its own system in the hub, with its own token and fingerprint, kept in
# secrets/beszel-agent/<hostname>.yaml (keys `token` and `fingerprint`), encrypted only to that host and
# admin. The fingerprint is put in place before the agent's first start, so a reinstalled host stays
# the same system in the hub. For a new host, leave `fingerprint` out: the agent makes one.
let
  cfg = config.homelab.beszel-agent;
  dataDir = config.services.beszel.agent.dataDir;
in
{
  options.homelab.beszel-agent = {
    enable = lib.mkEnableOption "Beszel monitoring agent";

    hubUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://192.168.1.18:38090";
      description = "URL of the Beszel hub (the services VIP, on services3: stacks/beszel)";
    };

    hubKey = lib.mkOption {
      type = lib.types.str;
      default = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFzV/xWJIS29CKwy7P7rv5wUQQeXDEXaSbs5QOIm53Ev";
      description = "Public key of the hub, the only one allowed to connect";
    };

    sopsFile = lib.mkOption {
      type = lib.types.path;
      default = ../secrets/beszel-agent + "/${config.networking.hostName}.yaml";
      defaultText = lib.literalExpression ''../secrets/beszel-agent/''${config.networking.hostName}.yaml'';
      description = "sops file holding this host's token and (optional) fingerprint";
    };

    restoreFingerprint = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether sopsFile has a `fingerprint` to restore";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets.beszel_agent_token = {
      inherit (cfg) sopsFile;
      key = "token";
    };
    sops.secrets.beszel_agent_fingerprint = lib.mkIf cfg.restoreFingerprint {
      inherit (cfg) sopsFile;
      key = "fingerprint";
    };

    # Read by systemd as root before the agent (a DynamicUser) starts
    sops.templates."beszel-agent.env" = {
      content = ''
        TOKEN=${config.sops.placeholder.beszel_agent_token}
      '';
      restartUnits = [ "beszel-agent.service" ];
    };

    services.beszel.agent = {
      enable = true;
      openFirewall = true; # the hub can also connect to the agent (port 45876)
      environment = {
        KEY = cfg.hubKey;
        HUB_URL = cfg.hubUrl;
      };
      environmentFile = config.sops.templates."beszel-agent.env".path;
    };

    # "+": as root, after systemd created the state directory; never replaces the agent's own file
    systemd.services.beszel-agent.serviceConfig.ExecStartPre = lib.mkIf cfg.restoreFingerprint [
      "+${pkgs.writeShellScript "beszel-agent-fingerprint" ''
        [ -e ${dataDir}/fingerprint ] ||
          install -m 0644 ${config.sops.secrets.beszel_agent_fingerprint.path} ${dataDir}/fingerprint
      ''}"
    ];
  };
}
