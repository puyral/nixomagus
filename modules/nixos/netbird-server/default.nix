{
  lib,
  config,
  ...
}:
let
  cfg = config.extra.netbird-server;
  authcfg = config.extra.authelia;
  name = "netbird";
  baseDomain = config.networking.nginx.baseDomain;
  domain = "${cfg.extraDomain}.${baseDomain}";
  isGateway = config.networking.hostName == config.vars.gatewayMachine;

  # relay websockets and grpc streams are long lived and mostly idle
  longLived = ''
    proxy_read_timeout 1d;
    proxy_send_timeout 1d;
  '';
in
{
  imports = [
    ./options.nix
  ];
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        # the grpc locations below talk directly to the container
        assertion = isGateway;
        message = "extra.netbird-server has to run on the gateway machine (${config.vars.gatewayMachine})";
      }
    ];

    systemd.tmpfiles.rules = [ "d ${cfg.dataDir} 0700 root root -" ];

    containers.${name} = {
      bindMounts = {
        "/var/lib/netbird" = {
          hostPath = cfg.dataDir;
          isReadOnly = false;
        };
        # Host ssh key, used by sops-nix inside the container to decrypt secrets
        "/etc/sops" = {
          hostPath = "/etc/ssh/ssh_host_ed25519_key";
          isReadOnly = true;
        };
      };
      autoStart = true;
      ephemeral = true;
      forwardPorts = [
        {
          containerPort = cfg.stunPort;
          hostPort = cfg.stunPort;
          protocol = "udp";
        }
      ];
      config =
        { ... }:
        {
          imports = [
            ./server.nix
            ./bootstrap.nix
            ./dashboard.nix
          ];
          options.vars = lib.mkOption { type = lib.types.attrs; };
          config.vars = {
            inherit
              cfg
              authcfg
              baseDomain
              domain
              ;
            oidc = authcfg.oidc.secrets;
            hostAddress = config.containers.${name}.hostAddress;
          };
        };
    };

    extra.containers.${name}.nginx =
      let
        mkInstance =
          attrs:
          {
            enable = true;
            providers = [ config.vars.gatewayMachine ];
            subdomain = cfg.extraDomain;
          }
          // attrs;
        mkServerInstance =
          suffix: path:
          mkInstance {
            name = "${name}-${suffix}";
            inherit path;
            port = cfg.port;
            extraConfig = longLived;
          };
      in
      [
        # dashboard
        (mkInstance { port = 80; })
        (mkServerInstance "api" "/api")
        (mkServerInstance "oauth2" "/oauth2")
        (mkServerInstance "relay" "/relay")
        (mkServerInstance "ws-proxy" "/ws-proxy/")
      ];

    # `networking.nginx` only knows about `proxy_pass`, which can't do grpc
    services.nginx.virtualHosts.${domain}.locations =
      lib.genAttrs
        [
          "/management.ManagementService/"
          "/signalexchange.SignalExchange/"
        ]
        (_: {
          extraConfig = ''
            grpc_pass grpc://${config.containers.${name}.localAddress}:${toString cfg.port};
            grpc_set_header X-Real-IP $remote_addr;
            grpc_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            grpc_read_timeout 1d;
            grpc_send_timeout 1d;
            grpc_socket_keepalive on;
            client_body_timeout 1d;
            client_max_body_size 0;
          '';
        })
      // {
        # Whoever calls this first owns the instance. ./bootstrap.nix does it from
        # inside the container.
        "= /api/setup".return = "403";
      };

    networking.firewall.allowedUDPPorts = [ cfg.stunPort ];
  };
}
