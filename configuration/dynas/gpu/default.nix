{ config, pkgs, ... }:
{
  # see https://patchwork.freedesktop.org/patch/674583/?series=154480&rev=2
  # see https://gitlab.freedesktop.org/drm/xe/kernel/-/issues/6221

  boot.kernelParams = [
  ];

  users.users.simon.extraGroups = [
    "video"
    "render"
  ];

  # drivers
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver # QuickSync for Encoding
      # OpenCL + Level Zero for Machine Learning (Immich).
      # nixpkgs >= 26.11: the package no longer has a separate `drivers`
      # output and its postFixup already adds intel-graphics-compiler to
      # libze_intel_gpu.so's RPATH, so the old
      # `intel-compute-runtime-drivers-patched` workaround is no longer needed.
      intel-compute-runtime
      vpl-gpu-rt # Newer Video Processing Library
      # Do NOT add level-zero here: it is a loader, not a driver, and putting
      # libze_tracing_layer.so in /run/opengl-driver/lib shadows newer
      # level-zero versions linked by apps (e.g. llama-cpp-sycl).
    ];
  };

  # GPU notifier in case of crash

  extra.mail.enable = true;
  systemd.services.gpu-crash-monitor = {
    description = "Monitor Intel Xe GPU for crashes and notify";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];

    # Install necessary tools into the script's path
    path = with pkgs; [
      bash
      systemd # for journalctl
      util-linux # for dmesg
      zstd
      mailutils # for 'mail' command
      coreutils
    ];

    serviceConfig = {
      # Restart automatically if the monitoring script crashes
      Restart = "always";
      RestartSec = "10s";
      # Run as root to access dmesg/journal
      User = "root";
    };

    script = builtins.readFile ./monitor-crashes.sh;
  };

}
