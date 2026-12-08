{ lib, ... }:
{
  nix = {
    # garbage collection
    gc = {
      automatic = true;
      persistent = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
    optimise = {
      automatic = true;
      persistent = true;
      dates = [ "03:45" ];
    };

    settings = {
      substituters = [
        "https://cache.nixos.org/"
      ];
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      trusted-users = [
        "root"
        "simon"
        "@wheel"
      ];
      min-free = 5 * 1024 * 1024 * 1024;
    };

    # remote builders (vampire, dynas) are currently disabled —
    # see git history for their definitions
    buildMachines = [ ];
  };

  # dynas is down
  extra.cache.substituter = lib.mkDefault false;

  nixpkgs = {
    overlays = [ ];
    config = {
      allowUnfree = true;
      # nixpkgs 26.11 marks firefox-esr-140-bin (EOL) insecure; it is a
      # dependency of zotero (which needs a specific ESR build).
      permittedInsecurePackages = [ "firefox-esr-140-bin-unwrapped-140.17.0esr" ];
    };
  };
}
