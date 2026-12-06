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
        # Default is empty: the metric list is host-specific, provided by
        # the host configuration (see configuration/dynas/services/
        # homeassistant.nix).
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
        };
      };
    };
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
        # Trailing newline: the bridge's `while read` loop would silently
        # skip a final line without one (lost the last metric once).
        metricsFile = pkgs.writeText "ha-mqtt-bridge-metrics.txt"
          (builtins.concatStringsSep "\n" (
            map (m: "${m.objectId}|${m.promql}|${m.name}|${m.unit}|${m.deviceClass}|${m.stateClass}|${m.icon}")
                cfg.metrics
          ) + "\n");
      });
    };
  };
}
