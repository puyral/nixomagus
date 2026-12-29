{
  inputs,
  ...
}:
{
  imports = [ ./squirrel ];
  perSystem =
    {
      inputs',
      pkgs,
      lib,
      ...
    }:
    let
      mkPkgs =
        file:
        let
          p = pkgs.callPackage file pkgsInputs;
        in
        {
          name = p.pname or p.name;
          value = p;
        };
      pkgs-unstable = inputs'.nixpkgs-unstable.legacyPackages;
      pkgs-strata = inputs'.nixpkgs-strata.legacyPackages;

      # Which nixpkgs revision(s) this machine runs: the locked revisions of
      # this flake's own nixpkgs-* inputs, baked into nixpkgs-sync at build
      # time so the tool matches the system generation it was built for.
      nixpkgsTable = lib.mapAttrs (_: i: {
        rev = if i ? rev then i.rev else (if i ? lockedRev then i.lockedRev else null);
        lastModified = if i ? lastModified then i.lastModified else null;
      }) (lib.filterAttrs (n: _: lib.strings.hasInfix "nixpkgs" n) inputs);

      packages = [
        ./generate-jpgs
        ./paperless-ai
        ./rebuild
        ./awww-change-wp
        ./wandarr
        ./probe-rs-udev
        ./rnote
        ./isw
        ./kavita
        ./surface-dtx-daemon
        ./mango
        ./gzip-bomb
        ./tea-transfer
        ./print-path
        ./nixpkgs-sync
        ./silverbullet
        ./bgutil-ytdlp-pot-provider-server
        ./strata
        ./darktableAiAmd
      ];

      pkgsInputs = inputs // {
        inherit
          pkgs-unstable
          pkgs-strata
          inputs'
          nixpkgsTable
          ;
      };

      mainPkgs =
        with builtins;
        with pkgs;
        (callPackages ./notify-done pkgsInputs)
        // (callPackages ./jailed-coreutils pkgsInputs)
        // (callPackages ./jailed-git pkgsInputs)
        // listToAttrs (map mkPkgs packages);

      re-exports =
        with inputs';
        with builtins;
        let
          mkReexport = n: inputs'."${n}".packages.default;
          mkReexports =
            l:
            listToAttrs (
              map (name: {
                inherit name;
                value = mkReexport name;
              }) l
            );
        in
        (mkReexports [
          "sops-nix"
          "darktable-jpeg-sync"
          "lean-lsp-mcp"
          "waybar"
          "lspranto"
          "pi-subagent-control"
          "git-worktree-hook-maker"
          "scd"
        ])
        // {
          zotero-mcp = pkgs.callPackage ./zotero-mcp pkgsInputs;
        }
        // (with inputs'."audio.cpp".packages; {
          audio-cpp-cpu = cpu;
          audio-cpp-vulkan = vulkan;
          audio-cpp-amd = rocm;
        });
    in
    {

      packages = mainPkgs // re-exports;
    };
}
