{ lib, config, ... }:
{
  options.extra.netbird-server = with lib; {
    enable = mkEnableOption "self-hosted netbird server (management, signal, relay, STUN and dashboard)";
    extraDomain = mkOption {
      type = types.str;
      default = "netbird";
    };
    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/netbird";
    };
    port = mkOption {
      type = types.port;
      default = 8080;
      description = "http/grpc port of the server, inside the container";
    };
    stunPort = mkOption {
      type = types.port;
      # 3478 is taken by headscale's embedded DERP server
      default = 3479;
    };
    networkRange = mkOption {
      type = types.str;
      default = "10.98.0.0/16";
      description = ''
        Range the peers get their addresses from. Only applied when the
        instance is first created, change it in the dashboard afterwards.

        This must stay out of 100.64.0.0/10 (netbird's default) for as long as
        tailscale is around: tailscale's firewall rules drop everything coming
        from that range on any interface but its own.
      '';
    };
    ownerEmail = mkOption {
      type = types.str;
      default = "admin@${config.networking.nginx.baseDomain}";
      defaultText = literalExpression ''"admin@''${config.networking.nginx.baseDomain}"'';
      description = "login of the local (i.e., non-SSO) owner account";
    };
  };
}
