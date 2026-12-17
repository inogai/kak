{ pkgs, kakConfig }:
let
  ktsData = import ./kts-data.nix { inherit pkgs; };
  ktsPkg = pkgs.kak-tree-sitter-unwrapped or pkgs.kak-tree-sitter;
  yaziPkg = pkgs.yazi-unwrapped or pkgs.yazi;

  batCache = pkgs.runCommand "kak-bat-cache" { nativeBuildInputs = [ pkgs.bat ]; } ''
    mkdir -p "$TMPDIR/bat-cfg/themes" "$out"
    cp ${kakConfig}/bat/themes/moegi.tmTheme "$TMPDIR/bat-cfg/themes/moegi.tmTheme"
    bat cache --build --source "$TMPDIR/bat-cfg" --target "$out"
  '';

  kakInogaiBin = pkgs.writeShellApplication {
    name = "kak-inogai";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gawk
      gnugrep
      gnused
      gitMinimal
      kakoune
      kakoune-lsp
      ktsPkg
      yaziPkg
      fzf
      fd
      ripgrep
      bat
      luajit
      go
      gopls
      nil
      lua-language-server
    ];
    text = ''
      export KAKOUNE_CONFIG_DIR="''${KAKOUNE_CONFIG_DIR:-${kakConfig}}"
      export KAK_TREE_SITTER_DATA="${ktsData}"
      export KAK_TREE_SITTER_CONFIG="${ktsData}/config.toml"
      export BAT_CACHE_DIR="${batCache}"
      export BAT_THEME="moegi"
      export COLORTERM="''${COLORTERM:-truecolor}"
      exec "${pkgs.kakoune}/bin/kak" "$@"
    '';
  };

  kak-inogai = pkgs.runCommand "kak-inogai" { } ''
    mkdir -p "$out/bin"
    ln -s "${kakInogaiBin}/bin/kak-inogai" "$out/bin/kak-inogai"
    ln -s kak-inogai "$out/bin/kak"
  '';

  kak-test = pkgs.writeShellApplication {
    name = "kak-test";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gawk
      gnugrep
      gnused
      gitMinimal
      luajit
      kakoune
      kakoune-lsp
      ktsPkg
      yaziPkg
      tmux
      fzf
      fd
      ripgrep
      bat
    ];
    text = ''
      export KAK_REPO_ROOT="$PWD"
      export KAK_TREE_SITTER_DATA="${ktsData}"
      export KAK_TREE_SITTER_CONFIG="${ktsData}/config.toml"
      export BAT_CACHE_DIR="${batCache}"
      export BAT_THEME="moegi"
      export COLORTERM="''${COLORTERM:-truecolor}"
      exec luajit "$PWD/tests/run.lua" "$@"
    '';
  };

  kak-bench = pkgs.writeShellApplication {
    name = "kak-bench";
    runtimeInputs = with pkgs; [
      luajit
      kakoune
      gawk
      coreutils
    ];
    text = ''
      export KAK_REPO_ROOT="$PWD"
      exec luajit "$PWD/tests/bench.lua" "$@"
    '';
  };

  kakd = pkgs.writeShellApplication {
    name = "kakd";
    runtimeInputs = [
      pkgs.luajit
      pkgs.coreutils
      pkgs.findutils
      kak-test
      kak-bench
    ];
    text = ''
      export KAK_REPO_ROOT="$PWD"
      exec luajit "$PWD/scripts/kakd.lua" "$@"
    '';
  };
in
{
  inherit
    kak-inogai
    kak-test
    kak-bench
    kakd
    ktsData
    batCache
    ktsPkg
    yaziPkg
    ;
}
