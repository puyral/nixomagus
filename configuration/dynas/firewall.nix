{ ... }:
{
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      80
      443
      8384
      # Prometheus API: the HA container's prometheus_sensor integration
      # queries dynas' Prometheus across the container bridge.
      9001
    ];
    trustedInterfaces = [ "enp13s0" ];
    # allowedUDPPortRanges = [
    #   {
    #     from = 4000;
    #     to = 4007;
    #   }
    #   {
    #     from = 8000;
    #     to = 8010;
    #   }
    # ];
  };

  # networking.nat = {
  #   enable = true;
  #   internalInterfaces = ["ve-+"];
  #   externalInterface = "enp9s0";
  #   # Lazy IPv6 connectivity for the container
  #   enableIPv6 = true;
  # };

}
