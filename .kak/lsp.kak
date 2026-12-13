# kakoune-lsp integration (multi-language, binary-guarded so missing servers never error)

try %{
  define-command -hidden lsp-loaded-guard %{ nop }

  evaluate-commands %sh{
    command -v kak-lsp >/dev/null 2>&1 || exit 0
    kak-lsp
    cat <<'EOF'
remove-hooks global lsp-filetype-.*
lsp-enable
set-option global lsp_diagnostic_line_error_sign '●'
set-option global lsp_diagnostic_line_warning_sign '▲'
set-option global lsp_diagnostic_line_info_sign '◆'
set-option global lsp_diagnostic_line_hint_sign '▪'
set-option global lsp_hover_anchor true
try %{ lsp-inlay-diagnostics-enable global }
hook global BufCreate .*flake\.lock$ %{
  set-option buffer filetype json
}
EOF
  }
}

remove-hooks global lsp-servers
hook -group lsp-servers global BufSetOption filetype=go %{
  evaluate-commands %sh{
    command -v gopls >/dev/null 2>&1 || exit 0
    cat <<'EOF'
set-option buffer lsp_servers %{
  [gopls]
  root_globs = ["Gopkg.toml", "go.mod", ".git", ".hg"]
  [gopls.settings.gopls]
  "ui.semanticTokens" = true
  usePlaceholders = true
}
EOF
  }
}

hook -group lsp-servers global BufSetOption filetype=nix %{
  evaluate-commands %sh{
    command -v nil >/dev/null 2>&1 || exit 0
    cat <<'EOF'
set-option buffer lsp_servers %{
  [nil]
  root_globs = ["flake.nix", "shell.nix", ".git"]
}
EOF
  }
}

hook -group lsp-servers global BufSetOption filetype=lua %{
  evaluate-commands %sh{
    command -v lua-language-server >/dev/null 2>&1 || exit 0
    cat <<'EOF'
set-option buffer lsp_servers %{
  [lua-language-server]
  root_globs = [".luarc.json", ".luarc.jsonc", ".git"]
  settings_section = "Lua"
  single_instance = false
  [lua-language-server.settings.Lua]
  runtime.version = "LuaJIT"
  telemetry.enable = false
}
EOF
  }
}

hook -group lsp-servers global BufSetOption filetype=rust %{
  evaluate-commands %sh{
    command -v rust-analyzer >/dev/null 2>&1 || exit 0
    cat <<'EOF'
set-option buffer lsp_servers %{
  [rust-analyzer]
  root_globs = ["Cargo.toml", ".git"]
}
EOF
  }
}

hook -group lsp-servers global BufSetOption filetype=(typescript|javascript) %{
  evaluate-commands %sh{
    command -v typescript-language-server >/dev/null 2>&1 || exit 0
    cat <<'EOF'
set-option buffer lsp_servers %{
  [typescript-language-server]
  args = ["--stdio"]
  root_globs = ["tsconfig.json", "jsconfig.json", "package.json", ".git"]
}
EOF
  }
}

hook -group lsp-servers global BufSetOption filetype=python %{
  evaluate-commands %sh{
    if command -v basedpyright-langserver >/dev/null 2>&1; then
      cat <<'EOF'
set-option buffer lsp_servers %{
  [basedpyright-langserver]
  args = ["--stdio"]
  root_globs = ["pyproject.toml", "setup.py", ".git"]
}
EOF
    elif command -v pyright-langserver >/dev/null 2>&1; then
      cat <<'EOF'
set-option buffer lsp_servers %{
  [pyright-langserver]
  args = ["--stdio"]
  root_globs = ["pyproject.toml", "setup.py", ".git"]
}
EOF
    fi
  }
}

hook -group lsp-servers global BufSetOption filetype=(c|cpp) %{
  evaluate-commands %sh{
    if command -v clice >/dev/null 2>&1; then
      cat <<'EOF'
set-option buffer lsp_servers %{
  [clice]
  args = ["serve"]
  root_globs = ["compile_commands.json", "clice.toml", ".git"]
}
EOF
    elif command -v clangd >/dev/null 2>&1 && clangd --version >/dev/null 2>&1; then
      cat <<'EOF'
set-option buffer lsp_servers %{
  [clangd]
  root_globs = ["compile_commands.json", ".clangd", ".git"]
}
EOF
    fi
  }
}

hook -group lsp-servers global BufSetOption filetype=sh %{
  evaluate-commands %sh{
    command -v bash-language-server >/dev/null 2>&1 || exit 0
    cat <<'EOF'
set-option buffer lsp_servers %{
  [bash-language-server]
  args = ["start"]
  root_globs = [".git"]
}
EOF
  }
}

hook -group lsp-servers global BufSetOption filetype=roc %{
  evaluate-commands %sh{
    command -v roc >/dev/null 2>&1 || exit 0
    cat <<'EOF'
set-option buffer lsp_servers %{
  [roc]
  args = ["experimental-lsp"]
  root_globs = ["flake.nix", "main.roc", ".git"]
}
EOF
  }
}

remove-hooks global lsp-semantic-tokens
hook -group lsp-semantic-tokens global WinSetOption filetype=.* %{
  hook window -group semantic-tokens BufReload .* %{ try lsp-semantic-tokens }
  hook window -group semantic-tokens NormalIdle .* %{ try lsp-semantic-tokens }
  hook window -group semantic-tokens InsertIdle .* %{ try lsp-semantic-tokens }
  hook -once -always window WinSetOption filetype=.* %{
    remove-hooks window semantic-tokens
  }
}
