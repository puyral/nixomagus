{ config, pkgs, ... }:
let
  # Workaround for nixpkgs bug: intel-compute-runtime's postFixup only adds
  # intel-graphics-compiler/lib to libigdrcl.so's RPATH, not libze_intel_gpu.so's,
  # causing Level Zero to fail to dlopen libigc.so.2 / libigdfcl.so.2 and abort.
  intel-compute-runtime-drivers =
    pkgs.runCommand "intel-compute-runtime-drivers-patched"
      {
        nativeBuildInputs = [ pkgs.patchelf ];
      }
      ''
        mkdir -p $out/lib
        cp -a ${pkgs.intel-compute-runtime.drivers}/lib/* $out/lib/
        for f in $out/lib/libze_intel_gpu.so.*; do
          if [ ! -L "$f" ]; then
            chmod u+w "$f"
            patchelf --add-rpath ${pkgs.intel-graphics-compiler}/lib "$f"
          fi
        done
      '';
in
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
      intel-compute-runtime # OpenCL for Machine Learning (Immich)
      intel-compute-runtime-drivers # Level Zero driver (with IGC in RPATH)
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
