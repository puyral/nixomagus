{ lib, config, ... }:
with lib;
with builtins;
{
  enable = mkEnableOption "this reverse proxy rule";
  domain = mkOption {
    type = types.nullOr types.str;
    description = "the base domain";
    default = null;
  };
  port = mkOption {
    type = types.port;
    description = "the port to forward to";
  };
  container = mkOption {
    type = types.nullOr types.str;
    description = "the container name, if it's in a nixos container";
    default = null;
  };
  providers = mkOption {
    type = types.listOf types.str;
    description = "the machines that should do the redirect";
    default = [ "dynas" ];
  };
  hostedBy = mkOption {
    type = types.str;
    default = "${config.networking.hostName}";
  };
  address = mkOption {
    type = types.nullOr types.str;
    description = "the ip address";
    default = null;
  };
  subdomain = mkOption {
    type = types.nullOr types.str;
    description = "the subdomain part (defaults to instance name)";
    default = null;
  };
  forceHttps = mkOption {
    type = types.bool;
    description = "force https redirection";
    default = true;
  };
  path = mkOption {
    type = types.str;
    default = "/";
    description = "the path prefix for this rule";
  };
  proxyPass = mkOption {
    type = types.nullOr types.str;
    default = null;
    description = "manually set the proxyPass field. Prefer leaving this automated";
  };
  # Custom Nginx options if needed
  extraConfig = mkOption {
    type = types.lines;
    default = "";
    description = "extra configuration for this virtual host";
  };

  # Buffering of proxied responses.
  #
  # hosting providers (nginx running next to the service) buffer by default:
  # that is what protects app servers from slow clients. chaining providers
  # (machines that only forward to the hosting machine's nginx) do NOT buffer
  # by default: the hosting nginx already provides the app-adjacent buffer, so
  # buffering here only spools responses to local temp files (up to
  # proxy_max_temp_file_size = 1GB per connection) — pointless disk churn, and
  # a disk-exhaustion risk on small VPSes.
  buffering = {
    hosting = mkOption {
      type = types.bool;
      default = true;
      description = "buffer responses on the machine hosting the service";
    };
    chaining = mkOption {
      type = types.bool;
      default = false;
      description = "buffer responses on machines that only forward to the hosting machine";
    };
  };

  gzip-bomb = {
    enable = mkEnableOption "gzip-bomb";
    filter = mkOption {
      type = types.str;
      default = "~* ^/(.*\\.env.*|.*\\.php|.*\\.yml|.*\\.yaml|\\.git/.*|\\.ssh/.*|wp-config.*|.*\\.bak|.*\\.save.*|.*\\.orig)";
    };
  };
}
