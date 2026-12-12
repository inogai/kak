{
  description = "DevShell and isolated entrypoint for trying Kakoune";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/9a6cbf4722bdbbef65f9e0400452ca088e31dc4b";
  };

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      mkKakTry =
        pkgs:
        let
          defaultKakConfig = ./.kak;
        in
        pkgs.writeShellApplication {
          name = "kak-try";
          runtimeInputs = with pkgs; [
            kakoune
            kakoune-lsp
            kak-tree-sitter
            tmux
            fzf
            fd
            ripgrep
            bat
            yazi
            luajit
            go
            gopls
            nil
            lua-language-server
          ];

          text = ''
            set -euo pipefail

            if [ -d "$PWD/.kak" ]; then
              state_dir="$PWD/.sandbox"
              kak_cfg="$PWD/.kak"
            else
              state_dir="$PWD/.kak-sandbox"
              kak_cfg="${defaultKakConfig}"
            fi

            mkdir -p \
              "$state_dir/home" \
              "$state_dir/xdg/config" \
              "$state_dir/xdg/data" \
              "$state_dir/xdg/state" \
              "$state_dir/xdg/cache" \
              "$state_dir/tmux"
            chmod 700 "$state_dir/home" "$state_dir/tmux"

            export HOME="$state_dir/home"
            export XDG_CONFIG_HOME="$state_dir/xdg/config"
            export XDG_DATA_HOME="$state_dir/xdg/data"
            export XDG_STATE_HOME="$state_dir/xdg/state"
            export XDG_CACHE_HOME="$state_dir/xdg/cache"
            export KAKOUNE_CONFIG_DIR="$kak_cfg"
            export TMUX_TMPDIR="$state_dir/tmux"

            cat > "$state_dir/tmux/tmux.conf" <<'EOF'
            set -g default-terminal "tmux-256color"
            set -as terminal-features ",*:RGB"
            set -as terminal-features ",*:usstyle"
            set -g allow-passthrough all
            set -g escape-time 0
            set -g status off
            set -g popup-style "bg=#181818"
            set -g popup-border-style "fg=#181818,bg=#181818"
            set -g pane-border-style "fg=#444444,bg=#181818"
            set -g pane-active-border-style "fg=#444444,bg=#181818"
            set -g pane-border-status top-floating
            set -g pane-border-format " #[fg=#9d9d9d]#{pane_title}#[default] "
            EOF

            exec tmux -S "$state_dir/tmux/tmux.sock" -f "$state_dir/tmux/tmux.conf" new-session -A -s kak -- kak "$@"
          '';
        };
      mkArtideck =
        pkgs:
        pkgs.writeShellApplication {
          name = "artideck";
          runtimeInputs = [ pkgs.nodejs_22 ];
          text = ''
            set -euo pipefail
            export RYUGI_INSTALL_ROOT="''${RYUGI_INSTALL_ROOT:-$PWD/.sandbox/artideck}"
            export RYUGI_BIN_DIR="''${RYUGI_BIN_DIR:-$PWD/.sandbox/artideck/bin}"
            mkdir -p "$RYUGI_INSTALL_ROOT" "$RYUGI_BIN_DIR"
            exec npx --yes artideck "$@"
          '';
        };

      mkAdeck =
        pkgs:
        pkgs.writeShellApplication {
          name = "adeck";
          runtimeInputs = [ pkgs.nodejs_22 ];
          text = ''
            set -euo pipefail
            export RYUGI_INSTALL_ROOT="''${RYUGI_INSTALL_ROOT:-$PWD/.sandbox/artideck}"
            export RYUGI_BIN_DIR="''${RYUGI_BIN_DIR:-$PWD/.sandbox/artideck/bin}"
            mkdir -p "$RYUGI_INSTALL_ROOT" "$RYUGI_BIN_DIR"
            if [ -x "$RYUGI_BIN_DIR/adeck" ]; then
              exec "$RYUGI_BIN_DIR/adeck" "$@"
            fi
            exec npx --yes --package=artideck adeck "$@"
          '';
        };
      mkKakTest =
        pkgs:
        pkgs.writeShellApplication {
          name = "kak-test";
          runtimeInputs = with pkgs; [
            luajit
            kakoune
            kakoune-lsp
            kak-tree-sitter
            tmux
            fzf
            fd
            ripgrep
            bat
            yazi
          ];
          text = ''
            set -euo pipefail
            export KAK_REPO_ROOT="$PWD"
            exec luajit "$PWD/tests/run.lua" "$@"
          '';
        };
      mkKakBench =
        pkgs:
        pkgs.writeShellApplication {
          name = "kak-bench";
          runtimeInputs = with pkgs; [
            luajit
            kakoune
            gawk
            coreutils
          ];
          text = ''
            set -euo pipefail
            export KAK_REPO_ROOT="$PWD"
            exec luajit "$PWD/tests/bench.lua" "$@"
          '';
        };
      mkKakd =
        pkgs:
        pkgs.writeShellApplication {
          name = "kakd";
          runtimeInputs = with pkgs; [
            luajit
            coreutils
            findutils
            (mkKakTest pkgs)
            (mkKakBench pkgs)
          ];
          text = ''
            set -euo pipefail
            export KAK_REPO_ROOT="$PWD"
            exec luajit "$PWD/scripts/kakd.lua" "$@"
          '';
        };
      mkKakWatch =
        pkgs:
        pkgs.writeShellApplication {
          name = "kak-watch";
          runtimeInputs = [ (mkKakd pkgs) ];
          text = ''
            exec kakd "$@"
          '';
        };
    in
    {
      packages = forAllSystems (pkgs: {
        default = mkKakTry pkgs;
        kak-try = mkKakTry pkgs;
        kakd = mkKakd pkgs;
        kak-test = mkKakTest pkgs;
        kak-bench = mkKakBench pkgs;
      });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = "${mkKakTry pkgs}/bin/kak-try";
        };
        kakd = {
          type = "app";
          program = "${mkKakd pkgs}/bin/kakd";
        };
        kak-bench = {
          type = "app";
          program = "${mkKakBench pkgs}/bin/kak-bench";
        };
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            (mkKakTry pkgs)
            (mkKakTest pkgs)
            (mkKakBench pkgs)
            (mkKakd pkgs)
            (mkKakWatch pkgs)
            (mkAdeck pkgs)
            (mkArtideck pkgs)
            luajit
            nodejs_22
            kakoune
            kakoune-lsp
            kak-tree-sitter
            tmux
            fzf
            fd
            ripgrep
            bat
            yazi
            go
            gopls
            nil
            lua-language-server
          ];

          shellHook = ''
            export RYUGI_INSTALL_ROOT="$PWD/.sandbox/artideck"
            export RYUGI_BIN_DIR="$PWD/.sandbox/artideck/bin"
            mkdir -p "$RYUGI_INSTALL_ROOT" "$RYUGI_BIN_DIR"
            export PATH="$RYUGI_BIN_DIR:$PATH"
          '';
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
