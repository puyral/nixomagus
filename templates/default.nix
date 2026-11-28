{
  ...
}:
{
  flake = {
    templates = {
      default = {
        path = ./default;
        description = "A default flake";
        welcomeText = "Welcome to this default flake";
      };
    };
      rust = {
        path = ./rust;
        description = "A default rust flake";
        welcomeText = ''
          Welcome to this default rust flake!
          Remember to edit the `Cargo.toml`!
        '';
      };
  };
}
