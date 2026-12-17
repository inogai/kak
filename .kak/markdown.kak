# Markdown editing ergonomics: smart list & blockquote newline continuation/exit.
# Replaces built-in markdown-insert/markdown-indent hooks with list-aware <ret>:
# - continues bullets (-, *, +), checkboxes (- [x] -> - [ ]), ordered lists (1. -> 2.), and blockquotes (>)
# - pressing <ret> on an empty list/blockquote item clears the marker and exits cleanly

define-command -override -hidden markdown-smart-newline %{
  try %{
    evaluate-commands -draft -itersel %{
      execute-keys 'kx'
      evaluate-commands %sh{
        : "${kak_selection:-}"
        luajit "$kak_config/lua/markdown.lua"
      }
    }
  }
}

remove-hooks global markdown-smart-nl
hook -group markdown-smart-nl global WinSetOption filetype=markdown %{
  remove-hooks window markdown-insert
  remove-hooks window markdown-indent
  hook window -group markdown-smart-nl-win InsertChar \n %{ markdown-smart-newline }
  hook -once -always window WinSetOption filetype=.* %{
    remove-hooks window markdown-smart-nl-win
  }
}
