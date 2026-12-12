# Rainbow delimiters for (), [], {} using Moegi accent faces

declare-option -hidden range-specs rainbow_ranges
declare-option -hidden int rainbow_ts -1
add-highlighter -override global/rainbow ranges rainbow_ranges

define-command -override -hidden rainbow-update %{
  evaluate-commands %sh{
    [ "$kak_opt_rainbow_ts" = "$kak_timestamp" ] && exit 0
    echo "rainbow-update-run"
  }
}

define-command -override -hidden rainbow-update-run %{
  evaluate-commands -draft %{
    execute-keys '%'
    evaluate-commands %sh{
      [ "${#kak_selection}" -gt 200000 ] && {
        printf 'set-option buffer rainbow_ts %s\n' "$kak_timestamp"
        exit 0
      }
      printf '%s' "$kak_selection" | LC_ALL=C awk -v ts="$kak_timestamp" '
        BEGIN {
          depth = 0
          out = ""
        }
        {
          line = $0
          n = length(line)
          in_dq = 0
          for (i = 1; i <= n; i++) {
            c = substr(line, i, 1)
            if (in_dq) {
              if (c == "\\") { i++; continue }
              if (c == "\"") { in_dq = 0 }
              continue
            }
            if (c == "\"") {
              in_dq = 1
              continue
            }
            if (c == "/" && i < n && substr(line, i + 1, 1) == "/") {
              break
            }
            if (c == "'"'"'") {
              if (i + 2 <= n && substr(line, i + 1, 1) != "\\" && substr(line, i + 2, 1) == "'"'"'") {
                i += 2
                continue
              }
              if (i + 3 <= n && substr(line, i + 1, 1) == "\\" && substr(line, i + 3, 1) == "'"'"'") {
                i += 3
                continue
              }
            }
            if (c == "(" || c == "[" || c == "{") {
              face = "Rainbow" (depth % 4)
              out = out " " NR "." i "+1|" face
              depth++
            } else if (c == ")" || c == "]" || c == "}") {
              if (depth > 0) {
                depth--
                face = "Rainbow" (depth % 4)
              } else {
                face = "DiagnosticError"
              }
              out = out " " NR "." i "+1|" face
            }
          }
        }
        END {
          printf "set-option buffer rainbow_ts %s\n", ts
          printf "set-option buffer rainbow_ranges %s%s\n", ts, out
        }
      '
    }
  }
}

remove-hooks global rainbow
hook -group rainbow global BufReload .* %{ rainbow-update }
hook -group rainbow global NormalIdle .* %{ rainbow-update }
hook -group rainbow global InsertIdle .* %{ rainbow-update }

try rainbow-update
