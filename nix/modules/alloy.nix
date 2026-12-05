{ config, lib, ... }:

# Nix equivalent of ansible role: alloy, with the templates in ansible/templates/alloy.
#
# The Alloy config is split into sections, plain Alloy files in ./alloy. A profile, named after the
# ansible template it replaces, is a list of sections. The chosen sections are installed into
# /etc/alloy, and Alloy loads every .alloy file in that directory as one config. Endpoints and
# tokens are not in the files: they come from the service's environment file (sys.env).
let
  cfg = config.homelab.alloy;

  profiles = {
    lokionly = [ "loki" "system-logs" ];
    docker-server = [ "loki" "system-logs" "syslog" ];
    generic = [ "loki" "prometheus" "system-logs" "system-metrics" "syslog" ];
  };

  sections =
    profiles.${cfg.profile}
    ++ lib.optional cfg.collectDocker "docker-logs"
    ++ lib.optional (cfg.collectDocker && builtins.elem "prometheus" profiles.${cfg.profile}) "docker-metrics";

  has = section: builtins.elem section sections;
in
{
  options.homelab.alloy = {
    enable = lib.mkEnableOption "Grafana Alloy shipping logs (and metrics) to Grafana Cloud";

    profile = lib.mkOption {
      type = lib.types.enum (builtins.attrNames profiles);
      description = ''
        What to collect, as the ansible templates of the same name:
        - lokionly: journal and /var/log
        - docker-server: lokionly, plus a syslog receiver on UDP 1514
        - generic: docker-server, plus host metrics
        Docker logs, and docker metrics if the profile has metrics, are added by collectDocker.
      '';
    };

    collectDocker = lib.mkOption {
      type = lib.types.bool;
      default = config.virtualisation.docker.enable;
      defaultText = lib.literalExpression "config.virtualisation.docker.enable";
      description = "Also collect the logs (and metrics, if the profile has metrics) of docker containers";
    };

    lokiUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://logs-prod-006.grafana.net/loki/api/v1/push";
      description = "Loki push endpoint";
    };

    lokiUser = lib.mkOption {
      type = lib.types.str;
      default = "476138";
      description = "Basic auth user of the Loki endpoint; the token is loki_token in secrets/alloy.yaml";
    };

    prometheusUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://prometheus-prod-13-prod-us-east-0.grafana.net/api/prom/push";
      description = "Prometheus remote write endpoint, used by profiles with metrics";
    };

    prometheusUser = lib.mkOption {
      type = lib.types.str;
      default = "954339";
      description = "Basic auth user of the Prometheus endpoint; the token is prometheus_token in secrets/alloy.yaml";
    };
  };

  config = lib.mkIf cfg.enable {
    # Hosts enabling this module must be recipients of secrets/alloy.yaml in .sops.yaml.
    sops.secrets.alloy_loki_token = {
      sopsFile = ../secrets/alloy.yaml;
      key = "loki_token";
    };
    sops.secrets.alloy_prometheus_token = lib.mkIf (has "prometheus") {
      sopsFile = ../secrets/alloy.yaml;
      key = "prometheus_token";
    };

    # Read by systemd as root before alloy (a DynamicUser) starts
    sops.templates."alloy.env" = {
      content = ''
        LOKI_URL=${cfg.lokiUrl}
        LOKI_USER=${cfg.lokiUser}
        LOKI_TOKEN=${config.sops.placeholder.alloy_loki_token}
      ''
      + lib.optionalString (has "prometheus") ''
        PROMETHEUS_URL=${cfg.prometheusUrl}
        PROMETHEUS_USER=${cfg.prometheusUser}
        PROMETHEUS_TOKEN=${config.sops.placeholder.alloy_prometheus_token}
      '';
      restartUnits = [ "alloy.service" ];
    };

    services.alloy = {
      enable = true;
      environmentFile = config.sops.templates."alloy.env".path;
    };

    systemd.services.alloy.serviceConfig.SupplementaryGroups =
      # /var/log/*.log; the journal group is added by the nixpkgs module
      [ "adm" ] ++ lib.optional cfg.collectDocker "docker";

    # Checked with `alloy validate` at build time by the nixpkgs module
    environment.etc = lib.listToAttrs (map
      (section: lib.nameValuePair "alloy/${section}.alloy" { source = ./alloy/${section}.alloy; })
      sections);

    networking.firewall.allowedUDPPorts = lib.optional (has "syslog") 1514;
  };
}
