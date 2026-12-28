{
  lib,
  config,
  pkgs-unstable,
  ...
}:
with lib;
let
  cfg = config.extra.llm;
in
{
  options.extra.llm = {
    enable = mkEnableOption "llm";

    acceleration = mkOption {
      description = "What interface to use for hardware acceleration. When null, auto-detects based on hardware.";
      default = null;
      type = types.nullOr (
        types.enum [
          false
          "rocm"
          "cuda"
          "vulkan"
          "intel"
        ]
      );
    };

    data = mkOption {
      # <- this changed. Need to adapts the configs to reflect how things used to be
      type = types.path;
      default = "/var/lib";
    };

    kv-cache-cache = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        The path where to put the kv-cache to disk for faster restarts.
      '';
    };

    defaultLLM = mkOption {
      type = types.str;
      default = "llama3.2";
    };

    llama-swap = {
      enable = mkEnableOption "llama-swap model manager";

      llamaCppPackage = mkPackageOption pkgs-unstable "llama-cpp" { };

      ttl = mkOption {
        default = 0;
        type = types.int;
      };

      port = mkOption {
        description = "Port for llama-swap";
        default = 8082;
        type = types.port;
      };

      host = mkOption {
        description = "Host for llama-swap";
        default = "0.0.0.0";
        type = types.str;
      };

      healthCheckTimeout = mkOption {
        description = "Timeout for health checks in seconds";
        default = 60;
        type = types.int;
      };

      data = mkOption {
        description = ''
          Host directory holding the llama-server cache (hf hub downloads,
          GPU compiler cache), mounted at /data in the container and owned
          by uid/gid 9601.
        '';
        default = "${cfg.data}/llama-cpp";
        type = types.path;
      };

      modelDir = mkOption {
        description = ''
          Host directory holding the model files. It is bind-mounted
          read-only into the container at the same path, so `model` entries
          can keep using absolute host paths.
        '';
        default = "${cfg.data}/models";
        type = types.path;
      };

      gpu = mkEnableOption "GPU passthrough (bind-mounts /dev/dri/renderD128 into the container)";

      providers = mkOption {
        description = "Machines that should serve llama.${config.extra.acme.domain} for the llama-swap API";
        default = [ "dynas" ];
        type = types.listOf types.str;
      };

      models = mkOption {
        description = "List of models to manage with llama-swap";
        default = [ ];
        type = types.listOf (
          types.submodule (
            { config, ... }: {
              options = {
                id = mkOption {
                  description = "Model identifier (used as the key in llama-swap config)";
                  type = types.str;
                };
                model = mkOption {
                  description = "Model name/identifier or path to GGUF file";
                  type = types.str;
                };
                nGpuLayers = mkOption {
                  description = "Number of GPU layers (-1 for all)";
                  default = null;
                  type = types.nullOr types.int;
                };
                contextSize = mkOption {
                  description = "Context size (null for default)";
                  default = null;
                  type = types.nullOr types.int;
                };
                parallelSequences = mkOption {
                  description = "Number of parallel sequences (-np option, null for default)";
                  default = null;
                  type = types.nullOr types.int;
                };
                aliases = mkOption {
                  description = "Alternative names for the model";
                  default = [ ];
                  type = types.listOf types.str;
                };
                concurrencyLimit = mkOption {
                  description = "Maximum concurrent requests";
                  default = null;
                  type = types.nullOr types.int;
                };
                extraArgs = mkOption {
                  description = "Additional arguments to pass to llama-server";
                  default = [ ];
                  type = types.listOf types.str;
                };
                ttl = mkOption {
                  default = null;
                  type = types.nullOr types.int;
                };
                env = mkOption {
                  type = types.listOf types.str;
                  default = [ ];
                };
                kv-cache-cache = {
                  enable = mkEnableOption "kv-cache-cache";
                  size = mkOption {
                    type = types.int;
                    default = 65536;
                  };
                  ram-size = mkOption {
                    type = types.int;
                    default = 4096;
                  };
                  min-tokens = mkOption {
                    type = types.int;
                    default = 1024;
                  };
                };
              };
              config.kv-cache-cache = {};
            }
          )
        );
      };
    };

    ollama = {
      enable = mkEnableOption "Ollama" // {
        default = true;
      };

      data = mkOption {
        # <- same
        description = "Where to put the models";
        default = "${cfg.data}/ollama";
        type = types.path;
      };

      port = mkOption {
        description = "Port for Ollama";
        default = 11434;
        type = types.port;
      };

      host = mkOption {
        description = "Host for Ollama";
        default = "0.0.0.0";
        type = types.str;
      };
    };

    open-webui = {
      enable = mkEnableOption "Open WebUI" // {
        default = true;
      };

      port = mkOption {
        description = "Port for Open WebUI";
        default = 8081;
        type = types.port;
      };

      data = mkOption {
        description = ''
          Host directory holding the Open WebUI state, mounted at /data in
          the container and owned by uid/gid 9602.
        '';
        default = "${cfg.data}/open-webui";
        type = types.path;
      };

      host = mkOption {
        description = "Host for Open WebUI";
        default = "0.0.0.0";
        type = types.str;
      };

      providers = mkOption {
        description = "Machines that should serve openwebui.${config.extra.acme.domain}";
        default = [
          "dynas"
          config.vars.gatewayMachine
        ];
        type = types.listOf types.str;
      };
    };
  };
}
