{
  lib,
  config,
  pkgs,
  ...
}:
{

  options.extra.homeassistant = with lib; {
    enable = mkEnableOption "homeassistant";
    lib = mkOption {
      type = types.raw;
      readOnly = true;
      default = import ./lib.nix { inherit lib; };
      defaultText = literalExpression "import ./lib.nix { inherit lib; }";
      description = ''
        Helpers to write sensors and dashboards as data (entity ids,
        prometheus_sensor query fragments, Lovelace card builders), see
        lib.nix.
      '';
    };
    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/homeassistant";
    };
    settings = mkOption {
      type = (pkgs.formats.yaml { }).type;
      default = { };
      description = ''
        Extra declarative configuration.yaml content, merged into the base
        config of the container (see default.nix). Only YAML-only settings
        belong here; UI-managed state (integrations, dashboards, automations,
        scripts, scenes) stays imperative. Prefer the structured options
        (prometheusSensors, templateSensors, dashboards) where they apply.
      '';
    };
    dashboards = mkOption {
      description = ''
        Declarative (read-only, YAML mode) dashboards, keyed by URL path
        (which must contain a hyphen). UI-made dashboards are unaffected.
      '';
      default = { };
      type = types.attrsOf (
        types.submodule {
          options = {
            title = mkOption { type = types.str; };
            icon = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            show_in_sidebar = mkOption {
              type = types.bool;
              default = true;
            };
            require_admin = mkOption {
              type = types.bool;
              default = false;
            };
            views = mkOption {
              type = types.listOf (pkgs.formats.yaml { }).type;
              description = "Lovelace views";
            };
          };
        }
      );
    };
    extraComponents = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        Home Assistant integrations to bundle in the container, on top of the
        ones the module always ships. Needed when a new integration gets
        configured (e.g. through the UI) or a new sensor platform is used.
      '';
    };
    prometheus = {
      url = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "http://192.168.100.1:9001";
        description = ''
          Prometheus base URL queried by the prometheus_sensor custom
          component; required when prometheusSensors is non-empty. Machines
          typically derive it from the hass container host address.
        '';
      };
      scanInterval = mkOption {
        type = types.ints.positive;
        default = 30;
        description = "Seconds between prometheus_sensor poll rounds.";
      };
      round = mkOption {
        type = types.nullOr (types.ints.between 0 12);
        default = 2;
        description = ''
          Number of decimals query results are rounded to (the PromQL
          round() to_nearest argument); null disables rounding.
        '';
      };
    };
    prometheusSensors = mkOption {
      description = ''
        Prometheus-backed sensors, evaluated by the prometheus_sensor custom
        component against prometheus.url. Keyed by sensor id; the key doubles
        as the HA unique_id (the sensor identity) unless unique_id is set. The
        query fragment helpers of extra.homeassistant.lib fill in the common
        metadata:

          prometheusSensors.cpu_load = ha.prom.percent "100 * node_load1" // {
            name = "CPU load";
          };

        Any other prometheus_sensor query key is passed through as is.
      '';
      default = { };
      type = types.attrsOf (
        types.submodule {
          freeformType = (pkgs.formats.yaml { }).type;
          options = {
            name = mkOption {
              type = types.str;
              description = ''
                Friendly name; the entity_id is derived from it
                (sensor.<slug of name>).
              '';
            };
            unique_id = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "HA unique id, defaults to the sensor id (the attrset key).";
            };
            expr = mkOption {
              type = types.str;
              description = "PromQL expression; must return exactly one series.";
            };
            unit_of_measurement = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            device_class = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            state_class = mkOption {
              type = types.nullOr (
                types.enum [
                  "measurement"
                  "total"
                  "total_increasing"
                ]
              );
              default = null;
            };
          };
        }
      );
    };
    templateSensors = mkOption {
      description = ''
        Template sensors (template integration), keyed by sensor id; the key
        doubles as the HA unique_id unless unique_id is set. Any other
        template sensor key is passed through as is.
      '';
      default = { };
      type = types.attrsOf (
        types.submodule {
          freeformType = (pkgs.formats.yaml { }).type;
          options = {
            name = mkOption {
              type = types.str;
              description = "Friendly name; the entity_id is derived from it (sensor.<slug of name>).";
            };
            unique_id = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "HA unique id, defaults to the sensor id (the attrset key).";
            };
            state = mkOption {
              type = types.str;
              description = "Template computing the state.";
            };
            availability = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "Template deciding the availability.";
            };
            icon = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "Icon, plain or template.";
            };
            unit_of_measurement = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            device_class = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            state_class = mkOption {
              type = types.nullOr (
                types.enum [
                  "measurement"
                  "total"
                  "total_increasing"
                ]
              );
              default = null;
            };
          };
        }
      );
    };
    thread = {
      enable = mkEnableOption "a Thread border router (OTBR) on the host";
      radio = {
        device = mkOption {
          type = types.str;
          example = "/dev/serial/by-id/usb-Espressif_USB_JTAG_serial_debug_unit_58:E6:C5:12:FA:E8-if00";
          description = "Serial device of the IEEE 802.15.4 radio.";
        };
        baudRate = mkOption {
          type = types.ints.positive;
          default = 460800;
          description = "Baud rate of the radio serial line.";
        };
        flowControl = mkOption {
          type = types.bool;
          default = false;
          description = "Hardware flow control on the radio serial line.";
        };
      };
      backboneInterface = mkOption {
        type = types.str;
        example = "enp10s0";
        description = "Host interface bridging the Thread network onto the LAN.";
      };
    };
    matter = {
      enable = mkEnableOption "a Matter bridge (python-matter-server) on the host";
      primaryInterface = mkOption {
        type = types.str;
        example = "enp10s0";
        description = "Host interface used as the primary interface.";
      };
    };
  };
}
