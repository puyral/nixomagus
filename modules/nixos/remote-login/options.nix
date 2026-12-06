{ lib, ... }:
{
  options.extra.remoteLogin = with lib; {
    enable = mkEnableOption "GNOME Remote Login: RDP into a headless GNOME session through GDM (see the module README)";

    port = mkOption {
      type = types.port;
      default = 3389;
      description = "TCP port the system RDP daemon listens on.";
    };

    hardwareEncoding = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Let the session daemons encode H.264 with VA-API. Off by default:
        with the macOS Windows App, the connection drops right after the
        handover into the user session (rdpgfx error 1359, client 0x200d;
        gnome-remote-desktop#390). Without it, g-r-d falls back to software
        encoding (RemoteFX).
      '';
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
