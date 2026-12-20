{ config, lib, ... }:

# Nix equivalent of ansible role: containers/nut-master
#
# NUT server for the USB attached UPS, shared on the network (port 3493) for nut_webgui and other
# hosts' upsmon. This host never shuts itself down on low battery: no local upsmon, and the UPS is
# left out of the power-off sequence (the container had SDORDER=-1).
let
  cfg = config.homelab.nut;
in
{
  options.homelab.nut = {
    enable = lib.mkEnableOption "NUT server for a USB UPS";

    name = lib.mkOption {
      type = lib.types.str;
      default = "CP";
      description = "Name of the UPS, as clients address it (<name>@<host>)";
    };

    vendorId = lib.mkOption {
      type = lib.types.str;
      default = "0764"; # CyberPower
      description = "USB vendor id of the UPS";
    };

    serial = lib.mkOption {
      type = lib.types.str;
      default = "CXXMU2001429";
      description = "Serial number of the UPS, to pick it if more than one is attached";
    };
  };

  config = lib.mkIf cfg.enable {
    # Password of the upsd user "admin". Hosts enabling this module must be recipients of
    # secrets/nut.yaml in .sops.yaml.
    sops.secrets.nut_admin_password = {
      sopsFile = ../secrets/nut.yaml;
      key = "admin_password";
      restartUnits = [ "upsd.service" ];
    };

    power.ups = {
      enable = true;
      mode = "netserver";
      openFirewall = true;

      ups.${cfg.name} = {
        driver = "usbhid-ups";
        port = "auto";
        description = "UPS";
        shutdownOrder = -1;
        directives = [
          "vendorid = ${cfg.vendorId}"
          "serial = \"${cfg.serial}\""
          "pollinterval = 15"
        ];
      };

      upsd.listen = [ { address = "0.0.0.0"; } ];

      users.admin = {
        passwordFile = config.sops.secrets.nut_admin_password.path;
        upsmon = "primary";
        instcmds = [ "ALL" ]; # e.g. upscmd -u admin CP@thin beeper.disable
      };

      upsmon.enable = false;
    };
  };
}
