# Stage et caméra

Format des stages, construction, apparition des combattants et caméra de combat. Les valeurs vivent dans
`src/shared` ; ce document dit où, et pourquoi elles sont ainsi.

## Format de stage

Un stage est une table de données (`Shared.Stages.Types`), enregistrée dans `Shared.Stages` sous son `id`. Tout est
exprimé dans le plan X/Y, en studs ; un rectangle est `{ left, right, bottom, top }`.

| Champ | Rôle |
|---|---|
| `platforms` | Blocs : `name`, `rect`, `passThrough` (faux = sol plein, vrai = plateforme traversable) |
| `blastZone` | Limites d'éjection : en sortir fait perdre une vie |
| `cameraBounds` | Zone où la caméra suit un combattant, contenue dans `blastZone` ; le cadre montre un peu au-delà |
| `spawnPoints` | Position des **pieds** (`x`, `y`) et sens du regard (`facing` : 1 vers +X, -1 vers -X) |
| `rebirthPoint` | Pieds d'un combattant quand son socle s'arrête (« Réapparition ») : au-dessus des plateformes, dans `cameraBounds` |
| `visual` | Rendu seulement : profondeur des blocs en Z (`depth`), avancée de leur face avant vers la caméra (`front`), couleurs RVB |

- `StageGeometry.validate(stage)` liste les incohérences (rectangle inversé, cadre hors des limites, point d'apparition
  dans le vide, aucun sol plein). Le serveur refuse de construire un stage invalide et un test valide tout le registre.
- Ajouter un stage : un module dans `src/shared/Stages/`, une ligne dans `Stages/init.luau`. Rien d'autre à toucher.
- Le serveur (`Server.StageBuilder`) crée un `Part` ancré par bloc dans `Workspace.Stage`. Le dossier porte l'attribut
  `StageId` (le client retrouve la table par cet identifiant) et chaque pièce l'attribut `PassThrough`.
- La baseplate et les `SpawnLocation` de la place sont détruits au démarrage du serveur : ils peuvent rester dans la
  place sans gêner.
- **`front` reste petit (1,5 stud) :** en perspective, une face avant avancée se dessine devant un combattant suspendu au
  rebord et n'en laisse que la tête et les mains (vu avec 6 studs, issue #90). En dessous de 1,3, l'ombre dépasse du bloc.

### Stage du jeu (`Shared.Stages.MainStage`)

Un sol plein, deux plateformes basses symétriques et une haute au centre, traversables, en blocs unis. Il a remplacé le stage de test
(sol de 80 studs, plateformes à 12 et 22) avec l'issue #10 : ce sont les dimensions de Dream Land (Super Smash Bros., Nintendo 64), relevées
dans la décompilation (`104_StagePupupuFile2.c`, `255_GRPupupuMap.c`), écrites en unités et converties par `Shared.ReferenceScale`.
**Dimensions seulement** : ni décor, ni nom repris.

| Élément | Unités | Studs | Avant |
|---|---|---|---|
| Sol | x de −2 318 à 2 318, dessus à 0, dessous à −1 072 | 53,9 de large, 12,5 de haut | 80 et 10 |
| Plateforme gauche | x de −1 841 à −951, dessus à 904 | 10,4 de large, à 10,5 | 22, à 12 |
| Plateforme droite | x de 951 à 1 892, dessus à 907 | 10,9 de large, à 10,6 | aucune |
| Plateforme haute | x de −570 à 570, dessus à 1 542 | 13,3 de large, à 17,9 | 16, à 22, décalée à droite |
| Limites d'éjection | ±9 000, haut 8 300, bas −3 500 | ±104,7 ; 96,6 ; −40,7 | ±100 ; 95 ; −55 |
| Suivi de la caméra | ±3 900, haut 4 000, bas −2 000 | ±45,4 ; 46,5 ; −23,3 | ±70 ; 55 ; −25 |
| Point de retour | (0 ; 2 526) | (0 ; 29,4) | aucun |

- **Traversée en courant** : 1,75 s (2,3 avant). Saut haut (15,8 studs) vers les plateformes basses, saut haut et saut en l'air (28,5) vers
  la haute, avec les deux personnages (test, et vérifié en jeu). D'une plateforme basse, un seul saut haut suffit pour la haute.
- **Flancs droits** : là-bas le sol se rétrécit vers le bas (±1 972 à −1 072) ; la simulation ne connaît que des rectangles. On ne peut donc
  pas se glisser sous le bord en longeant le flanc.
- **Épaisseur des plateformes** (1,5 stud) : à nous, ce sont de simples lignes dans la référence.
- **Points d'apparition**, dans l'ordre des joueurs de la référence : centre du sol, plateforme gauche, haute, droite, chacun tourné vers le plus
  proche (`scVSBattleGetStartPlayerLR`). À deux, le premier est donc au centre, tourné vers la gauche, et le second sur la plateforme
  gauche, tourné vers lui : 16,3 studs d'écart, 10,5 de haut. Gardé tel quel : ils se font face et tiennent dans un cadre de 32 studs. Le regard est
  fixe ici ; là-bas il dépend du nombre de joueurs (à trois ou plus, le premier regarderait à droite).
- **Les limites se jugent aux pieds**, pour les joueurs comme pour le mannequin et les outils : avant l'issue #10, le serveur prenait le
  centre du corps d'un joueur, 3 studs plus haut.

## Apparition

`Server.FighterSpawner` coupe `Players.CharacterAutoLoads` et charge lui-même les personnages (le rig commun à tous
les joueurs, cf. `docs/movement.md`) : `LoadCharacterWithHumanoidDescriptionAsync` ne rend la main qu'une fois le
personnage en place, ce qui permet de le poser ensuite sur son point d'apparition sans course avec le placement par
défaut de Roblox. Un combattant en jeu porte le tag `Fighter` (`GameConfig.FIGHTER_TAG`) et les attributs
`SpawnPoint` et `RootHeight`, d'où le client démarre la simulation de son déplacement.

**Qui tient le personnage, et qui juge ses sorties** (`Shared.SpawnGate`, pur ; issue #64). Le client s'annonce par
`GameConfig.DRIVEN_REMOTE` :

| Moment | Personnage | Limites d'éjection |
|---|---|---|
| Client pas encore prêt, ou jeu pas fini de charger (`Player.Presence`, publicité de lancement comprise) ; puis au menu, jusqu'à « Jouer » (`docs/combat.md`, « Entrer dans la partie, la quitter ») | aucun : le joueur n'est pas dans la partie | rien à juger |
| Apparu, son client ne le pilote pas encore | ancré par le serveur sur son point d'apparition ; il peut être touché | pas jugées |
| Son client annonce qu'il pilote **ce** modèle | libéré, propriété réseau donnée au client | jugées tout de suite, sans délai ; sur son socle, dès qu'il l'a quitté |
| Rien d'annoncé après `GameConfig.DRIVE_TIMEOUT` (30 s) | | une vie perdue, comme une sortie ; le délai repart à la réapparition |

La même règle vaut à chaque apparition : entrée dans la partie, réapparition après une sortie, changement de personnage,
nouvelle partie. Un client qui n'annonce rien n'y gagne ni invulnérabilité (10 s au plus, « Réapparition »), ni place sans fin : personne ne peut éjecter un
personnage ancré, c'est la limite de temps qui le sort. Il ne la repousse pas en changeant de personnage : tant qu'il ne pilote
pas, sa demande attend (`FighterSpawner.situationOf`).

Sortir de `blastZone` retire le tag et coûte une vie (`Server.MatchService`, cf. `docs/combat.md`) ; le combattant
revient d'en haut après `GameConfig.RESPAWN_DELAY`, ou reste spectateur s'il n'a plus de vie.

Pièges :

- Le chargement rend la main après plusieurs images, pendant lesquelles l'ancien personnage est encore hors limites.
  Le joueur reste marqué « en réapparition » jusqu'à la fin du chargement, sinon le contrôle des limites le fait
  réapparaître une deuxième fois (constaté en playtest : retour brutal au point d'apparition 0,8 s après).
- Roblox charge un personnage en (0 ; 103), **au-dessus des limites** du stage (plafond à 96,6), et en donne aussitôt la
  propriété réseau au client. Celui-ci le reçoit là-haut et y renvoie sa position tant qu'il n'a pas traité la pose sur le point
  d'apparition. Un délai fixe (l'ancien `SPAWN_GRACE`, 1 s) n'y suffit pas : relevé côté serveur, un client figé au mauvais
  moment a renvoyé y = 105,7 **3,7 s** après la pose (jusqu'à 12 s sur un poste saturé), une vie perdue sans être sorti.
- « Attendre que le serveur ait vu le personnage dans le stage » ne marche pas non plus : le serveur vient de l'y poser, il l'y
  voit donc avant que le client n'ait rien envoyé. Seule une annonce du client dit qu'il pilote.
- Le défaut est rare quand l'apparence est en cache (chargement en moins d'une image, la position d'en haut n'est jamais
  transmise). Pour le reproduire : ralentir le chargement (0,2 s) et figer le client 2,5 s à l'image où il reçoit le personnage.

## Réapparition

Après une vie perdue, un combattant redescend sur un socle et le quitte quand il veut (issue #124). Règles de Super Smash Bros. (Nintendo 64),
relevées dans `ftcommonrebirth.c`, `ftcommondead.c` et la table des états ; aucun code ni visuel repris. Valeurs dans
`Shared.RebirthConfig`, règles pures dans `Shared.Combat.Rebirth`, déroulé dans `Fighter` (`newRebirth`, `stepRebirth`). L'entrée dans la partie,
une nouvelle partie et le changement de personnage gardent les points d'apparition.

| Moment (images depuis le début de la descente) | Règle |
|---|---|
| 45 images après la sortie | il part du haut des limites (96,6 studs), couché sur le ventre, tourné comme à sa sortie |
| 0 à 90 | descente : l'écart au point de retour (29,4 studs) décroît comme le carré du temps restant |
| 45 | la caméra commence à le suivre, à 46,2 studs de haut, marges × 0,6 jusqu'à ce qu'il parte ; jamais de bulle |
| 75 à 105 | il se relève (30 images, le relevé d'un combattant mis à terre) |
| après 105 | debout, il peut partir ; une direction déjà tenue le fait partir aussitôt |
| 390 | sans rien faire, le socle disparaît sous lui |
| après son départ | 120 images d'invulnérabilité, même s'il attaque |

- **Toute action le fait tomber, et elle est perdue**, saut et attaque compris : là-bas, le socle n'est pas un sol, l'état demandé (préparation du saut,
  coup) devient une chute à la même image. Un spécial, lui, passe à sa version aérienne et sort. Il garde son saut en l'air.
- **Direction, bas et bouclier comptent tenus** ; saut, attaque, saisie et spécial, à l'appui.
- **Intouchable sur le socle**, invulnérable ensuite : les deux se montrent par le même `SpawnShield`.
- **Plusieurs à la fois** : colonnes à 0, −11,6, +11,6 et −23,3 studs, la première libre (`Rebirth.freeRank`). Le mannequin compte.
- **Le socle** (`Client.RebirthDisplay`) : deux dalles unies à la couleur du joueur, 5,4 studs de large, posées sous les pieds affichés. Il disparaît
  d'un coup, comme là-bas.

**Serveur** (`Server.RebirthService`), qui tient seul l'heure de la protection (issue #93) :

| Moment | Protection |
|---|---|
| Posé, son client ne le pilote pas encore | 10 s au plus (`DRIVE_GRACE`) ; ensuite plus rien, même s'il pilote plus tard |
| Son client le pilote | tout le temps du socle depuis cette annonce, plus 0,5 s de réseau |
| Ce temps écoulé, il y est encore (appareil lent ou figé) | le serveur lui dit de le quitter ; protégé encore 3 s au plus (`EVICTION_GRACE`), ensuite plus rien |
| Il quitte le socle, encore protégé | 2 s depuis là |

Le client annonce son départ (`DRIVEN_REMOTE`, `RebirthConfig.LEFT`) ; le serveur lui envoie le même mot pour l'en faire partir. Sans annonce, il le tient
pour parti s'il a lancé un coup, subi un coup ou une prise (`CombatService.onStruck`), ou si son corps est vu à plus de 3 studs du trajet. Répéter une
annonce ne prolonge rien. Un client modifié reste donc protégé 12 s au plus après sa prise en main, sans pouvoir frapper.

Le retour est prévu par `RebirthService.later` : une nouvelle partie ou un départ l'oublie (`forget`), même pendant le chargement du personnage
(`isReturning`), avec la protection en cours.

L'attribut `Rebirth` du modèle (`waiting`, puis l'heure du serveur au départ de la descente) le dit aux autres clients. Qui l'a vu partir compte depuis
l'arrivée de l'annonce, comme le corps affiché ; qui arrive en cours de route, depuis l'heure publiée. Pose, caméra et bulle passent par
`RebirthDisplay.tickOf`.

Pièges :

- **La descente part du bord même des limites** : jugée comme le reste, elle coûtait une vie à un arrondi près. `SpawnGate.judge` n'y touche pas tant que
  `RebirthService.check` le voit sur le trajet.
- **Le serveur compte en secondes, le client en ticks simulés**, au plus `MAX_TICKS_PER_FRAME` par image : un appareil lent ou figé est encore sur son
  socle quand le temps est écoulé. Le temps seul finit donc la protection, jamais la place : les limites ne sont jugées qu'une fois le corps hors du trajet.
- **Une partie peut être relancée entre la sortie et le retour** : le retour non annulé remettait le joueur en haut, protégé, dans la nouvelle partie.
- **Le stage ne connaît pas le socle** : tout ce qui mesure une hauteur au-dessus d'un bloc (pieds posés, ombre, boutons de personnage « au sol ») le voit en
  l'air. D'où la hauteur nulle rendue par `PoseController` et l'ombre retirée.
- **Le mannequin garde le même modèle** d'une vie à l'autre : son point de sortie n'est effacé qu'à son départ du socle, sinon la caméra le croirait
  remplacé et tiendrait sa place 3 s.

**Vérifié en jeu** (Studio, 2026-12-30) :

| Mesure | Référence | Relevé |
|---|---|---|
| Relevé, puis libre d'agir, depuis le premier tick | 1,25 s ; 1,75 s | 1,24 s ; 1,74 à 1,76 s |
| Départ forcé sans rien faire | 6,5 s | 6,49 s |
| Protection après le départ | 2 s | 2,00 à 2,02 s |
| Sortie → posé en haut | 0,75 s | mannequin 0,75 s ; joueur 1,3 à 1,4 s depuis la sortie sur son écran : trajet vers le serveur et chargement du personnage en plus |
| Joueur et mannequin sortis en même temps | colonnes 0 et −11,6 | idem, aucune bulle tant qu'ils sont sur leur socle |

- Novice sorti par le bas, la gauche, la droite et le haut ; Chud par le bas (joueur) et la gauche (mannequin) ; départ par attaque, saut, spécial haut, direction tenue et temps écoulé ;
  changement de personnage sur le socle (2,0 s de protection restante) ; partie relancée 0,3 s après une sortie : joueur et mannequin sur leur point
  d'apparition, sans protection.
- **À deux joueurs**, réseau dégradé simulé (150 et 180 ms, gigue 70 et 90 ms, 0,5 % de pertes) : deux retours ensemble, vus pareil des deux côtés ; aucune vie
  perdue à tort ; client modifié parti sans l'annoncer, repéré en 0,45 s. L'annonce d'un socle arrive chez l'autre 0,2 à 0,4 s après.
- **Non vérifié en jeu :** appareil figé sur son socle, coup reçu sans protection, joueur qui arrive en cours de route (tests Lune seulement).

## Caméra

Vue de profil : la caméra est sur l'axe +Z, regarde vers -Z, et ne tourne jamais (+X est à droite de l'écran). Elle est
en `Scriptable` et le projet Rojo met `DevComputerMovementMode` et `DevTouchMovementMode` à `Scriptable` : les scripts
par défaut de Roblox ne pilotent ni la caméra ni le personnage, le joueur ne peut donc ni tourner ni zoomer.

Le zoom s'exprime en **hauteur de cadre** : la hauteur, en studs, de la tranche du plan de combat visible à l'écran.
La distance de la caméra s'en déduit (`demi-hauteur / tan(FOV / 2)`), ce qui rend les réglages indépendants du champ
de vision et du ratio d'écran.

Le cadre suit les règles de Super Smash Bros. (Nintendo 64) depuis l'issue #114 (décision de l'utilisateur du 2026-12-30 :
« tu fais pareil que Smash »), réglages dans `Shared.CameraConfig` :

1. `Client.CameraController` relève chaque modèle qui porte le tag `Fighter` : centre du corps, regard, occupation.
2. `Shared.CameraSubjects` (pur) dit qui est au repos, et garde un instant le point de sortie d'un éjecté ou la place d'un
   combattant remplacé.
3. `Shared.CameraFraming.computeTarget` (pur) réserve une place autour de chacun ; la plus forte des deux contraintes
   (hauteur, ou largeur ramenée au ratio d'écran) fixe la hauteur de cadre.
4. `Shared.CameraFraming.step` (pur) lisse par ressort amorti critique : pas de dépassement, départ à vitesse nulle.

`lune run tools/measure-camera.luau` donne le cadre de situations types sur cinq écrans.

### Règles de la référence

Relevées dans la décompilation (`gmcamera.c`, `ftcommondead.c`, `ftcommonrebirth.c`, `203_MarioMain.c`). Échelle :
`Shared.ReferenceScale` (447 unités pour 5,2 studs), comme tout le reste.

| Règle | Référence | Ici |
|---|---|---|
| Champ de vision vertical | 38° | 38° |
| Point suivi | 250 unités au-dessus des pieds (0,56 personnage) | centre du corps (2,9 studs, même hauteur) |
| Place devant le regard, derrière, au-dessus et en dessous | 1000, 700, 700 unités | 11,6 ; 8,1 ; 8,1 studs |
| Multiplicateur selon le nombre de combattants (1, 2, 3, 4) | 1,5 ; 1,32 ; 1,16 ; 1 | idem |
| Combattant qui ne fait rien depuis 120 images | marges × 0,75 | idem, après 2 s |
| Distance la plus courte, la plus longue | 2500 et 30000 unités, soit 1722 et 20660 de haut | cadre de 20,0 et 240 studs |
| Centre abaissé vers le sol quand le cadre s'élargit | de 0 à 13,6 % de sa hauteur, quand la demi-étendue va de 1000 à 2000 unités | idem, de 11,6 à 23,3 studs |
| Combattant hors de la zone de suivi | son point est ramené au bord ; ses marges restent montrées au-delà | idem (`cameraBounds`) |
| Combattant éjecté | son point de sortie reste cadré 45 images, puis il ne compte plus jusqu'à son retour | idem, 0,75 s |
| Combattant éliminé | ne compte plus | idem |
| Personne à cadrer | cadre de 4000 unités centré sur l'origine | idem, 46,5 studs, au démarrage et après 3 s d'absence |
| Projectiles | ignorés, sauf trois que l'on dirige ou rattrape (boomerang de Link, foudre de Ness, œuf de Yoshi) | aucun de nos projectiles n'est dans ce cas |

`camera_zoom` vaut 1 pour tous les personnages : il n'y a pas de réglage par personnage. `camera_zoom_base` n'est pas un
réglage de caméra : c'est la hauteur de l'étiquette du joueur (« 1P »).

Les trois cadres mesurés sur la vidéo se retrouvent par ces règles, repos compris (le partenaire immobile de l'entraînement est
au repos ; sans cette règle, le deuxième cadre sort 9 % trop large). Écran de la référence (15:11) :

| Situation | Référence | Ici, avant | Ici | Ici en 16:9 | Ici en 2,40 |
|---|---|---|---|---|---|
| Côte à côte, tous deux au repos | 26 % (20 studs) | 17,3 % (30,0) | 26,0 % (20,0) | 26,0 % (20,0) | 26,0 % (20,0) |
| Côte à côte, un seul au repos | | 17,3 % (30,0) | 24,2 % (21,5) | 24,2 % (21,5) | 24,2 % (21,5) |
| Un en hauteur, un au sol | 18 % (29) | 17,3 % (30,0) | 17,9 % (29,1) | 17,9 % (29,1) | 17,9 % (29,1) |
| Écartés de 33 studs | 12 % (44) | 12,4 % (42,1) | 11,8 % (44,2) | 15,3 % (33,9) | 18,1 % (28,7) |
| Seul, au repos puis en action | | 17,3 % (30,0) | 26,0 puis 21,3 % (20,0 puis 24,4) | idem | idem |
| Aux deux bords du sol | | 7,0 % (74,8, sol de 80) | 9,7 % (53,8) | 12,6 % (41,3) | 17,0 % (30,5) |
| Départ à deux joueurs | | non relevé | 16,2 % (32,0) | 16,2 % (32,0) | 16,2 % (32,0) |
| Départ à quatre joueurs | | non relevé | 14,5 % (36,0) | 15,2 % (34,2) | 14,1 % (37,0) |
| Un au centre, un au bord de la zone suivie | | non relevé | 10,6 % (49,0) | 13,8 % (37,6) | 18,7 % (27,8) |
| Un au centre, un en haut de la zone suivie | | non relevé | 8,0 % (65,1) | 8,0 % (65,1) | 7,6 % (68,7) |

**Sur un écran plus large que celui de la référence, un cadre fixé par la largeur est plus serré** : la règle divise par le
ratio de l'écran, elle garantit la largeur montrée, pas la hauteur. C'est voulu, et cela agrandit les personnages.

### Écarts avec la référence, et pourquoi

- **La caméra ne pivote pas** (décision de l'utilisateur, et nos personnages dessinés sont plats). La référence tourne autour
  du point visé : en largeur, jusqu'à **17,5°** de chaque côté (1° par 133 unités, soit 1,55 stud, d'écart au centre du
  stage) ; en hauteur, elle regarde de **5 à 17°** vers le bas (10° propres au stage de la vidéo, corrigés de -5 à +7°
  selon la hauteur du point visé). À ces angles, une hauteur à l'écran ne change que de quelques pour cent.
- **Lissage par ressort.** La référence comble chaque image une part de l'écart : 5 à 10 % pour la position selon la
  distance (9,8 % de près, 8 à 9 % de loin), 10 % pour le recul. Elle part donc d'un coup quand la cible saute. Le ressort a
  le même retard sur un mouvement régulier (`SMOOTH_TIME` = 0,16 s, 9 à 10 images) mais part d'une vitesse nulle.
- **Resserrement plus lent :** dans la référence l'élargissement est visé tout de suite, le resserrement perd 7,5 % de
  l'écart par image. Ici ce retard porte sur la cible (`ZOOM_IN_DELAY` = 0,21 s), avant le ressort commun.
- **Sortie par le haut :** là-bas, le combattant s'éloigne dans le ciel ou tombe devant la caméra pendant 3 s, sa vie tombe ensuite ; ici, comme
  par les côtés (issue #150).
- **Combattant hors de l'image :** montré dans une bulle au bord de l'écran, comme dans la référence (issue #121) : voir « Bulle d'un
  combattant hors de l'image ».
- **HUD (issue #87) :** il couvre 9 % d'un écran de 1080 de haut et 20 % d'un petit téléphone (Galaxy A06, marge de sécurité comprise ; 34 % avant
  l'issue #161), tailles dans `docs/interface.md`. Le cadre descend pour que les pieds du plus bas passent au-dessus, et s'élargit un peu si la place
  manque. Sans effet dans les situations du tableau : sur le petit téléphone, « un en hauteur » revient à 29,1 studs (33,9 avec l'ancien HUD), et
  « quatre joueurs au départ » passe de 45,6 à 37,3. De
  même, le centre abaissé ne descend jamais jusqu'à couper la tête du plus haut.

### Bulle d'un combattant hors de l'image

La caméra suit un combattant jusqu'à 45 studs du centre et le perd vers 57, alors qu'on revient de 85 : depuis l'issue #121, une bulle le montre
au bord de l'image, à tous les joueurs, lui compris. Règles de la référence (`ifCommonPlayerMagnify*` dans `ifcommon.c`,
`gmCameraPlayerMagnifyFuncMatrix`, `ftDisplayMainProcDisplay`), réglages dans `Shared.BubbleConfig`, calcul pur dans
`Shared.OffscreenBubble`, dessin dans `Client.BubbleDisplay`. Rien sur le serveur ni dans la simulation.

| Règle | Référence (image de 300 × 220 points) | Ici |
|---|---|---|
| Apparition | le point du corps à 250 unités des pieds, avancé de 250 vers le centre de l'image, passe le bord : le corps entier est sorti | idem (2,9 studs) |
| Disparition | dès que ce point rentre | quand il est rentré de 45 unités (0,5 stud) : un corps sur le bord ne fait pas clignoter la bulle |
| Place | sur la ligne du centre de l'image au combattant, à 20 points × taille du bord (5 de plus à gauche et à droite) | idem, puis ramenée hors de l'interface |
| Taille | celle de 600 unités à l'image, divisée par 18 points ; 3 au plus : **elle suit le zoom, pas la distance du combattant** | idem ; réduite si la place libre manque |
| Anneau | rayon 11,2 points × taille, épaisseur 2,3 (mesurés sur la vidéo) | idem |
| Contenu | le personnage dans sa pose, sans perspective, fenêtre de 900 unités centrée 300 au-dessus des pieds : il est un peu sous le centre, aux deux tiers de sa taille à l'image | idem |
| Flèche | triangle plein de 13 à 19,7 points × taille du centre, large de 6, du côté du combattant | idem |
| Couleurs | anneau et flèche à la couleur du joueur (blanc pour l'ordinateur) ; fond à la couleur de brume du stage, **opaque** | idem ; fond bleu ciel de la vidéo (174, 243, 253) |
| Plusieurs dehors | une bulle chacun ; elles se recouvrent si elles tombent au même endroit | idem, celle du joueur local devant |
| Éliminé, éjecté vers le haut (étoile), sur son socle | pas de bulle | disparaît avec le tag `Fighter`, à la sortie des limites ; aucune sur le socle |

La taille mesurée sur la vidéo tombe sur la règle : 2,23 à 280,1 s et 2,00 à 247,57 s, d'après la place de la bulle comme d'après son diamètre
(49,6 et 44,9 points).

**Écarts :**

- **Place libre.** La référence laisse la bulle passer sur les pourcentages. Ici elle reste entre la barre du haut (boutons de personnage) et les
  panneaux de vies, dans la zone sûre d'un téléphone. Écartée, elle n'est plus sur la ligne du centre : la flèche vise alors le combattant
  depuis la bulle.
- **Entrée en scène.** Pas de bulle pour un combattant qui apparaît tant qu'il n'est pas entré dans l'image, ou resté 1 s dans les limites :
  Roblox le charge au-dessus du stage (« Apparition »), et la caméra met un instant à le rejoindre.
- **Pas repris :** les flèches roses qui défilent à mi-hauteur (`ifCommonPlayerArrows*`) préviennent qu'un combattant est sorti par la gauche ou la
  droite et pointent vers l'intérieur, avec un son répété toutes les 30 images.
- **Absents de la bulle :** ce qui n'est pas une pièce du personnage (bouclier, traînée, ressort du spécial haut).

**Dessin.** Un `ViewportFrame` par bulle, avec une copie des pièces visibles du personnage, créées la première fois qu'elles se montrent et
replacées à chaque image. Fermée, elle n'est pas dessinée.

Mesures (Studio, 2026-12-30, deux Novice et deux Chud dehors, tous en mouvement, bulles montrées et masquées en alternance toutes les
secondes) :

| Écran simulé | Avec quatre bulles | Bulles masquées |
|---|---|---|
| Galaxy A06 (799 × 359) | 60,0 images/s ; 95e centile 18,1 ms ; rendu 3,15 ms (processeur) et 3,66 ms (carte graphique) | 60,0 ; 18,1 ; 3,09 et 2,90 |
| 1920 × 1080, poste chargé par d'autres tâches | 31,5 images/s | 31,8 |

Le script prend 0,55 ms par image avec quatre bulles. C'est le poste de développement qui calcule : **non mesuré sur un vrai téléphone**.

**Pièges :**

- **Une pièce qui porte un nom de membre (`Head`, `UpperTorso`…) perd sa matière Neon sous un modèle à `Humanoid` :** le Chud sortait gris.
  Ses copies vont droit dans le `WorldModel` ; seul le rig passe par un corps à `Humanoid`, sans lequel son pantalon ne se dessine pas.
- **Un maillage qu'un `ViewportFrame` dessine pour la première fois vide toute la fenêtre 4 à 5 images**, même s'il est déjà à l'écran dans le
  monde. D'où la réserve (`createStock`) : une copie de chaque maillage, dessinée d'avance dans une fenêtre de 4 points presque transparente.
- **Un `ViewportFrame` ne connaît que la perspective** : l'absence de perspective est imitée par un champ de 4° vu de loin.
- **Position et taille en parts de l'écran** (`UDim2.fromScale`) : en points, elles sont arrondies à l'entier et la bulle avance par à-coups.
- **Ne pas copier le modèle entier :** la copie porterait le tag `Fighter` et la caméra la cadrerait.
- **Entre l'image et la bulle, un court vide :** un corps qui passe le bord à l'horizontale n'est plus visible 1 à 2 studs avant que la bulle s'ouvre
  (et après qu'elle se ferme). La référence a le même (vidéo, 247,5 s).

### Tremblement

Appliqué depuis l'issue #120 : `docs/effects.md`, « Tremblement ». Il s'ajoute à la caméra après le cadre : ni `CameraFraming`, ni le lissage, ni la bulle
ne le voient (`CameraController.frame` rend le cadre sans lui).

### Pièges

- **Le cadre n'est plus borné par `cameraBounds`, le point suivi l'est.** Jusqu'à l'issue #114 le cadre entier devait tenir dans
  ce rectangle : il butait dessus en se décalant et en se resserrant à la fois (à-coup signalé par l'utilisateur, la
  vitesse en x chutait de 89 % en une image). Il fallait un seul temps de lissage et une tolérance d'arrondi pour
  l'éviter. Sans butée, ni l'un ni l'autre n'est nécessaire. Ne pas remettre de borne après le lissage.
- **Un dézoom et un rezoom de rythmes différents se font sur la cible**, pas par des temps de lissage différents par axe.
- **Le repos se déduit de la position et des annonces du serveur**, pas de `MoveState` : cet attribut n'est pas répliqué, un
  autre joueur ne serait jamais au repos et chacun verrait un cadre différent.
- **Un combattant sans tag `Fighter` n'est pas forcément parti.** `Shared.CameraSubjects` distingue trois absences : éjecté (le serveur
  a écrit `ExitPoint` sur le modèle avant de retirer le tag : ce point reste cadré 0,75 s), remplacé ou en chargement (sa place
  reste cadrée jusqu'à 3 s, `ABSENCE_HOLD`), parti (son entrée a quitté `MatchState` : oublié aussitôt). Il est suivi par
  `CombatantId`, pas par modèle, qui change à chaque apparition. Sans personne, le dernier cadre tient aussi 3 s : un
  joueur seul ne voit pas la caméra partir vers l'origine puis revenir.
- **Ne pas déduire la sortie de la dernière position vue** : à 250 studs/s, un client en retard de 0,2 s voit encore l'éjecté dans la
  zone de suivi quand il sort.
- **`Camera.ViewportSize` ne compte pas les marges de sécurité d'un téléphone, l'image si :** Galaxy A06, 338 points annoncés pour 359
  dessinés (705 pour 799 en largeur), et le champ de vision couvre l'image entière. Le ratio et la place des panneaux se mesurent donc sur un
  `ScreenGui` plein écran (`HudController.screen`, `CameraFraming.view`), jamais sur `ViewportSize` (premier essai : pieds encore cachés).
- Le cadre est garanti dans le plan de combat (Z = `PLANE_Z`). Avec la perspective, ce qui est plus loin que le plan
  déborde du cadre : un décor d'arrière-plan devra dépasser `cameraBounds` de plus de 18 studs de chaque côté.
- La descente du centre se compte depuis y = 0 : un stage doit garder le dessus de son sol principal à cette hauteur.

## Déplacement

Le déplacement provisoire de l'issue #1 (`Humanoid` de Roblox) a été remplacé par le contrôleur sur mesure : voir
`docs/movement.md`. Les pièces du stage ne servent plus qu'au rendu : les collisions sont calculées sur la table du
stage, et les combattants sont dans un groupe de collision qui ne touche pas le décor.

Piste rejetée, à ne pas reprendre : faire porter les plateformes traversables par le moteur physique en basculant leur
`CanCollide`. La suspension du `Humanoid` fait osciller la vitesse verticale au repos (±5 studs/s mesurés) ;
conditionner la collision à cette vitesse fait vibrer le personnage.

## Mesures (playtest Studio, 2026-12-30, ancien stage et ancienne échelle)

Tablette simulée (1179 × 819, ratio 1,44), Novice et mannequin, mêmes positions et mêmes touches avant et après l'issue #114 :

| Situation | Avant | Après |
|---|---|---|
| Côte à côte, au repos | 30,0 studs (17,3 %) | 20,0 studs (26,0 %) |
| Un au sol, un sur la plateforme basse (12 studs plus haut) | 30,0 studs, pieds sous les panneaux | 28,1 studs (18,5 %), pieds dégagés |
| Écartés de 33 studs, au repos | non relevé (39,9 par le calcul) | 39,2 studs (13,3 %) |
| Double saut, au plus haut | 47,2 studs | 49,8 studs |
| Éjection à 180 % (ancienne formule, avant #112), 0,7 s après le coup | éjecté 10 studs au-delà du bord de l'image | 1 stud au-delà |
| Après la sortie des limites | cadre resserré aussitôt | point de sortie cadré 0,75 s |

Autres écrans vérifiés en jeu : 1279 × 720 (28,1 studs pour « un en hauteur »), fenêtre 1289 × 548, Galaxy A06. Quatre combattants et l'écran 15:11 : par
le calcul seulement.

## Mannequin de test (Studio seulement)

(Dans le jeu publié, ce sont les bots d'entraînement qui servent d'adversaires : `docs/bots.md`. Le mannequin se retire quand ils entrent en jeu.)

`Server.Debug.TestDummy` crée `Workspace.TestDummy`, un deuxième combattant sans entrées que la caméra cadre. Depuis
le combat (issue #17) il est simulé par le serveur avec la même machine à états que les joueurs : il encaisse les
coups, est éjecté, sort des limites et réapparaît (`docs/combat.md`). Il a le corps articulé d'un joueur (issue #103). Il apparaît sur le deuxième point du stage,
face au premier joueur, sur la plateforme gauche.

- En jeu : `T` le téléporte sous la souris, `Y` le retire ou le remet, `U` fait défiler son pourcentage de dégâts.
- Par le MCP (DataModel **Server**) : attributs `PlanePosition` (Vector2, centre du corps : une commande de
  téléportation, pas sa position courante), `Enabled`, `DebugPercent` et `Participant` (faux : hors partie, il
  réapparaît sans fin). Réécrire la même valeur ne déclenche rien : écrire `nil` puis la valeur.
- Téléporté en l'air, il tombe : il n'est plus figé là où on le pose. Pour le cadrage de la caméra, le poser sur une
  plateforme, ou lire sa position sur `HumanoidRootPart`.
