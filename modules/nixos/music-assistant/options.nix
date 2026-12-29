{ lib, config, ... }:
with lib;
{
  options.extra.music-assistant = {
    enable = mkEnableOption "Music Assistant";

    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/music-assistant";
      description = "Folder on the host to persist Music Assistant state (/var/lib/music-assistant).";
    };

    musicDir = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = "Optional local music folder to bind-mount into the container at /music.";
    };

    subdomain = mkOption {
      type = types.str;
      default = "music";
      description = "Subdomain to expose the Music Assistant web UI on.";
    };

    providers = mkOption {
      type = types.listOf types.str;
      default = [
        "ytmusic"
      ];
      description = "Music Assistant providers to enable.";
    };

    nginxProviders = mkOption {
      type = types.listOf types.str;
      default = [ "dynas" ];
      description = "Machines that should reverse-proxy this service.";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = true;
      description = "Whether to open the forwarded ports in the host firewall.";
    };

    ports = {
      stream = mkOption {
        type = types.port;
        default = 8097;
        description = "TCP port for Music Assistant's stream server.";
      };

      sendspin = mkOption {
        type = types.port;
        default = 8927;
        description = "TCP port for Music Assistant's Sendspin server.";
      };

      extraTcpForwards = mkOption {
        type = types.listOf (
          types.submodule {
            options = {
              hostPort = mkOption {
                type = types.port;
                description = "Port on the host.";
              };
              containerPort = mkOption {
                type = types.port;
                description = "Port inside the container.";
              };
            };
          }
        );
        default = [ ];
        example = [
          {
            hostPort = 4953;
            containerPort = 4953;
          }
        ];
        description = "Additional TCP ports to forward from the host into the container (e.g. for TCP audio input sources).";
      };
    };
  };
}
