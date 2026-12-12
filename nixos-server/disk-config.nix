# Boot drive: the 256GB Samsung PM991a NVMe that shipped in the OptiPlex 5000 SFF (i5-12500),
# installed 2026-12-12 when the server moved off the OptiPlex 3060. Before
# that: a 256GB WD SN520 (2026-12-07), a WD Blue HDD stand-in, and the Micron
# M500 that died 2026-11-27. `device` is only read when disko formats - mounts
# go by partlabel (disk-boot-ESP / disk-boot-root). The disk is named `boot`,
# not `nvme` or `main`, so its partlabels can't collide with the SN520's
# disk-nvme-* or the old WD's disk-main-* when either is plugged in to copy
# data off.
{
  disko.devices = {
    disk = {
      boot = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-PM991a_NVMe_Samsung_256GB__S660NX2T557280";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              type = "EF00";
              size = "500M";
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
    };
  };
}
