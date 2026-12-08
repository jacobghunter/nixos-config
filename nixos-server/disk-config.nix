# Boot drive: 256GB NVMe (Best Buy NS-PCNVMEHDE USB enclosure when it was
# formatted, 2026-12-07; replaced the WD Blue HDD that stood in after the
# Micron M500 died). `device` is only read when disko formats - mounts go by
# partlabel (disk-nvme-ESP / disk-nvme-root), so the drive boots the same from
# the USB enclosure or the internal M.2 slot. The disk is named `nvme`, not
# `main`, so its partlabels can't collide with the old WD's disk-main-* ones.
{
  disko.devices = {
    disk = {
      nvme = {
        type = "disk";
        device = "/dev/disk/by-id/usb-Best_Buy_NS-PCNVMEHDE_-C__69345000000002F6-0:0";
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
