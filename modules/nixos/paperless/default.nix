{
  config,
  lib,
  pkgs,
  pkgs-self,
  ...
}:
let
  cfg = config.extra.paperless;
  name = "paperless";
  port = 28981;
  dataDir = cfg.dataDir;
  user = name;
  hostConfig = config;
  nativeAISettings = lib.optionalAttrs cfg.nativeAI.enable (
    {
      PAPERLESS_AI_ENABLED = true;
      PAPERLESS_AI_LLM_BACKEND = cfg.nativeAI.llmBackend;
      PAPERLESS_AI_LLM_MODEL = cfg.nativeAI.llmModel;
    }
    // lib.optionalAttrs (cfg.nativeAI.llmEndpoint != null) {
      PAPERLESS_AI_LLM_ENDPOINT = cfg.nativeAI.llmEndpoint;
    }
    // lib.optionalAttrs (cfg.nativeAI.llmRequestTimeout != null) {
      PAPERLESS_AI_LLM_REQUEST_TIMEOUT = cfg.nativeAI.llmRequestTimeout;
    }
    // lib.optionalAttrs (cfg.nativeAI.embeddingBackend != null) {
      PAPERLESS_AI_LLM_EMBEDDING_BACKEND = cfg.nativeAI.embeddingBackend;
      PAPERLESS_AI_LLM_EMBEDDING_MODEL = cfg.nativeAI.embeddingModel;
    }
  );
  nativeAIServiceConfig = lib.mkIf (cfg.nativeAI.enable && cfg.nativeAI.allowWriteExecuteMemory) {
    MemoryDenyWriteExecute = lib.mkForce false;
  };
  llmLocationConfig = ''
    proxy_read_timeout 1h;
    limit_conn paperless_llm ${toString cfg.nativeAI.maxConcurrentRequests};
    limit_conn_status 429;
  '';
in
{
  options.extra.paperless = with lib; {
    enable = mkEnableOption name;
    dataDir = mkOption {
      type = types.path;
      default = "${config.params.locations.containers}/${name}";
    };
    mediaDir = mkOption {
      type = types.path;
      default = "${config.vars.Zeno.mountPoint}/paperless";
    };
    incommingDir = mkOption {
      type = types.path;
      default = "${config.vars.Zeno.mountPoint}/administratif/paperless";
    };
    backupDir = mkOption {
      type = types.path;
      default = "${config.vars.Zeno.mountPoint}/administratif/backup";
    };
    ai = {
      enable = mkEnableOption "paperless-ai integration";
      port = mkOption {
        type = types.port;
        default = 3000;
        description = "Port for paperless-ai web UI";
      };
      ragPort = mkOption {
        type = types.port;
        default = 8000;
        description = "Port for paperless-ai RAG service";
      };
      ollamaUrl = mkOption {
        type = types.str;
        default = "http://${config.containers.${name}.hostAddress}:11434";
        description = "URL of the Ollama server";
      };
      ollamaModel = mkOption {
        type = types.str;
        default = "${config.extra.llm.defaultLLM}";
        description = "Ollama model to use";
      };
      tokenFile = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "File containing the Paperless-ngx API token";
      };
    };
    nativeAI = {
      enable = mkEnableOption "the built-in paperless-ngx AI (LLM suggestions, document chat, RAG index)";
      llmBackend = mkOption {
        type = types.enum [
          "ollama"
          "openai-like"
        ];
        default = "openai-like";
        description = "LLM backend for the built-in AI; openai-like works with llama-swap, llama.cpp and vLLM.";
      };
      llmEndpoint = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "http://llama.local/v1";
        description = ''
          LLM API endpoint. For the openai-like backend this is the OpenAI SDK
          base URL, so it must include the /v1 path. Null keeps paperless'
          built-in default (http://localhost:11434) and is only allowed with the
          ollama backend: the openai-like one would fall back to api.openai.com.
        '';
      };
      llmModel = mkOption {
        type = types.str;
        default = config.extra.llm.defaultLLM;
        description = "Model name sent to the backend; for llama-swap this must be a configured id or alias.";
      };
      llmRequestTimeout = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "Seconds before an LLM request times out. Raise it when the backend cold-loads models (llama-swap TTL).";
      };
      embeddingBackend = mkOption {
        type = types.nullOr (
          types.enum [
            "huggingface"
            "ollama"
            "openai-like"
          ]
        );
        default = "huggingface";
        description = ''
          Embedding backend for the LLM index (RAG). huggingface runs fully
          local but downloads the model into the data dir on first use. Null
          disables the index (no document chat or similar-document retrieval).
        '';
      };
      embeddingModel = mkOption {
        type = types.str;
        default = "BAAI/bge-m3";
        description = "Embedding model; pick a multilingual one for non-English corpora (paperless' default is English-only).";
      };
      allowWriteExecuteMemory = mkOption {
        type = types.bool;
        default = cfg.nativeAI.embeddingBackend == "huggingface";
        defaultText = literalExpression ''embeddingBackend == "huggingface"'';
        description = ''
          Set MemoryDenyWriteExecute to false on the paperless web server and
          task queue. PyTorch generates code at runtime, so the huggingface
          embedding backend fails with "could not create a primitive" without
          this. The other backends embed remotely and don't need it.
        '';
      };
      maxConcurrentRequests = mkOption {
        type = types.ints.positive;
        default = 2;
        description = ''
          How many suggestion and chat requests nginx lets through at once, all
          users together. Further ones get a 429 instead of queueing on the LLM.
        '';
      };
      containerHosts = mkOption {
        type = types.attrsOf (types.listOf types.str);
        default = { };
        example = literalExpression ''{ "192.168.100.1" = [ "llama.local" ]; }'';
        description = ''
          Extra /etc/hosts entries inside the paperless container (IP address to
          hostnames), e.g. to resolve the LLM endpoint hostname.
        '';
      };
    };
  };
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion =
          cfg.nativeAI.enable
          && (cfg.nativeAI.llmBackend == "openai-like" || cfg.nativeAI.embeddingBackend == "openai-like")
          -> cfg.nativeAI.llmEndpoint != null;
        message = "extra.paperless.nativeAI: set llmEndpoint when using an openai-like backend, otherwise documents are sent to api.openai.com.";
      }
    ];
    containers.${name} = {
      bindMounts = {
        "/data" = {
          hostPath = dataDir;
          isReadOnly = false;
        };
        "/media" = {
          hostPath = cfg.mediaDir;
          isReadOnly = false;
        };
        "/incomming" = {
          hostPath = cfg.incommingDir;
          isReadOnly = false;
        };
        "/backup" = {
          hostPath = cfg.backupDir;
          isReadOnly = false;
        };
        # Host ssh key, used by sops-nix inside the container to decrypt secrets
        "/etc/sops" = {
          hostPath = "/etc/ssh/ssh_host_ed25519_key";
          isReadOnly = true;
        };
        "/ai-data" = lib.mkIf cfg.ai.enable {
          hostPath = "${cfg.dataDir}/ai";
          isReadOnly = false;
        };
        "/ai-token" = lib.mkIf (cfg.ai.enable && cfg.ai.tokenFile != null) {
          hostPath = cfg.ai.tokenFile;
          isReadOnly = true;
        };
      };
      autoStart = true;
      ephemeral = true;
      config =
        { config, ... }:
        let
          paperless = pkgs.paperless-ngx;
          paperless-ai-pkg = pkgs-self.paperless-ai;
        in
        {
          # sops inside the container, decrypting with the host ssh key mounted at /etc/sops
          sops.age.sshKeyPaths = [ "/etc/sops" ];
          sops.secrets.paperless_password = {
            sopsFile = ./password.sops-secret.yaml;
            key = "password";
          };

          systemd.tmpfiles.rules = [
            "d /data 0750 paperless paperless - -"
            "d /media 0750 paperless paperless - -"
            "d /backup 0750 paperless paperless - -"
          ];
          # /etc/hosts inside the container, e.g. to resolve the LLM endpoint hostname
          networking.hosts = cfg.nativeAI.containerHosts;
          # The two units that compute embeddings: the index is built by the
          # task queue, chat and suggestions embed their query in the web server
          systemd.services.paperless-web.serviceConfig = nativeAIServiceConfig;
          systemd.services.paperless-task-queue.serviceConfig = nativeAIServiceConfig;

          environment.systemPackages =
            with pkgs;
            [
              paperless
            ]
            ++ lib.optional cfg.ai.enable paperless-ai-pkg;

          systemd.services.paperless-ai-rag = lib.mkIf cfg.ai.enable {
            description = "Paperless-AI RAG service";
            after = [
              "network.target"
              "paperless.service"
            ];
            wantedBy = [ "multi-user.target" ];
            environment = {
              PAPERLESS_API_URL = "http://localhost:${toString port}/api";
              AI_PROVIDER = "ollama";
              OLLAMA_API_URL = cfg.ai.ollamaUrl;
              OLLAMA_MODEL = cfg.ai.ollamaModel;
              HOME = "/ai-data";
              PAPERLESS_USERNAME = "simon";
            };
            serviceConfig = {
              ExecStart = "${paperless-ai-pkg}/bin/paperless-ai-rag --host 127.0.0.1 --port ${toString cfg.ai.ragPort} --initialize";
              WorkingDirectory = "/ai-data";
              Restart = "always";
              EnvironmentFile = lib.optional (cfg.ai.tokenFile != null) "/ai-token";
            };
          };

          systemd.services.paperless-ai = lib.mkIf cfg.ai.enable {
            description = "Paperless-AI web service";
            after = [ "paperless-ai-rag.service" ];
            wantedBy = [ "multi-user.target" ];
            environment = {
              PAPERLESS_AI_PORT = toString cfg.ai.port;
              RAG_SERVICE_URL = "http://localhost:${toString cfg.ai.ragPort}";
              RAG_SERVICE_ENABLED = "true";
              OLLAMA_API_URL = cfg.ai.ollamaUrl;
              OLLAMA_MODEL = cfg.ai.ollamaModel;
              PAPERLESS_API_URL = "http://localhost:${toString port}/api";
              AI_PROVIDER = "ollama";
              HOME = "/ai-data";
              PAPERLESS_USERNAME = "simon";
            };
            serviceConfig = {
              # We run it directly with node since the package includes it.
              ExecStart = "${pkgs.nodejs}/bin/node ${paperless-ai-pkg}/lib/node_modules/paperless-ai/server.js";
              WorkingDirectory = "/ai-data";
              Restart = "always";
              EnvironmentFile = lib.optional (cfg.ai.tokenFile != null) "/ai-token";
            };
          };

          services.paperless = {
            inherit port user;
            # Keep all tesseract languages so tesseract, ocrmypdf, and paperless-ngx come from cache.nixos.org
            tesseractLanguages = null;
            enable = true;
            dataDir = "/data";
            mediaDir = "/media";
            consumptionDir = "/incomming";
            consumptionDirIsPublic = true;
            passwordFile = config.sops.secrets.paperless_password.path;
            settings = rec {
              PAPERLESS_ADMIN_USER = "simon";
              PAPERLESS_CONSUMER_IGNORE_PATTERN = [
                "*/.DS_Store"
                "._*"
                "desktop.ini"
              ];
              PAPERLESS_CONSUMER_RECURSIVE = true;
              PAPERLESS_OCR_LANGUAGE = "fra+deu+eng";
              PAPERLESS_OCR_USER_ARGS = {
                optimize = 1;
                pdfa_image_compression = "lossless";
              };

              PAPERLESS_TASK_WORKERS = 2;
              PAPERLESS_TIME_ZONE = "Europe/Vienna";

              # PAPERLESS_OCR_SKIP_ARCHIVE_FILE = "with_text";
              PAPERLESS_TRUSTED_PROXIES = hostConfig.containers.${name}.hostAddress;
              PAPERLESS_URL = "https://${name}.${hostConfig.networking.nginx.baseDomain}";
              # PAPERLESS_CSRF_TRUSTED_ORIGINS = "${PAPERLESS_URL},${PAPERLESS_TRUSTED_PROXIES}";
            }
            // nativeAISettings;
            address = "0.0.0.0";

            exporter = {
              enable = true;
              directory = "/backup";
              settings = {
                compare-checksums = true;
                delete = true;
                no-color = true;
                no-progress-bar = true;
                split-manifest = true;
              };
            };
          };
          users.groups.${user}.gid = lib.mkForce hostConfig.users.groups.${user}.gid;
          users.groups.syncthing = {
            members = [ user ];
            gid = hostConfig.users.groups.syncthing.gid;
          };
        };
    };
    extra.containers.${name} = {
      nginx = [
        {
          inherit port;
          enable = true;
          extraConfig = ''
            client_max_body_size 0;
          '';
        }
      ]
      ++ lib.optional cfg.ai.enable {
        name = "${name}-ai";
        port = cfg.ai.port;
        enable = true;
      }
      # The LLM endpoints get their own locations: they need a long timeout (the
      # model may have to load first), which the rest of paperless shouldn't have.
      # It only covers waiting for paperless; slow clients (slowloris) are still
      # cut off by nginx' default 60s client_*_timeout.
      ++ lib.optionals cfg.nativeAI.enable [
        {
          name = "${name}-llm-suggestions";
          subdomain = name;
          path = "~ ^/api/documents/[0-9]+/ai_suggestions/";
          inherit port;
          enable = true;
          extraConfig = ''
            ${llmLocationConfig}
            # paperless finishes the LLM call even when the client is gone: keep
            # the slot taken until then, so reloading can't pile up requests
            proxy_ignore_client_abort on;
          '';
        }
        {
          name = "${name}-llm-chat";
          subdomain = name;
          path = "/api/documents/chat/";
          inherit port;
          enable = true;
          extraConfig = ''
            ${llmLocationConfig}
            # stream the answer. Not `buffering.hosting = false`, which would also
            # stop shielding paperless from slow uploads
            proxy_buffering off;
            zstd off;
          '';
        }
      ];
    };
    services.nginx.commonHttpConfig = lib.mkIf cfg.nativeAI.enable ''
      # one counter for the whole server, not per client
      limit_conn_zone $server_name zone=paperless_llm:64k;
    '';
    systemd.tmpfiles.rules = [
      # Same owner as inside the container: the host re-applies this rule on every
      # boot and `switch`, and a root-owned bind mount makes /data unwritable.
      "d ${cfg.dataDir} 0750 ${toString config.ids.uids.paperless} ${
        toString config.users.groups.${user}.gid
      } -"
      "d ${cfg.dataDir}/ai 0755 root root -"
    ];
  };
}
