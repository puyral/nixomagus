{
  config,
  pkgs,
  pkgs-unstable,
  ...
}:
let
  zeno = config.vars.Zeno.mountPoint;
  bookLocation = "${zeno}/media/books";
in
{
  imports = [
    ./filesharing.nix
    ./photos.nix
    ./forgejo-runner
    ./backup
    ./ai.nix
    ./hermes.nix
    ./homeassistant
  ];
  virtualisation.docker.autoPrune.enable = true;

  params.locations = {
    containers = "${zeno}/containers";
  };

  sops.secrets."paperless/ai_token" = {
    sopsFile = ../ai_token.sops-secret.env;
    format = "dotenv";
  };

  extra = {
    syncthing = {
      enable = true;
      guiAddress = "0.0.0.0:8384";
      extraUsers = [ "photos" ];
    };

    acme = {
      enable = true;
    };

    jellyfin.enable = true;

    zigbee2mqtt = {
      enable = true;
      dongle = "/dev/serial/by-id/usb-ITead_Sonoff_Zigbee_3.0_USB_Dongle_Plus_6c969fdb7c12ec119aa120c7bd930c07-if00-port0";
    };

    paperless = {
      enable = true;
      ai = {
        enable = false;
        tokenFile = config.sops.secrets."paperless/ai_token".path;
        ollamaModel = "mistral";
      };
      # backedupDir = "/mnt/Zeno/administratif/paperless";
    };

    torrent = {
      enable = true;
      user = "simon";
      group = "torrent";
      containered = true;
      transmission = false;
      rtorrent = true;
      downloadDir = "${zeno}/other/downloads";
      extraPaths = {
        "/videos" = "${zeno}/media/videos";
        "/books" = bookLocation;
      };
    };

    calibre-web = {
      enable = false;
      calibreLibrary = bookLocation;
      enableBookUploading = true;
      enableBookConversion = true;
    };

    kavita = {
      enable = true;
      library = bookLocation;
    };

    monitoring = {
      enable = true;
      promtail = {
        enable = true;
        name = "dynas";
        lokiHost = "localhost";
      };
    };

    smartd = {
      enable = true;
      # disks = {
      #   # boot
      #   "nvme-SAMSUNG_MZVLB256HAHQ-00000_S444NB0K507384" = "Boot NVMe";
      #   #"ata-INTENSO_SSD_1642403001004929" # dead
      #   #"ata-INTENSO_SSD_1642403001012229" # dead
      #   "wwn-0x500a0751e608b583" = "Incus SSD"; # Crucial MX500 250GB (Incus ssd pool)

      #   # other
      #   "nvme-eui.0025385991b0d6e9" = "L2ARC NVMe";
      #   # "nvme-eui.5cd2e4e8e6520100" # optane

      #   # Toshiba 3TB
      #   "wwn-0x5000039fc0c49a69" = "Toshiba 3TB 9a69";
      #   #"wwn-0x5000039fc0c49d0f" # dead 2026-11-16
      #   "wwn-0x5000039fc0c4836a" = "Toshiba 3TB 836a";
      #   "wwn-0x5000039fc0c49909" = "Toshiba 3TB 9909";

      #   # seagate 4TB
      #   "wwn-0x5000c500e8fb38c1" = "Seagate 4TB 38c1";
      #   "wwn-0x5000c500e8fb3c9a" = "Seagate 4TB 3c9a";
      #   "wwn-0x5000c500e8fb44a1" = "Seagate 4TB 44a1";
      #   "wwn-0x5000c500e8fb8de4" = "Seagate 4TB 8de4";
      #   "wwn-0x5000c500e95106dc" = "Seagate 4TB 06dc (old spare)";
      #   "wwn-0x5000c5011515497e" = "Seagate 4TB 497e (spare)"; # 2026-11-27
      # };
    };

    cache.enable = false;

    tailscale.exitNode = {
      enable = true;
      interfaces = [ config.vars.mainNetworkInterface ];
    };
    tailscale.exit-container.enable = false;

    fileflows = {
      enable = false;
      networking.reverproxied = true;
      hardware.intelArc = true;
      mediaDirs = [
        "${zeno}/media/videos/Anime"
        "${zeno}/media/photos/video_clips"
      ];
    };

    autoBackup = {
      enable = true;
      toRemote.enable = true;
    };

    # Receive the vaultwarden backups pushed by ovh-fr into
    # /mnt/Zeno/containers, where the usual snapshot/replication
    # utilities pick them up.
    bitwarden.backup.receive.enable = true;

    ntfy = {
      enable = true;
      url = "ntfy";
    };

    anki = {
      enable = false;
      users = [ "simon" ];
    };

    silverbullet = {
      enable = true;
    };

    music-assistant = {
      enable = false;
      musicDir = "${zeno}/media/music";
      snapcast = {
        subdomain = "snapcast";
        bluetoothSink.enable = true;
      };
      providers = [
        "dlna"
        "ytmusic"
        "snapcast"
        "filesystem_local"
      ];
    };

    esphome = {
      enable = true;
      address = "192.168.0.2";
    };

    incus = {
      enable = true;
    };

    forgejo = {
      enable = true;
      providers = [
        "dynas"
        config.vars.gatewayMachine
      ];
      subdomain = "git";
    };
    watchtower.enable = false;
  };
  services.ollama.package = pkgs-unstable.ollama-vulkan;

  # spin down the idle hot spare: drive-internal standby timer (120 x 5s = 10 min idle)
  # ZFS wakes it automatically when it is needed; smartd skips it thanks to -n standby
  services.udev.extraRules = ''
    ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ENV{ID_WWN}=="0x5000c5011515497e", RUN+="${pkgs.hdparm}/bin/hdparm -S 220 /dev/%k"
  '';

  networking = {
    nat = {
      enable = true;
    };
    nginx = {
      enable = true;
      chainingPort = 8080;

      # docker.enable = true;
      # log.level = "INFO";
    };
  };
}
