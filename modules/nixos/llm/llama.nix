{
  config,
  pkgs-unstable,
  lib,
  ...
}:

let
  cfg = config.extra.llm;
  llama-swap-cfg = cfg.llama-swap;

  llama-server = lib.getExe' llama-swap-cfg.llamaCppPackage "llama-server";

  buildModelConfig =
    model:
    let
      gpuLayers = lib.optionalString (model.nGpuLayers != null) "-ngl ${toString model.nGpuLayers}";
      contextArg = lib.optionalString (model.contextSize != null) "-c ${toString model.contextSize}";
      parallelArg = lib.optionalString (
        model.parallelSequences != null
      ) "-np ${toString model.parallelSequences}";
      extraArgsStr = lib.concatStringsSep " " model.extraArgs;
    in
    {
      inherit (model) env;
      cmd = "${llama-server} --port \${PORT} -m ${model.model} ${gpuLayers} ${contextArg} ${parallelArg} ${extraArgsStr} --no-webui";
      aliases = model.aliases;
      concurrencyLimit = model.concurrencyLimit;
      ttl = if (model.ttl == null) then llama-swap-cfg.ttl else model.ttl;
    };

  modelsAttrs = lib.listToAttrs (
    map (model: {
      name = model.id;
      value = buildModelConfig model;
    }) llama-swap-cfg.models
  );
in
{
  config = lib.mkIf (cfg.enable && llama-swap-cfg.enable) {
    containers."llama-swap" = {
      autoStart = true;
      ephemeral = true;
      bindMounts = {
        # models are referenced by absolute host path in the llama-swap
        # config, so mount the directory at the same path. They stay owned
        # by whoever put them there: they only need to be readable by the
        # service's dynamic user (i.e. world readable, like they already
        # are for the current host service).
        "${llama-swap-cfg.modelDir}" = {
          hostPath = llama-swap-cfg.modelDir;
          isReadOnly = true;
        };
        # persistent cache for llama-server (hf hub, SYCL IGC cache). The
        # nixpkgs module points XDG_CACHE_HOME at /var/cache/llama-swap and
        # runs as a dynamic user; systemd adopts the ownership of
        # CacheDirectory= paths recursively at each start, so no user
        # management is needed.
        "/var/cache/llama-swap" = {
          hostPath = "${cfg.data}/llama-cpp/cache";
          isReadOnly = false;
        };
      };
      config =
        { ... }:
        {
          services.llama-swap = {
            enable = true;
            # package keeps the nixpkgs default (same nixpkgs as the host)
            listenAddress = llama-swap-cfg.host;
            port = llama-swap-cfg.port;
            settings = {
              healthCheckTimeout = llama-swap-cfg.healthCheckTimeout;
              models = modelsAttrs;
            };
          };

          systemd.services.llama-swap = {
            environment = {
              # Workaround: Intel oneAPI 2026.x (libsycl.so.9) segfaults in
              # PersistentDeviceCodeCache::getItemFromDisc -> getSortedImages when
              # SYCL_CACHE_PERSISTENT=1. Intel compute-runtime (NEO) still caches
              # compiled IGC binaries under $XDG_CACHE_HOME/neo_compiler_cache.
              SYCL_CACHE_PERSISTENT = "0";
            };
            serviceConfig = lib.optionalAttrs llama-swap-cfg.gpu {
              # access to the bind-mounted /dev/dri/renderD128. render and
              # video have the same static gids as on the host (same nixpkgs).
              SupplementaryGroups = [
                "video"
                "render"
              ];
            };
          };
        };
    };

    extra.containers."llama-swap" = {
      inherit (llama-swap-cfg) gpu;
      nginx = [
        {
          enable = true;
          name = "llama";
          port = llama-swap-cfg.port;
          providers = llama-swap-cfg.providers;
          # stream inference tokens instead of spooling them to disk
          buffering.hosting = false;
          extraConfig = ''
            # a request may sit idle while a model is loading or generating
            proxy_read_timeout 1h;
            proxy_send_timeout 1h;
            # friendlier alias for the llama-swap monitoring UI (served at /ui/)
            location = /admin {
              return 302 /ui/;
            }
          '';
        }
      ];
    };

    systemd.tmpfiles.rules = [
      "d ${cfg.data}/llama-cpp - - - -"
      "d ${cfg.data}/llama-cpp/cache - - - -"
    ];
  };
}
