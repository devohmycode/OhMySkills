#!/usr/bin/env bash
# skill-kit: install, list, check, update and remove skills for Claude Code and Codex,
# on macOS, Linux and Windows (Git Bash, which Claude Code on Windows always has).
#
# One copy, links elsewhere:
#   every folder (default)   ~/.agents/skills/<name>       Codex reads it there; linked in ~/.claude/skills/<name>
#   one folder (--to <dir>)  <dir>/.agents/skills/<name>   linked in <dir>/.claude/skills/<name>
# On Windows the link is a directory junction: no admin rights, no developer mode. `ln -s` is never used
# there, because without developer mode Git Bash quietly copies the folder instead of linking it.
# A skill installed here keeps in <skill>/.source where it came from, so update can fetch it again, and a
# fingerprint of its files, so a skill edited since is never overwritten without --force.
# Removed skills, edited copies and replaced copies go to ~/.cache/removed-skills: nothing edited is deleted.
#
#   skills.sh available [<source>]                            what a source offers (default: this kit)
#   skills.sh install <source> [<skill>...|all] [--to <dir>] [--force]
#   skills.sh list    [--to <dir>]                            installed skills and where they came from
#   skills.sh check   [--to <dir>]                            missing or broken links, copies that drifted
#   skills.sh relink  <skill>...|all [--to <dir>] [--force]   make Claude Code use the shared copy
#   skills.sh update  [<skill>...] [--to <dir>] [--force]
#   skills.sh remove  <skill>... [--to <dir>]
#
# <source>: skill names of this kit, owner/repo, a GitHub link to a repo, folder or SKILL.md, or a local folder.
# Exit codes: 1 error, or check found something to fix; 2 usage, or several skills and none named;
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
  else echo "usage: skills.sh available|install|list|check|relink|update|remove ... (see the top of skills.sh)"; fi
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
TO="" FORCE=0 ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --to) [ $# -ge 2 ] || { echo "--to needs a folder" >&2; exit 2; }; TO="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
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

fingerprint() { # <folder>: one checksum of every file's path and content, .source left out
  (cd "$1" && find . -type f ! -path ./.source | LC_ALL=C sort | while IFS= read -r f; do echo "$f"; cat "$f"; done) \
    | cksum | tr -s ' \t' '-'
}
source_of() { sed -n 1p "$1/.source" 2>/dev/null | tr -d '\r'; }            # <installed folder>: where it came from
recorded() { sed -n 's/^fingerprint=//p' "$1/.source" 2>/dev/null | tr -d '\r'; }   # fingerprint at install time
edited_here() { local r; r="$(recorded "$1")"; [ -n "$r" ] && [ "$(fingerprint "$1")" != "$r" ]; }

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

fetch() { # <source>: sets BASE (the folder to search) and, for GitHub, REPO, REF and TOP (the repo root)
  local s="${1%/}" sub="" out
  REPO="" REF="" TOP=""
  if [ -d "$s" ]; then BASE="$(cd "$s" && pwd)"; return 0; fi
  s="${s#https://}"; s="${s#http://}"; s="${s#www.}"; s="${s#github.com/}"; s="${s%.git}"
  case "$s" in
    */*/tree/*|*/*/blob/*) REPO="$(echo "$s" | cut -d/ -f1-2)"; REF="$(echo "$s" | cut -d/ -f4)"; sub="$(echo "$s" | cut -d/ -f5-)" ;;
    */*) REPO="$(echo "$s" | cut -d/ -f1-2)"; sub="$(echo "$s" | cut -d/ -f3-)" ;;
    *) echo "not_a_source=$1" >&2; return 4 ;;
  esac
  [ "$REF" = HEAD ] && REF=""
  sub="${sub%/SKILL.md}"; sub="${sub%SKILL.md}"
  out="$TMP/src-$(echo "$REPO@${REF:-HEAD}" | tr '/' '_')"
  if [ ! -d "$out" ]; then
    mkdir -p "$out"
    if ! curl -fsSL "https://codeload.github.com/$REPO/tar.gz/${REF:-HEAD}" 2>/dev/null | tar -xzf - -C "$out" 2>/dev/null; then
      # a private repo: git uses the GitHub sign-in already saved on this computer, and never asks for one
      rm -rf "$out"; mkdir -p "$out"
      if ! GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git clone -q --depth 1 ${REF:+--branch "$REF"} \
          "https://github.com/$REPO.git" "$out/repo" </dev/null >/dev/null 2>&1; then
        rm -rf "$out"; echo "cannot_download=$REPO${REF:+ ($REF)}: check the link, or sign in to GitHub for a private repo" >&2; return 4
      fi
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
    echo "https://github.com/$REPO/tree/${REF:-HEAD}${rel:+/$rel}"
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
  if same_dir "$src" "$d"; then link "$name" && echo "installed=$name (already in place)"; return; fi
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
  rm -rf "$TMP/put-$name" && cp -R "$src" "$TMP/put-$name" || return 1   # copy first: the source may be the copy being replaced
  if [ -f "$d/.source" ] && [ -n "$(recorded "$d")" ] && ! edited_here "$d"; then
    rm -rf "${d:?}"              # untouched since it was installed: nothing to keep
  elif [ -e "$d" ] || is_link "$d"; then
    set_aside "$d" || return 1   # edited here, the user's own, or installed before fingerprints existed
  fi
  mkdir -p "$DEST" && mv "$TMP/put-$name" "$d" && rm -rf "$d/.git" "$d/.source" || return 1
  if [ -n "$from" ]; then printf '%s\nfingerprint=%s\n' "$from" "$(fingerprint "$d")" > "$d/.source"; fi
  link "$name" || return
  echo "installed=$name -> $d"
}

install() {
  [ $# -gt 0 ] || { echo "usage: skills.sh install <source> [<skill>...|all] [--to <dir>] [--force]" >&2; return 2; }
  local src="$1" want=() found d n hit status=0
  shift
  # bare names (no slash, not a folder) are skills of this kit
  if [ ! -d "$src" ] && [[ "$src" != */* ]]; then want=("$src" "$@"); src="$KIT"; else want=("$@"); fi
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
  fetch "${1:-$KIT}" || return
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
  local d n from lock; lock="$(dirname "$DEST")/.skill-lock.json"
  for d in "$DEST"/*/; do
    d="${d%/}"; [ -f "$d/SKILL.md" ] || continue
    n="$(basename "$d")"
    if [ -f "$d/.source" ]; then
      from="$(source_of "$d" | sed 's|https://github.com/||; s|/tree/.*||')"
      if edited_here "$d"; then from="$from (edited)"; fi
    elif grep -q "\"$n\": *{" "$lock" 2>/dev/null; then from="npx skills"
    else from=own; fi
    printf '%-24s %-28s %s\n' "$n" "$from" "$(describe "$d")"
  done
  same_dir "$CLAUDE" "$DEST" && return 0
  for d in "$CLAUDE"/*/; do
    d="${d%/}"
    if [ -f "$d/SKILL.md" ] && ! is_link "$d"; then printf '%-24s %-28s %s\n' "$(basename "$d")" claude-only "$(describe "$d")"; fi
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
  remove) remove "$@" ;;
  *) usage; exit 2 ;;
esac
