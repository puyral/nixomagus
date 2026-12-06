#!/usr/bin/env bash
# Loop wrapper for the vendored smartmon.sh (see smartmon.sh header for
# provenance). Runs the full S.M.A.R.T. scan every 60s and publishes
# smartmon.prom for the prometheus textfile collector.
# Used by systemd.services.prometheus-smartmon-exporter (prometheus.nix).
# Consumed by HA via the prometheus_sensor custom integration (see
# modules/nixos/homeassistant) — no MQTT bridge involved.
set -u

: "${SMARTMON_SCRIPT:?SMARTMON_SCRIPT must be set (path to smartmon.sh)}"

DIR=/var/lib/prometheus-node-exporter-textfiles
mkdir -p "$DIR"
while true; do
  # On a failed scan keep the previous file (last known values) rather
  # than wiping the metrics.
  if "$SMARTMON_SCRIPT" --seagate_special > "$DIR/smartmon.prom.tmp.$$" 2>/dev/null; then
    mv -f "$DIR/smartmon.prom.tmp.$$" "$DIR/smartmon.prom"
  else
    rm -f "$DIR/smartmon.prom.tmp.$$"
  fi
  sleep 60
done
