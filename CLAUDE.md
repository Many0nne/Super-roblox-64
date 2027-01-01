# SuperRoblox64

## Overview

Jeu de combat de plateforme sur Roblox : caméra fixe de profil, combat dans le plan X/Y, dégâts en pourcentage qui
augmentent l'éjection, sortie des limites du stage = vie perdue. Projet Rojo synchronisé depuis `src/`.

## Où trouver quoi

Lire le document du domaine avant de travailler dessus, et seulement celui-là. Créer `docs/<domaine>.md` quand un sujet
revient et n'a pas de document.

| Sujet | Document |
|---|---|
| Règles du jeu, physique, valeurs de mouvement et de combat | `docs/gameplay.md` |
| Format de stage, apparition, caméra de combat, mannequin de test | `docs/stage-camera.md` |
| Simulation du déplacement, états, entrées, rig, stats et mesures d'un personnage | `docs/movement.md` |
| Correspondance état → piste, vitesse de lecture, réplication, remplacement d'une animation | `docs/animations.md` |
| Format d'un coup, kit, éjection, états de combat, vies, réseau, animations des coups et poses provisoires, outils de test et mesures | `docs/combat.md` |
| Bots d'entraînement : bouton et panneau, comportements, bot qui se bat et ses niveaux, combattant simulé par le serveur | `docs/bots.md` |
| Effets visuels : poussière, éclats des coups, traînée, perte de vie ; réseau et réglages | `docs/effects.md` |
| Interface : direction artistique, formes et polices, HUD de combat et ses mouvements | `docs/interface.md` |
| Modèles 3D des personnages : style, contraintes, fabrication par script Blender ; personnages dessinés (Chud) : affichage en jeu, retouche, publication | `docs/characters.md` |

## Rôles

L'utilisateur est le bêta-testeur : il juge ce qui se voit en jeu (ressenti, rendu, UI, périmètre) et ne relit pas le
code. Les choix techniques (structure, refactor, tests, outillage, doc) se tranchent sans lui être soumis ; les comptes
rendus décrivent ce qui change en jeu et comment le tester. Une action destructive (suppression de données, force-push,
modification hors du dépôt) se confirme toujours avec lui.

## Workflow d'une tâche (feature, bug…)

1. Créer le worktree et son serveur Rojo : `.\scripts\sr64-worktree.ps1 <feature|fix>/<n>-<slug>`. Travailler uniquement
   dans ce worktree. **Tâche déléguée par T3** (`delegate_task` avec `isolation: worktree`) : le worktree et la branche
   existent déjà, ne pas lancer le script pour les créer ; servir Rojo soi-même par `rojo serve --port 34973`, en
   processus détaché (une tâche de fond de la session meurt à la fin du tour), et l'arrêter après le merge, en ciblant le processus qui écoute sur 34973 (`Get-NetTCPConnection -LocalPort 34973 -State Listen` → `OwningProcess`), jamais par `Get-Process rojo | Stop-Process`, qui coupe aussi les Rojo du checkout principal et des autres worktrees. Studio se
   réserve quand même par le script : `-AcquireStudio -Port 34973`, puis `-ReleaseStudio -Port 34973` (voir « Worktrees et Studio »).
2. Implémenter, puis `bash tools/check.sh` dans le worktree. Vérifier en jeu via le MCP Studio si le changement le demande,
   en réservant Studio d'abord (`-AcquireStudio`, voir « Worktrees et Studio ») et en le libérant dès la vérification finie.
3. Besoin d'un avis de l'utilisateur (ressenti, rendu, UI) : réserver Studio (il se connecte seul au worktree), lui
   donner le port Rojo du worktree et le scénario (étapes, quoi observer), garder la réservation et attendre son retour.
4. Fonctionnement vérifié (et validé par l'utilisateur si l'étape 3 s'appliquait) : commit, push,
   `gh pr create --base main` avec `Closes #<n>`.
5. Merger soi-même, sans attendre d'ordre (règle propre à ce dépôt) : CI verte, puis `gh pr merge <n> --merge`. Si
   l'étape 3 s'appliquait, ne merger qu'après le retour positif de l'utilisateur. Puis fermer le thread.
6. Après le merge : `.\scripts\sr64-worktree.ps1 <branche> -Remove`, puis supprimer la branche locale. Un worktree créé
   par T3 se retire depuis T3, après `-ReleaseStudio <branche> -Port 34973` si Studio était encore réservé.

Rubrique « Trouvé » du compte rendu : chaque point qui mérite une tâche à part devient une issue, créée sans demander
(chercher d'abord une issue ouverte qui le couvre). Labels : 1 `type:` (`bug`, `feature`, `refactor`, `docs`), 1 ou 2
`scope:` (`movement`, `combat`, `camera`, `stage`, `characters`, `animation`, `ui`, `gameplay`, `bots`, `netcode`,
`tooling`), 1 `priority:` (`high`, `medium`, `low`).

## Périmètre et vérification

- **Mesurer avant de promettre :** tout effet de gameplay annoncé (vitesse, hauteur de saut, éjection, durée) se mesure
  avant et après le changement (test Lune, sortie console en playtest), et les valeurs figurent dans la PR. Sans mesure,
  écrire « non mesuré », jamais « corrigé ».
- **Le ressenti ne se juge pas à ta place :** un changement de mouvement ou de combat passe par l'étape 3.
- **Capitaliser :** un piège, une règle ou une piste rejetée qui resservira s'ajoute dans la même PR au document du
  domaine. Si le code contredit une doc, corriger la doc.

## Worktrees et Studio

- Ports Rojo : checkout principal `34972` (`rojo serve --port 34972`), tâche déléguée par T3 `34973`, worktrees du
  script `34974+` (affiché par le script, état dans `worktrees/.run/`).
- Une seule fenêtre Studio sert tous les worktrees (elle ne suit qu'un serveur Rojo à la fois) : **une seule tâche à la
  fois vérifie dans Studio**, et les tâches se la relaient par un verrou (`worktrees/.run/studio.lock`, dans le checkout
  principal quel que soit le worktree). Faire d'abord tout ce qui se passe de Studio (code, `check.sh`, tests Lune,
  `rojo build`), puis ne garder Studio que le temps de la vérification :

  ```powershell
  .\scripts\sr64-worktree.ps1 <branche> -AcquireStudio                # réserve et connecte Studio, ou code 2 avec le détenteur
  .\scripts\sr64-worktree.ps1 <branche> -AcquireStudio -WaitStudio 20 # attend jusqu'à 20 min qu'il se libère
  .\scripts\sr64-worktree.ps1 <branche> -ReleaseStudio                # libère (aussi fait par -Stop et -Remove)
  .\scripts\sr64-worktree.ps1 -StudioStatus                           # détenteur, port connecté, état du plugin
  ```

  - Réserver avant toute action Studio (MCP, connexion du plugin, demande de test à l'utilisateur), libérer juste après.
    Code 2 : continuer le travail sans Studio et réessayer plus tard, ou attendre avec `-WaitStudio`. Ne jamais
    déconnecter Studio d'un autre worktree sans le verrou.
  - Un Rojo qui ne vient pas du script se réserve avec son port : checkout principal = branche `main` (34972),
    tâche déléguée par T3 = son nom de branche et `-Port 34973`. Rojo doit déjà répondre sur ce port.
  - Un verrou est repris d'office si le Rojo de son détenteur n'écoute plus, si un autre Rojo a pris son port, ou après
    4 h : un agent qui s'arrête sans libérer ne bloque pas les autres. Une tâche qui attend l'avis de l'utilisateur
    garde le verrou jusqu'à son retour (relancer `-AcquireStudio` renouvelle les 4 h) : regrouper ces demandes.
  - **Auto-connexion, sans clic de l'utilisateur** : la réservation connecte la fenêtre Studio de SR64 au worktree par le
    plugin Rojo « CSGO autoconnect » (patch du plugin officiel, commun aux projets du poste ; sources et installation :
    `CSGO_surf_combat\tools\rojo-plugin\install.ps1` à lancer une fois par poste, puis redémarrer Studio). La libération
    renvoie Studio sur 34972 si le Rojo du checkout principal répond, sinon le déconnecte. Chaque fenêtre ne suit que sa
    place (SR64 : `100258808260106`, place publiée ouverte depuis Roblox, pas un `.rbxlx` local) ; le script inscrit le
    projet dans `%LOCALAPPDATA%\RojoAutoconnect\projects\sr64.json`. Elle ne marche qu'en mode **Edit**.
  - Si la réservation écrit « Studio ne s'est pas connecté seul » (plugin officiel, Studio fermé ou en Play) : connexion à
    la main, plugin Rojo en mode Edit : Disconnect, saisir le port, Connect. Seulement alors demander le clic à
    l'utilisateur par une question et attendre sa réponse.
  - La connexion applique le patch de Rojo sans confirmation : une instance ajoutée à la main dans Studio y est supprimée.
- Nettoyage : `.\scripts\sr64-worktree-cleanup.ps1 -DryRun` liste ce qui serait supprimé ; sans `-DryRun` il confirme
  chaque suppression (`-Confirm:$false` pour automatiser). Il couvre les worktrees du script (`worktrees/sr64-*`) **et**
  ceux de T3 (`~\.t3\worktrees\SuperRoblox64\t3-*`), découverts par `git worktree list`. PR mergée → Rojo arrêté,
  Studio libéré, worktree et branche locale supprimés ; PR fermée → idem sauf la branche ; PR ouverte ou absente → rien
  (un worktree sans PR peut être une tâche en cours : jamais touché). Refus (jamais de force) si modifications non
  commitées ou commits postérieurs à la PR ; HEAD détaché, worktree courant et checkout principal ignorés.
  Tâche planifiée (toutes les 10 min et à l'ouverture de session, sans fenêtre) : `.\scripts\install-cleanup-task.ps1`
  depuis le checkout principal, une fois par poste (`-Uninstall` pour la retirer).
- Blender : la session avec interface (MCP `blender`) sert une tâche à la fois ; les traitements par script passent par
  `"/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup`.

## Rojo Mapping

- `src/shared` -> `ReplicatedStorage/Shared`
- `src/server` -> `ServerScriptService/Server`
- `src/client` -> `StarterPlayerScripts/Client`
- `src/character` -> `StarterCharacterScripts`

Garder `default.project.json` et `ROOTS` de `tests/lib/Loader.luau` synchronisés avec l'arborescence.

## Code

- Les valeurs de jeu vivent dans des modules de configuration de `src/shared` (un par domaine), jamais en dur dans la
  logique. Un personnage = une table de données (stats de mouvement + coups) : ajouter un personnage ne demande pas de
  toucher au moteur.
- La simulation (mouvement, collisions avec le stage, éjection) est en fonctions pures dans `src/shared`, sans
  `workspace` ni raycast, pour être testée sous Lune et rejouée à l'identique par le client et le serveur.
- Toute nouvelle fonction porte 1 à 2 lignes de commentaire : « Cette méthode permet de [action] lorsque [contexte]. »

## Commandes

```bash
rojo serve --port 34972     # checkout principal (worktrees : scripts/sr64-worktree.ps1)
bash tools/check.sh         # selene + stylua --check + luau-lsp analyze sur src/, puis tests Lune
bash tools/check.sh --fix   # idem, en appliquant le formatage StyLua
lune run tests/run.luau     # tests unitaires seuls
```

- Outils gérés par Rokit (`rokit.toml`) ; configs `stylua.toml` (tabs, 120 colonnes), `selene.toml`, `.luaurc`.
- Lire la sortie complète de `check.sh` : jamais de `grep`, `tail` ni `head` dessus. Ne pas introduire d'avertissement.
- Tests (`tests/specs/*.spec.luau`) : chaque spec retourne `function(T, Loader)` ;
  `Loader.new({ Players = mock }):require("src/...")` charge un module de `src/` en simulant `game:GetService`. Ajouter
  un test pour toute correction de bug de physique.
- Binaires d'assets en Git ordinaire (attribut `binary` dans `.gitattributes`), jamais en Git LFS (quota gratuit du compte
  presque atteint) : déclarer un nouveau format avant son premier commit, 100 Mo max par fichier. Chaque version reste dans
  l'historique : ne commiter un gros `.fbx` ou `.blend` qu'une fois validé, pas à chaque essai. Branche d'avant la sortie
  de LFS : après avoir intégré `main`, `check.sh` liste les pointeurs LFS restants et la commande qui les remplace.

## Roblox Studio MCP

- **Ne jamais modifier de scripts via le MCP** : la synchro Rojo va des fichiers vers Studio. Le code se modifie dans `src/`.
- Usages : inspecter la scène, playtester (`start_stop_play`, input simulé, `get_console_output`, `screen_capture`).
- **Appels courts :** ne jamais attendre dans un `execute_luau` (boucle, `task.wait` long). Lancer l'action
  (`task.spawn`), puis lire le résultat par un appel suivant.
- Un `require` depuis le MCP charge une autre instance des modules : piloter le jeu par attributs ou remotes.
