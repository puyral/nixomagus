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
  };
}
