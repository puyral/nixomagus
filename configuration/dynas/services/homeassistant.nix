# dynas Home Assistant: the container itself (modules/nixos/homeassistant).
#
# The "Dynas monitoring" dashboard is fed by the prometheus_sensor custom
# integration (nixpkgs: home-assistant-custom-components.prometheus_sensor):
# HA queries dynas' Prometheus directly, no MQTT bridge. The per-metric
# PromQL expressions live in homeassistant-prometheus-sensors.yaml.
{
  extra.homeassistant = {
    enable = true;
    prometheusSensorYaml = ./homeassistant-prometheus-sensors.yaml;
  };
}
