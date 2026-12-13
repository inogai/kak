# Minimal Moegi start dashboard + per-directory session persistence
# Opens automatically when starting Kakoune with no file arguments.
# Single-keystroke launch: s (session), f (find), g (grep), r (recent), e (yazi), n (new), c (config), q (quit).

define-command -override session-save -docstring 'Save open buffers for current directory' %{
  nop %sh{
    state_dir="${XDG_STATE_HOME:-$HOME/.local/state/kak}"
    eval set -- "$kak_quoted_buflist"
    (luajit "$kak_config/lua/session.lua" save "$state_dir" "$PWD" "$kak_buffile" "$@") >/dev/null 2>&1 </dev/null &
  }
}

define-command -override session-restore -docstring 'Restore last saved session for current directory' %{
  evaluate-commands %sh{
    state_dir="${XDG_STATE_HOME:-$HOME/.local/state/kak}"
    luajit "$kak_config/lua/session.lua" restore "$state_dir" "$PWD"
  }
}

remove-hooks global session-persist
hook -group session-persist global BufOpenFile .* %{ session-save }
hook -group session-persist global BufWritePost .* %{ session-save }
hook -group session-persist global KakEnd .* %{
  nop %sh{
    state_dir="${XDG_STATE_HOME:-$HOME/.local/state/kak}"
    eval set -- "$kak_quoted_buflist"
    luajit "$kak_config/lua/session.lua" save "$state_dir" "$PWD" "$kak_buffile" "$@" >/dev/null 2>&1
  }
}

define-command -override -hidden dashboard-new-file %{
  edit -scratch *scratch*
  try %{ delete-buffer *dashboard* }
  execute-keys 'i'
}

define-command -override -hidden dashboard-config %{
  nop %sh{
    export KAK_PICK_FMT="$kak_config/pick-fmt"
    (
      cd "$kak_config" && fd --type f --hidden --exclude .git --strip-cwd-prefix | sed "s|^|$kak_config/|" | "$KAK_PICK_FMT" file | \
        "$kak_config/pick" "$kak_session" "$kak_client" "Kakoune Config" "edit" \
          --delimiter='\t' --with-nth=2.. \
          --preview 'bat --color=always --style=numbers --line-range=:200 -- {1}'
    ) >/dev/null 2>&1 </dev/null &
  }
}

define-command -override dashboard -docstring 'Open the start dashboard' %{
  edit -scratch *dashboard*
  set-option buffer readonly false
  evaluate-commands -save-regs '"' %sh{
    cwd_display="${PWD/#$HOME/\~}"
    cwd_safe=$(printf '%s' "$cwd_display" | sed "s/'/''/g")
    printf "execute-keys '%%<a-d>'\n"
    printf "set-register dquote '\n\n    kakoune\n    %s\n\n    [s]  Restore Session\n    [f]  Find File\n    [g]  Live Grep\n    [r]  Recent Files\n    [e]  Yazi Explorer\n    [n]  New File\n    [c]  Config\n    [q]  Quit\n\n    <space> leader · :help\n'\n" "$cwd_safe"
    printf "execute-keys 'Pgg6g5l'\n"
  }
  set-option buffer readonly true
  set-option buffer filetype dashboard
  try %{ remove-highlighter window/number-lines }
  add-highlighter -override buffer/dashboard group
  add-highlighter -override buffer/dashboard/title regex '^\s+kakoune$' 0:rgb:ed9cc2+b
  add-highlighter -override buffer/dashboard/cwd regex '^\s+(~|/).*$' 0:rgb:777777
  add-highlighter -override buffer/dashboard/key regex '\[[a-z]\]' 0:rgb:5fb5be+b
  add-highlighter -override buffer/dashboard/footer regex '^\s+<space>.*$' 0:rgb:666666

  map buffer normal s ': session-restore<ret>' -docstring 'restore session'
  map buffer normal f ': pick-files<ret>' -docstring 'find file'
  map buffer normal g ': pick-grep<ret>' -docstring 'live grep'
  map buffer normal r ': pick-recent<ret>' -docstring 'recent files'
  map buffer normal e ': yazi-open-cwd<ret>' -docstring 'yazi explorer'
  map buffer normal n ': dashboard-new-file<ret>' -docstring 'new file'
  map buffer normal c ': dashboard-config<ret>' -docstring 'config'
  map buffer normal q ': quit<ret>' -docstring 'quit'
}

remove-hooks global kak-dashboard
hook -group kak-dashboard global ClientCreate .* %{
  evaluate-commands %sh{
    [ "$kak_bufname" = "*scratch*" ] || exit 0
    [ "$kak_buf_line_count" = "1" ] || exit 0
    eval set -- "$kak_quoted_buflist"
    for b in "$@"; do
      case "$b" in
        \*scratch\*|\*debug\*) ;;
        *) exit 0 ;;
      esac
    done
    echo "dashboard"
  }
}
hook -group kak-dashboard global BufOpenFile .* %{
  try %{ delete-buffer *dashboard* }
}
