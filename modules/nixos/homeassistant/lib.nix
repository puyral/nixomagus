# Home Assistant helpers shared by every machine enabling the homeassistant
# module: entity-id derivation, prometheus_sensor query fragments and
# Lovelace card builders, so that adding sensors and dashboards is mostly a
# matter of writing data (see configuration/dynas/services/homeassistant for
# a complete example).
#
# Import from a machine configuration:
#   ha = import (rootDir + "/modules/nixos/homeassistant/lib.nix") { inherit lib; };
{ lib, ... }:
rec {
  ## Entity ids #############################################################

  # HA derives the entity_id from the entity name on first sight: the name is
  # slugified, [a-z0-9] runs joined by "_" (good enough for ASCII names).
  slug =
    s:
    lib.concatStringsSep "_" (
      lib.filter (x: lib.isString x && x != "") (builtins.split "[^a-z0-9]+" (lib.toLower s))
    );
  entityOf = name: "sensor.${slug name}";

  # A reference for the card builders below: what to display (name) and where
  # to read it (entity). Anything carrying both fields works, e.g. the sensor
  # definitions of a machine once annotated with their entity id (see
  # configuration/dynas/services/homeassistant/default.nix).
  ref = entity: name: { inherit entity name; };
  refOf = name: ref (entityOf name) name;

  ## prometheus_sensor queries ##############################################

  # Query fragments (see extra.homeassistant.prometheusSensors) filling in
  # the metadata shared by most queries; combine with { name, expr }:
  #   cpu_load = prom.percent ''100 * node_load1'' // { name = "CPU load"; }
  prom =
    let
      gauge = unit: expr: {
        inherit expr;
        unit_of_measurement = unit;
        state_class = "measurement";
      };
    in
    rec {
      inherit gauge;
      percent = gauge "%";
      temperature = expr: gauge "°C" expr // { device_class = "temperature"; };
      # bytes/s -> Mbit/s
      dataRate = expr: gauge "Mbit/s" "${expr} * 8 / 1000000" // { device_class = "data_rate"; };
    };

  ## Lovelace ################################################################

  # Cards are built from references; only entity and name are ever embedded.
  heading = text: {
    type = "heading";
    heading = text;
  };
  row = cards: {
    type = "horizontal-stack";
    inherit cards;
  };
  gauge = r: max: {
    type = "gauge";
    inherit (r) entity name;
    inherit max;
  };
  tile = r: {
    type = "tile";
    inherit (r) entity name;
  };
  entities = title: rs: {
    type = "entities";
    inherit title;
    show_header_toggle = false;
    entities = map (r: r.entity) rs;
  };
  # One statistics graph per unit: entities with different units end up
  # stacked in the same card.
  graph = title: rs: {
    type = "statistics-graph";
    inherit title;
    days_to_show = 1;
    period = "5minute";
    stat_types = [
      "mean"
      "min"
      "max"
    ];
    chart_type = "line"; # "line" or "bar"
    entities = map (r: ref r.entity r.name) rs;
  };
  logGraph = title: rs: graph title rs // { logarithmic_scale = true; };
  historyGraph = title: rs: {
    type = "history-graph";
    inherit title;
    hours_to_show = 24;
    entities = map (r: r.entity) rs;
  };
  view =
    {
      path,
      title,
      icon ? null,
      cards,
    }:
    { inherit path title cards; } // lib.optionalAttrs (icon != null) { inherit icon; };
}
