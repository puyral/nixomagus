{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.extra.tailscale;
in
{
  options.extra.tailscale = with lib; {
    enable = mkEnableOption "tailscale";
    acceptDns = mkOption {
      type = types.bool;
      default = false;
      description = "Whether to accept DNS configuration from the tailscale coordinator.";
    };
    trustVPN = mkOption {
      type = types.bool;
      default = true;
    };
    exitNode = {
      enable = mkEnableOption "exit node";
      interfaces = mkOption {
        type = with types; listOf str;
      };
    };
    prefix.v4 = mkOption {
      type = types.str;
      default = "100.64.0.0/10";
    };
    prefix.v6 = mkOption {
      type = types.str;
      default = "fd7a:115c:a1e0::/48";
    };
  };

  config = lib.mkIf cfg.enable (
    let
      tsinterface = config.services.tailscale.interfaceName;
    in
    {
      services.tailscale = {
        enable = true;
        openFirewall = true;
        useRoutingFeatures = if cfg.exitNode.enable then "server" else "client";
        extraUpFlags = [
          "--accept-dns=${lib.boolToString cfg.acceptDns}"
        ];
      };
      networking.firewall.trustedInterfaces = lib.mkIf cfg.trustVPN [ tsinterface ];

      # Not networkd-dispatcher: hosts using NetworkManager never run it.
      systemd.services = lib.mkIf cfg.exitNode.enable (
        lib.listToAttrs (
          map (
            interface:
            let
              device = "${utils.escapeSystemdPath "/sys/subsystem/net/devices/${interface}"}.device";
            in
            lib.nameValuePair "tailscale-udp-gro-${interface}" {
              description = "Tune UDP GRO forwarding on ${interface} for the tailscale exit node";
              wantedBy = [ "multi-user.target" ];
              bindsTo = [ device ];
              after = [ device ];
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${lib.getExe pkgs.ethtool} -K ${interface} rx-udp-gro-forwarding on rx-gro-list off";
              };
            }
          ) cfg.exitNode.interfaces
        )
      );
    }
  );
}
