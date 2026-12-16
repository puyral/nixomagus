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
    computer:
    let
      inherit (computer) system users;
      inherit (self) rootDir;
      specialArgs = self.lib.extraArgs computer;

      homes = {
        home-manager = {
          backupFileExtension = "bak";
          useGlobalPkgs = true;
          useUserPackages = true;
          extraSpecialArgs = specialArgs;
          sharedModules = [
            self.homeModules.default
            inputs.sops-nix.homeManagerModules.sops
          ];
          users = lib.mapAttrs (
            _: user: (flake-parts-lib.importApply (rootDir + /users) { inherit user self; })
          ) users;
        };
      };

    in

    inputs.nixpkgs.lib.nixosSystem {
      inherit system specialArgs;
      modules = [
        inputs.simple-nixos-mailserver.nixosModules.mailserver
        inputs.sops-nix.nixosModules.sops
        inputs.home-manager.nixosModules.home-manager

        self.nixosModules.default

        (rootDir + /registeries.nix)
        (rootDir + /configuration/commun)
        (rootDir + /configuration + "/${computer.name}")

        homes
        ({ mlib, ... }: {
          warnings = lib.optionals mlib.gitCryptLocked [
            "git-crypt: the repository is locked, syncthing device ids read as empty strings. Run `git crypt unlock` before deploying."
          ];
        })
      ]
      ++ (lib.optional computer.disko inputs.disko.nixosModules.disko);
    };
in

{
  flake.nixosConfigurations =
    with lib;
    (mapAttrs (_: v: mk v)) (filterAttrs (_: c: c.nixos.enable) config.computers);
}
