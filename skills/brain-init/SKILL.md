---
name: brain-init
description: Builds the user's "brain", one folder where their agents keep every piece of work by project (an AGENTS.md, one folder per project, notes), after a short interview about who they are and how their agent should work, then writes that working style into the global rules every agent reads. Use when the user wants to set up or start their brain, organise their work with their agent, or starts from zero.
argument-hint: "[folder, default ~/brain]"
---

Build the user's brain: one folder, kept by their agents, where every piece of work lives in a project, so that any later session can read one file and know who the user is, what they work on and where everything is. Interview them before building anything, then write how they want to be talked to into the global rules, so every agent in every folder works their way from now on. Talk in their language, one short question per message, without jargon: never say "frontmatter", "symlink", "junction", "slug" or "repo" to them. Write every file in that same language; names of products, people and tools stay as they wrote them.

Run the scripts with `bash`: on Windows that is Git Bash, which Claude Code always installs. If you read this skill from a link rather than a local folder, install nothing from the repo beyond step 8, and download a file only when a step needs it: `curl -fsSL https://raw.githubusercontent.com/devohmycode/OhMySkills/main/skills/brain-init/<path> -o <scratch>/<file>` (for example `scripts/rules.sh` or `references/agents-md.md`).

1. **Folder.** Use the argument, otherwise `~/brain` (on Windows, `C:\Users\<name>\brain`), and confirm it in one line. If it exists and is not empty, overwrite nothing: read its `AGENTS.md` and projects, tell the user what you found, skip the questions it already answers, and add only what is missing.
2. **Interview.** Say in one line why you ask (so their agent knows them and works their way), then ask these questions one per message, waiting for each answer. Give choices or an example with each one so they never have to guess; use your multiple-choice tool for 2, 3 and 4 when you have one. Accept short answers, rephrase once if an answer is unclear, never ask what an earlier answer already said, and move on when they skip one.
   1. Your first name, what you do in one sentence, and the city or time zone you work from?
   2. How comfortable are you with tech? "I don't code and never open a terminal", "I tinker: no-code tools, tutorials, a terminal now and then", or "I'm a developer" (then ask their main languages and tools in the same message).
   3. How should your agent work? "Do everything and only ask what truly needs me" (suggest it to someone who does not code), or "Show me the plan and I approve each step".
   4. Which language should it answer in, and should answers be short and direct or detailed?
   5. Your businesses or products, a name and one line each? "None yet" is a fine answer.
   6. What are you working on right now? 3 to 5 things, work or personal.
   7. Which tools do you use every day? For example email, calendar, notes (Notion, Obsidian, OneNote), payments (Stripe), social networks, a newsletter tool.
   8. Where do your goals, plans or notes already live? One of those tools, somewhere else, or nowhere.
   9. What must your agent never do without asking you first? For example send an email in your name, pay, publish, delete files. "Nothing special" is fine.
   10. If your agent could take one task off your plate this week, which would it be?
3. **Confirm.** Sum it up in 5 short lines (who they are, their level, how the agent will work, their businesses and current work, the never rules) and ask whether it is right. Fix what they correct before writing anything.
4. **Global rules.** Build the `## Output style` block from answers 2, 3, 4 and 9 with [references/output-style.md](references/output-style.md), then the `## Brain` block below, and write each one with `bash <this skill's folder>/scripts/rules.sh section <<'EOF'` followed by the block and `EOF`. The script writes the section into `~/.claude/CLAUDE.md`, into `~/.codex/AGENTS.md` when Codex is installed, into `~/.gemini/GEMINI.md` when Gemini CLI is, and into `~/.agents/AGENTS.md`, which keeps the source. It replaces a section of the same title and leaves every other line alone, and backs each file up in `~/.cache/brain-init/` first. Do it without asking: it only adds two sections. Then tell the user in one plain line what changes, for example for someone who does not code: "From now on your agents handle the technical part and explain things simply."
   ```markdown
   ## Brain

   My brain is the folder `<full path>`: all my work is organised there by project. Before working on one of my projects, read the brain's `AGENTS.md`, then that project's `About.md` (the brain-open skill does it). When a work session ends, record what changed in that project (the brain-save skill does it).
   ```
5. **Folders.** Create only what the tree below shows. The `.gitignore` holds `.tmp/`, `.DS_Store`, `Thumbs.db`, `node_modules/`, `.env*` and, on Windows, `/.claude/skills`: git would store a junction's content twice.
6. **Guide.** Write `AGENTS.md` from the interview with [references/agents-md.md](references/agents-md.md); it is the single guide for every agent working in the brain. Codex reads it as is; Claude Code does not read `AGENTS.md` on its own, so write a `CLAUDE.md` holding the single line `@AGENTS.md`, and nothing else in it.
7. **Projects.** Create a hub `projects/<name>/` for each business from answer 5, and a project inside the right hub for each item of answer 6 (at the root of `projects/` when no hub fits). Folder names are lowercase with dashes. Create a `personal/` hub only when an answer is personal (health, home, travel, money). Give every hub and project an `About.md` from [references/about-md.md](references/about-md.md). Write only what the user said, and leave "To fill in" rather than guess a fact, a number or a link. Put the task from answer 10 as the first line of the `Roadmap.md` of the project it belongs to. Add `Roadmap.md` only for real next steps, and `files/`, `assets/` or `output/` only when something goes in them.
8. **Skills.** The kit has four other skills for every folder: `brain-open` (picks a project up), `brain-save` (files a session into its project), `tool-bridge` (plugs a tool such as Notion or Stripe into the agent) and `skill-kit` (installs, removes, creates and fixes skills). When they already come from the `ohmyskills` plugin (their names show as `ohmyskills:...`), install nothing. Otherwise, for those missing from `~/.agents/skills/`, run `bash <skills.sh> install brain-open brain-save tool-bridge skill-kit`, where `<skills.sh>` is `~/.agents/skills/skill-kit/scripts/skills.sh`, or a copy downloaded from `https://raw.githubusercontent.com/devohmycode/OhMySkills/main/skills/skill-kit/scripts/skills.sh`. It installs the kit's latest release once and makes Claude Code see it. Install nothing else: the brain holds no skill on day one.
9. **Save.** Run `git init` and a first commit, "brain: first setup". Ask whether they want a private copy on GitHub so they never lose it; create and push it only on a yes, and always private.

```text
<brain>/
├── AGENTS.md          The single guide for every agent
├── CLAUDE.md          One line, @AGENTS.md, so Claude Code reads the guide
├── .gitignore
├── projects/          One folder per project, each with its About.md
└── notes/
    ├── journal/       One file per day (YYYY-MM-DD.md)
    ├── ideas/         Ideas not started yet
    └── todos/         Loose todos that belong to no project
```

That is the whole brain on day one. Never create a folder before something goes in it: `archives/` comes with the first archived project, `.tmp/` with the first scratch file. No `prompts/` or `scripts/` folder: a process to repeat becomes a skill, made with `skill-kit`.

Finish with a short checklist, a check or a cross on each line: interview done and confirmed; `bash <this skill's folder>/scripts/rules.sh check` shows only `ok` lines; `AGENTS.md` and its one-line `CLAUDE.md` exist; only the tree above is in the brain, with no empty folder; every project has an `About.md` with a status; `bash <skills.sh> check` shows the four skills as ok (or the plugin provides them); git is initialised (and pushed if they chose GitHub). Then tell the user in 3 lines where their brain is, and how to use it from now on, with Claude opened in the brain: "new project: ..." for something new, "open project X" to pick one up (brain-open), "save" at the end of a conversation to file it in its project (brain-save), and `/tool-bridge <tool>` to plug in their tools. Offer to start right away on their answer to question 10.
