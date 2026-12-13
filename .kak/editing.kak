# Core daily-driver editing ergonomics:
# - autoreload yes (seamless with external tools & coding agents)
# - system clipboard sync (pbcopy/pbpaste on macOS, win32yank/wl-copy/xclip, OSC52 over SSH)
# - gc / gC commenting, Tab/S-Tab completion cycling, per-language indent + soft-tabs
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
hook -group lang-indent global WinSetOption filetype=(rust|python|c|cpp|roc) %{
  set-option buffer indentwidth 4
  set-option buffer tabstop 4
}

# Soft tabs in Insert mode whenever indentwidth > 0 (keeps real tabs for Go where indentwidth=0)
remove-hooks global soft-tabs
hook -group soft-tabs global WinSetOption indentwidth=[1-9].* %{
  remove-hooks window soft-tabs-insert
  hook window -group soft-tabs-insert InsertChar \t %{
    execute-keys -draft 'h@'
  }
}
hook -group soft-tabs global WinSetOption indentwidth=0 %{
  remove-hooks window soft-tabs-insert
}

# System clipboard sync on yank/delete/change + explicit clipboard paste
# (SSH: OSC52 w/ tmux passthrough; local: pbcopy/win32yank/wl-copy/xclip, OSC52 fallback)
remove-hooks global sys-clipboard
hook -group sys-clipboard global NormalKey y|d|c %{
  nop %sh{
    : "${kak_main_reg_dquote:-}" \
      "${kak_client_env_TTY:-}" \
      "${kak_client_env_TMUX:-}" \
      "${kak_client_env_TMUX_PANE:-}" \
      "${kak_client_env_SSH_TTY:-}" \
      "${kak_client_env_SSH_CONNECTION:-}" \
      "${kak_client_env_SSH_CLIENT:-}" \
      "${kak_client_env_WAYLAND_DISPLAY:-}" \
      "${kak_client_env_DISPLAY:-}" \
      "${kak_client_env_WSL_DISTRO_NAME:-}" \
      "${kak_client_env_WSL_INTEROP:-}"
    (luajit "$kak_config/lua/clipboard.lua" copy) >/dev/null 2>&1 </dev/null &
  }
}

# In Kakoune: <a-!> appends after selection, ! inserts before selection
define-command -override clipboard-paste-after -docstring 'Paste after cursor from system clipboard' %{
  execute-keys '<a-!>luajit "$kak_config/lua/clipboard.lua" paste<ret>'
}

define-command -override clipboard-paste-before -docstring 'Paste before cursor from system clipboard' %{
  execute-keys '!luajit "$kak_config/lua/clipboard.lua" paste<ret>'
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

# Lightweight auto-pairs (zero-spawn pure Kakoune: pair, overtype skip, empty-pair backspace)
remove-hooks global auto-pairs
remove-hooks global auto-pairs-squote
# Openers: pair when next char is whitespace, closer, newline, or punctuation
hook -group auto-pairs global InsertChar '\(' %@ try %! execute-keys -draft '<a-k>[\s\)\]\}\n,;:]<ret>'; execute-keys ')<left>' ! @
hook -group auto-pairs global InsertChar '\[' %@ try %! execute-keys -draft '<a-k>[\s\)\]\}\n,;:]<ret>'; execute-keys ']<left>' ! @
hook -group auto-pairs global InsertChar '\{' %@ try %! execute-keys -draft '<a-k>[\s\)\]\}\n,;:]<ret>'; execute-keys '}<left>' ! @
# Closers: skip over matching closer already under cursor (e.g. typing } inside {} -> {})
hook -group auto-pairs global InsertChar '\)' %@ try %! execute-keys -draft '<a-k>\)<ret>'; execute-keys '<del>' ! @
hook -group auto-pairs global InsertChar '\]' %@ try %! execute-keys -draft '<a-k>\]<ret>'; execute-keys '<del>' ! @
hook -group auto-pairs global InsertChar '\}' %@ try %! execute-keys -draft '<a-k>\}<ret>'; execute-keys '<del>' ! @
# Quotes: skip over existing quote, otherwise pair unless preceded by word/quote/backslash
hook -group auto-pairs global InsertChar '"' %@ try %! execute-keys -draft '<a-k>"<ret>'; execute-keys '<del>' ! catch %! try %~ execute-keys -draft '<a-k>[\s\)\]\}\n,;:]<ret>'; execute-keys -draft 'h<a-h><a-K>[\w"\\]"\z<ret>'; execute-keys '"<left>' ~ ! @
# Single-quote auto-pair (window-scoped so Rust disables it for lifetimes like 'a)
hook -group auto-pairs global WinCreate .* %#
  hook window -group auto-pairs-squote InsertChar "'" %@ try %! execute-keys -draft %^<a-k>'<ret>^; execute-keys '<del>' ! catch %! try %~ execute-keys -draft '<a-k>[\s\)\]\}\n,;:]<ret>'; execute-keys -draft %^h<a-h><a-K>[\w'\\]'\z<ret>^; execute-keys %^'<left>^ ~ ! @
#
hook -group auto-pairs global WinSetOption filetype=rust %{
  remove-hooks window auto-pairs-squote
}
# Backspace inside an empty pair deletes the matching closer too
hook -group auto-pairs global InsertDelete '\(' %@ try %! execute-keys -draft '<a-k>\)<ret>'; execute-keys '<del>' ! @
hook -group auto-pairs global InsertDelete '\[' %@ try %! execute-keys -draft '<a-k>\]<ret>'; execute-keys '<del>' ! @
hook -group auto-pairs global InsertDelete '\{' %@ try %! execute-keys -draft '<a-k>\}<ret>'; execute-keys '<del>' ! @
hook -group auto-pairs global InsertDelete '"'  %@ try %! execute-keys -draft '<a-k>"<ret>'; execute-keys '<del>' ! @
hook -group auto-pairs global InsertDelete "'"  %@ try %! execute-keys -draft %^<a-k>'<ret>^; execute-keys '<del>' ! @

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
