{ config, lib, ... }:

let
  enable = config.extra.monitoring.enable;
  cfg = config.extra.monitoring.prometheus;
in
lib.mkIf enable {
  services.prometheus = {
    enable = true;
    port = cfg.port;
    exporters = {
      node = {
        enable = true;
        enabledCollectors = [
          "systemd"
          "hwmon"
          "cpufreq"
          "textfile"
          # ZFS ARC / zpool metrics (node_zfs_*); listed explicitly although
          # recent node_exporter builds enable it by default.
          "zfs"
        ];
        extraFlags = [ "--collector.textfile.directory=/var/lib/prometheus-node-exporter-textfiles" ];
        port = cfg.port + 1;
      };
      zfs = {
        enable = true;
        port = cfg.port + 2;
      };
      # S.M.A.R.T. metrics (smartctl_device_temperature, ...), labelled with
      # the /dev/disk/by-id name of the extra.smartd disks (autodiscovery
      # with unstable sdX names otherwise). Spun-down disks are not woken
      # (--smartctl.powermode-check defaults to standby).
      smartctl = {
        enable = config.services.smartd.enable;
        port = cfg.port + 3;
        devices = map (d: d.device) config.services.smartd.devices;
      };
    };

    scrapeConfigs = [
      {
        job_name = "node-dynas";
        static_configs = [
          { targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.node.port}" ]; }
        ];
      }
      {
        job_name = "zfs-dynas";
        static_configs = [
          { targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.zfs.port}" ]; }
        ];
      }
    ]
    ++ lib.optionals config.services.prometheus.exporters.smartctl.enable [
      {
        job_name = "smartctl-dynas";
        static_configs = [
          { targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.smartctl.port}" ]; }
        ];
      }
    ]
    ++ [
      {
        job_name = "zigbee2mqtt";
        static_configs = [
          # Scraping the z2m container directly
          { targets = [ "${config.containers.z2m.localAddress}:8080" ]; }
        ];
      }
      {
        job_name = "telegraf";
        static_configs = [
          { targets = [ "127.0.0.1:9273" ]; }
        ];
      }
    ];

  };

  services.telegraf = {
    enable = true;
    extraConfig = {
      agent = {
        interval = "10s";
        flush_interval = "10s";
      };
      inputs = {
        mqtt_consumer = {
          servers = [ "tcp://127.0.0.1:1883" ];
          topics = [ "zigbee2mqtt/+" ];
          data_format = "json";
        };
      };
      outputs = {
        prometheus_client = {
          listen = ":9273";
        };
      };
    };
  };

  systemd.services.prometheus-gpu-exporter = {
    description = "Export GPU and NIC power metrics to prometheus textfile collector";
    wantedBy = [ "multi-user.target" ];
    script = builtins.readFile ./prometheus-gpu-exporter.sh;
    serviceConfig = {
      Restart = "always";
      RestartSec = "10s";
    };
  };
}
