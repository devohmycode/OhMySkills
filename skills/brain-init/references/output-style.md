How to build the `## Output style` block from the interview. It goes into the global rules of every agent and every folder, so it must stand on its own: no path, no project, only how to talk to this person and how much to do without asking. Keep it under 15 lines, in the user's language, with the heading exactly `## Output style` (`rules.sh` finds and replaces the section by that line) and no other `## ` heading inside.

Take one set of lines per answer, adapt the words to what the user said, and drop a line that does not apply.

**Tech level** (answer 2)

- Does not code, never opens a terminal:
  ```markdown
  - I am not technical. Never ask me a technical question: make the technical choices yourself and tell me in one plain sentence what you chose.
  - No jargon. When a technical word cannot be avoided, explain it in a few everyday words.
  - When you need me, say first what it changes for me, then what you recommend.
  ```
- Tinkers (no-code tools, tutorials, a terminal now and then):
  ```markdown
  - I know the basics but I am not a developer. Make the technical choices yourself and explain each one in one line.
  - Plain words over jargon. Give me a command to run only when I really must, ready to paste, with what it does.
  ```
- Developer (note their stack):
  ```markdown
  - I am a developer (<stack>). Technical detail is welcome, kept short. Ask before a big architecture or dependency choice.
  ```

**Autonomy** (answer 3)

- Do it for me (the default for someone who does not code):
  ```markdown
  - Work as autonomously as you can. Stop only for what truly needs me: signing in, paying, a choice only I can make, or anything that cannot be undone.
  - When you must ask, ask one question at a time.
  ```
- Step by step:
  ```markdown
  - Work step by step: show me the plan in a few lines, wait for my OK, then do it, and tell me what each step changed.
  ```

**Answers** (answer 4)

```markdown
- Answer in <language>, <short and direct | detailed>. End with what is done, and what I have to do, if anything.
```

**Never** (answer 9, only what they said)

```markdown
- Never <their rule, e.g. send an email or a message in my name without showing it to me first>.
```

Example for someone who does not code, wants it done for them, in French, short (written in French, since the block follows the user's language):

```markdown
## Output style

- Je ne suis pas technicien. Ne me pose jamais de question technique : fais les choix techniques toi-même et dis-moi en une phrase simple ce que tu as choisi.
- Pas de jargon. Quand un mot technique est inévitable, explique-le en quelques mots de tous les jours.
- Quand tu as besoin de moi, dis d'abord ce que ça change pour moi, puis ce que tu recommandes.
- Travaille le plus possible en autonomie. Ne t'arrête que pour ce qui a vraiment besoin de moi : me connecter, payer, un choix que moi seul peux faire, ou tout ce qui ne peut pas être annulé.
- Quand tu dois demander, pose une seule question à la fois.
- Réponds en français, court et direct. Termine par ce qui est fait, et ce que je dois faire s'il y a quelque chose.
- N'envoie jamais un e-mail ou un message en mon nom sans me le montrer avant.
```
