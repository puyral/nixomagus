{ config, lib, ... }:
let
  cfg = config.extra.authelia;
  name = "authelia";
  url = "${cfg.extraDomain}.${domain}";
  domain = config.networking.nginx.baseDomain;
  instanceName = "main";
  port = 9091;
  address = config.containers.${name}.localAddress;

  hscfg = config.extra.headscale;
  nbcfg = config.extra.netbird-server;
  attrs = {
    inherit
      name
      url
      domain
      instanceName
      port
      address
      cfg
      hscfg
      nbcfg
      ;
  };
in
{
  options.extra.authelia = with lib; {
    enable = mkEnableOption "authelia";
    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/${name}";
    };
    extraDomain = mkOption {
      type = types.str;
      default = name;
    };
    oidc.secrets = mkOption {
      type = types.attrs;
      default = { };
    };
  };

  config = lib.mkIf cfg.enable {
    extra.authelia.oidc.secrets = lib.mkIf (hscfg.enable || nbcfg.enable) (import ./oidc-clients.nix);

    containers.${name} = {
      autoStart = true;
      ephemeral = true;
      bindMounts = {
        "/var/lib/authelia-${instanceName}" = {
          hostPath = "${cfg.dataDir}/${name}/${instanceName}";
          isReadOnly = false;
        };
        # Host ssh key, used by sops-nix inside the container to decrypt secrets
        "/etc/sops" = {
          hostPath = "/etc/ssh/ssh_host_ed25519_key";
          isReadOnly = true;
        };
      };

      config =
        { config, ... }:
        {

          imports = [
            ./authelia.nix
          ];

          options.vars = lib.mkOption {
            type = lib.types.attrs;
          };

          config.vars = attrs;
          config.services.redis.servers."authelia-${instanceName}" = {
            enable = true;
            user = config.services.authelia.instances.${instanceName}.user;
            port = 0;
            unixSocket = "/run/redis-authelia-${instanceName}/redis.sock";
            unixSocketPerm = 600;
          };
        };
    };
    extra.containers.${name} = {
      nginx = [
        {
          inherit port;
          enable = true;
          providers = [ config.vars.gatewayMachine ];
        }
      ];
    };
    # services.traefik = {
    #   dynamicConfigOptions = {
    #     http = {
    #       middlewares = {
    #         authentik = {
    #           forwardAuth = {
    #             tls.insecureSkipVerify = true;
    #             address = "http://${address}:${builtins.toString port}/api/authz/forward-auth";
    #             trustForwardHeader = true;
    #             authResponseHeaders = [
    #               "Remote-User"
    #               "Remote-Groups"
    #               "Remote-Email"
    #               "Remote-Name"
    #             ];
    #           };
    #         };
    #       };
    #     };
    #   };
    # };

  };
}
