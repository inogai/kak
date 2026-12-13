# kak-tree-sitter integration (syntax highlighting + structural text-objects)
# One-time guarded so :reload never re-initializes the daemon or duplicates hooks.
# Uses Nix-generated config.toml (source.local pointing to all Helix grammars + queries)
# when available, or falls back to local grammars if present.

try %{
  define-command -hidden treesitter-loaded-guard %{ nop }

  evaluate-commands %sh{
    command -v kak-tree-sitter >/dev/null 2>&1 || exit 0
    kts_cfg="${KAK_TREE_SITTER_CONFIG:-}"
    if [ -z "$kts_cfg" ] || [ ! -f "$kts_cfg" ]; then
      if [ "$(uname -s)" = "Darwin" ]; then
        kts_cfg="$HOME/Library/Application Support/kak-tree-sitter/config.toml"
      else
        kts_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/kak-tree-sitter/config.toml"
      fi
    fi
    if [ -f "$kts_cfg" ]; then
      kak-tree-sitter -dks --config "$kts_cfg" --init "$kak_session" --with-highlighting --with-text-objects
      printf 'define-command -override tree-sitter-user-after-highlighter %%{ colorscheme moegi }\n'
      exit 0
    fi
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
