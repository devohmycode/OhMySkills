# OhMySkills

Cinq skills qui donnent une mémoire à ton agent : qui tu es, un endroit pour chaque projet, tes outils et tes méthodes. Ils fonctionnent avec Claude Code et Codex, sous Windows, macOS et Linux.

[Read in English](README.md)

| Skill | Ce qu'il fait | Pour le lancer |
| --- | --- | --- |
| [`brain-init`](skills/brain-init/SKILL.md) | T'interroge, puis monte ton « brain » : un dossier par projet, un `AGENTS.md` qui dit à chaque agent qui tu es et où se trouve chaque chose, et ta façon de travailler dans les règles globales. | « Crée mon brain dans ce dossier » |
| [`brain-open`](skills/brain-open/SKILL.md) | Reprend un projet : lit ce que le brain en sait et dit en trois lignes où il en est et ce qui vient ensuite. | « Ouvre le projet X » |
| [`brain-save`](skills/brain-save/SKILL.md) | Range la séance dans son projet : où il en est, décisions et leurs raisons, prochaines étapes, journal du jour, puis un commit. | « Sauvegarde » |
| [`tool-bridge`](skills/tool-bridge/SKILL.md) | Branche un outil comme Notion ou Stripe : installe son outil officiel en ligne de commande, ou écrit un petit script Python qui passe par son API, puis un skill pour s'en servir depuis n'importe quel dossier. | `/tool-bridge notion` |
| [`skill-kit`](skills/skill-kit/SKILL.md) | Installe, met à jour, vérifie et retire des skills, et transforme une tâche que tu viens de faire en skill. | « Installe ce skill : <lien> », « fais-en un skill » |

## Installer

Dans l'app Claude, onglet **Code**, envoie :

```text
Installe ces skills : https://github.com/devohmycode/OhMySkills
```

Ou dans un terminal (Git Bash sous Windows). L'installateur vient d'une version fixe, et installe les skills de la dernière version publiée :

```bash
curl -fsSL https://raw.githubusercontent.com/devohmycode/OhMySkills/v1.1.0/skills/skill-kit/scripts/skills.sh | bash -s -- install all
```

Ou comme plugin Claude Code, pour Claude Code seulement (les skills s'appellent alors `ohmyskills:<nom>` ; choisis l'une ou l'autre méthode, pas les deux) :

```text
/plugin install ohmyskills --marketplace devohmycode/OhMySkills
```

Puis, chaque étape dans une nouvelle session :

1. Crée un dossier (par exemple `brain`), ouvre-le dans Claude et dis « Crée mon brain dans ce dossier ».
2. Tape `/tool-bridge <outil>` pour chaque outil que tu utilises tous les jours.
3. Fais une tâche une première fois avec Claude, puis dis « fais-en un skill ».

## Versions et mises à jour

Chaque version publiée porte une étiquette `vX.Y.Z` ([nouveautés](https://github.com/devohmycode/OhMySkills/releases)). `skills.sh update --dry-run` montre, fichier par fichier, ce qu'une mise à jour changerait, sans rien toucher. Chaque skill installé garde le commit dont il vient (`skills.sh list` l'affiche) et une empreinte de ses fichiers : un skill que tu as modifié n'est jamais écrasé sans `--force`, et même alors ta copie est gardée dans `~/.cache/removed-skills`.

`skills.sh doctor` vérifie tout d'un coup, sans rien changer : Git Bash, curl, tar, git, Python, les liens, les agents présents, les skills installés, le lint, les règles globales et le fichier de clés partagé.

## Les scripts créés par tool-bridge

Quand un outil n'a pas d'outil officiel en ligne de commande, `tool-bridge` en écrit un : un seul fichier Python, sans dépendance, rempli d'après la doc de l'API. Ce qu'il apporte à l'agent :

- **Tous les points d'accès.** Avec la spécification OpenAPI de l'API, `ops <mots>` liste les points d'accès qui correspondent, avec leurs paramètres, et `api <MÉTHODE> <chemin>` appelle n'importe lequel.
- **Des réponses courtes.** `--limit` et `--fields id,owner.login` raccourcissent les listes, `--max-chars` coupe les longs textes, `--out fichier.json` écrit la réponse dans un fichier et n'affiche que son chemin.
- **Plusieurs appels, une seule réponse.** `script tache.py` lance un petit script Python qui utilise `api` (`api.get`, `api.all` pour toutes les pages, `api.post`, `api.command`) et n'affiche que le résultat : les pages intermédiaires ne passent jamais dans la conversation.
- **Prudent par défaut.** `--dry-run` montre une requête, clé masquée, sans l'envoyer ; une suppression demande `--yes` ; une API surchargée (HTTP 429, 503) est réessayée ; `--all` ne suit les pages que sur le même site.
- **Les clés.** `login` enregistre la clé chiffrée avec DPAPI sous Windows, avec un secret propre à l'outil : aucun autre programme qui utilise DPAPI ne peut la relire (fichier lisible par toi seul ailleurs). Ou range toutes tes clés dans un seul fichier, une ligne `<VARIABLE>=<clé>` par outil : `%APPDATA%\ohmyskills\.env` sous Windows, `~/.config/ohmyskills/.env` ailleurs (`OHMYSKILLS_ENV_FILE` le déplace). `auth` dit où une clé a été trouvée, sans l'afficher.

## Ce qui change sous Windows

Les kits de ce genre reposent sur des liens symboliques, que Windows ne crée qu'en mode développeur. Sans ce mode, Git Bash copie le dossier sans prévenir, et les copies finissent par diverger. OhMySkills n'utilise aucun lien que Windows ne sait pas faire :

- Un skill n'existe qu'une fois, dans `~/.agents/skills/<nom>`, où Codex le lit. Claude Code le voit à travers une **jonction** dans `~/.claude/skills/`, qui ne demande aucun droit administrateur. `skills.sh check` repère les liens manquants et les copies qui ont divergé.
- `rules.sh` écrit les règles globales directement dans `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` et `~/.gemini/GEMINI.md`, sous forme de sections qu'il sait remplacer. Il garde leur source dans `~/.agents/AGENTS.md` et ne touche pas au reste de ces fichiers. Claude Code ignore une importation `@~/…` qui pointe hors du projet : les règles ne sont donc pas importées.
- Claude Code ne lit pas `AGENTS.md` de lui-même : le brain reçoit donc un `CLAUDE.md` d'une ligne qui l'importe, `@AGENTS.md`.
- Python se lance avec `py -3` : sous Windows, `python3` est souvent un raccourci vide vers le Microsoft Store.
- Les scripts créés par `tool-bridge` gardent la clé chiffrée avec DPAPI, le chiffrement intégré à Windows. Ils affichent de l'UTF-8 et lisent le JSON depuis un fichier (`--data @corps.json`) : rien à mettre entre guillemets dans PowerShell.
- Les scripts sont en bash et tournent dans Git Bash, que Claude Code installe toujours sous Windows. Depuis PowerShell ou cmd, `skills.cmd` et `rules.cmd` trouvent Git Bash, jamais le `bash` de WSL. `.gitattributes` garde les scripts en fins de ligne LF, sans quoi bash s'arrête.

## Créer ton propre skill

Un skill est un dossier `skills/<nom>/` qui contient un `SKILL.md`. Son en-tête porte un `name` et une `description` qui dit ce qu'il fait, puis « Use when » suivi des mots que tu taperais : l'agent choisit un skill d'après sa seule description. Mets les commandes qui ne changent jamais dans `scripts/` et les documents longs dans `references/`, et indique dans le texte quand ouvrir chacun. `skill-kit` te guide, et `skills.sh lint <skill>` le vérifie avant que tu t'en serves ou le partages.

## Tests

`bash tests/run.sh` teste les scripts dans des dossiers jetables : tes vrais `~/.claude`, `~/.agents` et `~/.codex` ne sont jamais touchés (`OFFLINE=1` saute les téléchargements depuis GitHub). Ils tournent aussi à chaque envoi sur GitHub, sous Windows, macOS et Linux. Voir [CONTRIBUTING.md](CONTRIBUTING.md).

## Sécurité

Ce dépôt ne contient ni clé ni donnée personnelle. Les clés restent sur ton ordinateur : enregistrées par `login`, chiffrées dans `%APPDATA%\<outil>-cli` sous Windows et lisibles par toi seul dans `~/.config/<outil>-cli` ailleurs ; ou dans le fichier de clés partagé, en clair, que `skills.sh doctor` signale si d'autres utilisateurs peuvent le lire. Ne les envoie jamais sur GitHub.

## Crédits

Inspiré de [Melvynx/ai-sprint-skills](https://github.com/Melvynx/ai-sprint-skills) (MIT), réécrit pour fonctionner sous Windows.

## Licence

[MIT](LICENSE)
