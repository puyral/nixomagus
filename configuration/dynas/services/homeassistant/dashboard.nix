# "Dynas monitoring" dashboard views, built from the sensor definitions so
# that entity ids and names cannot drift apart.
{
  lib,
  sensors,
  entity,
  zenoHealth,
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
  graph = id: card "sensor" id // { graph = "line"; };
  entities = title: group: {
    type = "entities";
    inherit title;
    show_header_toggle = false;
    entities = map entity (byName (lib.attrNames group));
  };
in
[
  {
    path = "dynas";
    title = "Dynas";
    icon = "mdi:server";
    cards = [
      (heading "System")
      (row [
        (gauge "cpu_load_1m" 12)
        (gauge "cpu_usage" 100)
        (gauge "ram_used" 100)
        (gauge "root_used" 100)
      ])
      (row [
        (tile "ram_free")
        (tile "root_free")
      ])

      (heading "Zeno")
      (row [
        (gauge "zeno_used" 100)
        (tile "zeno_free")
      ])
      {
        type = "tile";
        entity = zenoHealth;
        name = "Zeno health";
      }

      (heading "Temperatures")
      (entities "System & NVMe" sensors.hwmonTemps)
      (entities "Drives (S.M.A.R.T.)" sensors.driveTemps)

      (heading "Network")
      (row (
        lib.concatMap (dev: [
          (gauge "${dev}_in" sensors.linkSpeeds.${dev})
          (gauge "${dev}_out" sensors.linkSpeeds.${dev})
        ]) (lib.attrNames sensors.linkSpeeds)
      ))

      (heading "Disk")
      (row [
        (graph "disk_read")
        (graph "disk_write")
      ])

      (heading "ZFS ARC")
      (row [
        (gauge "arc_hit_ratio" 100)
        (tile "arc_size")
        (tile "l2arc_used")
      ])
      (row [
        (graph "arc_ram_hits")
        (graph "arc_l2_hits")
      ])

      (heading "GPU (Arc B580)")
      (row [
        (gauge "gpu_power" 200)
        (gauge "gpu_frequency" 2800)
      ])
    ];
  }
]
