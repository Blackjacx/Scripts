#!/bin/zsh
exec >"$TMPDIR/xcode-nvim.log" 2>&1
set -x

# Opens the current Xcode file in Neovim, with the selected lines selected.
read -r file start end <<<"$(
    osascript <<'EOF'
tell application "System Events" to keystroke "s" using command down
delay 0.3
tell application "Xcode"
  set winName to name of window 1
  if winName ends with " — Edited" then ¬
      set winName to text 1 thru -10 of winName
  set AppleScript's text item delimiters to " — "
  set fileName to last text item of winName
  set doc to source document 1 whose name is fileName
  set r to selected paragraph range of doc
  return (path of doc) & " " & (item 1 of r) & " " & (item 2 of r)
end tell
EOF
)"
[[ -n $file ]] || exit 1

~/.local/share/mise/shims/nvim --clean -es \
    -c 'set tw=80 ai fo+=n' \
    -c 'let &flp="^\\s*\\(\\d\\+[.)]\\|[A-Z]\\+:\\)\\s*"' \
    -c "normal! ${start}GV${end}Ggq" \
    -c 'wq' "$file"
