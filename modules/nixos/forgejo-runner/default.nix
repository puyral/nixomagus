{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.extra.forgejo-runners;
  # Container name must keep "ve-${name}" under 16 chars (Linux IFNAMSIZ limit)
  name = "fj-runners";
  enabled = lib.filterAttrs (_: r: r.enable) cfg.runners;
  enable = cfg.enable && enabled != { };

  # The runner daemon's home/workdir *inside* the container, bind-mounted
  # from the host (extra.forgejo-runners.stateDir). The container is
  # ephemeral (root = a snapshot of the host's /run), where (a) freshly
  # written binaries are not executable (golgge CI jobs die with EACCES when
  # cargo runs its build scripts) and (b) nothing survives a container
  # restart, so caches (cargo registry, elan toolchains, lake's ~8 GB
  # artifact cache) would be rebuilt from scratch on every reboot. The host
  # bind gives the daemon(s) a persistent, executable $HOME/workdir instead.
  #
  # Fixed here because StateDirectory= below is relative to /var/lib; the
  # host-side path is the `stateDir` option. All runners in the container
  # share it; they must not run the same repository/branch concurrently (the
  # act workdir is derived from it).
  runnerHome = "/var/lib/forgejo-runner";

  settingsFormat = pkgs.formats.yaml { };

  # The runner authenticates with a uuid/token pair created once in the
  # Forgejo UI ("Create new runner"). It is fully stateless: no registration
  # happens at runtime, the daemon connects and declares its labels on every
  # start. This is what makes the ephemeral container possible.
  mkRunnerService =
    rname: r: containerConfig:
    let
      configFile = settingsFormat.generate "forgejo-runner-${rname}.yaml" (
        lib.recursiveUpdate {
          server.connections.${rname} = {
            inherit (r) url uuid labels;
            token_url = "file:$CREDENTIALS_DIRECTORY/token";
          };
        } r.settings
      );
    in
    {
      description = "Forgejo Actions Runner (${rname})";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      path = r.hostPackages;
      environment.HOME = runnerHome;

      serviceConfig = {
        # Deliberately *not* DynamicUser: its private directory
        # (/var/lib/private/...) would live on the ephemeral container root
        # and would be linked over the state dir, hiding the bind from the
        # daemon. A static system user + StateDirectory= uses the bind
        # directly (systemd chowns it at service start).
        User = "forgejo-runner";
        StateDirectory = "forgejo-runner";
        WorkingDirectory = runnerHome;
        LoadCredential = "token:${containerConfig.sops.secrets."forgejo-runner/${rname}".path}";
        ExecStart = "${lib.getExe cfg.package} daemon --config ${configFile}";
        # The runner might fail when the Forgejo instance is restarted during upgrade.
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
in
{
  imports = [ ./options.nix ];

  config = lib.mkIf enable {
    # the host-side state dir, bind-mounted into the container
    systemd.tmpfiles.rules = [ "d ${cfg.stateDir} 0755 root root -" ];

    containers.${name} = {
      autoStart = true;
      ephemeral = true;

      bindMounts = {
        # Bind only the host SSH key. sops-nix runs *inside* the container and
        # decrypts the runner tokens there, so no decrypted secrets ever touch
        # the host filesystem or the container's bind mounts.
        "/etc/sops" = {
          hostPath = cfg.sopsKey;
          isReadOnly = true;
        };
        # runner state (act workdir, cargo/elan/lake caches): host disk,
        # persistent across container restarts, executable
        "${runnerHome}" = {
          hostPath = cfg.stateDir;
          isReadOnly = false;
        };
      };

      config =
        { config, ... }:
        {
          # sops-nix is already imported into every container via `eimports`.
          # Point it at the bound host key so it can decrypt the runner tokens.
          sops.age.sshKeyPaths = [ "/etc/sops" ];

          sops.secrets = lib.mapAttrs' (rname: r: {
            name = "forgejo-runner/${rname}";
            value = {
              sopsFile = r.tokenFile;
              format = "binary";
            };
          }) enabled;

          # The daemon user used by mkRunnerService: a static system user, so
          # that the StateDirectory= bind (see above) is visible to it. All
          # runners share it (one container, one state dir).
          users.groups."forgejo-runner" = { };
          users.users."forgejo-runner" = {
            isSystemUser = true;
            home = runnerHome;
            group = "forgejo-runner";
          };

          systemd.services = lib.mapAttrs' (
            rname: r: lib.nameValuePair "forgejo-runner-${rname}" (mkRunnerService rname r config)
          ) enabled;
        };
    };

    extra.containers.${name} = {
      # forcing this to existst
      vpn = false;
    };
  };
}
