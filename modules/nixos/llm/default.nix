{
  config,
  lib,
  ...
}:

let
  cfg = config.extra.llm;
in
{
  imports = [
    ./options.nix
    ./llama.nix
    ./open-webui.nix
  ];

  config = lib.mkIf cfg.enable {
    services.ollama = {
      enable = cfg.ollama.enable;
      host = cfg.ollama.host;
      port = cfg.ollama.port;
      home = cfg.ollama.data;
      openFirewall = true;
      user = "ollama";
    };
  };
}
