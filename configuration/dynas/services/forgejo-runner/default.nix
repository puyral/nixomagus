{
  pkgs,
  ...
}:
let
  git-crypt-unlocker = pkgs.callPackage ./git-crypt-unlocker { };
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

  base =
    {
      name,
      uuid,
      enable ? true,
    }:
    {
      inherit uuid enable;
      url = "https://git.puyral.fr";
      tokenFile = ./${name}-token.sops-secret;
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
in
{
  extra.forgejo-runners = {
    enable = true;
    runners = {
      dynas-personnal = base {
        name = "personnal";
        uuid = "a08f5bc9-3089-4aa4-b0ac-1c55bd1cf3a6";
      };
      dynas-phd = base {
        name = "phd";
        uuid = "e16e4523-bb55-4bf5-9354-1469043ea267";
      };
    };
  };
}
