{ modulesPath, pkgs, ... }:

# thin: HP t430 thin client (Celeron N4000, 1.5 GB RAM, 16 GB eMMC, UEFI) at 192.168.1.4, with the
# CyberPower UPS on USB. Replaces ansible/thin.yml and the hand installed tailscale and beszel-agent.
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    ./disk.nix
  ];

  networking.hostName = "thin";

  # Static, as on Debian (ipam.yaml). enp1s0 is the onboard r8169 nic (c4:65:16:30:f6:4a).
  networking.useDHCP = false;
  networking.interfaces.enp1s0.ipv4.addresses = [
    {
      address = "192.168.1.4";
      prefixLength = 24;
    }
  ];
  # Wake on magic packet to c4:65:16:30:f6:4a. Also needs WoL enabled in the BIOS (Power Management).
  networking.interfaces.enp1s0.wakeOnLan.enable = true;
  networking.defaultGateway = {
    address = "192.168.1.1";
    interface = "enp1s0";
  };
  networking.nameservers = [ "192.168.1.1" ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # what the Debian install loads for its disk and keyboard; usb_storage/sd_mod for USB sticks
  boot.initrd.availableKernelModules = [
    "sdhci_pci"
    "mmc_block"
    "xhci_pci"
    "usbhid"
    "usb_storage"
    "sd_mod"
  ];
  boot.kernelModules = [ "kvm-intel" ];
  # The monitor on HDMI-A-2 (the HDMI port in use) signals a disconnect when it goes to standby, and
  # the graphics driver then turns the console back on, so it never stays dark (base.nix). Forced
  # connected, the port's status is no longer checked. Move this along if the monitor changes port.
  boot.kernelParams = [ "video=HDMI-A-2:e" ];
  hardware.enableRedistributableFirmware = true; # r8169 nic firmware
  hardware.cpu.intel.updateMicrocode = true;

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  # 1.5 GB RAM is not enough to evaluate the flake for autoupdate: compressed swap in RAM first, then
  # the swap partition on the eMMC (disk.nix, lower priority, so rarely written).
  zramSwap.enable = true;
  nix.settings = {
    max-jobs = 1;
    cores = 2;
  };

  homelab.mta.enable = true;
  homelab.autoupdate = {
    enable = true;
    time = "04:00"; # weekly upgrade + reboot slot; stagger across hosts
  };
  homelab.nut.enable = true;
  homelab.newt.enable = true; # secrets/newt/thin.yaml
  homelab.alloy = {
    enable = true;
    profile = "lokionly";
  };
  homelab.tailscale = {
    enable = true;
    exitNode = true;
    routes = [ "192.168.1.0/24" ];
    tags = [ "tag:server" ]; # logs in by itself; secrets/tailscale.yaml
  };
  homelab.beszel-agent.enable = true; # secrets/beszel-agent/thin.yaml

  # Never change this after first install; it is not the NixOS version.
  system.stateVersion = "26.11";
}
