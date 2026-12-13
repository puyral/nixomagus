{
  config,
  lib,
  ...
}:

let
  cfg = config.extra.llm;

  # The service runs as a static user inside the container (instead of the
  # nixpkgs module's DynamicUser) so that its state can live in /data, a
  # plain bind mount of open-webui.data. The uid is pinned because it owns
  # files on the host: open-webui.data shows up as owned by ${toString id}.
  id = 9602;

  # Keep in sync with the nginx instance name "llama" in llama.nix.
  llamaDomain = "llama.${config.extra.acme.domain}";
  # the host, as seen from the container: its nginx serves llamaDomain
  hostAddress = config.containers.openwebui.hostAddress;
in
{
  config = lib.mkIf (cfg.enable && cfg.open-webui.enable) {
    containers.openwebui = {
      autoStart = true;
      ephemeral = true;
      bindMounts = {
        "/data" = {
          hostPath = cfg.open-webui.data;
          isReadOnly = false;
        };
      };
      config =
        { ... }:
        {
          services.open-webui = {
            enable = true;
            # HOME, working directory and parent of DATA_DIR (/data/data)
            stateDir = "/data";
            port = cfg.open-webui.port;
            host = cfg.open-webui.host;
          };

          users.users.open-webui = {
            isSystemUser = true;
            uid = id;
            group = "open-webui";
          };
          users.groups.open-webui.gid = id;

          systemd.services.open-webui.serviceConfig = {
            DynamicUser = lib.mkForce false;
            User = "open-webui";
            Group = "open-webui";
            StateDirectory = lib.mkForce "";
          };

          # llama.<domain> has no public DNS record: resolve it to the host,
          # so the UI reaches the llama-swap API through nginx (https, valid
          # certificate)
          networking.hosts = lib.optionalAttrs cfg.llama-swap.enable {
            "${hostAddress}" = [ llamaDomain ];
          };
        };
    };

    extra.containers.openwebui = {
      nginx = [
        {
          enable = true;
          port = cfg.open-webui.port;
          providers = cfg.open-webui.providers;
        }
      ];
    };

    systemd.tmpfiles.rules = [
      "d ${cfg.open-webui.data} 0750 ${toString id} ${toString id} -"
    ];
  };
}
