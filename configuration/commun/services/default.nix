{ ... }:

{
  imports = [
    ./automount.nix
    # ./zerotierone.nix
  ];

  extra.mail.enable = true;
}
