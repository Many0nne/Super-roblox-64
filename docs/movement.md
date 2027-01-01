# Mouvement

Contrôleur de déplacement sur mesure : architecture de la simulation, états, entrées, rig, valeurs mesurées et
pièges. Les valeurs vivent dans `src/shared` ; ce document dit où, et pourquoi elles sont ainsi.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.Characters` | Registre des personnages ; chacun est une table (`Characters.Types`) avec ses stats de mouvement |
| `Shared.ReferenceScale` | Échelle de la référence : la seule conversion d'unités du dépôt (« Échelle de la référence ») |
| `Shared.MovementConfig` | Réglages communs : pas de simulation, tampon de saut, noms d'attributs, groupe de collision |
| `Shared.InputConfig` | Touches clavier et manette, seuils du stick |
| `Shared.Movement` | Simulation pure : `step(état, entrées, stats, stage)` rend le nouvel état, un tick à la fois |
| `Shared.KeyDirection` | Deux touches de côté vers une direction : la dernière pressée l'emporte (pur) |
| `Shared.Combat.GroundActions` | Ce que chaque état au sol laisse lancer : attaque, spécial, saisie, bouclier (pur) |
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

1. **Stick et état au sol** : ticks depuis que la direction est tenue (`Movement.readStick`), puis ce qu'il fait au sol avance d'un
   tick (`Movement.advance` : fin d'un état, regard qui se retourne, atterrissage qui s'écoule). `Fighter` appelle les deux
   lui-même, avant de lire les actions : le stick est suivi à chaque tick, même pendant un coup ou une pause.
2. **Actions** : appui sur saut gardé `JUMP_BUFFER_TICKS` ticks ; au sol, descendre de la plateforme traversable (bas), préparer un
   saut puis décoller, changer d'état selon la direction (`steer`) ; en l'air, saut en l'air, saut écourté, chute rapide.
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
simulation (17 ms), ce qui le rend régulier à toute cadence d'images. Le pivot affiché dure
`MovementConfig.TURN_TIME` (le personnage passe face à la caméra) ; dans la simulation, le regard change en un tick. Le pivot
commence `TURN_LEAD_TICKS` (2) ticks plus tôt (`Movement.shownFacing`) : sinon le départ qui suit partait à reculons à l'écran.

## États

`Movement.States`, exposés par deux attributs du modèle du personnage, écrits par le client qui le simule :
`MoveState` (chaîne) et `Facing` (1 vers +X, -1 vers -X). `state.ticksInState` compte les ticks passés dans l'état.
`MoveState` porte aussi les états de combat (`Attack`, `AirAttack`, `AttackLand`, `Tumble`, `Stunned`,
cf. `docs/combat.md`), ceux du rebord (`LedgeHang`, `LedgeClimb`, `LedgeRoll`, `LedgeJump`) et ceux du socle de
réapparition (`RebirthDown`, `RebirthStand`, `RebirthWait`).

| État | Quand |
|---|---|
| `Idle` / `Walk` | Repos (il peut finir de glisser) / marche |
| `Dash` / `Run` | Départ de course / course |
| `Turn` / `TurnRun` | Demi-tour / demi-tour de course |
| `Skid` | Freinage de course, une fois la direction lâchée |
| `JumpSquat` | Préparation du saut, encore au sol (`jumpSquatTicks`) |
| `Jump` / `AirJump` | Montée d'un saut du sol / d'un saut en l'air |
| `Fall` / `FastFall` | Descente / descente en chute rapide |
| `Land` | Atterrissage : bloqué 4 ticks, 8 après une chute rapide |

Ces attributs ne sont **pas répliqués** (ils sont écrits côté client). Pour les animations, cela suffit : le client
joue les pistes de son personnage (`Client.AnimationController`, cf. `docs/animations.md`) et l'`Animator` les
réplique aux autres. La poussière des déplacements, elle, est annoncée au serveur, qui la relaie
(`docs/effects.md`).

## Entrées

`Client.InputReader` rend à chaque tick `moveX` (-1 à 1), `run`, `jump`, `down`, plus `jumpPressed` et `downPressed`
(appuis survenus depuis le tick précédent). Pour le combat il rend aussi `up` (haut tenu), `attack` et
`attackPressed`, et `shield` (bouclier tenu) (`docs/combat.md`) ; `special` et `specialPressed` (touche spéciale, issue #29).

- **Marche ou course : le coup sec** (issue #117, règle de la référence, à la place de « l'appui franc »). La course ne vient que d'un
  départ, et un départ que d'une direction **donnée d'un coup sec** ; une direction tenue ou inclinée doucement marche, même à fond.
  Donc direction tenue en l'air, pendant un coup ou un bouclier : il **marche** ensuite, il faut redonner la direction pour courir.
  - Clavier et croix : un appui frais est un coup sec à fond ; `Maj gauche` tenue fait toujours marcher.
  - Stick : l'inclinaison est donnée telle quelle (`moveX` de -1 à 1), rien sous `STICK_DEADZONE`. Seuils `MovementConfig.STICK`, ceux de
    la référence sur 80 : départ 56, atteint moins de 3 ticks après avoir passé 20 ; course 50 ; demi-tour de course −30 ; demi-tour −20.
- **Deux touches de côté ensemble :** la dernière pressée l'emporte ; la relâcher rend la main à l'autre, comme un nouvel appui. Avant,
  elles s'annulaient.
- **Blanc entre deux touches** (`KEY_LINGER_TICKS`, 3 ticks ; adaptation, absente de la référence) : la direction d'un demi-tour vaut
  encore si sa touche vient d'être relâchée. Un stick traverse sans blanc, deux doigts non : sans cela, alterner avec 3 ticks de blanc ne
  donnait que 3 départs sur 10 et 21 studs de dérive. Contrepartie : tourner sur place d'un appui bref demande moins de 3 ticks, ou `Maj`.
- **Saut court ou haut : durée d'appui.** Touche tenue : saut haut. Appui bref : saut court, que la touche soit
  relâchée avant l'impulsion ou juste après (le saut reprend alors la vitesse qu'aurait un saut court à cette
  hauteur, donc le même sommet). Relâchée plus tard, il reste un petit élan (`jumpReleaseSpeed`), d'où les hauteurs
  intermédiaires.
- **Chute rapide :** un appui sur bas fait en l'air ; elle part dès que le personnage descend (tout de suite s'il
  descend déjà, au sommet si l'appui est fait pendant la montée et tenu). Elle dure jusqu'à l'atterrissage ou au saut
  en l'air.
- **Descendre d'une plateforme traversable :** un appui sur bas au sol. Bas tenu depuis une chute rapide ne fait pas
  redescendre : il faut un nouvel appui.
- **Saut en l'air :** un seul, rechargé à l'atterrissage. Marcher hors d'un bord ne le consomme pas.
- **Élan des sauts :** avec `jumpDriftSpeed` (cas de `Novice`), la vitesse horizontale est remplacée au décollage par
  cette valeur dans la direction tenue, dosée par le stick (0 sans direction), et par `airJumpRelaunchSpeed` au saut en
  l'air. À 0, les sauts gardent l'élan et le saut en l'air annule seulement l'élan contraire.
- **Tampon de saut :** un appui fait jusqu'à `JUMP_BUFFER_TICKS` ticks avant d'atterrir part dès la fin de l'atterrissage (utile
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

- **Saut arrière au sol :** pendant les 5 premiers ticks d'un demi-tour (83 ms), le regard n'a pas encore tourné : un saut pressé là part
  en arrière. Arrière pressé pendant les 3 ticks de préparation aussi. C'est la règle de la référence ; elle remplace la fenêtre de
  4 ticks qui annulait un demi-tour (`BACK_JUMP_TURN_TICKS`, retirée), pour le même geste.
- **Ce qui donne un saut avant :** le demi-tour une fois retourné (6e tick), et le départ qui le suit. Pendant un demi-tour de
  course, le regard ne tourne qu'au 17e tick : avant, le saut part en arrière.
- **Atterrissage :** direction tenue dans le dos, il se retourne après l'atterrissage. Un saut pressé juste avant le sol repart en
  arrière : on enchaîne des sauts arrière sans se retourner.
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
- **Limite visible :** arrière pressé 4 ticks avant saut, l'écran montre un début de pivot (un tick), puis l'annule.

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
`HumanoidRootPart` est à 3 studs au-dessus des pieds). Roblox y met 15 `AnimationConstraint` ; le serveur les
remplace par des `Motor6D` (`RigBuilder.prepare`, issue #163), que l'`Animator` anime de la même façon : la raison est dans
`docs/combat.md`, « Le corps et sa zone à la même image ». Le script `Animate` de Roblox est remplacé par un script vide :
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

Le saut haut seul atteint les plateformes basses du stage (10,5 studs), saut haut puis saut en l'air atteignent la plus haute (17,9
studs). `Characters.Novice` écrit ces valeurs dans les unités de la référence ; les voici converties.

| Stat | Valeur |
|---|---|
| Marche / course | 16,75 / 30,71 studs/s |
| Départ de course | 37,69 studs/s pendant 6 ticks, freiné de 117,3 studs/s², course au 14e tick |
| Freinage : course lâchée / repos, demi-tour, préparation du saut / retour à la marche | 78,5 / 251,3 / 62,8 studs/s² |
| Freinage au sol pendant un coup, un bouclier, une récupération | 251,3 studs/s² |
| Air : vitesse max, accélération, freinage | 20,94 studs/s, 83,8 / 8,38 studs/s² |
| Vitesse horizontale d'un saut, au sol / en l'air, direction tenue à fond | 19,5 / 19,5 studs/s |
| Gravité, chute max, chute rapide | 100,5 studs/s², 30,71 / 48,86 studs/s |
| Vitesse de saut haut / court / en l'air | 57,23 / 40,13 / 51,51 studs/s |
| Élan gardé quand le saut haut est relâché tard (choix à nous) | 13,4 studs/s |
| Préparation du saut, atterrissage, après une chute rapide | 3 / 4 / 8 ticks |
| Boîte du corps | 1 stud de large, 5,2 de haut (taille du rig mesurée en jeu) |

**Poussée (issue #112) :** `pushX`, `pushY` de l'état s'ajoutent à la vitesse le temps du déplacement, avant les collisions, et s'usent à
part. Nulles sans éjection en cours (`docs/combat.md`, « Dégâts et éjection ») ; vitesse réelle : `Movement.velocity`.

### Échelle de la référence (issue #113, 2026-12-30)

Le personnage moyen de la référence mesure 399 unités dans son modèle, mais le jeu l'affiche agrandi de 1,12 (`size` de
`203_MarioMain.c`, version américaine) : **447 unités à l'écran**, recoupé sur une vidéo (449). Le nôtre fait 5,2 studs. Tout avait
d'abord été converti avec 399, donc 12 % trop grand.

- **Une seule constante**, `Shared.ReferenceScale` : `length`, `speed` (unités par image), `acceleration`, `animated`. Une valeur relevée
  s'écrit dans ses unités et passe par ce module ; ne jamais recopier un résultat en studs. Le test « commande seule toutes les valeurs
  converties » double la constante et vérifie que tout suit, sauf les durées.
- **Une unité** = 0,01163 stud ; une unité par image = 0,698 stud/s ; par image² = 41,9 studs/s².
- **Distances données par une animation** : elles suivent la taille du modèle, donc × 1,12 en plus (`ReferenceScale.animated`). Dans la
  référence, `ftPhysicsApplyGroundVelTransN` multiplie le déplacement de la piste par l'échelle du corps. Demi-tour de course :
  198 unités dans la piste. Roulades au sol : 1 050 et 1 200, ce qui redonne les 13,7 et 15,6 studs d'avant.
- **Les durées en images, les dégâts et les étourdissements ne dépendent pas de l'échelle.**

| Valeur convertie | Unités | Avant | Maintenant |
|---|---|---|---|
| Déplacement (`Characters.Novice`, le Chud le partage) | tableau suivant | | |
| Dash attack des deux kits (vitesse de course) | 44 | 34,41 studs/s | 30,71 |
| Éjection (`Combat.Ejection`) : 1 de force | 1 | 0,782 stud/s | 0,698 |
| Seuil de mise à terre | 60 | 46,9 studs/s | 41,9 |
| Recul des attaques croisées, par tick de durée | 2 | 1,564 stud/s | 1,396 |
| Décalage pendant la pause | 168 | 2,19 studs | 1,95 |
| Roulades au sol / rattrapages (animations) | 1 050 / 1 200 | 13,7 / 15,6 studs | 13,7 / 15,6 |
| Piste de marche, vitesse au sol lue à × 1 | 24 | 18,77 studs/s | 16,75 |
| Seuils des effets : éclat, traînée, réception | 19,2 à 134 ; 54 ; 25,6 à 70 | 15 à 105 ; 42 ; 20 à 55 studs/s | 13,4 à 93,5 ; 37,7 ; 17,9 à 48,9 |
| Caméra (déjà à 447, écrite maintenant en unités) | `CameraConfig` | | inchangée |
| Stage | `docs/stage-camera.md` | | |

**Restent en studs**, parce que réglés pour ce jeu et non relevés : zones et portées des coups, fusée, bombe, gravity coil, bouclier,
prises, esquives, rebord, tolérances du réseau.

### Réglage du 2026-12-29 (proportions d'une référence, en vigueur)

Demande de l'utilisateur : partir des réglages de Super Smash Bros. (Nintendo 64), jugés en jeu sur un modèle animé de
référence, puis validés (« là c'est parfait »). Valeurs du personnage moyen de ce jeu, relevées dans un projet public de
décompilation et sur SmashWiki par un agent de recherche ; aucun code n'en vient.

Converties depuis à l'échelle exacte (section précédente) :

| Grandeur | Référence (unités, images à 60/s) | Ici |
|---|---|---|
| Marche / course | 24 / 44 | 16,8 / 30,7 studs/s |
| Départ de course | 54, tenu 6 images, freiné de 2,8, course à la 14e | 37,7 studs/s |
| Freinage : course lâchée / action et demi-tour | 1,875 / 6 | 78,5 / 251,3 studs/s² |
| Avance du demi-tour de course (issue #117) | 221,8 (198 × 1,12, la taille du modèle) | 2,58 studs |
| Air : vitesse, accélération, freinage | 30 / 2 / 0,2 | 20,9 studs/s ; 83,8 et 8,4 studs/s² |
| Vitesse horizontale d'un saut | 28 | 19,5 studs/s |
| Gravité, chute, chute rapide | 2,4 / 44 / 70 | 100,5 studs/s² ; 30,7 et 48,9 studs/s |
| Saut haut / court / en l'air | 1360 / 660 / 1098 | 15,8 / 7,7 / 12,8 studs |

- **Approché :** la hauteur du saut dépend toujours de la durée d'appui.
- **Erreur à ne pas refaire :** la première conversion prenait 320 unités (la boîte de collision de la référence) au lieu
  de sa hauteur visible : tout était 25 % trop rapide et trop haut, et l'utilisateur l'a senti sur la course (43 studs/s). La
  deuxième a pris le modèle (399) en oubliant son agrandissement : encore 12 % de trop. Toujours convertir par la hauteur
  **affichée**, et la recouper sur une image.
- **Juger une vitesse avec des jambes au bon rythme :** une cadence calée sur la vitesse au sol fait paraître la course
  folle (`docs/animations.md`, « Référence d'animation »).
- **Combat :** un combattant éjecté tombe avec cette même gravité et cette même chute maximale, la poussée s'y ajoute (issue #112).
- **Retour vers le stage :** 31,2 studs au saut seul à hauteur du sol, pour des limites à 77,7 studs du bord (`docs/combat.md`, « Mesures »
  des attaques spéciales).

### Déplacement au sol (issue #117, 2026-12-30)

L'utilisateur : « on fait comme Smash, le but c'est vraiment de reproduire le moteur ». Règles relevées dans la décompilation publique de
Super Smash Bros. (Nintendo 64), aucun code repris. Avant, une seule accélération réglait tout et un départ attendait que l'élan
contraire soit perdu : en alternant vite, un départ sur deux était raté et le personnage dérivait.

| État | Règle (tick de l'état, 1 : le premier) | Stats |
|---|---|---|
| Départ (`Dash`) | 54 unités par image, freiné de 2,8 à partir du 7e. Direction tenue au 14e : course. Sinon il **va à son terme** : fini au 23e, il garde 75 % de sa vitesse, puis freinage du repos (6). Coup sec contraire : demi-tour, sauf dans ses 5 premiers ticks s'il part de l'arrêt. Passé le 20e, un coup sec du même côté relance un départ | `dash…` |
| Demi-tour (`Turn`) | Freinage 6, élan gardé. Au 6e le regard se retourne ; demandé d'un coup sec et direction encore tenue, un départ part **aussitôt à pleine vitesse**. Sinon fini au 12e | `turn…` |
| Course (`Run`) | 44. Lâchée : freinage. Contraire : demi-tour de course | `runSpeed` |
| Demi-tour de course (`TurnRun`) | 22 ticks, vitesse donnée par l'animation : il glisse de 221,8 unités jusqu'à l'image 14 (cubique, arrêté aux deux bouts), puis revient d'où il est parti en 8. Regard au 17e ; dès là, lâcher mène au freinage | `turnRun…` |
| Freinage (`Skid`) | 1,875, 23 ticks. Direction contraire dans ses **4 premiers** : demi-tour de course ; jamais s'il vient d'un demi-tour de course | `brake…` |
| Marche (`Walk`) | Vitesse × inclinaison, prise en un tick ; un élan plus fort y retombe de 1,5. Direction contraire : un tick de repos, puis demi-tour | `walk…` |
| Atterrissage (`Land`) | Bloqué 4 ticks, 8 après une chute rapide ; freinage 6 | `landingTicks` |

Une vitesse en unités par image × 0,698 donne des studs/s, une accélération × 41,9 (« Échelle de la référence »).

**Bord du sol.** S'y arrêtent, tournés vers le vide et direction poussée à moins de 60 sur 80 : repos, marche, freinage, atterrissage, départ à
partir du 14e tick. En tombent : début du départ, demi-tour, course, demi-tour de course, préparation du saut (il décolle). La
référence recule alors le personnage de 40 unités et joue un vacillement ; ici il s'arrête sur l'arête, au repos.

**Poussée d'une éjection** (`pushX`, issue #112). Les états ci-dessus ne fixent que l'élan (`vx`) : changer d'état ne l'efface pas, elle s'use à part et
s'ajoute au déplacement. Tout ce qui juge où va vraiment le corps (bord, vitesse affichée, côté de la poussière) lit la somme,
`Movement.velocity`. Au bord, l'élan s'arrête mais pas la poussée : si elle l'y entraîne encore au tick suivant, il tombe.

**Ce que chaque état laisse faire** (`GroundActions` ; une attaque, un spécial ou une saisie refusés attendent dans leur tampon) :

| État | Attaque | Spécial | Saisie, bouclier | Saut |
|---|---|---|---|---|
| Départ de l'arrêt, ticks 2 à 5 | smash avant si la direction est poussée | neutre, haut | oui ; bouclier pressé aux ticks 2 et 3 : roulade avant | oui |
| Départ, jusqu'au 20e | dash attack | neutre, haut | oui | oui |
| Départ, 21e et 22e | non | non | oui | oui |
| Course | dash attack, quelle que soit la direction | neutre, haut | oui | oui |
| Demi-tour, avant le 6e | smash vers le nouveau côté (demandé d'un coup sec) | non | oui | oui, arrière |
| Demi-tour, dès le 6e | toutes | tous | oui | oui |
| Demi-tour de course, freinage | non | non | non | oui |
| Atterrissage | non | non | non | non |

Le spécial haut n'est pas permis tel quel en course dans la référence : haut y saute, et la préparation du saut le permet. Descendre d'une
plateforme (bas) reste possible dans tous ces états, contre la référence : à revoir avec l'accroupi (#107).

**Mesures** (`lune run tools/measure-ground.luau` : mêmes touches ici et aux règles de la référence, réécrites en unités ; les deux colonnes
de droite sont égales tick pour tick, sauf avec un blanc, où la référence n'a pas l'adaptation clavier) :

| Situation | Avant l'issue #117 | Référence | Maintenant |
|---|---|---|---|
| Sens inversé tous les 6 ticks | non mesuré | départs à 0, 11, 17, 23… ; 5,9 studs | identique |
| Tous les 8 | départs à 0, 16, 32 | 0, 13, 21, 29, 37… ; 6,7 studs | identique |
| Tous les 8, dont 3 de blanc | non mesuré | 3 départs sur 10 ; 20,8 studs | 10 sur 10 ; 6,7 studs |
| Tous les 12 | départs irréguliers | 0, 17, 29, 41… ; 8,0 studs | identique |
| Tous les 16, sans blanc | non mesuré | 1 départ, puis demi-tours de course ; 12,2 studs | identique |
| Appui bref, 1 à 13 ticks | distance selon l'appui | 9,4 studs, arrêt au 23e tick | identique |
| Demi-tour en pleine course | course reprise à +7 | revient à +15, course à +22, glisse 2,6 studs | identique |
| Course lâchée | +23 | +23, 5,8 studs | identique |

**En jeu** (playtest Studio du 2026-12-30, à l'ancienne échelle et sur l'ancien stage, touches jouées au tick près à la place de `InputReader.read`) : positions et états égaux à la simulation pour
l'alternance tous les 8 ticks, l'appui bref, le demi-tour en course et le freinage, Novice et Chud ; freinage arrêté sur l'arête du sol (x = 40,0),
course qui en tombe ; attaque refusée pendant le freinage et le demi-tour de course. La même suite sur l'ancienne version dérivait de 64 studs et
sortait du stage. Vu par un second joueur (test à deux clients, fenêtres à 10 images par seconde) : 16 pivots pour 16 changements tous les 12 ticks,
18 pour 20 tous les 8. Non vérifié en jeu : la manette.

- **Remplace l'appui bref du 2026-12-29** (issue #80, préréglage B : freinage propre au départ relâché) : l'original va à son terme.
- **Compter les images de la référence :** un état commence à l'image 0, sauf le départ et le demi-tour, dont le script joue une image de plus à
  l'entrée. D'où le regard retourné 5 ticks après l'appui, pas 6, et des départs à 0, 13, 21. L'image d'animation **monte** : la condition « ≤ 4 »
  du freinage vise ses 4 premières images, pas les dernières.
- **Limites de l'original, gardées :** inverser dans les 4 ticks qui suivent un premier départ ne donne rien (il va à son terme) ; à 5 ticks par
  touche ou moins, le demi-tour n'a pas le temps de repartir.

Les sections suivantes décrivent les réglages **antérieurs** : elles expliquent les choix d'alors, mais leurs valeurs ne sont plus celles
de `Novice`.

### Réglage du 2026-12-06 (retour de l'utilisateur)

Premier jet jugé trop sec : on redescendait très vite après un saut, la chute rapide était trop violente et la course un peu trop
rapide. Le réglage d'alors gardait les **hauteurs** et les **temps de mise en vitesse**, et changeait le reste.

Règles pour un prochain réglage :

- **Changer la gravité sans changer une hauteur :** la vitesse de saut `v` donnant une hauteur `h` vérifie
  `v² / (2 g) − v / 120 = h` (le second terme vient de l'intégration tick par tick). Recalculer les trois vitesses
  de saut, et `jumpReleaseSpeed` (élan d'environ 1 stud : `√(2 g)`).
- **Changer une vitesse max sans changer la nervosité :** multiplier les accélérations par le même facteur.
- La vitesse max en l'air suit la course (rapport 0,8) : avec un saut plus long, la portée du saut reste la même.

### Inertie (issue #9, 2026-12-06)

**Retirée du moteur au sol avec l'issue #117** (accélération vers la course, freinage de demi-tour) : elle ne servait plus à aucun
personnage. Restent les stats de saut qui gardent l'élan (`jumpDriftSpeed` et `jumpSquatDeceleration` à 0).

Demande de l'utilisateur : des mouvements plus posés, avec une vraie inertie au sol et en l'air. Les vitesses, les
hauteurs de saut et les vitesses de chute, déjà validées, n'ont pas bougé. Chaque comportement a été réglé seul : l'utilisateur a comparé en jeu trois préréglages A / B / C (A : le réglage en place) et choisi par
lettre, puis le choix a été figé avant le suivant.

Les variantes écartées l'ont été par l'utilisateur après essai en jeu, par lettre et sans commentaire ; ce qu'on peut en retenir :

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

Règles tirées de ce réglage :

- **Une durée de mise en vitesse ou de freinage se règle en ticks** : `ticks = ⌈vitesse / (accélération / 60)⌉`. Pour
  viser une durée, prendre `accélération = vitesse / durée` et vérifier le nombre de ticks avec l'outil de mesure.
- **Le contrôle en l'air se règle en proportion de l'accélération au sol** (40 % pour `Novice`) : changer l'une sans
  l'autre change ce rapport, que le joueur ressent plus que la valeur.
- **Le frottement de l'air règle deux choses à la fois :** l'élan qui reste quand on relâche en l'air, et le temps que
  met un saut en course à revenir à `airMaxSpeed`. Vérifier les deux lignes « Élan au saut » de l'outil de mesure.
- **Les tests ne portent pas de durée en dur** : ils la calculent à partir des stats (`ticksFor`), sinon chaque
  réglage casse des tests qui ne vérifient rien d'utile.

### Mesures

`lune run tools/measure-movement.luau` rejoue la simulation et imprime ces valeurs, sur un sol nu ; à relancer après chaque réglage.
Un second argument mesure un préréglage avant de le retenir : `lune run tools/measure-movement.luau Novice B`. Mêmes valeurs pour le Chud.

| Mesure | Ancienne échelle | Échelle exacte (#113) |
|---|---|---|
| Départ de course / course / marche | 42,2 / 34,4 / 18,8 studs/s | 37,7 / 30,7 / 16,8 |
| Appui bref sur une direction | 10,5 studs | 9,4 |
| Arrêt depuis la course | 0,40 s, 6,4 studs de glisse | 0,40 s, 5,8 |
| Demi-tour en course | revient après 0,25 s, 2,9 studs de glisse, pleine vitesse inverse en 0,38 s | mêmes durées, 2,6 |
| Saut court | 8,60 studs, 0,78 s en l'air | 7,68, 0,78 s |
| Saut haut | 17,72 studs, sommet en 0,57 s, 1,22 s en l'air | 15,82, mêmes durées |
| Saut haut + saut en l'air | 31,94 studs | 28,51 |
| Saut haut en course, direction tenue | 28,5 studs de portée | 25,5 |
| Saut haut sur place, direction tenue dès le décollage | 25,8 studs parcourus | 23,0 |
| Changement de sens en l'air | de +23 à −23 en 0,52 s | de +21 à −21 en 0,52 s |
| Traversée du sol en courant | 2,3 s (80 studs) | 1,75 s (53,9 studs) |
| Descente vers le bloc du dessous | de 12 studs : 0,50 s ; de 22 : 0,80 s | de 10,5 : 0,50 s ; de 17,9 : 0,73 s |

**En jeu** (playtest Studio du 2026-12-30, touches jouées au tick près à la place de `InputReader.read`, Novice et Chud) : course, saut vers chaque plateforme, double saut, descentes, bord et rebord égaux à la simulation au centième de stud. Course lue à × 0,89, 0 à 4 % de glissement au milieu de l'appui ; marche à × 1, 25 %.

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
- **Le stick se suit à chaque tick, pas seulement quand il commande.** Pendant un coup, le déplacement reçoit une direction nulle ; si le compte
  du coup sec était tenu là, une direction gardée tout du long redevenait un appui frais à la fin du coup et lançait un départ.
  `Fighter.step` appelle donc `Movement.readStick` en tête, et un état recréé (remontée du rebord) recopie le compte.
- **Toute entrée fabriquée pour le déplacement porte `prepared`** (et `locked` si le combat occupe le combattant) : sans `prepared`, l'état au sol
  avancerait deux fois par tick ; sans `locked`, une glisse sous un coup s'arrêterait au bord au lieu d'en tomber.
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
- **Le freinage de la préparation du saut est une stat à part** (`jumpSquatDeceleration` ; celui du sol pour `Novice`, dont le saut remplace
  l'élan). Pour un personnage qui garde l'élan : avec le freinage du sol,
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
