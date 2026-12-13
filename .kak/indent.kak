# Indent guides: show-whitespaces for tabs + replace-ranges for space indentation

add-highlighter -override global/show-whitespaces show-whitespaces -tab "▏" -tabpad " " -spc " " -lf " " -nbsp "⍽"

declare-option -hidden range-specs indent_guides
declare-option -hidden int indent_ts -1
add-highlighter -override global/indent-guides replace-ranges indent_guides

define-command -override -hidden indent-update %{
  evaluate-commands %sh{
    [ "$kak_opt_indent_ts" = "$kak_timestamp" ] && exit 0
    echo "indent-update-run"
  }
}

define-command -override -hidden indent-update-run %{
  evaluate-commands -draft %{
    execute-keys '%'
    evaluate-commands %sh{
      : "${kak_selection:-}"
      exec luajit "$kak_config/lua/indent.lua" --env "$kak_timestamp" "${kak_opt_indentwidth:-4}"
    }
  }
}

remove-hooks global indent-guides
hook -group indent-guides global BufReload .* %{ indent-update }
hook -group indent-guides global NormalIdle .* %{ indent-update }
hook -group indent-guides global InsertIdle .* %{ indent-update }

try indent-update
