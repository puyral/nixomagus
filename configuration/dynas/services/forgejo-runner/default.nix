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
    runners.dynas-personnal = {
      enable = true;
      url = "https://git.puyral.fr";
      uuid = "a08f5bc9-3089-4aa4-b0ac-1c55bd1cf3a6";
      tokenFile = ./personnal-token.sops-secret;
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
