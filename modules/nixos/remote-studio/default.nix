{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.extra.remoteStudio;
  userCfg = config.users.users.${cfg.user};
  mango = lib.getExe config.programs.mango.package;
  remoteConfig = "${userCfg.home}/.config/mango/remote-config.conf";
  vt = toString cfg.vt;
  displayManager = "display-manager.service";
  chvt = lib.getExe' pkgs.kbd "chvt";

  # Handed back to the greeter when the session ends (mango exit keybind or
  # `systemctl stop remote-studio`). A moonlight disconnect does NOT stop the
  # session — leaving is explicit.
  stopPost = pkgs.writeShellScript "remote-studio-stop" ''
    ${chvt} 1
    # don't fight shutdown/reboot jobs
    if [ ! -d /run/systemd/shutdown ]; then
      exec ${config.systemd.package}/bin/systemctl --no-block start ${displayManager}
    fi
  '';

  # `remote-studio` — client-side entry point (run over SSH).
  # sudo's password prompt *is* the PAM gate: nobody starts a session on the
  # seat without re-authenticating, even if SSH access was key-based.
  remote-studio = pkgs.writeShellScriptBin "remote-studio" ''
    set -eu

    cmd="''${1:-start}"

    sctl() {
      if [ "$(id -u)" -eq 0 ]; then
        systemctl "$@"
      else
        sudo systemctl "$@"
      fi
    }

    case "$cmd" in
      start) sctl start remote-studio.service ;;
      stop) sctl stop remote-studio.service ;;
      status)
        systemctl status remote-studio.service --no-pager
        exit 0
        ;;
      *)
        echo "usage: remote-studio [start|stop|status]" >&2
        exit 1
        ;;
    esac

    if [ "$cmd" = "stop" ]; then
      echo "remote studio session stopping; the greeter will come back on tty1"
      exit 0
    fi

    # Wait for sunshine (a user service started by the remote session's
    # autostart) to come up before telling the user to connect.
    if [ "''${USER:-}" = "${cfg.user}" ]; then
      i=0
      while [ $i -lt 60 ]; do
        if systemctl --user is-active --quiet sunshine.service; then
          echo "remote studio is up — connect with Moonlight"
          echo "(one-time pairing via sunshine's web UI on https://<this host>:47990)"
          exit 0
        fi
        i=$((i + 1))
        sleep 1
      done
      echo "sunshine did not come up within 60s" >&2
      echo "hint: journalctl -u remote-studio -e ; journalctl --user -u sunshine -e" >&2
      exit 1
    fi
  '';

in
{
  imports = [ ./options.nix ];

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.programs.mango.enable;
        message = "remote-studio: programs.mango must be enabled — the streamed session is mango.";
      }
      {
        assertion = config.services.displayManager.gdm.enable;
        message = "remote-studio: expects GDM (the conflict/restart logic targets display-manager.service).";
      }
      {
        assertion = config.services.pipewire.enable;
        message = "remote-studio: services.pipewire must be enabled for audio streaming.";
      }
    ];

    users.users.${cfg.user}.extraGroups = [
      "video"
      "render"
      "input"
    ];

    # Sunshine host. Started on demand by the remote session's autostart
    # (~/.config/mango/remote-session.sh), NOT with graphical-session.target,
    # or it would spawn inside local GNOME sessions too.
    services.sunshine = {
      enable = true;
      autoStart = false;
      openFirewall = true;
      settings = {
        # wlr-screencopy capture: the streamed desktop is the HEADLESS-1
        # output, which has no DRM connector, so KMS capture cannot see it.
        capture = "wlr";
        output_name = "HEADLESS-1";
      };
    };

    systemd.services.remote-studio = {
      description = "Remote studio: streamed mango session (sunshine/moonlight)";
      documentation = [ "file://${toString ./.}/README.md" ];
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
        "systemd-user-sessions.service"
      ];
      # seat0 can only host one graphical session. Stopping the display
      # manager frees the seat; our mango session then takes it over as a
      # proper logind session (DRM master + input devices), which is what
      # makes sunshine's uinput injection work — the core of the old
      # moonshine-in-GDM input breakage.
      conflicts = [ displayManager ];
      wantedBy = [ ];

      environment = {
        XDG_SESSION_TYPE = "wayland";
        XDG_CURRENT_DESKTOP = "mango";
        # PATH for mango's exec-once children (waybar, remote-session.sh,
        # autostart.sh's systemctl/dbus-update-activation-environment, ...)
        PATH = "/etc/profiles/per-user/${cfg.user}/bin:/run/current-system/sw/bin:${
          lib.makeBinPath [
            config.programs.mango.package
            pkgs.dbus
          ]
        }";
      };

      # systemd-lib derives environment.PATH from `path`; we set PATH ourselves
      # above, so drop the default to avoid a conflicting definition
      path = lib.mkForce [ ];

      serviceConfig = {
        # A system service with User= + PAMName=login + TTYPath=<free VT>
        # creates a real logind session on seat0 — the same thing GDM does,
        # minus the greeter.
        User = cfg.user;
        Group = userCfg.group;
        PAMName = "login";
        TTYPath = "/dev/tty${vt}";
        UtmpIdentifier = "tty${vt}";
        TTYReset = "yes";
        TTYVTDisallocate = "yes";
        StandardInput = "tty";
        StandardOutput = "journal";
        StandardError = "journal";
        WorkingDirectory = userCfg.home;
        ExecStart = "${mango} -c ${remoteConfig}";
        # logind grants DRM master and input devices only to the *active*
        # session, so switch to our VT as soon as the unit is up.
        ExecStartPost = [ "+${chvt} ${vt}" ];
        # single string: nixpkgs' service-runner can only coerce ExecStopPost
        # as a string, not a list
        ExecStopPost = "+${stopPost}";
      };
    };

    environment.systemPackages = [ remote-studio ];
  };
}
