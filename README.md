# OhMySkills

Three skills that give your coding agent a memory: who you are, one place for every project, your tools and your methods. They work with Claude Code and Codex, on Windows, macOS and Linux.

[Lire en français](README.fr.md)

| Skill | What it does | Start it with |
| --- | --- | --- |
| [`brain-init`](skills/brain-init/SKILL.md) | Interviews you, then builds your "brain": one folder per project, an `AGENTS.md` that tells every agent who you are and where things are, and your working style in the global rules. | "Set up my brain in this folder" |
| [`tool-bridge`](skills/tool-bridge/SKILL.md) | Connects a tool such as Notion or Stripe: installs its official command line, or writes a small Python one over its API, then a skill to use it from any folder. | `/tool-bridge notion` |
| [`skill-kit`](skills/skill-kit/SKILL.md) | Installs, updates, checks and removes skills, and turns a task you just did into a new skill. | "Install this skill: <link>", "turn this into a skill" |

## Install

In the Claude app, **Code** tab, send:

```text
Install these skills: https://github.com/devohmycode/OhMySkills
```

Or in a terminal (Git Bash on Windows):

```bash
curl -fsSL https://raw.githubusercontent.com/devohmycode/OhMySkills/main/skills/skill-kit/scripts/skills.sh | bash -s -- install all
```

Agents: install with `skills/skill-kit/scripts/skills.sh install all`, as in the command above. Never copy the skill folders by hand.

Then, each step in a new session:

1. Create a folder (for example `brain`), open it in Claude and say "Set up my brain in this folder".
2. Type `/tool-bridge <tool>` for each tool you use every day.
3. Do a task with Claude once, then say "turn this into a skill".

## What changes on Windows

Kits of this kind rely on symbolic links, which Windows only creates in developer mode. Without it, Git Bash quietly copies the folder instead, and the copies drift apart. OhMySkills avoids every link it cannot make:

- A skill lives once, in `~/.agents/skills/<name>`, where Codex reads it. Claude Code sees it through a **directory junction** in `~/.claude/skills/`, which needs no admin rights. `skills.sh check` finds missing links and copies that drifted.
- `rules.sh` writes the global rules straight into `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, as sections it can replace later. It keeps their source in `~/.agents/AGENTS.md` and leaves the rest of each file alone. Claude Code ignores an `@~/…` import that points outside the project, so the rules are not imported.
- Claude Code does not read `AGENTS.md` on its own, so the brain gets a one-line `CLAUDE.md` that imports it: `@AGENTS.md`.
- Python runs with `py -3`: on Windows, `python3` is often a Microsoft Store placeholder.
- Command lines made by `tool-bridge` save keys in `%APPDATA%`, print UTF-8 and read JSON bodies from a file (`--data @body.json`), so nothing has to be quoted in PowerShell.
- Scripts are bash and run in Git Bash, which Claude Code on Windows always has. `.gitattributes` keeps them in LF line endings, without which bash stops.

## Make your own skill

A skill is a folder `skills/<name>/` holding a `SKILL.md`. Its header has a `name` and a `description` that says what it does, then "Use when" with the words you would type: the agent picks skills from their description alone. Put commands that never change in `scripts/` and long material in `references/`, and say in the body when to open each. `skill-kit` walks you through it.

## Tests

`bash tests/run.sh` tests the scripts in throwaway folders, so your real `~/.claude`, `~/.agents` and `~/.codex` are never touched (`OFFLINE=1` skips the GitHub downloads). They also run on every push, on Windows, macOS and Linux.

## Security

This repository holds no key and no personal data. Keys stay on your computer (`%APPDATA%\<tool>-cli` on Windows, `~/.config/<tool>-cli` elsewhere): never commit them.

## Credits

Inspired by [Melvynx/ai-sprint-skills](https://github.com/Melvynx/ai-sprint-skills) (MIT), rewritten to work on Windows.

## License

[MIT](LICENSE)
