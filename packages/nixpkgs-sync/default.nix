{
  writeShellApplication,
  jq,
  coreutils,
  replaceVars,
  nixpkgsTable,
  ...
}:
writeShellApplication {
  name = "nixpkgs-sync";
  runtimeInputs = [
    jq
    coreutils
  ];
  text = builtins.readFile (
    replaceVars ./script.sh {
      nixpkgsTable = builtins.toJSON nixpkgsTable;
    }
  );
}
