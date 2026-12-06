{
  config,
  lib,
  rootDir,
  ...
}:
let
  cfg = config.extra.smartd;
  enabled = cfg.enable && (cfg.disks != { });
in
{
  options.extra.smartd = with lib; {
    enable = mkEnableOption "S.M.A.R.T. deamon";
    disks = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        "wwn-0x5000039b38d17cf2" = "Toshiba 10TB";
      };
      description = "Disks to monitor: /dev/disk/by-id name -> human-readable name (used in monitoring).";
    };
  };

  config.services.smartd = lib.mkIf enabled {
    enable = true;
    defaults = {
      # -n standby: don't poll disks that are spun down (hd-idle), CHECK POWER MODE won't wake them
      monitored = "-a -o on -s (S/../.././02|L/../../1/02) -n standby";
    };
    devices =
      let
        Disk = id: { device = "/dev/disk/by-id/${id}"; };
        Disks = builtins.attrNames cfg.disks;
      in
      builtins.map Disk Disks ++ [ ];

    notifications = {
      # test = true;
      mail = {
        sender = config.programs.msmtp.accounts.default.from;
        recipient = "admin@puyral.fr";
      };
    };
  };
}
