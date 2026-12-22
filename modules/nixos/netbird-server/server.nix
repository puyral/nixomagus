{
  config,
  lib,
  pkgs,
  ...
}:
# The "combined" server: management, signal, relay, STUN and an embedded IdP
# (dex) in one process. nixpkgs only has a module for the older split setup.
let
  inherit (config.vars) cfg domain hostAddress;
  url = "https://${domain}";
  user = "netbird";
  dataDir = "/var/lib/netbird";
  placeholder = config.sops.placeholder;
in
{
  # sops inside the container, decrypting with the host ssh key mounted at /etc/sops
  sops.age.sshKeyPaths = [ "/etc/sops" ];
  sops.secrets =
    lib.genAttrs'
      [
        "relay-auth-secret"
        "store-encryption-key"
      ]
      (
        key:
        lib.nameValuePair "netbird/${key}" {
          sopsFile = ./secrets.sops-secret.yaml;
          inherit key;
        }
      );

  # json is valid yaml
  sops.templates."netbird.yaml" = {
    owner = user;
    restartUnits = [ "netbird-server.service" ];
    content = builtins.toJSON {
      server = {
        listenAddress = ":${toString cfg.port}";
        exposedAddress = "${url}:443";
        stunPorts = [ cfg.stunPort ];
        healthcheckAddress = "127.0.0.1:9000";
        inherit dataDir;
        authSecret = placeholder."netbird/relay-auth-secret";
        disableAnonymousMetrics = true;
        disableGeoliteUpdate = true;
        auth = {
          issuer = "${url}/oauth2";
          dashboardRedirectURIs = [
            "${url}/nb-auth"
            "${url}/nb-silent-auth"
          ];
          dashboardPostLogoutRedirectURIs = [ "${url}/" ];
          cliRedirectURIs = [ "http://localhost:53000/" ];
        };
        store = {
          engine = "sqlite";
          encryptionKey = placeholder."netbird/store-encryption-key";
        };
        reverseProxy = {
          trustedHTTPProxies = [ "${hostAddress}/32" ];
          trustedPeers = [ "${hostAddress}/32" ];
        };
      };
    };
  };

  users.users.${user} = {
    isSystemUser = true;
    group = user;
    home = dataDir;
  };
  users.groups.${user} = { };

  systemd.services.netbird-server = {
    description = "Netbird server (management, signal, relay and STUN)";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    environment = {
      # lets ./bootstrap.nix get an api token out of the initial setup
      NB_SETUP_PAT_ENABLED = "true";
      # Only used for country based posture checks. Otherwise the server won't
      # start until it has downloaded the database, and dies if it can't.
      NB_DISABLE_GEOLOCATION = "true";
    };
    serviceConfig = {
      ExecStart = "${lib.getExe' pkgs.netbird-combined "netbird-server"} --config ${
        config.sops.templates."netbird.yaml".path
      }";
      User = user;
      Group = user;
      StateDirectory = "netbird";
      StateDirectoryMode = "0700";
      WorkingDirectory = dataDir;
      Restart = "always";
      RestartSec = 5;

      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
    };
  };
}
