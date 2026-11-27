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
      uuid = "da046bfe-5dce-409e-a64f-d29f008e2c98";
      tokenFile = ./token.sops-secret;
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
