# kak-tree-sitter integration (syntax highlighting + structural text-objects)
# One-time guarded so :reload never re-initializes the daemon or duplicates hooks.
# Only enables --with-highlighting when compiled grammars actually exist in
# $XDG_DATA_HOME/kak-tree-sitter/grammars so Kakoune's built-in highlighters
# are never stripped for languages without an installed grammar.

try %{
  declare-option -hidden bool treesitter_loaded true

  evaluate-commands %sh{
    command -v kak-tree-sitter >/dev/null 2>&1 || exit 0
    kts_data="${XDG_DATA_HOME:-$HOME/.local/share}/kak-tree-sitter/grammars"
    if [ -d "$kts_data" ] && [ -n "$(ls -A "$kts_data" 2>/dev/null)" ]; then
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
