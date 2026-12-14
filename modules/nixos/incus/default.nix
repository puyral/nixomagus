{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.extra.incus;
  trustedPorts = [
    53
    67
    22
  ]
  ++ cfg.extraPorts;

in
{
  options.extra.incus = with lib; {
    enable = mkEnableOption "incus";
    admins = mkOption {
      type = types.listOf types.str;
      default = [ "simon" ];
    };
    users = mkOption {
      type = types.listOf types.str;
      default = [ ];
    };
    extraPorts = mkOption {
      type = types.listOf types.port;
      default = [ ];
    };
    proxy = {
      enable = mkEnableOption ''
        a tailnet-only nginx TCP (TLS passthrough) proxy in front of the Incus API,
        reachable as <hostname>.<subdomain>.<acme domain>
      '';
      subdomain = mkOption {
        type = types.str;
        default = "incus";
        description = "the proxy is reachable at <hostname>.<subdomain>.<acme domain>";
      };
      port = mkOption {
        type = types.port;
        default = 8443;
        description = "the public port; 8443 is the one the incus client defaults to";
      };
      backendPort = mkOption {
        type = types.port;
        default = 8444;
        description = "loopback port Incus itself listens on (core.https_address)";
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        virtualisation.incus = {
          enable = true;
          ui.enable = true;
          useACMEHost = config.extra.acme.domain;
          # socketActivation = true;
        };

        # Required for Incus LVM thin-pool storage backends (initrd too, so LVM auto-activation succeeds on boot)
        boot.initrd.kernelModules = [ "dm_thin_pool" ];
        boot.kernelModules = [ "dm_thin_pool" ];

        # https://wiki.nixos.org/wiki/Incus#Networking/Firewall
        networking.nftables.enable = true;
        networking.firewall.interfaces.incusbr0.allowedTCPPorts = trustedPorts;
        networking.firewall.interfaces.incusbr0.allowedUDPPorts = trustedPorts;

        users.groups.incus.members = [ "root" ] ++ cfg.users;
        users.groups.incus-admin.members = [ "root" ] ++ cfg.admins;

        # for auto IP discovery
        services.avahi = {
          enable = true;
          # Enable the NSS plugin for IPv4 mDNS resolution
          nssmdns4 = true;
        };

        systemd.services.incus = {
          # Starting AFTER these targets means systemd will stop Incus BEFORE them during shutdown.
          after = [
            "network.target"
            "network-online.target"
            "zfs.target"
            "zfs-mount.service"
          ];
          wants = [ "network-online.target" ];

          # This is the most bulletproof directive for storage hangs.
          # It strictly prohibits systemd from unmounting the underlying path until the service exits.
          # Adjust this path if your Incus storage pool is mounted elsewhere on your Zeno pool.
          unitConfig.RequiresMountsFor = "/var/lib/incus";
        };
      }

      (lib.mkIf cfg.proxy.enable {
        assertions = [
          {
            assertion = config.services.nginx.enable;
            message = "extra.incus.proxy needs nginx (networking.nginx.enable)";
          }
        ];

        # Incus authenticates clients by their TLS certificate (mTLS), so nginx must
        # not terminate TLS: it forwards the raw TCP stream and Incus itself serves
        # the ACME certificate (virtualisation.incus.useACMEHost) and checks the
        # client certificate against its trust store.
        virtualisation.incus.preseed.config."core.https_address" =
          "127.0.0.1:${toString cfg.proxy.backendPort}";

        # the wildcard of the base domain does not cover <host>.<subdomain>.<domain>
        extra.acme.extraDomains = [ "*.${cfg.proxy.subdomain}.${config.extra.acme.domain}" ];

        services.nginx.streamConfig = ''
          server {
            listen ${toString cfg.proxy.port};
            listen [::]:${toString cfg.proxy.port};

            allow ${config.extra.tailscale.prefix.v4};
            allow ${config.extra.tailscale.prefix.v6};
            deny all;

            proxy_pass 127.0.0.1:${toString cfg.proxy.backendPort};
            # events / exec / console websockets sit idle for long periods
            proxy_timeout 1d;
            proxy_socket_keepalive on;
          }
        '';

        networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = [
          cfg.proxy.port
        ];
      })
    ]
  );

}
