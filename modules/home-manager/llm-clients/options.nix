{ lib, ... }:
let

  mkEnables = names: with lib; genAttrs names (n: mkEnableOption n // { default = true; });
in
{
  options.extra.llm-clients = with lib; {
    enable = mkEnableOption "llm-clients";
    mcp = mkEnables [
      "lean"
      "mcp-nix"
      "lspranto"
    ];
    zotero.enable = mkEnableOption "zotero-cli and its skill" // {
      default = true;
    };
    skills = mkOption {
      type = types.attrsOf (types.either types.path types.str);
      default = { };
      description = "skills installed into every client";
    };
    opencode = {
      enable = mkEnableOption "opencode" // {
        default = true;
      };
    };
    gemini = {
      enable = mkEnableOption "gemini" // {
        default = true;
      };
    };
  };
}
