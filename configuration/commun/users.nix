{
  config,
  pkgs,
  ...
}:
{
  sops.secrets.simon_password_hash = {
    sopsFile = ./password.sops-secret.yaml;
    neededForUsers = true;
  };

  users = {
    groups.nix-config = {
      members = [ "root" ];
    };

    users.simon = {
      description = "Simon Jeanteur";
      isNormalUser = true;
      extraGroups = [
        "wheel"
        "networkmanager"
        "nix-config"
        "systemd-journal-remote"
      ]; # Enable ‘sudo’ for the user.
      useDefaultShell = true;
      hashedPasswordFile = config.sops.secrets.simon_password_hash.path;
    };
    defaultUserShell = pkgs.zsh;
    mutableUsers = false;
  };

  security.sudo.wheelNeedsPassword = false;
}
