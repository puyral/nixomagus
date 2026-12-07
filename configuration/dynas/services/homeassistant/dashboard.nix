# "Dynas monitoring" dashboard views, built from the sensor definitions so
# that entity ids and names cannot drift apart.
{
  lib,
  sensors,
  entity,
  zenoHealth,
  serverPower,
}:
let
  inherit (sensors) all;
  byName = lib.sort (a: b: lib.toLower all.${a}.name < lib.toLower all.${b}.name);

  heading = text: {
    type = "heading";
    heading = text;
  };
  row = cards: {
    type = "horizontal-stack";
    inherit cards;
  };
  card = type: id: {
    inherit type;
    entity = entity id;
    inherit (all.${id}) name;
  };
  gauge = id: max: card "gauge" id // { inherit max; };
  tile = card "tile";
  entities = title: ids: {
    type = "entities";
    inherit title;
    show_header_toggle = false;
    entities = map entity ids;
  };
  # One plot per unit: entities with different units end up stacked in the
  # same card.
  graph = title: ids: {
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
    entities = map (id: {
      entity = entity id;
      inherit (all.${id}) name;
    }) ids;
  };
  logGraph = title: ids: {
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
    entities = map (id: {
      entity = entity id;
      inherit (all.${id}) name;
    }) ids;
    logarithmic_scale = true;
  };

  nics = lib.attrNames sensors.linkSpeeds;
in
[
  {
    path = "dynas";
    title = "Dynas";
    icon = "mdi:server";
    cards = [
      (heading "System")
      (row [
        (gauge "cpu_load" 100)
        (gauge "cpu_usage" 100)
        (gauge "ram_used" 100)
        (gauge "root_used" 100)
      ])
      (tile "ram_free")
      (graph "CPU & RAM" [
        "cpu_load"
        "cpu_usage"
        "ram_used"
      ])

      (heading "Power")
      {
        type = "gauge";
        entity = serverPower;
        name = "Server power";
        max = 250;
      }
      {
        type = "history-graph";
        title = "Server power";
        hours_to_show = 24;
        entities = [ serverPower ];
      }

      (heading "Storage")
      (row [
        (gauge "zeno_used" 100)
        (tile "zeno_free")
        (tile "root_free")
      ])
      {
        type = "tile";
        entity = zenoHealth;
        name = "Zeno health";
      }
      (graph "Free space" [
        "root_free"
        "zeno_free"
      ])
      (graph "Disk throughput" [
        "disk_read"
        "disk_write"
      ])

      (heading "Temperatures")
      (entities "System & NVMe" (lib.attrNames sensors.hwmonTemps))
      (graph "Drives (S.M.A.R.T.)" (byName (lib.attrNames sensors.driveTemps)))

      (heading "Network")
      (row (
        lib.concatMap (dev: [
          (gauge "${dev}_in" sensors.linkSpeeds.${dev})
          (gauge "${dev}_out" sensors.linkSpeeds.${dev})
        ]) nics
      ))
      (graph "Inbound" (map (dev: "${dev}_in") nics))
      (graph "Outbound" (map (dev: "${dev}_out") nics))

      (heading "ZFS ARC")
      (row [
        (gauge "arc_hit_ratio" 100)
        (gauge "l2arc_hit_ratio" 100)
        (tile "arc_size")
        (tile "l2arc_used")
      ])
      (graph "ARC size" [
        "arc_size"
        "l2arc_used"
      ])
      (logGraph "ARC miss ratio" [
        "arc_miss_ratio"
        "l2arc_miss_ratio"
      ])
      (logGraph "ARC hit rate" [
        "arc_ram_hits"
        "arc_l2_hits"
      ])

      (heading "GPU (Arc B580)")
      (gauge "gpu_frequency" 2800)
    ];
  }
]
