#!/usr/bin/env bash
# Tests skills/brain-init/scripts/rules.sh in a throwaway HOME.
set -u
R="$(cd "$(dirname "$0")/.." && pwd)/skills/brain-init/scripts/rules.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.claude" "$T/home/.codex" "$T/home/.gemini"
export HOME="$T/home"
pass=0 fail=0 out=""
ok() { if eval "$2"; then echo "PASS $1"; pass=$((pass + 1)); else echo "FAIL $1"; echo "$out" | sed 's/^/     /'; fail=$((fail + 1)); fi; }
C="$HOME/.claude/CLAUDE.md" X="$HOME/.codex/AGENTS.md" SRC="$HOME/.agents/AGENTS.md"

echo "== rules.sh"
ok "syntax" 'bash -n "$R"'
# an existing CLAUDE.md with CRLF endings, its own content and an old Output style section
printf '# My rules\r\n\r\n## Output style\r\n\r\n- old line\r\n\r\n## Tools\r\n\r\n- keep me\r\n' > "$C"
# the Codex file is a hard link to a file elsewhere, and must stay one
echo "# Codex" > "$T/codex-real.md"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) MSYS2_ARG_CONV_EXCL='*' cmd.exe /c mklink /H "$(cygpath -w "$X")" "$(cygpath -w "$T/codex-real.md")" >/dev/null </dev/null ;;
  *) ln "$T/codex-real.md" "$X" ;;
esac

out="$(printf '## Output style\n\n- new line   \n- second\n\n\n' | bash "$R" section 2>&1)"
ok "an old section is replaced in place" 'grep -q "new line" "$C" && ! grep -q "old line" "$C"'
ok "other sections are kept, in order" '[ "$(grep "^## " "$C" | tr -d "\r" | tr "\n" "|")" = "## Output style|## Tools|" ] && grep -q "keep me" "$C"'
ok "Codex gets it, and its hard link holds" 'grep -q "new line" "$X" && [ "$X" -ef "$T/codex-real.md" ]'
ok "the source gets it" 'grep -q "new line" "$SRC"'
ok "Gemini CLI gets it" 'grep -q "new line" "$HOME/.gemini/GEMINI.md"'
ok "a backup is made first" 'ls "$HOME/.cache/brain-init" | grep -q "^claude-CLAUDE.md-"'
out="$(printf '## Output style\n\n- new line\n- second\n' | bash "$R" section 2>&1)"
ok "the same block again rewrites nothing" '! echo "$out" | grep -q written='
out="$(printf '## Brain\n\nMy brain is `/x`.\n' | bash "$R" section 2>&1)"
ok "a new section goes at the end" '[ "$(tail -1 "$C")" = "My brain is \`/x\`." ]'
out="$(bash "$R" check 2>&1)"; rc=$?; ok "check: all ok" '[ $rc = 0 ]'
sed 's/second/edited by hand/' "$C" > "$T/edit" && cat "$T/edit" > "$C"
out="$(bash "$R" check 2>&1)"; rc=$?
ok "check sees a hand edit" '[ $rc = 1 ] && echo "$out" | grep -q "differs=## Output style in .*CLAUDE.md"'
out="$(bash "$R" sync 2>&1)"; out="$(bash "$R" check 2>&1)"; rc=$?
ok "sync repairs it" '[ $rc = 0 ] && ! grep -q "edited by hand" "$C"'
out="$(printf 'no heading\n' | bash "$R" section 2>&1)"; rc=$?; ok "a block without heading is refused" '[ $rc = 2 ]'
out="$(printf '## A\n\n## B\n' | bash "$R" section 2>&1)"; rc=$?; ok "a block with two headings is refused" '[ $rc = 2 ]'
rm -rf "$HOME/.codex"; out="$(bash "$R" check 2>&1)"; ok "without Codex, only Claude Code is checked" '! echo "$out" | grep -q codex'

echo "== rules.sh: $pass passed, $fail failed"
[ "$fail" = 0 ]
