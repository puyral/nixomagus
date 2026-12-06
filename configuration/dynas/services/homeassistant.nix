# dynas Home Assistant: the container itself (modules/nixos/homeassistant)
# and the "Dynas monitoring" sensors.
#
# The sensors come from the prometheus_sensor custom integration
# (mweinelt/ha-prometheus-sensor): HA runs one PromQL query per sensor
# against dynas' Prometheus. Each expr must return exactly one series.
{ config, lib, ... }:
let
  prometheusPort = config.services.prometheus.port;

  GiB = "1073741824";
  TiB = "1099511627776";

  gauge = unit: expr: {
    inherit expr;
    unit_of_measurement = unit;
    state_class = "measurement";
  };
  percent = gauge "%";
  temperature = expr: gauge "°C" expr // { device_class = "temperature"; };
  dataRate = expr: gauge "Mbit/s" "${expr} * 8 / 1000000" // { device_class = "data_rate"; };

  # <id> = { <query> } -> unique_id "dynas_<id>"
  forEach = xs: f: lib.listToAttrs (lib.concatMap f xs);

  hwmonChips = {
    cpu = { name = "CPU"; chip = "pci0000:00_0000:00:18_3"; };
    gpu = { name = "GPU"; chip = "0000:0f:01_0_0000:10:00_0"; };
    nic = { name = "NIC"; chip = "0000:03:09_0_0000:0d:00_0"; };
    nvme_0 = { name = "NVMe 0"; chip = "nvme_nvme0"; };
    nvme_1 = { name = "NVMe 1"; chip = "nvme_nvme1"; };
    nvme_2 = { name = "NVMe 2"; chip = "nvme_nvme2"; };
  };
  # S.M.A.R.T. temperatures, from prometheus-smartmon-exporter
  drives = [ "sda" "sdb" "sdc" "sdd" "sde" "sdf" "nvme0n1" "nvme1n1" "nvme2n1" ];
  nics = {
    enp10s0 = { label = " (10GbE)"; suffix = "_10gbe"; };
    enp13s0 = { label = ""; suffix = ""; };
  };

  sensors =
    {
      cpu_load_1m = { name = "CPU load (1m)"; expr = "node_load1"; state_class = "measurement"; };
      cpu_usage = percent ''100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle"}[5m])))'' // { name = "CPU usage"; };
      ram_used = percent "100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)" // { name = "RAM used"; };
      ram_free_gib = { name = "RAM free (GiB)"; expr = "node_memory_MemAvailable_bytes / ${GiB}"; unit_of_measurement = "GiB"; };
      root_free_gib = { name = "root free (GiB)"; expr = ''node_filesystem_avail_bytes{mountpoint="/"} / ${GiB}''; unit_of_measurement = "GiB"; };
      root_used = percent ''100 * (1 - node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"})'' // { name = "root used"; };
      zeno_free_tib = { name = "Zeno free (TiB)"; expr = ''zfs_pool_free_bytes{pool="Zeno"} / ${TiB}''; unit_of_measurement = "TiB"; };
      zeno_used = percent ''100 * (1 - zfs_pool_free_bytes{pool="Zeno"} / zfs_pool_size_bytes{pool="Zeno"})'' // { name = "Zeno used"; };
      zeno_health = { name = "Zeno health (1 = online)"; expr = ''zfs_pool_health{pool="Zeno"}''; };

      disk_read = gauge "MiB/s" "sum(rate(node_disk_read_bytes_total[5m])) / 1048576" // { name = "disk read"; };
      disk_write = gauge "MiB/s" "sum(rate(node_disk_written_bytes_total[5m])) / 1048576" // { name = "disk write"; };

      gpu_power = gauge "W" "gpu_power_w" // { name = "GPU power"; device_class = "power"; };
      gpu_frequency = gauge "MHz" "gpu_cur_freq_mhz" // { name = "GPU frequency"; };

      arc_size = { name = "ARC size"; expr = "node_zfs_arc_size / ${GiB}"; unit_of_measurement = "GiB"; };
      arc_hit_ratio = percent "node_zfs_arc_hits / (node_zfs_arc_hits + node_zfs_arc_misses) * 100" // { name = "ARC hit ratio"; };
      arc_ram_hits_s = gauge "1/s" "rate(node_zfs_arc_mfu_hits[5m]) + rate(node_zfs_arc_mru_hits[5m])" // { name = "ARC RAM hits/s"; };
      arc_l2_hits_s = gauge "1/s" "rate(node_zfs_arc_l2_hits[5m])" // { name = "ARC L2 hits/s"; };
      l2arc_used = { name = "L2ARC used"; expr = "node_zfs_arc_l2_size / ${TiB}"; unit_of_measurement = "TiB"; };
    }
    // lib.mapAttrs' (id: { name, chip }: {
      name = "${id}_temp";
      value = temperature ''max(node_hwmon_temp_celsius{chip="${chip}"})'' // { name = "${name} temp"; };
    }) hwmonChips
    // forEach drives (disk: [
      {
        name = "drive_${disk}_temp";
        value = temperature ''smartmon_temperature_current{disk="/dev/${disk}"}'' // { name = "drive ${disk} temp"; };
      }
    ])
    // forEach (lib.attrNames nics) (
      dev:
      let
        inherit (nics.${dev}) label suffix;
        direction = dir: metric: {
          name = "${dev}_${dir}${suffix}";
          value = dataRate ''rate(node_network_${metric}_bytes_total{device="${dev}"}[5m])'' // {
            name = "${dev} ${dir}${label}";
          };
        };
      in
      [
        (direction "in" "receive")
        (direction "out" "transmit")
      ]
    );
in
{
  extra.homeassistant = {
    enable = true;
    settings.sensor = [
      {
        platform = "prometheus_sensor";
        url = "http://${config.containers.hass.hostAddress}:${toString prometheusPort}";
        scan_interval = 30;
        queries = lib.mapAttrsToList (
          id: query:
          query
          // {
            name = "Dynas ${query.name}";
            unique_id = "dynas_${id}";
          }
        ) sensors;
      }
    ];
  };

  # Prometheus has no auth: only expose it to the HA container.
  networking.firewall.interfaces."ve-hass".allowedTCPPorts = [ prometheusPort ];
}
