{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.extra.homeassistant;
  name = "homeassistant";
  port = 8123;
in
{
  imports = [ ./options.nix ];

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers.${name} = {
      image = "homeassistant/home-assistant:latest";
      volumes = [ "${config.params.locations.containers}/homeassistant:/config:rw" ];
      autoStart = true;
    };
    virtualisation.oci-containers.proxy.containers.${name} = {
      inherit port;
      gzip-bomb.enable = true;
    };
    # TODO: move to a container to free port 8081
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
      # also set the backbone interface to your NAS's LAN NIC (check option name)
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
    # services.home-assistant.extraComponents = [ "otbr" "thread" "matter" ];
  };

}
