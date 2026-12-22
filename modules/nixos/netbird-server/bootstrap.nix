{
  config,
  lib,
  pkgs,
  ...
}:
# First start only: create the owner account, move the network out of
# tailscale's range and register authelia. Netbird keeps all of this in its
# database, there is no way to set it from the config file. Afterwards the
# dashboard is the source of truth and this does nothing.
let
  inherit (config.vars)
    cfg
    authcfg
    oidc
    baseDomain
    ;
  api = "http://127.0.0.1:${toString cfg.port}/api";
  secret = key: config.sops.secrets."netbird/${key}".path;
in
{
  sops.secrets =
    lib.genAttrs'
      [
        "owner-password"
        "oidc-client-secret"
      ]
      (
        key:
        lib.nameValuePair "netbird/${key}" {
          sopsFile = ./secrets.sops-secret.yaml;
          inherit key;
        }
      );

  systemd.services.netbird-bootstrap = {
    description = "Initial setup of the netbird server";
    wantedBy = [ "multi-user.target" ];
    requires = [ "netbird-server.service" ];
    after = [ "netbird-server.service" ];
    path = with pkgs; [
      curl
      jq
    ];
    serviceConfig = {
      # not `oneshot`: that would hold up the boot of the container, which gets
      # killed when it takes too long
      Type = "exec";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 10;
      UMask = "0077";
      # keeps the token across retries, see below
      StateDirectory = "netbird/bootstrap";
      LoadCredential = [
        "owner-password:${secret "owner-password"}"
        "oidc-client-secret:${secret "oidc-client-secret"}"
      ];
    };
    script = ''
      token_file="$STATE_DIRECTORY/token"

      # secrets go through stdin or files, never through the arguments
      call() {
        local method="$1" path="$2"
        shift 2
        curl --silent --show-error --fail-with-body --max-time 30 \
          --header @<(printf 'Authorization: Token %s\n' "$(cat "$token_file")") \
          --header 'Content-Type: application/json' \
          --request "$method" "$@" "${api}$path"
      }

      # the unit is restarted until the server answers
      status="$(curl --silent --show-error --fail --max-time 5 ${api}/instance)"

      if [ "$(jq -r .setup_required <<<"$status")" = true ]; then
        jq -n --rawfile password "$CREDENTIALS_DIRECTORY/owner-password" '{
          email: ${builtins.toJSON cfg.ownerEmail},
          name: "admin",
          password: ($password | rtrimstr("\n")),
          create_pat: true,
          pat_expire_in: 1
        }' \
          | curl --silent --show-error --fail-with-body --max-time 30 \
            --header 'Content-Type: application/json' --data @- ${api}/setup \
          | jq -er .personal_access_token > "$token_file.new"
        mv "$token_file.new" "$token_file"
      fi

      # The token is removed once everything below went through (and expires
      # after a day regardless)
      if [ ! -e "$token_file" ]; then
        echo "already set up, nothing to do"
        exit 0
      fi

      account="$(call GET /accounts | jq -e '.[0]')"
      jq '{
        settings: (.settings
          | .network_range = ${builtins.toJSON cfg.networkRange}
          | .peer_login_expiration_enabled = false
          # authelia already restricts who can log in
          | .extra.user_approval_required = false)
      }' <<<"$account" \
        | call PUT "/accounts/$(jq -r .id <<<"$account")" --data @- > /dev/null
      ${lib.optionalString authcfg.enable ''

        if ! call GET /identity-providers | jq -e 'any(.name == "Authelia")' > /dev/null; then
          jq -n --rawfile secret "$CREDENTIALS_DIRECTORY/oidc-client-secret" '{
            type: "oidc",
            name: "Authelia",
            issuer: "https://${authcfg.extraDomain}.${baseDomain}",
            client_id: ${builtins.toJSON oidc.netbird.id},
            client_secret: ($secret | rtrimstr("\n"))
          }' | call POST /identity-providers --data @- > /dev/null
        fi
      ''}
      rm "$token_file"
    '';
  };
}
