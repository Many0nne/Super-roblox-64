# Interface

Direction artistique « Plein cadre » (issue #161), choisie par l'utilisateur le 2026-12-31 parmi trois : un jeu de combat de console de la fin
des années 90, tout en biais et en aplats, les chiffres posés à même l'image. Faits : le HUD de combat, le menu,
la sélection, les commandes, le panneau des bots et les boutons de la barre du haut. L'écran de fin de partie garde l'ancien bandeau jusqu'à son lot.

## Décisions

Décisions de l'utilisateur (2026-12-31) :

- À l'arrivée, un menu : Combat, Entraînement, Commandes. L'écran de sélection remplace les boutons de personnage pendant la partie.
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
| `Client.Menus.MenuKit` | Textes cernés, en volume ou à l'encre, bandes, champs, flèches, touches, rappels, zones à cliquer, entrées animées |
| `Client.InterfaceKit` | Vignettes des personnages, en rectangles |
| `Shared.HudConfig` | Places, tailles, couleurs du pourcentage, durées des mouvements |
| `Shared.HudLayout` | Pur : forme et échelle selon l'écran, place d'un joueur d'après sa couleur |
| `Shared.HudState` | Pur : état d'un combattant, et ce qui vient de lui arriver |
| `Shared.HudMotion` | Pur : grossissement, tremblement, couleur, chute d'une tête, d'après l'heure |
| `Client.HudPanel` | Bloc d'un combattant |
| `Client.HudController` | Rangée des blocs, bandeau de fin de partie, place occupée à l'écran |

## Menus

Trois écrans plein cadre et deux boutons dans la barre du haut. Au menu, un joueur n'est pas dans la partie : les règles d'entrée et de sortie sont
dans `docs/combat.md`, « Entrer dans la partie, la quitter ».

| Écran | Contenu |
|---|---|
| Menu | `Combat` (sélectionné d'office), `Entraînement`, `Commandes`, joueurs en jeu. `Entraînement` s'éteint et dit « quand tu joues seul » si un autre joueur est en jeu |
| Sélection | une place par joueur (J1 à J4, à sa couleur et à sa forme), les personnages du registre, `Jouer`, `Menu` |
| Commandes | une ligne par action, clavier et manette, lues dans `InputConfig` |

- **Bots, dans la sélection** : `Ajouter un bot` sur une place libre ; le nom du bot (ou sa figure) change son personnage, `◄ Moyen ►` son niveau, `×`
  le retire. À plusieurs, la place dit « Bots : seulement seul ». À l'entraînement, le niveau ne se montre pas : ils ne se battent pas.
- **En jeu** : `Changer` (barre du haut, `C`, `Select` bref) ouvre la même sélection et la referme. Le combattant reste en jeu, vulnérable et sourd aux
  touches. Sous son nom, le joueur lit `En jeu`, `Dans un instant`, `Prochaine vie` ou `Prochaine partie`. `Menu` quitte la partie, sans confirmation.

| | Clavier | Manette | Doigt |
|---|---|---|---|
| Se déplacer | flèches, ou `ZQSD` et `WASD` | croix, stick gauche (tenu : il se répète) | |
| Valider | `Entrée`, `Espace` | `A` | toucher |
| Retour | `Retour arrière` (`Échap` est à Roblox) | `B` | `Menu`, `Retour` |

### Modules des menus

| Module | Rôle |
|---|---|
| `Shared.Menus.MenuConfig` | Textes (dont le titre du jeu, provisoire : `TITLE`, seul endroit), couleurs, touches, durées, personnages du menu |
| `Shared.Menus.MenuFlow` | Pur : enchaînement des écrans, et ce qu'il faut demander au serveur |
| `Shared.Menus.SelectionPlaces` | Pur : qui occupe chaque place, ce qu'elle dit, demande de chaque bouton |
| `Shared.Menus.MenuLayout` | Pur : place de chaque élément selon l'écran |
| `Shared.Menus.FocusMap` | Pur : bouton suivant dans une direction |
| `Shared.Menus.CommandSheet` | Pur : lignes des commandes |
| `Shared.Menus.Showcase`, `FigureConfig` | Pur : pose d'un personnage dans les menus ; caméra et éclairage |
| `Client.Menus.MenuController` | Ouvre et ferme les écrans, prend les touches, parle au serveur |
| `Client.Menus.MenuScreen`, `SelectScreen`, `CommandsScreen` | Dessin de chaque écran |
| `Client.Menus.Figures` | Personnages en `ViewportFrame` |
| `Client.Menus.TopbarButton`, `ChangeButton` | Boutons de la barre du haut (aussi celui des bots) |
| `Server.FigureService` | Corps en blocs des menus, un par personnage, dans `ReplicatedStorage.MenuFigures` |

- **Un personnage ajouté au registre** apparaît dans la sélection sans rien toucher : vignette, nom, figure. `showcase` (dans ses données) choisit ses
  poses parmi ses gestes ; sans lui, il est debout ou au repos. Un personnage à `drawings` est traité à l'encre (fond blanc, traits), les autres en volume.
- **Taille** : dessin de 1920 × 1080 points mis à l'échelle ; sous 480 points de petit côté, un autre de 705 × 338. Les colonnes s'étirent, rien ne se
  déforme. `tests/specs/Menus.spec.luau` essaie 13 écrans : rien ne sort, ne se recouvre, ni ne passe sous les boutons de Roblox ; 44 points au
  moins au doigt ; chaque bouton s'atteint aux flèches depuis tous les autres.
- **Une seule lecture de la sélection** : l'écran garde l'identifiant du bouton. S'il disparaît (bot retiré), le plus proche prend sa place.
- **Tant qu'un écran est ouvert** : `InputReader.setBlocked` rend le combat sourd, puis attend que toutes les touches soient relâchées ; la liste des joueurs
  et la discussion de Roblox, qui passeraient par-dessus, sont cachées.

### Mesures des menus (2026-12-31, Studio, poste chargé)

| Mesure | Valeur |
|---|---|
| Du démarrage du script client au menu affiché | 0 à 0,63 s (cinq essais) |
| Personnages du menu, serveur tout neuf | Novice 2,5 à 2,7 s, Chud 3,0 à 3,5 s (trois essais) : le premier corps est à fabriquer, les maillages à charger. Ils entrent dès qu'ils sont prêts |
| Rendu, processeur, médiane | menu 6,8 ms, sélection en pleine partie 16,5 ms, même partie sans écran 8,0 ms |
| Instances | menu 609, sélection avec deux bots 1 328 |

Fenêtre de Studio en arrière-plan, donc bridée : la cadence ne veut rien dire, et le rendu n'est qu'un ordre de grandeur. **Non mesuré** sur un vrai
téléphone, ni sur un serveur publié. **Non vérifié en jeu** : le réglage de Roblox qui réduit les mouvements (aucun script ne peut l'activer).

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

- **`TextSize` plafonne à 100**, sans erreur : au-delà, `MenuKit.text` agrandit le texte par un `UIScale`.
- **Un cadre qui découpe ne tourne pas** : une flèche ou un triangle n'existe que droit (`ShapeGeometry.arrow` tourne de 90 en 90). Les traits d'encre,
  qu'aucun cadre ne peut couper en biais, sont coupés par le calcul (`ShapeGeometry.rays`).
- **Deux moitiés d'une forme bord à bord** laissent passer un trait de fond : elles se recouvrent de 0,75 point.
- **Un corps dans un `ViewportFrame` n'est pas animé ni soudé** : `Figures` place chaque pièce d'après les articulations. Les cheveux sont tenus par une
  `Weld` qui part de l'accessoire, à lire à l'envers.
- **Les mains du Novice ne se voient pas**, en jeu comme au menu : ses bras paraissent bleus jusqu'au bout. Les maquettes les montraient.
- **Clics simulés du MCP au téléphone** : donner `AbsolutePosition`, plus la largeur de l'encoche en x.

- **Découpe des formes** : un cadre droit découpe un contenu tourné seulement si `StarterGui.ClipsDescendantsSupportsRotation` est activé. Il l'est par
  `default.project.json` ; aucun script ne peut le lire ni l'écrire. L'inverse n'existe pas : un cadre tourné ou arrondi ne découpe rien.
- **`TextSize` compte la hauteur de ligne** : à lettres égales, Titillium Web se règle 1,52 fois plus haut que sur une maquette, Luckiest Guy à
  l'identique. Les lettres de Luckiest Guy occupent le haut de leur ligne : descendre le texte de 15 % de sa taille pour le centrer.
- **Texte enrichi** : `<font size>` n'accepte qu'un entier. Avec 12,5, Roblox affiche les balises (testé dans `Hud.spec`). L'épaisseur de
  `<stroke>` accepte une virgule.
- **Contour d'une forme** : la même, plus grande, derrière. Un `UIStroke` suivrait le cadre, pas la découpe.
- **Captures** : fenêtre Studio réduite, le décor 3D n'est plus dessiné et sort blanc, et les personnages des menus manquent.
