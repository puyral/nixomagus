{
  config,
  lib,
  ...
}:

let
  cfg = config.extra.llm;
  # host config, used to mirror uids/gids into the containers
  gconfig = config;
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

  # the llama-swap container's address on the private container network;
  # advertised in /etc/hosts of the open-webui container as "llama-swap"
  llamaSwapAddress =
    if llama-swap-cfg.enable then config.containers."llama-swap".localAddress or null else null;
in
{
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    services.ollama = {
      enable = cfg.ollama.enable;
      host = cfg.ollama.host;
      port = cfg.ollama.port;
      home = cfg.ollama.data;
      openFirewall = true;
      user = "ollama";
    };

    ###############################################
    # open-webui: a nixos container
    ###############################################

    containers.openwebui = lib.mkIf cfg.open-webui.enable {
      autoStart = true;
      ephemeral = true;
      bindMounts = {
        # state dir of the nixpkgs service (also its HOME/DATA_DIR)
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

          # static user with the same uid/gid as the host one: a DynamicUser
          # inside an ephemeral container would get a fresh uid on every
          # start and lose access to the bind-mounted state
          users.users.open-webui = {
            isSystemUser = true;
            group = "open-webui";
            uid = gconfig.users.users.open-webui.uid;
          };
          users.groups.open-webui.gid = gconfig.users.groups.open-webui.gid;
          systemd.services.open-webui = {
            serviceConfig = {
              User = "open-webui";
              Group = "open-webui";
              DynamicUser = lib.mkForce false;
            };
            # one-time migration: the state was previously owned by the
            # nixpkgs module's dynamic user; adopt it once, then the
            # (uid-stable) open-webui user keeps ownership
            preStart = lib.mkAfter ''
              if [ "$(stat -c %u /var/lib/open-webui)" != "$(id -u open-webui)" ]; then
                chown -R open-webui:open-webui /var/lib/open-webui
              fi
            '';
          };

          # lets the UI reach the llama-swap API by name
          networking.hosts = lib.optionalAttrs (llamaSwapAddress != null) {
            "${llamaSwapAddress}" = [ "llama-swap" ];
          };
        };
    };

    extra.containers.openwebui = lib.mkIf cfg.open-webui.enable {
      nginx = [
        {
          enable = true;
          port = cfg.open-webui.port;
          providers = cfg.open-webui.providers;
        }
      ];
    };

    ###############################################
    # llama-swap: a nixos container (with the GPU)
    ###############################################

    containers."llama-swap" = lib.mkIf llama-swap-cfg.enable {
      autoStart = true;
      ephemeral = true;
      bindMounts = {
        # models are referenced by absolute host path in the llama-swap
        # config, so mount the directory at the same path
        "${llama-swap-cfg.modelDir}" = {
          hostPath = llama-swap-cfg.modelDir;
          isReadOnly = true;
        };
        # persistent cache for llama-server (hf hub, sycl igc cache); the
        # nixpkgs module points XDG_CACHE_HOME at /var/cache/llama-swap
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

          # same static uid/gid as on the host, so the bind-mounted cache
          # stays owned by the service user
          users.users.llama-swap = {
            isSystemUser = true;
            group = "llama-swap";
            uid = gconfig.users.users.llama-swap.uid;
            extraGroups = lib.optionals llama-swap-cfg.gpu [
              "render"
              "video"
            ];
          };
          users.groups.llama-swap.gid = gconfig.users.groups.llama-swap.gid;
          # the render/video device nodes are bind-mounted from the host
          users.groups.render.gid = gconfig.users.groups.render.gid;
          users.groups.video.gid = gconfig.users.groups.video.gid;

          systemd.services.llama-swap = {
            environment = {
              # Workaround: Intel oneAPI 2026.x (libsycl.so.9) segfaults in
              # PersistentDeviceCodeCache::getItemFromDisc -> getSortedImages when
              # SYCL_CACHE_PERSISTENT=1. Intel compute-runtime (NEO) still caches
              # compiled IGC binaries under $XDG_CACHE_HOME/neo_compiler_cache.
              SYCL_CACHE_PERSISTENT = "0";
            };
            # one-time migration: the cache was previously owned by the
            # host's old (dynamic) llama-swap user; adopt it once, then the
            # (uid-stable) llama-swap user keeps ownership
            preStart = lib.mkAfter ''
              if [ "$(stat -c %u /var/cache/llama-swap)" != "$(id -u llama-swap)" ]; then
                chown -R llama-swap:llama-swap /var/cache/llama-swap
              fi
            '';
            serviceConfig = {
              ProcSubset = lib.mkForce "all";
              DynamicUser = lib.mkForce false;
              User = "llama-swap";
              Group = "llama-swap";
              SupplementaryGroups = lib.optionals llama-swap-cfg.gpu [
                "video"
                "render"
              ];
            };
          };
        };
    };

    extra.containers."llama-swap" = lib.mkIf llama-swap-cfg.enable {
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

    ###############################################
    # host-side users & persistent directories
    ###############################################

    # the services themselves run inside the containers; these users only
    # own the persistent host paths. Pinned uid/gids so that the container
    # users (mirrored from gconfig above) keep access to them across rebuilds.
    users.users.llama-swap = lib.mkIf llama-swap-cfg.enable {
      isSystemUser = true;
      group = "llama-swap";
      uid = 9601;
    };
    users.groups.llama-swap = lib.mkIf llama-swap-cfg.enable { gid = 9601; };

    users.users.open-webui = lib.mkIf cfg.open-webui.enable {
      isSystemUser = true;
      group = "open-webui";
      uid = 9602;
    };
    users.groups.open-webui = lib.mkIf cfg.open-webui.enable { gid = 9602; };

    # keep the persistent directories in existence (the containers chown
    # their contents once at first start, see the preStart hooks above)
    systemd.tmpfiles.rules =
      (lib.optionals llama-swap-cfg.enable [
        "d ${cfg.data}/llama-cpp 0770 llama-swap llama-swap -"
        "d ${cfg.data}/llama-cpp/cache 0770 llama-swap llama-swap -"
      ])
      ++ (lib.optionals cfg.open-webui.enable [
        "d ${cfg.open-webui.data} 0750 open-webui open-webui -"
      ]);
  };
}
