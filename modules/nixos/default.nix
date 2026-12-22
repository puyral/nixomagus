{
  flake-parts-lib,
  self,
  inputs,
  config,
  lib,
  mlib,
  ...
}:
let
  emodules = with self.nixosModules; [
    tailscale
    sops
    inputs.sops-nix.nixosModules.sops
  ];

  containers = flake-parts-lib.importApply ./containers emodules;

  # containers = ./containers;

  modules = {
    inherit containers;

    base = ./base;
    tailscale = ./tailscale;
    sops = ./sops;
    acme = ./acme;
    authelia = ./authelia;
    authentik = ./authentik;
    binary-cache = ./binary-cache;
    bitwarden = ./bitwarden;
    cachefilesd = ./cachefilesd;
    calibre-web = ./calibre-web;
    controllers = ./controllers;
    fileflows = ./fileflows;
    github-runner = ./github-runner;
    gui = ./gui;
    headscale = ./headscale;
    immich = ./immich;
    jellyfin = ./jellyfin;
    kavita = ./kavita;
    llm = ./llm;
    mail = ./mail;
    mail-server = ./mail-server;
    monitoring = ./monitoring;
    mount-containers = ./mount-containers;
    n8n = ./n8n;
    nginx = ./nginx;
    nix-ld = ./nix-ld;
    ntfy = ./ntfy;
    paperless = ./paperless;
    photoprism = ./photoprism;
    printing = ./printing;
    refind = ./refind;
    silverbullet = ./silverbullet;
    smartd = ./smartd;
    splashscreen = ./splashscreen;
    syncthing-module = ./syncthing-module;
    tailscale-exit-container = ./tailscale-exit-container;
    torrent = ./torrent;
    v4l2loopback = ./v4l2loopback;
    virtualisation = ./virtualisation;
    oci-docker = ./virtualisation/oci-docker.nix;
    wachtower = ./wachtower;
    zigbee2mqtt = ./zigbee2mqtt;
    vaultwarden = ./vaultwarden;
    usersNgroups = ./usersNgroups.nix;
    anki = ./anki;
    esphome = ./esphome;
    embeded-dev = ./embeded-dev;
    incus = ./incus;
    audioCpp = ./audioCpp;
    forgejo = ./forgejo;
    forgejo-runner = ./forgejo-runner;
    copyparty = ./copyparty;
    mosquitto = ./mosquitto;
    homeassistant = ./homeassistant;
    pi-ops-redirect = ./pi-ops-redirect;
    music-assistant = ./music-assistant;
    netbird = ./netbird;
    netbird-server = ./netbird-server;
    remoteStudio = ./remote-studio;
    remoteLogin = ./remote-login;
    ro-sysadmin = ./ro-sysadmin;
    disks = ./disks;

    pi-ops = inputs.pi-ops.nixosModules.pi-ops;

    # nixpkgs >= 26.11 ships a first-party `programs.mango` module, so the
    # remote one from the mango flake is no longer imported (it would
    # conflict).
  };

in
{
  options.modules.nixos =
    with lib;
    mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "list of nixos modules to put in the `default` module";
    };

  config = {
    modules.nixos = builtins.attrNames modules;

    flake.nixosModules = modules // {
      default = (
        { ... }:
        {
          imports = map (n: self.nixosModules.${n}) config.modules.nixos;
        }
      );
    };
  };
}
