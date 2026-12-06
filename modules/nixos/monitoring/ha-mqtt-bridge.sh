#!/usr/bin/env bash
# Bridge dynas Prometheus metrics to MQTT for Home Assistant.
# Used by systemd.services.prometheus-ha-mqtt-bridge (ha-mqtt-bridge.nix).
# @prometheusUrl@, @mqttHost@, @mqttPort@, @intervalSeconds@, @metricsFile@
# are substituted at build time (pkgs.replaceVars). The metrics file has
# one line per metric: objectId|promql|name|unit|device_class|state_class|icon
set -u

PROM_URL="@prometheusUrl@"
MQTT_HOST="@mqttHost@"
MQTT_PORT="@mqttPort@"
INTERVAL="@intervalSeconds@"
METRICS_FILE="@metricsFile@"

pub() { # topic value [retained]
  mosquitto_pub -h "$MQTT_HOST" -p "$MQTT_PORT" -t "$1" -m "$2" ${3:-}
}

discover() { # oid name unit device_class state_class icon
  # HA >= 2025.x: the entity id comes from default_entity_id (with domain),
  # not from the legacy object_id field.
  payload=$(jq -cn \
    --arg oid "$1" --arg name "$2" --arg unit "$3" --arg dc "$4" --arg sc "$5" --arg icon "$6" \
    '{name: $name, unique_id: ("dynas-mon-" + $oid), object_id: $oid,
      default_entity_id: ("sensor." + $oid),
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

# Publish MQTT auto-discovery once at startup (retained, idempotent).
while IFS='|' read -r oid promql name unit dc sc icon; do
  case "$oid" in '' | '#'*) continue ;; esac
  discover "$oid" "$name" "$unit" "$dc" "$sc" "$icon"
done < "$METRICS_FILE"

while true; do
  while IFS='|' read -r oid promql name unit dc sc icon; do
    case "$oid" in '' | '#'*) continue ;; esac
    emit "$oid" "$promql"
  done < "$METRICS_FILE"

  # S.M.A.R.T. drive temperatures: one sensor per monitored disk
  # (node_exporter smartmon collector; published dynamically so new
  # drives appear without a flake change).
  curl -sG --max-time 10 "$PROM_URL/api/v1/query" --data-urlencode 'query=smartmon_temp_celsius' \
    | jq -r '.data.result[]? | [.metric.device, .metric.model, .value[1]] | @tsv' 2>/dev/null \
    | while IFS=$'\t' read -r dev model val; do
        [ -n "$dev" ] || continue
        payload=$(jq -cn --arg oid "dynas_drive_${dev}_temp" --arg name "Drive ${model} temp" \
          '{name: $name, unique_id: ("dynas-mon-" + $oid), object_id: $oid,
            default_entity_id: ("sensor." + $oid),
            state_topic: ("dynas/mon/" + $oid),
            unit_of_measurement: "°C", device_class: "temperature",
            state_class: "measurement", icon: "mdi:thermometer",
            device: {identifiers: ["dynas-mon"], name: "dynas"}}')
        pub "homeassistant/sensor/dynas_drive_${dev}_temp/config" "$payload" -r
        pub "dynas/mon/dynas_drive_${dev}_temp" "$val" -r
      done

  sleep "$INTERVAL"
done
