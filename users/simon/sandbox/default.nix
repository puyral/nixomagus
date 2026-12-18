{
  lib,
  pkgs,
  pkgs-unstable,
  pkgs-self,
  ...
}:
{
  home = {
    packages =
      (with pkgs; [ python3 ])
      ++ (with pkgs-unstable; [
        nodejs
        solidcraft
      ])
      ++ [
        pkgs-self.pi-subagent-control
        pkgs-self.git-worktree-hook-maker
        # Expose only the pi launcher on PATH, not the whole
        # ~/.pi/agent/bin directory (which also holds the jailed
        # find/grep shims). The wrapper execs the installer-managed
        # shim, so it stays in sync with pi updates.
        (pkgs.writeShellScriptBin "pi" ''
          exec "$HOME/.pi/agent/bin/pi" "$@"
        '')
      ];
    sessionPath = [ "$HOME/.npm-global/bin" ];
    sessionVariables = {
      CLAUDE_CODE_ATTRIBUTION_HEADER = 0;
      ANTHROPIC_CUSTOM_HEADERS = "User-Agent: claude-cli/2.1.280 (external, cli)";
    };

    file.".pi/agent/bin/find".source = lib.getExe pkgs-self.jailedFind;
    file.".pi/agent/bin/grep".source = lib.getExe pkgs-self.jailedGrep;
  };

  # Minimal home-manager config for the sandbox
  # imports = [ ./commun ]; # already imported by users/simon/default.nix
  extra = {
    jail.enable = true;

    # The grafanactl credentials are not encrypted to the sandbox-simon age
    # key (see .sops.yaml), so sops-nix fails to decrypt them here.
    grafanactl.enable = false;

    llm-clients = {
      enable = true;
    };
  };
  programs.git.settings = {
    safe.directory = lib.mkForce "/mnt/host";
  };
  programs.gh.enable = lib.mkForce false;

  programs.direnv.config = {
    whitelist.prefix = [
      "/home/simon/.pi-subagents"
      "/home/simon/extra-worktree"
    ];
  };

  services.pi-ops = {
    enable = false;
    direnv.enable = true;
    piHome = "/home/simon";
    port = 9456;
  };
}
