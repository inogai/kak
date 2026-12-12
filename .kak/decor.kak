# Buffer decorations: rainbow delimiters + indent guides in a single LuaJIT pass

add-highlighter -override global/show-whitespaces show-whitespaces -tab "▏" -tabpad " " -spc " " -lf " " -nbsp "⍽"

declare-option -hidden range-specs rainbow_ranges
declare-option -hidden range-specs indent_guides
declare-option -hidden int decor_ts -1

add-highlighter -override global/rainbow ranges rainbow_ranges
add-highlighter -override global/indent-guides replace-ranges indent_guides

define-command -override -hidden decor-update %{
  evaluate-commands %sh{
    [ "$kak_opt_decor_ts" = "$kak_timestamp" ] && exit 0
    echo "decor-update-run"
  }
}

define-command -override -hidden decor-update-run %{
  evaluate-commands -draft %{
    execute-keys '%'
    evaluate-commands %sh{
      exec luajit "$kak_config/lua/buffer_decor.lua" --env "$kak_timestamp" "${kak_opt_indentwidth:-4}"
    }
  }
}

remove-hooks global rainbow
remove-hooks global indent-guides
remove-hooks global decor
hook -group decor global BufReload .* %{ decor-update }
hook -group decor global NormalIdle .* %{ decor-update }
hook -group decor global InsertIdle .* %{ decor-update }

try decor-update
