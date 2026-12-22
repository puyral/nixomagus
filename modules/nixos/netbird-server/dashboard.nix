{ config, ... }:
let
  inherit (config.vars) domain;
  url = "https://${domain}";
in
{
  # static files, served by an nginx inside the container
  services.netbird.server.dashboard = {
    enable = true;
    enableNginx = true;
    inherit domain;
    managementServer = url;
    settings = {
      # client of the IdP embedded in the server
      AUTH_AUTHORITY = "${url}/oauth2";
      AUTH_AUDIENCE = "netbird-dashboard";
      AUTH_CLIENT_ID = "netbird-dashboard";
      AUTH_SUPPORTED_SCOPES = "openid profile email groups";
      AUTH_REDIRECT_URI = "/nb-auth";
      AUTH_SILENT_REDIRECT_URI = "/nb-silent-auth";
    };
  };
}
