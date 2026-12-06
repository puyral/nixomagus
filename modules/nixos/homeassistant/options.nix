{
  lib,
  config,
  pkgs,
  ...
}:
{

  options.extra.homeassistant = with lib; {
    enable = mkEnableOption "homeassistant";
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
        scripts, scenes) stays imperative.
      '';
    };
  };
}
