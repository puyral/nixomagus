#!/usr/bin/env bash
# Export GPU and NIC power metrics to prometheus textfile collector.
# Used by systemd.services.prometheus-gpu-exporter (prometheus.nix).
set -u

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

    # NIC Metrics (Aquantia 10GbE)
    NIC_STATUS=$(cat /sys/bus/pci/devices/0000:0d:00.0/power/runtime_status 2>/dev/null || echo "unknown")
    NIC_VAL=0
    if [ "$NIC_STATUS" = "active" ]; then NIC_VAL=1; elif [ "$NIC_STATUS" = "suspended" ]; then NIC_VAL=0; fi
    echo "nic_10g_runtime_active $NIC_VAL"

  ) > /var/lib/prometheus-node-exporter-textfiles/gpu_metrics.prom.$$
  mv /var/lib/prometheus-node-exporter-textfiles/gpu_metrics.prom.$$ /var/lib/prometheus-node-exporter-textfiles/gpu_metrics.prom
  sleep 60
done
