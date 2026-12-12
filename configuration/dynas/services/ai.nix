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
  networking.nginx.instances = {
    "openwebui" = {
      enable = true;
      port = openwebuiPort;
      providers = [
        "dynas"
        config.vars.gatewayMachine
      ];
    };
    # "pi" = {
    #   enable = true;
    #   subdomain = "pi.dynas";
    #   port = 9456;
    #   address = "$backend_pi";
    #   extraConfig = ''
    #     resolver 127.0.0.53 valid=30s; # Or your LAN DNS / systemd-resolved IP
    #     set $backend_pi "sandbox.local";
    #   '';
    # };
  };

  extra = {
    pi-ops-redirect.enable = true;
    # acme.extraDomains = [ "pi.dynas.puyral.fr" ];

    llm = {
      enable = true;
      acceleration = "vulkan";
      data = "${config.params.locations.containers}/llm";
      defaultLLM = "Qwen 4 35B";
      open-webui = {
        data = "/var/lib/open-webui"; # <- todo: migrate
        port = openwebuiPort;
      };

      llama-swap = {
        enable = true;
        llamaCppPackage = pkgs-unstable.llama-cpp-sycl;
        healthCheckTimeout = 300;
        ttl = 300;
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
          {
            id = "Qwen 4 35B";
            aliases = [ "qwen4-35b" ];
            model = "${modelsDir}/Qwen-4-35B-unsloth/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf";
            contextSize = 128 * 1024;
            # nGpuLayers = "all";
            extraArgs = [
              "--cache-type-k q8_0"
              "--cache-type-v q4_0"
              "--parallel 1"

              "-ncmoe 40" 
              "--moe-cache-mib ${toString (4*1024)}"
              "-ot per_layer_token_embd=CPU"
              "-fa on" "--jinja"

              "--spec-type draft-mtp" 
              "--spec-draft-n-max 1" 
              
              "--load-mode mmap" 
              "--lazy-mode on"

              "--ple ${modelsDir}/Qwen-4-35B-unsloth/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf"
              "--mmproj ${modelsDir}/Qwen-4-35B-unsloth/mmproj-BF16.gguf"
            ];
          }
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
}
