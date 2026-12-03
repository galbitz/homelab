{ config, lib, ... }:

# Nix equivalent of ansible role: autoupdate
#
# Once a week the host rebuilds itself from the flake on GitHub (main), so it picks up whatever
# flake.lock pins there. Renovate bumps flake.lock weekly and automerges it once CI builds every host.
let
  cfg = config.homelab.autoupdate;

  # cfg.time shifted by whole hours, wrapping past midnight
  timeParts = lib.splitString ":" cfg.time;
  shiftHours = n:
    let hour = lib.mod (lib.toIntBase10 (builtins.elemAt timeParts 0) + n + 24) 24;
    in "${lib.fixedWidthNumber 2 hour}:${builtins.elemAt timeParts 1}";
in
{
  options.homelab.autoupdate = {
    enable = lib.mkEnableOption "weekly unattended upgrades from the flake on GitHub";

    flake = lib.mkOption {
      type = lib.types.str;
      default = "github:galbitz/homelab?dir=nix";
      description = "Flake to upgrade from; the host's name is appended as the configuration";
    };

    day = lib.mkOption {
      type = lib.types.str;
      default = "Sun";
      description = "Day of the week of the upgrade (systemd calendar weekday)";
    };

    time = lib.mkOption {
      type = lib.types.strMatching "([01][0-9]|2[0-3]):[0-5][0-9]";
      default = "03:00";
      description = ''
        Local time (HH:MM) the weekly upgrade starts. Services restart when it switches, and the host
        reboots right after if the kernel changed. Give each host its own time so they don't all go
        down at once.
      '';
    };

    reboot = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Reboot after an upgrade that changed the kernel, initrd or kernel modules";
    };

    notifyOnFailure = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Mail notification_email from secrets/autoupdate.yaml when an upgrade fails (needs homelab.mta)";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      system.autoUpgrade = {
        enable = true;
        flake = "${cfg.flake}#${config.networking.hostName}";
        dates = "${cfg.day} ${cfg.time}";
        randomizedDelaySec = "0";
        allowReboot = cfg.reboot;
        # The upgrade must finish inside this window to reboot (the check is exclusive, hence the
        # hour before cfg.time). A kernel change outside it, e.g. a run caught up at boot because
        # the host was off at cfg.time, is only installed for the next boot and not switched to.
        rebootWindow = {
          lower = shiftHours (-1);
          upper = shiftHours 2;
        };
      };

      # old generations are removed by nix.gc (base.nix); this keeps old kernels from filling /boot
      boot.loader.grub.configurationLimit = lib.mkDefault 10;
    }

    (lib.mkIf cfg.notifyOnFailure {
      assertions = [
        {
          assertion = config.homelab.mta.enable;
          message = "homelab.autoupdate.notifyOnFailure needs homelab.mta.enable (or set it to false)";
        }
      ];

      # Hosts enabling this module must be recipients of secrets/autoupdate.yaml in .sops.yaml.
      sops.secrets.autoupdate_notification_email = {
        sopsFile = ../secrets/autoupdate.yaml;
        key = "notification_email";
      };

      systemd.services.nixos-upgrade.onFailure = [ "nixos-upgrade-notify.service" ];

      systemd.services.nixos-upgrade-notify = {
        description = "Mail the log of a failed nixos-upgrade";
        serviceConfig.Type = "oneshot";
        script = ''
          to="$(cat ${config.sops.secrets.autoupdate_notification_email.path})"
          {
            echo "To: $to"
            echo "Subject: nixos-upgrade failed on ${config.networking.hostName}"
            echo
            ${config.systemd.package}/bin/journalctl --unit nixos-upgrade.service --lines 200 --no-pager
          } | ${config.security.wrapperDir}/sendmail "$to"
        '';
      };
    })
  ]);
}
