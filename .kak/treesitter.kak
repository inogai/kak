# kak-tree-sitter integration (syntax highlighting + structural text-objects)
# One-time guarded so :reload never re-initializes the daemon or duplicates hooks.
# Only enables --with-highlighting when compiled grammars actually exist in
# KTS's platform data dir (macOS: ~/Library/Application Support/kak-tree-sitter,
# Linux: $XDG_DATA_HOME/kak-tree-sitter) so Kakoune's built-in highlighters
# are never stripped when grammars are absent.

try %{
  declare-option -hidden bool treesitter_loaded true

  evaluate-commands %sh{
    command -v kak-tree-sitter >/dev/null 2>&1 || exit 0
    if [ "$(uname -s)" = "Darwin" ]; then
      kts_grammars="$HOME/Library/Application Support/kak-tree-sitter/grammars"
    else
      kts_grammars="${XDG_DATA_HOME:-$HOME/.local/share}/kak-tree-sitter/grammars"
    fi
    if [ -d "$kts_grammars" ] && [ -n "$(ls -A "$kts_grammars" 2>/dev/null)" ]; then
      kak-tree-sitter -dks --init "$kak_session" --with-highlighting --with-text-objects
      printf 'define-command -override tree-sitter-user-after-highlighter %%{ colorscheme moegi }\n'
    fi
  }
}

define-command -override kts-sync -params 1.. -docstring 'Fetch/compile/install kak-tree-sitter grammars (e.g. :kts-sync go lua nix)' %{
  evaluate-commands %sh{
    if ! command -v ktsctl >/dev/null 2>&1; then
      printf "echo -markup '{Error}ktsctl not found in PATH'\n"
      exit 0
    fi
    (ktsctl sync "$@" >/dev/null 2>&1) </dev/null &
    printf "echo -markup '{Information}ktsctl sync started for: %s (restart kak after sync to activate)'\n" "$*"
  }
}
