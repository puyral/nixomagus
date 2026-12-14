# "Dynas monitoring" dashboard views, built from the sensor definitions so
# that entity ids and names cannot drift apart: every card is built from a
# sensor reference (name + entity id, see default.nix) using the card
# builders of modules/nixos/homeassistant/lib.nix.
{
  lib,
  ha,
  sensors,
  serverPower,
  zenoHealth,
}:
let
  inherit (ha)
    heading
    row
    gauge
    tile
    entities
    graph
    logGraph
    historyGraph
    view
    ;
  inherit (sensors) all;
  byName = lib.sort (a: b: lib.toLower a.name < lib.toLower b.name);

  nics = lib.attrNames sensors.linkSpeeds;
in
[
  (view {
    path = "dynas";
    title = "Dynas";
    icon = "mdi:server";
    cards = [
      (heading "System")
      (row [
        (gauge all.cpu_load 100)
        (gauge all.cpu_usage 100)
        (gauge all.ram_used 100)
        (gauge all.root_used 100)
      ])
      (tile all.ram_free)
      (graph "CPU & RAM" [
        all.cpu_load
        all.cpu_usage
        all.ram_used
      ])

      (heading "Power")
      (gauge serverPower 250)
      (historyGraph "Server power" [ serverPower ])

      (heading "Storage")
      (row [
        (gauge all.zeno_used 100)
        (tile all.zeno_free)
        (tile all.root_free)
      ])
      (tile zenoHealth)
      (graph "Free space" [
        all.root_free
        all.zeno_free
      ])
      (graph "Disk throughput" [
        all.disk_read
        all.disk_write
      ])

      (heading "Temperatures")
      (entities "System & NVMe" (map (id: all.${id}) (lib.attrNames sensors.hwmonTemps)))
      (graph "Drives (S.M.A.R.T.)" (byName (map (id: all.${id}) (lib.attrNames sensors.driveTemps))))

      (heading "Network")
      (row (
        lib.concatMap (dev: [
          (gauge all."${dev}_in" sensors.linkSpeeds.${dev})
          (gauge all."${dev}_out" sensors.linkSpeeds.${dev})
        ]) nics
      ))
      (graph "Inbound" (map (dev: all."${dev}_in") nics))
      (graph "Outbound" (map (dev: all."${dev}_out") nics))

      (heading "ZFS ARC")
      (row [
        (gauge all.arc_hit_ratio 100)
        (gauge all.l2arc_hit_ratio 100)
        (tile all.arc_size)
        (tile all.l2arc_used)
      ])
      (graph "ARC size" [
        all.arc_size
        all.l2arc_used
      ])
      (logGraph "ARC miss ratio" [
        all.arc_miss_ratio
        all.l2arc_miss_ratio
      ])
      (logGraph "ARC miss rate" [
        all.arc_misses
        all.arc_l2_misses
      ])

      (heading "GPU (Arc B580)")
      (gauge all.gpu_frequency 2800)
    ];
  })
]
