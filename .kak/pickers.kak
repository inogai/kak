# fzf-lua-style selectors for Kakoune (using .kak/pick + .kak/pick-fmt + tmux popup)

# Track MRU recent files in $XDG_STATE_HOME/recent-files
remove-hooks global pick-recent-track
hook -group pick-recent-track global BufOpenFile .* %{
  nop %sh{
    (luajit "$kak_config/lua/mru.lua" "$kak_buffile") >/dev/null 2>&1 </dev/null &
  }
}

# Scratch helpers for git actions
define-command -override -hidden -params 1 git-show-commit %{
  evaluate-commands %sh{
    hash="$1"
    case "$hash" in
      ''|*[!0-9a-fA-F]*)
        printf "echo -markup '{Error}Invalid commit hash'\n"
        exit 0
        ;;
    esac
    printf "edit -scratch *git-show*\n"
    printf "set-option buffer filetype diff\n"
    printf "execute-keys '%%|git show --stat --patch -- %s<ret>gg'\n" "$hash"
  }
}

define-command -override -hidden -params 1 git-checkout-branch %{
  evaluate-commands %sh{
    branch="$1"
    lbrace=$(printf '\173')
    if out=$(git checkout -- "$branch" 2>&1 || git checkout "$branch" 2>&1); then
      safe=$(printf '%s' "$branch" | sed "s/'/''/g; s/${lbrace}/\\\\${lbrace}/g")
      printf "echo -markup '{Information}Checked out %s'\n" "$safe"
    else
      err=$(printf '%s' "$out" | tr '\n' ' ' | sed "s/'/''/g; s/${lbrace}/\\\\${lbrace}/g")
      printf "echo -markup '{Error}%s'\n" "$err"
    fi
  }
}

define-command -override -hidden -params 1 pick-record-last %{
  nop %sh{
    state_dir="${XDG_STATE_HOME:-$HOME/.local/state/kak}"
    mkdir -p "$state_dir"
    printf '%s' "$1" > "$state_dir/last-picker.cmd"
  }
}

define-command -override pick-resume %{
  evaluate-commands %sh{
    state_dir="${XDG_STATE_HOME:-$HOME/.local/state/kak}"
    cmd=$(cat "$state_dir/last-picker.cmd" 2>/dev/null || true)
    query=$(cat "$state_dir/last-picker.query" 2>/dev/null || true)
    if [ -n "$cmd" ]; then
      q=$(printf '%s' "$query" | sed "s/'/''/g")
      printf "%s '%s'\n" "$cmd" "$q"
    else
      echo "echo -markup '{Error}No previous picker to resume'"
    fi
  }
}

# 1. Files (hidden on by default, .git always excluded; A-h no-hidden, A-i no-ignore)
define-command -override -params ..1 pick-files %{
  pick-record-last pick-files
  nop %sh{
    query="${1:-}"
    export KAK_PICK_FMT="$kak_config/pick-fmt"
    (
      fd --type f --hidden --exclude .git --strip-cwd-prefix | "$KAK_PICK_FMT" file | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Files (A-h no-hidden, A-i no-ignore)" "edit" \
          --query "$query" \
          --delimiter='\t' --with-nth=2.. \
          --bind 'alt-h:reload(fd --type f --exclude .git --strip-cwd-prefix | "$KAK_PICK_FMT" file)' \
          --bind 'alt-i:reload(fd --type f --hidden --no-ignore --exclude .git --strip-cwd-prefix | "$KAK_PICK_FMT" file)' \
          --preview 'bat --color=always --style=numbers --line-range=:200 -- {1}'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 2. Buffers
define-command -override -params ..1 pick-buffers %{
  pick-record-last pick-buffers
  nop %sh{
    query="${1:-}"
    fmt="$kak_config/pick-fmt"
    (
      eval set -- "$kak_quoted_buflist"
      printf '%s\n' "$@" | "$fmt" file | "$kak_config/pick" "$kak_session" "$kak_client" "Buffers" "buffer" \
        --query "$query" \
        --delimiter='\t' --with-nth=2.. \
        --preview 'bat --color=always --style=numbers --line-range=:200 -- {1} 2>/dev/null || echo "scratch buffer"'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 3. Recent / Old Files
define-command -override -params ..1 pick-recent %{
  pick-record-last pick-recent
  nop %sh{
    query="${1:-}"
    fmt="$kak_config/pick-fmt"
    state_dir="${XDG_STATE_HOME:-$HOME/.local/state/kak}"
    hist="$state_dir/recent-files"
    (
      [ -f "$hist" ] && cat "$hist" | "$fmt" file | "$kak_config/pick" "$kak_session" "$kak_client" "Recent Files" "edit" \
        --query "$query" \
        --delimiter='\t' --with-nth=2.. \
        --preview 'bat --color=always --style=numbers --line-range=:200 -- {1}'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 4. Live Grep (hidden on by default, .git always excluded; A-h no-hidden, A-i no-ignore)
define-command -override -params ..1 pick-grep %{
  pick-record-last pick-grep
  nop %sh{
    query="${1:-}"
    export KAK_PICK_FMT="$kak_config/pick-fmt"
    rg_base="rg --column --line-number --no-heading --color=always --smart-case --glob '!.git'"
    (
      { [ -n "$query" ] && eval "$rg_base --hidden -- \"\$query\"" 2>/dev/null | "$KAK_PICK_FMT" grep || true; } | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Live Grep (A-h no-hidden, A-i no-ignore)" "jump" \
          --disabled \
          --query "$query" \
          --delimiter='\t' --with-nth=4.. \
          --bind "change:reload:$rg_base --hidden -- {q} 2>/dev/null | \"\$KAK_PICK_FMT\" grep || true" \
          --bind "alt-h:reload:$rg_base -- {q} 2>/dev/null | \"\$KAK_PICK_FMT\" grep || true" \
          --bind "alt-i:reload:$rg_base --hidden --no-ignore -- {q} 2>/dev/null | \"\$KAK_PICK_FMT\" grep || true" \
          --preview 'bat --color=always --style=numbers --highlight-line {2} -- {1}' \
          --preview-window='right,55%,border-line,+{2}/2'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 5. Grep Current Selection / Word
define-command -override pick-grep-word %{
  pick-grep "%val{selection}"
}

# 6. Grep Current Buffer Lines
define-command -override -params ..1 pick-grep-curbuf %{
  pick-record-last pick-grep-curbuf
  nop %sh{
    query="${1:-}"
    export KAK_PICK_FILE="$kak_buffile"
    [ -f "$KAK_PICK_FILE" ] || exit 0
    (
      rg --line-number --no-heading --color=always -- "" "$KAK_PICK_FILE" | "$kak_config/pick" "$kak_session" "$kak_client" "Buffer Lines" "jump-line" \
        --query "$query" \
        --delimiter=: \
        --preview 'bat --color=always --style=numbers --highlight-line {1} -- "$KAK_PICK_FILE"' \
        --preview-window='right,55%,border-line,+{1}/2'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 7. Command History (: register)
define-command -override -params ..1 pick-command-history %{
  pick-record-last pick-command-history
  nop %sh{
    query="${1:-}"
    (
      eval set -- "$kak_quoted_reg_colon"
      printf '%s\n' "$@" | awk 'NF && !seen[$0]++' | "$kak_config/pick" "$kak_session" "$kak_client" "Command History" "cmd" \
        --query "$query" \
        --no-preview
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 8. Registers (tab-delimited so ':' register parses cleanly)
define-command -override -params ..1 pick-registers %{
  pick-record-last pick-registers
  nop %sh{
    query="${1:-}"
    (
      {
        [ -n "${kak_reg_dquote:-}" ] && printf '"\t%s\n' "$(printf '%s' "$kak_reg_dquote" | tr '\n' ' ' | cut -c1-120)"
        [ -n "${kak_reg_slash:-}" ] && printf '/\t%s\n' "$(printf '%s' "$kak_reg_slash" | tr '\n' ' ' | cut -c1-120)"
        [ -n "${kak_reg_colon:-}" ] && printf ':\t%s\n' "$(printf '%s' "$kak_reg_colon" | tr '\n' ' ' | cut -c1-120)"
        [ -n "${kak_reg_percent:-}" ] && printf '%%\t%s\n' "$kak_reg_percent"
        [ -n "${kak_reg_a:-}" ] && printf 'a\t%s\n' "$(printf '%s' "$kak_reg_a" | tr '\n' ' ' | cut -c1-120)"
        [ -n "${kak_reg_b:-}" ] && printf 'b\t%s\n' "$(printf '%s' "$kak_reg_b" | tr '\n' ' ' | cut -c1-120)"
        [ -n "${kak_reg_c:-}" ] && printf 'c\t%s\n' "$(printf '%s' "$kak_reg_c" | tr '\n' ' ' | cut -c1-120)"
      } | "$kak_config/pick" "$kak_session" "$kak_client" "Registers (Enter to paste)" "paste-reg" \
        --query "$query" \
        --delimiter='\t' \
        --no-preview
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 9. Help / :doc pages
define-command -override -params ..1 pick-help %{
  pick-record-last pick-help
  nop %sh{
    query="${1:-}"
    export KAK_PICK_RT="$kak_runtime/doc/pages"
    (
      find "$KAK_PICK_RT" -maxdepth 1 -name '*.asciidoc' -exec basename {} .asciidoc \; 2>/dev/null | sort | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Kakoune Help" "doc" \
        --query "$query" \
        --preview 'bat --color=always --style=plain --language=asciidoc -- "$KAK_PICK_RT/"{}.asciidoc'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 10. Colorschemes
define-command -override -params ..1 pick-colorschemes %{
  pick-record-last pick-colorschemes
  nop %sh{
    query="${1:-}"
    export KAK_PICK_CFG="$kak_config/colors"
    export KAK_PICK_RT="$kak_runtime/colors"
    (
      {
        find "$KAK_PICK_CFG" -maxdepth 1 -name '*.kak' -exec basename {} .kak \; 2>/dev/null
        find "$KAK_PICK_RT" -maxdepth 1 -name '*.kak' -exec basename {} .kak \; 2>/dev/null
      } | sort -u | "$kak_config/pick" "$kak_session" "$kak_client" "Colorschemes" "colorscheme" \
        --query "$query" \
        --preview 'bat --color=always --style=plain -- "$KAK_PICK_CFG/"{}.kak 2>/dev/null || bat --color=always --style=plain -- "$KAK_PICK_RT/"{}.kak'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 11. Git Status
define-command -override -params ..1 pick-git-status %{
  pick-record-last pick-git-status
  nop %sh{
    query="${1:-}"
    (
      git -c core.quotePath=false -c color.status=always status --short 2>/dev/null | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Git Status" "git-status" \
        --query "$query" \
        --preview 'f=$(printf "%s" {} | sed "s/^...//; s/.* -> //"); git diff --no-ext-diff --color=always -- "$f" | grep -q . && git diff --no-ext-diff --color=always -- "$f" || bat --color=always --style=numbers --line-range=:200 -- "$f"'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 12. Git Tracked Files
define-command -override -params ..1 pick-git-files %{
  pick-record-last pick-git-files
  nop %sh{
    query="${1:-}"
    fmt="$kak_config/pick-fmt"
    (
      git -c core.quotePath=false ls-files 2>/dev/null | "$fmt" file | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Git Files" "edit" \
          --query "$query" \
          --delimiter='\t' --with-nth=2.. \
          --preview 'bat --color=always --style=numbers --line-range=:200 -- {1}'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 13. Git Branches
define-command -override -params ..1 pick-git-branches %{
  pick-record-last pick-git-branches
  nop %sh{
    query="${1:-}"
    (
      git branch -a --color=always 2>/dev/null | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Git Branches" "git-checkout" \
        --query "$query" \
        --preview 'b=$(printf "%s" {} | sed "s/^[*+ ]*//" | awk "{print \$1}"); git log --oneline --graph --color=always -n 30 -- "$b"'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 14. Git Buffer Commits
define-command -override -params ..1 pick-git-bcommits %{
  pick-record-last pick-git-bcommits
  nop %sh{
    query="${1:-}"
    export KAK_PICK_FILE="$kak_buffile"
    (
      git log --oneline --color=always -- "$KAK_PICK_FILE" 2>/dev/null | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Git Buffer Commits" "git-show" \
        --query "$query" \
        --preview 'git show --no-ext-diff --color=always {1} -- "$KAK_PICK_FILE"'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 15. Git Workspace Commits
define-command -override -params ..1 pick-git-commits %{
  pick-record-last pick-git-commits
  nop %sh{
    query="${1:-}"
    (
      git log --oneline --color=always -n 300 2>/dev/null | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Git Commits" "git-show" \
        --query "$query" \
        --preview 'git show --no-ext-diff --stat --patch --color=always {1}'
    ) >/dev/null 2>&1 </dev/null &
  }
}

# 16. Git Hunks
define-command -override -params ..1 pick-git-hunks %{
  pick-record-last pick-git-hunks
  nop %sh{
    query="${1:-}"
    fmt="$kak_config/pick-fmt"
    (
      git -c core.quotePath=false diff --no-ext-diff -U0 --no-color 2>/dev/null | awk '
        /^\+\+\+ b\// { file = substr($0, 7); next }
        /^@@ / {
          if (match($0, /\+[0-9]+/)) {
            line = substr($0, RSTART + 1, RLENGTH - 1)
            if (line == 0) line = 1
            print file ":" line ":1:" $0
          }
        }
      ' | "$fmt" grep | "$kak_config/pick" "$kak_session" "$kak_client" "Git Hunks" "jump" \
        --query "$query" \
        --delimiter="$(printf '\t')" --with-nth=4.. \
        --preview 'bat --color=always --style=numbers --highlight-line {2} -- {1}' \
        --preview-window='right,55%,border-line,+{2}/2'
    ) >/dev/null 2>&1 </dev/null &
  }
}
