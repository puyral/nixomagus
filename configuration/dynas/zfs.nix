{
  lib,
  ...
}:
{
  boot = {
    supportedFilesystems = [ "zfs" ];
    # Load the LSI SAS2008 HBA in initrd so Zeno's disks are probed in parallel
    # with stage 1 instead of blocking zfs-import-Zeno.service in stage 2.
    initrd.availableKernelModules = [ "mpt3sas" ];
    zfs = {
      extraPools = [ "Zeno" ];
      forceImportRoot = true;
    };
    # OpenZFS on Linux takes module parameters via kernelParams (not FreeBSD sysctl).
    kernelParams = [ "zfs.l2arc_rebuild_enabled=1" ];
  };
  networking.hostId = "007f0200";

  # see https://manpages.debian.org/bookworm/zfs-auto-snapshot/zfs-auto-snapshot.8.en.html
  # for more control
  #
  # Zeno/media/videos is excluded
  services.zfs = {
    autoSnapshot = {
      enable = true;
      monthly = 5;
      flags = "-k -p -v --utc";
    };
    autoScrub.enable = true;

    zed = {
      settings = {
        ZED_EMAIL_ADDR = [
          "admin@puyral.fr"
        ];

        ZED_NOTIFY_INTERVAL_SECS = 3600;
        ZED_NOTIFY_VERBOSE = true;

        ZED_SCRUB_AFTER_RESILVER = true;
      };
    };
  };

  # Defer persistent catch-up snapshots until after multi-user.target so they
  # don't compete with container/service startup for ZFS I/O during boot.
  systemd.services =
    lib.genAttrs
      [
        "zfs-snapshot-frequent"
        "zfs-snapshot-hourly"
        "zfs-snapshot-daily"
        "zfs-snapshot-weekly"
        "zfs-snapshot-monthly"
      ]
      (_: {
        after = [ "multi-user.target" ];
      });

  vars.Zeno.mountPoint = "/mnt/Zeno";
}
