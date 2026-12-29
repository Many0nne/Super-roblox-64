# Personnages en modèle 3D

Modèles originaux des combattants, fabriqués par script Blender : style, contraintes, fabrication et pièges. Premier
modèle : le **Livreur de pizza** (`PizzaCourier`, issue #59), à l'état de **prototype** ; second : le **Chud** (issue #62),
plat et au trait, décrit dans sa propre section en fin de document. Rien n'est encore branché dans
le jeu ; `Novice` reste le R15 en blocs (`docs/movement.md`, « Rig »).

## Style retenu

L'esprit des combattants de la Nintendo 64, en plus fini. Aucun visage, vêtement ni logo d'un personnage existant.

- **Proportions :** tête et casquette 49 % de la hauteur ; mains et pieds surdimensionnés, bras et jambes courts et
  plus fins qu'eux.
- **Facettes :** ombrage plat, grands pans placés pour dessiner la forme (un pan entier de la tête par œil).
- **Pièces rigides emboîtées :** boule ou manchon fermé à chaque articulation, manchette évasée au poignet. Aucune
  déformation de peau.
- **Couleurs :** deux ou trois valeurs par matière. Polo et casquette à la couleur du joueur ; le reste (rouge, crème,
  marine, peau) va avec les quatre `PLAYER_COLORS`.
- **Silhouette :** sac cubique, grande visière, mèches de nuque. Elle doit suffire à reconnaître le personnage.

## Contraintes d'un modèle

| Contrainte | Valeur | Livreur |
|---|---|---|
| Échelle | 1 unité Blender = 1 stud | oui |
| Hauteur, couvre-chef compris | 5,2 studs, 5,5 au plus | 5,47 (crâne à 4,70) |
| Centre du `HumanoidRootPart` | 3 studs au-dessus du sol | oui |
| Triangles | environ 2 500 | 2 606 |
| Pièces | les 15 du R15 plus les accessoires, un seul os chacune | 17 (`Cap`, `Bag`) |
| Maillages | fermés, normales vers l'extérieur | aucune arête ouverte |

Articulations et hiérarchie de `tools/animations/Rig.luau`, avec les positions propres au personnage, écrites dans
`assets/characters/PizzaCourier/rig.json` (repère Roblox). Deux articulations en plus : `CapJoint` (sur `Head`) et
`BagJoint` (sur `UpperTorso`). Les bretelles appartiennent à `UpperTorso`, pas au sac, qui bouge dans le dos.

Deux matériaux : `Palette` (texture) et `PlayerColor`. Dans la texture, les cases du joueur sont transparentes : l'idée
est de laisser voir la couleur de la `MeshPart` et de n'utiliser qu'une texture. **À vérifier à l'intégration.**

## Fabriquer

```bash
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
"$B" -b --factory-startup -P tools/blender/build_courier.py               # .blend, .fbx, texture, rig.json, mesures
"$B" -b --factory-startup -P tools/blender/build_courier.py -- --mesures  # mesures seules
"$B" -b --factory-startup -P tools/blender/sheet_model.py -- references/livreur             # planches du modèle
"$B" -b --factory-startup -P tools/blender/sheet_poses.py -- sortie.png Run 0:22:2 90 4     # images choisies (+ noir)
"$B" -b --factory-startup -P tools/blender/render_clip.py -- references/livreur smash profil # vidéo et planche
```

| Fichier de `tools/blender/` | Rôle |
|---|---|
| `lowpoly.py` | Volumes fermés, texture dessinée par code, matériaux |
| `rigid_rig.py` | Squelette, poses, jambes en cinématique inverse, ressorts des accessoires |
| `courier_model.py`, `courier_anims.py` | Mesures, volumes et animations du Livreur |
| `build_courier.py` | Fichiers et mesures ; code de sortie 1 si une limite est dépassée |
| `stage.py`, `sheet_model.py`, `sheet_poses.py`, `render_clip.py` | Rendus de contrôle |

Le code fait foi : ne pas retoucher le `.blend` à la main, il est réécrit à chaque fabrication.

## Animations du prototype

1 image = 1 tick (60 par seconde). Mesures du 2026-12-29, relevées par `build_courier.py` sur les pistes enregistrées.

| Piste | Durée | Mesures |
|---|---|---|
| `Idle` | 84 images, boucle | pieds immobiles ; rebond du bassin de 0,31 stud ; poing gauche à 1,56 stud devant au plus |
| `Run` | 22 images, boucle | `groundSpeed` 24, lecture × 1 à 24 studs/s ; appui de 5 images, vol de 6 ; glissement 0,2 % au plus pendant l'appui |
| `SmashForwardCharge` | 16 images, boucle | pose de charge avec tremblement |
| `SmashForward` | 15 + 3 + 30 images | voir ci-dessous |

`SmashForward`, vérifié à chaque fabrication :

| Mesure | Valeur | Limite |
|---|---|---|
| Avant de la silhouette, visière exceptée, images 0 à 11 | 1,57 stud | 1,6 au plus |
| Poing droit armé, image 10 | 2,62 studs derrière, 3,02 de haut | 1,8 et 3,0 au moins |
| Poing droit à l'impact, images 15 à 17 | 3,81 à 3,86 devant, 2,76 à 2,78 de haut | 3,8 à 4,4 et 2,7 à 3,3 |
| Avance du poing sur la visière | 1,00 à 1,02 stud | 1 au moins |
| Étirement du bras, images 14 à 18 | 0,30 stud | 0,45 au plus, sans trou |
| Écart des chevilles à l'impact | 2,38 à 2,43 studs | 2,9 visés, hors d'atteinte (voir les pièges) |
| Lacet du buste plus lacet du bassin pendant la tenue | 37° au plus | 50° |
| Part du buste cachée par le sac, de profil | 17 à 32 % | un tiers |

## Pièges

- **Jambes courtes :** l'allonge limite tout (1,32 stud de la hanche à la cheville). Hors d'atteinte, la cheville est
  ramenée et le pied glisse : `build_courier.py` liste les images fautives. Pour une grande fente, reculer l'appui
  arrière dès la charge plutôt qu'avancer encore le bassin.
- **Pied rigide :** le pied roule d'arête en arête sur le profil `SOLE`. Le faire pivoter sur un seul point enfonce
  la pointe dans le sol.
- **Grosse tête :** plus large que les épaules, elle avale un poing levé. L'avant-bras doit s'ouvrir vers l'extérieur.
- **Torsion du buste :** à 42° vers la gauche, le sac cache déjà plus de la moitié du buste ; à 30°, moins d'un tiers.
- **Un coup se juge en silhouette :** `sheet_poses.py … noir` rend la piste en noir. Un bras de garde tendu devant pendant
  la préparation annule le coup : l'avant de la silhouette ne bouge plus à l'impact.
- **Étirer un bras :** l'avant-bras et la main glissent le long du bras (`ra_st`), par translation d'articulation. À
  0,22 stud par articulation, le poignet s'ouvre : rester sous 0,18 au coude et 0,13 au poignet (`armOverlap` contrôle).
- **Écart des pieds :** deux jambes de 1,32 stud donnent 2,64 studs au plus, bassin au ras des chevilles. Avec un bassin
  assez haut pour frapper vers 2,8 studs, il reste environ 2,4.
- **Sens du regard :** les poses ouvrent le buste vers la caméra quand le personnage regarde à droite. Tourné vers la
  gauche, il montrera son dos ; à juger à l'intégration.
- **Dépassements :** l'interpolation ne dépasse jamais une clé. Un dépassement voulu est une clé de plus.

## Chud (issue #62, prototype)

Personnage du mème, dessiné au trait noir et blanc et **plat**, animé par poses tenues, dans l'esprit d'un personnage de
console à cristaux liquides. Rien n'est branché dans le jeu.

### Style

- **Fidélité :** calotte noire pleine et irrégulière, lunettes rectangulaires, sourcils épais qui plongent vers le nez,
  nez pointu, bouche tombante, menton fuyant, énorme tête sur un corps chétif et voûté. Redessiné à la main par points de
  contrôle. **Aucun slogan, texte, drapeau ni symbole**, sur le modèle comme dans les effets.
- **Deux têtes** (`--tete A` ou `B`) : A de trois quarts, la seule dont la silhouette donne le sens du regard (pistes
  rendues avec elle) ; B de face, plus proche du visage le plus connu. Le choix revient à l'utilisateur.
- **Tête A, ce qui la fait reconnaître :** front haut, visage penché vers l'avant, œil fermé réduit à un trait épais
  (une pupille le rend fâché au lieu d'abattu), menton minuscule, mâchoire presque horizontale qui finit en crochet à
  l'intérieur du visage, cou large qui tombe droit derrière, nuque qui ne se referme pas sous le crâne.
- **Couleurs :** noir, blanc, t-shirt à la couleur du joueur (`PlayerColor`), larme bleue, rouge des jetons. Les masses
  noires (cheveux, pantalon) sont cernées d'un filet blanc : elles se détachent d'un fond sombre et d'une jambe à l'autre.
- **Trait :** 0,082 stud (corps), 0,074 (tête), soit environ 2 pixels pour un personnage de 120 pixels ; l'épaisseur
  varie un peu, sauf aux articulations.

### Fabriquer

```bash
"$B" -b --factory-startup -P tools/blender/build_chud.py                        # .blend, .fbx, texture, rig.json, mesures
"$B" -b --factory-startup -P tools/blender/build_chud.py -- --mesures --tete B  # mesures seules, tête de face
"$B" -b --factory-startup -P tools/blender/sheet_chud.py -- references/chud smash --brouillon  # planche rapide, sans vidéo
"$B" -b --factory-startup -P tools/blender/sheet_chud.py -- references/chud     # tetes, modele, idle, run, smash
```

`lineart.py` : outils de dessin (courbes, traits, contours, feuilles) ; `chud_model.py` : pièces ; `chud_anims.py` :
pistes ; `build_chud.py` : fichiers et contrôles (code de sortie 1 si une limite est dépassée) ; `sheet_chud.py` : rendus.

### Construction

- **Empilement :** chaque pièce est une pile de feuilles fermées, centrée sur son plan. Le noir est mince, le clair plus
  épais et plus petit : vu des deux côtés, le clair passe devant et le noir dépasse en contour. Les pièces d'un même
  membre ont les mêmes épaisseurs et le même rayon à l'articulation (`ELBOW_R`…) : le trait s'y raccorde à tout angle.
- **Ordre en profondeur :** bras (± 0,215), tête, jambes (± 0,084), buste (0), jetons entre buste et tête. Le dessin est
  symétrique : tourné vers la gauche, le personnage est son propre miroir.
- **Raccords cachés :** le disque d'épaule et celui de hanche ont leur noir au plan du buste, sous le t-shirt. Il ne
  reparaît que là où le membre dépasse du buste.
- **Cou de la tête A :** le contour de la tête est ouvert entre la nuque et la mâchoire. Il se prolonge par un cou dessiné
  au plan du buste, qui tourne sur le même disque (`NECK_R`) que le cou du buste : pas de trou quand la tête s'incline.
  `h_in` rentre la tête dans les épaules, le long du cou.
- **Accessoires masquables :** `ChipsA` à `ChipsD` (les quatre étages de la pile) et `ChipsBurst` (l'éclat), attachés au
  `HumanoidRootPart`, et `Tear` (la larme), attachée à `Head`. Une piste Roblox ne sait pas cacher une pièce : `rig.json`
  (`props`) donne les ticks de charge et les images où chacune se montre. Dans le `.fbx`, l'os est réduit à rien.
- **Larme :** permanente ou réservée à certains moments, choix de l'utilisateur en attente. Les pistes la montrent ;
  `sheet_chud.py … --sans-larme` la masque.

### Mesures (2026-12-29, `build_chud.py`)

| Mesure | Valeur | Limite |
|---|---|---|
| Hauteur / épaisseur totale | 5,36 / 0,53 stud | 5,0 à 5,5 / 0,55 |
| Triangles du corps, tête A / tête B | 5 048 / 5 560 | 6 000 (plus que les 2 500 visés : chaque trait est un volume) |
| Triangles des accessoires | 2 840 | aucune |
| Endroits où un aplat clair touche le fond sans trait, toutes poses, des deux côtés | 0 | 0 |
| `Idle` | 94 images, 11 poses | boucle |
| `Run` | 18 images, 8 poses, `groundSpeed` 24 | boucle |
| `Run`, écart du point d'appui d'une pose à la suivante | 0,004 stud | 0,02 |
| `Run`, recul du pied pendant une tenue de 2 ticks | 0,40 stud (un tick de course) | 0,42 |
| `SmashForwardCharge` | 10 images, 2 poses ; étages aux ticks 0, 15, 30, 45 | 3 paliers au moins |
| Surface de la pile par palier | 1,1 / 2,5 / 4,1 / 5,7 studs² | + 20 % à chacun |
| `SmashForward` | 15 + 3 + 30 images, 10 poses | imposé |
| Avant de la silhouette à l'impact, pleine charge / sans charge | 5,34 / 5,34 studs, maximum de la piste | 4,7 au moins |
| Zone avancée couverte à l'impact, pleine charge / sans charge | 64 % / 48 % | 60 % / 40 % |
| Sans charge, images 15 à 23 | un seul volume tenant au corps, plus 2 jetons détachés | 3 détachés au plus |
| Arrière du corps, armement puis impact | − 2,26 puis + 0,28 stud | 0,9 d'écart |

### Pièges

- **Interpolation constante :** les pistes ne valent que sans interpolation. L'export `.fbx` échantillonne à chaque image ;
  à l'import, garder des clés `Constant`, sinon la saccade se brouille.
- **Ombres :** les feuilles, à un centième de stud, s'ombrent entre elles. Les rendus coupent les ombres portées
  (`visible_shadow`) ; prévoir `CastShadow = false` dans le jeu. **Non vérifié dans Studio.**
- **Couleurs mêlées :** deux aplats de couleurs différentes dans le même plan scintillent. Les étages 1 et 3 partagent un
  plan, les étages 2 et 4 un autre : dans une paire, ils ne se croisent jamais (`scatter`, contrôlé par `chipsCrossed`).
- **Une masse, pas des jetons :** des jetons épars couvrent mieux la zone de frappe sur le papier (64 % au lieu de 48 %
  sans charge), mais on ne voit plus rien pousser. Garder un bloc plein au contact des mains.
- **Noir qui dépasse :** un trait sous une feuille plus petite que lui laisse un arc parasite (épaule, manche). Le
  contrôle de contour ne le voit pas : regarder la planche `modele`, lignes « pli ».
- **Larme :** gardée dans le verre, elle passe pour un iris bleu à la taille du jeu. Elle doit couler sous la monture.
- **Appui en course :** pose tenue, le pied avance avec le corps. Tenir une pose d'appui 2 ticks au plus, et reculer le
  pied d'exactement `ticks × 0,4` stud à la suivante.
- **Bras courts, grosse tête :** à l'impact, basculer la tête en arrière, sinon elle couvre les mains. Au repos, la main
  n'atteint la branche des lunettes que tête rentrée et bras étiré (`touch_glasses`) ; plus bas, on croit qu'il s'essuie.
