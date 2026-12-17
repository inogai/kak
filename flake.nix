{
  description = "kak-inogai — isolated Kakoune configuration and runtime";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/9a6cbf4722bdbbef65f9e0400452ca088e31dc4b";
  };

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      mkPkgs =
        pkgs:
        import ./nix/packages.nix {
          inherit pkgs;
          kakConfig = ./.kak;
        };
    in
    {
      packages = forAllSystems (
        pkgs:
        let
          p = mkPkgs pkgs;
        in
        {
          default = p.kak-inogai;
          kak-inogai = p.kak-inogai;
          kak = p.kak-inogai;
          kts-data = p.ktsData;
          bat-cache = p.batCache;
          kak-test = p.kak-test;
          kak-bench = p.kak-bench;
          kakd = p.kakd;
        }
      );

      overlays.default = final: _prev: {
        kak-inogai = (mkPkgs final).kak-inogai;
      };

      homeModules =
        let
          kakModule =
            {
              pkgs,
              lib,
              config,
              ...
            }:
            let
              cfg = config.programs.kak-inogai;
            in
            {
              options.programs.kak-inogai = {
                enable = lib.mkEnableOption "kak-inogai isolated Kakoune editor";
                defaultEditor = lib.mkOption {
                  type = lib.types.bool;
                  default = false;
                  description = "Set EDITOR and VISUAL to kak.";
                };
              };
              config = lib.mkIf cfg.enable {
                home.packages = [ (mkPkgs pkgs).kak-inogai ];
                home.sessionVariables = lib.mkIf cfg.defaultEditor {
                  EDITOR = "kak";
                  VISUAL = "kak";
                };
              };
            };
        in
        {
          default = kakModule;
          kak = kakModule;
        };

      apps = forAllSystems (
        pkgs:
        let
          p = mkPkgs pkgs;
          mkApp = drv: bin: {
            type = "app";
            program = "${drv}/bin/${bin}";
          };
        in
        {
          default = mkApp p.kak-inogai "kak-inogai";
          kak-inogai = mkApp p.kak-inogai "kak-inogai";
          kak = mkApp p.kak-inogai "kak";
          kak-test = mkApp p.kak-test "kak-test";
          kak-bench = mkApp p.kak-bench "kak-bench";
          kakd = mkApp p.kakd "kakd";
        }
      );

      devShells = forAllSystems (
        pkgs:
        let
          p = mkPkgs pkgs;
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              p.kak-inogai
              p.kak-test
              p.kak-bench
              p.kakd
              luajit
              kakoune
              kakoune-lsp
              p.ktsPkg
              p.yaziPkg
              tmux
              fzf
              fd
              ripgrep
              bat
              go
              gopls
              nil
              lua-language-server
            ];
            shellHook = ''
              export KAKOUNE_CONFIG_DIR="$PWD/.kak"
              export KAK_TREE_SITTER_DATA="${p.ktsData}"
              export KAK_TREE_SITTER_CONFIG="${p.ktsData}/config.toml"
              export BAT_CACHE_DIR="${p.batCache}"
              export BAT_THEME="moegi"
              export COLORTERM="''${COLORTERM:-truecolor}"
            '';
          };
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
