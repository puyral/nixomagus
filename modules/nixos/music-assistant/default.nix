{
  config,
  lib,
  pkgs-self,
  ...
}:
let
  cfg = config.extra.music-assistant;
  # Container name must keep "ve-${name}" under 16 chars (Linux IFNAMSIZ limit)
  name = "mass";
  uiPort = 8095;
  stateDir = "/var/lib/music-assistant";
  useYTMusic = lib.elem "ytmusic" cfg.providers;

  # Internal port used by Music Assistant
  internalPorts = {
    stream = 8097;
  };

  forwardedTcpPorts = [
    {
      hostPort = cfg.ports.stream;
      containerPort = internalPorts.stream;
    }
  ]
  ++ cfg.ports.extraTcpForwards;
in
{
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0755 root root -"
    ];

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [
        cfg.ports.stream
        cfg.ports.sendspin
      ]
      ++ map (p: p.hostPort) cfg.ports.extraTcpForwards;
      allowedUDPPorts = [ 5353 ];
    };

    containers.${name} = {
      autoStart = true;
      ephemeral = true;

      bindMounts = {
        "${stateDir}" = {
          hostPath = cfg.dataDir;
          isReadOnly = false;
        };
      }
      // lib.optionalAttrs (cfg.musicDir != null) {
        "/music" = {
          hostPath = cfg.musicDir;
          isReadOnly = true;
        };
      };

      config =
        { pkgs, lib, ... }:
        {
          services.music-assistant = {
            enable = true;
            openFirewall = cfg.openFirewall;
            providers = cfg.providers;
          };

          users.users.music-assistant = {
            isSystemUser = true;
            group = "music-assistant";
            home = stateDir;
          };
          users.groups.music-assistant = { };

          systemd.services.bgutil-pot-server = lib.mkIf useYTMusic {
            description = "BgUtils YouTube PO Token Server for yt-dlp";
            after = [ "network-online.target" ];
            wants = [ "network-online.target" ];
            before = [ "music-assistant.service" ];
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              ExecStart = "${lib.getExe pkgs-self.bgutil-ytdlp-pot-provider-server} --port 4416";
              DynamicUser = true;
              Restart = "on-failure";
            };
          };

          systemd.services.music-assistant = {
            after = lib.optional useYTMusic "bgutil-pot-server.service";
            wants = lib.optional useYTMusic "bgutil-pot-server.service";
            serviceConfig = {
              # Disable DynamicUser so systemd does not attempt to replace the
              # bind-mounted /var/lib/music-assistant with a /var/lib/private symlink
              # or assign a new transient UID on each ephemeral container boot.
              DynamicUser = lib.mkForce false;
              User = "music-assistant";
              Group = "music-assistant";
              ExecStartPre = [
                "+${pkgs.coreutils}/bin/chown -R music-assistant:music-assistant ${stateDir}"
              ];
            };
          };
        };
    };

    extra.containers.${name} = {
      privateNetwork = false;
      nginx = [
        {
          port = uiPort;
          name = cfg.subdomain;
          enable = true;
          providers = cfg.nginxProviders;
        }
      ];
    };
  };
}
