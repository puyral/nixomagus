# prometheus_sensor queries (mweinelt/ha-prometheus-sensor): HA runs one
# PromQL query per sensor against dynas' Prometheus. Each expr must return
# exactly one series.
#
# Grouped so that the dashboard can iterate over the families:
# <family>.<id> = <query>; sensors get unique_id "dynas_<id>" and name
# "Dynas <name>", and are annotated with their entity id, in default.nix.
{
  config,
  lib,
  ha,
}:
let
  inherit (ha.prom)
    gauge
    percent
    temperature
    dataRate
    ;

  GiB = "1073741824";
  TiB = "1099511627776";

  gpuChip = "0000:0f:01_0_0000:10:00_0";
in
rec {
  # Mbit/s, used as the dashboard gauge range
  linkSpeeds = {
    # 0000:0d:00.0, the Aquantia 10GbE
    enp13s0 = 10000;
    enp10s0 = 1000;
  };

  # zfs_exporter health codes, in order (the "Zeno health" template sensor
  # in default.nix maps them to the pool state)
  poolStates = [
    "ONLINE"
    "DEGRADED"
    "FAULTED"
    "OFFLINE"
    "UNAVAIL"
    "REMOVED"
    "SUSPENDED"
  ];

  system = {
    # 1 min load average, as a percentage of the CPU count
    cpu_load = percent ''100 * node_load1 / count(node_cpu_seconds_total{mode="idle"})'' // {
      name = "CPU load";
    };
    cpu_usage = percent ''100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle"}[5m])))'' // {
      name = "CPU usage";
    };
    ram_used = percent "100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)" // {
      name = "RAM used";
    };
    ram_free = gauge "GiB" "node_memory_MemAvailable_bytes / ${GiB}" // {
      name = "RAM free";
    };
    root_used =
      percent ''100 * (1 - node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"})''
      // {
        name = "Root used";
      };
    root_free = gauge "GiB" ''node_filesystem_avail_bytes{mountpoint="/"} / ${GiB}'' // {
      name = "Root free";
    };
    zeno_used =
      percent ''100 * (1 - zfs_pool_free_bytes{pool="Zeno"} / zfs_pool_size_bytes{pool="Zeno"})''
      // {
        name = "Zeno used";
      };
    zeno_free = gauge "TiB" ''zfs_pool_free_bytes{pool="Zeno"} / ${TiB}'' // {
      name = "Zeno free";
    };
    # zfs_exporter code: 0 online, 1 degraded, ..., see poolStates above
    zeno_health_code = {
      name = "Zeno health code";
      expr = ''zfs_pool_health{pool="Zeno"}'';
    };
  };

  disk = {
    disk_read = gauge "MiB/s" "sum(rate(node_disk_read_bytes_total[5m])) / 1048576" // {
      name = "Disk read";
    };
    disk_write = gauge "MiB/s" "sum(rate(node_disk_written_bytes_total[5m])) / 1048576" // {
      name = "Disk write";
    };
  };

  arc = {
    arc_size = gauge "GiB" "node_zfs_arc_size / ${GiB}" // {
      name = "ARC size";
    };
    arc_hit_ratio =
      percent "100 * rate(node_zfs_arc_hits[5m]) / (rate(node_zfs_arc_hits[5m]) + rate(node_zfs_arc_misses[5m]))"
      // {
        name = "ARC hit ratio";
      };
    arc_miss_ratio =
      percent "100 * rate(node_zfs_arc_misses[5m]) / (rate(node_zfs_arc_hits[5m]) + rate(node_zfs_arc_misses[5m]))"
      // {
        name = "ARC miss ratio";
      };
    # L2ARC lookups only happen on ARC misses: use a longer window so that
    # it is never 0/0
    l2arc_hit_ratio =
      percent "100 * rate(node_zfs_arc_l2_hits[1h]) / (rate(node_zfs_arc_l2_hits[1h]) + rate(node_zfs_arc_l2_misses[1h]))"
      // {
        name = "L2ARC hit ratio";
      };
    l2arc_miss_ratio =
      percent "100 * rate(node_zfs_arc_l2_misses[1h]) / (rate(node_zfs_arc_l2_hits[1h]) + rate(node_zfs_arc_l2_misses[1h]))"
      // {
        name = "L2ARC miss ratio";
      };
    arc_ram_hits = gauge "1/s" "rate(node_zfs_arc_mfu_hits[5m]) + rate(node_zfs_arc_mru_hits[5m])" // {
      name = "ARC RAM hits";
    };
    arc_l2_hits = gauge "1/s" "rate(node_zfs_arc_l2_hits[5m])" // {
      name = "ARC L2 hits";
    };
    l2arc_used = gauge "GiB" "node_zfs_arc_l2_size / ${GiB}" // {
      name = "L2ARC used";
    };
  };

  gpu = {
    # No GPU power: the xe driver only has a card energy counter
    # (hwmon energy1_input, Battlemage PMT telemetry), and it is not exposed
    # on dynas.
    gpu_frequency = gauge "MHz" "gpu_cur_freq_mhz" // {
      name = "GPU frequency";
    };
  };

  hwmonTemps =
    lib.mapAttrs'
      (id: { name, chip }: {
        name = "${id}_temp";
        value = temperature ''max(node_hwmon_temp_celsius{chip="${chip}"})'' // {
          name = "${name} temp";
        };
      })
      {
        cpu = {
          name = "CPU";
          chip = "pci0000:00_0000:00:18_3";
        };
        gpu = {
          name = "GPU";
          chip = gpuChip;
        };
        nic = {
          name = "NIC (enp13s0)";
          chip = "0000:03:09_0_0000:0d:00_0";
        };
        nvme_0 = {
          name = "NVMe 0";
          chip = "nvme_nvme0";
        };
        nvme_1 = {
          name = "NVMe 1";
          chip = "nvme_nvme1";
        };
        nvme_2 = {
          name = "NVMe 2";
          chip = "nvme_nvme2";
        };
      };

  # S.M.A.R.T. temperatures (smartctl exporter) of the disks watched by
  # smartd, labelled with their /dev/disk/by-id name. Spun-down disks are
  # not woken up: they keep their last reading.
  # HA keeps the original entity_id in its registry when a sensor with an
  # existing unique_id is renamed; map renamed drives to their existing
  # entity_id so the dashboard still finds them without losing history.
  driveTemps =
    let
      legacyEntities = {
        "nvme-SAMSUNG_MZVLB256HAHQ-00000_S444NB0K507384" = "sensor.dynas_boot_nvme_temp";
        "wwn-0x500a0751e608b583" = "sensor.dynas_incus_ssd_temp";
        "nvme-eui.0025385991b0d6e9" = "sensor.dynas_l2arc_nvme_temp";
        "wwn-0x5000c500e95106dc" = "sensor.dynas_seagate_4tb_06dc_old_spare_temp";
      };
    in
    lib.mapAttrs' (
      _:
      {
        id,
        friendlyName,
        ...
      }:
      {
        # keyed by the disk id: renaming a disk keeps the same HA entity
        name = "drive_${lib.replaceStrings [ "-" "." ] [ "_" "_" ] id}_temp";
        value =
          temperature ''smartctl_device_temperature{device="${id}",temperature_type="current"}''
          // {
            name = "${friendlyName} temp";
          }
          // lib.optionalAttrs (legacyEntities ? ${id}) {
            entity = legacyEntities.${id};
          };
      }
    ) (lib.filterAttrs (_: { registerToSMART, ... }: registerToSMART) config.disks);

  network = lib.concatMapAttrs (
    dev: _:
    let
      direction = dir: metric: {
        "${dev}_${dir}" = dataRate ''rate(node_network_${metric}_bytes_total{device="${dev}"}[5m])'' // {
          name = "${dev} ${dir}";
        };
      };
    in
    direction "in" "receive" // direction "out" "transmit"
  ) linkSpeeds;

  all = system // disk // arc // gpu // hwmonTemps // driveTemps // network;
}
