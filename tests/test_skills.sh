#!/usr/bin/env bash
# Tests skills/skill-kit/scripts/skills.sh in a throwaway HOME. OFFLINE=1 skips the GitHub downloads.
set -u
KITDIR="$(cd "$(dirname "$0")/.." && pwd)"
S="$KITDIR/skills/skill-kit/scripts/skills.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home"
export HOME="$T/home"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WIN=1 ;; *) WIN=0 ;; esac
pass=0 fail=0
ok() { if eval "$2"; then echo "PASS $1"; pass=$((pass + 1)); else echo "FAIL $1"; echo "$out" | sed 's/^/     /'; fail=$((fail + 1)); fi; }
run() { out="$(bash "$S" "$@" 2>&1)"; rc=$?; }
dir_link() { # <link> <target>
  if [ "$WIN" = 1 ]; then MSYS2_ARG_CONV_EXCL='*' cmd.exe /c mklink /J "$(cygpath -w "$1")" "$(cygpath -w "$2")" >/dev/null </dev/null
  else ln -s "$2" "$1"; fi
}
A="$HOME/.agents/skills" C="$HOME/.claude/skills" TRASH="$HOME/.cache/removed-skills"

echo "== skills.sh"
out=""; ok "syntax" 'bash -n "$S"'

run install "$KITDIR/skills" all
ok "install all from a local folder" '[ $rc = 0 ] && [ -f "$A/skill-kit/SKILL.md" ] && [ -f "$A/tool-bridge/SKILL.md" ] && [ -f "$A/brain-init/SKILL.md" ]'
ok "Claude Code sees them through links" '[ -L "$C/skill-kit" ] && [ -f "$C/skill-kit/SKILL.md" ]'
ok ".source keeps the origin and a fingerprint" '[ "$(sed -n 1p "$A/skill-kit/.source")" = "$KITDIR/skills/skill-kit" ] && grep -q "^fingerprint=[0-9]" "$A/skill-kit/.source"'
run check; ok "check: all ok" '[ $rc = 0 ] && [ "$(echo "$out" | grep -c "^ok=")" = "$(ls -d "$KITDIR"/skills/*/ | wc -l | tr -d " ")" ]'

run install "$KITDIR/skills" skill-kit
ok "untouched skill: reinstall replaces it, nothing set aside" '[ $rc = 0 ] && ! echo "$out" | grep -q set_aside='

echo "local edit" >> "$A/brain-init/SKILL.md"
run list; ok "list marks an edited skill" 'echo "$out" | grep -q "^brain-init .*(edited)"'
run update brain-init
ok "edited skill: update stops with exit 3" '[ $rc = 3 ] && echo "$out" | grep -q "changed=brain-init"'
ok "edited skill: the edit is kept" 'grep -q "local edit" "$A/brain-init/SKILL.md"'
run update brain-init --force
ok "--force installs anew" '[ $rc = 0 ] && ! grep -q "local edit" "$A/brain-init/SKILL.md"'
ok "--force keeps the edited copy aside" 'grep -q "local edit" "$TRASH"/brain-init-*/SKILL.md'

sed -n 1p "$A/tool-bridge/.source" > "$T/legacy" && cat "$T/legacy" > "$A/tool-bridge/.source"
run install "$KITDIR/skills" tool-bridge
ok "install made before fingerprints: set aside, then replaced" '[ $rc = 0 ] && echo "$out" | grep -q "set_aside=.*tool-bridge" && grep -q "^fingerprint=" "$A/tool-bridge/.source"'

mkdir -p "$A/mine" "$T/other/mine"
printf -- '---\nname: mine\ndescription: my own one\n---\n' > "$A/mine/SKILL.md"
printf -- '---\nname: mine\ndescription: another one\n---\n' > "$T/other/mine/SKILL.md"
run install "$T/other/mine"
ok "the user's own skill: exit 3, untouched" '[ $rc = 3 ] && grep -q "my own one" "$A/mine/SKILL.md"'
run check; ok "check: missing_link" '[ $rc = 1 ] && echo "$out" | grep -q "missing_link=mine"'
run relink mine; ok "relink" '[ $rc = 0 ] && [ -L "$C/mine" ]'

mkdir -p "$A/dup" && printf -- '---\nname: dup\n---\nA\n' > "$A/dup/SKILL.md" && cp -R "$A/dup" "$C/dup"
run check; ok "check: copy" 'echo "$out" | grep -q "copy=dup"'
run relink dup; ok "an identical copy is relinked and set aside" '[ $rc = 0 ] && [ -L "$C/dup" ] && ls "$TRASH" | grep -q "^dup-"'

mkdir -p "$A/dr" "$C/dr"
printf -- '---\nname: dr\n---\nA\n' > "$A/dr/SKILL.md"; printf -- '---\nname: dr\n---\nB\n' > "$C/dr/SKILL.md"
run check; ok "check: drifted" 'echo "$out" | grep -q "drifted=dr"'
run relink dr; ok "a drifted copy is refused" '[ $rc = 3 ] && [ ! -L "$C/dr" ] && grep -q "^B" "$C/dr/SKILL.md"'
run install "$C/dr" --force
ok "keeping Claude Code's copy makes it the shared one" '[ $rc = 0 ] && grep -q "^B" "$A/dr/SKILL.md" && [ -L "$C/dr" ] && [ ! -f "$A/dr/.source" ]'

run remove tool-bridge
ok "remove: set aside, link gone, source untouched" '[ $rc = 0 ] && [ ! -e "$A/tool-bridge" ] && [ ! -L "$C/tool-bridge" ] && ls "$TRASH" | grep -q "^tool-bridge-" && [ -f "$KITDIR/skills/tool-bridge/SKILL.md" ]'

mkdir -p "$T/gone/x" && printf -- '---\nname: x\n---\n' > "$T/gone/x/SKILL.md" && dir_link "$C/x" "$T/gone/x" && rm -rf "$T/gone"
run check; ok "check: broken_link" 'echo "$out" | grep -q "broken_link=x"'
run remove x; ok "remove a broken link" '[ $rc = 0 ] && [ ! -L "$C/x" ]'

if [ "${OFFLINE:-0}" != 1 ]; then
  run install devohmycode/OhMySkills; ok "GitHub repo with several skills: exit 2" '[ $rc = 2 ]'
  run install https://github.com/devohmycode/OhMySkills/tree/main/skills/tool-bridge
  ok "install from a GitHub link" '[ $rc = 0 ] && [ "$(sed -n 1p "$A/tool-bridge/.source")" = "https://github.com/devohmycode/OhMySkills/tree/main/skills/tool-bridge" ]'
  ok ".source records the commit" 'grep -Eq "^commit=[0-9a-f]{40}$" "$A/tool-bridge/.source"'
  run list; ok "list shows the commit" 'echo "$out" | grep -Eq "^tool-bridge +devohmycode/OhMySkills@[0-9a-f]{7}"'
  run update tool-bridge; ok "update from GitHub: nothing changed, nothing rewritten" '[ $rc = 0 ] && echo "$out" | grep -q "^up_to_date=tool-bridge" && [ -L "$C/tool-bridge" ]'
  run available devohmycode/OhMySkills; ok "available" 'echo "$out" | grep -q "^tool-bridge *installed"'
  run install nobody-xyz-4471/nothing-here; ok "missing repo: exit 4, no prompt" '[ $rc = 4 ]'
  mkdir -p "$T/latest"
  run install https://github.com/devohmycode/OhMySkills/tree/latest/skills/tool-bridge --to "$T/latest"
  ok "\"latest\": installed, and recorded as latest" '[ $rc = 0 ] && sed -n 1p "$T/latest/.agents/skills/tool-bridge/.source" | grep -q "/tree/latest/skills/tool-bridge$" && grep -Eq "^commit=[0-9a-f]{40}$" "$T/latest/.agents/skills/tool-bridge/.source"'
  mkdir -p "$T/bare"
  run install tool-bridge --to "$T/bare"
  ok "a bare kit name follows the latest release" '[ $rc = 0 ] && sed -n 1p "$T/bare/.agents/skills/tool-bridge/.source" | grep -q "devohmycode/OhMySkills/tree/latest/skills/tool-bridge$"'
fi

echo "-- dry run and up to date"
cp -R "$KITDIR/skills" "$T/kit"; mkdir -p "$T/dry"
run install "$T/kit" tool-bridge --to "$T/dry"; D="$T/dry/.agents/skills/tool-bridge"
run update --dry-run --to "$T/dry"; ok "dry run on an unchanged source: up_to_date" '[ $rc = 0 ] && echo "$out" | grep -q "^up_to_date=tool-bridge"'
echo "new line" >> "$T/kit/tool-bridge/SKILL.md"; echo "note" > "$T/kit/tool-bridge/notes.txt"
run update --dry-run --to "$T/dry"
ok "dry run lists the files that would change" '[ $rc = 0 ] && echo "$out" | grep -q "^would_update=tool-bridge" && echo "$out" | grep -q "changed  SKILL.md" && echo "$out" | grep -q "added    notes.txt"'
ok "dry run changes nothing" '! grep -q "new line" "$D/SKILL.md" && [ ! -e "$D/notes.txt" ]'
run update --to "$T/dry"; ok "update applies it" '[ $rc = 0 ] && grep -q "new line" "$D/SKILL.md" && [ -f "$D/notes.txt" ]'
run update --to "$T/dry"; ok "a second update finds it up to date" '[ $rc = 0 ] && echo "$out" | grep -q "^up_to_date=tool-bridge"'

echo "-- lint"
run lint "$KITDIR"/skills/*; ok "every skill of the kit passes lint" '[ $rc = 0 ] && [ "$(echo "$out" | grep -c "^ok=")" = "$(ls -d "$KITDIR"/skills/*/ | wc -l | tr -d " ")" ] && ! echo "$out" | grep -q "^error="'
B="$T/lint/badname"; mkdir -p "$B/scripts"
printf -- '---\nname: Bad_Name\ndescription: Does things: many of them\n---\nSee [the notes](references/notes.md).\n' > "$B/SKILL.md"
printf 'echo hi\r\n' > "$B/scripts/run.sh"
run lint "$B"
ok "lint: wrong name, unquoted \": \", CRLF script, missing link" '[ $rc = 1 ] && echo "$out" | grep -q "error=badname: name \"Bad_Name\": lowercase" && echo "$out" | grep -q "differs from the folder name" && echo "$out" | grep -q "without quotes" && echo "$out" | grep -q "CRLF" && echo "$out" | grep -q "links to references/notes.md"'
W="$T/lint/short"; mkdir -p "$W"
printf -- '---\nname: short\ndescription: >\n  Too short.\n---\nDo it.\n' > "$W/SKILL.md"
run lint "$W"; ok "lint: a folded description is read; short description only warns" '[ $rc = 0 ] && echo "$out" | grep -q "warn=short: description of 10 characters" && echo "$out" | grep -q "^ok=short"'

mkdir -p "$T/proj" && git -C "$T/proj" init -q
run install "$KITDIR/skills" skill-kit --to "$T/proj"
ok "--to: skill in the project, .claude/skills linked whole" '[ $rc = 0 ] && [ -f "$T/proj/.agents/skills/skill-kit/SKILL.md" ] && [ -L "$T/proj/.claude/skills" ] && [ -f "$T/proj/.claude/skills/skill-kit/SKILL.md" ]'
if [ "$WIN" = 1 ]; then
  ok "--to on Windows: the junction is ignored by git" 'grep -qx "/.claude/skills" "$T/proj/.gitignore" && [ -z "$(git -C "$T/proj" status --porcelain --untracked-files=all | grep "\.claude/skills")" ]'
fi
run check --to "$T/proj"; ok "check --to" '[ $rc = 0 ]'

out="$(bash -s -- < "$S" 2>&1)"; ok "run through a pipe: short usage" 'echo "$out" | grep -q "usage: skills.sh"'

if [ "$WIN" = 1 ]; then
  out="$(cmd.exe //c "$(cygpath -w "$KITDIR/skills/skill-kit/scripts/skills.cmd")" list </dev/null 2>&1)"; rc=$?
  ok "skills.cmd runs skills.sh through Git Bash" '[ $rc = 0 ] && echo "$out" | grep -q "^skill-kit "'
fi

echo "-- doctor"
if [ "$WIN" = 1 ]; then mkdir -p "$T/appdata" && export APPDATA="$(cygpath -w "$T/appdata")"; ENVF="$T/appdata/ohmyskills/.env"
else export XDG_CONFIG_HOME="$T/xdg"; ENVF="$T/xdg/ohmyskills/.env"; fi
run doctor
ok "doctor: everything the kit needs is there" '[ $rc = 0 ] && echo "$out" | grep -q "^ok=links" && echo "$out" | grep -q "^ok=skills" && echo "$out" | grep -q "^ok=python" && echo "$out" | grep -q "^doctor=ok"'
ok "doctor: lint problems of other skills only warn" 'echo "$out" | grep -q "^warn=lint"'
mkdir -p "$(dirname "$ENVF")" && printf '# keys\nTOOL_API_KEY=x\nexport OTHER_KEY="y"\n' > "$ENVF"
if [ "$WIN" = 0 ]; then chmod 644 "$ENVF"; fi
run doctor; ok "doctor: counts the keys of the shared key file" 'echo "$out" | grep -q "^ok=keys: .*2 key(s)"'
if [ "$WIN" = 0 ]; then
  ok "doctor: a key file other users can read is flagged" 'echo "$out" | grep -q "^warn=keys: other users can read"'
  chmod 600 "$ENVF"; run doctor; ok "doctor: an owner-only key file is fine" '! echo "$out" | grep -q "^warn=keys"'
fi
mkdir -p "$T/gone2/y" && printf -- '---\nname: y\n---\n' > "$T/gone2/y/SKILL.md" && dir_link "$C/y" "$T/gone2/y" && rm -rf "$T/gone2"
run doctor; ok "doctor: a broken link is an error" '[ $rc = 1 ] && echo "$out" | grep -q "^error=skills"'
rm -f "$C/y"

echo "== skills.sh: $pass passed, $fail failed"
[ "$fail" = 0 ]
