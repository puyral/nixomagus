{ pkgs, ... }:
{
  programs.zsh.enable = true;

  programs.gnupg = {
    agent = {
      enable = true;
      enableSSHSupport = true;
    };
  };

  # run unpatched dynamic binaries
  extra.nix-ld.enable = true;
}
