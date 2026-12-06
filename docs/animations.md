# Animations

Animations des combattants : correspondance entre les états du mouvement et les pistes, vitesse de lecture, réplication,
mesures et pièges. Les pistes actuelles sont **provisoires** (pistes R15 par défaut de Roblox) ; les animations
originales les remplaceront en changeant des données, pas la logique.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.Animations` | Registre des jeux d'animations ; un personnage désigne le sien par `animationSet` |
| `Shared.Animations.DefaultR15` | Le jeu provisoire : pistes par défaut de Roblox et correspondance état → piste |
| `Shared.AnimationPlayback` | Logique pure : état + vitesse au sol + jeu → piste, vitesse de lecture, fondu |
| `Shared.AnimationConfig` | Réglages communs de la lecture : priorité des pistes, seuils techniques |
| `Client.AnimationController` | Applique ce choix à l'`Animator` du personnage du joueur local, à chaque image |
| `src/character/Animate.client.luau` | Script vide qui remplace le script `Animate` de Roblox (voir les pièges) |
| `Client.Debug.AnimationProbe` | Sonde Studio : glissement des pieds en marche et en course |

`AnimationController` tourne dans un `BindToRenderStep` de priorité `Input + 2`, juste après `MovementController` :
il lit l'attribut `MoveState` du personnage et la vitesse horizontale que le contrôleur vient de poser sur la racine,
demande à `AnimationPlayback.next` quoi jouer, puis change de piste (fondu croisé) ou ajuste la vitesse de lecture.
Il ne touche ni à la position ni à l'orientation : le demi-tour affiché reste celui de `MovementController`.

Seul le client du joueur joue ses pistes ; l'`Animator` (créé par le serveur avec le personnage) les réplique au
serveur et aux autres joueurs.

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
| `Tumble` | `Fall` | 0,05 s | 1,6 |

Les cinq dernières lignes sont les états de combat (`Fighter.States`, issue #17) : la piste n'y sert que de fond. La
pose provisoire du coup, ou de l'état éjecté ou étourdi, tourne les articulations par-dessus
(`Client.PoseController`, cf. `docs/combat.md`) ; les articulations que la pose ne nomme pas gardent la piste.

- **Une piste (`clips`)** : `id` de l'asset ; `groundSpeed` si c'est une piste de déplacement ; `cycle` pour les
  pistes en phase entre elles.
- **Un état (`states`)** : `clip`, `fade`, `rate` ; `keepCycle` (la piste en cours continue si elle est de la même
  famille de cycles que `clip`) ; `restart` (entrer dans l'état relance la piste même si elle joue déjà).
- Deux états qui désignent la même piste s'enchaînent sans la relancer (`JumpSquat` → `Jump`, `Fall` → `FastFall`),
  sauf si l'état d'arrivée porte `restart` (`JumpSquat` : un nouveau saut repart toujours du début).
- `AnimationPlayback.validate` liste les incohérences d'un jeu ; un test vérifie que chaque état de
  `Fighter.States` (mouvement et combat) a une animation dans chaque jeu du registre.

Choix faits avec les pistes par défaut :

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

## Vitesse de lecture et glissement des pieds

Une piste de déplacement porte `groundSpeed` : la vitesse au sol (studs/s) à laquelle le pied d'appui ne glisse pas
quand la piste est lue à vitesse 1. La vitesse de lecture vaut `vitesse au sol / groundSpeed`, bornée par `minRate` et
`maxRate` du jeu (0,4 à 3) : à l'arrêt contre un mur ou avec un stick à peine incliné, les jambes bougent au ralenti
au lieu de se figer.

`groundSpeed` est le recul du pied d'appui **au milieu de l'appui** (pied à l'aplomb du corps), là où un glissement se
voit le plus. Sur les pistes par défaut, le pied recule moins vite au posé et au lever : aucune vitesse de lecture
n'annule le glissement sur tout l'appui.

| Piste | Durée du cycle | Recul du pied au milieu de l'appui, lecture à 1 | Lecture à la vitesse du personnage |
|---|---|---|---|
| `Walk` | 0,625 s | 6,2 studs/s (3,9 studs par cycle) | 10 studs/s : × 1,61, 5,2 pas par seconde |
| `Run` | 0,625 s | 11,3 studs/s (7,1 studs par cycle) | 24 studs/s : × 2,12, 6,8 pas par seconde |

Les deux cycles posent le même pied au même instant (pied gauche à 0,125 s, pied droit vers 0,44 s) : ils partagent
`cycle = "Stride"`, et passer de l'un à l'autre reprend le cycle où il en était (`syncPhase`).

## Remplacer une piste, ajouter un jeu

- **Remplacer une piste :** changer son `id` dans le jeu (`src/shared/Animations/`). Pour une piste de déplacement,
  mesurer ensuite sa vitesse au sol : activer la sonde, marcher ou courir quelques secondes, et reporter dans
  `groundSpeed` la « vitesse naturelle » qu'elle écrit (prendre les relevés à vitesse constante, pas celui du départ).
  Relancer : le glissement au milieu de l'appui doit tomber sous 2 %.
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
- **Deux pistes du même asset ne sont qu'une pour la réplication.** `Jump` et `AirJump` partagent leur asset : le
  client du joueur fond l'une dans l'autre, mais le serveur n'en voit qu'une, qui repart du début sans fondu
  (mesuré). Les autres joueurs voient donc le saut en l'air repartir, avec une coupe franche. Une piste originale
  pour le saut en l'air supprime la différence.
- **`Looped` ne se réplique pas** quand un script le règle : le bouclage se fixe dans l'asset. Le jeu d'animations
  ne porte donc pas ce réglage.
- **Régler la position de lecture juste après `Play` se réplique** (constaté sur le passage marche → course : la
  piste de course démarre à la même position chez le serveur). C'est ce qui garde les cycles en phase.
- **Chaque `AdjustSpeed` est répliqué :** `AnimationController` ne réajuste la vitesse de lecture que si elle change
  de plus de 0,02.
- **Dernière pose d'une piste non bouclée :** la piste est figée (`AdjustSpeed(0)`) `HOLD_MARGIN` avant sa fin, large
  devant le délai de réplication, sinon elle serait déjà finie chez les autres joueurs quand l'ordre leur arrive.
  Aucune piste n'atteint sa fin aujourd'hui (le saut dure 1,08 s, la montée 0,5 s) : ce maintien n'est vérifié ni
  en jeu ni en réplication.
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

À reprendre avec les animations originales (issue à part) : pas de pose d'atterrissage ni de freinage, saut en l'air
et chute rapide peu distincts, pieds qui ralentissent au posé et au lever en marche comme en course, et une foulée
courte qui impose près de 7 pas par seconde à 24 studs/s.
