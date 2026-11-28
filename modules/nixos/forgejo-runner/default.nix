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
      environment.HOME = "/var/lib/forgejo-runner";

      serviceConfig = {
        DynamicUser = true;
        User = "forgejo-runner";
        StateDirectory = "forgejo-runner";
        WorkingDirectory = "/var/lib/forgejo-runner";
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
