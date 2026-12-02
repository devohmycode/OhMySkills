---
name: brain-save
description: Files the current work session into the user's brain by updating the project's About.md (status, where it stands, decisions with their reasons), its Roadmap.md and today's journal, then commits the brain. Use when the user says "save", "save this", "file this", "wrap up", or when a work session in the brain ends.
---

Record what this session changed, so that the next session, with any agent, starts from it. Write only facts from this conversation, never a guess, in the language of the brain's files. Talk to the user briefly.

1. Find the brain: its path is in the `## Brain` section of `~/.claude/CLAUDE.md` (or `~/.agents/AGENTS.md`). Without one, offer `brain-init` and stop. Read the brain's `AGENTS.md`.
2. Find the project this session worked on: the one opened with `brain-open`, or the one whose files changed. When the work touched several, save each. When it is unclear, ask in one short question. Work that belongs to no project yet: offer to create one (`projects/<name>/` with its `About.md`) or to file it in `notes/ideas/` or `notes/todos/`.
3. Update the project's `About.md`. Set `updated:` to today, and the status if it changed. Rewrite `## Where it stands` so it says where things are now, rather than adding to it. Add each decision taken in this session to `## Decisions` as `- <YYYY-MM-DD> <what>, because <why>`, and each option turned down as `- <YYYY-MM-DD> Not <option>, because <why>`. Add new links, ids or paths to `## Key facts`. Leave everything else as it is.
4. Update `Roadmap.md`: tick what was done, add the real next steps that came up, and remove nothing without saying so. Create it only when there are open tasks.
5. Add to today's journal, `notes/journal/<YYYY-MM-DD>.md` (create it if needed), a `## <project>` section with 2 to 5 short lines: what was done, what was decided, what comes next.
6. Tidy only what this session created: fold a useful result into `About.md` or move it to the project's `output/`, and move scratch files to `.tmp/`. Never delete a file the user made.
7. Commit the brain: `git -C <brain> add -A` then `git -C <brain> commit -m "save: <project>: <what changed, in a few words>"`. When the brain has a remote (`git -C <brain> remote`), push it, since the user set that copy up so they never lose their work. If the commit or the push fails, say so plainly.

Finish with three lines: what was saved and where, the commit (and whether it was pushed), and the next step.
