# Gameplay

Règles et valeurs du jeu. Ce document décrit ce qui est décidé ; les valeurs chiffrées vivent dans `src/shared`.

## Principes du genre

- **Plan de combat :** tout se joue dans le plan X/Y (`GameConfig.PLANE_Z`), vu de profil par une caméra qui ne tourne pas.
- **Dégâts en pourcentage :** un coup ajoute des dégâts au pourcentage de la cible ; plus il est haut, plus le coup
  suivant l'éjecte loin. Il n'y a pas de barre de vie.
- **Vie perdue :** un combattant qui sort des limites du stage (haut, bas, côtés) perd une vie et réapparaît.
- **Stage :** un sol principal plein et des plateformes traversables (on monte à travers, on descend en appuyant vers
  le bas).
- **Personnages :** chacun a ses stats de mouvement (vitesse, poids, sauts, vitesse de chute) et son kit de coups.

## Décisions

Décisions de l'utilisateur (2026-12-06) :

- **Caméra dynamique :** vue de profil qui ne tourne jamais ; elle se déplace et zoome pour garder tous les combattants
  à l'écran, sans sortir des limites du stage.
- **Contrôles :** clavier et manette pour la première version jouable, tactile plus tard. Clavier : Q/D (et A/D en
  QWERTY, flèches) déplacer, Espace ou Z/W (ou flèche haut) sauter, S ou flèche bas descendre, Maj gauche marcher ;
  J attaque, K spécial, L bouclier réservés au combat. Manette : stick gauche ou croix déplacer, A ou Y sauter, stick
  ou croix vers le bas descendre ; X attaque, B spécial, L1/R1 bouclier réservés au combat.
- **Mouvement du premier personnage :** marche, course, saut court ou haut selon la durée d'appui, double saut, chute
  rapide, traversée des plateformes par le bas et descente avec la touche bas. Accroche au rebord, bouclier et esquive
  viennent avec le combat.
- **Animations :** pistes R15 par défaut de Roblox branchées sur les états du mouvement, le temps de valider le
  ressenti ; les animations originales (Blender) font l'objet d'un chantier à part, validé sur vidéo.
- **Rig basique identique pour tous :** le personnage du joueur est remplacé par un rig commun, pas son avatar (ni
  ses vêtements, ni ses proportions). Plus simple pour les animations et les hitbox.

Choix techniques qui en découlent :

- **Personnage :** rig R15 en blocs de Roblox, aux proportions fixes, le même pour tous ; une couleur unie par point
  d'apparition distingue les joueurs (`GameConfig.PLAYER_COLORS`). Détail dans `docs/movement.md`.
- **Contrôleur sur mesure :** le déplacement n'utilise pas la physique du `Humanoid`. Une simulation à pas fixe (60 Hz),
  en fonctions pures dans `src/shared`, calcule position et vitesse dans le plan à partir des entrées, des stats du
  personnage et de la géométrie du stage.
- **Marche et course :** « appui franc » plutôt que double appui. Stick peu incliné : marche ; à fond : course. Au
  clavier et à la croix, la direction fait courir et `Maj gauche` tenue fait marcher.
- **Valeurs du premier personnage** (`Characters.Novice`, mesures dans `docs/movement.md`) : marche 10 studs/s, course
  24 ; saut court 5,5 studs (appui bref), saut haut 13,4 en 0,95 s (touche tenue), saut en l'air +11,4 (24,9 au
  total, pour une plateforme haute à 22) ; chute 45 studs/s, chute rapide 70 ; vitesse max en l'air 19 studs/s.
  Réglage du 2026-12-06 après le premier test de l'utilisateur, qui trouvait la gravité trop forte, la chute rapide
  trop violente et la course un peu rapide (premier jet : course 30, saut haut en 0,77 s, chute 62 et 100).
- **Inertie** (issue #9, choix de l'utilisateur du 2026-12-06 sur préréglages comparés en jeu ; détail, mesures et
  variantes écartées dans `docs/movement.md`) : des mouvements posés, où l'élan compte.
  - Au sol : pleine course en 0,20 s, arrêt en 0,20 s avec 2,2 studs de glisse (avant : 0,12 s et 0,15 s).
  - Demi-tour en course : l'élan se perd en 0,13 s sur 1,4 stud avant de repartir, pleine vitesse inverse en 0,33 s,
    sans temps d'arrêt (avant : 0,20 s au total).
  - Saut en course : la préparation du saut ne freine plus ; direction relâchée, on retombe avec 60 % de sa vitesse
    (avant : 0 %). Le saut haut en course porte à 19,2 studs (avant : 18,5).
  - En l'air : contrôle à 40 % de celui du sol, 0,40 s pour atteindre 19 studs/s, 0,80 s pour changer de sens (avant :
    0,22 s et 0,43 s) ; sans direction, l'air freine peu (10 studs/s par seconde).
  - Saut en l'air : il annule l'élan contraire à la direction tenue mais ne renvoie plus d'un coup dans l'autre sens.
  - Inchangés : course 24, marche 10, hauteurs et durées des sauts, chute 45 et chute rapide 70.
- **Stage en données :** un stage est une table (sol, plateformes traversables, limites d'éjection, points
  d'apparition, cadre de la caméra) que le serveur construit en pièces ; la simulation lit la même table.
- **Premier stage (test) :** un sol principal et deux plateformes traversables à des hauteurs différentes, en blocs
  unis. Disposition originale, sans reprise d'un stage existant.

## Feuille de route

1. Stage de test et caméra dynamique.
2. Mouvement du premier personnage.
3. Animations provisoires branchées sur les états.
4. Combat : coups, pourcentages, éjection, vies, bouclier, esquive, accroche au rebord.
5. Personnages : format de kit en données, deuxième personnage.
6. Partie : sélection du personnage, règles, HUD, fin de partie.
7. Bots, puis partie avec des joueurs au hasard (matchmaking).
8. Animations originales, sons, habillage des stages.
