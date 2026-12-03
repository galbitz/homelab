{ modulesPath, pkgs, ... }:

{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk.nix
  ];

  networking.hostName = "dockhand-vm";

  boot.kernelPackages = pkgs.linuxPackages_latest;

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  services.qemuGuest.enable = true;

  homelab.dockhand.enable = true;
  homelab.mta.enable = true;
  homelab.autoupdate = {
    enable = true;
    time = "03:00"; # weekly upgrade + reboot slot; stagger across hosts
  };

  # Never change this after first install; it is not the NixOS version.
  system.stateVersion = "26.11";
}
