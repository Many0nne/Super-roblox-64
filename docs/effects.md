# Effets visuels

Poussière des déplacements (issue #58), éclats des coups, traînée des éjections et perte de vie (issue #68), tremblement de l'image (issue #120) : style,
architecture, déclenchement, réseau, réglages, vérification et pièges. Effets fabriqués pour ce jeu : des pièces de
Roblox, aucune texture, aucun effet repris d'ailleurs.

## Style

Tout est fait de **blocs**, comme les personnages : ils jaillissent, s'écartent et rétrécissent jusqu'à rien (jamais de
fondu en transparence).

| Effet | Quand | Ce qu'on voit | Durée |
|---|---|---|---|
| `RunStart` | Premier tick de chaque départ, demi-tour compris (un demi-tour simple ne lève rien) | Paquet crème chassé derrière le pied, plus quelques miettes | 0,20 à 0,38 s |
| `Brake` | Course relâchée | Poussière poussée devant le pied | 0,19 à 0,31 s |
| `Turn` | Premier tick du demi-tour de course ; un `RunStart` s'y ajoute quand le regard se retourne (17e tick) | Comme le freinage, plus fourni | 0,20 à 0,36 s |
| `Land` | Réception, fin d'une éjection comprise | Une gerbe de chaque côté, selon la vitesse de chute | 0,17 à 0,29 s |
| `AirJump` | Saut en l'air | Une dalle claire apparaît sous les pieds et casse en deux | 0,25 à 0,36 s |
| `Strike` | Coup porté, projection, petit coup | Étoile de lames, losange blanc au point touché, débris dans le sens de l'éjection ; jaune puis orange et rouge, avec un cadre qui s'ouvre, à partir de la force 0,5 | 0,13 à 0,50 s |
| `Block` | Coup bloqué | Cadre **carré bleu** qui s'ouvre, sans étoile, éclats renvoyés vers l'attaquant | 0,10 à 0,32 s |
| `Clash` | Deux attaques qui se croisent (issue #97) | Éclat **blanc sans direction** devant les combattants : losange, huit lames courtes, miettes tout autour. Taille 1 à 10 dégâts annulés, −0,05 par point en dessous, +0,15 au-dessus (0,65 pour un Direct, 2,2 pour un Coup de bélier) | 0,16 à 0,34 s |
| `Trail` | Éjecté à plus de 37,7 studs/s (54 unités par image) | Une bouffée tous les 2 studs, avec des braises dès la force 0,5 | 0,16 à 0,46 s |
| `KnockOut` | Sortie des limites | Le combattant éclate en blocs **à sa couleur**, du bord de l'écran vers l'intérieur | 0,26 à 1,15 s |

Repères tirés des planches de référence (`references/mario-ref`, moment, durée et taille seulement) : le nuage est
presque plein dès la première image, reste où il est né, dure 5 à 6 images à 30 images/s, monte à 35 à 50 % de la
hauteur du personnage et s'étale sur près d'une hauteur.

L'étoile est **derrière** les combattants (z = -1,8) : leurs silhouettes restent lisibles pendant l'arrêt sur image.
Une explosion (fusée, bombe) a déjà son effet (`Client.SpecialDisplay`) : elle n'ajoute que `Block` si elle est bloquée.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.EffectsConfig` | Tous les réglages : couches de chaque effet (`RECIPES`), seuils, réseau, plafond de blocs |
| `Shared.EffectEvents` | Pur : effets de déplacement déduits de deux états de la simulation, force et point d'un coup, contrôle et débit des annonces |
| `Shared.EffectMotion` | Pur : tirage des blocs d'un effet, puis position, rotation et taille à un âge donné |
| `Client.EffectsController` | Réserve de pièces, dessin à chaque image, traînées, branchement sur la simulation locale et sur le réseau |
| `Server.EffectsService` | Annonce coups et pertes de vie, contrôle et relaie les effets de déplacement |

La simulation ne sait rien des effets : `EffectEvents.motion(précédent, suivant)` compare deux états. Un effet se
règle en données : une couche = un lot de blocs (nombre, taille, angle, vitesse, durée, couleurs), les champs `…Gain`
s'ajoutant à force 1. Une force va de 0 à 1 : vitesse d'éjection de 13,4 à 93,5 studs/s pour un coup (Direct à 0 % :
0 ; Coup d'élan à 50 % : 0,65 ; Frappe lourde à 50 % : 1), vitesse de chute de 17,9 à 48,9 studs/s pour une réception. Ces seuils
sont écrits dans les unités de la référence, comme l'éjection et la chute (`Shared.ReferenceScale`).

**Nombre borné :** `MAX_PARTS` (240) pièces au plus, créées à la demande puis réutilisées ; au-delà, le plus ancien bloc
est repris. Relevé en jeu : 47 blocs au plus pour une perte de vie.

## Tremblement

Règles de Super Smash Bros. (Nintendo 64), relevées dans `efmanager.c`, `gmcamera.c` et les scripts de mouvement ; valeurs dans `Shared.QuakeConfig`,
calcul pur dans `Shared.Quake`, ajout à la caméra dans `CameraController.quake`. **Un coup ordinaire ne fait jamais trembler, même fort.**

| Force | Déclencheur | Durée | Premier sommet (vertical) | Décroissance |
|---|---|---|---|---|
| 0 | coup vers le bas qui fait rebondir une cible au sol (`Ejection.bounces`) | 18 images | 27 unités (0,31 stud) | aucune : de +27 à −21 jusqu'au bout |
| 1 | corps qui s'écrase au sol, projection à son départ | 30 images | 96 (1,12 stud) | la moitié au 3e sommet, moins d'un tiers à partir du 4e ; horizontal jusqu'à 49 |
| 2 | sortie par un côté ou par le bas, bouclier brisé | 30 images | 160 (1,87 stud) | comme la force 1 ; horizontal jusqu'à 98 |

- **Aucun de nos coups ne déclenche la force 0 pour l'instant** : le seul qui frappe vers le bas (Talon plongeant) a une force fixe trop faible pour mettre
  à terre une cible au sol.
- **Courbe** : un point toutes les 2 images, en ligne droite entre deux. Au tick près, elle ne dépend pas de la cadence d'affichage.
- **Taille** : fixe dans le monde jusqu'à une distance de 6 500 unités (un cadre de 52 studs de haut), puis fixe à l'écran. Au plus serré, la force 2
  déplace l'image de 9 % de sa hauteur, 3,6 % à 52 studs et au-delà, sur téléphone comme sur grand écran.
- **Plusieurs à la fois** : ils ne s'ajoutent pas. Le plus fort l'emporte, le dernier à force égale.
- **Sortie par le haut : aucun.** Là-bas, cinq fois sur six, le combattant s'éloigne dans le ciel sans secouer l'image ; notre sortie par le haut n'a pas
  encore cet effet (issue #150).
- **Réduction des mouvements** : si le joueur l'a demandée à Roblox (`GuiService.ReducedMotionEnabled`), rien ne tremble.
- **Relevé en jeu** (Studio, 2026-12-31), premier sommet au plus haut d'une image affichée : projection 1,12 stud, écrasement 1,08 et 1,11, bouclier brisé
  1,84, sorties 1,66 à 1,85, et 2,01 à 2,06 avec un cadre de 58 studs. Rien sur trois Directs, ni par le haut. Sur un petit téléphone simulé (705 × 338),
  la scène reste lisible. **Non vérifié en jeu :** la réduction des mouvements, et l'effet sur un vrai téléphone.
- **Pas repris** : coups propres à certains personnages (tarte de Donkey Kong, vol de Fox, coup de poing de Captain Falcon), choc contre un mur (issue
  #106), seconde secousse quand un corps au bouclier brisé retombe : ici, il reste au sol.
- Dans la référence, seules les projections avant et arrière existent ; les nôtres vers le haut et le bas tremblent pareil.

## Qui voit quoi

`MoveState` n'est pas répliqué (`docs/movement.md`) : les autres clients ne peuvent pas déduire la poussière d'un joueur.

| Effet | Client concerné | Autres clients |
|---|---|---|
| Déplacement d'un joueur | Tout de suite, d'après sa simulation | Annoncé au serveur (`MotionEffects`, `UnreliableRemoteEvent`), qui contrôle et relaie |
| Déplacement du mannequin | | Même fonction, appelée par le serveur qui le simule |
| Coup d'un joueur | L'attaquant : au tick où il touche, sans attendre le serveur (force estimée avec le pourcentage publié, bouclier d'après son annonce) | Annoncé par le serveur (`Effects`, `RemoteEvent`) quand il valide le coup |
| Coup du mannequin, projection, petit coup, perte de vie | | Annoncé par le serveur à tous |
| Attaques qui se croisent, fusée annulée | | Annoncé par le serveur à tous (`clash` : point du plan, dégâts) : lui seul en juge. Un éclat par croisement, d'après la plus forte des attaques annulées |
| Tremblement : écrasement, bouclier brisé | Celui à qui cela arrive : tout de suite, d'après sa simulation | Annoncé par le serveur (`Effects`, `quake` : force) quand il l'accepte |
| Tremblement : projection, rebond | | Annoncé par le serveur à tous |
| Tremblement : perte de vie | | Déduit de l'annonce de la perte de vie (`Quake.ofExit`) |
| Traînée | D'après sa simulation | Chaque client la déduit de `CombatStun` et du trajet affiché |

- Le serveur refuse une annonce mal formée, à plus de 25 studs du combattant, ou au-delà de 12 par seconde (réserve
  de 8). Un message perdu ne se rattrape pas : c'est voulu.
- Limite : comme l'arrêt sur image, l'éclat de l'attaquant s'affiche même si le serveur refuse ensuite le coup.
- Limite : l'attaquant ne connaît pas l'usure de ses coups (issue #104). L'éclat d'un coup répété est un peu plus fort chez lui que
  chez les autres.
- `CombatantId` (attribut du modèle, écrit par le serveur) donne l'entrée du combattant dans `MatchState`.

## Vérifier en jeu

- Un effet dure moins d'une demi-seconde : une capture tombe à côté. Filmer (`video_capture`), puis en tirer une
  planche avec `ffmpeg` (`fps=30,crop=…,tile=4x3`).
- Pour régler une forme : cloner `EffectsConfig` et `EffectMotion` dans un dossier temporaire en mode Edit et poser les
  blocs de `EffectMotion.build` / `sample` à quelques âges fixes, à côté d'une silhouette. Le clone évite le cache de
  `require`. Tout supprimer ensuite.
- À plusieurs joueurs : `StudioTestService:ExecuteMultiplayerTestAsync(2, …)` depuis `execute_luau` (Edit), avec un
  Script et un LocalScript temporaires. Fait le 2026-12-29 : poussière, coup et coup bloqué de Player1 reçus par
  Player2 et pas renvoyés à Player1 ; annonce à 60 studs refusée ; 50 annonces d'un coup ramenées à 8.

## Choix retenu

Poussière et fumée, trois styles comparés en jeu par l'utilisateur le 2026-12-29 ; **C retenu**, ses valeurs sont dans
`RECIPES`, A et B sont retirés du code. Par rapport à A :

| Style | Forme | Nombre | Taille | Durée |
|---|---|---|---|---|
| A : blocs | cubes | × 1 | × 1 | × 1 |
| B : nuages ronds | boules | × 1 | × 1,3 | × 1,1 |
| **C : blocs, discret** | cubes | × 0,6 | × 0,75 | × 0,85 |

## Pièges

- **Néon et halo :** la scène a un `Bloom`. Au-dessus de ~165 par canal, un bloc en néon rayonne et se lit comme une
  étincelle ; en dessous, c'est un aplat qui ignore l'ombre. La poussière est donc en néon **assombri**. En
  `SmoothPlastic`, elle prend le gris-bleu du sol et disparaît.
- **Perte de vie accrochée à l'écran :** le combattant est hors champ, et la caméra se resserre sur les
  survivants 0,75 s après (aussitôt avant l'issue #114) ; un effet fixe dans le décor sort alors de l'écran en 0,1 s. Les blocs suivent le cadre
  (`EffectMotion.reframe`) et passent **devant** la face avant du stage, qui cacherait une chute par le bas.
- **Bouclier brisé, annoncé deux fois** pour le mannequin (par le coup, puis par sa simulation) : `announceShield` ne fait trembler que si le modèle
  n'était pas déjà marqué brisé.
- **Ordre des ticks :** `RunStart` se lit sur le premier tick de l'état au sol (`body.groundTick`), pas sur l'entrée dans `Run` : se recevoir en
  pleine course n'est pas un départ (faux nuage corrigé à la revue).
