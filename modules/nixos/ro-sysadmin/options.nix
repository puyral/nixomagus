{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.extra.ro-sysadmin = with lib; {
    enable = mkEnableOption "a read-only sysadmin account";

    user = mkOption {
      type = types.str;
      default = "ro-sysadmin";
      description = "Username (and dedicated primary group) for the read-only sysadmin account.";
    };

    authorizedKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "SSH public keys authorized to log into the read-only sysadmin account.";
    };

    shell = mkOption {
      type = types.package;
      default = pkgs.bashInteractive;
      defaultText = literalExpression "pkgs.bashInteractive";
      description = "Login shell for the read-only sysadmin account.";
    };

    extraGroups = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        Additional groups to add the account to, on top of `systemd-journal` and `adm`.
        Avoid privileged groups such as `wheel`, `docker`, `incus-admin`, `disk`, or `users`.
      '';
    };

    extraPackages = mkOption {
      type = types.listOf types.package;
      default = [ ];
      description = "Extra packages installed exclusively in the read-only sysadmin user's profile.";
    };

    allowTcpForwarding = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Whether to allow SSH TCP forwarding for this account.
        Disabled by default so the account cannot tunnel to localhost-only admin services.
      '';
    };

    maxProcesses = mkOption {
      type = types.int;
      default = 256;
      description = "PAM hard `nproc` limit for the read-only sysadmin account.";
    };

    readableDirectories = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        Directories to grant non-recursive read/traverse POSIX ACL (`u:<user>:r-x`) via systemd-tmpfiles.
        For large directory trees, prefer applying `setfacl` manually so boot is not slowed down.
      '';
    };

    readableFiles = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        Files to grant read-only POSIX ACL (`u:<user>:r--`) via systemd-tmpfiles.
      '';
    };
    # # 1. If /home/simon is 0700, allow traverse-only (no listing of /home/simon itself):
    # setfacl -m u:ro-sysadmin:--x /home/simon

    # # 2. Grant recursive read-only (+ default ACL for new files) on specific data dirs:
    # setfacl -R -m u:ro-sysadmin:r-X -m d:u:ro-sysadmin:r-X /home/simon/Documents /mnt/Zeno/media

    sudoWrappers = {
      ss.enable = mkOption {
        type = types.bool;
        default = true;
        description = "Expose `ro-ss` to inspect listening/active sockets with owning processes.";
      };

      firewall.enable = mkOption {
        type = types.bool;
        default = true;
        description = "Expose `ro-firewall` to dump the active nftables/iptables ruleset.";
      };

      smartctl.enable = mkOption {
        type = types.bool;
        default = true;
        description = "Expose `ro-smartctl` to read SMART health without waking standby drives.";
      };

      docker.enable = mkOption {
        type = types.bool;
        default = config.virtualisation.docker.enable;
        defaultText = literalExpression "config.virtualisation.docker.enable";
        description = "Expose `ro-docker` for read-only Docker inspection (excludes `inspect`/env secrets).";
      };

      incus.enable = mkOption {
        type = types.bool;
        default = config.virtualisation.incus.enable;
        defaultText = literalExpression "config.virtualisation.incus.enable";
        description = "Expose `ro-incus` for read-only Incus listing and instance info.";
      };
    };
  };
}
