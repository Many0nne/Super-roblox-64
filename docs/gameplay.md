# Gameplay

Règles et valeurs du jeu. Ce document décrit ce qui est décidé ; les valeurs chiffrées vivent dans `src/shared`.

## Principes du genre

- **Plan de combat :** tout se joue dans le plan X/Y (`GameConfig.PLANE_Z`), vu de profil par une caméra qui ne tourne pas.
- **Dégâts en pourcentage :** un coup ajoute des dégâts au pourcentage de la cible ; plus il est haut, plus le coup
  suivant l'éjecte loin. Il n'y a pas de barre de vie.
- **Vie perdue :** un combattant qui sort des limites du stage (haut, bas, côtés) perd une vie et réapparaît ; sans
  vie il est éliminé, et le dernier en jeu gagne.
- **Stage :** un sol principal plein et des plateformes traversables (on monte à travers, on descend en appuyant vers
  le bas).
- **Personnages :** chacun a ses stats de mouvement (vitesse, poids, sauts, vitesse de chute) et son kit de coups.

## Décisions

Décisions de l'utilisateur (2026-12-06) :

- **Caméra dynamique :** vue de profil qui ne tourne jamais ; elle se déplace et zoome pour garder tous les combattants
  à l'écran, sans sortir des limites du stage.
- **Contrôles :** clavier et manette pour la première version jouable, tactile plus tard. Clavier : Q/D (et A/D en
  QWERTY, flèches) déplacer, Espace ou Z/W (ou flèche haut) sauter, S ou flèche bas descendre, Maj gauche marcher ;
  J attaque ; L bouclier (tenu ; pressé en l'air : esquive aérienne) ; M saisie (; en QWERTY, L + J aussi) ; K spécial (haut, bas ou
  rien tenu). Manette : stick gauche ou croix déplacer, A ou Y sauter, stick ou croix vers le bas descendre ;
  X attaque ; L1/R1 bouclier et esquive aérienne ; R2/L2 saisie (L1/R1 + X aussi) ; B spécial.
- **Smash (issue #28, 2026-12-06) :** pas de bouton d'attaque forte. Direction tapée et attaque dans la même courte
  fenêtre (quelques images) donnent le smash, tenu il se charge ; sinon c'est un tilt. Manette : stick gauche donné
  d'un coup, ou stick droit. Attaque en pleine course : dash attack. Détail dans `docs/combat.md`, « Entrées ».
- **Mouvement du premier personnage :** marche, course, saut court ou haut selon la durée d'appui, double saut, chute
  rapide, traversée des plateformes par le bas et descente avec la touche bas. Accroche au rebord et esquive viennent
  avec le combat.
- **Animations :** pistes R15 par défaut de Roblox branchées sur les états du mouvement, le temps de valider le
  ressenti ; les animations originales (Blender) font l'objet d'un chantier à part, validé sur vidéo.
- **Référence d'animation (2026-12-29) :** un modèle animé fourni par l'utilisateur, gardé hors du dépôt, sert à juger
  les prochains personnages (rythmes, poses tenues, saut différent selon la trajectoire). Mode d'emploi et limites dans
  `docs/animations.md`, « Référence d'animation ».
- **Rig basique identique pour tous :** le personnage du joueur est remplacé par un rig commun, pas son avatar (ni
  ses vêtements, ni ses proportions). Plus simple pour les animations et les hitbox. Remplacé le 2026-12-28 par des
  modèles propres à chaque personnage (voir plus bas) ; reste en place tant que ces modèles sont des prototypes.
- **Première passe de combat** (issue #17) : kit « coups de base », sans coup spécial ni coup chargé : au sol neutre,
  avant, haut, bas ; en l'air neutre, avant, arrière, haut, bas. 3 vies par joueur, le dernier en jeu gagne, puis la
  partie recommence. Puis le bouclier (issue #18, au sol seulement, `docs/combat.md`), puis roulade, esquive
  aérienne, saisie et projections avant et arrière (issue #30) ; puis l'accroche au rebord (issue #22).
- **Prises et esquives** (issue #30, décisions de l'utilisateur du 2026-12-07 ; référence de genre : Super Smash
  Bros, Ultimate pour le moderne, dont on reprend comportements et ordres de grandeur) : roulade depuis le bouclier
  + direction ; esquive aérienne directionnelle (bouton du bouclier en l'air), intangible un instant, une par passage
  en l'air, fin plus longue dirigée que sur place, sans chute impuissante ni arrêt net (élan et dérive gardés) ; saisie par une touche dédiée ou bouclier
  + attaque, ratée = longue récupération ; maintien de 1,5 s à 0 % à 4,5 s à 100 %, écourté par le matraquage de la
  cible, petits coups ou projection avant/arrière pour le teneur ; un coup d'un tiers libère. Détail dans
  `docs/combat.md`.
- **Accroche au rebord** (issue #22, décisions de l'utilisateur du 2026-12-07 ; référence : Ultimate) : accroche
  automatique au bord d'un bloc plein en tombant, sans bouton ; depuis le rebord, remonter, sauter, lâcher, attaque
  de remontée, roulade de remontée ; contre l'abus, intangibilité de plus en plus courte à chaque accroche sans
  repasser par le sol (remise à zéro au sol ou touché), lâcher forcé au bout de 5 s. **Un seul combattant par rebord,
  règle de Melee/Brawl et non d'Ultimate** : tant qu'un combattant pend, un autre ne peut pas s'accrocher au même
  rebord ; il faut frapper l'occupant (après son intangibilité) pour qu'il lâche. Rester accroché devient une arme
  pour empêcher l'adversaire de revenir. Valeurs du préréglage A « équilibré » (choisi le 2026-12-07 parmi trois
  comparés en jeu) : portée 2,5 studs, intangible 1 s puis −0,33 s par accroche, remontée 0,5 s. Détail et mesures
  dans `docs/combat.md`.
- **Attaques spéciales** (issue #29, décisions de l'utilisateur du 2026-12-07 ; référence : Ultimate, comportements
  et ordres de grandeur) : chaque personnage a un **thème** qui habille ses spéciaux ; celui du Novice est
  **l'équipement des parties classiques de combat à coups de briques** (révision du kit le même jour : la brique et
  le contre, pas assez « univers Roblox », ont été retirés). Spécial neutre : **lance-fusée**, une fusée lente en ligne
  droite qui explose au contact d'un combattant ou du stage, ou en bout de portée, avec une petite zone d'éjection.
  Spécial haut : **gravity coil** tenu en main, un saut très haut avec une frappe légère au départ, puis une
  redescente flottante en **chute impuissante** ; il est rendu au sol, à l'accroche d'un rebord ou par un coup reçu.
  Spécial bas : **bombe à retardement**, posée ou lâchée, qui clignote de plus en plus vite et explose au bout de 2 s,
  poseur compris ; une seule à la fois. Fusée et bombe partagent la même explosion de zone, réutilisable par les
  autres personnages. Pas de spécial latéral. Poses provisoires qui rappellent le thème. Hauteur du coil, flottement
  du coil et vitesse de la fusée : préréglage A de chaque groupe retenu par l'utilisateur le 2026-12-07 (les groupes de
  comparaison et leurs touches ont été retirés). Détail et mesures dans `docs/combat.md`.
- **Deuxième personnage et modèles 3D** (issue #59, décision de l'utilisateur du 2026-12-28) : le deuxième personnage
  est le **Livreur de pizza**, jeune, sûr de lui et frimeur, en modèle low-poly dans l'esprit de la Nintendo 64. Le rig
  identique pour tous est abandonné : chaque personnage garde les mêmes articulations, avec des proportions propres.
  Encore à l'état de **prototype**, hors du jeu : un modèle et trois animations (repos, course, smash avant) à juger
  sur images. Détail dans `docs/characters.md`. **Rejeté par l'utilisateur le 2026-12-29** : c'est le Chud qui devient le
  deuxième personnage (ci-dessous).
- **Le Chud, deuxième personnage jouable** (issue #75, demande de l'utilisateur du 2026-12-29) : son propre kit, un
  accessoire du mème par coup, et trois spéciaux à lui : Truth Nuke, Chuddha et un **contre**, « Nothing ever happens ».
  Frappé bras croisés, il n'encaisse rien et rend le coup plus fort (× 1,3, de 8 à 30 dégâts) ; raté, il laisse une
  ouverture ; la saisie passe au travers ; en l'air, il ralentit sa chute une fois. Le contre avait été retiré du kit du
  Novice, il revient en brique générique du moteur. Mêmes déplacements, durées et dégâts que le Novice pour l'instant.
  Le Novice reste le personnage par défaut ; dans Studio, `C` échange les deux. Détail dans `docs/combat.md`.
- **Choix du personnage à l'écran** (issue #83, décision de l'utilisateur du 2026-12-29) : de petits boutons, un par personnage,
  avant et pendant la partie. Le changement est immédiat si le joueur ne risque rien (vie intacte, au sol et libre, ou partie
  finie ou pas commencée). Demandé en l'air ou pendant un geste, il s'applique à l'atterrissage tant que la vie reste intacte ;
  après un coup donné ou reçu, il vaut pour la prochaine apparition et peut être annulé d'ici là. Un vrai écran de sélection
  viendra plus tard. Manette : `Select` passe au personnage suivant. Détail dans `docs/combat.md`, « Choix du personnage ».

Choix techniques qui en découlent :

- **Personnage :** rig R15 en blocs de Roblox, aux proportions fixes, le même pour tous ; une couleur unie par point
  d'apparition distingue les joueurs (`GameConfig.PLAYER_COLORS`). Détail dans `docs/movement.md`.
- **Contrôleur sur mesure :** le déplacement n'utilise pas la physique du `Humanoid`. Une simulation à pas fixe (60 Hz),
  en fonctions pures dans `src/shared`, calcule position et vitesse dans le plan à partir des entrées, des stats du
  personnage et de la géométrie du stage.
- **Marche et course :** « appui franc » plutôt que double appui. Stick peu incliné : marche ; à fond : course. Au
  clavier et à la croix, la direction fait courir et `Maj gauche` tenue fait marcher.
- **Valeurs du premier personnage** (`Characters.Novice`, mesures dans `docs/movement.md`) : marche 18,8 studs/s, départ
  de course 42,2 puis course 34,4 ; saut court 8,6 studs (appui bref), saut haut 17,7 en 1,22 s (touche tenue), saut en
  l'air +14,2 (31,9 au total, pour une plateforme haute à 22) ; chute 34 studs/s, chute rapide 55 ; vitesse max en l'air
  23,5 studs/s. Réglage du 2026-12-29, validé en jeu par l'utilisateur : proportions de Super Smash Bros. (Nintendo 64)
  rapportées à la taille du personnage. Le départ de course est immédiat, et **les sauts ne gardent pas l'élan** : la
  direction tenue donne leur vitesse, au sol comme en l'air.
- **Inertie** (issue #9, choix de l'utilisateur du 2026-12-06 ; **remplacée pour `Novice` par le réglage du 2026-12-29**,
  toujours disponible pour un autre personnage par ses stats ; détail et variantes écartées dans `docs/movement.md`) :
  des mouvements posés, où l'élan compte.
  - Au sol : pleine course en 0,20 s, arrêt en 0,20 s avec 2,2 studs de glisse (avant : 0,12 s et 0,15 s).
  - Demi-tour en course : l'élan se perd en 0,13 s sur 1,4 stud avant de repartir, pleine vitesse inverse en 0,33 s,
    sans temps d'arrêt (avant : 0,20 s au total).
  - Saut en course : la préparation du saut ne freine plus ; direction relâchée, on retombe avec 60 % de sa vitesse
    (avant : 0 %). Le saut haut en course porte à 19,2 studs (avant : 18,5).
  - En l'air : contrôle à 40 % de celui du sol, 0,40 s pour atteindre 19 studs/s, 0,80 s pour changer de sens (avant :
    0,22 s et 0,43 s) ; sans direction, l'air freine peu (10 studs/s par seconde).
  - Saut en l'air : il annule l'élan contraire à la direction tenue mais ne renvoie plus d'un coup dans l'autre sens.
  - Inchangés : course 24, marche 10, hauteurs et durées des sauts, chute 45 et chute rapide 70.
- **Combat** (issue #17 ; format, formules, mesures et pièges dans `docs/combat.md`) :
  - Un coup est une table de données (durées en images, zones, dégâts, angle, éjection) ; le kit de
    `Novice` compte neuf coups, chacun avec un rôle : Direct (rapide et faible), Coup d'élan (lent et fort), Montant
    (anti-aérien), Balayage (soulève), Toupie (tout autour), Fauchée (approche), Ruade (arrière, forte), Percée
    (verticale), Talon plongeant (vers le bas).
  - Un coup au sol immobilise (le combattant glisse sur son élan), sauf l'attaque en course, qui le pousse (issue #47) ; un coup aérien garde l'élan et s'interrompt à
    l'atterrissage, avec une courte récupération.
  - Éjection : la vitesse croît avec le pourcentage de la cible après le coup et avec les dégâts du coup (seuls et
    croisés avec le pourcentage, issue #36 : une charge pleine de smash fait sortir ~20 points plus tôt), et
    décroît avec le poids de la cible ;
    étourdissement proportionnel à la force ; pendant le vol, gravité allégée, frottement, influence légère de la
    direction tenue. Un coup assez fort met à terre (issue #103) : la cible culbute jusqu'au sol, s'écrase, reste allongée, puis
    se relève (haut ou bouclier), roule (côté) ou attaque. Bouclier pressé juste avant le sol : elle se rattrape. Détail
    dans `docs/combat.md`, « Mis à terre ».
  - À l'essai (issue #112, 2026-12-30) : les règles d'éjection de Super Smash Bros. (Nintendo 64), touche `V` dans Studio. A, le
    réglage actuel, reste celui du jeu. En B, la cible part vite et freine, reste étourdie plus longtemps, la direction tenue ne
    dévie plus son vol, et un coup faible la fait glisser au sol. Elle sort bien plus tôt (Coup d'élan 76 % au lieu de 117,
    Frappe lourde 38 % au lieu de 81). En attente du choix de l'utilisateur. Détail dans `docs/combat.md`, « Éjection de la
    référence ».
  - Usure des coups (issue #104, demande de l'utilisateur du 2026-12-30 ; règle de Super Smash Bros. sur Nintendo 64) : un coup
    qui vient de toucher fait × 0,75 de ses dégâts s'il est répété, et retrouve sa force à mesure que d'autres coups touchent
    (× 0,82, 0,89, 0,96, puis plein). Il éjecte donc moins et use moins le bouclier. Varier ses attaques paie. Rien ne l'affiche.
    Détail dans `docs/combat.md`, « Usure des coups ».
  - Vie perdue hors limites, réapparition invulnérable 2 s ; éliminé sans vie ; fin de partie puis relance 5 s après.
  - Pause à l'impact (issue #105, règle de Super Smash Bros. sur Nintendo 64) : l'attaquant et la cible se figent 5 images plus un
    tiers des dégâts infligés (6 pour un Direct, 13 pour un Coup de bélier à charge pleine), sauf sur une projection. Pendant ce temps,
    la cible peut se décaler : chaque coup sec d'une direction la déplace de 2,19 studs. Se décaler vers l'attaquant fait survivre
    un peu plus longtemps. Choisi le 2026-12-30 pour la fidélité à la référence, ressenti non confirmé par l'utilisateur. Détail dans
    `docs/combat.md`, « Pause à l'impact ».
  - Force d'éjection globale × 0,8 : choix de l'utilisateur du
    2026-12-06, après une partie de 13 minutes au réglage × 1 et sur recommandation (il n'a pas pu comparer les
    variantes en jeu, la touche de l'outil ne répondant pas chez lui ; il a confirmé ce choix et les variantes ont
    été retirées avec l'issue #18).
    À ce réglage, le Coup d'élan sort une cible inerte depuis le centre du stage à partir de 117 %, le Montant à
    partir de 203 %.
- **Stage en données :** un stage est une table (sol, plateformes traversables, limites d'éjection, points
  d'apparition, cadre de la caméra) que le serveur construit en pièces ; la simulation lit la même table.
- **Premier stage (test) :** un sol principal et deux plateformes traversables à des hauteurs différentes, en blocs
  unis.

## Feuille de route

1. Stage de test et caméra dynamique.
2. Mouvement du premier personnage.
3. Animations provisoires branchées sur les états.
4. Combat : coups de base, pourcentages, éjection, vies (fait, issue #17) ; bouclier (fait, issue #18) ; esquives
   et prises (fait, issue #30) ; accroche au rebord (fait, issue #22) ; spéciaux (fait, issue #29), dont le
   spécial haut qui sert de récupération.
5. Personnages : format de kit en données, deuxième personnage.
6. Partie : sélection du personnage, règles, HUD, fin de partie.
7. Bots, puis partie avec des joueurs au hasard (matchmaking).
8. Animations originales, sons, habillage des stages.
