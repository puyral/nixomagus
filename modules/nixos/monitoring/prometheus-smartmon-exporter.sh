#!/usr/bin/env bash
# Export S.M.A.R.T. drive temperatures (smartmon_temp_celsius) to the
# prometheus textfile collector. There is no smartmon collector in
# node_exporter, so this script provides the metric (consumed by the HA
# MQTT bridge, which publishes one sensor per drive).
# Used by systemd.services.prometheus-smartmon-exporter (prometheus.nix).
set -u

DIR=/var/lib/prometheus-node-exporter-textfiles
OUT="$DIR/smartmon.prom"

mkdir -p "$DIR"
while true; do
  (
    echo "# HELP smartmon_temp_celsius S.M.A.R.T. drive temperature in Celsius"
    echo "# TYPE smartmon_temp_celsius gauge"
    if command -v smartctl >/dev/null 2>&1; then
      # smartctl --scan lists sda, sdb, nvme0, ... (one per line)
      while IFS= read -r dev; do
        [ -n "$dev" ] || continue
        # Keep only the device name part (scan may print /dev/sda or nvme0).
        dname=${dev##*/}
        model=$(smartctl -i "$dev" 2>/dev/null \
          | awk -F': *' '/Model Number/ {gsub(/^ +| +$/, "", $2); print $2; exit}')
        # Temperature attribute: "Temperature_Celsius" (SATA/NVMe) or
        # "Airflow_Temperature_Celsius"; in the smartctl -A table the
        # RAW_VALUE is field 10 (ID# NAME FLAG VALUE WORST THRESH TYPE
        # UPDATED WHEN_FAILED RAW_VALUE).
        temp=$(smartctl -A "$dev" 2>/dev/null \
          | awk '$2 ~ /Temperature_Celsius$/ {print $10; exit}')
        printf '%s\n' "$temp" | grep -qE '^[0-9]+$' || continue
        model=${model//\\/\\\\}
        model=${model//\"/\\\"}
        printf 'smartmon_temp_celsius{device="%s",model="%s"} %s\n' \
          "$dname" "${model:-unknown}" "$temp"
      done < <(smartctl --scan 2>/dev/null | awk '{print $1}')
    fi
  ) > "$OUT.tmp.$$"
  mv "$OUT.tmp.$$" "$OUT"
  sleep 60
done
