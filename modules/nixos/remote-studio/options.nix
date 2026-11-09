{ lib, ... }:
{
  options.extra.remoteStudio = with lib; {
    enable = mkEnableOption "remote studio: a streamed mango session taking over the physical seat (see the module README)";

    user = mkOption {
      type = types.str;
      default = "simon";
      description = ''
        User the remote mango session runs as. The user must have a
        home-manager config with `extra.remoteStudio` (home-manager side) and
        `extra.mangowc` enabled.
      '';
    };

    vt = mkOption {
      type = types.int;
      default = 7;
      description = ''
        Virtual terminal the remote session takes over. It must be free:
        GDM owns tty1 and logind's AutoVT gettys own tty2..6, so 7 is a safe
        default.
      '';
    };
  };
}
