{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.extra.esphome;
  # mqtt_port = (builtins.head config.services.mosquitto.listeners).port;
  # mqtt = "mqtt://localhost:${builtins.toString mqtt_port}";

in
{
  options.extra.esphome = with lib; {
    enable = mkEnableOption "esphome";
    address = mkOption {
      type = types.str;
    };
    subdomain = mkOption {
      type = types.str;
      default = "esphome";
    };
  };

  config = lib.mkIf cfg.enable {
    services.esphome = {
      enable = true;
      address = cfg.address;
      openFirewall = true;
      trustedDomains = [ "${cfg.subdomain}.${config.networking.nginx.baseDomain}" ];
      allowedDevices = [
        "char-ttyS"
        "char-ttyUSB"
        "char-ttyACM"
      ];
    };

    networking.nginx.instances.${cfg.subdomain} = {
      enable = true;
      port = config.services.esphome.port;
      address = cfg.address;
      buffering.hosting = false;
      extraConfig = ''
        proxy_read_timeout 3600s;
      '';
    };

    # see https://github.com/NixOS/nixpkgs/issues/339557#issuecomment-3361954390
    systemd.services.esphome = {
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      # NixOS's ninja calls posix_spawnp("sh", ...), and nixpkgs' esphome module
      # omits bash/sh and common build tools (e.g., patch for micro-opus staging)
      # from the service PATH, breaking native ESP-IDF builds.
      path = [
        pkgs.bash
        pkgs.gawk
        pkgs.which
        pkgs.gnupatch
        pkgs.diffutils
        pkgs.gnutar
        pkgs.gzip
      ];
      serviceConfig = {
        ProtectSystem = lib.mkForce "off";
        DynamicUser = lib.mkForce "false";
        User = "esphome";
        Group = "esphome";
        RestartSec = "5s";
      };
    };
    users.users.esphome = {
      isSystemUser = true;
      home = "/var/lib/esphome";
      group = "esphome";
    };
    users.groups.esphome = { };
  };
}
