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
      script = ''
        PROM_URL="${cfg.prometheusUrl}"
        MQTT_HOST="${cfg.mqttHost}"
        MQTT_PORT="${toString cfg.mqttPort}"
        INTERVAL=${cfg.intervalSeconds}

        pub() { # topic value [retained]
          mosquitto_pub -h "$MQTT_HOST" -p "$MQTT_PORT" -t "$1" -m "$2" \${3:-}
        }

        discover() { # oid name unit device_class state_class icon
          payload=$(jq -cn \
            --arg oid "$1" --arg name "$2" --arg unit "$3" --arg dc "$4" --arg sc "$5" --arg icon "$6" \
            '{name: $name, unique_id: ("dynas-mon-" + $oid), object_id: $oid,
              state_topic: ("dynas/mon/" + $oid),
              icon: $icon,
              device: {identifiers: ["dynas-mon"], name: "dynas"}}
              + (if $unit != "" then {unit_of_measurement: $unit} else {} end)
              + (if $dc   != "" then {device_class: $dc} else {} end)
              + (if $sc   != "" then {state_class: $sc} else {} end)')
          pub "homeassistant/sensor/$1/config" "$payload" -r
        }

        emit() { # oid promql
          val=$(curl -sG --max-time 10 "$PROM_URL/api/v1/query" \
            --data-urlencode "query=$2" \
            | jq -r '.data.result[0].value[1] // empty' 2>/dev/null) || val=""
          [ -n "$val" ] && pub "dynas/mon/$1" "$val" -r
          return 0
        }

        # object_id | promql | name | unit | device_class | state_class | icon
        METRICS='
        dynas_cpu_load1|node_load1|CPU load (1m)|||measurement|mdi:cpu-64-bit
        dynas_cpu_usage|100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle"}[5m])))|CPU usage|%||measurement|mdi:cpu-64-bit
        dynas_ram_percent|100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)|RAM used|%||measurement|mdi:memory
        dynas_ram_free_gib|node_memory_MemAvailable_bytes / 1073741824|RAM free (GiB)|GiB|||mdi:memory
        dynas_root_free_gib|node_filesystem_avail_bytes{mountpoint="/"} / 1073741824|Root free (GiB)|GiB|||mdi:harddisk
        dynas_root_used_percent|100 * (1 - node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"})|Root used|%||measurement|mdi:harddisk
        dynas_zeno_free_tib|zfs_pool_free_bytes{pool="Zeno"} / 1099511627776|Zeno free (TiB)|TiB|||mdi:database
        dynas_zeno_used_percent|100 * (1 - zfs_pool_free_bytes{pool="Zeno"} / zfs_pool_size_bytes{pool="Zeno"})|Zeno used|%||measurement|mdi:database
        dynas_zeno_health|zfs_pool_health{pool="Zeno"}|Zeno health (1 = online)||||mdi:database-check
        dynas_cpu_temp|max(node_hwmon_temp_celsius{chip="pci0000:00_0000:00:18_3"})|CPU temp|°C|temperature|measurement|mdi:thermometer
        dynas_gpu_temp|max(node_hwmon_temp_celsius{chip="0000:0f:01_0_0000:10:00_0"})|GPU temp|°C|temperature|measurement|mdi:thermometer
        dynas_nic_temp|max(node_hwmon_temp_celsius{chip="0000:03:09_0_0000:0d:00_0"})|NIC temp (enp13s0)|°C|temperature|measurement|mdi:thermometer
        dynas_nvme0_temp|max(node_hwmon_temp_celsius{chip="nvme_nvme0"})|NVMe 0 temp|°C|temperature|measurement|mdi:thermometer
        dynas_nvme1_temp|max(node_hwmon_temp_celsius{chip="nvme_nvme1"})|NVMe 1 temp|°C|temperature|measurement|mdi:thermometer
        dynas_nvme2_temp|max(node_hwmon_temp_celsius{chip="nvme_nvme2"})|NVMe 2 temp|°C|temperature|measurement|mdi:thermometer
        dynas_enp10s0_rx|rate(node_network_receive_bytes_total{device="enp10s0"}[5m]) * 8 / 1000000|enp10s0 in (10GbE)|Mbit/s|data_rate|measurement|mdi:download-network
        dynas_enp10s0_tx|rate(node_network_transmit_bytes_total{device="enp10s0"}[5m]) * 8 / 1000000|enp10s0 out (10GbE)|Mbit/s|data_rate|measurement|mdi:upload-network
        dynas_enp13s0_rx|rate(node_network_receive_bytes_total{device="enp13s0"}[5m]) * 8 / 1000000|enp13s0 in|Mbit/s|data_rate|measurement|mdi:download-network
        dynas_enp13s0_tx|rate(node_network_transmit_bytes_total{device="enp13s0"}[5m]) * 8 / 1000000|enp13s0 out|Mbit/s|data_rate|measurement|mdi:upload-network
        dynas_disk_read|sum(rate(node_disk_read_bytes_total[5m])) / 1048576|Disk read|MiB/s||measurement|mdi:harddisk
        dynas_disk_write|sum(rate(node_disk_written_bytes_total[5m])) / 1048576|Disk write|MiB/s||measurement|mdi:harddisk
        dynas_gpu_power|gpu_power_w|GPU power|W|power|measurement|mdi:gpu
        dynas_gpu_freq|gpu_cur_freq_mhz|GPU frequency|MHz||measurement|mdi:gpu
        dynas_arc_size_gib|node_zfs_arc_size / 1073741824|ARC size|GiB|||mdi:database-search
        dynas_arc_hit_ratio|node_zfs_arc_hits / (node_zfs_arc_hits + node_zfs_arc_misses) * 100|ARC hit ratio|%||measurement|mdi:database-search
        dynas_arc_ram_hits|rate(node_zfs_arc_mfu_hits[5m]) + rate(node_zfs_arc_mru_hits[5m])|ARC RAM hits/s (MFU+MRU)|1/s||measurement|mdi:flash
        dynas_arc_l2_hits|rate(node_zfs_arc_l2_hits[5m])|ARC L2ARC hits/s|1/s||measurement|mdi:flash
        dynas_l2arc_size_tib|node_zfs_arc_l2_size / 1099511627776|L2ARC used|TiB|||mdi:database-sync
        '

        # Publish MQTT auto-discovery once at startup (retained, idempotent).
        while IFS='|' read -r oid promql name unit dc sc icon; do
          oid="\${oid## }" # strip leading spaces (nix indented string)
          case "$oid" in '' | '#'*) continue ;; esac
          discover "$oid" "$name" "$unit" "$dc" "$sc" "$icon"
        done <<< "$METRICS"

        while true; do
          while IFS='|' read -r oid promql name unit dc sc icon; do
            oid="\${oid## }"
            case "$oid" in '' | '#'*) continue ;; esac
            emit "$oid" "$promql"
          done <<< "$METRICS"

          # S.M.A.R.T. drive temperatures: one sensor per monitored disk
          # (node_exporter smartmon collector; published dynamically so new
          # drives appear without a flake change).
          curl -sG --max-time 10 "$PROM_URL/api/v1/query" --data-urlencode 'query=smartmon_temp_celsius' \
            | jq -r '.data.result[]? | [.metric.device, .metric.model, .value[1]] | @tsv' 2>/dev/null \
            | while IFS=$'\t' read -r dev model val; do
                [ -n "$dev" ] || continue
                payload=$(jq -cn --arg oid "dynas_drive_\${dev}_temp" --arg name "Drive \${model} temp" \
                  '{name: $name, unique_id: ("dynas-mon-" + $oid), object_id: $oid,
                    state_topic: ("dynas/mon/" + $oid),
                    unit_of_measurement: "°C", device_class: "temperature",
                    state_class: "measurement", icon: "mdi:thermometer",
                    device: {identifiers: ["dynas-mon"], name: "dynas"}}')
                pub "homeassistant/sensor/dynas_drive_\${dev}_temp/config" "$payload" -r
                pub "dynas/mon/dynas_drive_\${dev}_temp" "$val" -r
              done

          sleep "$INTERVAL"
        done
      '';
    };
  };
}
