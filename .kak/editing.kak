# Core daily-driver editing ergonomics:
# - autoreload yes (seamless with external tools & coding agents)
# - system clipboard sync (pbcopy/pbpaste on macOS, wl-copy/xclip fallback)
# - gc / gC commenting, Tab/S-Tab completion cycling, per-language indent
# - lightweight auto-pairs, [ / ] navigation (buffers, diagnostics, git hunks)

set-option global autoreload yes

# Per-language indentation defaults
remove-hooks global lang-indent
hook -group lang-indent global WinSetOption filetype=go %{
  set-option buffer indentwidth 0
  set-option buffer tabstop 4
}
hook -group lang-indent global WinSetOption filetype=(nix|lua|yaml|json|html|css|javascript|typescript|markdown|kak|sh) %{
  set-option buffer indentwidth 2
  set-option buffer tabstop 2
}
hook -group lang-indent global WinSetOption filetype=(rust|python|c|cpp) %{
  set-option buffer indentwidth 4
  set-option buffer tabstop 4
}

# System clipboard sync on yank/delete/change + explicit clipboard paste
remove-hooks global sys-clipboard
hook -group sys-clipboard global NormalKey y|d|c %{
  nop %sh{
    (
      if command -v pbcopy >/dev/null 2>&1; then
        printf '%s' "$kak_main_reg_dquote" | pbcopy
      elif command -v wl-copy >/dev/null 2>&1; then
        printf '%s' "$kak_main_reg_dquote" | wl-copy
      elif command -v xclip >/dev/null 2>&1; then
        printf '%s' "$kak_main_reg_dquote" | xclip -selection clipboard
      fi
    ) >/dev/null 2>&1 </dev/null &
  }
}

define-command -override clipboard-paste-after -docstring 'Paste after cursor from system clipboard' %{
  execute-keys '!if command -v pbpaste >/dev/null 2>&1; then pbpaste; elif command -v wl-paste >/dev/null 2>&1; then wl-paste -n; elif command -v xclip >/dev/null 2>&1; then xclip -o -selection clipboard; fi<ret>'
}

define-command -override clipboard-paste-before -docstring 'Paste before cursor from system clipboard' %{
  execute-keys '<a-!>if command -v pbpaste >/dev/null 2>&1; then pbpaste; elif command -v wl-paste >/dev/null 2>&1; then wl-paste -n; elif command -v xclip >/dev/null 2>&1; then xclip -o -selection clipboard; fi<ret>'
}

# Tab / Shift-Tab cycles completion candidates in Insert mode
remove-hooks global tab-complete
hook -group tab-complete global InsertCompletionShow .* %{
  try %{
    execute-keys -draft 'h<a-K>\h<ret>'
    map window insert <tab> <c-n>
    map window insert <s-tab> <c-p>
    hook -once -always window InsertCompletionHide .* %{
      unmap window insert <tab> <c-n>
      unmap window insert <s-tab> <c-p>
    }
  }
}

# Lightweight auto-pairs (zero-spawn pure Kakoune; only before whitespace/closer/EOL)
remove-hooks global auto-pairs
hook -group auto-pairs global InsertChar '\(' %@ try %! execute-keys -draft 'l<a-k>[\s\)\]\}\n]<ret>'; execute-keys ')<left>' ! @
hook -group auto-pairs global InsertChar '\[' %@ try %! execute-keys -draft 'l<a-k>[\s\)\]\}\n]<ret>'; execute-keys ']<left>' ! @
hook -group auto-pairs global InsertChar '\{' %@ try %! execute-keys -draft 'l<a-k>[\s\)\]\}\n]<ret>'; execute-keys '}<left>' ! @
hook -group auto-pairs global InsertChar '"'  %@ try %! execute-keys -draft 'l<a-k>[\s\)\]\}\n]<ret>'; execute-keys '"<left>' ! @

# Commenting (gc / gC in goto mode, matching Neovim/Helix muscle memory)
map global goto c '<esc>: comment-line<ret>' -docstring 'comment line'
map global goto C '<esc>: comment-block<ret>' -docstring 'comment block'

# Bracket navigation modes ([ / ])
try %{ declare-user-mode bracket-prev }
try %{ declare-user-mode bracket-next }
map global normal '[' ': enter-user-mode bracket-prev<ret>' -docstring 'previous...'
map global normal ']' ': enter-user-mode bracket-next<ret>' -docstring 'next...'

map global bracket-prev b ': buffer-previous<ret>' -docstring 'previous buffer'
map global bracket-next b ': buffer-next<ret>' -docstring 'next buffer'
map global bracket-prev d ': lsp-find-error --previous<ret>' -docstring 'previous diagnostic'
map global bracket-next d ': lsp-find-error<ret>' -docstring 'next diagnostic'

# Quick save & buffer close
map global user w ': write<ret>' -docstring 'save buffer'
map global user q ': delete-buffer<ret>' -docstring 'close buffer'
map global user p ': clipboard-paste-after<ret>' -docstring 'paste clipboard'
map global user P ': clipboard-paste-before<ret>' -docstring 'paste clipboard before'
