{
  lib,
  computer,
  ...
}:
{
  networking = {
    hostName = computer.name;

    # Easiest to use and most distros use this by default.
    # (wireless/wpa_supplicant would be the alternative)
    networkmanager.enable = lib.mkDefault true;
  };

  extra.tailscale.enable = true;
  # runs next to tailscale for now, see `extra.netbird-server.networkRange`
  extra.netbird.enable = true;
}
