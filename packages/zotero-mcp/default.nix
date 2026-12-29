{
  inputs',
  pkgs-unstable,
  ...
}:
# upstream's flake does not build against our nixpkgs, so patch two dependencies
let
  # mcp v2 breaks fastmcp-slim, same fix as nixpkgs' mcp-nixos
  py = pkgs-unstable.python3Packages.overrideScope (final: _: { mcp = final.mcp_1; });

  fixDependency =
    d:
    if d.pname or "" == "fastmcp" then
      py.fastmcp
    else if d.pname or "" == "pdf-inspector" then
      d.overridePythonAttrs (old: {
        nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs-unstable.pkg-config ];
        buildInputs = (old.buildInputs or [ ]) ++ [ pkgs-unstable.oniguruma ];
      })
    else
      d;
in
inputs'.zotero-mcp.packages.default.overridePythonAttrs (old: {
  # names the flake output
  pname = "zotero-mcp";
  dependencies =
    map fixDependency old.dependencies
    # the `all` extra of upstream's pyproject.toml, which its flake leaves out
    ++ (with py; [
      # semantic
      chromadb
      sentence-transformers
      openai
      google-genai
      tiktoken
      # semantic and pdf
      pymupdf
      # scite
      requests
    ]);
})
