{ config, lib, pkgs, ... }:

let
  enable = config.extra.monitoring.enable;
  cfg = config.extra.monitoring.haMqttBridge;
in
{
  options.extra.monitoring.haMqttBridge = lib.mkOption {
    description = "Bridge dynas Prometheus metrics to MQTT so Home Assistant can display them";
    type = lib.types.submodule {
      options = {
        enable = lib.mkEnableOption "the Prometheus-to-MQTT bridge for Home Assistant";
        prometheusUrl = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:9001";
        };
        mqttHost = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1";
        };
        mqttPort = lib.mkOption {
          type = lib.types.port;
          default = 1883;
        };
        intervalSeconds = lib.mkOption {
          type = lib.types.int;
          default = 30;
        };
        # Add/remove bridged metrics here: one entry per sensor. The bridge
        # publishes MQTT auto-discovery + states, so each entry becomes a
        # sensor.<objectId> entity in Home Assistant automatically.
        metrics = lib.mkOption {
          description = "Metrics to bridge from Prometheus to Home Assistant";
          type = lib.types.listOf (lib.types.submodule {
            options = {
              objectId = lib.mkOption {
                type = lib.types.str;
                description = "Home Assistant object id (entity becomes sensor.<objectId>)";
              };
              promql = lib.mkOption {
                type = lib.types.str;
                description = "PromQL expression evaluated as an instant query";
              };
              name = lib.mkOption {
                type = lib.types.str;
                description = "Display name in Home Assistant";
              };
              unit = lib.mkOption {
                type = lib.types.str;
                default = "";
                description = "Unit of measurement (empty = none)";
              };
              deviceClass = lib.mkOption {
                type = lib.types.str;
                default = "";
                description = "Home Assistant device class (empty = none)";
              };
              stateClass = lib.mkOption {
                type = lib.types.str;
                default = "";
                description = "Home Assistant state class, e.g. measurement (empty = none)";
              };
              icon = lib.mkOption {
                type = lib.types.str;
                default = "";
                description = "MDI icon (empty = none)";
              };
            };
          });
          default = [
            # System
            { objectId = "dynas_cpu_load1"; promql = "node_load1"; name = "CPU load (1m)"; stateClass = "measurement"; icon = "mdi:cpu-64-bit"; }
            { objectId = "dynas_cpu_usage"; promql = "100 * (1 - avg(rate(node_cpu_seconds_total{mode=\"idle\"}[5m])))"; name = "CPU usage"; unit = "%"; stateClass = "measurement"; icon = "mdi:cpu-64-bit"; }
            { objectId = "dynas_ram_percent"; promql = "100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)"; name = "RAM used"; unit = "%"; stateClass = "measurement"; icon = "mdi:memory"; }
            { objectId = "dynas_ram_free_gib"; promql = "node_memory_MemAvailable_bytes / 1073741824"; name = "RAM free (GiB)"; unit = "GiB"; icon = "mdi:memory"; }
            { objectId = "dynas_root_free_gib"; promql = "node_filesystem_avail_bytes{mountpoint=\"/\"} / 1073741824"; name = "Root free (GiB)"; unit = "GiB"; icon = "mdi:harddisk"; }
            { objectId = "dynas_root_used_percent"; promql = "100 * (1 - node_filesystem_avail_bytes{mountpoint=\"/\"} / node_filesystem_size_bytes{mountpoint=\"/\"})"; name = "Root used"; unit = "%"; stateClass = "measurement"; icon = "mdi:harddisk"; }
            # ZFS (zpool Zeno)
            { objectId = "dynas_zeno_free_tib"; promql = "zfs_pool_free_bytes{pool=\"Zeno\"} / 1099511627776"; name = "Zeno free (TiB)"; unit = "TiB"; icon = "mdi:database"; }
            { objectId = "dynas_zeno_used_percent"; promql = "100 * (1 - zfs_pool_free_bytes{pool=\"Zeno\"} / zfs_pool_size_bytes{pool=\"Zeno\"})"; name = "Zeno used"; unit = "%"; stateClass = "measurement"; icon = "mdi:database"; }
            { objectId = "dynas_zeno_health"; promql = "zfs_pool_health{pool=\"Zeno\"}"; name = "Zeno health (1 = online)"; icon = "mdi:database-check"; }
            # Temperatures
            { objectId = "dynas_cpu_temp"; promql = "max(node_hwmon_temp_celsius{chip=\"pci0000:00_0000:00:18_3\"})"; name = "CPU temp"; unit = "°C"; deviceClass = "temperature"; stateClass = "measurement"; icon = "mdi:thermometer"; }
            { objectId = "dynas_gpu_temp"; promql = "max(node_hwmon_temp_celsius{chip=\"0000:0f:01_0_0000:10:00_0\"})"; name = "GPU temp"; unit = "°C"; deviceClass = "temperature"; stateClass = "measurement"; icon = "mdi:thermometer"; }
            { objectId = "dynas_nic_temp"; promql = "max(node_hwmon_temp_celsius{chip=\"0000:03:09_0_0000:0d:00_0\"})"; name = "NIC temp (enp13s0)"; unit = "°C"; deviceClass = "temperature"; stateClass = "measurement"; icon = "mdi:thermometer"; }
            { objectId = "dynas_nvme0_temp"; promql = "max(node_hwmon_temp_celsius{chip=\"nvme_nvme0\"})"; name = "NVMe 0 temp"; unit = "°C"; deviceClass = "temperature"; stateClass = "measurement"; icon = "mdi:thermometer"; }
            { objectId = "dynas_nvme1_temp"; promql = "max(node_hwmon_temp_celsius{chip=\"nvme_nvme1\"})"; name = "NVMe 1 temp"; unit = "°C"; deviceClass = "temperature"; stateClass = "measurement"; icon = "mdi:thermometer"; }
            { objectId = "dynas_nvme2_temp"; promql = "max(node_hwmon_temp_celsius{chip=\"nvme_nvme2\"})"; name = "NVMe 2 temp"; unit = "°C"; deviceClass = "temperature"; stateClass = "measurement"; icon = "mdi:thermometer"; }
            # Network (physical interfaces)
            { objectId = "dynas_enp10s0_rx"; promql = "rate(node_network_receive_bytes_total{device=\"enp10s0\"}[5m]) * 8 / 1000000"; name = "enp10s0 in (10GbE)"; unit = "Mbit/s"; deviceClass = "data_rate"; stateClass = "measurement"; icon = "mdi:download-network"; }
            { objectId = "dynas_enp10s0_tx"; promql = "rate(node_network_transmit_bytes_total{device=\"enp10s0\"}[5m]) * 8 / 1000000"; name = "enp10s0 out (10GbE)"; unit = "Mbit/s"; deviceClass = "data_rate"; stateClass = "measurement"; icon = "mdi:upload-network"; }
            { objectId = "dynas_enp13s0_rx"; promql = "rate(node_network_receive_bytes_total{device=\"enp13s0\"}[5m]) * 8 / 1000000"; name = "enp13s0 in"; unit = "Mbit/s"; deviceClass = "data_rate"; stateClass = "measurement"; icon = "mdi:download-network"; }
            { objectId = "dynas_enp13s0_tx"; promql = "rate(node_network_transmit_bytes_total{device=\"enp13s0\"}[5m]) * 8 / 1000000"; name = "enp13s0 out"; unit = "Mbit/s"; deviceClass = "data_rate"; stateClass = "measurement"; icon = "mdi:upload-network"; }
            # Disk I/O
            { objectId = "dynas_disk_read"; promql = "sum(rate(node_disk_read_bytes_total[5m])) / 1048576"; name = "Disk read"; unit = "MiB/s"; stateClass = "measurement"; icon = "mdi:harddisk"; }
            { objectId = "dynas_disk_write"; promql = "sum(rate(node_disk_written_bytes_total[5m])) / 1048576"; name = "Disk write"; unit = "MiB/s"; stateClass = "measurement"; icon = "mdi:harddisk"; }
            # GPU
            { objectId = "dynas_gpu_power"; promql = "gpu_power_w"; name = "GPU power"; unit = "W"; deviceClass = "power"; stateClass = "measurement"; icon = "mdi:gpu"; }
            { objectId = "dynas_gpu_freq"; promql = "gpu_cur_freq_mhz"; name = "GPU frequency"; unit = "MHz"; stateClass = "measurement"; icon = "mdi:gpu"; }
            # ZFS ARC
            { objectId = "dynas_arc_size_gib"; promql = "node_zfs_arc_size / 1073741824"; name = "ARC size"; unit = "GiB"; icon = "mdi:database-search"; }
            { objectId = "dynas_arc_hit_ratio"; promql = "node_zfs_arc_hits / (node_zfs_arc_hits + node_zfs_arc_misses) * 100"; name = "ARC hit ratio"; unit = "%"; stateClass = "measurement"; icon = "mdi:database-search"; }
            { objectId = "dynas_arc_ram_hits"; promql = "rate(node_zfs_arc_mfu_hits[5m]) + rate(node_zfs_arc_mru_hits[5m])"; name = "ARC RAM hits/s (MFU+MRU)"; unit = "1/s"; stateClass = "measurement"; icon = "mdi:flash"; }
            { objectId = "dynas_arc_l2_hits"; promql = "rate(node_zfs_arc_l2_hits[5m])"; name = "ARC L2ARC hits/s"; unit = "1/s"; stateClass = "measurement"; icon = "mdi:flash"; }
            { objectId = "dynas_l2arc_size_tib"; promql = "node_zfs_arc_l2_size / 1099511627776"; name = "L2ARC used"; unit = "TiB"; icon = "mdi:database-sync"; }
          ];
        };
      };
    };
    default = { enable = true; };
  };

  config = lib.mkIf (enable && cfg.enable) {
    systemd.services.prometheus-ha-mqtt-bridge = {
      description = "Bridge dynas Prometheus metrics to MQTT for Home Assistant";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" "prometheus.service" "mosquitto.service" ];
      wants = [ "network-online.target" ];
      requires = [ "mosquitto.service" ];
      serviceConfig = {
        Restart = "always";
        RestartSec = "10s";
        Environment = "PATH=${pkgs.curl}/bin:${pkgs.jq}/bin:${pkgs.mosquitto}/bin:/run/wrappers/bin";
      };
      script = builtins.readFile (pkgs.replaceVars ./ha-mqtt-bridge.sh {
        prometheusUrl = cfg.prometheusUrl;
        mqttHost = cfg.mqttHost;
        mqttPort = toString cfg.mqttPort;
        intervalSeconds = toString cfg.intervalSeconds;
        # One line per metric: objectId|promql|name|unit|device_class|state_class|icon
        metricsFile = pkgs.writeText "ha-mqtt-bridge-metrics.txt"
          (builtins.concatStringsSep "\n" (
            map (m: "${m.objectId}|${m.promql}|${m.name}|${m.unit}|${m.deviceClass}|${m.stateClass}|${m.icon}")
                cfg.metrics
          ));
      });
    };
  };
}
