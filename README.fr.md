# OhMySkills

Trois skills qui donnent une mémoire à ton agent : qui tu es, un endroit pour chaque projet, tes outils et tes méthodes. Ils fonctionnent avec Claude Code et Codex, sous Windows, macOS et Linux.

[Read in English](README.md)

| Skill | Ce qu'il fait | Pour le lancer |
| --- | --- | --- |
| [`brain-init`](skills/brain-init/SKILL.md) | T'interroge, puis monte ton « brain » : un dossier par projet, un `AGENTS.md` qui dit à chaque agent qui tu es et où se trouve chaque chose, et ta façon de travailler dans les règles globales. | « Crée mon brain dans ce dossier » |
| [`tool-bridge`](skills/tool-bridge/SKILL.md) | Branche un outil comme Notion ou Stripe : installe son outil officiel en ligne de commande, ou écrit un petit script Python qui passe par son API, puis un skill pour s'en servir depuis n'importe quel dossier. | `/tool-bridge notion` |
| [`skill-kit`](skills/skill-kit/SKILL.md) | Installe, met à jour, vérifie et retire des skills, et transforme une tâche que tu viens de faire en skill. | « Installe ce skill : <lien> », « fais-en un skill » |

## Installer

Dans l'app Claude, onglet **Code**, envoie :

```text
Installe ces skills : https://github.com/devohmycode/OhMySkills
```

Ou dans un terminal (Git Bash sous Windows) :

```bash
curl -fsSL https://raw.githubusercontent.com/devohmycode/OhMySkills/main/skills/skill-kit/scripts/skills.sh | bash -s -- install all
```

Puis, chaque étape dans une nouvelle session :

1. Crée un dossier (par exemple `brain`), ouvre-le dans Claude et dis « Crée mon brain dans ce dossier ».
2. Tape `/tool-bridge <outil>` pour chaque outil que tu utilises tous les jours.
3. Fais une tâche une première fois avec Claude, puis dis « fais-en un skill ».

## Ce qui change sous Windows

Les kits de ce genre reposent sur des liens symboliques, que Windows ne crée qu'en mode développeur. Sans ce mode, Git Bash copie le dossier sans prévenir, et les copies finissent par diverger. OhMySkills n'utilise aucun lien que Windows ne sait pas faire :

- Un skill n'existe qu'une fois, dans `~/.agents/skills/<nom>`, où Codex le lit. Claude Code le voit à travers une **jonction** dans `~/.claude/skills/`, qui ne demande aucun droit administrateur. `skills.sh check` repère les liens manquants et les copies qui ont divergé.
- `rules.sh` écrit les règles globales directement dans `~/.claude/CLAUDE.md` et `~/.codex/AGENTS.md`, sous forme de sections qu'il sait remplacer. Il garde leur source dans `~/.agents/AGENTS.md` et ne touche pas au reste de ces fichiers. Claude Code ignore une importation `@~/…` qui pointe hors du projet : les règles ne sont donc pas importées.
- Claude Code ne lit pas `AGENTS.md` de lui-même : le brain reçoit donc un `CLAUDE.md` d'une ligne qui l'importe, `@AGENTS.md`.
- Python se lance avec `py -3` : sous Windows, `python3` est souvent un raccourci vide vers le Microsoft Store.
- Les scripts créés par `tool-bridge` rangent les clés dans `%APPDATA%`, affichent de l'UTF-8 et lisent le JSON depuis un fichier (`--data @corps.json`), ce qui évite tout problème de guillemets dans PowerShell.
- Les scripts sont en bash et tournent dans Git Bash, que Claude Code installe toujours sous Windows. `.gitattributes` les garde en fins de ligne LF, sans quoi bash s'arrête.

## Créer ton propre skill

Un skill est un dossier `skills/<nom>/` qui contient un `SKILL.md`. Son en-tête porte un `name` et une `description` qui dit ce qu'il fait, puis « Use when » suivi des mots que tu taperais : l'agent choisit un skill d'après sa seule description. Mets les commandes qui ne changent jamais dans `scripts/` et les documents longs dans `references/`, et indique dans le texte quand ouvrir chacun. `skill-kit` te guide.

## Tests

`bash tests/run.sh` teste les scripts dans des dossiers jetables : tes vrais `~/.claude`, `~/.agents` et `~/.codex` ne sont jamais touchés (`OFFLINE=1` saute les téléchargements depuis GitHub). Ils tournent aussi à chaque envoi sur GitHub, sous Windows, macOS et Linux.

## Sécurité

Ce dépôt ne contient ni clé ni donnée personnelle. Les clés restent sur ton ordinateur (`%APPDATA%\<outil>-cli` sous Windows, `~/.config/<outil>-cli` ailleurs) : ne les envoie jamais sur GitHub.

## Crédits

Inspiré de [Melvynx/ai-sprint-skills](https://github.com/Melvynx/ai-sprint-skills) (MIT), réécrit pour fonctionner sous Windows.

## Licence

[MIT](LICENSE)
