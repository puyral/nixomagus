{ config, lib, ... }:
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

    webUiHosts = mkOption {
      type = types.listOf types.str;
      default = [ config.networking.hostName ];
      defaultText = literalExpression "[ config.networking.hostName ]";
      example = [ "100.64.0.7" ];
      description = ''
        Host names/addresses the sunshine web UI is opened as from other
        machines (`https://<host>:47990`). Sunshine's CSRF protection rejects
        any other origin (localhost always works).
      '';
    };

    passwordless = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Allow `user` to start/stop the session without a password (polkit),
        so a client can start it over SSH non-interactively.
      '';
    };

    vt = mkOption {
      type = types.int;
      default = 7;
      description = ''
        Virtual terminal the remote session takes over. It must be free:
        GDM's greeter and local sessions use the low VTs (as do logind's
        AutoVT gettys, tty2..6), so 7 is a safe default.
      '';
    };
  };
}
