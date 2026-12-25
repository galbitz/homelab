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
  # 192.168.1.18 is the services VIP (DNS of the traefik routes points at it), taken over from
  # services2's keepalived; a plain second address, as no other host shares it.
  networking.useDHCP = false;
  networking.interfaces.ens18.ipv4.addresses = [
    {
      address = "192.168.1.20";
      prefixLength = 24;
    }
    {
      address = "192.168.1.18";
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

  # Beszel agent (the hub is stacks/beszel, on this host). Container stats come with docker: the
  # nixpkgs module puts the agent in the docker group when docker is enabled.
  # secrets/beszel-agent/services3.yaml: `token` (from the hub's "Add System": services3,
  # 192.168.1.20, port 45876) and `fingerprint` (restored before the first start, so a reinstall
  # stays the same system in the hub).
  homelab.beszel-agent.enable = true;

  # Docker compose stacks from stacks/ (values in stacks/services3.env), data in /opt/docker
  homelab.stacks = {
    enable = true;
    stacks = {
      traefik.secrets = true; # nix/secrets/stacks/traefik.env
      newt.secrets = true; # nix/secrets/stacks/newt.env: services2's (docker-server's) Pangolin site
      netboot = { }; # PXE: the router's DHCP must name 192.168.1.18 as TFTP server
      qbittorrent.requiresMounts = [ "/mnt/movies" ]; # downloads to movies/downloads
      nut = { }; # nut_webgui, for the UPS on thin
      dozzle = { };
      homepage = { }; # config in stacks/homepage/config, nothing in /opt/docker
      beszel = {
        secrets = true; # nix/secrets/stacks/beszel.env: tailscale auth key
        stopForBackup = true; # SQLite
      };
      jellyfin = {
        requiresMounts = [ "/mnt/music" "/mnt/movies" ];
        dirs."jellyfin/cache" = "2001:2001"; # not backed up (homelab.backup.exclude)
        stopForBackup = true; # SQLite; stops playback for the few seconds of the 01:00 backup
      };
      uptime-kuma.stopForBackup = true; # SQLite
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
