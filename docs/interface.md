# Interface

Direction artistique « Plein cadre » (issue #161), choisie par l'utilisateur le 2026-12-31 parmi trois : un jeu de combat de console de la fin
des années 90, tout en biais et en aplats, les chiffres posés à même l'image. Seul le HUD de combat est fait ; menu, sélection du personnage, fin
de partie, panneau des bots et boutons de la barre du haut gardent l'ancien style jusqu'à leur lot.

## Décisions

Décisions de l'utilisateur (2026-12-31) :

- À l'arrivée, un menu : Combat, Entraînement, Commandes. L'écran de sélection remplacera les boutons de personnage pendant la partie.
- Fin de partie sans podium : seuls le ou les gagnants, en grand, avec la place d'une future animation de victoire par personnage.
- Écran de fin de 10 s ; ajout et niveau des bots dans la sélection, action et dégâts dans le panneau en jeu.

Règles de la direction :

- **Un seul angle**, 18° avec la verticale, haut vers la droite. Angles vifs, contours noirs épais.
- **Une forme par joueur** (disque, losange, triangle, hexagone) en plus de sa couleur et de son numéro : on se reconnaît sans la couleur.
- **Deux polices** : Luckiest Guy pour les chiffres et les titres, Titillium Web au plus gras pour les noms et les étiquettes.
- Rien de Nintendo à l'écran : ni logo, ni emblème, ni police copiée.

## Modules

| Module | Rôle |
|---|---|
| `Shared.InterfaceConfig` | Couleurs, polices, angle, forme de chaque joueur : pour toute l'interface |
| `Shared.ShapeGeometry` | Pur : bande biaisée, disque, losange, triangle, hexagone et leur contour, décrits en rectangles |
| `Client.InterfaceShapes` | Dessine ces formes, et convertit couleurs et polices : à reprendre pour les menus |
| `Shared.HudConfig` | Places, tailles, couleurs du pourcentage, durées des mouvements |
| `Shared.HudLayout` | Pur : forme et échelle selon l'écran, place d'un joueur d'après sa couleur |
| `Shared.HudState` | Pur : état d'un combattant, et ce qui vient de lui arriver |
| `Shared.HudMotion` | Pur : grossissement, tremblement, couleur, chute d'une tête, d'après l'heure |
| `Client.HudPanel` | Bloc d'un combattant |
| `Client.HudController` | Rangée des blocs, bandeau de fin de partie, place occupée à l'écran |

## HUD de combat

Un bloc par combattant : emblème numéroté, une tête par vie (vignette du personnage joué), pourcentage, nom.

| État | À l'écran |
|---|---|
| Vie perdue | l'emblème blanchit, la tête saute puis tombe hors du HUD, un rond vide la remplace, le pourcentage redescend à 0 |
| Dernière vie | étiquette rouge « DERNIÈRE VIE » (« DERNIÈRE » au téléphone), tête cernée de rouge |
| Éliminé | emblème vidé, « ÉLIMINÉ » à la place du pourcentage, nom éteint |
| Entraînement, hors partie | étiquette noire à la place des têtes |
| Mannequin de mesure | disque à sa couleur, sans numéro |

- **Pourcentage** : `Shared.PercentFormat` (partie entière en grand, décimale et « % » en petit) et une couleur continue de blanc à rouge. Le haut
  de l'échelle est plus vif qu'avant : cerné de noir, le rouge sombre ne se lisait plus.
- **Dégâts** : le chiffre grossit de 1,15 à 1,45 fois et tremble selon les dégâts reçus d'un coup (de 2 à 18 points). Un coup pris pendant le
  précédent repart de l'échelle du moment, plafonnée. Il grossit vers son emblème (`HIT_PIVOT`) pour ne jamais toucher le voisin.
  Au-dessus de 120 %, il tremble sans arrêt. Une hausse de 45 points ou plus n'est pas un coup (le plus gros en fait 30) mais un pourcentage donné
  par le panneau des bots : il s'affiche sans bouger.
- **Mouvements réduits** (réglage de Roblox) : tout devient un fondu de 0,1 s.
- **Tout est calculé d'après l'heure**, jamais en ajoutant à l'image d'avant : rien ne dérive. Un bloc au repos n'est pas redessiné.

### Tailles

| Écran | Forme | Hauteur |
|---|---|---|
| Hauteur de 720 points ou plus | grande, échelle 1 | 102 points |
| Fenêtre moins haute | grande, échelle 0,85 au moins | 87 points au moins |
| Petit côté sous 480 points, ou fenêtre trop étroite | petite, sans noms | 50 points sur un Galaxy A06 (705 × 338) |

Au téléphone, 143 points restent libres dans chaque coin du bas pour les contrôles tactiles (issue #88). `HudController.screen()` donne la place
couverte à la caméra, qui cadre au-dessus (`docs/stage-camera.md`, « Caméra ») : elle ne bouge pas pendant un mouvement du HUD.

### Mesures (2026-12-31, Studio)

| Mesure | Avant | Après |
|---|---|---|
| Hauteur sur ordinateur | 102 points | 102 points |
| Hauteur sur Galaxy A06 | 102 points | 50 points |
| Instances à quatre | 30 | 552 |
| Scripts, quatre blocs en plein mouvement | non mesuré | 0,07 ms par image |

Temps d'image, HUD affiché ou masqué : écart sous le bruit de mesure (± 3 ms sur un poste chargé, 1080p). Non mesuré sur un vrai téléphone. Les
vignettes font l'essentiel des instances (trois par combattant).

## Pièges

- **Découpe des formes** : un cadre droit découpe un contenu tourné seulement si `StarterGui.ClipsDescendantsSupportsRotation` est activé. Il l'est par
  `default.project.json` ; aucun script ne peut le lire ni l'écrire. L'inverse n'existe pas : un cadre tourné ou arrondi ne découpe rien.
- **`TextSize` compte la hauteur de ligne** : à lettres égales, Titillium Web se règle 1,52 fois plus haut que sur une maquette, Luckiest Guy à
  l'identique. Les lettres de Luckiest Guy occupent le haut de leur ligne : descendre le texte de 15 % de sa taille pour le centrer.
- **Texte enrichi** : `<font size>` n'accepte qu'un entier. Avec 12,5, Roblox affiche les balises (testé dans `Hud.spec`). L'épaisseur de
  `<stroke>` accepte une virgule.
- **Contour d'une forme** : la même, plus grande, derrière. Un `UIStroke` suivrait le cadre, pas la découpe.
- **Captures** : fenêtre Studio réduite, le décor 3D n'est plus dessiné et sort blanc.
