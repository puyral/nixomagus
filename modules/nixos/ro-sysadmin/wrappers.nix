{
  config,
  lib,
  pkgs,
  cfg,
}:
let
  mkWrapper =
    {
      name,
      summary,
      body,
    }:
    let
      privScript = pkgs.writeShellScript "${name}-priv" ''
        set -euo pipefail
        ${body}
      '';
      userShim = pkgs.writeShellScriptBin name ''
        exec /run/wrappers/bin/sudo -n ${privScript} "$@"
      '';
    in
    {
      inherit
        name
        summary
        privScript
        userShim
        ;
    };

  wrappers =
    lib.optional cfg.sudoWrappers.ss.enable (mkWrapper {
      name = "ro-ss";
      summary = "ro-ss [listen|all|summary] — inspect sockets with owning PIDs";
      body = ''
        case "''${1:-listen}" in
          listen)  exec ${pkgs.iproute2}/bin/ss -tulpn ;;
          all)     exec ${pkgs.iproute2}/bin/ss -tunap ;;
          summary) exec ${pkgs.iproute2}/bin/ss -s ;;
          *)
            echo "Usage: ro-ss [listen|all|summary]" >&2
            exit 2
            ;;
        esac
      '';
    })
    ++ lib.optional cfg.sudoWrappers.firewall.enable (mkWrapper {
      name = "ro-firewall";
      summary = "ro-firewall — dump active nftables/iptables ruleset";
      body = ''
        if [ "$#" -ne 0 ]; then
          echo "Usage: ro-firewall" >&2
          exit 2
        fi
        ${
          if config.networking.nftables.enable then
            ''
              exec ${pkgs.nftables}/bin/nft list ruleset
            ''
          else
            ''
              echo "=== IPv4 ==="
              ${pkgs.iptables}/bin/iptables -S
              echo "=== IPv6 ==="
              ${pkgs.iptables}/bin/ip6tables -S
            ''
        }
      '';
    })
    ++ lib.optional cfg.sudoWrappers.smartctl.enable (mkWrapper {
      name = "ro-smartctl";
      summary = "ro-smartctl [--scan | /dev/<disk>] — read SMART data without waking standby drives";
      body = ''
        if [ "$#" -eq 1 ] && [ "$1" = "--scan" ]; then
          exec ${pkgs.smartmontools}/bin/smartctl --scan
        fi
        if [ "$#" -ne 1 ]; then
          echo "Usage: ro-smartctl --scan | ro-smartctl /dev/<disk>" >&2
          exit 2
        fi
        dev="$1"
        case "$dev" in
          *..*)
            echo "Refusing path traversal: $dev" >&2
            exit 2
            ;;
        esac
        case "$dev" in
          /dev/sd[a-z]|/dev/sd[a-z][a-z]|/dev/nvme[0-9]n[0-9]|/dev/nvme[0-9][0-9]n[0-9]|/dev/vd[a-z]|/dev/disk/by-id/*|/dev/disk/by-path/*)
            ;;
          *)
            echo "Refusing unsupported device path: $dev" >&2
            exit 2
            ;;
        esac
        if [ ! -b "$dev" ]; then
          echo "Not a block device: $dev" >&2
          exit 2
        fi
        exec ${pkgs.smartmontools}/bin/smartctl -a -n standby -- "$dev"
      '';
    })
    ++ lib.optional cfg.sudoWrappers.docker.enable (mkWrapper {
      name = "ro-docker";
      summary = "ro-docker {ps|stats|images|network-ls|volume-ls|logs <name> [lines]} — read-only Docker status";
      body = ''
        docker="${config.virtualisation.docker.package}/bin/docker"
        cmd="''${1:-}"
        case "$cmd" in
          ps)         exec "$docker" ps -a ;;
          stats)      exec "$docker" stats --no-stream ;;
          images)     exec "$docker" images ;;
          network-ls) exec "$docker" network ls ;;
          volume-ls)  exec "$docker" volume ls ;;
          logs)
            if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
              echo "Usage: ro-docker logs <container> [tail-lines]" >&2
              exit 2
            fi
            name="$2"
            tail_lines="''${3:-200}"
            if [[ ! "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]]; then
              echo "Invalid container name: $name" >&2
              exit 2
            fi
            if [[ ! "$tail_lines" =~ ^[0-9]+$ ]]; then
              echo "Invalid tail line count: $tail_lines" >&2
              exit 2
            fi
            exec "$docker" logs --tail "$tail_lines" -- "$name"
            ;;
          *)
            echo "Usage: ro-docker {ps|stats|images|network-ls|volume-ls|logs <container> [tail-lines]}" >&2
            exit 2
            ;;
        esac
      '';
    })
    ++ lib.optional cfg.sudoWrappers.incus.enable (mkWrapper {
      name = "ro-incus";
      summary = "ro-incus {list|storage-list|network-list|info <instance>} — read-only Incus status";
      body = ''
        incus="${config.virtualisation.incus.package}/bin/incus"
        cmd="''${1:-}"
        case "$cmd" in
          list)         exec "$incus" list ;;
          storage-list) exec "$incus" storage list ;;
          network-list) exec "$incus" network list ;;
          info)
            if [ "$#" -ne 2 ]; then
              echo "Usage: ro-incus info <instance>" >&2
              exit 2
            fi
            name="$2"
            if [[ ! "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]*$ ]]; then
              echo "Invalid instance name: $name" >&2
              exit 2
            fi
            exec "$incus" info -- "$name"
            ;;
          *)
            echo "Usage: ro-incus {list|storage-list|network-list|info <instance>}" >&2
            exit 2
            ;;
        esac
      '';
    });

  helpText = lib.concatStringsSep "\n" (
    [
      "Read-only sysadmin account (${cfg.user})"
      ""
      "Privileged read-only wrappers (via sudo):"
    ]
    ++ (
      if wrappers == [ ] then
        [ "  (none enabled)" ]
      else
        map (w: "  ${w.summary}") wrappers
    )
    ++ [
      ""
      "Standard unprivileged diagnostics available:"
      "  journalctl / journalctl -k   System & kernel logs (via systemd-journal)"
      "  systemctl status / --failed  Systemd unit inspection"
      "  zpool status / zfs list      ZFS pool & dataset status (if ZFS is installed)"
      "  ip / ss / dig / ethtool      Networking inspection"
      "  htop / iostat / mpstat / df  CPU, memory, I/O, and disk usage"
      "  sensors / lspci / lsusb      Hardware & thermals"
      "  nixos-version / nix-store    NixOS generation & store queries"
    ]
  );

  helpPkg = pkgs.writeShellScriptBin "ro-help" ''
    cat <<'EOF'
    ${helpText}
    EOF
  '';
in
{
  inherit wrappers helpPkg;
}
