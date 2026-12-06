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
  QWERTY, flèches) déplacer, Espace ou Z/W sauter, S ou flèche bas descendre ; J attaque, K spécial, L bouclier
  réservés au combat.
- **Mouvement du premier personnage :** marche, course, saut court ou haut selon la durée d'appui, double saut, chute
  rapide, traversée des plateformes par le bas et descente avec la touche bas. Accroche au rebord, bouclier et esquive
  viennent avec le combat.
- **Animations :** pistes R15 par défaut de Roblox branchées sur les états du mouvement, le temps de valider le
  ressenti ; les animations originales (Blender) font l'objet d'un chantier à part, validé sur vidéo.

Choix techniques qui en découlent :

- **Personnage :** rig R15 aux proportions fixes pour tous (mêmes hitbox), habillé aux couleurs du joueur.
- **Contrôleur sur mesure :** le déplacement n'utilise pas la physique du `Humanoid`. Une simulation à pas fixe (60 Hz),
  en fonctions pures dans `src/shared`, calcule position et vitesse dans le plan à partir des entrées, des stats du
  personnage et de la géométrie du stage.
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
