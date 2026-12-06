# Mouvement

Contrôleur de déplacement sur mesure : architecture de la simulation, états, entrées, rig, valeurs mesurées et
pièges. Les valeurs vivent dans `src/shared` ; ce document dit où, et pourquoi elles sont ainsi.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.Characters` | Registre des personnages ; chacun est une table (`Characters.Types`) avec ses stats de mouvement |
| `Shared.MovementConfig` | Réglages communs : pas de simulation, tampon de saut, noms d'attributs, groupe de collision |
| `Shared.InputConfig` | Touches clavier et manette, seuils du stick |
| `Shared.Movement` | Simulation pure : `step(état, entrées, stats, stage)` rend le nouvel état, un tick à la fois |
| `Shared.FixedTimestep` | Horloge pure : temps des images vers nombre de ticks, et fraction de tick pour l'affichage |
| `Client.InputReader` | Clavier et manette vers les entrées abstraites de la simulation |
| `Client.MovementController` | Fait tourner la simulation du joueur local et pose son personnage |
| `Server.FighterSpawner` | Charge le rig commun, le retire à la physique de Roblox, donne le point d'apparition |

La simulation ne touche ni `workspace` ni raycast : elle lit la table du stage (`Shared.Stages`), la même que celle
dont le serveur tire les pièces. Elle tourne à **60 ticks par seconde**, quelle que soit la cadence des images.

Le client simule son propre personnage et pose le `CFrame` de son `HumanoidRootPart` ; il en est propriétaire
réseau, les autres joueurs le voient donc par la réplication. Le serveur ne vérifie rien pour l'instant : l'autorité
serveur fera l'objet d'une issue `scope:netcode`.

### Un tick (`Movement.step`)

1. **Appuis** : un nouvel appui sur saut ouvre un tampon de `JUMP_BUFFER_TICKS` ticks.
2. **Actions** : au sol, descendre de la plateforme traversable (bas), préparer un saut puis décoller, écouler
   l'atterrissage ; en l'air, saut en l'air, saut écourté, chute rapide.
3. **Vitesses** : horizontale (sol ou air), puis gravité ou chute rapide.
4. **Déplacement en x**, arrêté par les côtés des blocs pleins ; au sol, on vérifie ensuite que le bloc porte encore
   le corps.
5. **Déplacement en y** (en l'air seulement) : atterrissage en descente, dessous des blocs pleins en montée.
6. **État nommé**.

La position est celle des **pieds**. Le corps est une boîte (`bodyHalfWidth` de part et d'autre, `bodyHeight` vers le
haut) utilisée pour l'appui comme pour les murs.

### Affichage

`MovementController` tourne dans un `BindToRenderStep` de priorité `Input + 1`, donc avant la caméra : il lit les
entrées, simule les ticks dus, puis affiche la position **interpolée** entre les deux derniers ticks
(`Movement.interpolate`, fraction donnée par `FixedTimestep.alpha`). L'affichage a donc un tick de retard sur la
simulation (17 ms), ce qui le rend régulier à toute cadence d'images. Le demi-tour affiché dure
`MovementConfig.TURN_TIME` (le personnage pivote en passant face à la caméra) ; la simulation, elle, change de sens en
un tick.

## États

`Movement.States`, exposés par deux attributs du modèle du personnage, écrits par le client qui le simule :
`MoveState` (chaîne) et `Facing` (1 vers +X, -1 vers -X). `state.ticksInState` compte les ticks passés dans l'état.

| État | Quand |
|---|---|
| `Idle` | Au sol, sans direction, vitesse au plus égale à la marche |
| `Walk` / `Run` | Au sol, direction tenue (marche ou course selon l'entrée) |
| `Skid` | Au sol, plus vite que la marche et sans direction (freinage) ou à contresens de la direction (demi-tour) |
| `JumpSquat` | Préparation du saut, encore au sol (`jumpSquatTicks`) |
| `Jump` / `AirJump` | Montée d'un saut du sol / d'un saut en l'air |
| `Fall` / `FastFall` | Descente / descente en chute rapide |
| `Land` | `landingTicks` ticks après l'atterrissage, sans blocage : on peut bouger et sauter pendant |

Ces attributs ne sont **pas répliqués** (ils sont écrits côté client). Pour les animations, cela suffit : le client
joue les pistes de son personnage (`Client.AnimationController`, cf. `docs/animations.md`) et l'`Animator` les
réplique aux autres.

## Entrées

`Client.InputReader` rend à chaque tick `moveX` (-1 à 1), `run`, `jump`, `down`, plus `jumpPressed` et `downPressed`
(appuis survenus depuis le tick précédent). `attack`, `special` et `shield` sont lus mais sans effet.

- **Marche ou course : « appui franc ».** Au stick, l'inclinaison dose : sous `STICK_DEADZONE` rien, jusqu'à
  `STICK_RUN_THRESHOLD` une marche d'autant plus rapide que le stick est incliné, au-delà la course. Au clavier et à
  la croix, la direction fait courir et `Maj gauche` tenue fait marcher. Le double appui a été écarté : il ajoute un
  délai à chaque départ en course et se déclenche par erreur lors des petits ajustements.
- **Saut court ou haut : durée d'appui.** Touche tenue : saut haut. Appui bref : saut court, que la touche soit
  relâchée avant l'impulsion ou juste après (le saut reprend alors la vitesse qu'aurait un saut court à cette
  hauteur, donc le même sommet). Relâchée plus tard, il reste un petit élan (`jumpReleaseSpeed`), d'où les hauteurs
  intermédiaires.
- **Chute rapide :** un appui sur bas fait en l'air ; elle part dès que le personnage descend (tout de suite s'il
  descend déjà, au sommet si l'appui est fait pendant la montée et tenu). Elle dure jusqu'à l'atterrissage ou au saut
  en l'air.
- **Descendre d'une plateforme traversable :** un appui sur bas au sol. Bas tenu depuis une chute rapide ne fait pas
  redescendre : il faut un nouvel appui.
- **Saut en l'air :** un seul, rechargé à l'atterrissage ; avec une direction tenue, il relance dans cette direction
  à `airMaxSpeed`. Marcher hors d'un bord ne le consomme pas.
- **Tampon de saut :** un appui fait jusqu'à `JUMP_BUFFER_TICKS` ticks avant d'atterrir part à l'atterrissage (utile
  quand le saut en l'air est déjà pris).
- **Orientation :** le personnage se tourne vers la direction tenue, au sol comme en l'air (`AIR_TURN`).

## Rig

Tous les joueurs reçoivent le même rig, pas leur avatar : `FighterSpawner` appelle
`Player:LoadCharacterWithHumanoidDescriptionAsync` avec une `HumanoidDescription` vide, ce qui donne le R15 en blocs
de Roblox, sans vêtement ni accessoire, aux échelles fixées (`BodyTypeScale` et `ProportionScale` à 0). Seule la
couleur change, par point d'apparition (`GameConfig.PLAYER_COLORS`).

Relevé en jeu : 16 pièces, torse de 2 × 1,6 × 1 studs, 5,2 studs de haut, `HipHeight` de 2 (le centre du
`HumanoidRootPart` est à 3 studs au-dessus des pieds). Les articulations sont des `AnimationConstraint` (15), pas des
`Motor6D` ; l'`Animator` les anime comme des `Motor6D`. Le script `Animate` de Roblox est remplacé par un script vide :
les animations sont jouées par `Client.AnimationController` à partir des états ci-dessus (`docs/animations.md`).

Cette voie a été préférée à un rig construit par code ou à `CreateHumanoidModelFromDescription` : le personnage reste
dans le circuit normal de Roblox (propriété réseau donnée au joueur, `Animator` répliqué, réapparition), et le R15
standard accepte tel quel les animations par défaut de Roblox. Limite : le type de rig vient des réglages
d'avatar de l'expérience ; `FighterSpawner` avertit dans la console si le rig chargé n'est pas un R15.

Après le chargement, le serveur :

- coupe la machine à états du `Humanoid` (`EvaluateStateMachine = false`) : il n'applique plus aucune force ;
- met toutes les pièces dans le groupe de collision `Fighters`, qui ne touche ni le décor ni lui-même : le moteur
  physique ne fait buter le personnage sur rien, les collisions sont celles de la simulation ;
- annule la gravité du moteur par une force égale au poids du personnage (`VectorForce` « AntiGravity ») ;
- pose le personnage, écrit les attributs `RootHeight` (hauteur du centre du `HumanoidRootPart` au-dessus des pieds)
  et `SpawnPoint` (x et y des pieds, sens du regard), puis le tag `Fighter`.

Le client ne simule que son personnage **tagué `Fighter`**, à partir de ces deux attributs : ni de la position lue
sur le modèle, qui peut arriver après le tag, ni du `Humanoid` (voir les pièges). Sorti des limites, le personnage
perd son tag : le client le lâche jusqu'à la réapparition.

## Valeurs du premier personnage (`Characters.Novice`)

Réglées pour ce jeu et le stage de test : le saut haut seul atteint la plateforme basse (12 studs), saut haut puis
saut en l'air atteignent la plus haute (22 studs).

| Stat | Valeur |
|---|---|
| Marche / course | 10 / 24 studs/s |
| Accélération, freinage, freinage en demi-tour (sol) | 208 / 176 / 320 studs/s² |
| Air : vitesse max, accélération, freinage | 19 studs/s, 88 / 24 studs/s² |
| Gravité, chute max, chute rapide | 120 studs/s², 45 / 70 studs/s |
| Vitesse de saut haut / court / en l'air | 57,8 / 37,4 / 53,5 studs/s |
| Élan gardé quand le saut haut est relâché tard | 16 studs/s |
| Préparation du saut, atterrissage | 3 / 4 ticks |
| Boîte du corps | 1 stud de large, 5,2 de haut (taille du rig mesurée en jeu) |

### Réglage du 2026-12-06 (retour de l'utilisateur)

Premier jet jugé trop sec : on redescendait très vite après un saut, la chute rapide était trop violente et la
course un peu trop rapide. Le réglage garde les **hauteurs** et les **temps de mise en vitesse**, et change le reste.

| Grandeur | Premier jet | Retenu |
|---|---|---|
| Course / marche | 30 / 13 studs/s | 24 / 10 |
| Gravité | 180 studs/s² | 120 |
| Saut haut | 13,42 studs, 0,77 s en l'air | 13,44 studs, 0,95 s |
| Saut court | 5,50 studs, 0,48 s en l'air | 5,52 studs, 0,60 s |
| Saut en l'air | +11,48 studs | +11,44 |
| Chute max / chute rapide | 62 / 100 studs/s | 45 / 70 |
| Vitesse max en l'air | 24 studs/s | 19 |
| Portée du saut haut en course | 18,9 studs | 18,5 |

Règles pour un prochain réglage :

- **Changer la gravité sans changer une hauteur :** la vitesse de saut `v` donnant une hauteur `h` vérifie
  `v² / (2 g) − v / 120 = h` (le second terme vient de l'intégration tick par tick). Recalculer les trois vitesses
  de saut, et `jumpReleaseSpeed` (élan d'environ 1 stud : `√(2 g)`).
- **Changer une vitesse max sans changer la nervosité :** multiplier les accélérations par le même facteur.
- La vitesse max en l'air suit la course (rapport 0,8) : avec un saut plus long, la portée du saut reste la même.

### Mesures de la simulation

`lune run tools/measure-movement.luau` rejoue la simulation et imprime ces valeurs ; à relancer après chaque réglage.

| Mesure | Valeur |
|---|---|
| Marche | 10,0 studs/s, atteinte en 0,05 s |
| Course | 24,0 studs/s, atteinte en 0,12 s |
| Arrêt depuis la course | 0,15 s, 1,4 stud de glisse |
| Demi-tour en course | 0,20 s pour repartir à pleine vitesse, 0,7 stud de glisse |
| Délai de saut | 3 ticks (50 ms) |
| Saut court | 5,52 studs, sommet en 0,30 s, 0,60 s en l'air |
| Saut haut | 13,44 studs, sommet en 0,47 s, 0,95 s en l'air |
| Hauteur selon la durée d'appui | 17 à 133 ms : 5,5 à 5,7 studs ; 167 ms : 6,7 ; 200 ms : 8,1 ; 267 ms : 10,4 ; 333 ms : 12,2 ; 433 ms et plus : 13,4 |
| Saut haut en course | 18,5 studs de portée |
| Saut en l'air | +11,44 studs ; saut haut + saut en l'air au sommet : 24,87 studs |
| Chute depuis le sommet du saut haut | 0,48 s ; en chute rapide 0,20 s |
| Contrôle aérien | 19 studs/s atteints en 0,22 s depuis l'arrêt |
| Descente d'une plateforme | de 12 studs : 0,45 s ; de 22 studs : 0,68 s |

### Mesures en jeu

Playtest Studio du 2026-12-06 (clavier simulé par le MCP, sonde `MovementProbe`, fenêtre 1289 × 536), sur la
position réellement affichée :

| Mesure | En jeu | Simulation |
|---|---|---|
| Course / marche (`Maj gauche`) | 24,0 / 10,0 studs/s | 24,0 / 10,0 |
| Saut haut (touche tenue) | 13,44 studs, 0,95 s en l'air | 13,44 studs, 0,95 s |
| Saut court (appui bref d'environ 100 ms) | 5,63 studs, 0,55 s en l'air | 5,5 à 5,7 studs |
| Saut haut + saut en l'air au sommet | 24,88 studs, 1,67 s en l'air | 24,87 studs |
| Saut haut vers la plateforme basse | posé à y = 12,000 en 0,62 s | posé à y = 12 |
| Sol vers la plateforme haute (double saut) | posé à y = 22,000 | posé à y = 22 |
| Descente de la plateforme basse (bas) | 0,43 s jusqu'au sol | 0,45 s |
| Chute rapide au sommet du saut haut | −70,0 studs/s, 0,70 s en l'air au total | −70 |
| Vitesse de chute maximale | −45,0 studs/s | −45 |
| Écart au plan de combat | 0,0000 stud (client et serveur) | sans objet |
| Position vue du serveur au repos | y constant, vitesse nulle, une seule force « AntiGravity » | sans objet |
| Réapparition (mesurée avant le réglage) | y = 3,000 et état `Idle` dès la première image du nouveau personnage | sans objet |

Mesures du premier jet (avant le réglage), au même protocole : course 30,0 et marche 13,0 studs/s, saut haut 13,41
studs en 0,77 s, saut court 5,68 studs en 0,43 s, chute −62,0 et chute rapide −100,0 studs/s.

Non vérifié en jeu : la manette. Le MCP envoie des touches de manette, mais sans manette branchée le moteur n'en
déclare aucune (`GetGamepadConnected` faux) ; seul l'appui sur `ButtonA` a été reçu (saut court de 5,49 studs).

## Pièges

- **Même boîte pour l'appui et pour les murs.** Si l'appui se jugeait sur un point (le centre) et les murs sur une
  boîte, marcher hors du sol ferait tomber un corps encore à cheval sur le bloc : le mur le repousserait d'une
  demi-largeur d'un coup. Avec la même demi-largeur, le corps quitte le sol exactement quand il ne le recouvre plus.
  Le test « tombe du bord du sol sans être repoussé » le vérifie image par image.
- **Les murs sont des tests balayés.** Un corps n'est arrêté que s'il était dehors avant le tick et dedans après ; il
  n'est jamais « sorti » d'un bloc par une correction de position. Les comparaisons de contact tolèrent un arrondi
  (`EPSILON`) : sans elle, un corps posé contre un mur à `gauche - demi-largeur` peut se retrouver un arrondi
  au-delà et traverser au tick suivant.
- **Au sol, `y` vaut exactement le dessus du bloc.** C'est ce qui évite qu'un corps qui marche soit pris pour un corps
  en face du côté du bloc. Ne jamais écrire un `y` approché à l'atterrissage.
- **Descente d'une plateforme :** la plateforme quittée est ignorée (`dropPlatform`) tant que les pieds ne sont pas
  passés dessous, sinon le tick suivant reposerait le corps dessus.
- **Bas à double usage :** descendre d'une plateforme et chute rapide partagent la touche. La chute rapide exige un
  appui fait en l'air (`fastFallArmed`), sinon le bas tenu pour descendre enchaînerait sur une chute rapide.
- **Touches tenues à l'apparition :** l'état initial tient saut et bas pour déjà enfoncés, sinon réapparaître en
  tenant saut ferait sauter aussitôt.
- **Deux touches de saut :** tenir l'une et appuyer sur l'autre ne change pas l'état « tenu ». `InputReader` retient
  donc les appuis (`jumpPressed`) au lieu de les déduire du seul état des touches ; il les garde aussi quand une image
  ne simule aucun tick (écran à plus de 60 images par seconde).
- **Quand les entrées donnent `jumpPressed` ou `downPressed`, la simulation les croit sur parole**, même à faux : un
  appui pris par l'interface (menu ouvert) laisse la touche « tenue » sans être un appui. La déduction depuis l'état
  des touches ne sert que si ces champs sont absents (tests).
- **Appuis retenus sans personnage en jeu :** ils sont oubliés (`InputReader.clear`) tant qu'aucun personnage n'est
  simulé, sinon un appui fait pendant la réapparition fait sauter le personnage dès qu'il apparaît.
- **Saut préparé au bord :** un corps qui quitte son bloc pendant la préparation du saut décolle aussitôt. Avant ce
  correctif, l'appui était perdu sur le dernier stud et demi avant le bord en pleine course : ni saut, ni saut en
  l'air (test « saute du bord »).
- **Relance du saut en l'air :** elle suit l'inclinaison du stick comme le contrôle aérien, sinon un stick à peine
  incliné projetait le personnage à pleine vitesse.
- **Ne pas ancrer le personnage côté client :** une pièce ancrée n'envoie plus sa position, les autres joueurs le
  verraient figé. Le personnage reste libre ; le moteur physique le déplace un peu entre deux images (vitesse donnée
  pour la réplication), et `MovementController` repose la position à chaque image avant le rendu.
- **La gravité du moteur doit être annulée.** Sans la force « AntiGravity », le personnage tombe entre deux images :
  invisible pour le joueur local (sa position est reposée avant le rendu), mais le serveur et les autres joueurs le
  voyaient 0,12 à 0,27 stud sous le sol, avec une vitesse verticale de −6,5 studs/s au repos (mesuré en playtest).
  Avec la force, le serveur lit y = 3,0000 constant.
- **Un seul chargement de personnage à la fois par joueur.** Au démarrage du serveur, un joueur peut être servi à la
  fois par `PlayerAdded` et par la boucle sur les joueurs déjà présents (course intermittente : observée
  dans certaines parties de playtest seulement). Les deux chargements simultanés préparaient deux fois le même personnage : deux forces
  « AntiGravity », donc une poussée vers le haut égale à la gravité entre deux images (+3,27 studs/s par image
  physique, 0,46 stud d'oscillation vue du serveur quand le client tourne à 15 images par seconde). Garde-fous :
  `FighterSpawner.spawn` ignore un appel pendant un chargement en cours, et `cancelGravity` ne pose jamais une
  seconde force. Toute préparation du rig ajoutée plus tard doit supporter d'être appelée deux fois.
- **Saut court : ne pas l'attacher à la seule durée de la préparation.** Première version : saut court seulement si
  la touche était relâchée avant l'impulsion (50 ms). Un appui au clavier dure 60 à 120 ms : en jeu, l'appui bref
  donnait 8,7 studs au lieu de 5,5. D'où la reprise de la trajectoire du saut court au relâchement.
- **Ne rien lire sur le `Humanoid` pour démarrer la simulation.** Il peut arriver chez le client 2 à 3 images après le
  tag `Fighter` : en attendant, le personnage n'était pas piloté et s'enfonçait de 0,27 stud avant d'être replacé
  (trace image par image à la réapparition). La hauteur du rig passe donc par l'attribut `RootHeight` ; mesuré
  après correctif : y = 3,000 dès la première image.
- **Pointes de vitesse de la sonde quand un personnage sort des limites :** au moment où le contrôleur le lâche, le
  moteur physique reprend l'ancien personnage avec un tick d'écart (−113 ou +146 studs/s lus sur une image). C'est
  hors écran et sans effet sur le jeu.
- **La sonde lit l'état avec un tick d'avance sur la position affichée** (l'attribut suit la simulation, la position
  est interpolée) : ne pas en déduire une position d'atterrissage, seulement sommets, durées et vitesses.
- **Régularité de l'affichage :** afficher l'état du dernier tick sans interpolation fait saccader dès que la cadence
  des images n'est pas exactement 60 (certaines images simulent 0 ou 2 ticks). Le test « continuité de l'affichage »
  de `FixedTimestep.spec` mesure la vitesse affichée image par image.
- **Image très longue :** au-delà de `MAX_TICKS_PER_FRAME` ticks dus, le retard est abandonné (le jeu ralentit) plutôt
  que rattrapé en un bond.

## Vérifier en jeu

Sonde (Studio seulement) : mettre l'attribut `MovementProbe` de `Workspace` à vrai (DataModel **Server**, il est
répliqué). `Client.Debug.MovementProbe` écrit alors dans la console, à partir de la position réellement affichée :
à chaque atterrissage, la durée en l'air et la hauteur du sommet ; chaque seconde, les vitesses extrêmes et l'écart
au plan de combat.
