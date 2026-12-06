{ lib, config, ... }: {

  options.extra.homeassistant = with lib; {
    enable = mkEnableOption "homeassistant";
    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/homeassistant";
    };
    # prometheus_sensor platform queries (YAML list). When set, the file is
    # copied into the config dir and !include'd into configuration.yaml by
    # home-assistant-prepare.service (see default.nix).
    prometheusSensorYaml = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = "prometheus_sensor platform YAML (mweinelt/ha-prometheus-sensor)";
    };
  };
}
