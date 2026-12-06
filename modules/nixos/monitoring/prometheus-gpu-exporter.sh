#!/usr/bin/env bash
# Export GPU and NIC power metrics to prometheus textfile collector.
# Used by systemd.services.prometheus-gpu-exporter (prometheus.nix).
set -u

# GPU power (gpu_power_w) is best-effort: xpu-smi (intel/xpumanager) is
# used when it is present in PATH. xpu-smi is not packaged in nixpkgs
# yet; once it lands (or is vendored in this flake), add it to
# environment.systemPackages to activate the metric. (The kernel xe
# driver only exposes GPU temperature + 380W power cap, not
# instantaneous power, so xpu-smi is the only known source.)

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

    # GPU power in watts, via Intel xpu-smi. Try the query API first
    # (stable field name), fall back to dump metric 12 (removed in
    # xpu-smi >= 2.4). Skipped when xpu-smi is unavailable or does
    # not support this GPU.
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
