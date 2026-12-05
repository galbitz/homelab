{
  # The 16 GB eMMC (mmcblk0). Boots in UEFI mode; the BIOS boot partition is unused but harmless.
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/mmc-hA8aP__0x4ee6117b";
    content = {
      type = "gpt";
      partitions = {
        boot = {
          size = "1M";
          type = "EF02"; # BIOS boot, so it boots in either BIOS or UEFI mode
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
        # Activated by nix:install after Disko formats it. The install runs out of memory without it:
        # nixos-anywhere installer lives in RAM and leaves ~400 MB of the 1.5 GB free.
        swap = {
          size = "2G";
          content = {
            type = "swap";
            priority = 1; # below zram (modules: zramSwap, priority 5)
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
