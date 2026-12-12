# kak-tree-sitter integration (syntax highlighting + structural text-objects)
# One-time guarded so :reload never re-initializes the daemon or duplicates hooks.

try %{
  declare-option -hidden bool treesitter_loaded true

  evaluate-commands %sh{
    command -v kak-tree-sitter >/dev/null 2>&1 || exit 0
    kak-tree-sitter -dks --init "$kak_session" --with-highlighting --with-text-objects
  }
}

define-command -override kts-sync -params 1.. -docstring 'Fetch/compile/install kak-tree-sitter grammars (e.g. :kts-sync go lua nix)' %{
  evaluate-commands %sh{
    if ! command -v ktsctl >/dev/null 2>&1; then
      printf "echo -markup '{Error}ktsctl not found in PATH'\n"
      exit 0
    fi
    (ktsctl sync "$@" >/dev/null 2>&1) </dev/null &
    printf "echo -markup '{Information}ktsctl sync started for: %s'\n" "$*"
  }
}
