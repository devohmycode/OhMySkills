Skeleton of the brain's `AGENTS.md`, written in the user's language. Fill it from the interview and keep it under 120 lines. Codex reads it as is; Claude Code reads it through the one-line `CLAUDE.md` next to it (`@AGENTS.md`), so every rule goes here, never in `CLAUDE.md`.

```markdown
# <First name>'s brain

A personal command center kept by agents. Everything is organised by **project**. This file is the single guide for every agent working here.

## <First name>

- <What they do>, based in <place> (<time zone>).
- Products: <list, or "none yet">.
- Tech level: <does not code | tinkers | developer (stack)>. How to talk to me and how much to do alone is in the `## Output style` section of the global rules: follow it here too.
- Tools every day: <list from the interview>.
- Never without asking: <their rules, or "nothing special">.
- Goals and notes live in <tool>. Read them when priorities matter.

## Layout

- `AGENTS.md`: this guide. `CLAUDE.md` only imports it.
- `projects/`: one folder per project, each with its `About.md`.
- `notes/`: `journal/` (one file per day, `YYYY-MM-DD.md`), `ideas/` (not started yet), `todos/` (loose todos that belong to no project).
- `archives/`: finished projects, read-only, created with the first one.
- `.tmp/`: scratch, logs and screenshots, free to delete, ignored by git, created when needed.

Nothing else belongs at the root: no loose file, no new top-level folder. Never create a folder before something goes in it.

## Projects

Every piece of work belongs to a folder `projects/<name>/` (lowercase, dashes). Before creating one, look for a project or a hub that already fits.

Hubs (their sub-projects go inside, not next to them):

- <one hub per business or big area, e.g. `my-shop/`: product, marketing, operations>
- `personal/`: health, money, home, travel (only once something personal exists)

Each project has:

- `About.md` (required): status, what it is, key ids and links, where it stands. Read it first; update it when something important changes.
- `Roadmap.md` (optional): a plain checkbox list, only when the project has real open tasks.
- `files/` for text notes, `assets/` for inputs, `output/` for deliverables, each created with its first file.

Status: `active` while working, `paused` when parked, `done` when finished. A `done` project moves to `archives/<name>/` as a whole.

## Keeping it clean

- A todo of a project goes in its `Roadmap.md`; an idea not started goes in `notes/ideas/`; a loose todo in `notes/todos/`.
- A process to repeat becomes a skill (with `skill-kit`), never a saved prompt.
- One fact, one place: update `About.md` or an existing file before creating a new one.
- Write every decision with its reason in the project's `About.md` (`## Decisions`), and every option that was turned down, so no agent redoes it. Read those lines before proposing a change.
- No step-by-step reports, status dumps or `final-v2.md` files: when a task ends, fold what is useful into `About.md` and delete the rest.
- Scratch files, screenshots and logs go in `.tmp/` or the project's `output/`, never at the root.
- Delete by moving to the recycle bin or trash, never for good. Archive anything that still has value.
- When you find a duplicate or a project outside its hub, move it and fix the paths that pointed to it.

## Working in the brain

- New project ("new project: ..."): ask 3 to 5 short questions (goal, deadline, what done looks like), then create `projects/<name>/` in the right hub, with its `About.md` and, when there are real next steps, a `Roadmap.md`.
- Open a project ("open project X"): use the `brain-open` skill. Without it, read the project's `About.md` and `Roadmap.md`, then say in 3 lines where it stands and what comes next.
- Save ("save", or at the end of a work session): use the `brain-save` skill. Without it, update the project's `About.md` (each decision with its reason), its `Roadmap.md` and today's journal in `notes/journal/`, then commit the brain.
- A process to repeat becomes a skill with `skill-kit`; a tool to plug in goes through `/tool-bridge`.
```
