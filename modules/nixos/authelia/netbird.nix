{ config, lib, ... }:
let
  c = config.vars;
  secrets = c.cfg.oidc.secrets;
in
{
  config.services.authelia.instances.${c.instanceName}.settings = lib.mkIf c.nbcfg.enable {
    identity_providers.oidc = {
      claims_policies.netbird.id_token = [
        "groups"
        "email"
        "email_verified"
        "preferred_username"
        "name"
      ];
      authorization_policies.netbird = {
        default_policy = "deny";
        rules = [
          {
            policy = "one_factor";
            # same people as on headscale
            subject = "group:headscale_user";
          }
        ];
      };
      clients = [
        {
          client_id = secrets.netbird.id;
          client_name = "Netbird";
          client_secret = secrets.netbird.hashed;
          public = false;
          authorization_policy = "netbird";
          claims_policy = "netbird";
          # the IdP embedded in the netbird server
          redirect_uris = [ "https://${c.nbcfg.extraDomain}.${c.domain}/oauth2/callback" ];
          scopes = [
            "openid"
            "profile"
            "email"
            "groups"
          ];
          response_types = [ "code" ];
          grant_types = [ "authorization_code" ];
          token_endpoint_auth_method = "client_secret_basic";
          userinfo_signed_response_alg = "none";
        }
      ];
    };
  };
}
