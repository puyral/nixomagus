{ rootDir, ... }:
{
  # Enable the OpenSSH daemon.
  services.openssh = {
    enable = true;
    # we want to be *sure* this is on
    openFirewall = true;
    extraConfig = ''
      	    AcceptEnv COLORTERM
      	  '';
  };

  users.users."root".openssh.authorizedKeys.keys = import (rootDir + /secrets/ssh_keys.nix);
}
