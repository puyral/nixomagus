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
  chvt = lib.getExe' pkgs.kbd "chvt";
  fgconsole = lib.getExe' pkgs.kbd "fgconsole";
  systemctl = "${config.systemd.package}/bin/systemctl";
  prevVtFile = "/run/remote-studio/prev-vt";

  # Remember which VT was in front (GDM's greeter, or a locked local session)
  # so the session can hand the seat back to it.
  startPre = pkgs.writeShellScript "remote-studio-start-pre" ''
    ${fgconsole} > ${prevVtFile} || echo 1 > ${prevVtFile}
  '';

  # Runs when the session ends (mango exit keybind or `remote-studio stop`).
  # A moonlight disconnect does NOT stop the session — leaving is explicit.
  stopPost = pkgs.writeShellScript "remote-studio-stop" ''
    prev=$(cat ${prevVtFile} 2>/dev/null || echo 1)
    [ "$prev" = "${vt}" ] && prev=1
    ${chvt} "$prev"
    # sunshine is a user service; the user manager may outlive this session
    # (e.g. a locked local GNOME session of the same user)
    ${systemctl} --user --machine=${cfg.user}@ stop sunshine.service || true
  '';

  # `remote-studio` — entry point, run over SSH (see client/ for the mac side).
  # Starting/stopping the unit is allowed for ${cfg.user} by a polkit rule;
  # anyone else gets polkit's password prompt.
  remote-studio = pkgs.writeShellScriptBin "remote-studio" ''
    set -eu

    cmd="''${1:-start}"

    case "$cmd" in
      start) systemctl start remote-studio.service ;;
      stop)
        systemctl stop remote-studio.service
        echo "remote studio session stopped; the seat is back to the previous VT"
        exit 0
        ;;
      status)
        systemctl status remote-studio.service --no-pager
        exit 0
        ;;
      *)
        echo "usage: remote-studio [start|stop|status]" >&2
        exit 1
        ;;
    esac

    # Wait for sunshine (a user service started by the remote session's
    # autostart) to come up before telling the user to connect.
    if [ "''${USER:-}" = "${cfg.user}" ]; then
      i=0
      while [ $i -lt 60 ]; do
        if systemctl --user is-active --quiet sunshine.service; then
          echo "remote studio is up — connect with Moonlight"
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

  # Sunshine prep-cmd: size the streamed output like the moonlight client.
  # SUNSHINE_CLIENT_* are set by sunshine for prep commands. Non-fatal: a
  # failing prep-cmd would abort the stream.
  matchClient = pkgs.writeShellScript "remote-studio-match-client" ''
    ${lib.getExe pkgs.wlr-randr} --output HEADLESS-1 \
      --custom-mode "''${SUNSHINE_CLIENT_WIDTH}x''${SUNSHINE_CLIENT_HEIGHT}@''${SUNSHINE_CLIENT_FPS}Hz" \
      || echo "remote-studio: could not resize HEADLESS-1, keeping its mode" >&2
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
        # fail loudly rather than silently falling back to software encoding
        encoder = "vaapi";
        csrf_allowed_origins = lib.concatMapStringsSep "," (h: "https://${h}:47990") cfg.webUiHosts;
      };
      applications.apps = [
        {
          name = "Desktop";
          prep-cmd = [
            {
              do = "${matchClient}";
              undo = "";
            }
          ];
          auto-detach = "true";
        }
      ];
    };

    # Let ${cfg.user} start/stop the session without a password (over SSH:
    # the SSH key is the gate). The session has no lock screen and also takes
    # the physical keyboard/mouse while it is in front.
    security.polkit.extraConfig = lib.mkIf cfg.passwordless ''
      polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") == "remote-studio.service" &&
            ["start", "stop", "restart"].indexOf(action.lookup("verb")) >= 0 &&
            subject.user == "${cfg.user}")
          return polkit.Result.YES;
      });
    '';

    systemd.services.remote-studio = {
      description = "Remote studio: streamed mango session (sunshine/moonlight)";
      documentation = [ "file://${toString ./.}/README.md" ];
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
        "systemd-user-sessions.service"
      ];
      # GDM is left running: like fast user switching, the session takes the
      # seat by becoming the active VT (DRM master + input devices go to the
      # active session, which is what makes sunshine's uinput input work), and
      # hands it back by switching to the previous VT when it ends.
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
        RuntimeDirectory = "remote-studio";
        ExecStartPre = "+${startPre}";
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
