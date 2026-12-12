{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.extra.ro-sysadmin;

  roTools = import ./wrappers.nix {
    inherit
      config
      lib
      pkgs
      cfg
      ;
  };

  basePackages = with pkgs; [
    acl
    curl
    dnsutils
    ethtool
    fd
    htop
    iproute2
    jq
    lm_sensors
    lsof
    mtr
    ncdu
    pciutils
    ripgrep
    sysstat
    tree
    usbutils
  ];
in
{
  imports = [ ./options.nix ];

  config = lib.mkIf cfg.enable {
    warnings = lib.optional (cfg.authorizedKeys == [ ]) (
      "extra.ro-sysadmin is enabled, but `extra.ro-sysadmin.authorizedKeys` is empty; "
      + "SSH login for `${cfg.user}` will not be possible until a public key is added."
    );

    # Dedicated primary group so the account is NOT placed in the shared `users` group.
    users.groups.${cfg.user} = { };

    users.users.${cfg.user} = {
      isNormalUser = true;
      description = "Read-only sysadmin";
      group = cfg.user;
      home = "/home/${cfg.user}";
      homeMode = "700";
      shell = cfg.shell;
      # `systemd-journal` grants full read-only journalctl access (including kernel logs);
      # `adm` grants read access to traditional /var/log files where applicable.
      extraGroups = [
        "systemd-journal"
        "adm"
      ]
      ++ cfg.extraGroups;
      openssh.authorizedKeys.keys = cfg.authorizedKeys;
      packages =
        basePackages
        ++ [ roTools.helpPkg ]
        ++ (map (w: w.userShim) roTools.wrappers)
        ++ cfg.extraPackages;
    };

    # Harden SSH specifically for this account. Placed at the end with `mkAfter`
    # so the `Match` block cannot swallow subsequent global sshd_config options.
    services.openssh.extraConfig = lib.mkAfter ''
      Match User ${cfg.user}
        PasswordAuthentication no
        KbdInteractiveAuthentication no
        AllowTcpForwarding ${if cfg.allowTcpForwarding then "yes" else "no"}
        AllowAgentForwarding no
        X11Forwarding no
        PermitTunnel no
    '';

    # Allow passwordless sudo ONLY for the immutable Nix-store read-only wrappers.
    security.sudo.extraRules = lib.mkIf (roTools.wrappers != [ ]) [
      {
        users = [ cfg.user ];
        runAs = "root:root";
        commands = map (w: {
          command = "${w.privScript}";
          options = [ "NOPASSWD" ];
        }) roTools.wrappers;
      }
    ];

    # Guard against accidental fork bombs or runaway processes.
    security.pam.loginLimits = [
      {
        domain = cfg.user;
        item = "nproc";
        type = "hard";
        value = toString cfg.maxProcesses;
      }
    ];

    # Optional declarative non-recursive read-only ACL grants.
    # Note: tmpfiles.d uses libacl's acl_from_text(), which accepts `r-x` / `r--` (not `r-X`).
    systemd.tmpfiles.rules =
      (map (dir: "a+ ${dir} - - - - u:${cfg.user}:r-x") cfg.readableDirectories)
      ++ (map (file: "a+ ${file} - - - - u:${cfg.user}:r--") cfg.readableFiles);
  };
}
