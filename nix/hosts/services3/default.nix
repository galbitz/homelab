{ modulesPath, pkgs, ... }:

# services3: Proxmox VM (4 cores, 8 GB) at 192.168.1.20, replacing services2 (ansible/services2.yml).
# NixOS runs the host; the apps run as docker compose stacks from stacks/ (see ../../services2-plan.md).
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk.nix
  ];

  networking.hostName = "services3";

  # Static (ipam.yaml). ens18 is the VM's virtio nic.
  # At cutover it also takes over the services VIP 192.168.1.18 from services2.
  networking.useDHCP = false;
  networking.interfaces.ens18.ipv4.addresses = [
    {
      address = "192.168.1.20";
      prefixLength = 24;
    }
  ];
  networking.defaultGateway = {
    address = "192.168.1.1";
    interface = "ens18";
  };
  networking.nameservers = [ "192.168.1.1" ];

  # App data of the docker stacks, on its own disk (Proxmox scsi1, 16 GB) so a reinstall keeps it.
  # Not in disk.nix: formatted once by hand with `mkfs.ext4 -L docker-data /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi1`.
  # nofail: a missing disk doesn't stop the boot (ssh stays reachable). Stacks must then not start
  # either, or they would create empty data on the root disk: their units need RequiresMountsFor=/opt/docker.
  fileSystems."/opt/docker" = {
    device = "/dev/disk/by-label/docker-data";
    fsType = "ext4";
    options = [ "nofail" ];
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  services.qemuGuest.enable = true;

  homelab.mta.enable = true;
  homelab.autoupdate = {
    enable = true;
    time = "05:00"; # weekly upgrade + reboot slot; stagger across hosts (test-vm 03:00, thin 04:00)
  };
  homelab.alloy = {
    enable = true;
    profile = "docker-server"; # as on services2; docker logs come with docker.nix (collectDocker)
  };

  # As on services2, without notes (nothing there used it). secrets/network-mounts.yaml
  homelab.network-mounts = {
    enable = true;
    mounts = {
      music.mode = "0755"; # jellyfin, read-only
      movies = { }; # jellyfin; qbittorrent downloads to movies/downloads
      backup.share = "filebackup";
    };
  };

  # Nightly restic backup of the whole data disk to /mnt/backup/services3/restic. secrets/backup.yaml
  homelab.backup = {
    enable = true;
    exclude = [ "/opt/docker/jellyfin/cache" ];
  };

  # Never change this after first install; it is not the NixOS version.
  system.stateVersion = "26.11";
}
