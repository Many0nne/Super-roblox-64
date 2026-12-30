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
| `Client.MovementController` | Fait tourner la simulation du joueur local (`Shared.Combat.Fighter`, qui enveloppe `Shared.Movement`) et pose son personnage |
| `Server.FighterSpawner` | Charge le rig commun, le retire à la physique de Roblox, donne le point d'apparition |
| `Shared.InertiaMeter` | Relevé pur de l'inertie : changements de vitesse et passages en l'air, tick par tick (sonde) |
| `Shared.MovementPresets` | Préréglages de stats à comparer en jeu (debug), appliqués par `Client.Debug.PresetSwitcher` |

La simulation ne touche ni `workspace` ni raycast : elle lit la table du stage (`Shared.Stages`), la même que celle
dont le serveur tire les pièces. Elle tourne à **60 ticks par seconde**, quelle que soit la cadence des images.

Depuis le combat (issue #17), le contrôleur ne lance plus `Movement.step` directement mais `Fighter.step`, qui
l'appelle : coups, arrêt sur image, étourdissement et vol d'éjection sont une couche au-dessus (`docs/combat.md`).
Sans attaque ni coup reçu, le déplacement est identique, tick pour tick (test « se déplace exactement comme la
simulation du mouvement »). `Movement.launch` est le seul ajout à la simulation : il donne une vitesse à un
combattant éjecté.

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
`MovementConfig.TURN_TIME` (le personnage pivote en passant face à la caméra) ; dans la simulation, le sens du regard
change en un tick, alors que la vitesse, elle, ne s'inverse jamais d'un coup (voir « Inertie »).

## États

`Movement.States`, exposés par deux attributs du modèle du personnage, écrits par le client qui le simule :
`MoveState` (chaîne) et `Facing` (1 vers +X, -1 vers -X). `state.ticksInState` compte les ticks passés dans l'état.
`MoveState` porte aussi les états de combat (`Attack`, `AirAttack`, `AttackLand`, `Tumble`, `Stunned`,
cf. `docs/combat.md`) et ceux du rebord (`LedgeHang`, `LedgeClimb`, `LedgeRoll`, `LedgeJump`).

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
réplique aux autres. La poussière des déplacements, elle, est annoncée au serveur, qui la relaie
(`docs/effects.md`).

## Entrées

`Client.InputReader` rend à chaque tick `moveX` (-1 à 1), `run`, `jump`, `down`, plus `jumpPressed` et `downPressed`
(appuis survenus depuis le tick précédent). Pour le combat il rend aussi `up` (haut tenu), `attack` et
`attackPressed`, et `shield` (bouclier tenu) (`docs/combat.md`) ; `special` et `specialPressed` (touche spéciale, issue #29).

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
- **Départ de course :** demander la course depuis l'arrêt ou la marche donne `dashSpeed` dès le premier tick, tenue
  `dashHoldTicks`, freinée de `dashDeceleration`, puis la course prend le relais au tick `dashTicks`. Relâcher, inverser la
  direction ou préparer un saut l'interrompt. `dashSpeed` à 0 : la course accélère de `groundAcceleration`.
  Relâché avant le tick `dashTicks`, il freine de `dashReleaseDeceleration` (section « Appui bref »).
- **Saut en l'air :** un seul, rechargé à l'atterrissage. Marcher hors d'un bord ne le consomme pas.
- **Élan des sauts :** avec `jumpDriftSpeed` (cas de `Novice`), la vitesse horizontale est remplacée au décollage par
  cette valeur dans la direction tenue, dosée par le stick (0 sans direction), et par `airJumpRelaunchSpeed` au saut en
  l'air. À 0, les sauts gardent l'élan et le saut en l'air annule seulement l'élan contraire.
- **Tampon de saut :** un appui fait jusqu'à `JUMP_BUFFER_TICKS` ticks avant d'atterrir part à l'atterrissage (utile
  quand le saut en l'air est déjà pris).
- **Orientation :** le personnage se tourne vers la direction tenue **au sol seulement** ; en l'air il garde son regard
  (section « Regard et saut arrière »).
- **Accroche au rebord (issue #22) :** automatique en tombant près du bord d'un bloc plein, bas non tenu. Accroché :
  direction du stage (ou stick vers le haut) remonte, saut saute, bas ou direction opposée lâche, attaque donne
  l'attaque de remontée, bouclier la roulade de remontée. Tout est dans `Shared.Combat.Fighter` et
  `Shared.Combat.Ledge` : `Movement.step` n'est pas appelé tant que le corps pend ou suit le trajet de la remontée,
  et le déplacement libre est inchangé (détail et valeurs : `docs/combat.md`, « Accroche au rebord »).

### Regard et saut arrière

Décision du 2026-12-29 (issue #70), pour tous les personnages, **à confirmer en jeu par l'utilisateur** : un combattant
garde son regard en l'air et ne se retourne qu'au sol. Avant, il se tournait vers la direction tenue même en l'air : un saut
arrière était impossible, et le coup aérien arrière tenait à une fenêtre de 8 ticks.

- **Saut arrière au sol :** au clavier, tenir l'arrière retourne le personnage dès le premier tick. Un demi-tour fait depuis
  au plus `BACK_JUMP_TURN_TICKS` (4 ticks, 67 ms) est donc annulé quand la préparation du saut commence, et le regard ne
  change plus jusqu'au décollage. « Arrière puis saut » et « saut puis arrière » (pendant les 3 ticks de préparation)
  donnent tous deux un saut arrière, au clavier, à la croix et au stick.
- **Ce qui donne un saut avant :** un demi-tour plus ancien que la fenêtre ; un demi-tour **contre l'élan d'une course**
  (plus vite que la marche), même tout récent : il est voulu. Revenir au regard de départ dans la fenêtre n'annule rien.
- **Atterrissage :** direction tenue dans le dos, il se tourne au premier tick au sol. Un saut pressé juste avant
  (`JUMP_BUFFER_TICKS`) ou juste après (la fenêtre) repart en arrière : on enchaîne des sauts arrière sans se retourner.
- **Saut en l'air :** direction dans le dos, il part en arrière, regard gardé.
- **Coups aériens :** devant la Fauchée, dans le dos la Ruade, quelle que soit la durée d'appui (`docs/combat.md`).
- **Gardent le regard :** esquive aérienne, chute impuissante, étourdissement et reprise de contrôle après un coup,
  récupération à l'atterrissage, descente d'une plateforme.
- **Changent encore le regard, parce que ce sont des actions :** un spécial neutre ou haut lancé avec une direction de côté
  (au sol comme en l'air), un coup au sol vers la direction tenue, la fin d'une roulade, l'accroche au rebord (tourné vers le
  stage), être saisi (tourné vers son teneur).
- **Mesuré en jeu** (clavier simulé, 2026-12-29) : arrière 20 ms avant ou après saut, saut arrière dans les deux cas, regard
  constant jusqu'au sol, double saut arrière et Ruade compris ; course puis demi-tour et saut : saut avant. Manette : testée
  dans la simulation seulement.
- **Limite visible :** quand arrière est pressé avant saut, le demi-tour s'affiche pendant ces 1 à 4 images, puis s'annule.
  Le cacher demanderait de retarder tous les demi-tours.

## Rig

Tous les joueurs reçoivent le même rig, pas leur avatar : `FighterSpawner` appelle
`Player:LoadCharacterWithHumanoidDescriptionAsync` avec une `HumanoidDescription` construite à partir de l'apparence du
personnage (`appearance` de `Characters.<id>`, type `Appearance`) : le R15 en blocs de Roblox aux échelles fixées
(`BodyTypeScale` et `ProportionScale` à 0), avec l'accessoire de cheveux, le pantalon et les couleurs de l'apparence.
Après le chargement, `dressRig` peint à la couleur du point d'apparition (`GameConfig.PLAYER_COLORS`) les pièces de
`playerColorParts`, et pose la tête classique si l'apparence a un visage classique. Ajouter un personnage ne demande
pas de toucher à `FighterSpawner`.

Apparence de `Novice` (« bacon hair » classique) : Pal Hair (« Cheveux de pote », 63690008), jean noir (382537569),
peau RVB 234, 184, 146, jambes et bas du torse 60, 62, 70, visage Smile (visage 144075659, image 144080495). Seul le
t-shirt change d'un joueur à l'autre : torse et bras (manches longues), mains nues.

- **Visage classique :** la tête par défaut du R15 est une tête dynamique (`MeshPart` avec `FaceControls`) ; elle
  ignore `HumanoidDescription.Face`, et un décalque posé dessus se déforme. La tête du rig devient donc invisible et
  une pièce `ClassicHead` (maillage `Head` de Roblox, 2 × 1 × 1 à l'échelle 1,2, décalque du visage) y est soudée,
  sans masse ni collision. La tête du rig garde l'articulation `Neck` et l'attache des cheveux.
- **Manches longues :** sur le R15 en blocs, un avant-bras couleur peau disparaît dans le haut du bras dès que le
  coude plie (blocs d'un stud d'épaisseur) ; une manche courte se lirait comme un bras d'une seule couleur, une fois
  plié, et de deux une fois tendu.
- Les pièces ajoutées (cheveux, tête classique) passent dans le groupe de collision `Fighters` et n'ajoutent pas de
  masse : la force qui annule la gravité reste juste.

Relevé en jeu (inchangé avec le skin, 2026-12-07) : torse de 2 × 1,6 × 1 studs, 5,2 studs de haut sans les cheveux,
`HipHeight` de 2 (le centre du
`HumanoidRootPart` est à 3 studs au-dessus des pieds). Les articulations sont des `AnimationConstraint` (15), pas des
`Motor6D` ; l'`Animator` les anime comme des `Motor6D`. Le script `Animate` de Roblox est remplacé par un script vide :
les animations sont jouées par `Client.AnimationController` à partir des états ci-dessus (`docs/animations.md`).

Cette voie a été préférée à un rig construit par code ou à `CreateHumanoidModelFromDescription` : le personnage reste
dans le circuit normal de Roblox (propriété réseau donnée au joueur, `Animator` répliqué, réapparition), et le R15
standard accepte tel quel les animations par défaut de Roblox et les pistes fabriquées par
`tools/build-animations.luau`. Limite : le type de rig vient des réglages d'avatar de l'expérience ; `FighterSpawner`
avertit dans la console si le rig chargé n'est pas un R15.

Le personnage joué se lit par `Shared.CharacterRegistry.of(modèle)` (attribut `CharacterId` écrit par le serveur), jamais par
`GameConfig.DEFAULT_CHARACTER`, qui n'est que le choix de départ.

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

Le saut haut seul atteint la plateforme basse (12 studs), saut haut puis saut en l'air atteignent la plus haute (22
studs).

| Stat | Valeur |
|---|---|
| Marche / course | 18,77 / 34,41 studs/s |
| Départ de course | 42,23 studs/s pendant 6 ticks, freiné de 131,4 studs/s², course au 14e tick |
| Accélération, freinage, freinage en demi-tour (sol) | 1126 / 88 / 281,5 studs/s² |
| Freinage au sol pendant un coup, un bouclier, une récupération | 281,5 studs/s² |
| Air : vitesse max, accélération, freinage | 23,46 studs/s, 93,8 / 9,38 studs/s² |
| Vitesse horizontale d'un saut, au sol / en l'air, direction tenue à fond | 21,9 / 21,9 studs/s |
| Gravité, chute max, chute rapide | 112,6 studs/s², 34,41 / 54,74 studs/s |
| Vitesse de saut haut / court / en l'air | 64,12 / 44,96 / 57,7 studs/s |
| Élan gardé quand le saut haut est relâché tard | 15 studs/s |
| Préparation du saut, atterrissage | 3 / 4 ticks |
| Boîte du corps | 1 stud de large, 5,2 de haut (taille du rig mesurée en jeu) |

**Poussée (issue #112) :** `pushX`, `pushY` de l'état s'ajoutent à la vitesse le temps du déplacement, avant les collisions, et s'usent à
part. Nulles hors d'une éjection au réglage B de `docs/combat.md` (« Éjection de la référence ») ; vitesse réelle :
`Movement.velocity`.

### Réglage du 2026-12-29 (proportions d'une référence, en vigueur)

Demande de l'utilisateur : partir des réglages de Super Smash Bros. (Nintendo 64), jugés en jeu sur un modèle animé de
référence, puis validés (« là c'est parfait »). Valeurs du personnage moyen de ce jeu, relevées dans un projet public de
décompilation et sur SmashWiki par un agent de recherche ; aucun code n'en vient.

**Conversion :** le personnage de référence mesure **399 unités debout** (relevé sur son modèle), le nôtre 5,2 studs.
Une longueur se multiplie donc par 0,01303, une vitesse en unités par image par 0,782, une accélération en unités par
image² par 46,92.

| Grandeur | Référence (unités, images à 60/s) | Ici |
|---|---|---|
| Marche / course | 24 / 44 | 18,8 / 34,4 studs/s |
| Départ de course | 54, tenu 6 images, freiné de 2,8, course à la 14e | 42,2 studs/s |
| Freinage : course lâchée / action et demi-tour | 1,875 / 6 | 88 / 281,5 studs/s² |
| Air : vitesse, accélération, freinage | 30 / 2 / 0,2 | 23,5 studs/s ; 93,8 et 9,4 studs/s² |
| Vitesse horizontale d'un saut | 28 | 21,9 studs/s |
| Gravité, chute, chute rapide | 2,4 / 44 / 70 | 112,6 studs/s² ; 34,4 et 54,7 studs/s |
| Saut haut / court / en l'air | 1360 / 660 / 1098 | 17,7 / 8,6 / 14,2 studs |

- **Approché :** la durée exacte du demi-tour en course n'a pas été trouvée ; le nôtre (0,15 s) est plus vif. La hauteur
  du saut dépend toujours de la durée d'appui.
- **Erreur à ne pas refaire :** la première conversion prenait 320 unités (la boîte de collision de la référence) au lieu
  de sa hauteur visible : tout était 25 % trop rapide et trop haut, et l'utilisateur l'a senti sur la course (43 studs/s).
  Toujours convertir par la **hauteur visible**.
- **Juger une vitesse avec des jambes au bon rythme :** une cadence calée sur la vitesse au sol fait paraître la course
  folle (`docs/animations.md`, « Référence d'animation »).
- **Combat :** l'éjection garde sa gravité de vol (90 studs/s², `TUMBLE_GRAVITY_SCALE`). Sortie sans charge, mesurée :
  smash bas à 92 % au lieu de 96, smash avant à 3 points près.
- **Retour vers le stage plus facile :** 34,2 studs au saut seul à hauteur du sol, contre 22,7. À revoir avec la taille du
  stage (issue #10).

### Appui bref sur une direction (issue #80, 2026-12-29)

Au clavier une direction demande la course : un simple appui lance donc le départ à 42,2 studs/s, et la glisse à
88 studs/s² emmenait à 13 studs. `dashReleaseDeceleration` est un freinage propre au départ relâché avant sa fin ; 0 ou
absent, c'est celui de la course lâchée.

- **Retenu jusqu'à l'arrêt** (`state.releaseBraking`), oublié à une nouvelle direction, un saut, une éjection ou tout
  déplacement imposé. Exception : marcher dans le même sens tant que l'élan dépasse la marche ne l'oublie pas, sinon un
  stick qui revient au centre en passant par la zone de marche retrouvait la longue glisse (non vérifié à la manette). La course tenue, son arrêt, le demi-tour, les sauts, les coups et le bouclier sont inchangés.
- **Fondu vers la course lâchée :** plein freinage tant que la vitesse de départ est tenue (6 ticks), puis la glisse
  s'allonge à parts égales jusqu'au 14e (l'inverse du freinage est interpolé). Sans fondu, un appui de 13 ticks allait à
  9,5 studs (B) ou 8,7 (C) contre 15,2 à 14 ticks.
- **Marche restante, 13 contre 14 ticks :** 3,5 studs en B, 3,6 en C. Elle vient de la reprise de la vitesse de course au
  14e tick, et existait déjà (3,1 studs en A).
- **Piège :** les stats dérivées de `Fighter` qui imposent leur freinage (roulade, action, segment de coup, esquive)
  mettent `dashReleaseDeceleration` à 0, sinon une glisse en cours l'emporterait sur le leur.

**Choisi en jeu par l'utilisateur le 2026-12-29 : B, 281,5 studs/s²**, parmi A (88, l'ancien), B et C (1126) ;
les préréglages ont été retirés, la valeur est dans les stats du personnage (le Chud partage la table). Distances
depuis l'arrêt jusqu'à l'arrêt, simulation, identiques dans les deux sens.

| Appui | A : 88 (avant) | **B : 281,5 (retenu)** | C : 1126 (écarté) |
|---|---|---|---|
| 50 ms (3 ticks) | 11,9 studs, 0,53 s | 4,9 studs, 0,22 s | 2,6 studs, 0,10 s |
| 83 ms (5) | 13,3, 0,57 s | 6,3, 0,25 s | 4,0, 0,13 s |
| 116 ms (7) | 13,7, 0,58 s | 8,2, 0,30 s | 6,3, 0,22 s |
| 166 ms (10) | 12,8, 0,55 s | 10,6, 0,42 s | 9,8, 0,38 s |
| 233 ms (14, course) | 15,2, 0,63 s | 15,2, 0,63 s | 15,2, 0,63 s |
| 500 ms (30) | 24,3, 0,90 s | 24,3, 0,90 s | 24,3, 0,90 s |

**En jeu** (playtest Studio du 2026-12-29, clavier simulé, position affichée) : 4,22 à 9,16 studs pour des appuis de
62 à 132 ms, chaque valeur égale à celle de la simulation pour 2 à 8 ticks ; redressé au plus 0,04 s après l'arrêt
pour ces appuis. Course tenue, arrêt en course (`SkidRecover` entier) et demi-tour (`TurnRun`) comme avant.

**Pose à l'arrêt :** après un petit pas, le personnage se redresse sans tenir la pose de freinage (`docs/animations.md`,
« Petit pas »).

**Comparaison avec la référence.** Un appui de 5 images, aux valeurs relevées (départ à 54 unités tenu 6 images,
freinage de course lâchée 1,875, 399 unités de haut), **si le relâchement freine aussitôt comme une course lâchée** :
270 unités parcourues puis 751 de glisse, soit 1021 unités, **2,6 hauteurs** (13,3 studs, le réglage A). B donne 1,2
hauteur, C 0,8. Ce que devient le départ quand le stick est relâché n'est **pas connu** : l'hypothèse ci-dessus n'est
pas une mesure de la référence.

Les sections suivantes décrivent les réglages **antérieurs** : elles expliquent les choix d'alors et le mode « inertie »
du moteur, mais leurs valeurs ne sont plus celles de `Novice`.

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

### Inertie (issue #9, 2026-12-06)

Demande de l'utilisateur : des mouvements plus posés, avec une vraie inertie au sol et en l'air. Les vitesses, les
hauteurs de saut et les vitesses de chute, déjà validées, n'ont pas bougé. Chaque comportement a été réglé seul, dans
l'ordre du tableau : l'utilisateur a comparé en jeu trois préréglages A / B / C (A : le réglage en place) et choisi par
lettre, puis le choix a été figé avant le suivant.

| Comportement | Avant | Retenu | Variantes écartées |
|---|---|---|---|
| Mise en vitesse (0 à 24 studs/s) | 0,12 s | **0,20 s** (accélération 120) | A : 0,12 s (208) ; C : 0,28 s (85) |
| Arrêt après relâchement | 0,15 s, 1,4 stud de glisse | **0,20 s, 2,2 studs** (freinage 120) | A : 0,15 s (176) ; C : 0,27 s, 3,0 studs (90) |
| Demi-tour en course | élan perdu en 0,08 s, 0,7 stud de glisse, −24 en 0,20 s | **élan perdu en 0,13 s, 1,4 stud, −24 en 0,33 s** (freinage 180) | A : freinage 320, −24 en 0,27 s ; C : comme B avec 4 ticks (0,07 s) d'arrêt avant de repartir, −24 en 0,38 s |
| Élan d'un saut en course, direction relâchée à l'appui | 63 % au décollage, 0 % à l'atterrissage | **100 % au décollage, 60 % à l'atterrissage** (préparation sans freinage, frottement de l'air 10) | A : préparation qui freine, frottement 24 ; C : frottement 5, 80 % à l'atterrissage |
| Élan d'un saut en course, direction tenue | 100 % au décollage, 79 % à l'atterrissage | inchangé (la vitesse revient à `airMaxSpeed` en 0,50 s au lieu de 0,22 s) | sans objet |
| Portée du saut haut en course | 18,5 studs | **19,2 studs** | C de l'élan : 20,4 studs |
| Contrôle en l'air (accélération) | 88 studs/s², 42 % de celle du sol | **48 studs/s², 40 %** | A : 88 (73 % du nouveau sol) ; C : 30 (25 %) |
| De l'arrêt à 19 studs/s en l'air | 0,22 s | **0,40 s** | A : 0,22 s ; C : 0,63 s |
| Changement de sens complet en l'air (+19 à −19) | 0,43 s | **0,80 s** | A : 0,43 s ; C : 1,27 s |
| Saut haut sur place, direction tenue dès le décollage | 16,2 studs parcourus | **14,4 studs** | C : 12,2 studs |
| Saut en l'air à contresens, depuis +19 studs/s | −19 d'un coup | **0 : l'élan contraire est annulé**, puis −19 en 0,40 s | A : −19 d'un coup ; B : −9,5 d'un coup |

Colonne « Avant » : réglage de la PR #6, mesuré dans la simulation et en jeu avant tout changement. Les variantes
écartées l'ont été par l'utilisateur après essai en jeu, par lettre et sans commentaire ; ce qu'on peut en retenir :

- **Sol (C écarté) :** à 0,28 s et 3 studs de glisse, on s'arrête moins facilement où l'on veut. B est le bas de la
  fourchette visée (0,20 à 0,30 s).
- **Demi-tour avec temps d'arrêt (C écarté) :** la pause immobile avant de repartir n'a pas été retenue ; le code qui
  la portait a été retiré plutôt que laissé à zéro. Si un personnage lourd en veut une, le principe essayé : une
  stat de pause en ticks et un compteur dans l'état ; au tick où le freinage du demi-tour annule la vitesse, elle
  reste nulle pendant la pause (état `Skid`), puis la course repart. La pause n'est due que si le demi-tour est
  lancé plus vite que la marche (les petits ajustements restent vifs), et elle est oubliée si la direction est
  relâchée ou si le personnage quitte le sol.
- **Frottement de l'air très faible (C écarté) :** à 5 studs/s², tenir ou relâcher la direction en l'air ne change
  presque plus rien (80 % de l'élan dans les deux cas) : relâcher n'est plus un moyen de ralentir.
- **Contrôle en l'air à 25 % (C écarté) :** un changement de sens complet (1,27 s) ne tient plus dans un saut haut
  (0,95 s).
- **Relance du saut en l'air (A et B écartés) :** toute relance non nulle inverse la vitesse d'un coup, ce que le
  brief exclut. À zéro, le saut en l'air reste un outil de retour vers le stage : il arrête l'élan contraire.

Ce qui n'a pas changé, et pourquoi :

- **Accélérations constantes.** Mise en vitesse et arrêt restent linéaires ; l'« élan brièvement conservé » à
  l'arrêt vient de la glisse (2,2 studs), pas d'un délai avant le freinage.
- **`airMaxSpeed` (19) et le sens du regard**, qui se retourne toujours en un tick (depuis le 2026-12-29, au sol seulement :
  « Regard et saut arrière »).
- **Chute rapide** : 70 pour 45 (× 1,56), en descente seulement, stat à part de la gravité. Déjà conforme.
- **Hauteur des sauts** : à revoir avec la taille du stage (issue #10).

Règles tirées de ce réglage :

- **Une durée de mise en vitesse ou de freinage se règle en ticks** : `ticks = ⌈vitesse / (accélération / 60)⌉`. Pour
  viser une durée, prendre `accélération = vitesse / durée` et vérifier le nombre de ticks avec l'outil de mesure.
- **Le contrôle en l'air se règle en proportion de l'accélération au sol** (40 % pour `Novice`) : changer l'une sans
  l'autre change ce rapport, que le joueur ressent plus que la valeur.
- **Le frottement de l'air règle deux choses à la fois :** l'élan qui reste quand on relâche en l'air, et le temps que
  met un saut en course à revenir à `airMaxSpeed`. Vérifier les deux lignes « Élan au saut » de l'outil de mesure.
- **Les tests ne portent pas de durée en dur** : ils la calculent à partir des stats (`ticksFor`), sinon chaque
  réglage casse des tests qui ne vérifient rien d'utile.

### Mesures de la simulation (2026-12-29)

| Mesure | Simulation | En jeu (playtest Studio) |
|---|---|---|
| Départ de course / course | 42,2 / 34,4 studs/s | 42,2 / 34,4 |
| Arrêt depuis la course | 0,40 s, 6,4 studs de glisse | non mesuré |
| Demi-tour en course | élan perdu en 0,13 s, 1,8 stud de glisse, pleine vitesse inverse en 0,15 s | non mesuré |
| Saut court | 8,60 studs, 0,78 s en l'air | non mesuré |
| Saut haut | 17,72 studs, sommet en 0,57 s, 1,22 s en l'air | 17,71 studs |
| Saut haut + saut en l'air | 31,94 studs | 31,74 studs |
| Saut haut en course, direction tenue | 28,5 studs de portée | non mesuré |
| Changement de sens en l'air | de +23 à −23 en 0,52 s | non mesuré |
| Descente d'une plateforme | de 12 studs : 0,50 s ; de 22 studs : 0,80 s | non mesuré |

### Mesures de la simulation avant le 2026-12-29

`lune run tools/measure-movement.luau` rejoue la simulation et imprime ces valeurs ; à relancer après chaque réglage.
Un second argument mesure un préréglage avant de le retenir : `lune run tools/measure-movement.luau Novice B`.

| Mesure | Valeur |
|---|---|
| Marche | 10,0 studs/s, atteinte en 0,08 s |
| Course | 24,0 studs/s, atteinte en 0,20 s |
| Arrêt depuis la course | 0,20 s, 2,2 studs de glisse |
| Demi-tour en course | élan perdu en 0,13 s, 1,4 stud de glisse, pleine vitesse inverse en 0,33 s |
| Élan d'un saut haut en course, direction tenue | 24,0 studs/s au décollage (100 %), 19,0 à l'atterrissage (79 %) |
| Élan d'un saut haut en course, direction relâchée à l'appui | 24,0 au décollage (100 %), 14,3 à l'atterrissage (60 %) |
| Délai de saut | 3 ticks (50 ms) |
| Saut court | 5,52 studs, sommet en 0,30 s, 0,60 s en l'air |
| Saut haut | 13,44 studs, sommet en 0,47 s, 0,95 s en l'air |
| Hauteur selon la durée d'appui | 17 à 133 ms : 5,5 à 5,7 studs ; 167 ms : 6,7 ; 200 ms : 8,1 ; 267 ms : 10,4 ; 333 ms : 12,2 ; 433 ms et plus : 13,4 |
| Saut haut en course | 19,2 studs de portée |
| Saut en l'air | +11,44 studs ; saut haut + saut en l'air au sommet : 24,87 studs |
| Chute depuis le sommet du saut haut | 0,48 s ; en chute rapide 0,20 s |
| Contrôle aérien | 48 studs/s², 40 % de l'accélération au sol ; 19 studs/s atteints en 0,40 s depuis l'arrêt |
| Saut haut sur place, direction tenue dès le décollage | 14,4 studs parcourus |
| Changement de sens en l'air | de +19 à 0 en 0,40 s, à −19 en 0,80 s |
| Frottement de l'air, sans direction | 10 studs/s perdus par seconde ; arrêt depuis 19 studs/s en 1,92 s |
| Saut en l'air à contresens, depuis +19 studs/s | −0,8 stud/s au tick du saut (élan annulé, un tick de contrôle aérien) |
| Descente d'une plateforme | de 12 studs : 0,45 s ; de 22 studs : 0,68 s |

### Mesures en jeu avant le 2026-12-29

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

Inertie, playtest Studio du 2026-12-06 (clavier simulé par le MCP, lignes `[inertie]` de la sonde : simulation du
joueur local relevée tick par tick, avec ses vraies entrées). « Avant » : réglage de la PR #6 ; « Après » : réglage
retenu, outil de préréglages éteint.

| Mesure en jeu | Avant | Après | Simulation (après) |
|---|---|---|---|
| Mise en vitesse, 0 à 24 studs/s | 0,12 s | 0,20 s | 0,20 s |
| Arrêt depuis la course | 0,15 s, 1,4 stud | 0,20 s, 2,2 studs | 0,20 s, 2,2 studs |
| Demi-tour en course, +24 à −24 | 0,20 s, élan perdu en 0,08 s, 0,7 stud de glisse | 0,33 s, élan perdu en 0,13 s, 1,4 stud | 0,33 s, 0,13 s, 1,4 stud |
| Marche, 0 à 10 studs/s | non mesuré | 0,08 s | 0,08 s |
| Saut haut en course, direction tenue | 100 % au décollage, 79 % à l'atterrissage | 100 %, 79 % | 100 %, 79 % |
| Saut haut en course, direction relâchée à l'appui | 63 % au décollage, 0 % à l'atterrissage | 100 %, 60 % | 100 %, 60 % |
| En l'air, de 0 à 19 studs/s | 0,22 s | 0,40 s | 0,40 s |
| En l'air, de +19 à −19 studs/s | 0,43 s, élan perdu en 0,22 s | 0,80 s, élan perdu en 0,40 s | 0,80 s, 0,40 s |
| Saut en l'air à contresens | +19 à −19 d'un coup | élan annulé au saut, puis −19 atteint 0,40 s plus tard (mesuré sous le préréglage C, même valeur) | 0 puis −19 en 0,40 s |
| Saut haut (inchangé) | 13,44 studs, 0,95 s en l'air | 13,44 studs, 0,95 s | 13,44 studs, 0,95 s |
| Saut haut + saut en l'air au sommet (inchangé) | non mesuré | 24,87 studs | 24,87 studs |
| Course / marche | 24,0 / non mesuré | 24,0 / 10,0 studs/s | 24,0 / 10,0 |

Non mesuré en jeu : le ressenti à la manette (stick analogique) et la chute rapide (stats inchangées).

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
- **Le freinage de la préparation du saut est une stat à part** (`jumpSquatDeceleration`). Avec le freinage du sol,
  sauter en relâchant la direction faisait perdre un quart de l'élan avant même le décollage (3 ticks de freinage) :
  le saut « cassait » la course. À zéro, l'élan arrive entier au décollage, que la direction soit relâchée ou
  ramenée à la marche (stick qui revient vers le centre à l'appui) ; une direction opposée tenue freine toujours.
- **Relance du saut en l'air : une seule formule.** `airJumpRelaunchSpeed` est la vitesse donnée dans la direction
  tenue si le personnage va moins vite dans ce sens ; à zéro, elle se réduit à « annuler l'élan contraire ». Ne pas
  en faire deux comportements : un saut en l'air sur place avec une direction tenue ne donne alors rien, c'est voulu.
- **Mesurer un changement de sens en l'air en jeu :** il dure 0,80 s, un saut haut 0,95 s ; l'accélération puis
  l'inversion ne tiennent pas dans un saut du sol. Protocole : monter sur la plateforme basse (saut sur place depuis
  le point d'apparition), saut haut, saut en l'air au sommet sans direction, puis la direction 0,5 s et son opposée
  jusqu'au sol : 1,9 s en l'air.
- **Le relevé d'inertie compte en l'air le tick du décollage et celui de l'atterrissage :** la vitesse horizontale
  de ces deux ticks est calculée par les règles de l'air. Compté au sol, le tick de l'atterrissage donnait une mesure
  en l'air qui s'arrêtait un tick trop tôt (14,5 au lieu de 14,3 studs/s).
- **Un préréglage modifié ne se charge qu'au lancement du jeu :** Rojo pousse `Shared.MovementPresets` dans Studio en
  mode Edit, mais une partie en cours garde les modules déjà chargés. Arrêter puis relancer.

## Vérifier en jeu

Sonde (Studio seulement) : mettre l'attribut `MovementProbe` de `Workspace` à vrai (DataModel **Server**, il est
répliqué). `Client.Debug.MovementProbe` écrit alors dans la console, à partir de la position réellement affichée :
à chaque atterrissage, la durée en l'air et la hauteur du sommet ; chaque seconde, les vitesses extrêmes et l'écart
au plan de combat.

La même sonde écrit des lignes `[inertie]`, relevées tick par tick sur la simulation du joueur (`Shared.InertiaMeter`,
branché par `MovementController.onTick`), donc exactes au tick près et comparables à l'outil de mesure :

- chaque changement de vitesse horizontale entre deux paliers, au sol ou en l'air : vitesses de départ et d'arrivée,
  durée, déplacement, et pour un demi-tour le temps et la glisse jusqu'à la perte de l'élan
  (`sol : +24.0 -> -24.0 studs/s en 0.33 s, déplacement -1.2 studs (élan perdu en 0.13 s, +1.4 studs de glisse)`) ;
  pour un arrêt, la glisse est le déplacement ;
- chaque passage en l'air : vitesse horizontale à l'appui sur saut, au décollage et à l'atterrissage, avec la part
  gardée (`en l'air 0.95 s : +24.0 studs/s à l'appui, +24.0 au décollage (100 %), +14.3 à l'atterrissage (60 %)`).

Une mesure se termine après `DebugConfig.INERTIA_QUIET_TICKS` ticks à vitesse constante, ou plus tôt si le
personnage décolle ou atterrit ; « coupé par… » signale que la vitesse changeait encore à ce moment-là.

### Comparer des réglages en jeu

Outil de debug, Studio seulement, pour choisir un réglage à l'essai plutôt que sur une description :

1. Écrire les variantes dans `Shared.MovementPresets` : `A` sans rien (le réglage en place), puis `B`, `C`… avec les
   stats qu'elles remplacent et une phrase qui dit ce qu'elles changent. Donner à `title` ce que l'on compare.
2. Les mesurer : `lune run tools/measure-movement.luau Novice B`.
3. Lancer le jeu : un bandeau en haut de l'écran affiche le préréglage en cours ; la touche `P` (ou `Select` à la
   manette) passe au suivant, appliqué à chaud au personnage local, sans relancer ni se reconnecter.
4. Une fois le choix fait, reporter les valeurs dans les stats du personnage et ne laisser que `A`.

Avec moins de deux préréglages, le groupe de mouvement reste éteint (pas de ligne au bandeau, pas de touche) : c'est
son état normal. Le même bandeau porte les groupes de combat, qui eux passent par le serveur (aucun en ce moment) :
voir `docs/combat.md`. Le
préréglage en cours est l'attribut `MovementPreset` de `Workspace`, **côté client** : l'écrire dans le DataModel
Client (console, MCP) change de préréglage, et les lignes `[inertie]` portent sa lettre. Ne pas l'écrire côté
serveur : la touche l'écrit chez le client sans que le serveur le sache, et réécrire au serveur la valeur qu'il a déjà
ne redescend pas. Les préréglages remplacent les stats du seul joueur local
(`MovementController.setStatsOverride`) : rien n'est envoyé au serveur ni aux autres joueurs.

Méthode qui a servi pour l'issue #9 : un seul comportement à la fois, trois préréglages gradués (l'existant et deux
pas vers la cible), un scénario de deux minutes, le choix par lettre, puis on fige avant le comportement suivant.
Quand deux variantes diffèrent par plus d'une stat, le dire dans leur phrase.
