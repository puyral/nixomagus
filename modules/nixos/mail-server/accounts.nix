{
  config,
  lib,
  inputs,
  ...
}:
let
  cfg = config.extra.mail-server;
  domain = cfg.mainDomain;
  accounts = config.mailserver.accounts;
  hashPath = n: config.sops.secrets."mail-passwd/${n}@${domain}".path;
in
{
  # imports = [ ./passwords.nix ];

  sops.secrets = lib.mapAttrs' (name: value: {
    name = "mail-passwd/${name}";
    value = {
      sopsFile = ./passwords.sops-secret.json;
      format = "json";
      key = name;
    };
  }) accounts;

  mailserver = {

    # A list of all login accounts. To create the password hashes, use
    # nix-shell -p mkpasswd --run 'mkpasswd -s'
    accounts = {
      "simon@${domain}" = {
        hashedPasswordFile = hashPath "simon";
        aliases = [
          "security@${domain}"
          "admin@${domain}"
          "github@${domain}"
          "me@${domain}"
          "simon.jeanteur@${domain}"
          "simon.lafuye@${domain}"
        ];
      };
      "ai@${domain}" = {
        hashedPasswordFile = hashPath "ai";
      };
      "hermes@${domain}" = {
        hashedPasswordFile = hashPath "hermes";
      };
      "n8n@${domain}" = {
        hashedPasswordFile = hashPath "n8n";
      };
      "root@${domain}" = {
        hashedPasswordFile = hashPath "root";
        aliases = with builtins; map (n: "${n}@${domain}") (attrNames inputs.computers);
      };
    };
  };

}
