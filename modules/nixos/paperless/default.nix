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
  nativeAISettings = lib.optionalAttrs cfg.ai.nativeAI.enable (
    {
      PAPERLESS_AI_ENABLED = true;
      PAPERLESS_AI_LLM_BACKEND = cfg.ai.nativeAI.llmBackend;
      PAPERLESS_AI_LLM_MODEL = cfg.ai.nativeAI.llmModel;
    }
    // lib.optionalAttrs (cfg.ai.nativeAI.llmEndpoint != null) {
      PAPERLESS_AI_LLM_ENDPOINT = cfg.ai.nativeAI.llmEndpoint;
    }
    // lib.optionalAttrs (cfg.ai.nativeAI.llmRequestTimeout != null) {
      PAPERLESS_AI_LLM_REQUEST_TIMEOUT = cfg.ai.nativeAI.llmRequestTimeout;
    }
    // lib.optionalAttrs (cfg.ai.nativeAI.embeddingBackend != null) {
      PAPERLESS_AI_LLM_EMBEDDING_BACKEND = cfg.ai.nativeAI.embeddingBackend;
      PAPERLESS_AI_LLM_EMBEDDING_MODEL = cfg.ai.nativeAI.embeddingModel;
    }
  );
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
          built-in default (http://localhost:11434 for the ollama backend).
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
      containerHosts = mkOption {
        type = types.attrsOf (types.listOf types.str);
        default = { };
        description = "Extra /etc/hosts entries inside the paperless container, e.g. to resolve the LLM endpoint hostname.";
      };
    };
  };
  config = lib.mkIf cfg.enable {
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
          networking.hosts = cfg.ai.nativeAI.containerHosts;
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
      };
    };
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
