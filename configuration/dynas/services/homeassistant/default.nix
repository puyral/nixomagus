# dynas Home Assistant: the container itself (modules/nixos/homeassistant),
# the dynas monitoring sensors (sensors.nix) and their dashboard
# (dashboard.nix).
{ config, lib, ... }:
let
  prometheusPort = config.services.prometheus.port;

  sensors = import ./sensors.nix { inherit config lib; };

  # HA derives the entity id from the name (slugified) on first sight;
  # good enough for these ASCII names.
  slug =
    s:
    lib.concatStringsSep "_" (
      lib.filter (x: lib.isString x && x != "") (builtins.split "[^a-z0-9]+" (lib.toLower s))
    );
  name = id: "Dynas ${sensors.all.${id}.name}";
  entity = id: sensors.all.${id}.entity or "sensor.${slug (name id)}";

  zenoHealthName = "Dynas Zeno health";
  # zigbee2mqtt plug the server is powered through
  serverPower = "sensor.server_power";
  # zfs_exporter health codes, in order
  poolStates = [
    "ONLINE"
    "DEGRADED"
    "FAULTED"
    "OFFLINE"
    "UNAVAIL"
    "REMOVED"
    "SUSPENDED"
  ];
in
{
  extra.homeassistant = {
    enable = true;

    settings = {
      sensor = [
        {
          platform = "prometheus_sensor";
          url = "http://${config.containers.hass.hostAddress}:${toString prometheusPort}";
          scan_interval = 30;
          queries = lib.mapAttrsToList (
            id: query:
            (removeAttrs query [ "entity" ])
            // {
              # at most two decimals
              expr = "round(${query.expr}, 0.01)";
              name = name id;
              unique_id = "dynas_${id}";
            }
          ) sensors.all;
        }
      ];

      template = [
        {
          sensor = [
            {
              name = zenoHealthName;
              unique_id = "dynas_zeno_health";
              state = "{{ [${
                lib.concatMapStringsSep ", " (s: "'${s}'") poolStates
              }][states('${entity "zeno_health_code"}') | int] }}";
              availability = "{{ states('${entity "zeno_health_code"}') | is_number }}";
              icon = "{{ 'mdi:database-check' if this.state == 'ONLINE' else 'mdi:database-alert' }}";
            }
          ];
        }
      ];
    };

    dashboards.dynas-monitoring = {
      title = "Dynas monitoring";
      icon = "mdi:monitor-heart";
      views = import ./dashboard.nix {
        inherit
          lib
          sensors
          entity
          serverPower
          ;
        zenoHealth = "sensor.${slug zenoHealthName}";
      };
    };
  };

  # Prometheus has no auth: only expose it to the HA container.
  networking.firewall.interfaces."ve-hass".allowedTCPPorts = [ prometheusPort ];
}
