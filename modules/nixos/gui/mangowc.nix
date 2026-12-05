{
  config,
  lib,
  pkgs,
  pkgs-self,
  ...
}:

let
  cfg = config.extra.gui;
in
{
  imports = [ ];

  config = lib.mkIf (cfg.enable && cfg.mangowc) {

    programs.mango = {
      enable = true;
      package = pkgs-self.mango;
    };

    # nixpkgs' first-party `programs.mango` module (>= 26.11) no longer
    # enables the standalone Xwayland package like the old remote module from
    # the mango flake did; keep that behaviour for mangowc machines.
    programs.xwayland.enable = lib.mkDefault true;

    extra.gui.extraWlrInUse = [ "mango" ];

    environment.systemPackages = with pkgs; [
      slurp
      grim
    ];

    xdg.portal.wlr = {
      enable = true;
      settings = {
        screencast = {
          chooser_type = "simple";
          chooser_cmd = "${pkgs.slurp}/bin/slurp -f %o -or";
        };
      };
    };
  };
}
