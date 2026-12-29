{
  lib,
  config,
  pkgs,
  pkgs-self,
  ...
}:
let
  cfg = config.extra.llm-clients;
  credentials = config.sops.secrets."llm/zotero".path;

  # a wrapper rather than session variables, so that only zotero sees the key
  zotero-mcp = pkgs.symlinkJoin {
    name = "zotero-mcp-with-credentials";
    paths = [ pkgs-self.zotero-mcp ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for bin in $out/bin/*; do
        wrapProgram "$bin" --run 'if [ -r ${credentials} ]; then set -a; . ${credentials}; set +a; fi'
      done
    '';
  };
in
{
  config = lib.mkIf (cfg.enable && cfg.zotero.enable) {
    sops.secrets."llm/zotero" = {
      sopsFile = ./zotero.sops-secret.env;
      format = "dotenv";
    };
    home.packages = [ zotero-mcp ];
    extra.llm-clients.skills.zotero-cli = "${pkgs-self.zotero-mcp.src}/src/zotero_mcp/skills/zotero-cli";
  };
}
