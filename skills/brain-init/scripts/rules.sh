#!/usr/bin/env bash
# brain-init: keep sections of global rules the same in every agent's rules file, on macOS, Linux and Windows.
#   source        ~/.agents/AGENTS.md    the sections written here, and nothing else
#   Claude Code   ~/.claude/CLAUDE.md
#   Codex         ~/.codex/AGENTS.md     (only when ~/.codex exists)
#   Gemini CLI    ~/.gemini/GEMINI.md    (only when ~/.gemini exists)
# No link and no import: Windows makes symbolic links only in developer mode, and Claude Code ignores an
# @~/... import that points outside the project. Each file gets the section itself.
# A section runs from its "## Title" line to the next "## " line. Writing it again replaces it in place; the
# rest of each file stays as it is. Files are rewritten in place, so a file that is a link stays one, and a
# copy of each file goes to ~/.cache/brain-init/ before it changes.
#
#   rules.sh section < block.md   write the block (its first line is "## Title") into the source and every file
#   rules.sh sync                 write every section of the source into every file again
#   rules.sh check                one line per section and file: ok, differs or missing
set -uo pipefail

SRC="$HOME/.agents/AGENTS.md"
BACKUP="$HOME/.cache/brain-init"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FILES=("$SRC" "$HOME/.claude/CLAUDE.md")
[ -d "$HOME/.codex" ] && FILES+=("$HOME/.codex/AGENTS.md")
[ -d "$HOME/.gemini" ] && FILES+=("$HOME/.gemini/GEMINI.md")

titles_in() { grep '^## ' "$1" 2>/dev/null | sed 's/[[:space:]]*$//'; }

trim_end() { # drops trailing blank lines (awk rather than sed, whose scripts differ between GNU and macOS)
  awk '{ line[NR] = $0 } END { n = NR; while (n > 0 && line[n] ~ /^[ \t\r]*$/) n--; for (i = 1; i <= n; i++) print line[i] }'
}

section_of() { # <file> <title>: that section, from its title to the next "## " line
  awk -v t="$2" '{ l = $0; sub(/[ \t\r]+$/, "", l) } l == t { on = 1; print l; next } on && /^## / { exit } on { print l }' \
    "$1" 2>/dev/null | trim_end
}

backup() { # <file>: a dated copy, named after its folder (.claude/CLAUDE.md -> claude-CLAUDE.md-<date>)
  [ -s "$1" ] || return 0
  local d; d="$(basename "$(dirname "$1")")"
  mkdir -p "$BACKUP" && cp -p "$1" "$BACKUP/${d#.}-$(basename "$1")-$(date +%Y%m%d-%H%M%S)"
}

put_section() { # <file> <block file>: replace the section with the block's title in place, or add it at the end
  local f="$1" b="$2" t; t="$(head -1 "$b")"
  mkdir -p "$(dirname "$f")"; [ -e "$f" ] || : > "$f"
  if titles_in "$f" | grep -qxF "$t"; then
    awk -v t="$t" -v b="$b" '
      { l = $0; sub(/[ \t\r]+$/, "", l) }
      l == t && !done { while ((getline x < b) > 0) print x; print ""; skip = 1; done = 1; next }
      skip && /^## / { skip = 0 }
      !skip { print }' "$f" > "$TMP/out"
  else
    {
      cat "$f"
      if [ -s "$f" ]; then [ -n "$(tail -c1 "$f")" ] && echo; echo; fi
      cat "$b"
    } > "$TMP/out"
  fi
  cat "$TMP/out" > "$f"   # in place: a hard or symbolic link keeps pointing to the same file
}

write_section() { # <block file>: into the source and every file, each real file once, skipping equal ones
  local b="$1" t f i j dup
  t="$(head -1 "$b")"
  for i in "${!FILES[@]}"; do
    f="${FILES[$i]}"; dup=0
    for ((j = 0; j < i; j++)); do [ -e "$f" ] && [ "$f" -ef "${FILES[$j]}" ] && dup=1; done
    [ "$dup" = 1 ] && continue
    if [ "$(section_of "$f" "$t")" = "$(cat "$b")" ]; then echo "same=$t in $f"; continue; fi
    backup "$f" && put_section "$f" "$b" && echo "written=$t in $f"
  done
}

section() {
  sed 's/[[:space:]]*$//' | trim_end > "$TMP/block"   # same form as section_of, so equal blocks compare equal
  local t; t="$(head -1 "$TMP/block")"
  case "$t" in "## "?*) ;; *) echo "the block must start with a '## Title' line" >&2; return 2 ;; esac
  [ "$(grep -c '^## ' "$TMP/block")" = 1 ] || { echo "the block must hold one '## ' heading only" >&2; return 2; }
  write_section "$TMP/block"
}

sync() {
  [ -s "$SRC" ] || { echo "no_source=$SRC: write a section first" >&2; return 4; }
  local t
  while IFS= read -r t; do
    section_of "$SRC" "$t" > "$TMP/block"
    write_section "$TMP/block"
  done < <(titles_in "$SRC")
}

check() {
  [ -s "$SRC" ] || { echo "no_source=$SRC"; return 1; }
  local t f bad=0
  while IFS= read -r t; do
    for f in "${FILES[@]:1}"; do
      if [ "$(section_of "$f" "$t")" = "$(section_of "$SRC" "$t")" ]; then echo "ok=$t in $f"
      elif titles_in "$f" | grep -qxF "$t"; then echo "differs=$t in $f"; bad=1
      else echo "missing=$t in $f"; bad=1; fi
    done
  done < <(titles_in "$SRC")
  return $bad
}

case "${1:-}" in
  section) section ;;
  sync) sync ;;
  check) check ;;
  *) sed -n '2,/^set -uo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'; exit 2 ;;
esac
