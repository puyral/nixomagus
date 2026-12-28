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

  # configuration.yaml bits generated from the declarative sensor options:
  # unset (null) metadata is dropped, the unique_id defaults to the sensor id.
  roundExpr =
    expr:
    if cfg.prometheus.round == null then
      expr
    else if cfg.prometheus.round == 0 then
      "round(${expr})"
    else
      "round(${expr}, 0.${lib.concatStrings (lib.genList (_: "0") (cfg.prometheus.round - 1))}1)";
  sensorEntry =
    id: s:
    lib.filterAttrs (_: v: v != null) s
    // {
      unique_id = if s.unique_id == null then id else s.unique_id;
    };
  promQueries = lib.mapAttrsToList (
    id: s: sensorEntry id s // { expr = roundExpr s.expr; }
  ) cfg.prometheusSensors;
  tmplSensors = lib.mapAttrsToList sensorEntry cfg.templateSensors;
  sensorConfig =
    lib.optionalAttrs (promQueries != [ ]) {
      sensor = [
        {
          platform = "prometheus_sensor";
          url = cfg.prometheus.url;
          scan_interval = cfg.prometheus.scanInterval;
          queries = promQueries;
        }
      ];
    }
    // lib.optionalAttrs (tmplSensors != [ ]) {
      template = [ { sensor = tmplSensors; } ];
    };
in
{
  imports = [ ./options.nix ];

  config = lib.mkIf cfg.enable {
    assertions = lib.optionals (cfg.prometheusSensors != { }) [
      {
        assertion = cfg.prometheus.url != null;
        message = "extra.homeassistant.prometheus.url is required when prometheusSensors is set";
      }
    ];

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
              # declarative sensors (see options.nix)
              sensorConfig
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
            ]
            ++ cfg.extraComponents;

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
      privateNetwork = false;
      nginx = [
        {
          inherit port;
          name = "homeassistant";
          enable = true;
          gzip-bomb.enable = true;
        }
      ];
    };

    # External Thread border routers advertise Thread OMR prefixes via IPv6
    # Router Advertisements (RIO) and Matter devices via mDNS on the primary
    # interface. Keep these active even when host OTBR (cfg.thread) is disabled.
    networking.firewall.interfaces = lib.mkIf cfg.matter.enable {
      ${cfg.matter.primaryInterface}.allowedUDPPorts = [ 5353 ];
    };
    boot.kernel.sysctl = lib.mkIf cfg.matter.enable {
      "net.ipv6.conf.${cfg.matter.primaryInterface}.accept_ra" = lib.mkDefault 2;
      "net.ipv6.conf.${cfg.matter.primaryInterface}.accept_ra_rt_info_max_plen" = lib.mkDefault 64;
    };

    # Kept on the host rather than in a separate container because Thread (OTBR)
    # and Matter require direct L2/IPv6 multicast, Router Advertisements (RIO),
    # wpan0 routing, and mDNS on the backbone interface.
    services.openthread-border-router = lib.mkIf cfg.thread.enable {
      enable = true;
      web = {
        enable = false;
        listenAddress = "0.0.0.0";
      };
      radio = {
        inherit (cfg.thread.radio) device baudRate flowControl;
      };
      openFirewall = true;
      backboneInterfaces = [ cfg.thread.backboneInterface ];
      rest.listenAddress = "0.0.0.0";
    };

    services.matter-server = lib.mkIf cfg.matter.enable {
      enable = true;
      # Workaround for nixpkgs 26.11 python-cryptography rejecting malformed CSA DCL PAA certs
      # (extra NULL in TbsCertificate::signature_alg) with ValueError instead of warning.
      package = pkgs.python-matter-server.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          ./skip-invalid-paa-certs.patch
        ];
      });
      extraArgs = {
        "primary-interface" = cfg.matter.primaryInterface;
      };
      openFirewall = true;
    };
  };
}
