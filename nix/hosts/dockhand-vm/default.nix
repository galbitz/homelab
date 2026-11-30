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

  sops.defaultSopsFile = ./secrets.yaml;

  homelab.dockhand.enable = true;
  homelab.mta.enable = true;

  # Never change this after first install; it is not the NixOS version.
  system.stateVersion = "26.11";
}
