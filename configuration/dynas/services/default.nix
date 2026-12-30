{
  config,
  pkgs,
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
      nativeAI = {
        enable = true;
        # llama-swap serves this behind the host's nginx llama.local vhost;
        # private-network containers reach the host at their gateway, which
        # is what llama.local resolves to in the container.
        llmEndpoint = "http://llama.local/v1";
        # Dedicated 100%-GPU burst model tuned for 8 concurrent ~20K-token requests.
        llmModel = "gemma-4-12B-it-qat-UD-Q4";
        maxConcurrentRequests = 8;
        # Keep generous timeout in case llama-swap needs to swap out qwen4-35b first.
        llmRequestTimeout = 300;
        containerHosts.${config.containers.paperless.hostAddress} = [ "llama.local" ];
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
      enable = true;
      musicDir = "${zeno}/media/music";
      providers = [
        "dlna"
        "ytmusic"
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
  };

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
