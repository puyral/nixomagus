{
  config,
  pkgs,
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

    services.open-webui = {
      enable = cfg.open-webui.enable;
      port = cfg.open-webui.port;
      openFirewall = true;
      host = cfg.open-webui.host;
      environment = {
        HOME = cfg.open-webui.data;
      };
    };

    services.llama-swap = lib.mkIf llama-swap-cfg.enable {
      enable = true;
      package = pkgs.llama-swap;
      listenAddress = llama-swap-cfg.host;
      port = llama-swap-cfg.port;
      settings = {
        healthCheckTimeout = llama-swap-cfg.healthCheckTimeout;
        models = modelsAttrs;
      };
      openFirewall = true;
    };

    users.users.llama-swap = lib.mkIf llama-swap-cfg.enable {
      isSystemUser = true;
      group = "llama-swap";
    };

    users.groups.llama-swap = lib.mkIf llama-swap-cfg.enable { };

    systemd.tmpfiles.rules = lib.mkIf llama-swap-cfg.enable [
      "d ${cfg.data}/llama-cpp 0755 llama-swap llama-swap -"
      "d ${cfg.data}/llama-cpp/cache 0755 llama-swap llama-swap -"
    ];

    systemd.services.llama-swap = lib.mkIf llama-swap-cfg.enable {
      environment = {
        XDG_CACHE_HOME = lib.mkForce "${cfg.data}/llama-cpp/cache";
        LLAMA_CACHE = lib.mkForce "${cfg.data}/llama-cpp/cache/huggingface/hub";
        # Workaround: Intel oneAPI 2026.x (libsycl.so.9) segfaults in
        # PersistentDeviceCodeCache::getItemFromDisc -> getSortedImages when
        # SYCL_CACHE_PERSISTENT=1. Intel compute-runtime (NEO) still caches
        # compiled IGC binaries under $XDG_CACHE_HOME/neo_compiler_cache.
        SYCL_CACHE_PERSISTENT = "0";
      };
      serviceConfig = {
        ProcSubset = lib.mkForce "all";
        DynamicUser = lib.mkForce false;
        User = "llama-swap";
        Group = "llama-swap";
        SupplementaryGroups = [
          "video"
          "render"
        ];
        CacheDirectory = lib.mkForce "";
        ReadWritePaths = [ "${cfg.data}/llama-cpp" ];
      };
    };
  };

}
