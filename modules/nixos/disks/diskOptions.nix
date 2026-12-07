{
  lib,
  name,
  config,
  ...
}:
with lib;
let
  mkOptionalStr = mkOption {
    type = types.nullOr types.str;
    default = null;
  };

  mkNiceName = n: builtins.substring (lib.max 0 ((builtins.stringLength n) - 4)) 4 n;

in
{
  options = {
    registerToSMART = (mkEnableOption "S.M.A.R.T monitoring") // {
      default = true;
    };
    path = mkOption { type = types.path; };
    id = mkOption { type = types.str; };

    manufacturer = mkOptionalStr;
    friendlyName = mkOptionalStr;
    role = mkOptionalStr;
    other = mkOptionalStr;
    capacity = mkOption { type = types.str; };
  };

  config = {
    id = mkDefault name;
    path = mkDefault "/dev/disk/by-id/${config.id}";
    friendlyName = mkDefault (
      lib.concatStringsSep " " (
        lib.filter (x: x != null) [
          config.manufacturer
          config.capacity
          (mkNiceName config.id)
        ]
      )
    );
  };
}
