# Indent guides: show-whitespaces for tabs + replace-ranges for space indentation

add-highlighter -override global/show-whitespaces show-whitespaces -tab "▏" -tabpad " " -spc " " -lf " " -nbsp "⍽"

declare-option -hidden range-specs indent_guides
add-highlighter -override global/indent-guides replace-ranges indent_guides

define-command -override -hidden indent-update %{
  evaluate-commands -draft %{
    execute-keys '%'
    evaluate-commands %sh{
      iw="${kak_opt_indentwidth:-4}"
      if [ "$iw" -le 0 ] 2>/dev/null; then
        printf 'set-option buffer indent_guides %s\n' "$kak_timestamp"
        exit 0
      fi
      [ "${#kak_selection}" -gt 200000 ] && exit 0
      printf '%s' "$kak_selection" | LC_ALL=C awk -v ts="$kak_timestamp" -v iw="$iw" '
        BEGIN { out = "" }
        {
          if (match($0, /^ +/)) {
            sp = RLENGTH
            for (col = 1; col <= sp; col += iw) {
              out = out " " NR "." col "+1|{Whitespace}▏"
            }
          }
        }
        END {
          printf "set-option buffer indent_guides %s%s\n", ts, out
        }
      '
    }
  }
}

remove-hooks global indent-guides
hook -group indent-guides global WinDisplay .* %{ indent-update }
hook -group indent-guides global BufReload .* %{ indent-update }
hook -group indent-guides global NormalIdle .* %{ indent-update }
hook -group indent-guides global InsertIdle .* %{ indent-update }

try indent-update
