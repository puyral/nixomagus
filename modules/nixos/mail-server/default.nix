{
  config,
  lib,
  simple-nixos-mailserver,
  ...
}:
let
  host_config = config;
  cfg = config.extra.mail-server;
  mail = "/var/vmail";
  sopsKey = "/etc/sops";
  acmeConfig = config.extra.acme;
  hostConfig = config;
  mkVarLib = p: {
    name = "/var/lib/${p}";
    value = {
      hostPath = "${cfg.dirs.data}/${p}";
      isReadOnly = false;
    };
  };

  extraVarLibDir = [
    # "dhparams"
    "dkim"
    "postfix"
    "dovecot"
    "sieve"
    "redis-rspamd"
    "rspamd"
  ];

  ports = [
    25
    143
    465
    587
    993
    4190
  ];

in
{
  imports = [
    ./options.nix
    ./relay.nix
  ];

  config = lib.mkIf cfg.enable {

    systemd.tmpfiles.rules = [
      "d ${cfg.dirs.data}/${cfg.dirs.mails} 0755 root root -"
    ]
    ++ (builtins.map (p: "d ${(mkVarLib p).value.hostPath} 0755 root root -") extraVarLibDir);

    extra.containers.mailserver = { };

    networking.firewall.allowedTCPPorts = ports;

    # Define the container
    containers.mailserver = {
      autoStart = true;
      ephemeral = true;

      bindMounts =
        let
          mkAll = with builtins; list: listToAttrs (map mkVarLib list);
        in
        {
          "${sopsKey}" = {
            hostPath = cfg.sopsKey;
            isReadOnly = true;
          };
          "${cfg.dirs.acme}" = {
            hostPath = cfg.dirs.acme;
            isReadOnly = true;
          };
          "${mail}" = {
            hostPath = "${cfg.dirs.data}/${cfg.dirs.mails}";
            isReadOnly = false;
          };
        }
        // mkAll extraVarLibDir;

      forwardPorts =
        with builtins;
        map (port: {
          protocol = "tcp";
          hostPort = port;
          containerPort = port;
        }) ports;

      config =
        { ... }:
        {
          imports = [
            simple-nixos-mailserver.nixosModules.mailserver
            ./accounts.nix # This defines sops secrets and mail accounts
            ./options.nix
            ../acme
          ];

          # The mailserver (>= the nixos-26.05/26.11 release) asserts that a
          # caching, recursive, DNSSEC-validating resolver is available.
          # The container has no local resolver, so point it at Cloudflare's
          # (same as the host).
          networking.nameservers = [ "1.1.1.1" ];
          services.resolved.enable = lib.mkForce false;

          extra.acme = acmeConfig;
          extra.mail-server = hostConfig.extra.mail-server;
          security.acme.defaults.renewInterval = "yearly";

          users.users.acme.uid = host_config.users.users.acme.uid;
          users.groups.acme.gid = host_config.users.groups.acme.gid;

          # Configure sops inside container
          sops.age.sshKeyPaths = [ sopsKey ];

          mailserver = {
            debug = {
              all = true;
              rspamd = false;
            };
            enable = true;
            stateVersion = 3;
            fqdn = cfg.fqdn;
            domains = cfg.domains;

            x509 = {
              useACMEHost = cfg.mainDomain;
            };

            dmarcReporting.enable = true;

            storage = {
              directoryLayout = "fs";
              path = mail;
            };

            indexDir = "/var/lib/dovecot/indices";
            dkim.keyDirectory = "/var/lib/dkim";
          };

          services.dovecot2.settings = {
            mmap_disable = "yes";
            mail_fsync = "always";
          };
        };
    };
  };
}
