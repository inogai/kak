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
      iw="${kak_opt_indentwidth:-4}"
      if [ "$iw" -le 0 ] 2>/dev/null; then
        printf 'set-option buffer indent_ts %s\n' "$kak_timestamp"
        printf 'set-option buffer indent_guides %s\n' "$kak_timestamp"
        exit 0
      fi
      [ "${#kak_selection}" -gt 200000 ] && {
        printf 'set-option buffer indent_ts %s\n' "$kak_timestamp"
        exit 0
      }
      printf '%s' "$kak_selection" | LC_ALL=C awk -v ts="$kak_timestamp" -v cfg_iw="$iw" '
        BEGIN { min_sp = 0 }
        {
          if (match($0, /^ +/)) {
            sp = RLENGTH
            lines[NR] = sp
            if (sp >= 2 && sp <= 8 && (min_sp == 0 || sp < min_sp)) {
              min_sp = sp
            }
          }
        }
        END {
          iw = (min_sp > 0 ? min_sp : cfg_iw)
          out = ""
          for (ln in lines) {
            sp = lines[ln]
            for (col = 1; col <= sp; col += iw) {
              out = out " " ln "." col "+1|{Whitespace}▏"
            }
          }
          printf "set-option buffer indent_ts %s\n", ts
          printf "set-option buffer indent_guides %s%s\n", ts, out
        }
      '
    }
  }
}

remove-hooks global indent-guides
hook -group indent-guides global BufReload .* %{ indent-update }
hook -group indent-guides global NormalIdle .* %{ indent-update }
hook -group indent-guides global InsertIdle .* %{ indent-update }

try indent-update
