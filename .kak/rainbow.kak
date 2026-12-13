# Rainbow delimiters for (), [], {} using Moegi accent faces

declare-option -hidden range-specs rainbow_ranges
declare-option -hidden int rainbow_ts -1
add-highlighter -override global/rainbow ranges rainbow_ranges

define-command -override -hidden rainbow-update %{
  evaluate-commands %sh{
    case "$kak_bufname" in \*.*\*) exit 0 ;; esac
    [ "$kak_opt_rainbow_ts" = "$kak_timestamp" ] && exit 0
    echo "rainbow-update-run"
  }
}

define-command -override -hidden rainbow-update-run %{
  evaluate-commands -draft %{
    execute-keys '%<a-|>luajit "$kak_config/lua/rainbow.lua" --kak "$kak_session" "$kak_bufname" "$kak_timestamp"<ret>'
  }
}

remove-hooks global rainbow
hook -group rainbow global BufReload .* %{ rainbow-update }
hook -group rainbow global NormalIdle .* %{ rainbow-update }
hook -group rainbow global InsertIdle .* %{ rainbow-update }

try rainbow-update
