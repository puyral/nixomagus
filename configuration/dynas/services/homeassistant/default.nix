# dynas Home Assistant: the container itself (modules/nixos/homeassistant),
# the dynas monitoring sensors (sensors.nix) and their dashboard
# (dashboard.nix).
{
  config,
  lib,
  rootDir,
  ...
}:
let
  prometheusPort = config.services.prometheus.port;

  # shared sensor/dashboard helpers (see modules/nixos/homeassistant/lib.nix)
  ha = import (rootDir + "/modules/nixos/homeassistant/lib.nix") { inherit lib; };

  # monitoring data: sensor families, link speeds and pool states
  sensors0 = import ./sensors.nix { inherit config lib ha; };

  # HA entity naming: "Dynas <name>" (the entity_id derives from the name;
  # a sensor may pin a legacy entity, see sensors.nix)
  name = id: "Dynas ${sensors0.all.${id}.name}";

  # sensors annotated with their entity id, so the dashboard (and anything
  # else) can reference them as plain data
  sensors = sensors0 // {
    all = lib.mapAttrs (id: s: s // { entity = s.entity or (ha.entityOf (name id)); }) sensors0.all;
  };

  # zigbee2mqtt plug the server is powered through
  serverPower = ha.ref "sensor.server_power" "Server power";
  # Zeno pool state, mapped from the health code sensor (see templateSensors)
  zenoHealthName = "Dynas Zeno health";
  zenoHealth = ha.ref (ha.entityOf zenoHealthName) "Zeno health";
in
{
  extra.homeassistant = {
    enable = true;

    prometheus = {
      url = "http://${config.containers.hass.hostAddress}:${toString prometheusPort}";
      scanInterval = 30;
    };

    # one query per sensor: the families fill in the query metadata, the
    # "Dynas " prefix namespaces the entities
    prometheusSensors = lib.mapAttrs (
      id: s:
      (removeAttrs s [ "entity" ])
      // {
        name = name id;
        unique_id = "dynas_${id}";
      }
    ) sensors.all;

    templateSensors.zeno_health = {
      name = zenoHealthName;
      unique_id = "dynas_zeno_health";
      state = "{{ [${
        lib.concatMapStringsSep ", " (s: "'${s}'") sensors.poolStates
      }][states('${sensors.all.zeno_health_code.entity}') | int] }}";
      availability = "{{ states('${sensors.all.zeno_health_code.entity}') | is_number }}";
      icon = "{{ 'mdi:database-check' if this.state == 'ONLINE' else 'mdi:database-alert' }}";
    };

    dashboards.dynas-monitoring = {
      title = "Dynas monitoring";
      icon = "mdi:monitor-heart";
      views = import ./dashboard.nix {
        inherit
          lib
          ha
          sensors
          serverPower
          zenoHealth
          ;
      };
    };

    # Thread (OTBR) and Matter run on the host, not in a container: they need
    # direct L2/IPv6 multicast on enp10s0, and HA's existing config entries
    # already point at this machine (192.168.0.2:8081 and ws://192.168.0.2:5580/ws).
    thread = {
      enable = true;
      # the guide says disable HW flow control for the C6
      radio = {
        device = "/dev/serial/by-id/usb-Espressif_USB_JTAG_serial_debug_unit_58:E6:C5:12:FA:E8-if00";
        flowControl = false;
      };
      backboneInterface = "enp10s0";
    };
    matter = {
      enable = true;
      primaryInterface = "enp10s0";
    };
  };

  # Prometheus has no auth: only expose it to the HA container.
  networking.firewall.interfaces."ve-hass".allowedTCPPorts = [ prometheusPort ];
}
