{ config, lib, pkgs, ... }:

let
  enable = config.extra.monitoring.enable;
  cfg = config.extra.monitoring.prometheus;
in
lib.mkIf enable {
  # GPU power (gpu_power_w) is best-effort: the textfile script below uses
  # xpu-smi (intel/xpumanager) when it is present in PATH. xpu-smi is not
  # packaged in nixpkgs yet; once it lands (or is vendored in this flake),
  # add it to environment.systemPackages to activate the metric.
  # (The kernel xe driver only exposes GPU temperature + 380W power cap,
  # not instantaneous power, so xpu-smi is the only known source.)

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
          # NOTE: there is no "smartmon" collector in node_exporter (it dies
          # with "unknown long flag '--collector.smartmon'"). SMART drive
          # temperatures are written to the textfile collector by
          # prometheus-smartmon-exporter (smartmon_temp_celsius) and
          # consumed by the HA MQTT bridge (ha-mqtt-bridge.nix).
        ];
        extraFlags = [ "--collector.textfile.directory=/var/lib/prometheus-node-exporter-textfiles" ];
        port = cfg.port + 1;
      };
      zfs = {
        enable = true;
        port = cfg.port + 2;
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

  systemd.services.prometheus-smartmon-exporter = {
    description = "Export SMART drive temperatures to prometheus textfile collector";
    wantedBy = [ "multi-user.target" ];
    after = [ "smartd.service" ];
    script = builtins.readFile ./prometheus-smartmon-exporter.sh;
    serviceConfig = {
      Restart = "always";
      RestartSec = "30s";
      Environment = "PATH=${pkgs.smartmontools}/bin";
    };
  };
}
