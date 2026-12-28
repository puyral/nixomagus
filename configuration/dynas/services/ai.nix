{
  pkgs,
  pkgs-unstable,
  pkgs-self,
  config,
  lib,
  ...
}:
let
  modelsDir = "/mnt/Zeno/containers/llm-models";
  openwebuiPort = 8086;
in
{
  extra = {
    pi-ops-redirect.enable = true;
    # acme.extraDomains = [ "pi.dynas.puyral.fr" ];

    ro-sysadmin = {
      enable = true;
      user = "hermes";
      authorizedKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIABEZaBB4pP5YaYG0IjE/x2rXn9rGWaYRjgHBTUOfrf9 hermes"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF8XDys/reg2GYs37Z6qMAjkwOg/1YE3FprWv75EKQ9R simon@sandbox"
      ];
      extraGroups = [ "systemd-journal-remote" ];
    };

    llm = {
      enable = true;
      ollama.enable = false;
      acceleration = "vulkan";
      data = "${config.params.locations.containers}/llm";
      defaultLLM = "Qwen 4 35B";
      open-webui.port = openwebuiPort;
      kv-cache-cache = "/mnt/Zeno/containers/llm-models/kv-cache/";

      llama-swap = {
        enable = true;
        llamaCppPackage = pkgs-unstable.llama-cpp-sycl;
        healthCheckTimeout = 300;
        ttl = 300;
        gpu = true;
        modelDir = modelsDir;
        models = [
          {
            id = "ministral";
            model = "${modelsDir}/Ministral-3-8B-Instruct-2512-UD-Q6_K_XL.gguf";
          }
          {
            id = "qwen-9B";
            model = "${modelsDir}/Qwen3.5-9B-UD-Q6_K_XL.gguf";
            extraArgs = [
              "--top-p 0.95"
              "--top-k 20"
              "--min-p 0.00"
              "--chat-template-kwargs '{\"enable_thinking\":true}'"
            ];
          }
          {
            id = "qwen-0.8B-3K";
            model = "${modelsDir}/Qwen3.5-9B-UD-Q4_K_XL.gguf";
            extraArgs = [
              "--top-p 0.95"
              "--top-k 20"
              "--min-p 0.00"
              "--chat-template-kwargs '{\"enable_thinking\":false}'"
              "--temperature 0.4"
            ];
            contextSize = 3 * 1024;
          }
          {
            id = "gemma-4-12B-it-qat-UD-Q4";
            model = "${modelsDir}/gemma-4-12B-it-qat-UD-Q4_K_XL.gguf";
          }
          {
            # https://huggingface.co/ISTA-DASLab/Qwen3.8-27B-GSQ-RCO-GGUF
            id = "qwen 3.8 27B";
            model = "${modelsDir}/Qwen3.8-27B-GSQ-RCO-IQ2_XS.gguf";
            contextSize = 90 * 1024;
            # nGpuLayers = "all";
            extraArgs = [
              "--top-p 0.95"
              "--top-k 20"
              "--min-p 0.00"
              # "--temperature 1"
              "--presence_penalty 0.0"
              "--repeat-penalty 1.0"

              "--cache-type-k q8_0"
              "--cache-type-v q4_0"
              "-ngl all"
              "--parallel 1"

              "--mmproj ${modelsDir}/mmproj-Qwen3.8-27B-BF16.gguf"
            ];
          }
          (let
            context = 256*1024;
            batch = 4*1024;
           in
          {
            id = "qwen4-35b";
            aliases = [
              "Qwen 4 35B"
              "hermes-main"
            ];
            model = "${modelsDir}/Qwen-4-35B-unsloth/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf";
            contextSize = context;
            kv-cache-cache.enable = false; # requires llama-cpp newer than v1.2.0 (--cache-disk)
            # nGpuLayers = "all";
            extraArgs = [
              "--cache-type-k q8_0"
              "--cache-type-v q4_0"
              "--parallel 1"

              "-ub ${toString batch}"
              "-b ${toString batch}"

              "--cpu-moe"
              # "-ncmoe 30"
              # "--moe-cache-mib ${toString (2 * 1024)}"
              "-ot per_layer_token_embd=CPU"
              "-fa on"
              "--jinja"

              "--spec-type draft-mtp"
              "--spec-draft-n-max 1"

              "--load-mode mmap"
              "--lazy-mode on"

              "--ple ${modelsDir}/Qwen-4-35B-unsloth/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf"
              "--mmproj ${modelsDir}/Qwen-4-35B-unsloth/mmproj-BF16.gguf"
            ];
          })
        ];
      };
    };

    # this is too broken
    n8n.enable = false;

    audioCpp = {
      enable = false;
      package = pkgs-self.audio-cpp-vulkan;
      backend = "vulkan";
      extraOptions = {
        voice_dir = "${modelsDir}/voices";
        idle_unload_ms = 10000;
        max_loaded_models = 1;
      };
      models =
        let
          base = {
            task = "tts";
            mode = "offline";
          };
          mkQwen =
            name:
            base
            // rec {
              family = "qwen3_tts";
              id = "${family}-${name}";
              model = "${modelsDir}/qwen3-tts-12hz-1.7b-${name}-bf16.gguf";
            };

          higgs = base // {
            id = "higgs-tts";
            family = "higgs_audio_tts";
            model = "${modelsDir}/higgs-audio-v3-tts-4b-bf16.gguf";
          };

          voxcpm2 = base // rec {
            family = "voxcpm2";
            id = family;
            model = "${modelsDir}/voxcpm2-orig.gguf";
          };

        in

        [
          voxcpm2
          higgs
        ]
        ++ (lib.map mkQwen [
          "base"
          "customvoice"
          "voicedesign"
        ]);
    };
  };

  # Plain http llama-swap endpoint for the hermes incus container, which maps
  # llama.local to this host in /etc/hosts.
  # Hermes only gives an endpoint local treatment (long prefill timeouts)
  # when its hostname looks local (`*.local`, no dots, private IP literal).
  # The container address is computed from its index among the containers,
  # so clients can't pin it themselves.
  services.nginx.virtualHosts."llama.local".locations."/" = {
    proxyPass = "http://${
      config.containers."llama-swap".localAddress
    }:${toString config.extra.llm.llama-swap.port}";
    proxyWebsockets = true;
    extraConfig = ''
      # stream inference tokens instead of spooling them to disk
      proxy_buffering off;
      proxy_request_buffering off;
      # a request may sit idle while a model is loading or generating
      proxy_read_timeout 1h;
      proxy_send_timeout 1h;
    '';
  };
}
