# Personnages en modèle 3D

Modèles originaux des combattants, fabriqués par script Blender : style, contraintes, fabrication et pièges. Premier
modèle : le **Livreur de pizza** (`PizzaCourier`, issue #59), à l'état de **prototype** ; second : le **Chud** (issue #62),
plat et au trait, décrit dans sa propre section en fin de document, **publié et affiché en jeu** depuis l'issue #81. Le
Livreur n'est pas branché ; `Novice` reste le R15 en blocs (`docs/movement.md`, « Rig »).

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

**Comparer les gabarits :** `references/personnages-n64/README.md` (sur le poste, ignoré par git) donne hauteur, largeur et
triangles des 12 personnages du jeu de référence. En tirer des proportions et des principes, jamais une forme, une texture ni
un personnage. Détail dans `docs/animations.md`, « Référence d'animation ».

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

## Chud (issue #62)

Personnage du mème, dessiné au trait noir et blanc et **plat**, animé par poses tenues, dans l'esprit d'un personnage de
console à cristaux liquides. Affiché chez tous les joueurs depuis l'issue #81 (« Du modèle au jeu »).

### Du modèle au jeu

Seule la **géométrie** est publiée sur Roblox, une fois, en maillages ; les **dessins** (poses, tenues, pièces visibles) sont des
données du dépôt. Chaque client dessine tous les Chud. Aucune interpolation possible, une pièce se cache vraiment, et une pose
se retouche sans rien republier.

| Module | Rôle |
|---|---|
| `tools/blender/bake_chud.py` | Du `.blend` aux données : dessins dans `src/shared/Drawings/Chud/`, maillages à publier dans `out/` |
| `Shared.Drawings` | Registre des jeux de dessins ; un personnage désigne le sien par `drawings` |
| `Shared.Drawn.Choice` | Pur : ce que fait le combattant à un tick → piste, image, pièces montrées |
| `Shared.Drawn.MoveTrack` | Pur : piste et image d'un coup, lues par l'affichage et par la boîte touchée |
| `Shared.Drawn.Remote` | Pur : ce que fait un combattant simulé ailleurs, d'après les annonces du serveur et la piste de son `Animator` |
| `Shared.Drawn.Placement`, `Shared.Drawn.NeonColor` | Purs : place d'une pièce, ombre, corps pendu ; couleur Neon qui s'affiche comme voulu |
| `Shared.DrawnConfig` | Réglages d'affichage : ombre, plans, chargement, hameçon |
| `Client.DrawnMeshes` | Charge les maillages ; tant qu'il en manque un, le rig en blocs reste à l'écran |
| `Client.DrawnFighters` | Pose les pièces de chaque combattant, son ombre, sa couleur ; cache son rig |
| `Client.DrawnObjects` | Bombe, champignon, titre (appelé par `Client.SpecialDisplay`) |
| `Client.HookedPrey` | Proie pendue à l'hameçon, quel que soit son personnage |
| `tools/publish/` | Publication des maillages et rangement de leurs identifiants |

- **Pièces :** une par pièce du modèle, ses couleurs dans les sommets, plus une à part pour ce qui prend la couleur du joueur (8).
  88 en tout au lieu de 210, une par couleur, dans l'essai local.
- **Boîte touchée** (issue #133) : pendant un coup, elle suit le dessin. `Pieces.json` dit pour cela la demi-étendue de chaque pièce (`half`) et la partie
  du corps qu'elle montre (`body`, `tip`) ; un accessoire n'en a pas, donc ne se touche pas. Une pièce qui remplace le corps ou la tête se déclare dans
  `CORE` de `bake_chud.py`.
- **Joueur local :** le dessin suit sa simulation. **Autres joueurs :** le rig, caché, joue toujours les pistes du `Novice`, que
  l'`Animator` réplique : la piste dit l'état de déplacement (`Remote.movementTracks`), donc **le jeu d'animations du
  personnage doit donner un asset distinct à chaque état**. Le reste vient des attributs du serveur (`docs/combat.md`, « Réseau »).
  **Mannequin :** il a un `Animator` depuis l'issue #103 (le serveur y joue les pistes) ; sans `Animator`, repos, chute et
  réception se lisent aux pieds.
- **Mis à terre (issue #103), provisoire :** pas de dessin à lui. Allongé, l'image couchée de `Tumble` descendue au sol (`drop`) ;
  relevé et rattrapage : `AttackLand` ; roulades : `Roll` (`Shared.Drawn.Choice`). L'attaque de relevé a sa piste, faite de dessins existants
  (« Coups du Chud »).
- **Déduit, pas annoncé :** figement d'un coup bloqué (d'après la réserve perdue), récupération d'une esquive qui touche le sol,
  baisse du bouclier, libération d'une prise. Un déplacement libre y met fin. La récupération d'un coup aérien, elle, est
  annoncée (`CombatLanding`) : elle dépend du tick exact et de l'appui sur le bouclier.
- **Plans :** deux Chud au même endroit mêleraient leurs couches. Le joueur local est devant, les autres 0,6 stud plus loin chacun.
- **Ombre :** un disque sur le bloc sous lui, plus petit et plus pâle avec la hauteur, absent au-delà de 20 studs et dans le vide.

#### Retoucher

```bash
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
"$B" -b --factory-startup --python-exit-code 1 -P tools/blender/build_chud.py  # après un changement dans chud_*.py
"$B" -b --factory-startup --python-exit-code 1 -P tools/blender/bake_chud.py   # données du jeu, et maillages dans out/
```

- **Une pose, une tenue, une piste** (`chud_anims.py`, `chud_attacks.py`, `chud_states.py`) : ces deux commandes, puis commiter
  `src/shared/Drawings/Chud/`. **Rien à publier.**
- **Une forme ou une couleur** (`chud_model.py`, `chud_props.py`, `chud_front.py`, `chud_objects.py`) : les deux commandes, puis
  « Publier les pièces ». Un test échoue tant qu'une pièce n'a pas de maillage publié.
- **Un accessoire en plus** : pareil ; rien à changer dans le code du jeu, qui lit les pièces par leur nom.

#### Publier les pièces

L'outil compare l'empreinte de chaque pièce cuite à celle de `Meshes.json` et n'envoie que ce qui a changé. Roblox ne sait pas
mettre à jour un asset `Mesh` : une pièce changée reçoit un nouvel identifiant, les autres gardent le leur.

1. Permission `asset:write` du MCP Studio (Assistant Settings → MCP Permissions), Studio réservé et en mode Edit.
2. Servir `rojo serve publish.project.json` sur le port du worktree à la place du projet habituel : il ajoute l'outil et `out/`
   dans `ServerStorage`.
3. Par `execute_luau` (Edit), répéter jusqu'à `remaining = 0` :
   `require(game.ServerStorage.DrawingPublisher).run("Chud", { limit = 20, done = … })` (`only = { "Keyboard" }` : une seule
   pièce ; `done` : ce que les appels précédents ont rendu).
4. Écrire les `published` rendus dans un fichier JSON, puis `lune run tools/publish/record.luau Chud <fichier>`.
5. Revenir au projet habituel et supprimer `DrawingPublisher` et `DrawingMeshes` de `ServerStorage`.

**Un refus arrête tout** (`refused` : message exact). Ne pas renvoyer la pièce, ne pas la maquiller : demander à l'utilisateur.
Les assets appartiennent au créateur de l'expérience ; accord de l'utilisateur du 2026-12-29 pour le Chud, visage actuel, en
connaissance du risque de modération. Aucune image de référence n'est envoyée.

#### Mesures (2026-12-29, Studio)

| Mesure | Essai local (`EditableMesh`) | Maillages publiés |
|---|---|---|
| Pièces du modèle | 210, une par couleur | 88 |
| Pièces par combattant affiché | 185 | 80, et l'ombre |
| Chargement, partie solo, maillages déjà en cache | une dizaine de secondes | 1,8 à 3,2 s (3 lancements) |
| Chargement, premier téléchargement, partie solo | sans objet | 6,8 s avec 24 demandes à la fois ; **non remesuré** depuis qu'elles partent toutes ensemble |
| Chargement, serveur et deux clients lancés ensemble sur le même poste | non mesuré | 5,7 à 10,2 s (poste saturé) |
| Images par seconde, 0 / 1 / 4 Chud, fenêtre au premier plan | non mesuré | 60 / 60 / 60, 99e centile 18,2 / 18,5 / 18,8 ms (plafond de 60) |
| Décalage des dessins chez l'autre joueur | rien n'était montré | 0,05 à 0,15 s, mêmes pistes dans le même ordre |
| Modération | rien d'envoyé | 88 assets, tous `Approved` |

Les trois Chud ajoutés pour la mesure à 4 étaient de faux combattants créés chez le client, immobiles.

#### Assets publiés

88 assets `Mesh` (`Chud_<pièce>`), au nom du créateur de l'expérience. Source de vérité :
`src/shared/Drawings/Chud/Meshes.json`.

`Blast1` 79153245689263 · `Blast2` 124495785186689 · `Blast3` 76918114036634 · `Blast4` 140211226641152 ·
`Blast5` 86388258341894 · `Blast6` 106982518841557 · `BombHeld` 129965236605273 · `Cake` 122813407169073 ·
`Chair` 74257673859686 · `ChipsA` 81035202081314 · `ChipsB` 111950346344851 · `ChipsBurst` 79068328860251 ·
`ChipsC` 117364978915768 · `ChipsD` 80060555535372 · `ChipsFloor` 96572060458839 · `Coal` 123660147384592 ·
`Crash` 112551859855987 · `CrashBack` 70575110110367 · `CrashBackFull` 117773599027479 · `CrashFull` 81373452910547 ·
`DropA` 73658219258298 · `DropB` 88098097894033 · `DropC` 85149409220872 · `DropD` 132309214428822 ·
`FaceCalm` 102146287261844 · `FacePuff` 81400504052076 · `FaceTeeth` 108473211183596 · `Flick` 131684028749488 ·
`FlickReady` 85336468318868 · `Folded` 123989559645828 · `Halo` 115413239137953 · `Head` 100270214335537 ·
`HeadBig` 98353545799714 · `Keyboard` 131974015034865 · `Keys` 108355832790096 · `LeftFoot` 106231561553987 ·
`LeftHand` 102852717769588 · `LeftLowerArm` 138403340674079 · `LeftLowerLeg` 121553719367587 · `LeftUpperArm` 77092604230865 ·
`LeftUpperArm_player` 132856003411223 · `LeftUpperLeg` 118855293035148 · `LineCast` 83641448152316 ·
`LineFly` 115289881317125 · `LineHang` 87944535815324 · `LineTaut` 86769448243055 · `LineUp` 99973133980050 ·
`Lotus` 94140628675273 · `Lotus_player` 133562680521931 · `LowerTorso` 79426435140726 · `LowerTorso_player` 78846389897755 ·
`Mouse` 136001441711480 · `MouseCord` 116015062831354 · `NukeBomb` 97001685781728 · `NukeHold` 102281851210316 ·
`NukeHold_player` 87362789007315 · `NukeProud` 105736805350287 · `NukeProud_player` 132146892747148 ·
`NukeThrow` 107353209645862 · `NukeThrow_player` 119138438249961 · `NukeTitle` 90832249986230 · `Puff` 105196945353561 ·
`RightFoot` 125120266549350 · `RightHand` 131256819090287 · `RightLowerArm` 105591324552864 · `RightLowerLeg` 78469243434727 ·
`RightUpperArm` 82874227002557 · `RightUpperArm_player` 126700314217138 · `RightUpperLeg` 115602392907768 ·
`RiseA` 139303271181959 · `RiseB` 93760365446941 · `RiseC` 91895144492990 · `RiseD` 89926464490614 · `Rod` 117045334237453 ·
`RodBent` 124873000400337 · `Screen` 108023671206182 · `Smoke` 75355238113272 · `Spark` 135347471459818 ·
`Speed` 124923631210543 · `Surge` 96602008669317 · `SurgeFull` 140682538388834 · `Tear` 137828796457261 ·
`Tube` 109981599065867 · `UpperTorso` 133890192304381 · `UpperTorso_player` 138746702775752 · `Whip` 106205501198918 ·
`WhipBack` 126174270667155 · `WhipSlack` 119432111604368

#### Pièges de l'affichage

- **Couleurs dans les sommets :** `EditableMesh` les garde à la publication, et `Neon` les montre comme une couleur de pièce ; la
  couleur de la pièce les multiplie, elle reste donc blanche.
- **Une vague de demandes coûte une image**, et les images du démarrage sont longues : demander tous les maillages d'un coup a
  ramené le chargement de 2,8 à 1,8 s, maillages en cache.
- **Un état de quelques ticks échappe à l'autre joueur** (freinage d'un demi-tour) : c'est la piste d'entrée qui le suit
  (`TurnRun`) qui le révèle. Une piste d'entrée jouée depuis un seul état dit donc d'où il vient (`via`).
- **Le Novice a de l'épaisseur, le Chud non :** l'un contre l'autre, les bras du Novice passent devant le Chud et le cachent.
- **Essai à deux clients :** les clients sont d'autres processus `RobloxStudioBeta`, invisibles du MCP. Les capturer par leur
  fenêtre (`PrintWindow`), et chercher les processus pendant l'essai, pas avant. Un essai fini laisse parfois ses fenêtres ouvertes :
  les fermer, elles ralentissent les suivants. Relever l'image la plus longue de chaque cas : au-delà de 83 ms (`MAX_TICKS_PER_FRAME`) le
  client perd du temps et ses coups sont refusés « hors de la fenêtre active ». Un corps téléporté puis immobile peut rester vu à
  son ancienne place : attendre qu'il bouge avant d'en juger.

### Style

- **Fidélité :** calotte noire pleine et irrégulière, lunettes rectangulaires, sourcils épais qui plongent vers le nez,
  nez pointu, bouche tombante, menton fuyant, énorme tête sur un corps chétif et voûté. Redessiné à la main par points de
  contrôle. **Aucun slogan, texte, drapeau ni symbole**, sur le modèle comme dans les effets.
- **Deux têtes** (`--tete A` ou `B`) : A de trois quarts, la seule dont la silhouette donne le sens du regard ; B de face,
  plus proche du visage le plus connu. **Décision de l'utilisateur (2026-12-29) : tête A partout en combat** ; B est gardée
  pour le portrait et l'écran de défaite.
- **Larme : masquée par défaut** (décision de l'utilisateur, 2026-12-29). Elle n'apparaît que dans l'effondrement du smash
  avant.
- **Tête A, ce qui la fait reconnaître :** front haut, visage penché vers l'avant, œil fermé réduit à un trait épais
  (une pupille le rend fâché au lieu d'abattu), menton minuscule, mâchoire presque horizontale qui finit en crochet à
  l'intérieur du visage, cou large qui tombe droit derrière, nuque qui ne se referme pas sous le crâne.
- **Couleurs :** noir, blanc, t-shirt à la couleur du joueur (`PlayerColor`), larme bleue, rouge des jetons. Les masses
  noires (cheveux, pantalon) sont cernées d'un filet blanc : elles se détachent d'un fond sombre et d'une jambe à l'autre.
- **Trait :** 0,082 stud (corps), 0,074 (tête), soit environ 2 pixels pour un personnage de 120 pixels ; l'épaisseur
  varie un peu, sauf aux articulations.

### Rythme du Chud

Des dessins tenus, sans rien entre deux. Le principe vient de Mr. Game & Watch (Smash Ultimate), corrigé par le retour de
l'utilisateur (2026-12-29) : **peu de dessins et longues tenues pour les coups, assez de dessins pour se lire comme un
mouvement dans les déplacements**.

| Piste | Dessins | Tenues (images) |
|---|---|---|
| Coup | 3 ou 4 : une préparation, un impact, un ou deux retours ; jusqu'à 6 quand la frappe se déplace (smashes haut et bas) | l'impact reste figé 10 à 15 images après la fenêtre active |
| Charge d'un smash | 2 à 4 par palier, il porte puis il plie | 7,5, puis 7, 5 et 4 : **l'effort monte avec l'accessoire**, sans trembler (dosage choisi par l'utilisateur le 2026-12-29, contre un plus doux) |
| Repos | 3 ou 4 : une respiration | boucle de 1,2 à 1,6 s |
| Course, marche | 8 | 2 ou 3 |
| Chute (boucle) | 4 | 4 ou 5 |
| Salto (saut arrière, saut en l'air) | 7 ou 8 | 2 à 4 |
| Transition (`RunStart`, `SkidRecover`, `LandRecover`) | 2 ou 3 | 4 ou 5 |
| État court (saut, freinage, réception…) | 1 à 3, lisibles dès la première image | le dernier dessin est tenu tant que l'état dure |

- Rien ne bouge pendant une tenue.
- **Le corps est chétif, la tête pèse : c'est elle qui commande.** Elle tombe à chaque pas en marchant, continue sur sa
  lancée au freinage, reste enfoncée dans les épaules au décollage et en chute rapide, l'emporte à la réception, se relève après le corps. Le
  comique vient de là, jamais d'un geste ajouté.
- **Aucun geste sans référence au mème ou sans fonction évidente.** On doit comprendre ce qu'il fait sans explication.
- Chaque dessin se comprend seul, en noir : une ligne de force, des membres détachés du corps.
- Pour un coup, la silhouette change d'au moins 25 % d'un dessin à l'autre (part des pixels qui diffèrent dans la réunion
  des deux) ; 10 % pour les autres pistes.
- **Cadence fixe en marche et en course :** la piste se lit à vitesse 1, quelle que soit la vitesse au sol. L'utilisateur a
  validé la course à ce rythme, et le jeu est allé plus vite ensuite (`docs/movement.md`, « Réglage du 2026-12-29 »). Le
  pied glisse ; des jambes emballées gêneraient plus (`docs/animations.md`, « Référence d'animation »). À l'intégration,
  ne pas donner de `groundSpeed` à ces deux pistes.
- `build_chud.py` contrôle tout cela : nombre de dessins (`DRAWINGS`), durée du repos, cadence et ampleur de la charge.

Pistes rejetées par l'utilisateur (2026-12-29), à ne pas refaire :

- course à 4 dessins : « alterne entre deux images, on dirait pas qu'il court, pas assez de frames » ;
- charge qui bascule d'avant en arrière (trajet de la tête 0,19 / 1,14 / 1,99 / 2,5 studs par dessin, 7,5 / 5 / 3,8 / 3
  images) : « le tremblement est un peu abusé ». L'effort se lit dans les genoux, le dos qui se tasse et la pile qui penche,
  pas dans de grandes bascules du buste ;
- charge sur un seul dessin : « il bouge littéralement pas, alors que le smash devient de plus en plus fort » ;
- chute rapide en plongeon tête la première : il se retournait d'un coup pour atterrir sur ses pieds ;
- repos avec bras au ciel et lunettes remontées : « je comprends pas ce qu'il est supposé faire, il n'y a pas de
  référence ».

### Sauts du Chud

Quatre pistes, sur les principes de la référence d'animation (`docs/animations.md`), aucune pose recopiée.

| Piste | Dessins | Rotation | Rayon balayé |
|---|---|---|---|
| `Jump`, vers l'avant ou sur place | étirement 4, genou levé tenu 19, dépliage 5, puis chute | aucune | sans objet |
| `JumpBack` | la tête part la première, corps presque allongé : 6 × 3, puis chute | 1 tour arrière, 19° par image | 2,78 studs |
| `AirJump`, vers l'avant | tête la première, à demi groupé : 6 × 4, dépliage 3, puis chute | 1 tour avant, 14° par image | 2,57 studs |
| `AirJumpBack` | boule serrée : 11 × 2 (6 dessins différents), dépliage 3, puis chute | 2 tours arrière, 30° par image | 2,57 studs (1,96 pour la boule) |

- **La montée fixe la durée**, mesurée avec `Shared.Movement` : `Jump` dure 34 images au plus et **16 au moins** (touche
  relâchée vers la douzième), 23 en saut bref ; `AirJump` toujours 30. `rise_ticks` refait ce calcul avec les stats du jeu.
- **Un salto n'est jamais coupé :** le dernier dessin tourné de `JumpBack` arrive à l'image 15. Un saut bref ou écourté
  finit donc son tour ; il perd seulement la pose de chute tenue avant le sommet. Seule coupure possible : un saut en l'air
  demandé pendant le salto.
- **Chaque saut finit sur le premier dessin de `Fall`.**
- **Tourner autour du centre de la silhouette** (`spun`, plus petit cercle qui la contient), pas du bassin : la même pose
  tournée autour du bassin balaierait 3,9 studs.
- **Régler les angles sur la tête**, qu'on suit des yeux : 60° au plus d'un dessin au suivant, toujours dans le même sens. Les
  angles du corps seuls trompent, la tête n'ayant pas la même inclinaison d'une pose à l'autre.
- **Choix de la piste :** le moteur joue `JumpBack` et `AirJumpBack` par `backClip` (`docs/animations.md`, « Variante
  arrière »), et laisse finir un salto par `finish` et `waits`. Il
  garde le regard en l'air depuis le 2026-12-29 (`docs/movement.md`, « Regard et saut arrière ») : le personnage recule bien.

### Coups du Chud (issue #72)

Chaque coup sort **un** accessoire, gros et reconnaissable, en 3 à 5 dessins. Durées et zones de frappe sont lues dans
`Characters/Chud/Moves.luau` et `Characters/GroundMoves.json`. L'utilisateur aime ces animations (2026-12-30) : garder l'idée et l'accessoire de chacune.

**Appuis (issue #144).** Un pied posé ne glisse pas : dans tout coup au sol, le pied droit recule d'un pas à l'armé puis ne bouge plus, le gauche avance
d'un pas à la frappe s'il le faut, puis revient ; jamais les deux au même changement de dessin. `Footing.spec` nomme chaque pas : en ajouter un demande de
l'y écrire. `moved`, qui déplace le dessin entier, ne sert plus qu'à un corps en l'air (coups aériens, chaise). **La portée vient du bras, du buste, puis de
l'accessoire** : `reeled` ajoute un second morceau de fil entre la main et la souris, `longer` allonge une pièce depuis sa prise (la courbe rouge,
× 1,3 à 1,5). Aucune forme nouvelle, rien à republier : l'allongement est le 4e nombre d'une pièce dans `Poses.json`.

| Piste | Idée | Source | Dessins (images) | Tenue après l'actif | Zone couverte |
|---|---|---|---|---|---|
| `GroundNeutral` | souris d'ordinateur fouettée au bout du bras, en fente, puis qui retombe devant lui | vie devant l'écran | 5 · 2 · 10 · 6 | 8 | son bout, à 0,45 stud du centre |
| `TiltForward` | clavier armé derrière l'épaule comme une batte, passé par-dessus la tête, abattu jusqu'au sol, touches qui sautent, puis trop lourd | vie devant l'écran | 14 · 1 · 1 · 1 · 11 · 11 | 8 | 66 %, 48 %, puis 59 % |
| `TiltUp` | écran plat ramassé, hissé au-dessus de la tête, sur la pointe des pieds, tête renversée pour le suivre | vie devant l'écran | 4 · 23 · 7 | 8 | 55 % au moins |
| `TiltDown` | fil de souris fouetté au ras du sol : c'est le fil qui s'allonge jusqu'à la cible, puis revient ; lui ne bouge pas | vie devant l'écran | 11 · 2 · 4 · 10 · 12 | 8 | la souris, à 0,2 stud du centre |
| `DashAttack` | il lance sa chaise, s'y jette tête en avant, elle pique du nez, le verse, et il glisse sur le visage ; il se redresse sur les genoux, puis debout | vie devant l'écran | 4 · 10 · 4 · 16 · 13 · 10 | 15 | 38 à 61 % |
| `SmashUp` | courbe boursière verte plantée dans ses mains, droit vers le ciel ; il la suit des yeux, puis retombe longtemps | « We're so back » | 15 · 15 · 14 · 15 | 12 | 80 % (82 % chargé) |
| `SmashDown` | courbe rouge écrasée loin devant, relevée par-dessus la tête, écrasée derrière, sur les mêmes appuis ; il reste assis | « It's over » | 8 · 8 · 4 · 13 · 16 | 10 | son bout, à 0,35 stud du centre ; 41 et 67 % derrière |
| `AirNeutral` | assis en tailleur sur sa chaise, deux tours complets avec elle : rapides tant que le coup est fort, puis elle ralentit | vie devant l'écran | 2 · 4 × 2 · 6 × 3 · 2 × 4 · 6 · 7 | tourne | 89 % balayés au moins |
| `AirForward` | coup de tête : armée loin derrière, puis énorme, loin devant (4 images), il recule d'un cran | la tête énorme | 10 · 4 · 20 · 3 · 2 | 8 | 52 %, puis 51 % |
| `AirBack` | écran cathodique envoyé dans son dos, puis plus loin encore, regard devant | vie devant l'écran | 9 · 2 · 17 · 6 · 5 | 9 | 70 %, puis 81 % |
| `AirUp` | gâteau aux bougies « 29 » porté devant lui, basculé, puis brandi au-dessus, tête basse | « I'm only 29 » | 1 · 2 · 3 · 17 · 16 | 12 | 50, 35, puis 21 % (il touche le centre de chaque zone) |
| `AirDown` | bloc de charbon serré contre lui, puis abattu huit fois devant et sous lui : tenu 2 images, remonté d'un cran la troisième | « coal » | 9 · 7 × (2 · 1) · 4 · 2 · 2 | 2 | 42 % au moins |
| `LedgeAttack` | clavier rasant, accroupi (2 images), puis relevé d'un coup plus haut que sa tête ; sur place | vie devant l'écran | 4 · 2 · 14 · 18 | 10 | 58 %, puis 56 % |
| `GetUpAttack` | à genoux, clavier armé, puis le coup de batte derrière lui et devant lui | vie devant l'écran | 19 · 5 · 10 · 15 | 8 | 93 % et 92 % |

- **L'impact apparaît au premier tick actif** et reste figé 8 à 15 images après la fenêtre active.
- **Coups au sol et smashes refaits (issue #144)** sur les personnages de la référence qui frappent comme lui (`docs/combat.md`, « Chacun son modèle »).
  Mêmes accessoires, mêmes mèmes. Dessins ajoutés, de passage ou de retour : souris qui retombe, clavier par-dessus la tête puis au sol, courbe relevée,
  chaise versée puis genoux. Avant, le dessin de l'impact était déplacé en bloc de 2 à 3 studs.
- **Le clavier est encore au-dessus de lui à la première image de frappe** (`BAT_TOP`), puis bascule devant : la zone part de là, comme la lame de la
  référence. Avant, il était déjà tendu devant pendant que la zone passait dans son dos.
- **Coups aériens recalés de la même façon** (issue #128, lot 3), sans dessin nouveau, donc rien à republier. La chaise se juge sur toute sa rotation,
  les autres au centre de chaque zone.
- **Ce qui manque au Charbon :** un vrai martèlement. Faute de geste, le même dessin monte et descend d'un stud. Il faudrait au moins deux dessins
  (bloc levé, bloc écrasé), donc un mème validé par l'utilisateur.
- **Attaque de relevé et Grand lancer en miroir** : la piste dit quelles images se lisent retournées (`MIRRORED`, puis `mirrored` dans `Tracks.json`).
- **Smash avant** (`SmashForward`, « All in ») : grande fente, pied droit planté, la pile à bout de bras ; il finit à genoux sur place, ses jetons devant lui.
- **Zones de frappe** : le jeu les pose lui-même sur l'accessoire dessiné (`docs/combat.md`, « Zones posées sur les membres »). Un dessin retouché ou un
  accessoire déplacé change donc la portée du coup : relancer `tools/reference/fit_hitboxes.py`. Le contrôle de couverture (60 %) ne vaut plus que
  pour les zones fixes.
- **Aériens :** ils finissent sur le premier dessin de `Fall`, comme les sauts.
- **Charges** (`SmashUpCharge`, `SmashDownCharge`) : même cadence et même dosage que le smash avant (`EFFORT`, `DOSAGE`). La
  courbe verte grandit devant lui, la rouge lui pèse dans le dos ; surface 1,0 / 1,7 / 2,9 / 4,1 studs² aux ticks 0, 15, 30, 45.
  À l'impact, la courbe a deux tailles, la grande à partir de 30 ticks.
- **Coup de tête :** `HeadBig` est la même tête, 1,36 fois plus grande, qui remplace `Head` pour ce seul dessin.
- **« 29 » se lit dans les deux sens :** le personnage est son propre miroir, un chiffre s'y lirait à l'envers. Les chiffres sont
  peints face par face (`Canvas.plate(…, side=…)`) sur des bougies au contour symétrique.
- **Impacts deux à deux :** 45 % de silhouette différente au moins (`GroundNeutral` et `SmashDown`), 52 % entre `TiltUp` et `SmashUp`.
- **Pistes rejetées (2026-12-29) :** un smash haut en « M » dont le départ passait derrière la tête, illisible en noir ; une ruée
  à plat sur la chaise, qui avait l'air couchée et non lancée.

### Spéciaux, prises, défense, coups reçus et rebord (issue #72)

À l'état de proposition, comme les coups. Pistes dans `chud_states.py` ; une piste porte le nom de l'état du moteur
(`Fighter.States`) ou de l'emplacement du kit. Durées lues dans `Moves.luau`, `DefenseConfig`, `ShieldConfig` et `LedgeConfig`,
contrôlées à la fabrication.

| Piste | Ce qu'il fait | Images | Dessins |
|---|---|---|---|
| `SpecialNeutral` | **Truth Nuke**, face à la caméra : dents serrées sur le cigare, il allume la mèche à sa braise, balance la bombe, puis souffle sa fumée, satisfait | 7 · 7 · 12 · 10 | 4 |
| `SpecialUp`, `Helpless` | **Chuddha**, face à la caméra : en tailleur, robe orange, yeux clos, halo ; il s'élève d'un coup puis plane, très lentement | 4 · 12 · 18, puis boucle de 90 | 3, puis 6 |
| `CounterStance` | **« Nothing ever happens »** : bras croisés, planté | 5 · 24 · 14, provisoire | 3 |
| `CounterHit` | il encaisse, puis une pichenette énorme | 4 · 14 · 8, provisoire | 3 |
| `Grab` | la canne à pêche, l'hameçon part à courte portée | 5 · 4 · 6 | 3 |
| `Hold`, `Pummel` | la canne plie, il retient de tout son poids ; coup sec de moulinet | boucle de 44 ; 4 · 5 · 6 | 4 ; 3 |
| `ThrowForward`, `ThrowBack` | lancer de canne devant ; il fait tournoyer sa prise au bout du fil, devant et derrière lui, puis la lance dans son dos | 13 · 7 · 7 ; 10 · 7 · 4 · 7 · 7 · 6 · 4 · 10 · 11 | 3 ; 9 |
| `Held` | pendu par le devant du t-shirt, tête en arrière, il se balance autour de l'hameçon | boucle de 34 | 4 |
| `GrabRelease` | il part à reculons, puis se rattrape ; sert aussi au recul d'une attaque annulée (`Rebound`, issue #97), étiré sur sa durée | 6 · 8 | 2 |
| `Shield`, `ShieldStun`, `ShieldDrop` | accroupi, les deux bras refermés sur la tête ; il s'écrase ; il se relève | 3 puis tenu ; 5 · 5 ; 4 · 4 | 2 ; 2 ; 2 |
| `ShieldBreak` | sonné, la tête tourne en rond, une larme | boucle de 36 | 4 |
| `Roll` | il se tasse, un tour en boule vers l'arrière, se déplie | 4 · 14 · 12 | 9 |
| `AirDodge`, `DodgeLand` | plié en arrière pour laisser passer le coup ; sur les fesses, appuyé sur ses mains | 3 · 24 · 8 · 7 ; 3 · 7 | 4 ; 2 |
| `HitLight`, `HitHeavy` | la tête part d'abord, le corps suit ; une larme sur le gros | 3 · 5 · 4 ; 4 · 12 · 8 | 3 ; 3 |
| `Tumble`, `Stunned` | il tournoie, membres écartés ; plié en deux, il hoquette, une larme | boucles de 24 et 30 | 6 ; 4 |
| `AttackLand` | à quatre pattes, puis il se relève ; le moteur coupe selon le coup | 5 · 9 | 2 |
| `LedgeCatch`, `LedgeHang` | accroché, puis pendu par les mains, la tête dépasse à peine | 6 ; boucle de 48 | 1 ; 4 |
| `LedgeClimb`, `LedgeRoll`, `LedgeJump` | hissé, à plat ventre sur le bord, puis à genoux, en boule, ou d'un coup sur les mains | 30 ; 46 ; 6 | 4 ; 10 ; 2 |

- **`HitLight` et `HitHeavy` ne sont pas des états :** le moteur nomme `Tumble` (en l'air) ou `Stunned` (au sol) tout coup reçu. Ce
  sont des pistes d'entrée, choisies selon l'étourdissement (22 ticks ou moins dans l'essai : petit coup). En l'air, le gros
  coup joue ses 16 premières images, puis il tournoie.
- **La roulade va toujours vers l'arrière :** le moteur le retourne dès la première image (`beginMove` avec le regard opposé).
- **La proie est à 2 studs, et les têtes en font plus de deux :** pendue tête en avant, elle disparaissait derrière celle du
  teneur. Tête en arrière, les deux visages se voient. `taut` fait arriver le fil sur la proie quelle que soit la pose.
- **Grand lancer, un tour sans dessin de tour (issue #128) :** le corps renversé du lancer avant, la canne et le fil tendu, montrés tels quels puis en miroir. La
  proie pend au bout du fil : `HOOKS` (puis `hooks` dans `Tracks.json`) dit où, image par image, et `Client.HookedPrey` l'y suit, retournée quand elle passe derrière.
  Lâchée, il se retourne vers elle : c'est le dessin du lancer avant. **Il manque** : un dessin de profil fuyant (de face ou de dos) entre deux côtés, qui
  demanderait un mème validé.
- **Un Chud projeté par le Novice** suit ses mains, à plat (`PoseController.thrownBody`, `carriedFeet` dans `Client.DrawnFighters`) : le dessin de la proie, tourné selon le
  buste que donne le geste.
- **Rebord :** mains 4,6 studs au-dessus des pieds, bord à 0,5 stud devant (`EDGE`, `EDGE_Y`). Avant l'attaque, la montée se joue
  en 20 images au lieu de 30.
- **Accroupis distincts en noir :** bouclier, boule, réceptions diffèrent d'au moins 50 % deux à deux. Le bouclier tient dans
  2,82 studs, pour une bulle de 3,3 quand la réserve est pleine ; il en dépasse quand elle est presque vide.
- **Larme :** effondrement du smash avant, `ShieldBreak`, `HitHeavy`, `Stunned`, nulle part ailleurs.

#### De face : Truth Nuke et Chuddha

Décisions de l'utilisateur, 2026-12-29, après son essai en jeu (« plutôt pas mal ») :

- **Truth Nuke d'après son image** : visage de face qui remplit le dessin, dents serrées, cigare fumant, champignons orange et
  jaunes, « TRUTH NUKE!! » en capitales rouges à la main. Remplace le boîtier à bouton rouge, le champignon blanc et le titre doré
  sur bandeau noir. L'image reste hors du dépôt.
- **Chuddha face à la caméra, en robe orange** « juste le temps de l'animation » : de profil, « visuellement ça fait bizarre ».
  Serein, jamais moqueur, aucun symbole religieux.

Comment c'est fait (`chud_front.py`) :

- **Un corps de face est une seule pièce qui remplace les quinze du profil** (`WHOLE`, `REPLACED`). Le passage se fait en un dessin,
  sans morceau qui dépasse. La pose du profil ne sert plus qu'à tenir le squelette.
- **Trois têtes de face** (`FaceTeeth`, `FacePuff`, `FaceCalm`), mêmes traits, seules la bouche, les paupières et les sourcils
  changent. La règle « tête A partout » garde donc deux exceptions, ces deux spéciaux.
- **Le côté du lancer se lit en noir** : la bombe couchée, puis le bras tendu, le cigare et la fumée partent tous du côté où il
  regardait.
- **La mèche touche la braise** : `BOMB_AT` place la bombe depuis le bout du cigare (`EMBER`, `FUSE`).
- **Couleur du joueur** : t-shirt pour la Truth Nuke, liseré de la robe pour Chuddha.

**La bombe et son explosion** (`chud_objects.py`, `ChudNuke.fbx`) n'ont pas d'os : chaque dessin est une pièce centrée sur
l'origine. Explosion en 6 dessins (3 · 4 · 6 · 16 · 9 · 7 images), dans le rayon de 3,5 studs du kit à 0,15 près. Seul le rendu
dure, le coup touche au premier tick. **Le titre se pose face à la caméra et ne se retourne jamais avec le lanceur** : sans fond,
il ne peut pas être peint face par face comme « 29 », les lettres de l'autre côté dépasseraient entre les siennes. « 29 » et
« TRUTH NUKE!! » sont les deux seuls textes permis.

### Accessoires des coups

- **Derrière la tête, devant le buste** (`LAYERS`, `chud_props.py`) : le visage reste dégagé sans régler chaque pose, et la jambe
  proche et les mains passent devant l'objet, donc elles le tiennent. Devant la tête, le clavier et les courbes cachaient le
  visage dans la moitié des coups.
- **Prise en main :** `hands` pose les poings sur des points visés, `grip` y attache l'accessoire par un point de son dessin
  (`chud_rig.py`). Pour déplacer l'objet, déplacer les mains.
- **Pas plus loin que la zone de frappe :** un accessoire qui dépasse nettement ment sur la portée (la souris du premier essai
  allait 1 stud trop loin).
- **Une couleur au plus**, quand elle sert à reconnaître l'objet : écran bleu, courbes verte et rouge, flammes orange.
- **Pièce redessinée** (`REPLACED`, `chud_model.py`) : tête grossie, main géante, bras croisés remplacent des pièces du corps le temps
  d'un dessin. Des bras croisés ne se lisent pas avec les bras articulés, vus de profil : il fallait un dessin à eux.
- **Une pièce par palier de charge** (`CHARGED`) : elle se montre de `from` à `until` ticks. Dans le `.blend`, un dessin de frappe
  montre toutes les tailles à la fois ; le jeu et les rendus n'en gardent qu'une (`at_charge`).

### Fabriquer

```bash
"$B" -b --factory-startup -P tools/blender/build_chud.py                        # .blend, .fbx, texture, rig.json, mesures
"$B" -b --factory-startup -P tools/blender/build_chud.py -- --mesures --tete B  # mesures seules, tête de face
"$B" -b --factory-startup -P tools/blender/sheet_chud.py -- references/chud smash --brouillon  # planche rapide, sans vidéo
"$B" -b --factory-startup -P tools/blender/sheet_chud.py -- references/chud     # tetes, modele, idle, run, smash, demitour
"$B" -b --factory-startup -P tools/blender/reel_chud.py -- references/chud parcours sauts planches walk  # déplacements avec trajectoire
"$B" -b --factory-startup -P tools/blender/reel_attacks.py -- references/chud impacts TiltUp video:TiltUp  # tous les impacts, une planche, une vidéo
"$B" -b --factory-startup -P tools/blender/reel_attacks.py -- references/chud attaques  # les vidéos déjà montées, à la suite
"$B" -b --factory-startup -P tools/blender/reel_attacks.py -- references/chud --serre objets Roll Hold  # planches cadrées de près
"$B" -b --factory-startup -P tools/blender/reel_states.py -- references/chud nuke shield lot2  # situations, puis toutes à la suite
"$B" -b --factory-startup --python-exit-code 1 -P tools/blender/slim_fbx.py -- assets/characters/Chud/Chud  # .fbx comparé au .blend
```

`lineart.py` : outils de dessin (courbes, traits, contours, feuilles) ; `chud_model.py` : pièces du corps et jetons ;
`chud_props.py` : accessoires des coups ; `chud_rig.py` : squelette plat, prise en main, poses communes ; `chud_anims.py` :
déplacements et smash avant ; `chud_attacks.py` : les autres coups ; `chud_states.py` : spéciaux, prises, défense, coups reçus,
rebord ; `chud_front.py` : corps et têtes de face ; `chud_objects.py` : bombe et explosion ; `slim_fbx.py` : export allégé et son contrôle ; `build_chud.py` : fichiers et contrôles (code de sortie 1 si
une limite est dépassée) ; `sheet_chud.py` : rendus ; `chud_sprites.py` : dessins sur fond transparent, gardés un par un dans le
dossier temporaire du système ; `reel_attacks.py` : planches, et vidéos des coups ; `reel_states.py` : vidéos des autres pistes en situation ; `chud_scene.py` : leur décor commun. Les dessins
de `chud_sprites.py` sont rendus par Workbench en couleurs plates : dix fois plus vite qu'avec l'éclairage, et plus près du jeu.
`reel_chud.py` : vidéos des déplacements. Il suit les étapes de `Shared.Movement` sur un sol plat, avec les valeurs lues dans
`Characters/Novice`, et retrouve celles du jeu (départ 37,69 studs/s, saut haut 15,82 studs) ; chaque dessin est rendu une
fois, gardé dans le dossier temporaire du système, puis posé image par image. Lancer les rendus un par un : la mémoire du
poste limite.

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
- **Accessoires masquables :** `ChipsA` à `ChipsD` (les quatre étages de la pile), `ChipsBurst` (l'éclat de l'impact) et
  `ChipsFloor` (les jetons tombés), attachés au `HumanoidRootPart`, et `Tear` (la larme), attachée à `Head`. Une piste Roblox ne sait pas cacher une pièce : `rig.json`
  (`props`) donne les ticks de charge et, piste par piste, les images où chacune se montre. Dans le `.fbx`, l'os est réduit à rien.
  Ceux des coups suivent la même règle (« Accessoires des coups »).
- `sheet_chud.py … --larme` montre la larme partout, pour le portrait ou l'écran de défaite.

### Mesures (2026-12-29, `build_chud.py`)

| Mesure | Valeur | Limite |
|---|---|---|
| Hauteur / épaisseur totale | 5,36 / 0,53 stud | 5,0 à 5,5 / 0,55 |
| Triangles du corps, tête A / tête B | 5 048 / 5 560 | 6 000 (plus que les 2 500 visés : chaque trait est un volume) |
| Triangles des accessoires | 33 108, dont 3 412 pour les jetons et la larme ; peu se montrent à la fois | aucune |
| Endroits où un aplat clair touche le fond sans trait, toutes poses, des deux côtés | 0 | 0 |
| `Idle` | 86 images, 4 dessins : garde 28, épaules qui tombent 8, tête basse 36, soupir 14 | 3 ou 4 dessins, 72 à 96 images |
| `Run` | 18 images, 8 dessins, `groundSpeed` 24 | 8 dessins |
| `Run`, écart du point d'appui d'un dessin au suivant / recul pendant une tenue, à 24 studs/s | 0,004 / 0,40 stud | 0,02 / 0,42 |
| Glisse du pied posé, marche (18,77) / course (34,41 studs/s), vitesses d'avant l'issue #113 | 8,8 / 10,5 studs/s, acceptée ; environ 6,8 / 6,8 à 16,75 / 30,71 | aucune |
| Pas par seconde, marche / course | 6,0 / 6,7 | aucune |
| `Walk` | 20 images, 8 dessins, `groundSpeed` 10 ; écart du point d'appui 0,004 stud, recul pendant une tenue 0,33 | 8 dessins, 0,02 / 0,42 |
| `Skid` | 2 dessins : tête lancée vers l'avant 3, puis rejetée en arrière, tenu (le freinage dure 23 images ; il sert aussi au demi-tour et à la fin d'un départ) | 2 dessins |
| `JumpSquat` / `Land` | 3 images, 1 dessin / 4 images, 2 dessins | durée de l'état |
| `Jump` / `JumpBack` / `AirJump` / `AirJumpBack` | section « Sauts du Chud » | montée, 60° et 2,8 studs au plus |
| `Fall` | boucle de 18 images, 4 dessins : bras aspirés vers le haut, jambes qui pédalent | 4 à 8 dessins |
| `FastFall` | 2 dessins : il se resserre 2, puis tombe comme un clou, pieds en bas, bras plaqués, tête enfoncée, tenu | 3 dessins |
| `RunStart` | 14 images, 3 dessins : le corps part et la tête reste derrière 5, elle le rattrape 5, puis 4 | `dashTicks` |
| `SkidRecover` / `LandRecover` | 10 images, 2 dessins / 14 images, 3 dessins | 3 dessins |
| Retour au repos après réception, part de silhouette changée à chaque dessin | 73, 67, 57, 17 % (88 % sans transition) | sous le passage direct |
| Silhouettes en l'air, part qui diffère, dans le pire cas : chute / chute rapide, saut en l'air avant / arrière, saut arrière au sol / en l'air | 46 %, 46 %, 50 % ; toutes les autres paires 51 % ou plus | 40 % |
| `SmashForwardCharge` | 60 images (la durée maximale dans le jeu), étages aux ticks 0, 15, 30, 45 | 60 images |
| Charge, images par dessin / trajet de la tête, palier par palier | 7,5 · 7 · 5 · 4 / 0,20 · 0,45 · 0,76 · 1,08 stud | cadence et trajet croissants, 4 images au moins, 1,2 stud au plus |
| Surface de la pile par palier | 1,1 / 2,5 / 4,1 / 5,7 studs² | + 20 % à chacun |
| `SmashForward` | 3 dessins : préparation 11, impact 16, effondrement 14 | 3 ou 4 dessins, durées du kit |
| Avant de la silhouette à l'impact, pleine charge et sans charge | 5,16 studs, maximum de la piste (zone : 5,8) | 4,7 au moins |
| Zone de chaque image de frappe, distance de son centre au dessin | 0,05 stud | 0,55 |
| Zone avancée couverte à l'impact, pleine charge / sans charge | 71 % / 50 % | relevé |
| Sans charge, impact | un seul volume tenant au corps, plus 2 jetons détachés | 3 détachés au plus |
| Mouvement pendant une tenue | 0 | 0 |

Part de silhouette qui change d'un dessin au suivant (le déplacement du corps compte) :

| Passage | Changement |
|---|---|
| Repos, d'un dessin au suivant | 32 à 75 % |
| Course, d'un dessin au suivant | 51 à 75 % |
| Marche / chute, d'un dessin au suivant | 24 à 40 % / 35 % |
| Charge → préparation | 86 % |
| Préparation → impact → effondrement | 97 %, 74 % |
| Effondrement → garde | 99 % |

### Pièges

- **Poids du `.fbx` :** ce sont les pistes qui pèsent, pas les triangles. L'exporteur de Blender écrit chaque os à chaque image ;
  avec une cinquantaine d'accessoires presque tous cachés, 32 pistes faisaient 14,2 Mo dont 11,2 d'animation. `slim_fbx.py`
  n'écrit que ce qui change ou diffère du repos : 31,6 Mo avec l'ancien export pour les 61 pistes, 11,5 avec celui-ci (14,0 depuis les dessins de face). Écart nul au réimport.
- **Comparer des pistes dans Blender :** en changeant d'action, un canal absent garde la valeur de la piste d'avant. Remettre le
  squelette au repos entre deux pistes (`slim_fbx.rest`), sinon on croit à une erreur d'export.
- **Code de sortie de Blender :** il vaut 0 même quand le script plante. Ajouter `--python-exit-code 1`.
- **Interpolation constante :** les pistes ne valent que sans interpolation. L'export `.fbx` échantillonne à chaque image ;
  à l'import, garder des clés `Constant`, sinon la saccade se brouille.
- **Ombres :** les feuilles, à un centième de stud, s'ombrent entre elles. Les rendus coupent les ombres portées
  (`visible_shadow`) ; dans le jeu, `CastShadow = false` suffit (vérifié dans Studio le 2026-12-29).
- **Couleurs franches dans le jeu :** une matière éclairée bleuit les blancs et grise les noirs. `Neon` les garde francs,
  mais le blanc pur déclenche le bloom : visage brûlé, noirs lavés. Un gris `Neon` de 0,61 s'affiche blanc sans halo ; la
  courbe est raide (0,20 → 27, 0,32 → 90, 0,40 → 153, 0,48 → 203, 0,60 → 241 sur 255) : convertir chaque couleur, t-shirt
  compris (`Shared.Drawn.NeonColor`). Si l'éclairage ou le bloom de la place change, refaire la courbe **et republier** : les
  couleurs fixes sont dans les maillages.
- **Couches vues de loin :** aux écarts du modèle, aucun mélange de couches visible sur des captures à 41 et 124 studs (zoom
  le plus serré et le plus large). Non jugé en mouvement.
- **Couleurs mêlées :** deux aplats de couleurs différentes dans le même plan scintillent. Les étages 1 et 3 partagent un
  plan, les étages 2 et 4 un autre : dans une paire, ils ne se croisent jamais (`place`, contrôlé par `chipsCrossed`).
- **Une masse, pas des jetons :** des jetons épars couvrent mieux la zone de frappe sur le papier (64 % au lieu de 48 %
  sans charge), mais on ne voit plus rien pousser. Garder un bloc plein au contact des mains.
- **Noir qui dépasse :** un trait sous une feuille plus petite que lui laisse un arc parasite (épaule, manche). Le
  contrôle de contour ne le voit pas : regarder la planche `modele`, lignes « pli ».
- **Larme :** gardée dans le verre, elle passe pour un iris bleu à la taille du jeu. Elle doit couler sous la monture.
- **Appui en course :** pose tenue, le pied avance avec le corps. Tenir une pose d'appui 2 ticks au plus, et reculer le
  pied d'exactement `ticks × 0,4` stud à la suivante.
- **Bras devant le visage :** levés vers l'avant, les bras proches cachent la tête, plus large que les épaules. En l'air,
  les envoyer derrière la tête.
- **Transitions :** `LEADS` (`chud_anims.py`) dit quelle piste d'entrée jouer selon l'état d'origine, comme les `leads` d'un
  jeu d'animations. Sans elles, le repos arrive d'un coup après `Land` (4 images) et `Skid`.
- **Charge :** les mains portent la pile (`carried` la recalcule depuis les poignets). Déplacer la pile à la main la
  détache dès que la pose change.
- **Bras courts, objet au-dessus de la tête :** les poings n'arrivent qu'au milieu du crâne. Renverser la tête en arrière
  (`TiltUp`, `SmashUp`) ou la baisser (`AirUp`) dégage la place, et donne une raison au geste.
- **Jambe levée plus haut que le bassin :** viser le genou « vers l'avant » retournait la jambe en miroir. `FlatRig.knee_axis` le
  garde du même côté ; le contrôle « corps toujours dans le plan » le détecte.
- **Bras courts, grosse tête :** à l'impact, basculer la tête en arrière, sinon elle couvre les mains.
