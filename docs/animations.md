# Animations

Animations des combattants : correspondance entre les états du mouvement et les pistes, vitesse de lecture, réplication,
fabrication des pistes originales, mesures et pièges. Le premier personnage (`Novice`) joue ses **pistes originales**
pour tous les états de déplacement (issue #12, lot 1). Ses 14 attaques (lot 2) sont des poses clés jouées par-dessus par
`Client.PoseController` (`docs/combat.md`, « Animations des coups »), comme ses spéciaux, ses prises, sa défense, ses coups reçus et
le rebord (lot 3, « Gestes des états »). Le jeu provisoire `DefaultR15` (pistes R15 par défaut de Roblox) reste au registre.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.Animations` | Registre des jeux d'animations ; un personnage désigne le sien par `animationSet` |
| `Shared.Animations.Novice` | Le jeu original du premier personnage : une piste par état de déplacement |
| `Shared.Animations.DefaultR15` | Le jeu provisoire : pistes par défaut de Roblox, partagées entre états |
| `tools/build-animations.luau` | Fabrique les pistes originales en `.rbxm` (KeyframeSequence), sous Lune |
| `tools/animations/` | Sources des pistes : mesures du rig (`Rig`), fabrication (`Builder`), poses d'un jeu (`Novice`) |
| `Shared.AnimationPlayback` | Logique pure : état + vitesse au sol + jeu → piste, vitesse de lecture, fondu |
| `Shared.AnimationConfig` | Réglages communs de la lecture : priorité des pistes, seuils techniques |
| `Shared.TrackPlayer` | Applique ce choix à un `Animator` : joueur local, et mannequin de test sur le serveur |
| `Client.AnimationController` | Mène `TrackPlayer` pour le personnage du joueur local, à chaque image |
| `src/character/Animate.client.luau` | Script vide qui remplace le script `Animate` de Roblox (voir les pièges) |
| `Client.Debug.AnimationProbe` | Sonde Studio : glissement des pieds en marche et en course |

`AnimationController` tourne dans un `BindToRenderStep` de priorité `Input + 2`, juste après `MovementController` :
il lit l'attribut `MoveState` du personnage et la vitesse horizontale que le contrôleur vient de poser sur la racine,
demande à `AnimationPlayback.next` quoi jouer, puis change de piste (fondu croisé) ou ajuste la vitesse de lecture.
Il ne touche ni à la position ni à l'orientation : le demi-tour affiché reste celui de `MovementController`.

Seul le client du joueur joue ses pistes ; l'`Animator` (créé par le serveur avec le personnage) les réplique au
serveur et aux autres joueurs.

## Correspondance état → piste (`Novice`)

Pistes refaites le 2026-12-29 (lot 1, déplacements) d'après 12 personnages de référence, tempérament équilibré ;
identifiants dans `src/shared/Animations/Novice.luau`.

| État | Piste | Fondu | Vitesse de lecture | Pose |
|---|---|---|---|---|
| `Idle` | `Idle`, boucle 0,83 s | 0,15 s | 1 | Garde : poing gauche devant à hauteur de poitrine, avant-bras relevé, coude droit tiré derrière ; rebond de 0,24 stud, tête et bras en retard |
| `Walk` | `Walk`, boucle 0,45 s | 0,1 s | vitesse au sol / 16,75 | Buste à 13°, jambes en compas à la pose du talon (chevilles à 2,5 studs), pied qui se déroule, corps bas quand les pieds se croisent (0,26 stud) |
| `Dash` | `RunStart` (14 ticks), puis `Skid` s'il va à son terme | 0,025 s, 0,05 s | 1 | Buste à 58° dès la 2e image, bassin au plus bas, puis poussée étirée en diagonale ; à la fin, il se retient |
| `Run` | `Run`, boucle 0,417 s | 0,1 s ; 0,06 s depuis `Dash` | vitesse au sol / 34,41, au moins 0,75 | Buste à 32°, grand écart en l'air, appui écrasé, rebond de 0,55 stud, épaules en torsion |
| `Turn` | `Idle` ; `Skid` depuis `Dash` | 0,05 s, 0,03 s | 1 | Pivote debout ; en plein départ, se retient sur ses talons 5 ticks |
| `TurnRun` | `Skid`, puis `TurnRun` au 16e tick | 0,02 s, 0,025 s | 1 | Freine, puis jambe tendue derrière contre la glisse, tête en retard, et bascule |
| `Skid` | `Skid` | 0,02 s | 1 | Debout sur les talons, à 87 % de sa hauteur : buste à 30° en arrière, jambe gauche tendue en diagonale loin devant, jambe arrière pliée, bras écartés ; atteint en 2 images et tenu |
| `JumpSquat` | `JumpSquat`, relancée | 0,03 s | 1 | Accroupi profond, bras jetés en arrière (proche de l'ancienne) |
| `Jump` | `Jump` | 0,05 s | 1 | Poing gauche levé, genou droit haut, membres opposés derrière ; tenu 21 images, puis déplié jusqu'à la pose de chute |
| `Jump`, dos au regard | `JumpBack` | 0,05 s | 1 | Un tour vers l'arrière en 23 images, corps long et cambré, bras au-dessus de la tête |
| `AirJump` | `AirJump`, relancée | 0,05 s | 1 | Salto avant groupé (un tour en 21 images) |
| `AirJump`, dos au regard | `AirJumpBack`, relancée | 0,05 s | 1 | Salto arrière, jambes tendues en ciseaux |
| `Fall` | `Fall`, boucle 0,27 s | 0,2 s | 1 | Bras à l'horizontale devant et derrière, regard vers le sol ; presque figé, seul le bras droit bat |
| `FastFall` | `FastFall`, boucle 0,3 s | 0,08 s | 1 | Corps gainé, bras plaqués en arrière, pointes tendues (inchangée : aucun équivalent dans la référence) |
| `Land` | `Land` | 0 | 1 | Plié en deux, main droite au sol, bras gauche en l'air ; la tête pique plus que le buste |

Pistes d'entrée (`leads`) : jouées à la place de la piste de l'état pendant ses premiers instants, selon l'état
d'origine.

| État | Depuis | Piste | Durée | Fondu d'entrée, de relâche | Pose |
|---|---|---|---|---|---|
| `Run` | `TurnRun` | `TurnRun`, qui continue (`continues`) | 0,117 s | —, 0,06 s | Fin de la bascule |
| `Idle` | `Skid`, `Dash` | `SkidRecover`, ses 6 dernières images (`offset`) | 0,1 s | 0,03 s, 0,1 s | Se relève au-delà de la garde |
| `Idle` | `Land` | `LandRecover` | 0,15 s | 0,03 s, 0,1 s | Le corps dépasse la garde vers le haut, puis s'y pose |

**États au sol de l'issue #117 :** aucune piste nouvelle, celles d'avant réparties sur les nouvelles durées. Le freinage et la fin d'un départ
glissent dans leur propre état : au repos il ne reste qu'à se relever (la pose basse tenue de `SkidRecover` n'est plus jouée, et la
variante `brief` a été retirée). **Manque**, par rapport à la référence : une piste de demi-tour (pivot de 12 images, debout), un départ qui se
redresse de lui-même jusqu'à sa 23e image, un vacillement au bord. Le Chud n'a pas de dessin de demi-tour non plus : `Drawn.Choice` prend son
départ et son freinage (`GROUND_TRACKS`), aux ticks que donnent les stats du personnage.

Un départ relancé avant la fin du précédent garde le même état : `AnimationPlayback.isEntering` le voit à l'âge du déplacement qui repart en
arrière, et rejoue la piste. Chez les autres, la piste `TurnRun` n'arrive qu'au moment de la bascule : `Drawn.Remote` la marque `late`, et le
Chud passe aussitôt à sa relance. Un départ relancé s'y voit à la position de lecture de la piste, qui repart du début : la pose de freinage entre les
deux ne dure que 6 ticks et saute parfois entre deux images (vu au test à deux clients).

La tête de `TurnRun` est en retard par l'inclinaison, pas par le lacet : le pivot passe toujours face à la caméra, un regard en retard
changerait de côté selon le sens du demi-tour et demanderait deux pistes.

Hauteur du freinage : essayée à 78, 85, 87 et 92 % du repos. À 78 %, il glisse assis (jambes du R15 trop courtes, bassin au
sol) ; à 92 %, il se redresse trop. Jambe tendue et hauteur vont ensemble : plus il est bas, plus la jambe s'aplatit.

Les états de combat gardent la même correspondance que dans `DefaultR15` (tableau ci-dessous) : la piste de fond est
la garde, la chute ou le saut du jeu `Novice`. Les tests vérifient que chaque état de déplacement du premier
personnage a sa propre piste, d'un asset distinct.

`Rebound` (recul d'une attaque annulée, issue #97) joue le geste du Novice par-dessus la garde. Référence : 16 images chez les 12
personnages (`Clang Recoil`), étirées sur la durée du recul : renversé jambe avant tendue (images 0 à 3), tassé (5 à 11), relevé.

## Correspondance état → piste (`DefaultR15`)

| État | Piste | Fondu | Vitesse de lecture |
|---|---|---|---|
| `Idle` | `Idle` (507766388) | 0,15 s | 1 |
| `Walk` | `Walk` (913402848) | 0,1 s | vitesse au sol / 6,2 |
| `Run` | `Run` (913376220) | 0,1 s | vitesse au sol / 11,3 |
| `Skid` | la marche ou la course en cours ; sinon `Run` | aucun ; sinon 0,1 s | vitesse au sol / celle de la piste |
| `JumpSquat`, `Jump` | `Jump` (507765000) | 0,05 s | 1 |
| `AirJump` | `AirJump` (même asset, piste à part) | 0,08 s | 0,6 |
| `Fall` | `Fall` (507767968) | 0,2 s | 1 |
| `FastFall` | `Fall` | 0,1 s | 1,8 |
| `Land` | `Idle` | 0,08 s | 1 |
| `Attack`, `AttackLand`, `Stunned` | `Idle` | 0,05 à 0,08 s | 1 |
| `AirAttack` | `Fall` | 0,05 s | 1 |
| `Tumble`, `TumbleFall` | `Fall` | 0,05 s | 1,6 |
| `Crash`, `Downed`, `GetUp`, `DownRoll`, `Tech`, `TechRoll` | `Idle` | 0,05 à 0,08 s | 1 |

Les six dernières lignes sont les états de combat (`Fighter.States`, issue #17) : la piste n'y sert que de fond. La
pose provisoire du coup, ou de l'état éjecté ou étourdi, tourne les articulations par-dessus
(`Client.PoseController`, cf. `docs/combat.md`) ; les articulations que la pose ne nomme pas gardent la piste.

- **Une piste (`clips`)** : `id` de l'asset ; `groundSpeed` si c'est une piste de déplacement ; `cycle` pour les
  pistes en phase entre elles.
- **Un état (`states`)** : `clip`, `fade`, `rate` ; `keepCycle` (la piste en cours continue si elle est de la même
  famille de cycles que `clip`) ; `restart` (entrer dans l'état relance la piste même si elle joue déjà) ; `leads`
  (pistes d'entrée par état d'origine : `clip`, `duration`, `fade`, `release`, `offset`, `continues`) ; `late` (suite de l'état passé
  `at` secondes : `clip`, `fade`) ; `backClip` (variante arrière,
  ci-dessous) ; `fadeFrom` (fondu vers la piste de
  l'état selon l'état d'origine) ; `minRate` (vitesse de lecture minimale propre à l'état).
- **Transitions :** `Client.AnimationController` retient l'état d'où vient le personnage et l'heure d'entrée dans
  l'état en cours, et les passe à `AnimationPlayback.next` (`from`, `elapsed`). Tant que `elapsed` est sous la
  `duration` d'une piste d'entrée, elle joue (vitesse 1) ; ensuite la piste de l'état prend le relais avec le fondu
  `release`. Le moteur ne connaît aucun état par son nom : tout est dans le jeu d'animations.
- **Variante arrière (`backClip`, issue #67) :** piste jouée à la place de `clip` quand le combattant entre dans l'état
  en se déplaçant dos à son regard, à au moins `AnimationConfig.BACKWARD_SPEED`. Le sens est lu à l'entrée
  (`AnimationPlayback.isBackward`) et gardé tant que l'état dure : dériver ensuite dans l'autre sens ne change pas la
  piste. Une piste d'entrée peut avoir la sienne (`leads`, demi-tour en course). Un saut sur place prend `clip`.
  Un jeu sans `backClip` joue la même piste dans les deux sens. Le sens
  est lu au premier tick simulé du déplacement (`MovementController.onTick`), pas à l'image : il ne dépend pas de la cadence
  d'affichage, et un coup qui recouvre le saut ne le change pas.
- **Mouvement à ne pas couper (`finish` d'une piste, `waits` d'un état) :** la montée d'un saut dure 34 ticks touche
  tenue, mais 16 quand elle est relâchée au mauvais moment, moins que le tour d'un salto (23). Coupé, le fondu vers la
  chute déroulerait le corps à l'envers. La chute attend donc que la piste ait joué `finish` secondes ; les autres états
  (coup, réception) la coupent toujours.
- Deux états qui désignent la même piste s'enchaînent sans la relancer (`JumpSquat` → `Jump`, `Fall` → `FastFall`),
  sauf si l'état d'arrivée porte `restart` (`JumpSquat` : un nouveau saut repart toujours du début).
- **Retour dans un déplacement déjà commencé :** un coup aérien court finit avant le sommet du saut (plus aucun du kit depuis l'issue #128 : 38 images au moins, pour une montée de 34). L'état redevient celui
  du saut, mais la piste n'est pas rejouée du début (un salto repartirait pour quelques images) : elle est reprise à l'âge du
  déplacement (`offset`, d'après `body.ticksInState` de la simulation, qui continue de compter pendant le coup).
- `AnimationPlayback.validate` liste les incohérences d'un jeu ; un test vérifie que chaque état de
  `Fighter.States` (mouvement et combat) a une animation dans chaque jeu du registre.

Choix faits avec les pistes par défaut (jeu `DefaultR15`, qui n'est plus celui d'aucun personnage) :

- **Demi-tour et freinage (`Skid`) :** aucune piste propre. La marche ou la course en cours continue, ralentie avec
  le personnage : pendant un demi-tour en course, la piste de course n'est ni relancée ni fondue (mesuré image par
  image : sa position de lecture avance sans saut, poids 1, vitesse de lecture de 2,14 à 0,40 puis 2,14). Si une
  autre piste joue (personnage sans temps d'atterrissage qui se pose avec de l'élan), le freinage prend la course
  ralentie plutôt que de laisser la chute ou le repos glisser au sol. Avec les stats de `Novice`, ce cas dure au plus
  3 ticks (50 ms) : depuis le réglage de l'inertie (issue #9), un saut garde son élan, et un atterrissage à plus de
  18 studs/s, direction relâchée, glisse encore plus vite que la marche après les 4 ticks d'atterrissage (calculé
  d'après les stats, non mesuré en jeu).
- **Préparation du saut :** la piste de saut commence par un accroupi (0,05 s) puis une extension ; la lancer dès
  `JumpSquat` (3 ticks, 50 ms) place l'accroupi sur la préparation et l'extension sur le décollage.
- **Saut en l'air :** pas de piste distincte dans les pistes par défaut. La piste de saut repart du début, lue à 0,6 :
  le corps reste tendu, bras le long du corps, pendant la montée, et les bras ne se lèvent qu'au sommet (au saut du
  sol, ils sont levés un quart de seconde après le décollage).
- **Atterrissage :** aucune piste par défaut ne convient ; `Land` (4 ticks) fond vers la pose de repos.
- **Chute rapide :** même piste que la chute, lue plus vite ; la différence se voit peu.

## Poses tenues

Principe tiré d'une référence du genre analysée image par image (30 images/s) : à chaque changement d'état, le
personnage arrive sur une **pose extrême dès la première image**, la **tient 4 à 9 images**, puis la relâche en 3 ou
4 ; le temps tenu vaut environ deux fois le temps du mouvement qui y mène. Un fondu linéaire de 3 à 6 images d'une
pose à l'autre, sans rien tenir entre les deux, se lit mou et sans liaison.

Application dans le jeu `Novice` :

- pose d'impact atteinte en 0,02 à 0,07 s (fondu d'entrée de 0 à 0,03 s, clé d'arrivée « out »), puis tenue avec une
  dérive de 2 à 3° pour qu'elle ne paraisse pas figée (freinage, réception, saut, départ de course) ;
- relâche par une piste d'entrée de l'état suivant (`RunStart`, `SkidRecover`, `LandRecover`) qui passe au-delà de la
  pose d'arrivée avant de s'y poser, plutôt que par un long fondu ;
- mouvement secondaire de la tête : elle suit avec 1 à 2 images de retard (6° en arrière au freinage, plongée de 12° de
  plus à la réception), puis revient en 0,1 s.

## Référence d'animation

Modèle animé fourni par l'utilisateur (156 pistes à 60 images/s, d'un jeu du genre sur Nintendo 64), gardé sur le poste
dans `references/etalon-animation/` (ignoré par git) : le fichier `.glb`, les scripts Blender qui le mesurent et le
convertissent (`scripts/`), et l'affichage de test (`affichage/`). À consulter avant d'animer un nouveau personnage.

- **Usage :** relever des durées, des poses tenues et des principes. Nos personnages et leurs animations restent
  originaux : ne copier ni le modèle ni ses pistes, ne rien en publier sur Roblox, ne pas l'ajouter au dépôt.
- **Le comparer en jeu :** copier `affichage/CalibrationModel.luau` et `affichage/CalibrationData/` dans
  `src/client/Debug/`, appeler `task.spawn(CalibrationModel.start)` parmi les outils de debug de `Main.client.luau`, et
  activer « Allow Mesh / Image APIs » (Experience Settings, Security). `N` l'échange avec le personnage. Ne pas commiter,
  et désactiver l'option ensuite. Il manque les coups vers le haut et le bas, la dash attack et le balayage.

Ce qu'il apprend :

| Point | Relevé |
|---|---|
| Course | cycle de 25 images, 4,8 pas par seconde, lu à vitesse fixe : **les pieds glissent** |
| Départ de course, freinage, demi-tour en course | 23, 23 et 22 images |
| Réception, préparation du saut | 7 images |
| Repos | boucle de 50 images |
| Saut | piste **différente vers l'avant et vers l'arrière**, au sol comme en l'air (40 et 100 images ; 60 et 90 en l'air) |

- **Saut selon la trajectoire :** apprécié par l'utilisateur, repris par `backClip`.
- **Cadence des jambes :** caler la vitesse de lecture sur la vitesse au sol supprime le glissement mais emballe les
  jambes. À 34,4 studs/s, la première course de `Novice` faisait 6,9 pas par seconde ; un modèle à petites foulées montait
  à 14 et faussait tout jugement sur la vitesse. Le glissement se voit moins qu'une cadence trop haute. Raccourcir l'appui
  règle les deux à la fois en course : 3 images au sol entre deux longs envols, 4,8 pas par seconde et pied qui ne glisse
  pas. En marche les deux pieds doivent toucher le sol ensemble (jambes en compas) : l'appui dure la moitié du cycle, le
  glissement est donc accepté, réduit par une foulée longue et un pied qui se déroule du talon à la pointe.

### Ce que les 12 ont en commun en déplacement

Relevé image par image des 14 pistes de déplacement des 12 personnages (2026-12-29), médianes ; détail, planches et exceptions
sur le poste dans `references/novice/releve-deplacements.md`.

| Point | Médiane | Repris dans `Novice` |
|---|---|---|
| Course : buste, rebond du bassin | 31°, 9 % de la hauteur | 32°, 11 % |
| Départ de course : buste | 58°, dont 43° dès l'image 2 | 58° à l'image 2 |
| Réception : sommet au plus bas | 55 % de la hauteur, à l'image 2 | à l'image 1 |
| Réception : tête, buste | 69°, 42° | 92°, 50° |
| Saut avant | aucune rotation chez 8 sur 12, buste à −13°, tenu environ la moitié de la piste | tenu 21 images sur 34 |
| Saut arrière au sol | rotation vers l'arrière chez 9 sur 12 | un tour |
| Saut en l'air | rotation chez 9 sur 11 vers l'avant, 9 sur 12 vers l'arrière ; un seul tourne à l'envers | un tour, dans le sens du déplacement |
| Chute | boucle de 8 images, buste 11°, tête 24° | 16 images, 9° et 24° |

### Ce que les 12 ont en commun dans les coups

Relevé image par image des 16 pistes d'attaque des 12 personnages (2026-12-29), médianes ; détail, planches et choix par coup
sur le poste dans `references/novice/releve-attaques.md`.

| Point | Médiane | Repris dans `Novice` |
|---|---|---|
| Premier jab : image de frappe, part du retour | 3,5 sur 20, 72 % | frappe au tick 2 sur 17, 82 % (durées du personnage moyen, issue #128) |
| Tilts : frappe, tenue | image 8, 3 à 6 images | tenue pendant toute la fenêtre active (7 à 12 ticks), puis retour long |
| Smash avant : armé, frappe, retour | 10, 16, 57 % de la piste | armé tenu 6 ticks, frappe au tick 16, 62 % (durées du personnage moyen, issue #128) |
| Smash haut | le corps quitte le sol chez 7 sur 11 (un modèle illisible) | décolle de 0,9 stud, retour de 44 ticks dont une vingtaine plié en deux |
| Passage de l'armé à la frappe | 1 ou 2 images, jamais interpolé mollement | 1 tick, 2 pour les smashes et le Coup d'élan ; le Coup de bélier en prend 3 |
| Membre qui frappe | grossi pour au moins un coup chez 11 sur 12, jusqu'à ×6 | allongé de 0,45 stud au plus, et le corps plonge (`docs/combat.md`, « Le geste de chaque coup ») |

### Les 12 personnages du jeu de référence

Fournis par l'utilisateur le 2026-12-29, gardés sur le poste dans `references/personnages-n64/` du checkout principal
(ignoré par git), avec les mêmes règles d'usage que ci-dessus. Commencer par son `README.md` : gabarits comparés, durées des
pistes communes (médiane, écart, valeur par personnage) et ce qu'on en retient. `pistes.md` liste toutes les pistes, coups
spéciaux compris ; `scripts/` refait les mesures.

- **Durées communes aux 12 :** demi-tour 12 images, garde levée 4, coups subis 12 et 24, relevés au sol 26 et 40. À
  partager entre nos personnages.
- **Durées propres à chacun :** course de 12 à 30 images par cycle, smash avant de 40 à 62, premier jab de 18 à 34.
- Une durée de piste n'est pas celle du coup en jeu : fenêtres de frappe et déplacements sont absents des fichiers.

## Fabriquer et publier les pistes originales

Les pistes du jeu `Novice` sont fabriquées par code, pas dans l'éditeur d'animation : `lune run
tools/build-animations.luau Novice` écrit une KeyframeSequence par piste dans `assets/animations/Novice/<piste>.rbxm`
(Git LFS). Chaque piste est une fonction du temps qui rend une pose (`tools/animations/Novice.luau`), échantillonnée
de 30 à 60 fois par seconde en images clés linéaires. Les conventions des poses (clés, signes des angles) sont en tête
de `tools/animations/Builder.luau`.

- **Pieds au sol en cinématique inverse :** les pistes au sol (`legs = "ik"`) donnent la position de chaque cheville
  (avance, hauteur du point le plus bas du pied, inclinaison du pied) ; hanche, genou et cheville en découlent, avec
  les longueurs du rig relevées dans Studio (`tools/animations/Rig.luau`). Un pied posé reste immobile quand le bassin
  rebondit (repos, réception), et recule à vitesse constante pendant tout l'appui en marche et en course. L'outil imprime
  ce recul, la cadence et le glissement à la `groundSpeed` du jeu.
- **Allonge :** l'outil échoue si une cheville est hors d'atteinte (jambe tendue à plus de 99,9 %).
- **Voir sans Studio :** trois outils à la suite, à relancer après chaque retouche (seules les poses nouvelles sont
  rendues). `tools/preview-animations.luau` exporte les pistes, les poses provisoires de combat sur leur fond, et un
  enchaînement joué par la vraie simulation, le vrai choix de piste et les fondus ; `tools/blender/preview_novice.py` rend
  le R15 en blocs de profil ; `tools/preview-montage.py` monte planches, silhouettes et vidéos avant / après. Pour
  comparer, exporter aussi l'ancienne version, tirée de `git show` dans un dossier à part (sources et jeu). Donner à
  Blender des chemins absolus : il résout un chemin relatif depuis la racine du disque. Sous Lune, ne pas se servir de
  `CFrame.lookAt` : hors des axes, il rend une orientation en miroir (vérifié) ; passer par `CFrame.Angles`.
- **Publier :** `open_cloud_invoke` du MCP Studio, `POST /assets/v1/assets` (`assetType` `Animation`, fichier `.rbxm`
  en `model/x-rbxm`, créateur = propriétaire de l'expérience), puis lire l'opération pour l'id. Il faut les scopes
  `asset:read` et `asset:write`, et le dossier du fichier dans les dossiers d'envoi approuvés (Assistant Settings →
  MCP Permissions). Republier une piste modifiée : `PATCH` de l'asset existant (nouvelle révision) plutôt qu'un
  nouvel asset, pour garder l'id.
- **Vérifier sans publier :** synchroniser le `.rbxm` dans Studio (par exemple une entrée temporaire de
  `default.project.json` vers `ServerStorage`, à ne pas commiter), puis
  `KeyframeSequenceProvider:RegisterKeyframeSequence` et `Animator:StepAnimations` sur un rig de la même description
  en mode Edit.

## Vitesse de lecture et glissement des pieds

Une piste de déplacement porte `groundSpeed` : la vitesse au sol (studs/s) à laquelle elle est lue à vitesse 1. Égale au
recul du pied d'appui, les pieds ne glissent pas ; plus haute, ils glissent et les jambes tournent moins vite. La vitesse
de lecture vaut `vitesse au sol / groundSpeed`, bornée par `minRate` et
`maxRate` du jeu (0,4 à 3) : à l'arrêt contre un mur ou avec un stick à peine incliné, les jambes bougent au ralenti
au lieu de se figer.

Le recul du pied d'appui se mesure **au milieu de l'appui** (pied à l'aplomb du corps), là où un glissement se voit le
plus. Sur les pistes par défaut, le pied recule moins vite au posé et au lever : aucune vitesse de lecture
n'annule le glissement sur tout l'appui.

| Piste | Durée du cycle | Recul du pied au milieu de l'appui, lecture à 1 | Lecture à la vitesse du personnage |
|---|---|---|---|
| `DefaultR15` `Walk` | 0,625 s | 6,2 studs/s (3,9 studs par cycle) | 10 studs/s : × 1,61, 5,2 pas par seconde |
| `DefaultR15` `Run` | 0,625 s | 11,3 studs/s (7,1 studs par cycle) | 24 studs/s : × 2,12, 6,8 pas par seconde |
| `Novice` `Walk` avant le 2026-12-29 | 0,4 s | 8,5 studs/s (appui la moitié du cycle) | 18,77 studs/s : × 2,21, 11 pas par seconde, glissement 0 % |
| `Novice` `Run` avant le 2026-12-29 | 0,417 s | 24 studs/s (appui 18 % du cycle) | 34,41 studs/s : × 1,43, 6,9 pas par seconde, glissement 0 % |
| `Novice` `Walk` | 0,45 s | 12,6 studs/s (appui 52 % du cycle) | 16,75 studs/s : × 1, 4,4 pas par seconde, glissement 25 % |
| `Novice` `Run` | 0,417 s | 34,4 studs/s (appui 13 % du cycle, 3 images) | 30,71 studs/s : × 0,89, 4,3 pas par seconde, glissement 0 % |

Les quatre lignes `Novice` sont calculées par `tools/build-animations.luau` et les vitesses du personnage, celles du moment pour les
deux lignes d'avant.

**Depuis l'échelle exacte (issue #113)**, le personnage court 11 % moins vite, avec les mêmes pistes. Course : son `groundSpeed` reste le
recul du pied de la piste (34,41), elle est donc lue à × 0,89 et le pied ne glisse pas. Marche : son `groundSpeed` suit la vitesse du
personnage, la cadence validée reste la même et le pied glisse moins (25 % au lieu de 33). Une piste de course refaite pour 30,7 studs/s
retrouverait les 4,8 pas par seconde.

Dans chaque jeu, les deux cycles posent le même pied au même instant (`DefaultR15` : pied gauche à 0,125 s ;
`Novice` : pied gauche au début du cycle, pied droit à la moitié) : ils partagent `cycle = "Stride"`, et passer de
l'un à l'autre reprend le cycle où il en était (`syncPhase`). Les jambes du
R15 en blocs (1,75 stud) limitent l'avance d'un pied posé à 1,9 stud, bassin fléchi.

## Remplacer une piste, ajouter un jeu

- **Remplacer une piste :** changer son `id` dans le jeu (`src/shared/Animations/`). Pour une piste de déplacement,
  mesurer ensuite sa vitesse au sol : activer la sonde, marcher ou courir quelques secondes, et lire la « vitesse
  naturelle » qu'elle écrit (relevés à vitesse constante, pas celui du départ). La reporter dans `groundSpeed` annule le
  glissement ; une valeur plus haute l'accepte pour ralentir les jambes (« Cadence des jambes »).
- **Donner sa piste à un état** (atterrissage, freinage, saut en l'air) : ajouter la piste dans `clips` et la nommer
  dans `states`. Rien d'autre à toucher.
- **Jeu propre à un personnage :** un module dans `src/shared/Animations/`, une ligne dans `Animations/init.luau`, et
  `animationSet` dans la table du personnage.
- Le bouclage et la durée viennent de l'asset : une piste de saut ou d'atterrissage se publie non bouclée, une piste
  de repos, de marche ou de chute bouclée. Une piste non bouclée qui arrive au bout est figée sur sa dernière pose
  tant que l'état dure.
- L'asset doit appartenir au créateur de l'expérience (ou à Roblox), sinon il ne se charge pas.

## Vérifier en jeu

Sonde (Studio seulement) : mettre l'attribut `AnimationProbe` de `Workspace` à vrai (DataModel **Server**, il est
répliqué). `Client.Debug.AnimationProbe` écrit chaque seconde de marche ou de course : la piste et sa vitesse de
lecture, la vitesse au sol, le recul du pied d'appui (sur tout l'appui et au milieu de l'appui), le glissement
(vitesse au sol moins recul) et la vitesse naturelle de la piste. Un pied est en appui quand son point le plus bas est
à moins de 0,08 stud du sol et qu'il recule sous le corps.

Pistes vues par le serveur : `Animator:GetPlayingAnimationTracks()` sur le personnage, DataModel **Server**.

### Mesures en jeu

Playtest Studio du 2026-12-06 (clavier simulé par le MCP), personnage `Novice`.

| Mesure | Avant (pose fixe) | Après |
|---|---|---|
| Marche à 10,0 studs/s, glissement au milieu de l'appui | 10,0 studs/s (pieds immobiles) | 0,0 à +0,1 studs/s (0 à 1 %) |
| Marche, glissement moyen sur tout l'appui | 10,0 studs/s | +1,2 à +1,5 studs/s (12 à 15 %) |
| Course à 24,0 studs/s, glissement au milieu de l'appui | 24,0 studs/s (pieds immobiles) | +0,2 à +0,3 studs/s (1 %) |
| Course, glissement moyen sur tout l'appui | 24,0 studs/s | +3,0 à +3,3 studs/s (13 %) |
| Hauteur de la racine vue du serveur, en déplacement au sol | 3,0000 | 3,0000 sur 992 images |
| Écart au plan de combat vu du serveur | 0,0000 stud | 0,0000 stud |

Pistes du jeu `Novice` refaites, playtest Studio du 2026-12-29 (clavier simulé), aux vitesses d'avant l'issue #113 :

| Mesure | En jeu |
|---|---|
| Course à 34,4 studs/s | lue à × 1,00 (4,8 pas par seconde) ; pied à plat : recul 33,7 (2 % de glissement) ; sonde au milieu de l'appui : 1 à 13 % |
| Marche à 18,8 studs/s | lue à × 1,00 (4,4 pas par seconde) ; milieu de l'appui : recul 12,4 (34 % de glissement) |
| Demi-tour, dans les deux sens | `Skid` → `TurnRun` (0,24 à 0,26 s) → `Run`, client et serveur |
| Freinage repris dans le même sens | `Skid` → `RunStart` → `Run` |
| Saut arrière, double saut arrière | `JumpBack`, `AirJumpBack`, regard gardé ; vers l'avant `Jump`, `AirJump` |
| Coup aérien fini en montée | `JumpBack` reprise à 0,53 s, tour déjà fini |
| Saut arrière écourté (montée de 0,26 s) | `JumpBack` continue 0,10 s dans la chute, puis `Fall` |
| Poses, 13 instants de 13 pistes comparés à l'aperçu sans Studio | 0,05 stud d'écart au plus, 0,16 sur `RunStart` |

L'appui de la course ne dure que 3 images : la sonde y mêle les images où le pied commence à se lever, d'où son
glissement plus fort que celui du pied à plat.

Mesures des **anciennes** pistes, playtest Studio du
2026-12-07 (sonde, clavier simulé), relevés à vitesse constante :

| Mesure | `DefaultR15` | `Novice` |
|---|---|---|
| Course à 24 studs/s, glissement au milieu de l'appui | +0,2 à +0,3 studs/s (1 %) | −0,0 à +0,0 studs/s (0 %), vitesse naturelle 23,95 à 24,00 ; après le buste penché à 27° (2026-12-07, 3 relevés) : +0,2 à +0,5 (1 à 2 %), vitesse naturelle 23,5 à 23,8 |
| Course, glissement moyen sur tout l'appui | +3,0 à +3,3 studs/s (13 %) | +3,2 à +3,8 studs/s (13 à 16 %) ; après : +2,2 à +2,6 (9 à 11 %) |
| Marche à 10 studs/s, glissement au milieu de l'appui | 0,0 à +0,1 studs/s (0 à 1 %) | −0,0 studs/s (0 %), vitesse naturelle 8,50 |
| Marche, glissement moyen sur tout l'appui | +1,2 à +1,5 studs/s (12 à 15 %) | +0,5 à +0,7 studs/s (5 à 7 %) |
| Hauteur de la racine (`RootHeight`), `HipHeight` | 3, 2 | 3, 2 (inchangées : le skin n'ajoute que des pièces sans masse) |

Le glissement « sur tout l'appui » de la course vient des images où la sonde compte le pied comme posé alors qu'il
quitte le sol ou s'y pose (pied à moins de 0,08 stud du sol qui recule) : pendant l'appui proprement dit, le recul est
constant. Piste jouée par état, relevée côté serveur : `Idle`, `Run`, `Skid` (aussi au demi-tour, puis retour à
`Run`), `Jump`, `AirJump`, `Fall`, `FastFall`, `Land` ; `Fall` × 1,6 à l'éjection, × 0,5 accroché au rebord. Avec les
pistes d'entrée, côté serveur : `Idle` → `RunStart` (0,15 à 0,22 s) → `Run` ; `Skid` → `SkidRecover` (0,15 s) →
`Idle` ; demi-tour `Skid` → `RunStart` → `Run` ; `Land` → `RunStart` (direction tenue) ou `LandRecover` (0,17 s) →
`Idle`. Les relevés de la sonde qui couvrent le départ de course (vitesse au sol de 21,8) ne comptent pas : la piste
d'entrée n'est pas un cycle.

Ces glissements sont ceux des valeurs retenues (`groundSpeed` de 6,2 et 11,3). La vitesse naturelle relevée varie
d'une seconde à l'autre (course : 11,14 à 11,50 sur dix relevés à vitesse constante, moyenne 11,3 ; marche : 6,12 à
6,24) : un essai écarté à 11,2 donnait pour la course de −0,6 à +0,1 stud/s. En dessous de 3 %, un écart tient à la
mesure, pas au réglage.

Piste jouée par état, relevée image par image côté client et côté serveur (mêmes pistes, mêmes vitesses de lecture,
10 à 70 ms d'écart) : `Idle`, `Walk` × 1,6, `Run` × 2,1, `Skid` (piste de course ralentie), `Jump`, `AirJump`,
`Fall`, `FastFall` (× 1,8), `Land`. Non vérifié en jeu : un deuxième joueur réel (la réplication est constatée sur
le serveur, pas sur l'écran d'un autre client).

## Pièges

- **Le script `Animate` de Roblox doit être remplacé, pas supprimé après coup.** Chargé avec le personnage, il joue
  ses propres pistes (repos, marche…) par-dessus celles du jeu. Un script du même nom dans `StarterCharacterScripts`
  empêche Roblox d'ajouter le sien : c'est le rôle du script vide `src/character/Animate.client.luau`. Le détruire
  depuis le serveur après le chargement arriverait trop tard : le client l'a déjà lancé, et ses pistes continuent.
  Roblox range quand même dans ce script deux valeurs (`mood`, `ScaleDampeningPercent`) et joue une piste
  d'expression du visage (`Animation1`, priorité `Idle`) : elle n'anime aucun membre.
- **L'`Animator` ne déplace pas la racine.** Les pistes R15 animent l'articulation `Root` (bassin par rapport au
  `HumanoidRootPart`), et le `HumanoidRootPart` est la pièce racine de l'assemblage : le bassin monte et descend, la
  racine ne bouge pas. Vu du serveur, sa hauteur reste à 3,0000 pendant la marche et la course.
- **Même priorité pour toutes les pistes.** Les assets par défaut ne sont pas au même niveau (`Fall` est en `Action`,
  les autres en `Core`). `AnimationController` les met toutes en `Movement` (répliqué) : un fondu entre deux pistes
  est alors un vrai mélange des poses.
- **Deux pistes du même asset ne sont qu'une pour la réplication.** Dans `DefaultR15`, `Jump` et `AirJump` partagent
  leur asset : le client du joueur fond l'une dans l'autre, mais le serveur n'en voit qu'une, qui repart du début sans
  fondu (mesuré). Le jeu `Novice` donne un asset distinct à chaque piste (vérifié par un test).
- **Rojo modifie une KeyframeSequence sur place.** Après une nouvelle fabrication, l'instance synchronisée reste la
  même : un id temporaire déjà obtenu par `RegisterKeyframeSequence` joue l'ancienne version. Réenregistrer après
  chaque fabrication. Le premier `LoadAnimation` d'un id tout juste enregistré (ou d'un asset pas encore en cache)
  rend une piste de longueur 0 : relancer la pose à l'appel suivant.
- **Coude plié sur le R15 en blocs :** bras et avant-bras font 1 stud d'épaisseur et le coude est dans les blocs ; au
  delà de 70 à 90°, l'avant-bras disparaît dans le haut du bras, et le bras se lit comme un seul bloc. Les poses
  originales plient peu les coudes, et la manche colore aussi l'avant-bras (`docs/movement.md`, « Rig »).
- **Bras levé et coude plié :** un coude positif replie l'avant-bras « vers l'avant » du bras ; bras levé au-dessus de
  la tête, la main passe derrière la tête. Bras levés : coude proche de 0.
- **`Land` est plus long que l'état :** la piste dure 0,1 s, l'état 4 ticks ; elle est figée (`HOLD_MARGIN`) puis le
  repos fond par-dessus.
- **`Looped` ne se réplique pas** quand un script le règle : le bouclage se fixe dans l'asset. Le jeu d'animations
  ne porte donc pas ce réglage.
- **Régler la position de lecture juste après `Play` se réplique** (constaté sur le passage marche → course : la
  piste de course démarre à la même position chez le serveur). C'est ce qui garde les cycles en phase.
- **Chaque `AdjustSpeed` est répliqué :** `AnimationController` ne réajuste la vitesse de lecture que si elle change
  de plus de 0,02.
- **Dernière pose d'une piste non bouclée :** la piste est figée (`AdjustSpeed(0)`) `HOLD_MARGIN` (0,15 s) avant sa
  fin, large devant le délai de réplication, sinon elle serait déjà finie chez les autres joueurs quand l'ordre leur
  arrive. Une piste non bouclée plus courte que `HOLD_MARGIN` reste donc figée sur sa **première** image : c'était le
  cas de la réception, du freinage et de la préparation du saut dans la première version du jeu `Novice`.
  `tools/build-animations.luau` ajoute à chaque piste non bouclée une fin tenue de 0,2 s (`Builder.HOLD_TAIL`),
  pour que la pose figée soit la dernière.
- **Deux sauts en l'air d'affilée ne relanceraient pas la piste :** l'état reste `AirJump`, rien ne signale le
  second saut à l'animation. Sans effet tant que les personnages n'ont qu'un saut en l'air ; au-delà, le mouvement
  devra exposer un compteur de sauts.
- **Ordre dans l'image :** `AnimationController` lit la vitesse sur la racine ; il doit rester après
  `MovementController` (priorités `Input + 1` puis `Input + 2`), sinon il lit la vitesse de l'image précédente.
- **Les attributs `MoveState` et `Facing` ne sont pas répliqués :** un script serveur ne peut pas en déduire
  l'animation, il lit les pistes de l'`Animator`.
- **Mesurer une piste sans playtest :** `Animator:StepAnimations` (ligne de commande ou plugin seulement) avance les
  pistes d'un rig placé dans un `WorldModel` hors de la place ; c'est ainsi que les cycles ont été relevés une
  première fois (durées, bouclage, pied d'appui). Les valeurs retenues sont celles de la sonde en jeu.
- **Clavier simulé par le MCP :** l'appui provoque parfois une image longue, pendant laquelle plusieurs ticks sont
  simulés d'un coup ; un état court (`JumpSquat`, `Skid`) peut alors ne durer qu'une image affichée. Refaire la
  mesure plutôt que conclure à un état manquant.

## Limites des pistes par défaut

Réglées par le jeu `Novice` : pose d'atterrissage et de freinage, saut en l'air et chute rapide distincts, pied posé
à vitesse constante, foulée de course plus longue (4,8 pas par seconde à 24 studs/s au lieu de 6,8). Reste pour les
lot 3 de l'issue #12 : les spéciaux, la défense et l'éjection (poses provisoires).
