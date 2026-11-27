{
  pkgs,
  ...
}:
let
  git-crypt-unlocker = pkgs.callPackage ./git-crypt-unlocker { };
in
{
  extra.forgejo-runners = {
    enable = true;
    runners.dynas = {
      enable = true;
      url = "https://git.puyral.fr";
      tokenFile = ./token.sops-secret.env;
      labels = [ "self-hosted:host" ];
      hostPackages = with pkgs; [
        bash
        coreutils
        curl
        gawk
        gitMinimal
        gnused
        nodejs
        wget
        nix
        git-crypt
        git-crypt-unlocker
      ];
    };
  };
}
