{ config, ... }:
{
  # prevent cross interface arp
  boot.kernel.sysctl = {
    "net.ipv4.conf.all.arp_ignore" = 1;
    "net.ipv4.conf.all.arp_announce" = 2;
    "net.ipv4.conf.enp13s0.arp_ignore" = 1;
    "net.ipv4.conf.enp13s0.arp_announce" = 2;
    "net.ipv4.conf.enp10s0.arp_ignore" = 1;
    "net.ipv4.conf.enp10s0.arp_announce" = 2;
    # because matter and thread use ipv6 and are extremely fragile
    "net.ipv6.conf.enp13s0.disable_ipv6" = 1;
  };
  networking.useDHCP = false;
  networking.networkmanager = {
    unmanaged = [
      "interface-name:enp13s0"
      "interface-name:wpan0"
    ];
    ensureProfiles.profiles.enp10s0 = {
      connection = {
        id = "enp10s0";
        type = "ethernet";
        interface-name = "enp10s0";
        autoconnect = true;
      };
      ipv4.method = "auto";
      ipv6.method = "auto";
      ethernet.wake-on-lan = 64; # magic packet
    };
  };
  networking.interfaces.enp13s0 = {
    wakeOnLan.enable = true;
    useDHCP = false;
    mtu = 9000;
    ipv4.addresses = [
      {
        address = "192.168.128.1";
        prefixLength = 29;
      }
    ];
    ipv6.addresses = [ ];
  };
  networking.interfaces.enp10s0 = {
    wakeOnLan.enable = true;
    useDHCP = false;
  };
  networking.nat = {
    externalInterface = config.vars.mainNetworkInterface;

    # for backup if needed
    # externalInterface = "wlp8s0"; # wifi
  };
  vars = {
    mainNetworkInterface = "enp10s0";
    fastIp = "192.168.128.1";
  };
}
