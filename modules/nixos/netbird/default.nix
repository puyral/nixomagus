{
  config,
  lib,
  ...
}:
let
  cfg = config.extra.netbird;
in
{
  options.extra.netbird = with lib; {
    enable = mkEnableOption "netbird client";
    managementHost = mkOption {
      type = types.str;
      default = "netbird.puyral.fr";
      description = "Host name of the netbird server.";
    };
    acceptDns = mkOption {
      type = types.bool;
      default = false;
      description = "Whether to accept DNS configuration from the netbird server.";
    };
    trustVPN = mkOption {
      type = types.bool;
      default = true;
    };
  };

  config = lib.mkIf cfg.enable {
    services.netbird = {
      enable = true;
      useRoutingFeatures = "client";
      clients.default = {
        # for the cli, which would otherwise ask for netbird's cloud
        environment.NB_MANAGEMENT_URL = "https://${cfg.managementHost}:443";
        config = {
          # go's `url.URL`
          ManagementURL = {
            Scheme = "https";
            Host = "${cfg.managementHost}:443";
          };
          DisableDNS = !cfg.acceptDns;
          # defaults to true when the config file already exists, which is always
          # the case here
          ServerSSHAllowed = false;
        };
      };
    };
    networking.firewall.trustedInterfaces = lib.mkIf cfg.trustVPN [
      config.services.netbird.clients.default.interface
    ];
  };
}
