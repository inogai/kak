# Live Git Gutter (left-margin indicators) and [h / ]h hunk navigation
# Diffs live unsaved buffer content against Git index and locks gutter width to 1 column.

try %{ declare-option -hidden line-specs git_gutter_flags }
try %{ declare-option -hidden int-list git_gutter_hunks }
try %{ declare-option -hidden int git_gutter_ts -1 }
set-option global git_gutter_flags 0 '1|{LineNumbers} '

add-highlighter -override global/git-gutter flag-lines LineNumbers git_gutter_flags

define-command -override -hidden git-gutter-update %{
  evaluate-commands %sh{
    [ -f "$kak_buffile" ] || exit 0
    [ "$kak_opt_git_gutter_ts" = "$kak_timestamp" ] && exit 0
    echo "git-gutter-update-run"
  }
}

define-command -override -hidden git-gutter-update-force %{
  evaluate-commands %sh{
    [ -f "$kak_buffile" ] || exit 0
    echo "git-gutter-update-run"
  }
}

define-command -override -hidden git-gutter-update-run %{
  evaluate-commands -draft %{
    execute-keys '%<a-|>luajit "$kak_config/lua/git_gutter.lua" update-kak "$kak_session" "$kak_bufname" "$kak_timestamp" "$kak_buffile"<ret>'
  }
}

remove-hooks global git-gutter
hook -group git-gutter global BufOpenFile .* %{ git-gutter-update-force }
hook -group git-gutter global BufWritePost .* %{ git-gutter-update-force }
hook -group git-gutter global BufReload .* %{ git-gutter-update-force }
hook -group git-gutter global FocusIn .* %{ git-gutter-update-force }
hook -group git-gutter global NormalIdle .* %{ git-gutter-update }
hook -group git-gutter global InsertIdle .* %{ git-gutter-update }

define-command -override git-gutter-next -docstring 'Jump to next git hunk' %{
  evaluate-commands %sh{
    exec luajit "$kak_config/lua/git_gutter.lua" next "$kak_cursor_line" $kak_opt_git_gutter_hunks
  }
}

define-command -override git-gutter-prev -docstring 'Jump to previous git hunk' %{
  evaluate-commands %sh{
    exec luajit "$kak_config/lua/git_gutter.lua" prev "$kak_cursor_line" $kak_opt_git_gutter_hunks
  }
}

define-command -override -hidden git-gutter-object %{
  evaluate-commands %sh{
    exec luajit "$kak_config/lua/git_gutter.lua" object "$kak_cursor_line" "$kak_object_flags" $kak_opt_git_gutter_hunks
  }
}

# Register h as a native Kakoune object ([h / ]h / {h / }h / <a-i>h / <a-a>h)
map global object h '<a-semicolon>git-gutter-object<ret>' -docstring 'git hunk'

try git-gutter-update-force
