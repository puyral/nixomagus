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
      acceleration = "intel";
      data = "${config.params.locations.containers}/llm";
      defaultLLM = "qwen4-35b";
      open-webui.port = openwebuiPort;
      kv-cache-cache = "/mnt/Zeno/containers/llm-models/kv-cache/";

      llama-swap = {
        enable = true;
        llamaCppPackage = pkgs-unstable.llama-cpp-sycl;
        healthCheckTimeout = 300;
        ttl = 60*60;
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
            # Bursty parallel config (Paperless native AI + batch doc analysis scripts).
            # Verified on Arc B580 (12 GB) with 1x 15.2K doc + 8x simultaneous ~6K docs + vision:
            # - 8x20K (160K unified) / ub 2048: 490.5 t/s 1x pp, 31.9 t/s 1x tg,
            #   50.3 t/s agg burst tg (8/8 OK, 116s wall), 11,507 MiB VRAM (709 free), vision 4.3s
            # Alternative with more headroom: contextSize = 128 * 1024; parallelSequences = 6;
            #   -> 507.2 t/s 1x pp, 33.1 t/s 1x tg, 54.2 t/s agg (6/6 OK, 84s wall), 10,697 MiB VRAM
            # Note: mtp-gemma-4-12B-it.gguf is kept alongside the model and doubles single-slot tg
            # (69 t/s), but leaks VRAM / aborts under --parallel > 1 on llama-cpp 1.2.0.
            id = "gemma-4-12B-it-qat-UD-Q4";
            aliases = [
              "gemma-4-12b"
              "gemma4-burst"
              "paperless"
            ];
            model = "${modelsDir}/gemma-4-12B-it-qat/gemma-4-12B-it-qat-UD-Q4_K_XL.gguf";
            contextSize = 160 * 1024;
            parallelSequences = 8;
            env = [
              "GGML_SYCL_ENABLE_GRAPH=1"
            ];
            extraArgs = [
              "-ngl all"
              "-fa on"
              # Unified KV pool shares the 160K window dynamically across the 8 slots.
              "-kvu"
              "--jinja"
              # q8_0/q8_0 beats both f16/f16 (-1.6 GiB VRAM, faster tg) and q8_0/q4_0 (35 vs 19 t/s).
              "--cache-type-k q8_0"
              "--cache-type-v q8_0"
              "-ub 2048"
              "-b 2048"
              "--mmproj ${modelsDir}/gemma-4-12B-it-qat/mmproj-BF16.gguf"
              # Keep the 168 MiB vision encoder on CPU: frees ~334 MiB VRAM, same ~3.7–4.3s/image.
              "--no-mmproj-offload"
            ];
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
            # Verified on pg17989.txt (215,934 tokens) + 512x512 vision on Arc B580 (12 GB):
            # - 384K / ub 2048 / -ncmoe 38: 351.7 t/s in, 24.4 t/s out, 11,563 MiB VRAM, vision 9.2s
            # Faster alternative: context = 320 * 1024; batch = 4 * 1024; "--cpu-moe"
            #   -> 467.4 t/s in, 23.8 t/s out, 11,347 MiB VRAM, vision 9.8s
            # Lowest-VRAM alternative: context = 256 * 1024; batch = 4 * 1024; "-ncmoe 37"
            #   -> 368.9–480+ t/s in, 24.5 t/s out, 11,004 MiB VRAM, vision 9.0s
            context = 384 * 1024;
            batch = 2 * 1024;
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
            env = [
              # SYCL_CACHE_PERSISTENT=0 is already set service-wide in modules/nixos/llm/llama.nix.
              "GGML_SYCL_ENABLE_GRAPH=1" # Replay decode graph via SYCL Graphs (+~10% tg, +75 MiB VRAM)
              "GGML_SYCL_LIGHTNING_INDEXER=1" # XMX kernels for Qwen4's QSA indexer (+~3% pp)
              "GGML_SYCL_SPARSE_FA=1" # Gather only selected KV rows in QSA (+36% tg at 73K depth)
            ];
            # nGpuLayers = "all";
            extraArgs = [
              "--cache-type-k q8_0"
              "--cache-type-v q4_0"
              "--parallel 1"

              "-ub ${toString batch}"
              "-b ${toString batch}"

              # Keep 38/40 MoE layers on CPU, pinning 2 MoE layers on the B580.
              "-ncmoe 38"
              "-ot per_layer_token_embd=CPU"
              "-fa on"
              "--jinja"

              # Disable MTP speculative decoding: saves ~1.1 GiB VRAM for larger context and
              # GPU MoE layers while keeping higher deep-context tg on this setup.
              "--spec-type none"

              "--load-mode mmap"
              "--lazy-mode on"

              "--ple ${modelsDir}/Qwen-4-35B-unsloth/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf"
              "--mmproj ${modelsDir}/Qwen-4-35B-unsloth/mmproj-BF16.gguf"
              # Keep the 861 MiB vision encoder on CPU: frees ~1.1 GiB VRAM (~9s per image).
              "--no-mmproj-offload"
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
