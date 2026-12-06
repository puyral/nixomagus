{ config, lib, ... }:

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
          # S.M.A.R.T. drive temperatures (smartmon_temp_celsius), consumed
          # by the HA MQTT bridge (ha-mqtt-bridge.nix).
          "smartmon"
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
    script = ''
      mkdir -p /var/lib/prometheus-node-exporter-textfiles
      while true; do
        (
          # GPU Metrics (Intel Arc B580)
          GPU_STATUS=$(cat /sys/bus/pci/devices/0000:10:00.0/power/runtime_status 2>/dev/null || echo "unknown")
          GPU_VAL=0
          if [ "$GPU_STATUS" = "active" ]; then GPU_VAL=1; elif [ "$GPU_STATUS" = "suspended" ]; then GPU_VAL=0; fi
          echo "gpu_runtime_active $GPU_VAL"

          GPU_CUR_FREQ=$(cat /sys/class/drm/card0/device/tile0/gt0/freq0/cur_freq 2>/dev/null || echo 0)
          echo "gpu_cur_freq_mhz $GPU_CUR_FREQ"

          # GPU power in watts, via Intel xpu-smi (best-effort; xpu-smi is
          # not packaged in nixpkgs yet — see module comment). Try the
          # query API first (stable field name), fall back to dump metric
          # 12 (removed in xpu-smi >= 2.4). Skipped when xpu-smi is
          # unavailable or does not support this GPU.
          if command -v xpu-smi >/dev/null 2>&1; then
            GPU_POWER=$(xpu-smi query --query-gpu=power.draw --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d '[:space:]')
            if ! printf '%s' "$GPU_POWER" | grep -qE '^[0-9]+(\.[0-9]+)?$'; then
              GPU_POWER=$(xpu-smi dump -d 0 -m 12 2>/dev/null | awk 'NR==1 {print $NF}')
            fi
            if printf '%s' "$GPU_POWER" | grep -qE '^[0-9]+(\.[0-9]+)?$'; then
              echo "gpu_power_w $GPU_POWER"
            fi
          fi

          # NIC Metrics (Aquantia 10GbE)
          NIC_STATUS=$(cat /sys/bus/pci/devices/0000:0d:00.0/power/runtime_status 2>/dev/null || echo "unknown")
          NIC_VAL=0
          if [ "$NIC_STATUS" = "active" ]; then NIC_VAL=1; elif [ "$NIC_STATUS" = "suspended" ]; then NIC_VAL=0; fi
          echo "nic_10g_runtime_active $NIC_VAL"

        ) > /var/lib/prometheus-node-exporter-textfiles/gpu_metrics.prom.$$
        mv /var/lib/prometheus-node-exporter-textfiles/gpu_metrics.prom.$$ /var/lib/prometheus-node-exporter-textfiles/gpu_metrics.prom
        sleep 60
      done
    '';
    serviceConfig = {
      Restart = "always";
      RestartSec = "10s";
    };
  };
}
