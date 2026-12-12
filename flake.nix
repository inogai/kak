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

      mkKtsData =
        pkgs:
        let
          helixRuntime = pkgs.helix.runtime or "${pkgs.helix}/lib/runtime";
        in
        pkgs.runCommand "kak-tree-sitter-data" { } ''
          mkdir -p "$out/grammars" "$out/queries"

          # Symlink all Helix-compiled, ABI-matched grammars into KTS layout:
          #   grammars/<lang>/<lang>.so
          for so in ${helixRuntime}/grammars/*.so; do
            lang="$(basename "$so" .so)"
            mkdir -p "$out/grammars/$lang"
            ln -s "$so" "$out/grammars/$lang/$lang.so"
          done

          # Symlink all Helix queries into KTS layout:
          #   queries/<lang>/*.scm
          for qdir in ${helixRuntime}/queries/*; do
            [ -d "$qdir" ] || continue
            lang="$(basename "$qdir")"
            ln -s "$qdir" "$out/queries/$lang"
          done

          # Map naming differences between KTS default-config and Helix runtime
          alias_lang() {
            kts_name="$1"
            hx_grammar="$2"
            hx_query="$3"
            if [ -e "${helixRuntime}/grammars/$hx_grammar.so" ] && [ ! -e "$out/grammars/$kts_name" ]; then
              mkdir -p "$out/grammars/$kts_name"
              ln -s "${helixRuntime}/grammars/$hx_grammar.so" "$out/grammars/$kts_name/$kts_name.so"
            fi
            if [ -d "${helixRuntime}/queries/$hx_query" ] && [ ! -e "$out/queries/$kts_name" ]; then
              ln -s "${helixRuntime}/queries/$hx_query" "$out/queries/$kts_name"
            fi
          }
          alias_lang csharp c-sharp c-sharp
          alias_lang git-commit gitcommit git-commit
          alias_lang ocaml-interface ocaml_interface ocaml-interface
          alias_lang markdown.inline markdown_inline markdown.inline
        '';

      mkKakTry =
        pkgs:
        let
          defaultKakConfig = ./.kak;
          ktsData = mkKtsData pkgs;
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
              "$state_dir/xdg/data/kak-tree-sitter" \
              "$state_dir/home/Library/Application Support/kak-tree-sitter" \
              "$state_dir/xdg/state" \
              "$state_dir/xdg/cache" \
              "$state_dir/tmux"
            chmod 700 "$state_dir/home" "$state_dir/tmux"

            # Wire Nix-built grammars + Helix queries for both Linux (XDG) and macOS (Application Support)
            ln -sfn "${ktsData}/grammars" "$state_dir/xdg/data/kak-tree-sitter/grammars"
            ln -sfn "${ktsData}/queries" "$state_dir/xdg/data/kak-tree-sitter/queries"
            ln -sfn "${ktsData}/grammars" "$state_dir/home/Library/Application Support/kak-tree-sitter/grammars"
            ln -sfn "${ktsData}/queries" "$state_dir/home/Library/Application Support/kak-tree-sitter/queries"

            export HOME="$state_dir/home"
            export XDG_CONFIG_HOME="$state_dir/xdg/config"
            export XDG_DATA_HOME="$state_dir/xdg/data"
            export XDG_STATE_HOME="$state_dir/xdg/state"
            export XDG_CACHE_HOME="$state_dir/xdg/cache"
            export KAKOUNE_CONFIG_DIR="$kak_cfg"
            export KAK_TREE_SITTER_DATA="${ktsData}"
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
            export KAK_TREE_SITTER_DATA="${mkKtsData pkgs}"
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
        kts-data = mkKtsData pkgs;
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
            export KAK_TREE_SITTER_DATA="${mkKtsData pkgs}"
            mkdir -p "$RYUGI_INSTALL_ROOT" "$RYUGI_BIN_DIR"
            export PATH="$RYUGI_BIN_DIR:$PATH"
          '';
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
