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

À compléter au fil des décisions de l'utilisateur.
