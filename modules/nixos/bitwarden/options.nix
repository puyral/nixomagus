{ lib, config, ... }:
with lib;
let
  dataDir = config.extra.bitwarden.dataDir;
in
{
  options.extra.bitwarden = {
    enable = mkEnableOption "bitwarden";
    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/bitwarden";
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
            The connection uses trust-on-first-use (StrictHostKeyChecking=accept-new);
            pin the target's host key with `programs.ssh.knownHosts` if you want
            strict checking.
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
}
