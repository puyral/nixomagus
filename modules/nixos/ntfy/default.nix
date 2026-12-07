{
  config,
  lib,
  sops-nix,
  ...
}:
let
  cfg = config.extra.ntfy;
  dataDir = "/ntfy-sh";
in

{
  imports = [ ./options.nix ];
  config = lib.mkIf cfg.enable {

    sops.secrets.ntfy-secrets = {
      sopsFile = ./secrets.sops-secret.env;
      format = "dotenv";
    };

    containers.ntfy = {
      bindMounts = {
        "${dataDir}" = {
          hostPath = cfg.dataDir;
          isReadOnly = false;
        };
        "/secrets.env" = {
          hostPath = config.sops.secrets.ntfy-secrets.path;
        };
      };
      autoStart = true;
      ephemeral = true;

      config =
        { config, ... }:
        {
          # imports = [    sops-nix.nixosModules.sops];

          services.ntfy-sh = {
            enable = true;
            settings = {
              behind-proxy = true;
              base-url = "https://${cfg.url}.puyral.fr";
              cache-file = "${dataDir}/msg-cache.db";
              attachment-cache-dir = "${dataDir}/attachments";
              auth-file = "${dataDir}/user.db";
              auth-default-access = "deny-all";
              log-level = "info";
              listen-http = "0.0.0.0:2586";

              attachment-expiry-duration = "30d";
              attachment-total-size-limit = "100G";
              attachment-file-size-limit = "5G";
            };
            environmentFile = "/secrets.env";
          };
          users.users.ntfy-sh = {
            isSystemUser = true;
            group = "ntfy-sh";
          };
          users.groups.ntfy-sh = { };

          systemd.tmpfiles.rules = [
            "Z ${dataDir} - ntfy-sh ntfy-sh -"
          ];

          systemd.services.ntfy-sh = {
            # serviceConfig.ReadWritePaths = dataDir;
            serviceConfig = {
              DynamicUser = lib.mkForce false;
              User = "ntfy-sh";
              Group = "ntfy-sh";
            };
          };
        };
    };
    extra.containers.ntfy = {
      nginx = [
        {
          port = 2586;
          enable = true;
          providers = [
            "dynas"
            config.vars.gatewayMachine
          ];
        }
      ];
    };
  };
}
