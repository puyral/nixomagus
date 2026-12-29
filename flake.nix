{
  description = "Nix configuration";

  inputs = {
    ########################
    ####### nixpkgs ########
    ########################

    nixpkgs-stable.url = "nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "nixpkgs/nixos-unstable";
    # Pinned to the last nixpkgs-unstable snapshot before the nodejs 26.9.0 test-suite
    # breakage (nixpkgs#564449 / nodejs#66104). Node-based packages (llama-cpp-vulkan, ...)
    # resolve from here so they keep coming from the binary cache while upstream fixes nodejs.
    # nixpkgs-node.url = "github:NixOS/nixpkgs/ef34387ddd751e1ab8857adf4676492d32eb24ec";
    # Pinned to a nixpkgs snapshot whose llama-cpp is still v0.6.0: the last
    # ggml-cuda API Strata's MMQ kernels compile against (v0.8.0 split the
    # per-arch mmq config tables and widened the config types, breaking it).
    nixpkgs-strata.url = "github:NixOS/nixpkgs/02c087f3fe673c9e317f206a627cb6b910336dbe";
    nixpkgs.follows = "nixpkgs-stable";

    #######################
    ####### modules #######
    #######################

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    simple-nixos-mailserver = {
      url = "gitlab:simple-nixos-mailserver/nixos-mailserver/nixos-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    disko = {
      url = "github:nix-community/disko/v1.13.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ######################
    ###### packages ######
    ######################

    darktable-jpeg-sync = {
      url = "github:puyral/darktable-jpeg-sync";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        treefmt-nix.follows = "treefmt-nix";
        flake-utils.follows = "flake-utils";
      };
    };

    paperless-ai-src = {
      url = "github:clusterzx/paperless-ai";
      flake = false;
    };

    squirrel-prover-src = {
      # url = "github:squirrel-prover/squirrel-prover/1ce3981473e9bec7ca36205dd77fcd0941b84728";
      url = "github:squirrel-prover/squirrel-prover/ebef0aca4f668b3b6c8e8e2796e59a16e7e50c9c";
      flake = false;
    };

    lean-lsp-mcp = {
      url = "github:oOo0oOo/lean-lsp-mcp/v0.31.0";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-utils.follows = "flake-utils";
      };
    };

    # v0.18.1 and v0.18.2 were pushed from a compromised upstream account and
    # ran a downloaded binary; review the diff before bumping.
    zotero-mcp = {
      url = "github:54yyyu/zotero-mcp/v0.18.0";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    isw-src = {
      url = "github:YoyPa/isw";
      flake = false;
    };

    surface-dtx-daemon-src = {
      url = "github:linux-surface/surface-dtx-daemon/v0.3.12-1";
      flake = false;
    };

    lspranto = {
      url = "github:puyral/lspranto";
      inputs = {
        nixpkgs.follows = "nixpkgs-unstable"; # using "nixpkgs" crashes
        flake-parts.follows = "flake-parts";
        treefmt-nix.follows = "treefmt-nix";
        rust-flake.follows = "rust-flake";
      };
    };

    mango = {
      url = "github:mangowm/mango/0.15.5";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-parts.follows = "flake-parts";
        scenefx.inputs.flake-utils.follows = "flake-utils";
      };
    };

    waybar = {
      url = "github:Alexays/Waybar";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };

    "audio.cpp" = {
      url = "github:0xShug0/audio.cpp";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };

    pi-subagent-control = {
      url = "git+https://git.puyral.fr/personal/pi-subagent-control";
      inputs = {
        nixpkgs.follows = "nixpkgs-unstable";
        flake-parts.follows = "flake-parts";
        treefmt-nix.follows = "treefmt-nix";
        rust-flake.follows = "rust-flake";
      };
    };

    pi-ops = {
      url = "git+https://git.puyral.fr/personal/pi-ops.git?ref=nixify";
      inputs = {
        nixpkgs.follows = "nixpkgs-unstable";
        flake-parts.follows = "flake-parts";
        home-manager.follows = "home-manager";
      };
    };

    git-worktree-hook-maker = {
      url = "git+https://git.puyral.fr/personal/git-worktree-hook-maker.git";
      inputs = {
        nixpkgs.follows = "nixpkgs-unstable";
        flake-parts.follows = "flake-parts";
        rust-flake.follows = "rust-flake";
        treefmt-nix.follows = "treefmt-nix";
      };
    };

    scd = {
      url = "git+https://git.puyral.fr/personal/scd.git";
      inputs = {
        nixpkgs.follows = "nixpkgs-unstable";
        flake-parts.follows = "flake-parts";
        rust-flake.follows = "rust-flake";
        treefmt-nix.follows = "treefmt-nix";
      };
    };

    strata-src = {
      url = "github:Niko1221/Strata/v0.2.9";
      flake = false;
    };

    #######################
    ######## utils ########
    #######################

    systems.url = "github:nix-systems/default";
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    rust-flake = {
      url = "github:juspay/rust-flake";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (attrs: {
      imports = [
        inputs.home-manager.flakeModules.home-manager
        ./computers.nix
        ./fmt.nix
        ./packages
        ./devShells
        ./templates
        ./modules
      ];

      systems = [ "x86_64-linux" ];

      flake = {
        rootDir = ./.;

        nixpkgs-variants = with inputs; {
          pkgs-base = nixpkgs;
          pkgs-stable = nixpkgs-stable;
          pkgs-unstable = nixpkgs-unstable;
          # pkgs-kernel = nixpkgs-kernel;
        };
      };
    });
}
