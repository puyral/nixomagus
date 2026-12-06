{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.extra.bitwarden;
  name = "bitwarden";
  port = 8222;
  dataDir = cfg.dataDir;
  StateDirectory =
    if lib.versionOlder config.system.stateVersion "24.11" then "bitwarden_rs" else "vaultwarden";
  innerDataDir = "/var/lib/${StateDirectory}";

  secretEnv = config.sops.secrets.bitwarden_env.path;

  pushCfg = cfg.backup.push;
  receiveCfg = cfg.backup.receive;

  # Forced command for the receiving side: only ever allows an rsync server
  # invocation (i.e. someone pushing files at us), nothing else. The unquoted
  # expansion is deliberate word-splitting of the command; the value itself is
  # never re-evaluated, and globbing can only pick up filenames of the (empty)
  # home directory of the restricted receiver user.
  receiveWrapper = pkgs.writeShellScript "vaultwarden-backup-rsync-only" ''
    case "''${SSH_ORIGINAL_COMMAND-}" in
      rsync\ --server*)
        exec ''${SSH_ORIGINAL_COMMAND}
        ;;
      *)
        echo "vaultwarden backup receiver: only rsync is allowed" >&2
        exit 1
        ;;
    esac
  '';
in
{
  options.extra.bitwarden = with lib; {
    enable = mkEnableOption name;
    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/${name}";
    };
    backupDir = mkOption {
      type = types.path;
      default = "${dataDir}/backups";
    };

    backup = {
      frequency = mkOption {
        type = types.str;
        default = "23:00";
        description = ''
          OnCalendar expression for the local vaultwarden backup timer
          (see systemd.time(7)). The local backup is a consistent,
          mirror-style copy of the live data, refreshed at this schedule.
        '';
      };

      push = {
        enable = mkEnableOption "pushing vaultwarden backups to a remote host over ssh";

        host = mkOption {
          type = types.str;
          description = ''
            ssh target to push backups to, e.g. "vaultwarden-backup@100.64.0.15".
            The host key of the target must be pinned via
            `programs.ssh.knownHosts` (pushing uses strict host key checking).
          '';
        };

        destination = mkOption {
          type = types.path;
          default = "/mnt/Zeno/containers/bitwarden/backups";
          description = "directory on the remote host the backups get mirrored into";
        };

        startAt = mkOption {
          type = types.str;
          default = "*-*-* *:30:00";
          description = "OnCalendar expression for the push timer; the default runs it half an hour after the default local backup schedule so the freshest mirror gets shipped right away";
        };
      };

      receive = {
        enable = mkEnableOption "receiving vaultwarden backups over ssh (enable on the backup host)";

        user = mkOption {
          type = types.str;
          default = "vaultwarden-backup";
          description = "restricted system user that receives the pushed backups";
        };

        dir = mkOption {
          type = types.path;
          default = "/mnt/Zeno/containers/bitwarden/backups";
          description = "directory the pushed backups land in";
        };

        mountPoint = mkOption {
          type = types.path;
          default = "/mnt/Zeno";
          description = ''
            Mount point guarding the directory creation: the receiving
            directory is only created when this path is actually mounted
            (prevents backups from silently landing on the root filesystem
            when the pool is not imported).
          '';
        };

        # Keypair of `backup.sops-secret.yaml` (private half, ovh-fr only).
        authorizedKeys = mkOption {
          type = types.listOf types.str;
          default = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA9dwErXXe/KP/uMMn3XPuB+bKMc7Lotyyj++4T2Nnpc vaultwarden-backup-push (ovh-fr -> dynas)"
          ];
          description = "public keys allowed to push backups (restricted to rsync)";
        };
      };
    };
  };

  config = {
    sops.secrets = {
      bitwarden_env = lib.mkIf cfg.enable {
        sopsFile = ./secrets.sops-secret.env;
        format = "dotenv";
      };
      # Private half of the pair whose public half is `receive.authorizedKeys`.
      # Only defined when pushing is enabled, so hosts that merely run
      # vaultwarden (but don't push) don't need to decrypt this file.
      bitwarden-backup-ssh-key = lib.mkIf pushCfg.enable {
        sopsFile = ./backup.sops-secret.yaml;
        format = "yaml";
        key = "private";
      };
    };

    containers.${name} = lib.mkIf cfg.enable {
      bindMounts = {
        "${cfg.backupDir}" = {
          hostPath = "${cfg.backupDir}";
          isReadOnly = false;
        };

        "${innerDataDir}" = {
          hostPath = "${dataDir}/data";
          isReadOnly = false;
        };
        "${secretEnv}" = {
          hostPath = secretEnv;
          isReadOnly = true;
        };
      };
      autoStart = true;
      ephemeral = true;
      config =
        { config, ... }:
        {

          assertions = [
            {
              assertion = (config.systemd.services.vaultwarden.serviceConfig.StateDirectory == StateDirectory);
              message = "bitwarden StateDirectory do not match in and out of the container";
            }
          ];

          services.vaultwarden = {
            enable = true;
            domain = "bitwarden.puyral.fr";
            environmentFile = secretEnv;
            backupDir = cfg.backupDir;
            config = {
              ROCKET_ADDRESS = "0.0.0.0"; # default to localhost
              ROCKET_PORT = port;
            };
          };

          # Refresh the local mirror more often than the upstream default
          # (daily) when asked to: the push side ships whatever is in
          # backupDir, so a fresher local mirror means a smaller loss window.
          systemd.timers.backup-vaultwarden.timerConfig.OnCalendar = cfg.backup.frequency;
        };
    };
    extra.containers.${name} = lib.mkIf cfg.enable {
      nginx = [
        {
          inherit port;
          enable = true;
          providers = [ config.vars.gatewayMachine ];
          gzip-bomb.enable = true;
        }
      ];
    };

    systemd.services = {
      bitwarden-backup-push = lib.mkIf pushCfg.enable {
        description = "Push vaultwarden backups (${cfg.backupDir}) to ${pushCfg.host}:${pushCfg.destination}";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        # Never push an empty/leftover directory: only run once the local
        # backup mirror exists.
        unitConfig.ConditionPathIsDirectory = cfg.backupDir;
        serviceConfig = {
          Type = "oneshot";
          ExecStart = pkgs.writeShellScript "bitwarden-backup-push" ''
            exec ${lib.getExe' pkgs.rsync "rsync"} \
              --archive --no-owner --no-group --delete \
              --info=copy1,del1 \
              --rsh "${lib.getExe' pkgs.openssh "ssh"} -i ${config.sops.secrets.bitwarden-backup-ssh-key.path} -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/etc/ssh/ssh_known_hosts" \
              "${cfg.backupDir}/" "${pushCfg.host}:${pushCfg.destination}/"
          '';
        };
      };

      # Receiving side (runs on the backup host, e.g. dynas): create the
      # destination directory, but only when the pool is actually mounted.
      vaultwarden-backup-prepare = lib.mkIf receiveCfg.enable {
        description = "Prepare the vaultwarden backup directory ${receiveCfg.dir}";
        wantedBy = [ "multi-user.target" ];
        after = [
          "local-fs.target"
          "zfs-mount.service"
        ];
        # Only create the directory when the pool is actually mounted:
        # failing loudly beats silently backing up onto the root filesystem.
        unitConfig.ConditionPathIsMountPoint = receiveCfg.mountPoint;
        serviceConfig = {
          Type = "oneshot";
          ExecStart = pkgs.writeShellScript "vaultwarden-backup-prepare" ''
            ${lib.getExe' pkgs.coreutils "mkdir"} -p "${receiveCfg.dir}"
            ${lib.getExe' pkgs.coreutils "chown"} "${receiveCfg.user}:${receiveCfg.user}" "${receiveCfg.dir}"
            ${lib.getExe' pkgs.coreutils "chmod"} "0700" "${receiveCfg.dir}"
          '';
        };
      };
    };

    systemd.timers = lib.mkIf pushCfg.enable {
      bitwarden-backup-push = {
        description = "Push vaultwarden backups to ${pushCfg.host}";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = pushCfg.startAt;
          Persistent = true;
          RandomizedDelaySec = "10m";
        };
      };
    };

    # Receiving side (runs on the backup host, e.g. dynas).
    users.users.${receiveCfg.user} = lib.mkIf receiveCfg.enable {
      isSystemUser = true;
      group = receiveCfg.user;
      # Needed for the authorized_keys forced command to execute.
      shell = "/bin/sh";
      home = "/var/lib/${receiveCfg.user}";
      createHome = true;
      openssh.authorizedKeys.keys = map (
        key: "restrict,command=\"${receiveWrapper}\" ${key}"
      ) receiveCfg.authorizedKeys;
    };
    users.groups.${receiveCfg.user} = lib.mkIf receiveCfg.enable { };
  };
}
