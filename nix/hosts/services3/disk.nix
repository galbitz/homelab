{
  # System disk only: Proxmox scsi0 (32 GB). The data disk (scsi1, /opt/docker) is deliberately not
  # declared here, so nix:install never formats it; it is mounted in default.nix. By id rather than
  # /dev/sda, so the two disks can't be mixed up if the kernel names them in another order.
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi0";
    content = {
      type = "gpt";
      partitions = {
        boot = {
          size = "1M";
          type = "EF02"; # BIOS boot, so the VM boots with either SeaBIOS or OVMF
        };
        esp = {
          size = "512M";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };
}
