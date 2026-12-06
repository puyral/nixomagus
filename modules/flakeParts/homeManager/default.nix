{
  lib,
  config,
  inputs,
  self,
  flake-parts-lib,
  ...
}:
let
  mk =
    computer: username:
    let
      inherit (computer) system users;
      inherit (self) rootDir;
      user = users.${username};
    in

    inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = import inputs.nixpkgs {
        inherit system;
        config = {
          allowUnfree = true;
          # nixpkgs 26.11 marks firefox-esr-140-bin (EOL) insecure; it is a
          # dependency of zotero (which needs a specific ESR build).
          permittedInsecurePackages = [ "firefox-esr-140-bin-unwrapped-140.17.0esr" ];
        };
      };
      extraSpecialArgs = self.lib.extraArgs computer;
      modules = with inputs; [
        self.homeModules.default
        sops-nix.homeManagerModules.sops
        (flake-parts-lib.importApply (rootDir + /users) { inherit user self; })
        {
          home.activation = {
            backupExtension = lib.mkBefore ''
              export HOME_MANAGER_BACKUP_EXT="bak"
            '';
          };
        }
        ({ mlib, ... }: {
          warnings = lib.optionals mlib.gitCryptLocked [
            "git-crypt: the repository is locked, syncthing device ids read as empty strings. Run `git crypt unlock` before deploying."
          ];
        })
      ];
    };

  genConfigs =
    with lib;
    computers:
    concatLists (
      mapAttrsToList (
        key: computer:
        map (username: {
          name = "${username}@${key}";
          value = mk computer username;
        }) (attrNames computer.users)
      ) (filterAttrs (_: c: c.homeManager.enable && !c.nixos.enable) computers)
    );

in

{
  flake.homeConfigurations = lib.listToAttrs (genConfigs config.computers);
}
