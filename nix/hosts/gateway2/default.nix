{ modulesPath, pkgs, ... }:

# gateway2: Proxmox VM 411 on ovhbeast (4 cores, 8 GB), replacing gateway (VM 410, ansible/gateway.yml).
# The public entry point: ovhbeast forwards 80, 443 and 51820/udp to it. NixOS runs the host; the apps
# run as docker compose stacks from stacks/.
#
# It faces the internet, so it gets as few secrets as possible: Tailscale is logged in by hand (no tags),
# and it is not a recipient of secrets/tailscale.yaml.
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk.nix
  ];

  networking.hostName = "gateway2";

  # Static (ipam.yaml), behind ovhbeast's NAT. eth0 is the VM's only nic; without predictable names it
  # is always called that, whatever PCI slot the VM's machine type puts it in.
  # 192.168.100.10 is the address ovhbeast forwards the public ports to, taken over from gateway.
  networking.usePredictableInterfaceNames = false;
  networking.useDHCP = false;
  networking.interfaces.eth0.ipv4.addresses = [
    {
      address = "192.168.100.11";
      prefixLength = 24;
    }
    {
      address = "192.168.100.10";
      prefixLength = 24;
    }
  ];
  networking.defaultGateway = {
    address = "192.168.100.1";
    interface = "eth0";
  };
  networking.nameservers = [ "9.9.9.9" ];

  # App data of the docker stacks, on its own disk (Proxmox scsi1, 16 GB) so a reinstall keeps it.
  # Not in disk.nix: formatted once by hand with `mkfs.ext4 -L docker-data /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi1`.
  # nofail: a missing disk doesn't stop the boot (ssh stays reachable); docker and the stacks then don't
  # start either (modules/stacks.nix).
  fileSystems."/opt/docker" = {
    device = "/dev/disk/by-label/docker-data";
    fsType = "ext4";
    options = [ "nofail" ];
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.kernelModules = [ "wireguard" ]; # gerbil's tunnels (stacks/pangolin)

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  services.qemuGuest.enable = true;

  homelab.mta.enable = true;
  homelab.autoupdate = {
    enable = true;
    time = "06:00"; # weekly upgrade + reboot slot; stagger across hosts (services3 05:00)
  };
  homelab.alloy = {
    enable = true;
    profile = "lokionly"; # docker logs come with docker.nix (collectDocker)
  };

  # Logged in by hand once (`sudo tailscale login`), as a user-owned device. Accepts routes, to reach
  # the home network.
  homelab.tailscale = {
    enable = true;
    ssh = false;
    acceptRoutes = true;
  };

  # Docker compose stacks from stacks/ (values in stacks/gateway2.env), data in /opt/docker
  homelab.stacks = {
    enable = true;
    networks = [ "pangolin" ]; # Pangolin's local site reaches the apps on it by container name
    stacks = {
      pangolin.secrets = true; # nix/secrets/stacks/pangolin.env
      silverbullet = { };
      syncthing = { }; # never start a second copy of its data elsewhere, it has the same device key
    };
  };

  # Never change this after first install; it is not the NixOS version.
  system.stateVersion = "26.11";
}
