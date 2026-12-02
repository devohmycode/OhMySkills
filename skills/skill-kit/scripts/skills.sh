#!/usr/bin/env bash
# skill-kit: install, list, check, lint, update and remove skills for Claude Code and Codex,
# on macOS, Linux and Windows (Git Bash, which Claude Code on Windows always has; skills.cmd finds it).
#
# One copy, links elsewhere:
#   every folder (default)   ~/.agents/skills/<name>       Codex reads it there; linked in ~/.claude/skills/<name>
#   one folder (--to <dir>)  <dir>/.agents/skills/<name>   linked in <dir>/.claude/skills/<name>
# On Windows the link is a directory junction: no admin rights, no developer mode. `ln -s` is never used
# there, because without developer mode Git Bash quietly copies the folder instead of linking it.
# A skill installed here keeps in <skill>/.source where it came from, the commit it was taken at and a
# fingerprint of its files: update fetches it again, skips it when nothing changed, and never overwrites a
# skill edited here without --force. Removed and replaced copies go to ~/.cache/removed-skills.
#
#   skills.sh available [<source>]                            what a source offers (default: this kit)
#   skills.sh install <source> [<skill>...|all] [--to <dir>] [--force] [--dry-run]
#   skills.sh list    [--to <dir>]                            installed skills, where and when they came from
#   skills.sh check   [--to <dir>]                            missing or broken links, copies that drifted
#   skills.sh relink  <skill>...|all [--to <dir>] [--force]   make Claude Code use the shared copy
#   skills.sh update  [<skill>...] [--to <dir>] [--force] [--dry-run]
#   skills.sh lint    [<skill or folder>...] [--to <dir>]     check a skill before using or sharing it
#   skills.sh doctor                                          check everything the kit needs, change nothing
#   skills.sh remove  <skill>... [--to <dir>]
#
# <source>: skill names of this kit (from its latest release), owner/repo, a GitHub link to a repo, folder or
# SKILL.md, or a local folder. In a GitHub link, the branch "latest" means the newest vX.Y.Z tag.
# --dry-run shows what install or update would change, and changes nothing.
# Exit codes: 1 error, or check, lint or doctor found something to fix; 2 usage, or several skills and none named;
# 3 the name is taken by a skill not installed here, or the installed skill was edited here
#   (--force sets that copy aside and goes on); 4 not found.
set -uo pipefail

KIT=devohmycode/OhMySkills
TRASH="$HOME/.cache/removed-skills"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WIN=1 ;; *) WIN=0 ;; esac

usage() {
  local f="${BASH_SOURCE[0]:-}"
  if [ -f "$f" ]; then sed -n '2,/^set -uo/p' "$f" | sed -e '$d' -e 's/^# \{0,1\}//'
  else echo "usage: skills.sh available|install|list|check|relink|update|lint|doctor|remove ... (see the top of skills.sh)"; fi
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
TO="" FORCE=0 DRY=0 ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --to) [ $# -ge 2 ] || { echo "--to needs a folder" >&2; exit 2; }; TO="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --dry-run) DRY=1; shift ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
set -- ${ARGS[@]+"${ARGS[@]}"}

ROOT=""
if [ -n "$TO" ]; then
  ROOT="$(cd "$TO" 2>/dev/null && pwd)" || { echo "not_a_folder=$TO" >&2; exit 4; }
  DEST="$ROOT/.agents/skills" CLAUDE="$ROOT/.claude/skills"
else
  DEST="$HOME/.agents/skills" CLAUDE="$HOME/.claude/skills"
fi

# --- helpers ------------------------------------------------------------------------------------

field() { # <skill folder> <key>: one value of the SKILL.md header, without surrounding quotes
  sed -n "s/^$2:[[:space:]]*//p" "$1/SKILL.md" 2>/dev/null | head -1 | tr -d '\r' \
    | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'\$/\1/"
}
skill_name() { local n; n="$(field "$1" name)"; echo "${n:-$(basename "$1")}"; }
describe() { field "$1" description | cut -c1-100; }
real() { (cd "$1" 2>/dev/null && pwd -P); }
same_dir() { local a b; a="$(real "$1")" && b="$(real "$2")" && [ -n "$a" ] && [ "$a" = "$b" ]; }
is_link() { [ -L "$1" ]; }   # a junction counts as a link in Git Bash
set_aside() { mkdir -p "$TRASH" && mv "$1" "$TRASH/$(basename "$1")-$(date +%Y%m%d-%H%M%S)" && echo "set_aside=$1 -> $TRASH"; }
short() { local s="${1:-}"; echo "${s:0:7}"; }

files_of() { (cd "$1" && find . -type f ! -path ./.source ! -path './.git/*' | LC_ALL=C sort); }
fingerprint() { # <folder>: one checksum of every file's path and content, .source and .git left out
  files_of "$1" | (cd "$1" && while IFS= read -r f; do echo "$f"; cat "$f"; done) | cksum | tr -s ' \t' '-'
}
changes() { # <installed folder> <new folder>: one line per file added, removed or changed
  local f
  { files_of "$1"; files_of "$2"; } | LC_ALL=C sort -u | while IFS= read -r f; do
    if [ ! -f "$1/$f" ]; then echo "  added    ${f#./}"
    elif [ ! -f "$2/$f" ]; then echo "  removed  ${f#./}"
    elif ! cmp -s "$1/$f" "$2/$f"; then echo "  changed  ${f#./}"; fi
  done
}
source_of() { sed -n 1p "$1/.source" 2>/dev/null | tr -d '\r'; }                  # where it came from
recorded() { sed -n "s/^$2=//p" "$1/.source" 2>/dev/null | tr -d '\r'; }          # <folder> fingerprint|commit
edited_here() { local r; r="$(recorded "$1" fingerprint)"; [ -n "$r" ] && [ "$(fingerprint "$1")" != "$r" ]; }
write_source() { # <installed folder> <origin>: where it came from, the commit and the fingerprint of its files
  rm -f "$1/.source"; [ -n "$2" ] || return 0
  { echo "$2"; [ -n "$COMMIT" ] && echo "commit=$COMMIT"; echo "fingerprint=$(fingerprint "$1")"; } > "$1/.source"
}

up_to_root() { # <folder under ROOT>: the ../ that lead from it back to ROOT
  local p="${1#"$ROOT"}" out=""; p="${p#/}"
  while [ -n "$p" ]; do out="../$out"; case "$p" in */*) p="${p%/*}" ;; *) p="" ;; esac; done
  echo "$out"
}

make_link() { # <link> <target folder>: a junction on Windows, a symbolic link elsewhere
  if [ "$WIN" = 1 ]; then
    MSYS2_ARG_CONV_EXCL='*' cmd.exe /c mklink /J "$(cygpath -w "$1")" "$(cygpath -w "$2")" >/dev/null </dev/null
  elif [ -n "$TO" ]; then
    ln -sfn "$(up_to_root "$(dirname "$1")")${2#"$ROOT"/}" "$1"   # relative, so the folder can move
  else
    ln -sfn "$2" "$1"
  fi
}

ignore_junctions() { # Windows: git stores what a junction holds as plain files, so the skills would be committed twice
  [ "$WIN" = 1 ] && [ -n "$TO" ] || return 0
  git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
  local f="$ROOT/.gitignore" line="/.claude/skills"
  grep -qxF "$line" "$f" 2>/dev/null && return 0
  if [ -s "$f" ] && [ -n "$(tail -c1 "$f")" ]; then echo >> "$f"; fi
  echo "$line" >> "$f" && echo "gitignored=$line in $f (after a clone, run: skills.sh relink all --to <dir>)"
}

claude_dir() { # makes sure $CLAUDE exists; in --to mode a missing one becomes a link to $DEST
  [ -e "$CLAUDE" ] && return 0
  is_link "$CLAUDE" && rm -f "$CLAUDE"   # a link to nothing
  if [ -n "$TO" ]; then
    mkdir -p "$DEST" "$(dirname "$CLAUDE")" && make_link "$CLAUDE" "$DEST" && ignore_junctions
  else
    mkdir -p "$CLAUDE"
  fi
}

link() { # <name>: make Claude Code see $DEST/<name>
  local l="$CLAUDE/$1" t="$DEST/$1"
  claude_dir || return 1
  same_dir "$CLAUDE" "$DEST" && return 0
  if is_link "$l"; then
    same_dir "$l" "$t" && return 0
    rm -f "$l"   # removes the link itself, never what it points to
  elif [ -e "$l" ]; then
    if [ "$FORCE" != 1 ] && ! diff -rq -x .source "$t" "$l" >/dev/null 2>&1; then
      echo "drifted=$1: $l differs from $t (compare them; --force keeps $t)" >&2; return 3
    fi
    set_aside "$l" || return 1
  fi
  make_link "$l" "$t" || { echo "link_failed=$l" >&2; return 1; }
}

# --- sources ------------------------------------------------------------------------------------

remote_refs() { # <owner/repo>: its branches and tags, asked once per run; empty when git cannot reach it
  local f; f="$TMP/refs-$(echo "$1" | tr '/' '_')"
  [ -f "$f" ] || GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git ls-remote "https://github.com/$1.git" </dev/null > "$f" 2>/dev/null
  cat "$f"
}

resolve() { # REQ_REF -> REF ("latest": the newest vX.Y.Z tag, else the default branch) and COMMIT; both may stay empty
  local refs; refs="$(remote_refs "$REPO")"
  REF="$REQ_REF"
  if [ "$REF" = latest ]; then
    REF="$(printf '%s\n' "$refs" | sed -n 's|^[0-9a-f]*[[:space:]]*refs/tags/v\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$|\1|p' \
      | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
    REF="${REF:+v$REF}"
  fi
  COMMIT="$(printf '%s\n' "$refs" | awk -v r="$REF" '
    r == "" && $2 == "HEAD" { h = $1 }
    r != "" && $2 == "refs/tags/" r "^{}" { p = $1 }
    r != "" && $2 == "refs/tags/" r { t = $1 }
    r != "" && $2 == "refs/heads/" r { h = $1 }
    END { if (p) print p; else if (h) print h; else if (t) print t }')"
  case "$REF" in ""|*[!0-9a-f]*) ;; *) if [ -z "$COMMIT" ] && [ ${#REF} -ge 7 ]; then COMMIT="$REF"; fi ;; esac
  return 0
}

fetch() { # <source>: sets BASE (the folder to search) and, for GitHub, REPO, REQ_REF, REF, COMMIT and TOP
  local s="${1%/}" sub="" out
  REPO="" REQ_REF="" REF="" COMMIT="" TOP=""
  if [ -d "$s" ]; then BASE="$(cd "$s" && pwd)"; return 0; fi
  s="${s#https://}"; s="${s#http://}"; s="${s#www.}"; s="${s#github.com/}"; s="${s%.git}"
  case "$s" in
    */*/tree/*|*/*/blob/*) REPO="$(echo "$s" | cut -d/ -f1-2)"; REQ_REF="$(echo "$s" | cut -d/ -f4)"; sub="$(echo "$s" | cut -d/ -f5-)" ;;
    */*) REPO="$(echo "$s" | cut -d/ -f1-2)"; sub="$(echo "$s" | cut -d/ -f3-)" ;;
    *) echo "not_a_source=$1" >&2; return 4 ;;
  esac
  [ "$REQ_REF" = HEAD ] && REQ_REF=""
  sub="${sub%/SKILL.md}"; sub="${sub%SKILL.md}"
  resolve
  out="$TMP/src-$(echo "$REPO@${REF:-HEAD}" | tr '/' '_')"
  if [ ! -d "$out" ]; then
    mkdir -p "$out"
    # by commit when it is known, so the files are exactly the version recorded
    if ! curl -fsSL "https://codeload.github.com/$REPO/tar.gz/${COMMIT:-${REF:-HEAD}}" 2>/dev/null | tar -xzf - -C "$out" 2>/dev/null; then
      # a private repo: git uses the GitHub sign-in already saved on this computer, and never asks for one
      rm -rf "$out"; mkdir -p "$out"
      if ! GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git clone -q --depth 1 ${REF:+--branch "$REF"} \
          "https://github.com/$REPO.git" "$out/repo" </dev/null >/dev/null 2>&1; then
        rm -rf "$out"; echo "cannot_download=$REPO${REF:+ ($REF)}: check the link, or sign in to GitHub for a private repo" >&2; return 4
      fi
      [ -n "$COMMIT" ] || COMMIT="$(git -C "$out/repo" rev-parse HEAD 2>/dev/null)"
      rm -rf "$out/repo/.git"
    fi
  fi
  TOP="$(find "$out" -mindepth 1 -maxdepth 1 -type d | head -1)"
  BASE="$TOP${sub:+/$sub}"
  [ -d "$BASE" ] || { echo "not_found=$sub in $REPO" >&2; return 4; }
}

skills_in() { # the skill folders under BASE, one per line, leaving out skills nested inside another skill
  local d k kept=()
  while IFS= read -r d; do
    for k in ${kept[@]+"${kept[@]}"}; do case "$d/" in "$k"/*) continue 2 ;; esac; done
    kept+=("$d"); echo "$d"
  done < <(find "$BASE" -name SKILL.md -not -path '*/node_modules/*' -not -path '*/.git/*' 2>/dev/null | sed 's|/SKILL.md$||' | sort)
}

origin() { # <skill folder>: where it came from, as install accepts it; nothing for a copy already in place
  if [ -n "$REPO" ]; then
    local rel="${1#"$TOP"}"; rel="${rel#/}"
    echo "https://github.com/$REPO/tree/${REQ_REF:-HEAD}${rel:+/$rel}"
    return 0
  fi
  local r dr cr; r="$(real "$1")"; dr="$(real "$DEST")"; cr="$(real "$CLAUDE")"
  if { [ -n "$dr" ] && [[ "$r/" == "$dr"/* ]]; } || { [ -n "$cr" ] && [[ "$r/" == "$cr"/* ]]; }; then return 0; fi
  echo "$r"
}

# --- commands -----------------------------------------------------------------------------------

put() { # <skill folder>: copy it to $DEST/<name> and link it for Claude Code
  local src="$1" name d c from
  name="$(skill_name "$src")"; d="$DEST/$name"; c="$CLAUDE/$name"
  if same_dir "$src" "$d"; then
    if [ "$DRY" = 1 ]; then echo "up_to_date=$name (already in place)"; return 0; fi
    link "$name" && echo "installed=$name (already in place)"; return
  fi
  if [ "$FORCE" != 1 ]; then
    if { [ -e "$d" ] || is_link "$d"; } && [ ! -f "$d/.source" ]; then
      echo "exists=$name in $DEST, not installed by skill-kit: $(describe "$d")" >&2; return 3
    fi
    if [ -e "$c" ] && ! is_link "$c" && ! same_dir "$CLAUDE" "$DEST"; then
      echo "exists=$name in $CLAUDE, a separate copy: $(describe "$c")" >&2; return 3
    fi
    if [ -f "$d/.source" ] && edited_here "$d"; then
      echo "changed=$name: edited here since it was installed, kept as is (--force sets this copy aside and installs the new one)" >&2
      return 3
    fi
  fi
  from="$(origin "$src")"
  if [ -f "$d/.source" ] && ! edited_here "$d" && [ "$(recorded "$d" fingerprint)" = "$(fingerprint "$src")" ]; then
    if [ "$DRY" != 1 ]; then write_source "$d" "$from"; link "$name" || return; fi
    echo "up_to_date=$name"; return 0
  fi
  if [ "$DRY" = 1 ]; then
    if [ -e "$d" ] || is_link "$d"; then
      echo "would_update=$name${COMMIT:+ ($(short "$(recorded "$d" commit)") -> $(short "$COMMIT"))}"
      changes "$d" "$src"
    else
      echo "would_install=$name${COMMIT:+ ($(short "$COMMIT"))}"
    fi
    return 0
  fi
  rm -rf "$TMP/put-$name" && cp -R "$src" "$TMP/put-$name" || return 1   # copy first: the source may be the copy being replaced
  if [ -f "$d/.source" ] && [ -n "$(recorded "$d" fingerprint)" ] && ! edited_here "$d"; then
    rm -rf "${d:?}"              # untouched since it was installed: nothing to keep
  elif [ -e "$d" ] || is_link "$d"; then
    set_aside "$d" || return 1   # edited here, the user's own, or installed before fingerprints existed
  fi
  mkdir -p "$DEST" && mv "$TMP/put-$name" "$d" && rm -rf "$d/.git" || return 1
  write_source "$d" "$from"
  link "$name" || return
  echo "installed=$name -> $d${COMMIT:+ ($(short "$COMMIT"))}"
}

install() {
  [ $# -gt 0 ] || { echo "usage: skills.sh install <source> [<skill>...|all] [--to <dir>] [--force] [--dry-run]" >&2; return 2; }
  local src="$1" want=() found d n hit status=0
  shift
  # bare names (no slash, not a folder) are skills of this kit, from its latest release
  if [ ! -d "$src" ] && [[ "$src" != */* ]]; then want=("$src" "$@"); src="https://github.com/$KIT/tree/latest/skills"
  else want=("$@"); fi
  fetch "$src" || return
  found="$(skills_in)"
  [ -n "$found" ] || { echo "no_skill=no SKILL.md in $src" >&2; return 4; }
  if [ ${#want[@]} -eq 0 ]; then
    if [ "$(printf '%s\n' "$found" | wc -l)" -gt 1 ]; then
      echo "several skills in $src, name the ones to install, or all:" >&2
      while IFS= read -r d; do printf '  %-22s %s\n' "$(skill_name "$d")" "$(describe "$d")" >&2; done <<< "$found"
      return 2
    fi
    want=(all)
  fi
  for n in "${want[@]}"; do
    hit=0
    while IFS= read -r d; do
      if [ "$n" = all ] || [ "$(skill_name "$d")" = "$n" ] || [ "$(basename "$d")" = "$n" ]; then
        hit=1; put "$d" || status=$?
      fi
    done <<< "$found"
    [ "$hit" = 1 ] || { echo "unknown=$n (not in $src)" >&2; status=4; }
  done
  return $status
}

available() {
  fetch "${1:-https://github.com/$KIT/tree/latest/skills}" || return
  local d n state
  while IFS= read -r d; do
    n="$(skill_name "$d")"
    if [ -f "$DEST/$n/.source" ]; then state=installed; if edited_here "$DEST/$n"; then state=edited; fi
    elif [ -e "$DEST/$n" ] || [ -e "$CLAUDE/$n" ]; then state=taken
    else state=available; fi
    printf '%-22s %-10s %s\n' "$n" "$state" "$(describe "$d")"
  done < <(skills_in)
}

list() {
  local d n from lock commit; lock="$(dirname "$DEST")/.skill-lock.json"
  for d in "$DEST"/*/; do
    d="${d%/}"; [ -f "$d/SKILL.md" ] || continue
    n="$(basename "$d")"
    if [ -f "$d/.source" ]; then
      from="$(source_of "$d" | sed 's|https://github.com/||; s|/tree/.*||')"
      commit="$(recorded "$d" commit)"; [ -n "$commit" ] && from="$from@$(short "$commit")"
      if edited_here "$d"; then from="$from (edited)"; fi
    elif grep -q "\"$n\": *{" "$lock" 2>/dev/null; then from="npx skills"
    else from=own; fi
    printf '%-24s %-32s %s\n' "$n" "$from" "$(describe "$d")"
  done
  same_dir "$CLAUDE" "$DEST" && return 0
  for d in "$CLAUDE"/*/; do
    d="${d%/}"
    if [ -f "$d/SKILL.md" ] && ! is_link "$d"; then printf '%-24s %-32s %s\n' "$(basename "$d")" claude-only "$(describe "$d")"; fi
  done
  return 0
}

check() {
  local d n c bad=0
  if same_dir "$CLAUDE" "$DEST"; then echo "ok=all ($CLAUDE is $DEST)"; return 0; fi
  for d in "$DEST"/*/; do
    d="${d%/}"; [ -f "$d/SKILL.md" ] || continue
    n="$(basename "$d")"; c="$CLAUDE/$n"
    if is_link "$c"; then
      if same_dir "$c" "$d"; then echo "ok=$n"; else echo "wrong_link=$n ($c points elsewhere)"; bad=1; fi
    elif [ -d "$c" ]; then
      bad=1
      if diff -rq -x .source "$d" "$c" >/dev/null 2>&1; then echo "copy=$n (same content as $d)"
      else echo "drifted=$n ($c differs from $d)"; fi
    else
      echo "missing_link=$n (Claude Code does not see it)"; bad=1
    fi
  done
  for c in "$CLAUDE"/*; do
    if is_link "$c" && [ ! -e "$c" ]; then echo "broken_link=$(basename "$c")"; bad=1; fi
  done
  return $bad
}

relink() {
  [ $# -gt 0 ] || { echo "usage: skills.sh relink <skill>...|all [--to <dir>] [--force]" >&2; return 2; }
  local names=() n d status=0
  if [ "$1" = all ]; then
    for d in "$DEST"/*/; do [ -f "$d/SKILL.md" ] && names+=("$(basename "$d")"); done
  else names=("$@"); fi
  for n in ${names[@]+"${names[@]}"}; do
    if [ ! -f "$DEST/$n/SKILL.md" ]; then echo "missing=$n (not in $DEST)" >&2; status=4; continue; fi
    if link "$n"; then echo "linked=$n"; else status=$?; fi
  done
  return $status
}

update() {
  local names=("$@") d n status=0
  if [ ${#names[@]} -eq 0 ]; then
    for d in "$DEST"/*/; do [ -f "$d.source" ] && names+=("$(basename "$d")"); done
  fi
  [ ${#names[@]} -gt 0 ] || { echo "nothing installed by skill-kit in $DEST"; return 0; }
  for n in "${names[@]}"; do
    if [ ! -f "$DEST/$n/.source" ]; then echo "skipped=$n (not installed by skill-kit)" >&2; continue; fi
    install "$(source_of "$DEST/$n")" || status=$?   # an edited skill stops at exit 3 unless --force
  done
  return $status
}

# --- lint ---------------------------------------------------------------------------------------

header_value() { # <SKILL.md> <key>: its value in the header, continuation lines and > or | blocks joined
  awk -v k="$2" '
    { sub(/\r$/, "") }
    NR == 1 { if ($0 !~ /^---[ \t]*$/) exit; next }
    /^---[ \t]*$/ { exit }
    on && /^[ \t]/ { sub(/^[ \t]+/, ""); v = v (v == "" ? "" : " ") $0; next }
    on { exit }
    index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); if (v ~ /^[>|][-+]?$/) v = ""; on = 1 }
    END { if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v) - 2); print v }' "$1"
}

LINT_BAD=0
lint_err() { echo "error=$1: $2"; LINT_BAD=1; }
lint_warn() { echo "warn=$1: $2"; }

lint_one() { # <skill folder>: error= and warn= lines, then ok= when there is no error
  local d="${1%/}" n m name desc raw f t
  n="$(basename "$d")"; m="$d/SKILL.md"; LINT_BAD=0
  if [ ! -f "$m" ]; then lint_err "$n" "no SKILL.md in $d"; return 1; fi
  if [ "$(head -1 "$m" | tr -d '\r')" != "---" ] || ! sed -n '2,$p' "$m" | tr -d '\r' | grep -qx -- '---'; then
    lint_err "$n" "SKILL.md must start with a header between two --- lines"; return 1
  fi
  name="$(header_value "$m" name)"; desc="$(header_value "$m" description)"
  if [ -z "$name" ]; then lint_err "$n" "no name in the header"
  else
    printf '%s' "$name" | grep -Eq '^[a-z0-9]+(-[a-z0-9]+)*$' || lint_err "$n" "name \"$name\": lowercase letters, digits and single dashes only"
    [ ${#name} -le 64 ] || lint_err "$n" "name longer than 64 characters"
    [ "$name" = "$n" ] || lint_err "$n" "name \"$name\" differs from the folder name \"$n\""
  fi
  raw="$(sed -n 's/^description:[[:space:]]*//p' "$m" | head -1 | tr -d '\r')"
  case "$raw" in
    \"*|\'*|'>'*|'|'*) ;;
    *': '*) lint_err "$n" "the description holds \": \" without quotes, which breaks the header: put it in double quotes" ;;
    *' #'*) lint_warn "$n" "the description holds \" #\" without quotes: the rest of the line is read as a comment" ;;
  esac
  if [ -z "$desc" ]; then lint_err "$n" "no description: the agent could never choose this skill"
  elif [ ${#desc} -gt 1024 ]; then lint_err "$n" "description of ${#desc} characters: the limit is 1024"
  else
    [ ${#desc} -ge 50 ] || lint_warn "$n" "description of ${#desc} characters: say what it does and when to use it"
    [ ${#desc} -le 500 ] || lint_warn "$n" "description of ${#desc} characters: shorter ones are matched better"
    printf '%s' "$desc" | grep -Eqi 'use (it )?(when|for)' || lint_warn "$n" "no \"Use when\" in the description: say which words should start it"
  fi
  [ -n "$(tr -d '\r' < "$m" | awk 'f >= 2 && NF { print; exit } /^---$/ { f++ }')" ] || lint_warn "$n" "SKILL.md has a header but no instructions"
  for f in "$d"/scripts/*.sh; do
    [ -f "$f" ] || continue
    if [ -n "$(tr -cd '\r' < "$f")" ]; then lint_err "$n" "${f#"$d"/} has CRLF line endings, which bash refuses"
    elif ! bash -n "$f" 2>/dev/null; then lint_err "$n" "${f#"$d"/} does not parse (bash -n)"; fi
  done
  while IFS= read -r t; do
    t="${t%%#*}"; t="${t%% *}"
    case "$t" in ''|http://*|https://*|mailto:*|/*|'<'*) continue ;; esac
    [ -e "$d/$t" ] || lint_err "$n" "SKILL.md links to $t, which is not in the skill"
  done < <(grep -oE '\]\([^)]+\)' "$m" | sed -E 's/^\]\((.*)\)$/\1/')
  if [ "$LINT_BAD" = 0 ]; then echo "ok=$n"; fi
  return $LINT_BAD
}

lint() {
  local t d status=0 targets=("$@")
  if [ ${#targets[@]} -eq 0 ]; then
    for d in "$DEST"/*/; do [ -f "$d/SKILL.md" ] && targets+=("${d%/}"); done
  fi
  [ ${#targets[@]} -gt 0 ] || { echo "nothing to lint in $DEST"; return 0; }
  for t in "${targets[@]}"; do
    if [ -d "$t" ]; then d="$t"; elif [ -d "$DEST/$t" ]; then d="$DEST/$t"
    else echo "missing=$t" >&2; status=4; continue; fi
    lint_one "$d" || status=1
  done
  return $status
}

# --- doctor -------------------------------------------------------------------------------------

shared_env() { # the key file shared by every command line made with tool-bridge
  if [ -n "${OHMYSKILLS_ENV_FILE:-}" ]; then echo "$OHMYSKILLS_ENV_FILE"
  elif [ "$WIN" = 1 ]; then echo "$(cygpath -u "${APPDATA:-$USERPROFILE\\AppData\\Roaming}")/ohmyskills/.env"
  else echo "${XDG_CONFIG_HOME:-$HOME/.config}/ohmyskills/.env"; fi
}

doctor() { # one line per check, ok=, warn= or error=; exit 1 only when something the kit needs is broken
  local bad=0 p py="" v out agents="" rules envf shown perm TO=""
  say() { echo "$1=$2: $3"; if [ "$1" = error ]; then bad=1; fi; }
  say ok bash "$BASH_VERSION$([ "$WIN" = 1 ] && echo ', Git Bash')"
  for p in curl tar; do
    if command -v "$p" >/dev/null 2>&1; then say ok "$p" found; else say error "$p" "missing: skills cannot be downloaded from GitHub"; fi
  done
  if command -v git >/dev/null 2>&1; then say ok git "$(git --version 2>/dev/null | cut -d' ' -f3)"
  else say warn git "missing: no version numbers, no private repositories"; fi
  for p in "py -3" python3 python; do
    if [ "$WIN" = 0 ] && [ "$p" = "py -3" ]; then continue; fi
    if v="$($p -c 'import sys; print("%d.%d.%d" % sys.version_info[:3]); sys.exit(sys.version_info < (3, 8))' 2>/dev/null)"; then py="$p"; break; fi
  done
  if [ -n "$py" ]; then say ok python "$py, $v"
  else say warn python "no Python 3.8 or later: tool-bridge needs it for the command lines it writes"; fi
  if [ "$WIN" = 1 ] && command -v python3 >/dev/null 2>&1 && ! python3 -c 1 >/dev/null 2>&1; then
    say warn python3 "the Microsoft Store placeholder answers: always run py -3"
  fi
  mkdir -p "$TMP/link-target"
  if make_link "$TMP/link-test" "$TMP/link-target" 2>/dev/null && is_link "$TMP/link-test" && same_dir "$TMP/link-test" "$TMP/link-target"; then
    say ok links "$([ "$WIN" = 1 ] && echo 'directory junctions work' || echo 'symbolic links work')"
  else
    say error links "cannot link a folder here: Claude Code would not see the skills"
  fi
  rm -f "$TMP/link-test"
  [ -d "$HOME/.claude" ] && agents="$agents, Claude Code"
  [ -d "$HOME/.codex" ] && agents="$agents, Codex"
  [ -d "$HOME/.gemini" ] && agents="$agents, Gemini CLI"
  if [ -n "$agents" ]; then say ok agents "${agents#, }"; else say warn agents "no ~/.claude, ~/.codex or ~/.gemini yet"; fi
  if out="$(check 2>&1)"; then say ok skills "$(echo "$out" | grep -c '^ok=') seen by Claude Code"
  else say error skills "$(echo "$out" | grep -vc '^ok=') link problem(s): run skills.sh check"; fi
  out="$(lint 2>&1)"
  if echo "$out" | grep -q '^error='; then
    say warn lint "$(echo "$out" | grep '^error=' | cut -d: -f1 | sort -u | wc -l | tr -d ' ') skill(s) with errors: run skills.sh lint"
  else say ok lint "no error in $(echo "$out" | grep -c '^ok=') skill(s)"; fi
  rules="$DEST/brain-init/scripts/rules.sh"
  if [ -f "$rules" ] && [ -s "$HOME/.agents/AGENTS.md" ]; then
    if out="$(bash "$rules" check 2>&1)"; then say ok rules "the global rules are the same for every agent"
    else say warn rules "$(echo "$out" | grep -vc '^ok=') difference(s) between agents: run rules.sh sync"; fi
  else say ok rules "none written by brain-init yet"; fi
  envf="$(shared_env)"; shown="$envf"; [ "$WIN" = 1 ] && shown="$(cygpath -w "$envf")"
  if [ -f "$envf" ]; then
    say ok keys "$shown, $(grep -cE '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' "$envf") key(s)"
    perm="$(ls -l "$envf" | cut -c5-10)"
    if [ "$WIN" = 0 ] && [[ "$perm" == *r* ]]; then say warn keys "other users can read $envf: chmod 600 it"; fi
  else say ok keys "no shared key file yet ($shown)"; fi
  if [ "$bad" = 0 ]; then echo "doctor=ok"; else echo "doctor=problems: fix the error= lines"; fi
  return $bad
}

remove() {
  [ $# -gt 0 ] || { echo "usage: skills.sh remove <skill>... [--to <dir>]" >&2; return 2; }
  local n status=0
  for n in "$@"; do
    if [ -e "$DEST/$n" ] || is_link "$DEST/$n"; then
      set_aside "$DEST/$n" >/dev/null || { status=1; continue; }
      if is_link "$CLAUDE/$n" && [ ! -e "$CLAUDE/$n" ]; then rm -f "$CLAUDE/$n"; fi   # its link now points nowhere
      echo "removed=$n (kept in $TRASH)"
    elif is_link "$CLAUDE/$n"; then
      rm -f "$CLAUDE/$n" && echo "removed=$n (a link only)"
    elif [ -e "$CLAUDE/$n" ]; then
      set_aside "$CLAUDE/$n" >/dev/null && echo "removed=$n (kept in $TRASH)" || status=1
    else
      echo "missing=$n" >&2; status=4
    fi
  done
  return $status
}

case "$cmd" in
  available) available "$@" ;;
  install) install "$@" ;;
  list) list ;;
  check) check ;;
  relink) relink "$@" ;;
  update) update "$@" ;;
  lint) lint "$@" ;;
  doctor) doctor ;;
  remove) remove "$@" ;;
  *) usage; exit 2 ;;
esac
