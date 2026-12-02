---
name: tool-bridge
description: Connects a tool or service (Notion, Stripe, Airtable...) to every agent, on Windows, macOS or Linux, by installing its official command line or writing a one-file Python command line over its API, then a global <tool>-cli skill to use it. Use for "tool-bridge notion", "connect X", "plug in X", "make a CLI for X", "use my X API key".
argument-hint: "<tool, e.g. notion or stripe>"
---

Give the user's agents a new tool they can use from any folder, as a `<tool>-cli` skill. Talk to the user in their language, one short question at a time, without jargon. Commands below are bash: on Windows, run them in Git Bash, which Claude Code always installs.

If you read this skill from a link rather than a local folder, install nothing else: download a file only when a step needs it, with `curl -fsSL https://raw.githubusercontent.com/devohmycode/OhMySkills/main/skills/tool-bridge/<path> -o <scratch>/<file>` (for example `scripts/cli_template.py`).

Python, written PY below, is `py -3` on Windows and `python3` elsewhere. On Windows, never call `python3`: it is often a Microsoft Store placeholder that only prints an error. If neither works, offer to install Python (`winget install Python.Python.3.12`, or `brew install python`) and wait for the user's yes.

1. Confirm the tool, fixing typos ("notoin" is Notion). If `~/.agents/skills/<tool>-cli/` exists, read it and ask before changing it.
2. Look for a command line published by the vendor itself (their docs, their domain or their GitHub organisation), and run `command -v <cli>` in case it is already there. Found: step 3a. None: step 3b. Never install a third-party package without the user's yes.
3a. Install it the way the vendor documents. On Windows, prefer `winget` when the vendor publishes there (`winget search <tool>`, and check the publisher), then the vendor's `npm i -g`, `pipx` or `uv tool install`, then their own installer. On macOS prefer `brew`. Ask before anything that needs admin rights (a Windows UAC prompt, or `sudo`). On Windows a fresh install is often missing from the current shell's PATH: call it by its full path and tell the user in one line that new sessions will find it. Check `<cli> --version`. Sign in with the tool's browser login when it has one. If it needs a key, the user stores it themselves. On Windows, in PowerShell: `[Environment]::SetEnvironmentVariable('<VAR>', '<key>', 'User')`, then restart the Claude app. Elsewhere: `export <VAR>=...` in `~/.zshrc` or `~/.bashrc`. Read `<cli> --help` and the main subcommands' `--help`.
3b. Read the official API docs: base URL, auth header, extra values such as a subdomain or a workspace id, and the endpoints behind the 5 to 10 things the user will really ask for. Copy [scripts/cli_template.py](scripts/cli_template.py) to `~/.agents/skills/<tool>-cli/scripts/<tool>.py`, then fill the constants, `auth_headers`, `SETTINGS` and `COMMANDS`, with confirmed endpoints only (`check` must be a cheap read). When the vendor publishes an OpenAPI spec in JSON, set `SPEC_URL` to it: `ops <words>` then lists every endpoint with its parameters, `api <METHOD> <path>` calls any of them, and `COMMANDS` only needs the frequent tasks.
   For the key, tell the user where to create one, with the narrowest permissions that fit, and offer two ways:
   - `login`, best on Windows, where the key is saved encrypted so that only this Windows account reads it back (owner-only file elsewhere). The user runs `PY ~/.agents/skills/<tool>-cli/scripts/<tool>.py login` in a terminal that hides what they type: PowerShell or Windows Terminal on Windows, where Git Bash would show the key. If they paste the key in the chat instead, pipe it straight in with `printf '%s' '<key>' | PY <path>/<tool>.py login [--<setting> <value>]`.
   - The kit's shared key file, one `<VAR>=<key>` line per tool, which the user edits themselves: `%APPDATA%\ohmyskills\.env` on Windows, `~/.config/ohmyskills/.env` elsewhere (`OHMYSKILLS_ENV_FILE` moves it). It is plain text, so on macOS and Linux it should be `chmod 600`.

   Never repeat the key and never write it anywhere else. `auth` says where the script found it, without showing it. Send request bodies as a file, `--data @<scratch>/body.json`, rather than inline JSON, which breaks on quotes in cmd and PowerShell; `--dry-run` shows a request, key hidden, without sending it. The script waits and tries again when the API is busy (HTTP 429 or 503), and `--all` follows the next pages announced in a `Link` header; for an API that pages another way (a cursor in the body), loop in a script (step 5).
4. Prove it works: one read-only command, then one real read (list a few items). Fix until both work.
5. Write `~/.agents/skills/<tool>-cli/SKILL.md` in under 30 lines, with only commands you ran or saw in `--help` or the docs. `<run>` is the CLI's name, or PY followed by the script's full path, written in the form that works on this computer. Keep answers short: lists with `--limit` and `--fields` (`--fields id,name,owner.login`), long texts with `--max-chars`, big answers with `--out <scratch>/file.json`, which prints only the path. For a task that needs several calls (every page, two lists to join, a count), the skill says to write a short Python script that uses `api` and prints only the answer, then run it with `<run> script <file>`: the intermediate results never enter the conversation. Then run `bash ~/.agents/skills/skill-kit/scripts/skills.sh lint <tool>-cli` and fix every `error=` line.

```markdown
---
name: <tool>-cli
description: <Tool> from the terminal, for <main resources>. Use when the user asks to <4 to 6 real tasks, in their words>.
---

Run `<run> <command>`; check `--help` before a command you have not used yet. Auth: <login, or <VAR> in the kit's shared key file; `<run> auth` says which one is used>.

- <Task>: `<command> [args] --limit 20 --fields <keys>`
- ...
- Any endpoint: `<run> ops <words>` to find it, then `<run> api <METHOD> <path>` (only with a SPEC_URL; otherwise from the docs).
- Several calls for one answer: write `<scratch>/task.py` using `api.get(path, **query)`, `api.all(path)` (every page), `api.post(path, data)`, `api.command(name, *args)`, printing only the result, then `<run> script <scratch>/task.py`.

Keep answers short with `--limit`, `--fields`, `--max-chars` or `--out <file>`. Read before writing. Ask before anything that deletes, publishes, sends or spends money (`--yes`, or `confirm=True` in a script, only after the user agreed). Docs: <url>.
```

6. Make Claude Code see it: `bash ~/.agents/skills/skill-kit/scripts/skills.sh relink <tool>-cli`. Without skill-kit, link it yourself: on Windows `MSYS2_ARG_CONV_EXCL='*' cmd.exe /c mklink /J "$(cygpath -w ~/.claude/skills/<tool>-cli)" "$(cygpath -w ~/.agents/skills/<tool>-cli)"`, elsewhere `mkdir -p ~/.claude/skills && ln -sfn ~/.agents/skills/<tool>-cli ~/.claude/skills/<tool>-cli`. Never `ln -s` on Windows: it makes a copy that will drift.

Finish with three lines: what is connected (the command line and the account), that a new session offers `/<tool>-cli`, and one thing to try now.
