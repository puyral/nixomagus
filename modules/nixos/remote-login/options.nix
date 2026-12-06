{ lib, ... }:
{
  options.extra.remoteLogin = with lib; {
    enable = mkEnableOption "GNOME Remote Login: RDP into a headless GNOME session through GDM (see the module README)";

    port = mkOption {
      type = types.port;
      default = 3389;
      description = "TCP port the system RDP daemon listens on.";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Open `port` on all interfaces. Off by default: interfaces listed in
        `networking.firewall.trustedInterfaces` (e.g. tailscale0) can already
        reach it.
      '';
    };
  };
}
