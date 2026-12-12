# Moegi Dark theme for Kakoune
# Aligned 1:1 with moegi-design/vscode-theme (moegi-dark-color-theme.json)

# Core syntax (Kakoune built-in highlighters & kak-lsp semantic tokens)
set-face global value rgb:f6c177
set-face global type rgb:f3a580
set-face global variable rgb:a0a5d6
set-face global module rgb:f3a580
set-face global function rgb:5fb5be
set-face global string rgb:74ccaa
set-face global keyword rgb:ed9cc2
set-face global operator rgb:ed9cc2
set-face global attribute rgb:5fb5be
set-face global comment rgb:656565
set-face global documentation rgb:808080
set-face global meta rgb:5fb5be
set-face global builtin rgb:5fb5be

# Markup
set-face global title rgb:74ccaa+b
set-face global header rgb:74ccaa+b
set-face global mono rgb:f6c177
set-face global block rgb:5fb5be
set-face global link rgb:808080+u
set-face global bullet rgb:5fb5be
set-face global list rgb:dddddd

# Builtin UI
set-face global Default rgb:dddddd,rgb:202020
set-face global PrimarySelection rgb:dddddd,rgb:3b3b3b
set-face global SecondarySelection rgb:cccccc,rgb:333333
set-face global PrimaryCursor rgb:181818,rgb:ff8787
set-face global SecondaryCursor rgb:181818,rgb:e7d38f
set-face global PrimaryCursorEol rgb:181818,rgb:66b395
set-face global SecondaryCursorEol rgb:181818,rgb:5fb5be
set-face global LineNumbers rgb:666666,rgb:202020
set-face global LineNumberCursor rgb:cccccc,rgb:202020+b
set-face global LineNumbersWrapped rgb:444444,rgb:202020
set-face global MenuForeground rgb:dddddd,rgb:333333+b
set-face global MenuBackground rgb:cccccc,rgb:2a2a2a
set-face global MenuInfo rgb:777777,rgb:2a2a2a
set-face global Information rgb:a0a5d6,rgb:181818
set-face global InlineInformation rgb:5fb5be,rgb:181818
set-face global InfoDefault rgb:a0a5d6,rgb:181818
set-face global InfoMono rgb:f3a580+b
set-face global InfoHeader rgb:74ccaa+b
set-face global InfoBullet rgb:ed9cc2
set-face global InfoBlock rgb:74ccaa
set-face global InfoBlockQuote rgb:a0a0a0+i
set-face global InfoLink rgb:5fb5be+u
set-face global InfoLinkMono rgb:f6c177+u
set-face global InfoRule rgb:444444
set-face global InfoDiagnosticError rgb:ff8787
set-face global InfoDiagnosticWarning rgb:e7d38f
set-face global InfoDiagnosticInformation rgb:7098d4
set-face global InfoDiagnosticHint rgb:5fb5be
set-face global Error rgb:181818,rgb:ff8787+b
set-face global DiagnosticError default,default,rgb:ff8787+c
set-face global DiagnosticWarning default,default,rgb:e7d38f+c
set-face global DiagnosticInfo default,default,rgb:7098d4+c
set-face global DiagnosticHint default,default,rgb:5fb5be+c
set-face global LineFlagError rgb:ff8787,rgb:202020
set-face global LineFlagWarning rgb:e7d38f,rgb:202020
set-face global LineFlagInfo rgb:7098d4,rgb:202020
set-face global LineFlagHint rgb:5fb5be,rgb:202020
set-face global InlayDiagnosticError rgb:ff8787,rgb:2a2020
set-face global InlayDiagnosticWarning rgb:e7d38f,rgb:2a2820
set-face global InlayDiagnosticInfo rgb:7098d4,rgb:20242a
set-face global InlayDiagnosticHint rgb:5fb5be,rgb:202828
set-face global InlayDiagnosticsError rgb:ff8787,rgb:2a2020
set-face global InlayDiagnosticsWarning rgb:e7d38f,rgb:2a2820
set-face global InlayDiagnosticsInfo rgb:7098d4,rgb:20242a
set-face global InlayDiagnosticsHint rgb:5fb5be,rgb:202828
set-face global InlayHint rgb:818181,rgb:2e2e2e
set-face global StatusLine rgb:999999,rgb:181818
set-face global StatusLineMode rgb:181818,rgb:f3a580+b
set-face global StatusLineInfo rgb:5fb5be,rgb:181818
set-face global StatusLineValue rgb:f6c177,rgb:181818
set-face global StatusCursor rgb:181818,rgb:ff8787
set-face global Prompt rgb:f3a580,rgb:181818+b
set-face global MatchingChar rgb:66b395,rgb:364e44+b
set-face global Whitespace rgb:383838,rgb:202020
set-face global BufferPadding rgb:303030,rgb:202020

# Rainbow delimiters (from Moegi Dark VSCode editorBracketHighlight)
set-face global Rainbow0 rgb:b5a165
set-face global Rainbow1 rgb:5e9c84
set-face global Rainbow2 rgb:8e7395
set-face global Rainbow3 rgb:5a7aaa

# Git gutter signs (from Moegi Dark VSCode editorGutter)
set-face global GitGutterAdd rgb:66b395,rgb:202020
set-face global GitGutterChange rgb:7098d4,rgb:202020
set-face global GitGutterDelete rgb:ff8787,rgb:202020

# kak-tree-sitter faces (aligned 1:1 with VSCode Moegi Dark tokenColors)
set-face global ts_attribute rgb:5fb5be
set-face global ts_comment rgb:656565
set-face global ts_constant rgb:a0a5d6
set-face global ts_constant_builtin rgb:f6c177
set-face global ts_constant_character rgb:f6c177
set-face global ts_constant_character_escape rgb:5fb5be
set-face global ts_constant_macro rgb:5fb5be
set-face global ts_constant_numeric rgb:f6c177
set-face global ts_constructor rgb:f3a580
set-face global ts_diff rgb:dddddd
set-face global ts_diff_plus rgb:66b395
set-face global ts_diff_minus rgb:ff8787
set-face global ts_diff_delta rgb:7098d4
set-face global ts_embedded rgb:d4d4d4
set-face global ts_error rgb:e47474
set-face global ts_function rgb:5fb5be
set-face global ts_hint rgb:5fb5be
set-face global ts_include rgb:ed9cc2
set-face global ts_info rgb:7098d4
set-face global ts_keyword rgb:ed9cc2
set-face global ts_keyword_directive rgb:5fb5be
set-face global ts_label rgb:c8c8c8
set-face global ts_load rgb:ed9cc2
set-face global ts_markup rgb:dddddd
set-face global ts_markup_bold rgb:a0a5d6+b
set-face global ts_markup_heading rgb:74ccaa+b
set-face global ts_markup_italic rgb:a0a5d6+i
set-face global ts_markup_link rgb:5fb5be
set-face global ts_markup_link_text rgb:5fb5be
set-face global ts_markup_link_uri rgb:808080+u
set-face global ts_markup_link_url rgb:808080+u
set-face global ts_markup_list rgb:5fb5be
set-face global ts_markup_quote rgb:a0a0a0+i
set-face global ts_markup_raw rgb:f6c177
set-face global ts_markup_strikethrough rgb:656565+s
set-face global ts_namespace rgb:f3a580
set-face global ts_operator rgb:ed9cc2
set-face global ts_punctuation rgb:737373
set-face global ts_special rgb:5fb5be
set-face global ts_string rgb:74ccaa
set-face global ts_string_escape rgb:5fb5be
set-face global ts_string_regexp rgb:f6c177
set-face global ts_tag rgb:ed9cc2
set-face global ts_text rgb:dddddd
set-face global ts_type rgb:f3a580
set-face global ts_type_enum rgb:f3a580
set-face global ts_variable rgb:a0a5d6
set-face global ts_variable_builtin rgb:ed9cc2+i
set-face global ts_variable_other rgb:a0a5d6
set-face global ts_variable_parameter rgb:a0a5d6
set-face global ts_warning rgb:e7d38f
