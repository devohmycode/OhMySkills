#!/usr/bin/env bash
# Runs every test of the kit in throwaway folders: the real ~/.claude, ~/.agents and ~/.codex are never touched.
# OFFLINE=1 skips the tests that download from GitHub.
cd "$(dirname "$0")" || exit 1
status=0
bash test_skills.sh || status=1
bash test_rules.sh || status=1
PY=""
for p in "py -3" python3 python; do   # on Windows, python3 is often a Microsoft Store placeholder that fails
  if $p -c 'import sys; sys.exit(sys.version_info < (3, 8))' >/dev/null 2>&1; then PY="$p"; break; fi
done
if [ -n "$PY" ]; then $PY -I test_cli.py || status=1
else echo "FAIL no Python 3.8 or later found"; status=1; fi
[ "$status" = 0 ] && echo "== all tests passed" || echo "== some tests failed"
exit $status
