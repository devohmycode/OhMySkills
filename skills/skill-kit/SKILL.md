---
name: skill-kit
description: Installs, updates, lists, checks, removes, creates and improves skills for Claude Code and Codex, for every folder or one project, on Windows, macOS or Linux. Use when the user says "install this skill", pastes a skill link, "remove this skill", "update my skills", "check my skills", "turn this into a skill", or a skill misbehaves.
argument-hint: "[install|remove|update|list|check|create|improve|audit] [skill or link]"
---

A skill is a folder with a `SKILL.md` that teaches the agent one workflow, which it then runs on its own when the user's words match the skill's description. Talk to the user in their language, briefly and without jargon: say "for every folder" or "only in this project", never "symlink", "junction", "frontmatter" or "repo".

A skill exists once and is linked everywhere else, because two copies always end up different:
- For every folder (the default): `~/.agents/skills/<name>/`, where Codex reads it, linked into `~/.claude/skills/<name>` for Claude Code.
- Only for the brain or one project: `<folder>/.agents/skills/<name>/`, linked into `<folder>/.claude/skills/`. The brain's path is in the `## Brain` section of `~/.claude/CLAUDE.md`.

[scripts/skills.sh](scripts/skills.sh) does every install, update, link and removal: never copy, link or delete skill folders by hand. On Windows it links with a directory junction, which needs no admin rights; `ln -s` there quietly makes a copy instead. Run it with `bash` (Git Bash on Windows, which Claude Code always installs; from PowerShell: `& "$env:ProgramFiles\Git\bin\bash.exe" <path>/skills.sh ...`). If you read this skill from a link rather than a local folder, download the script first: `curl -fsSL https://raw.githubusercontent.com/devohmycode/OhMySkills/main/skills/skill-kit/scripts/skills.sh -o <scratch>/skills.sh`. Add `--to <folder>` to any command to work in the brain or a project instead of every folder.

To install: a source is skill names of this kit (`tool-bridge brain-init`, or `all`), a GitHub repo (`owner/repo`), a GitHub link to a skill folder or its `SKILL.md`, or a local folder.
1. When the user asks what they can install, run `bash skills.sh available [<source>]` and show each skill with one line on what it lets them ask.
2. Choose every folder unless the skill only makes sense in the brain or one project, then run `bash skills.sh install <source> [<skill>...]`. Exit 2 with a list means the source holds several skills: ask which ones, or `all`. Exit 3 means the name is taken by a skill not installed this way: compare the two descriptions; if it is the same skill, rerun with `--force` (the old one is set aside, not deleted), otherwise ask, since it may be the user's own. Exit 4: check the name with `available`, or the link.
3. Check that `~/.claude/skills/<name>/SKILL.md` (or `<folder>/.claude/skills/<name>/SKILL.md`) opens, then tell the user the skill works from their next session, with a sentence that starts it.

To see and repair what is installed: `bash skills.sh list` shows each skill and where it came from (`own` is one they made or installed another way, `npx skills` one installed with that tool, `claude-only` one Codex cannot see; offer to move it with `install <its folder> --force`). `bash skills.sh check` gives one line per skill. Fix `missing_link`, `copy`, `wrong_link` and `broken_link` with `bash skills.sh relink <name>`. For `drifted`, show the user what differs (`diff -r <shared> <claude copy>`) and ask which version to keep: the shared one is `relink <name> --force`; Claude Code's is `install ~/.claude/skills/<name> --force`.

To update: `bash skills.sh update [<skill>...]` fetches again every skill it installed. A skill edited here since its install is never overwritten: it stops with `changed=<name>` and exit 3 (`list` marks it `(edited)`). Tell the user their edit is kept, and replace it only on their yes with `update <name> --force`, which sets their copy aside in `~/.cache/removed-skills`. To remove: confirm the names in one line, then `bash skills.sh remove <skill>...`; the folders go to `~/.cache/removed-skills`, so moving one back undoes it.

To create one:
1. Ask in one message what it should do and 2 or 3 sentences the user would type to start it. When this conversation just did the work, propose the skill from what you did and ask them to confirm.
2. Name it in lowercase with dashes, verb first when it acts (`write-newsletter`, `check-invoices`). If an installed skill already does it, improve that one instead.
3. Write the header: `name`, and a `description` of 50 to 300 characters that says what it does, then "Use when" and the user's own words. The agent sees only the description before it loads the skill, so the description decides when the skill runs. Add `argument-hint` when it takes an input, and `disable-model-invocation: true` when it must only run when the user types it (sending, publishing, paying).
4. Write the body as plain instructions in the order read, act, report, stop: what to read first, the steps, what to show at the end. Give the goal and the judgment to apply rather than rigid rules, and keep only lines that change what the agent does. Put commands that always run the same way in `scripts/` as bash with LF line endings (bash refuses CRLF), and long material (API notes, templates, examples) in `references/`; say in the body when to open each. Create the folder in its place (see above), then run `bash skills.sh relink <name>` (with `--to <folder>` for a project).
5. Test it on a real case now, or ask the user to type a starting sentence in a new session. Fix what went wrong in the skill, not only in the result.

To improve one: read it, find the line that caused the wrong behavior (or the line that is missing), change the fewest lines that fix it, and run it again. When it came from a source (`list` shows where), tell the user that updates will now stop at this skill to keep their edit, and offer to send the fix to the skill's author.

To audit: start from `bash skills.sh list` and `check`, and the same with `--to <brain>`. For each line of a skill, ask whether removing it would change the behavior, and remove no-ops, repeats and outdated rules. Point out skills that overlap or that the user never uses, and remove one only once they agree.

Finish with what changed (one line per skill, a check or a cross), where each one lives, the sentence that starts it, and, for a skill they made, how to share it: put it in a public GitHub repo, and anyone installs it with this skill and the link.
