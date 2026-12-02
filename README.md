# OhMySkills

Five skills that give your coding agent a memory: who you are, one place for every project, your tools and your methods. They work with Claude Code and Codex, on Windows, macOS and Linux.

[Lire en français](README.fr.md)

| Skill | What it does | Start it with |
| --- | --- | --- |
| [`brain-init`](skills/brain-init/SKILL.md) | Interviews you, then builds your "brain": one folder per project, an `AGENTS.md` that tells every agent who you are and where things are, and your working style in the global rules. | "Set up my brain in this folder" |
| [`brain-open`](skills/brain-open/SKILL.md) | Picks a project up: reads what the brain knows about it and says in three lines where it stands and what comes next. | "Open project X" |
| [`brain-save`](skills/brain-save/SKILL.md) | Files the session into its project: where it stands, decisions with their reasons, next steps, today's journal, then a commit. | "Save" |
| [`tool-bridge`](skills/tool-bridge/SKILL.md) | Connects a tool such as Notion or Stripe: installs its official command line, or writes a small Python one over its API, then a skill to use it from any folder. | `/tool-bridge notion` |
| [`skill-kit`](skills/skill-kit/SKILL.md) | Installs, updates, checks and removes skills, and turns a task you just did into a new skill. | "Install this skill: <link>", "turn this into a skill" |

## Install

In the Claude app, **Code** tab, send:

```text
Install these skills: https://github.com/devohmycode/OhMySkills
```

Or in a terminal (Git Bash on Windows). The installer comes from a fixed version, and installs the skills of the latest release:

```bash
curl -fsSL https://raw.githubusercontent.com/devohmycode/OhMySkills/v1.1.0/skills/skill-kit/scripts/skills.sh | bash -s -- install all
```

Or as a Claude Code plugin, for Claude Code only (the skills then show as `ohmyskills:<name>`; use one way or the other, not both):

```text
/plugin install ohmyskills --marketplace devohmycode/OhMySkills
```

Agents: install with `skills/skill-kit/scripts/skills.sh install all`, as in the command above. Never copy the skill folders by hand.

Then, each step in a new session:

1. Create a folder (for example `brain`), open it in Claude and say "Set up my brain in this folder".
2. Type `/tool-bridge <tool>` for each tool you use every day.
3. Do a task with Claude once, then say "turn this into a skill".

## Versions and updates

Releases are tagged `vX.Y.Z` ([changes](https://github.com/devohmycode/OhMySkills/releases)). `skills.sh update --dry-run` shows what an update would change, file by file, before anything moves. Each installed skill records the commit it came from (`skills.sh list` shows it) and a fingerprint of its files: a skill you edited is never overwritten without `--force`, and even then your copy is kept in `~/.cache/removed-skills`.

`skills.sh doctor` checks everything at once and changes nothing: Git Bash, curl, tar, git, Python, links, the agents found, installed skills, lint, the global rules and the shared key file.

## Command lines made by tool-bridge

When a tool has no official command line, `tool-bridge` writes one: a single Python file, standard library only, filled from the tool's API docs. What it does for the agent:

- **Every endpoint.** With the API's OpenAPI spec, `ops <words>` lists the matching endpoints with their parameters, and `api <METHOD> <path>` calls any of them.
- **Short answers.** `--limit` and `--fields id,owner.login` trim lists, `--max-chars` cuts long texts, `--out file.json` writes the answer to a file and prints only its path.
- **Several calls, one answer.** `script task.py` runs a short Python script that uses `api` (`api.get`, `api.all` for every page, `api.post`, `api.command`) and prints only the result: the pages in between never reach the conversation.
- **Safe by default.** `--dry-run` shows a request with the key hidden; a DELETE needs `--yes`; busy APIs (HTTP 429, 503) are retried; `--all` follows pages only on the same host.
- **Keys.** `login` saves the key encrypted with DPAPI on Windows, with a secret of its own so no other program using DPAPI reads it back (owner-only file elsewhere). Or put every key in one file, `<VAR>=<key>` per line: `%APPDATA%\ohmyskills\.env` on Windows, `~/.config/ohmyskills/.env` elsewhere (`OHMYSKILLS_ENV_FILE` moves it). `auth` says where a key was found, without showing it.

## What changes on Windows

Kits of this kind rely on symbolic links, which Windows only creates in developer mode. Without it, Git Bash quietly copies the folder instead, and the copies drift apart. OhMySkills avoids every link it cannot make:

- A skill lives once, in `~/.agents/skills/<name>`, where Codex reads it. Claude Code sees it through a **directory junction** in `~/.claude/skills/`, which needs no admin rights. `skills.sh check` finds missing links and copies that drifted.
- `rules.sh` writes the global rules straight into `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` and `~/.gemini/GEMINI.md`, as sections it can replace later. It keeps their source in `~/.agents/AGENTS.md` and leaves the rest of each file alone. Claude Code ignores an `@~/…` import that points outside the project, so the rules are not imported.
- Claude Code does not read `AGENTS.md` on its own, so the brain gets a one-line `CLAUDE.md` that imports it: `@AGENTS.md`.
- Python runs with `py -3`: on Windows, `python3` is often a Microsoft Store placeholder.
- Command lines made by `tool-bridge` keep the key encrypted with Windows DPAPI, print UTF-8 and read JSON bodies from a file (`--data @body.json`), so nothing has to be quoted in PowerShell.
- Scripts are bash and run in Git Bash, which Claude Code on Windows always has. From PowerShell or cmd, `skills.cmd` and `rules.cmd` find Git Bash, never the `bash` of WSL. `.gitattributes` keeps the scripts in LF line endings, without which bash stops.

## Make your own skill

A skill is a folder `skills/<name>/` holding a `SKILL.md`. Its header has a `name` and a `description` that says what it does, then "Use when" with the words you would type: the agent picks skills from their description alone. Put commands that never change in `scripts/` and long material in `references/`, and say in the body when to open each. `skill-kit` walks you through it, and `skills.sh lint <skill>` checks it before you use or share it.

## Tests

`bash tests/run.sh` tests the scripts in throwaway folders, so your real `~/.claude`, `~/.agents` and `~/.codex` are never touched (`OFFLINE=1` skips the GitHub downloads). They also run on every push, on Windows, macOS and Linux. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Security

This repository holds no key and no personal data. Keys stay on your computer: saved by `login`, encrypted in `%APPDATA%\<tool>-cli` on Windows and readable by you only in `~/.config/<tool>-cli` elsewhere; or in the shared key file, in plain text, which `skills.sh doctor` flags when other users can read it. Never commit them.

## Credits

Inspired by [Melvynx/ai-sprint-skills](https://github.com/Melvynx/ai-sprint-skills) (MIT), rewritten to work on Windows.

## License

[MIT](LICENSE)
