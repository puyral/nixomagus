{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.extra.remoteLogin;
  # home of the gnome-remote-desktop system user (tmpfiles: 0700, owned by it)
  stateDir = "/var/lib/gnome-remote-desktop";
  tlsCert = "${stateDir}/tls.crt";
  tlsKey = "${stateDir}/tls.key";
in
{
  imports = [ ./options.nix ];

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.displayManager.gdm.enable;
        message = "remote-login: GNOME Remote Login is brokered by GDM, which must be enabled.";
      }
      {
        assertion = config.services.desktopManager.gnome.enable;
        message = "remote-login: the remote session is a headless GNOME session; GNOME must be enabled.";
      }
      {
        assertion = !(config.extra.remoteStudio.enable or false);
        message = "remote-login: remote-studio stops GDM, which would kill remote login sessions; enable only one.";
      }
    ];

    services.gnome.gnome-remote-desktop.enable = true;

    # Read-only system settings. `grdctl --system` writes go to
    # ${stateDir}/.local/share/gnome-remote-desktop/grd.conf, which overrides
    # this file — keep that one empty to stay declarative.
    environment.etc."gnome-remote-desktop/grd.conf".text = lib.generators.toINI { } {
      RDP = {
        enabled = true;
        port = cfg.port;
        tls-cert = tlsCert;
        tls-key = tlsKey;
      };
    };

    # The upstream unit ships `WantedBy=graphical.target`, which NixOS ignores.
    systemd.services.gnome-remote-desktop = {
      wantedBy = [ "graphical.target" ];
      restartTriggers = [ config.environment.etc."gnome-remote-desktop/grd.conf".source ];
      path = [ pkgs.openssl ];
      # Self-signed, generated once (as the gnome-remote-desktop user): the RDP
      # client asks to trust it on first connection.
      preStart = ''
        if [ ! -s ${tlsKey} ] || [ ! -s ${tlsCert} ]; then
          openssl req -x509 -newkey rsa:4096 -nodes -days 3650 \
            -subj "/CN=${config.networking.hostName}" \
            -keyout ${tlsKey} -out ${tlsCert}
        fi
      '';
    };

    # GDM >= 51 checks this action on CreateRemoteDisplay; the matching rule
    # ships with gnome-remote-desktop 51.1 (upstream 01d6d76). Backport it.
    security.polkit.extraConfig = lib.mkIf (lib.versionOlder pkgs.gnome-remote-desktop.version "51.1") ''
      polkit.addRule(function(action, subject) {
        if (action.id === "org.gnome.displaymanager.displayfactory.manage-user-displays" &&
            subject.user === "gnome-remote-desktop" &&
            subject.system_unit === "gnome-remote-desktop.service")
          return polkit.Result.YES;
      });
    '';

    # Runs inside the remote greeter and the remote user session and receives
    # the client from the system daemon. Upstream: `WantedBy=gnome-session.target`.
    systemd.user.services.gnome-remote-desktop-handover = {
      wantedBy = [ "gnome-session.target" ];
      # g-r-d has no switch for this: point libva at a driver that does not
      # exist, VA-API init fails and g-r-d falls back to software encoding.
      environment = lib.mkIf (!cfg.hardwareEncoding) { LIBVA_DRIVER_NAME = "disabled"; };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];
  };
}
