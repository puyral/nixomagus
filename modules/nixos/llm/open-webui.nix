{
  config,
  lib,
  ...
}:

let
  cfg = config.extra.llm;

  # the llama-swap container's address on the private container network, so
  # the UI can reach the llama-swap API by name (and by its public domain,
  # without a nginx round-trip). Null when the llama-swap container is not
  # enabled. Keep in sync with the nginx instance name "llama" in llama.nix.
  llamaSwapAddress = config.containers."llama-swap".localAddress or null;
  llamaDomain = "llama.${config.extra.acme.domain}";
in
{
  config = lib.mkIf (cfg.enable && cfg.open-webui.enable) {
    containers.openwebui = {
      autoStart = true;
      ephemeral = true;
      bindMounts = {
        # state dir of the nixpkgs service (also its HOME/DATA_DIR). The
        # module runs it as a dynamic user with StateDirectory= pointing
        # there; systemd adopts the (pre-container) ownership recursively at
        # each start, so no user management is needed.
        "/var/lib/open-webui" = {
          hostPath = cfg.open-webui.data;
          isReadOnly = false;
        };
      };
      config =
        { ... }:
        {
          services.open-webui = {
            enable = true;
            # stateDir keeps the default /var/lib/open-webui, which is the
            # bind mount above
            port = cfg.open-webui.port;
            host = cfg.open-webui.host;
          };

          # lets the UI reach the llama-swap API without going through nginx
          # (plain http, port 8082)
          networking.hosts = lib.optionalAttrs (llamaSwapAddress != null) {
            "${llamaSwapAddress}" = [
              "llama-swap"
              llamaDomain
            ];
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
      "d ${cfg.open-webui.data} - - - -"
    ];
  };
}
