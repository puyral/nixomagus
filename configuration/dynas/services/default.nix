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

    ro-sysadmin = {
      enable = true;
      user = "hermes";
      authorizedKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIABEZaBB4pP5YaYG0IjE/x2rXn9rGWaYRjgHBTUOfrf9 hermes"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF8XDys/reg2GYs37Z6qMAjkwOg/1YE3FprWv75EKQ9R simon@sandbox"
      ];
      extraGroups = ["systemd-journal-remote"];
    };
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
