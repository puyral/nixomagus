{ pkgs-unstable, ... }:
{
  imports = [
    # ./printing.nix
  ];

  extra = {
    smartd = {
      enable = true;
      disks."wwn-0x5000039b38d17cf2" = "Toshiba 10TB";
    };

    llm.enable = false;
    pi-ops-redirect = {
      enable = true;
      # amdra has no systemd-resolved (WARP owns /etc/resolv.conf), so the
      # 127.0.0.53 stub is dead and `sandbox.local` is mDNS-only (unresolvable
      # by nginx's unicast resolver). Use the Incus bridge DNS to resolve the
      # local sandbox VM by its stable instance name instead.
      resolver = "10.146.96.1";
      backend = "nixos-sandbox";
    };

    incus.enable = true;
    acme.enable = true;

    # quick access: RDP into a headless GNOME session
    remoteLogin.enable = true;
    # darktable: moonlight into a mango session that takes over the seat
    remoteStudio = {
      enable = true;
      # tailscale address too: the web UI is used from the mac for pairing
      webUiHosts = [
        "amdra"
        "100.64.0.7"
      ];
    };
  };
  services.ollama.package = pkgs-unstable.ollama-rocm;
  networking.nginx.enable = true;
}
