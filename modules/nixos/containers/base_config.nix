{
  c_config ? {
    vpn = false;
    gpu = false;
  },
  overlays,
  hostAddress,
  journalPort,
  ...
}:
{ pkgs, lib, ... }:
{

  environment.systemPackages = with pkgs; [
    vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
    wget
    htop
    git
    tmux
    iptables
  ];

  networking = {
    firewall.enable = false;
    # Use systemd-resolved inside private-network containers
    # Workaround for bug https://github.com/NixOS/nixpkgs/issues/162686
    useHostResolvConf = lib.mkIf (c_config.privateNetwork or true) (lib.mkForce false);
  };
  services.resolved.enable = c_config.privateNetwork or true;

  services.openssh = {
    enable = c_config.privateNetwork or true;
  };

  nixpkgs.config.allowUnfree = true;
  nixpkgs.overlays = overlays;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  services.tailscale = {
    enable = c_config.vpn;
    openFirewall = true;
    # useRoutingFeatures = "server";
  };

  hardware.graphics = lib.mkIf c_config.gpu {
    enable = true;
    extraPackages = with pkgs; [
      intel-compute-runtime # CRITICAL for Immich ML / OpenVINO
      intel-media-driver
      vpl-gpu-rt
    ];
  };

  services.journald.upload = {
    enable = true;
    settings.Upload.URL = "http://${hostAddress}:${builtins.toString journalPort}";
  };
}
