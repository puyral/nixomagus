{ pkgs-unstable, ... }:
{
  imports = [
    # ./printing.nix
  ];

  extra = {
    smartd = {
      enable = true;
    };

    ro-sysadmin = {
      enable = true;
      user = "hermes";
      authorizedKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIABEZaBB4pP5YaYG0IjE/x2rXn9rGWaYRjgHBTUOfrf9 hermes"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF8XDys/reg2GYs37Z6qMAjkwOg/1YE3FprWv75EKQ9R simon@sandbox"
      ];
      extraGroups = [ "systemd-journal-remote" ];
    };

    llm.enable = false;

    pi-ops-redirect = {
      enable = false;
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
