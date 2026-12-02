# Contributing

Thanks for helping. Issues and pull requests are welcome, in English or French.

## Before a pull request

```bash
bash tests/run.sh                          # every test, in throwaway folders (OFFLINE=1 skips GitHub downloads)
bash skills/skill-kit/scripts/skills.sh lint skills/*   # every skill of the kit
claude plugin validate .                   # the plugin and marketplace manifests, when Claude Code is installed
```

The same tests run on every push, on Windows, macOS and Linux. A change to a script comes with a test in `tests/`.

## Rules the code follows

- **Skills** are written in English, as plain instructions in the order read, act, report, stop. Each line must change what the agent does. Descriptions say what the skill does, then "Use when" with the user's own words.
- **Scripts** are bash that also runs on macOS's bash 3.2 and in Git Bash on Windows: no `mapfile`, no `${var,,}`, no `sed -i`, no GNU-only `sed` scripts (use `awk`). Messages are ASCII, as `key=value` lines that an agent can read.
- **Windows**: never `ln -s` (it copies without developer mode); links are directory junctions made by `skills.sh`. Never `python3` (often a Microsoft Store placeholder): `py -3`. Never a bare `bash` from PowerShell (it may be WSL's): `skills.cmd`.
- **Nothing is deleted** that a user may have edited: it goes to `~/.cache/removed-skills` or `~/.cache/brain-init`.
- **Line endings**: LF everywhere, CRLF for `.cmd` files (`.gitattributes` does it).
- **Python** in `tool-bridge` uses the standard library only, Python 3.8 or later.

## Releasing

1. Update `version` in `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`, and the tag in the `curl` line of both READMEs.
2. Merge to `main` once the tests pass on the three systems.
3. Tag and publish: `git tag vX.Y.Z && git push origin vX.Y.Z`, then `gh release create vX.Y.Z --generate-notes`. Bare skill names (`skills.sh install tool-bridge`) and `update` follow the newest `vX.Y.Z` tag.
