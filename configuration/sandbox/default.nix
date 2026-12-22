{
  pkgs,
  lib,
  # microvm,
  nixpkgs,
  ...
}:
{
  imports = [
    # microvm.nixosModules.microvm
    "${nixpkgs}/nixos/modules/virtualisation/incus-virtual-machine.nix"
  ];

  # Disable things from commun that we don't need or want
  extra.tailscale.enable = lib.mkForce false;
  extra.netbird.enable = lib.mkForce false;
  extra.mail.enable = lib.mkForce false;

  services.avahi = {
    enable = true;
    publish = {
      enable = true;
      addresses = true;
      workstation = true;
    };
  };

  # because libgit2 is broken in VM, I use lix
  # see https://lix.systems/add-to-config/
  nixpkgs.overlays = [
    (final: prev: {
      inherit (prev.lixPackageSets.stable)
        nixpkgs-review
        nix-eval-jobs
        nix-fast-build
        colmena
        ;
    })
  ];
  nix.package = pkgs.lixPackageSets.stable.lix;

  programs.gnupg.agent.enable = lib.mkForce false;

  networking = {
    useNetworkd = true;
    networkmanager.enable = lib.mkForce false;
    firewall.enable = lib.mkForce false;
    hosts = {
      "10.134.130.1" = [ "dynas.vpn.puyral.fr" ];
    };
  };

  nix = {
    enable = true;
  };

  # SSH for easy access
  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "yes";
    openFirewall = true;
  };

  # We want a minimal system
  environment.systemPackages = with pkgs; [
    vim
    htop
    btrfs-progs
  ];

  fileSystems."/" = {
    fsType = lib.mkForce "btrfs";
    options = [
      "compress-force=zstd:5"
      "noatime"
    ];
  };

  # Dedicated subvolume for swapfiles: mounted without compression (NOCOW
  # swapfiles bypass the COW pipeline anyway, so compress-force would do
  # nothing for them). The swapfile itself carries the mandatory btrfs
  # NOCOW flag (chattr +C), which persists on disk.
  fileSystems."/swapfiles" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "btrfs";
    options = [
      "subvol=swapfiles"
      "noatime"
    ];
  };
  swapDevices = [ { device = "/swapfiles/swapfile"; } ];

  zramSwap.enable = true;

  boot.tmp.cleanOnBoot = true;

  # Return freed blocks to the host (sparse VM disk) so the raw image doesn't
  # grow stale allocation. Persistent=true: if a scheduled run is missed (e.g.
  # the VM was off), it still runs at the next boot.
  services.fstrim = {
    enable = true;
    interval = "daily";
  };
  systemd.timers.fstrim.timerConfig.Persistent = lib.mkOverride 10 true;

  # Ensure simon has the right groups
  users.users.simon.extraGroups = [
    "wheel"
    "dialout"
  ];
  services.getty.autologinUser = "simon";

  # Allow root login without password for convenience in the sandbox
  # users.users.root.initialPassword = "";
  security.sudo.wheelNeedsPassword = false;

  # Ensure quick and reliable guest shutdown inside Incus
  services.acpid.enable = true;
  virtualisation.incus.agent.enable = true;
}
