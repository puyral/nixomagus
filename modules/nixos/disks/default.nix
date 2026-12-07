{ lib, config, ... }:
let
  disks = config.disks;
  smartdDisk = lib.filterAttrs (_: { registerToSMART, ... }: registerToSMART) disks;
in
{
  options.disks = lib.mkOption {
    type = with lib.types; attrsOf (submodule ./diskOptions.nix);
    default = { };
  };

  config.extra.smartd.disks = lib.mapAttrsToList (n: { path, ... }: path) smartdDisk;
}
