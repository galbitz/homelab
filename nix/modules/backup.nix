{ config, lib, pkgs, ... }:

# Replaces ansible role: file_backup (rsync + tar.gz of a folder list, last 3 kept)
#
# Nightly restic backup to a repository on the backup share (/mnt/backup, homelab.network-mounts).
# The repository password is restic_password in secrets/backup.yaml: without it the backups can't
# be read, so it is also encrypted to the admin key.
#
# Units in stopUnits are stopped for the backup and started again after it, whether or not it
# worked, so SQLite databases (uptime-kuma, beszel, jellyfin) are copied while nothing writes them.
#
# By hand, as root: restic-opt-docker snapshots / restore <id> --target /tmp/restore / check
let
  cfg = config.homelab.backup;
  name = "opt-docker"; # restic-backups-<name>.service, and restic-<name> wrapper on PATH
  unit = "restic-backups-${name}.service";
in
{
  options.homelab.backup = {
    enable = lib.mkEnableOption "nightly restic backup to the backup share";

    paths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "/opt/docker" ];
      description = "What to back up";
    };

    exclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "/opt/docker/jellyfin/cache" ];
      description = "Paths left out (caches and other data that can be thrown away)";
    };

    repository = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/backup/${config.networking.hostName}/restic";
      defaultText = lib.literalExpression ''"/mnt/backup/''${config.networking.hostName}/restic"'';
      description = "restic repository; created on the first run";
    };

    time = lib.mkOption {
      type = lib.types.str;
      default = "01:00";
      description = "When the backup runs each day (systemd calendar time)";
    };

    stopUnits = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "stack-uptime-kuma.service" ];
      description = "Units stopped during the backup and started again after it";
    };

    notifyOnFailure = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Mail notification_email from secrets/autoupdate.yaml when a backup fails (needs homelab.mta)";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      # Hosts enabling this module must be recipients of secrets/backup.yaml in .sops.yaml.
      sops.secrets.backup_restic_password = {
        sopsFile = ../secrets/backup.yaml;
        key = "restic_password";
      };

      services.restic.backups.${name} = {
        inherit (cfg) paths exclude repository;
        passwordFile = config.sops.secrets.backup_restic_password.path;
        initialize = true;
        extraBackupArgs = [ "--one-file-system" ];
        timerConfig = {
          OnCalendar = cfg.time;
          Persistent = true; # caught up at boot if the host was off
        };
        pruneOpts = [
          "--keep-daily 7"
          "--keep-weekly 4"
          "--keep-monthly 6"
        ];
        # Reads 5% of the data each run, so all of it is checked about every three weeks
        checkOpts = [ "--read-data-subset=5%" ];
        backupPrepareCommand = lib.mkIf (cfg.stopUnits != [ ]) ''
          ${config.systemd.package}/bin/systemctl stop ${lib.escapeShellArgs cfg.stopUnits}
        '';
        # Runs after the backup, also when it failed
        backupCleanupCommand = lib.mkIf (cfg.stopUnits != [ ]) ''
          ${config.systemd.package}/bin/systemctl start ${lib.escapeShellArgs cfg.stopUnits}
        '';
      };

      # Without the share the repository path is a plain folder on the root disk: don't run then.
      systemd.services."restic-backups-${name}".unitConfig.RequiresMountsFor = [ cfg.repository ];
    }

    (lib.mkIf cfg.notifyOnFailure {
      assertions = [
        {
          assertion = config.homelab.mta.enable;
          message = "homelab.backup.notifyOnFailure needs homelab.mta.enable (or set it to false)";
        }
      ];

      # Same address as autoupdate's failure mail; hosts must be recipients of secrets/autoupdate.yaml.
      sops.secrets.backup_notification_email = {
        sopsFile = ../secrets/autoupdate.yaml;
        key = "notification_email";
      };

      systemd.services."restic-backups-${name}".onFailure = [ "restic-backups-${name}-notify.service" ];

      systemd.services."restic-backups-${name}-notify" = {
        description = "Mail the log of a failed restic backup";
        serviceConfig.Type = "oneshot";
        script = ''
          to="$(cat ${config.sops.secrets.backup_notification_email.path})"
          {
            echo "To: $to"
            echo "Subject: backup failed on ${config.networking.hostName}"
            echo
            ${config.systemd.package}/bin/journalctl --unit ${unit} --lines 200 --no-pager
          } | ${config.security.wrapperDir}/sendmail "$to"
        '';
      };
    })
  ]);
}
