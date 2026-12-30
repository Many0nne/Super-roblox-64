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
| `cameraBounds` | Cadre maximal de la caméra, contenu dans `blastZone` |
| `spawnPoints` | Position des **pieds** (`x`, `y`) et sens du regard (`facing` : 1 vers +X, -1 vers -X) |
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

### Stage de test

Sol plein de 80 studs de large (x de -40 à 40, dessus à y = 0) ; plateforme basse à gauche (x de -30 à -8, dessus à
y = 12) ; plateforme haute à droite, plus courte (x de 10 à 26, dessus à y = 22). Cadre de la caméra 140 × 80 studs,
limites d'éjection 200 × 150. Quatre points d'apparition sur le sol : les deux premiers au centre, face à face.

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
| Client pas encore prêt, ou jeu pas fini de charger (`Player.Presence`, publicité de lancement comprise) | aucun : le joueur n'est pas dans la partie | rien à juger |
| Apparu, son client ne le pilote pas encore | ancré par le serveur sur son point d'apparition ; il peut être touché | pas jugées |
| Son client annonce qu'il pilote **ce** modèle | libéré, propriété réseau donnée au client | jugées tout de suite, sans délai |
| Rien d'annoncé après `GameConfig.DRIVE_TIMEOUT` (30 s) | | une vie perdue, comme une sortie ; le délai repart à la réapparition |

La même règle vaut à chaque apparition : entrée dans la partie, réapparition après une sortie, changement de personnage,
nouvelle partie. Un client qui n'annonce rien n'y gagne ni invulnérabilité, ni place sans fin : personne ne peut éjecter un
personnage ancré, c'est la limite de temps qui le sort. Il ne la repousse pas en changeant de personnage : tant qu'il ne pilote
pas, sa demande attend (`FighterSpawner.situationOf`).

Sortir de `blastZone` retire le tag et coûte une vie (`Server.MatchService`, cf. `docs/combat.md`) ; le combattant
réapparaît après `GameConfig.RESPAWN_DELAY`, invulnérable un court instant, ou reste spectateur s'il n'a plus de vie.

Pièges :

- Le chargement rend la main après plusieurs images, pendant lesquelles l'ancien personnage est encore hors limites.
  Le joueur reste marqué « en réapparition » jusqu'à la fin du chargement, sinon le contrôle des limites le fait
  réapparaître une deuxième fois (constaté en playtest : retour brutal au point d'apparition 0,8 s après).
- Roblox charge un personnage en (0 ; 103), **au-dessus des limites** du stage de test (plafond à 95), et en donne aussitôt la
  propriété réseau au client. Celui-ci le reçoit là-haut et y renvoie sa position tant qu'il n'a pas traité la pose sur le point
  d'apparition. Un délai fixe (l'ancien `SPAWN_GRACE`, 1 s) n'y suffit pas : relevé côté serveur, un client figé au mauvais
  moment a renvoyé y = 105,7 **3,7 s** après la pose (jusqu'à 12 s sur un poste saturé), une vie perdue sans être sorti.
- « Attendre que le serveur ait vu le personnage dans le stage » ne marche pas non plus : le serveur vient de l'y poser, il l'y
  voit donc avant que le client n'ait rien envoyé. Seule une annonce du client dit qu'il pilote.
- Le défaut est rare quand l'apparence est en cache (chargement en moins d'une image, la position d'en haut n'est jamais
  transmise). Pour le reproduire : ralentir le chargement (0,2 s) et figer le client 2,5 s à l'image où il reçoit le personnage.

## Caméra

Vue de profil : la caméra est sur l'axe +Z, regarde vers -Z, et ne tourne jamais (+X est à droite de l'écran). Elle est
en `Scriptable` et le projet Rojo met `DevComputerMovementMode` et `DevTouchMovementMode` à `Scriptable` : les scripts
par défaut de Roblox ne pilotent ni la caméra ni le personnage, le joueur ne peut donc ni tourner ni zoomer.

Le zoom s'exprime en **hauteur de cadre** : la hauteur, en studs, de la tranche du plan de combat visible à l'écran.
La distance de la caméra s'en déduit (`demi-hauteur / tan(FOV / 2)`), ce qui rend les réglages indépendants du champ
de vision et du ratio d'écran.

`Shared.CameraFraming` (fonctions pures, testées sous Lune) :

1. `computeTarget` : boîte englobante des combattants (ceux qui portent le tag `Fighter`), marges, puis la plus forte
   des deux contraintes (hauteur, ou largeur ramenée au ratio d'écran) fixe la hauteur de cadre.
2. `constrain` : borne le zoom (`MIN_FRAME_HEIGHT`, `MAX_FRAME_HEIGHT`, taille de `cameraBounds`), puis recale le
   centre pour que le cadre reste dans `cameraBounds`.
3. `step` : lissage par ressort amorti critique (pas de dépassement, départ à vitesse nulle donc pas d'à-coup quand la
   cible saute, par exemple à une réapparition), avec le même temps sur les trois axes, puis `constrain` en garde-fou.

Réglages dans `Shared.CameraConfig` : champ de vision, hauteurs de cadre minimale et maximale, marges, temps de
lissage (`SMOOTH_TIME`, unique).

Pièges :

- **Un seul temps de lissage pour x, y et le zoom.** La première version lissait la position en 0,25 s et le rezoom en
  0,6 s : quand la caméra devait se décaler vers un bord et se resserrer à la fois (mannequin en haut à droite retiré,
  joueur au bord gauche du sol), le centre arrivait contre le cadre du stage alors que le zoom était encore large,
  butait dessus, puis rampait au rythme du zoom. À-coup signalé par l'utilisateur ; mesuré par le test « continuité » :
  la vitesse en x chutait de 89 % en une image (image 42, 16:9). Avec le même ressort sur les trois axes, le cadre
  lissé reste dans le cadre du stage sans jamais toucher la borne. Un dézoom plus vif que le rezoom devra se faire
  sur la cible (retarder le resserrement de la boîte des combattants), pas par des temps de lissage différents.
- **La vitesse n'est annulée que par une vraie butée.** Un cadre qui part du dézoom maximal vers un bord longe
  exactement la borne et la franchit d'un arrondi à chaque image : annuler la vitesse à chaque correction hachait le
  mouvement (chute de 85 % à l'image 6 en ratio 2,40). Tolérance `BOUND_EPSILON` dans `CameraFraming.step`.
- Un combattant éjecté au-delà de `cameraBounds` est ramené au bord avant le calcul : la caméra ne le suit pas dehors.
- Sans combattant (réapparition en cours), la caméra garde son dernier cadre.
- Le cadre est garanti dans le plan de combat (Z = `PLANE_Z`). Avec la perspective, ce qui est plus loin que le plan
  (fond du décor) déborde du cadre : un décor d'arrière-plan devra être plus large que `cameraBounds`.
- Sur un écran très large, `cameraBounds` l'emporte sur `MIN_FRAME_HEIGHT` : le zoom ne peut pas montrer plus large
  que le stage.

## Déplacement

Le déplacement provisoire de l'issue #1 (`Humanoid` de Roblox) a été remplacé par le contrôleur sur mesure : voir
`docs/movement.md`. Les pièces du stage ne servent plus qu'au rendu : les collisions sont calculées sur la table du
stage, et les combattants sont dans un groupe de collision qui ne touche pas le décor.

Piste rejetée, à ne pas reprendre : faire porter les plateformes traversables par le moteur physique en basculant leur
`CanCollide`. La suspension du `Humanoid` fait osciller la vitesse verticale au repos (±5 studs/s mesurés) ;
conditionner la collision à cette vitesse fait vibrer le personnage.

## Mesures (playtest Studio, fenêtre 1289 × 536, ratio 2,40)

| Situation | Hauteur de cadre | Distance caméra |
|---|---|---|
| Combattant seul | 30,0 studs | 41,2 studs |
| 2 combattants écartés de 58 studs en X et 25 en Y | 43,1 studs | 59,2 studs |
| Mannequin hors du cadre du stage (95, 90) | 58,1 studs (cadre x de -69,6 à 70,0 ; y de -3,1 à 55,0) | 79,8 studs |

Sur cette fenêtre très large, la largeur du cadre du stage (140 studs) plafonne la hauteur de cadre à 58,2 studs ; en
16:9 le plafond calculé est de 78,75 studs (distance 108,2).

## Mannequin de test (Studio seulement)

`Server.Debug.TestDummy` crée `Workspace.TestDummy`, un deuxième combattant sans entrées que la caméra cadre. Depuis
le combat (issue #17) il est simulé par le serveur avec la même machine à états que les joueurs : il encaisse les
coups, est éjecté, sort des limites et réapparaît (`docs/combat.md`). Il a le corps articulé d'un joueur (issue #103). Il apparaît sur le deuxième point du stage,
face au premier joueur.

- En jeu : `T` le téléporte sous la souris, `Y` le retire ou le remet, `U` fait défiler son pourcentage de dégâts.
- Par le MCP (DataModel **Server**) : attributs `PlanePosition` (Vector2, centre du corps : une commande de
  téléportation, pas sa position courante), `Enabled`, `DebugPercent` et `Participant` (faux : hors partie, il
  réapparaît sans fin). Réécrire la même valeur ne déclenche rien : écrire `nil` puis la valeur.
- Téléporté en l'air, il tombe : il n'est plus figé là où on le pose. Pour le cadrage de la caméra, le poser sur une
  plateforme, ou lire sa position sur `HumanoidRootPart`.
