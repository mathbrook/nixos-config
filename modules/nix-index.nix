{ inputs, ... }:
{
  # nix-index with a prebuilt database (refreshed with the flake input, so
  # there's no slow local `nix-index` run). Provides `nix-locate` and the
  # zsh command-not-found handler that suggests which package has a command.
  imports = [ inputs.nix-index-database.homeModules.nix-index ];

  programs.nix-index = {
    enable = true;
    enableZshIntegration = true;
  };

  # `, <cmd>` runs any command from nixpkgs without installing it.
  programs.nix-index-database.comma.enable = true;
}
