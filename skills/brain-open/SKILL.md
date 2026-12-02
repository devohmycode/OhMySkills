---
name: brain-open
description: Opens one of the user's projects from their brain and says where it stands, after reading the brain's AGENTS.md, the project's About.md and Roadmap.md and the latest journal notes about it. Use when the user says "open project X", "load project X", "where are we on X", "resume X" or "pick up X".
argument-hint: "<project name>"
---

Pick up one of the user's projects so the conversation starts from what is already known, without changing anything. Talk in the user's language, briefly.

1. Find the brain: its path is in the `## Brain` section of `~/.claude/CLAUDE.md` (or `~/.agents/AGENTS.md`). Without one, say the user has no brain yet and offer `brain-init`; stop there.
2. Read the brain's `AGENTS.md`, for who the user is and how the brain works.
3. Find the project: compare the name the user gave with the folders under `projects/`, inside hubs too, then under `archives/`, allowing for typos, plurals and other languages. One clear match: take it. Several: ask which one, in one short question. None: list the two or three closest names and offer to create it as a new project.
4. Read its `About.md` (status, where it stands, decisions and their reasons), its `Roadmap.md` when there is one, and the last three journal notes in `notes/journal/` that mention it. Look at `files/` or `output/` only when one of these points to a file.
5. Say in three lines where it stands, what comes next (the first unticked line of the roadmap), and what is undecided or blocked. Mention a decision already taken, with its reason, when the user seems about to redo it. For an archived project, say it is archived and offer to bring it back.

Change nothing here: no file, no status, no commit. Then follow the `## Output style` of the global rules: ask what to do next, or start on the next step when the user wants their agent to work on its own.
