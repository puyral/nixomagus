{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.extra.homeassistant;
  # Container name must keep "ve-${name}" under 16 chars (Linux IFNAMSIZ limit)
  name = "hass";
  port = 8123;
  configDir = "/var/lib/hass";
  hostTimeZone = config.time.timeZone;
in
{
  imports = [ ./options.nix ];

  config = lib.mkIf cfg.enable {
    containers.${name} = {
      autoStart = true;
      ephemeral = true;
      bindMounts = {
        "${configDir}" = {
          hostPath = cfg.dataDir;
          isReadOnly = false;
        };
      };

      config =
        { pkgs, ... }:
        let
          wnsm = pkgs.callPackage ./wnsm.nix { };
          nixCustomComponents = [
            pkgs.home-assistant-custom-components.better_thermostat
            pkgs.home-assistant-custom-components.browser-mod
            pkgs.home-assistant-custom-components.prometheus_sensor
            wnsm
          ];
          nixCustomComponentDomains = map (c: c.domain) nixCustomComponents;
        in
        {
          time.timeZone = hostTimeZone;

          services.home-assistant = {
            enable = true;
            inherit configDir;

            # configuration.yaml is generated from Nix (read-only symlink to
            # /etc/home-assistant). Everything editable from the UI lives
            # elsewhere and stays imperative: integrations, dashboards, core
            # settings and helpers in .storage/, automations/scripts/scenes
            # in the !include'd files below.
            config = lib.mkMerge [
              {
                default_config = { };
                # Set by default from time.timeZone; any core setting in YAML
                # makes HA lock the whole "General" settings page, so leave
                # the core config to the UI.
                homeassistant.time_zone = null;
                # The module always emits `resources: []`, which makes HA warn
                # on each start; resources are UI-managed (storage mode).
                lovelace.resources = null;
                frontend.themes = "!include_dir_merge_named themes";
                automation = "!include automations.yaml";
                script = "!include scripts.yaml";
                scene = "!include scenes.yaml";
                http = {
                  use_x_forwarded_for = true;
                  trusted_proxies = [
                    "0.0.0.0/0"
                    "::1"
                  ];
                };
                logger.default = "warning";
                lovelace.dashboards = lib.mapAttrs (url: dashboard: {
                  mode = "yaml";
                  # absolute store path: HA resolves it relative to configDir
                  filename = "${(pkgs.formats.yaml { }).generate "dashboard-${url}.yaml" {
                    inherit (dashboard) title views;
                  }}";
                  inherit (dashboard)
                    title
                    icon
                    show_in_sidebar
                    require_admin
                    ;
                }) cfg.dashboards;
              }
              cfg.settings
            ];

            # NixOS HA disables runtime pip installs (skipPip = true), so every
            # built-in integration configured via .storage/core.config_entries
            # must be declared here for its Python dependencies and helper binaries
            # (e.g. go2rtc, ping for wake_on_lan) to be bundled.
            extraComponents = [
              "analytics"
              "backup"
              "default_config"
              "esphome"
              "go2rtc"
              "google_translate"
              "isal"
              "matter"
              "met"
              "min_max"
              "mobile_app"
              "mqtt"
              "otbr"
              "radio_browser"
              "shopping_list"
              "sun"
              "systemmonitor"
              "thread"
              "wake_on_lan"
            ];

            customComponents = nixCustomComponents;

            # Extra Python packages in HA's environment:
            # - aiogithubapi: required by the existing custom_components/hacs install
            # - zlib-ng: faster compression backend used by HA
            extraPackages =
              ps: with ps; [
                aiogithubapi
                zlib-ng
              ];
          };

          # Prepare the bind-mounted config directory before home-assistant.service starts:
          # 1. Move pre-existing non-symlink directories for Nix-managed custom
          #    components aside so HA's preStart `ln -fns` does not fail with
          #    "cannot overwrite directory".
          # 2. Keep a copy of a hand-written configuration.yaml: HA's preStart
          #    replaces it with a symlink to the Nix-generated one.
          # 3. Ensure files under configDir are owned by hass:hass (the previous
          #    Docker container ran as root:root with 0600 files in .storage/).
          systemd.services.home-assistant-prepare = {
            description = "Prepare Home Assistant config directory for NixOS service";
            before = [ "home-assistant.service" ];
            serviceConfig = {
              Type = "oneshot";
            };
            script = ''
              backupDir="${configDir}/custom_components.pre-nix-backup"
              for domain in ${lib.escapeShellArgs nixCustomComponentDomains}; do
                target="${configDir}/custom_components/$domain"
                if [ -d "$target" ] && [ ! -L "$target" ]; then
                  mkdir -p "$backupDir"
                  rm -rf "$backupDir/$domain"
                  mv "$target" "$backupDir/$domain"
                fi
              done

              haConfig="${configDir}/configuration.yaml"
              if [ -f "$haConfig" ] && [ ! -L "$haConfig" ] && [ ! -e "$haConfig.pre-nix-backup" ]; then
                mv "$haConfig" "$haConfig.pre-nix-backup"
              fi

              ${pkgs.findutils}/bin/find "${configDir}" \
                \( ! -user hass -o ! -group hass \) \
                -exec ${pkgs.coreutils}/bin/chown -h hass:hass {} +
            '';
          };

          systemd.services.home-assistant = {
            requires = [ "home-assistant-prepare.service" ];
            after = [ "home-assistant-prepare.service" ];
          };
        };
    };

    extra.containers.${name} = {
      nginx = [
        {
          inherit port;
          name = "homeassistant";
          enable = true;
          gzip-bomb.enable = true;
        }
      ];
    };

    # Kept on the host rather than in a separate container because Thread (OTBR)
    # and Matter require direct L2/IPv6 multicast, Router Advertisements (RIO),
    # wpan0 routing, and mDNS on enp10s0, and HA's existing config entries already
    # point to 192.168.0.2:8081 (OTBR) and ws://192.168.0.2:5580/ws (Matter).
    services.openthread-border-router = {
      enable = true;
      web = {
        enable = false;
        listenAddress = "0.0.0.0";
      };
      radio = {
        device = "/dev/serial/by-id/usb-Espressif_USB_JTAG_serial_debug_unit_58:E6:C5:12:FA:E8-if00";
        baudRate = 460800;
        flowControl = false; # the guide says disable HW flow control for the C6
      };
      openFirewall = true;
      backboneInterfaces = [ "enp10s0" ];
      rest.listenAddress = "0.0.0.0";
    };

    services.matter-server = {
      enable = true;
      # Workaround for nixpkgs 26.11 python-cryptography rejecting malformed CSA DCL PAA certs
      # (extra NULL in TbsCertificate::signature_alg) with ValueError instead of warning.
      package = pkgs.python-matter-server.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          ./skip-invalid-paa-certs.patch
        ];
      });
      extraArgs = {
        "primary-interface" = "enp10s0";
      };
      openFirewall = true;
    };
  };
}
