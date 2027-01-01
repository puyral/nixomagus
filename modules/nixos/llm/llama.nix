{
  config,
  lib,
  ...
}:

let
  cfg = config.extra.llm;
  llama-swap-cfg = cfg.llama-swap;

  llama-server = lib.getExe' llama-swap-cfg.llamaCppPackage "llama-server";

  # The service runs as a static user inside the container (instead of the
  # nixpkgs module's DynamicUser) so that its state can live in /data, a
  # plain bind mount of llama-swap.data. The uid is pinned because it owns
  # files on the host: llama-swap.data shows up as owned by ${toString id}.
  id = 9601;

  buildModelConfig =
    model:
    let
      gpuLayers = lib.optionalString (model.nGpuLayers != null) "-ngl ${toString model.nGpuLayers}";
      contextArg = lib.optionalString (model.contextSize != null) "-c ${toString model.contextSize}";
      parallelArg = lib.optionalString (
        model.parallelSequences != null
      ) "-np ${toString model.parallelSequences}";
      kv-cache-cacheArg =
        let
          kvcfg = model.kv-cache-cache;
        in
        lib.optionalString kvcfg.enable (
          lib.concatStringsSep " " [
            "--cache-ram ${toString kvcfg.ram-size}"
            "--cache-disk /kv-cache"
            "--cache-disk-min-tokens ${toString kvcfg.min-tokens}"
            "--cache-disk-max-size ${toString kvcfg.size}"
          ]
        );
      extraArgsStr = lib.concatStringsSep " " model.extraArgs;
    in
    {
      inherit (model) env;
      cmd = "${llama-server} --port \${PORT} -m ${model.model} ${gpuLayers} ${contextArg} ${parallelArg} ${extraArgsStr} ${kv-cache-cacheArg} --metrics --no-webui";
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
        # by whoever put them there: they only need to be world readable.
        ${llama-swap-cfg.modelDir} = {
          hostPath = llama-swap-cfg.modelDir;
          isReadOnly = true;
        };
        # llama-server cache (hf hub downloads, NEO compiler cache)
        "/data" = {
          hostPath = llama-swap-cfg.data;
          isReadOnly = false;
        };
      }
      // (lib.optionalAttrs (cfg.kv-cache-cache != null) {
        "/kv-cache" = {
          hostPath = cfg.kv-cache-cache;
          isReadOnly = false;
        };
      });
      config =
        { pkgs, ... }:
        {
          services.llama-swap = {
            enable = true;
            # `llama-swap -validate` checks that dirname(store.path) (/data) is
            # writable, which fails inside the Nix build sandbox where the
            # bind mount does not exist.
            validateConfigFile = false;
            # package keeps the nixpkgs default (same nixpkgs as the host)
            listenAddress = llama-swap-cfg.host;
            port = llama-swap-cfg.port;
            settings = {
              healthCheckTimeout = llama-swap-cfg.healthCheckTimeout;
              # request statistics: the default in-memory store only keeps the
              # last 1000 requests and loses them on restart
              store.path = "/data/activity.db";
              models = modelsAttrs;
            };
          };

          users.users.llama-swap = {
            isSystemUser = true;
            uid = id;
            group = "llama-swap";
          };
          users.groups.llama-swap.gid = id;

          systemd.services.llama-swap = {
            # llama-server's mtmd helper shells out to ffprobe/ffmpeg to decode
            # media inputs (e.g. webp images, audio, video).
            path = [ pkgs.ffmpeg-headless ];
            environment = {
              XDG_CACHE_HOME = lib.mkForce "/data/cache";
              LLAMA_CACHE = lib.mkForce "/data/cache/huggingface/hub";
              # Workaround: Intel oneAPI 2026.x (libsycl.so.9) segfaults in
              # PersistentDeviceCodeCache::getItemFromDisc -> getSortedImages when
              # SYCL_CACHE_PERSISTENT=1. Intel compute-runtime (NEO) still caches
              # compiled IGC binaries under $XDG_CACHE_HOME/neo_compiler_cache.
              SYCL_CACHE_PERSISTENT = "0";
            };
            serviceConfig = {
              DynamicUser = lib.mkForce false;
              User = "llama-swap";
              Group = "llama-swap";
              CacheDirectory = lib.mkForce "";
              # the module sets ProtectSystem=strict
              ReadWritePaths = [ "/data" ] ++ lib.optional (cfg.kv-cache-cache != null) "/kv-cache";
            }
            // lib.optionalAttrs llama-swap-cfg.gpu {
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
      "d ${llama-swap-cfg.data} 0750 ${toString id} ${toString id} -"
    ]
    ++ lib.optional (
      cfg.kv-cache-cache != null
    ) "d ${cfg.kv-cache-cache} 0750 ${toString id} ${toString id} -";
  };
}
