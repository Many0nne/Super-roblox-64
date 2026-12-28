# Personnages en modèle 3D

Modèles originaux des combattants, fabriqués par script Blender : style, contraintes, fabrication et pièges. Premier
modèle : le **Livreur de pizza** (`PizzaCourier`, issue #59), à l'état de **prototype**. Rien n'est encore branché dans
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
