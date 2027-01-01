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
  à l'écran. Depuis le 2026-12-30 (issue #114), son cadre suit les règles de Super Smash Bros. (Nintendo 64), sans la rotation : de près un
  combattant fait 26 % de la hauteur de l'image (17 % avant). Règles, mesures et écarts dans `docs/stage-camera.md`, « Caméra ».
- **Combattant hors de l'image (issue #121, 2026-12-30) :** montré dans une bulle au bord de l'écran, à la couleur du joueur, avec une
  flèche vers lui, aux règles de Super Smash Bros. (Nintendo 64) (« tu fais pareil que Smash »). On peut donc se diriger et revenir sans se
  voir à l'image. Elle disparaît à la sortie des limites. Détail dans `docs/stage-camera.md`, « Bulle d'un combattant hors de l'image ».
- **Retour après une vie perdue (issue #124, 2026-12-30) :** d'en haut, sur un socle à la couleur du joueur, aux règles de Super Smash Bros.
  (Nintendo 64) (« tu essayes de te rapprocher le plus possible du moteur de Smash 64 »). On le quitte quand on veut, 6,5 s au plus, et les 2 s
  d'invulnérabilité commencent alors. L'action qui le fait quitter est perdue, sauf un spécial. Détail dans `docs/stage-camera.md`, « Réapparition ».
- **Tremblement de l'image (issue #120, 2026-12-30) :** à la perte d'une vie, au bouclier brisé, à la mise à terre et aux projections ; jamais sur un
  coup ordinaire. Coupé par le réglage de Roblox qui réduit les mouvements. Détail dans `docs/effects.md`, « Tremblement ».
- **Contrôles :** clavier et manette pour la première version jouable, tactile plus tard. Clavier : Q/D (et A/D en
  QWERTY, flèches) déplacer, Espace ou Z/W (ou flèche haut) sauter, S ou flèche bas descendre, Maj gauche marcher ;
  J attaque ; L bouclier (tenu ; pressé en l'air : esquive aérienne) ; M saisie (; en QWERTY, L + J aussi) ; K spécial (haut, bas ou
  rien tenu). Manette : stick gauche ou croix déplacer, A ou Y sauter, stick ou croix vers le bas descendre ;
  X attaque ; L1/R1 bouclier et esquive aérienne ; R2/L2 saisie (L1/R1 + X aussi) ; B spécial.
- **Smash (issue #28, 2026-12-06) :** pas de bouton d'attaque forte. Direction tapée et attaque dans la même courte
  fenêtre (quelques images) donnent le smash, qui part aussitôt, touche tenue ou non (la charge du 2026-12-06 est retirée,
  décision du 2026-12-30, issue #143) ; sinon c'est un tilt. Manette : stick gauche donné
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
- **Première passe de combat** (issue #17) : kit « coups de base », sans coup spécial : au sol neutre,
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
  viendra plus tard. Détail dans `docs/combat.md`, « Choix du personnage ». Boutons remplacés par l'écran de sélection le 2026-12-31 (ci-dessous).
- **Bots d'entraînement** (issue #145, demande de l'utilisateur du 2026-12-30) : un joueur seul ajoute jusqu'à trois adversaires depuis
  l'écran. Immobiles ou répétant un geste, ils se jouent hors partie ; « Se bat » lance une vraie partie. Détail dans `docs/bots.md`.
- **Menu et sélection** (issue #161, 2026-12-31). Décidé par l'utilisateur : un joueur qui arrive voit le menu (Combat, Entraînement, Commandes) ; l'écran de
  sélection remplace les boutons de personnage. Retenu pour la réalisation, à confirmer en jeu :
  - au menu, on n'est pas dans la partie ; « Combat » et « Entraînement » mènent à la sélection, puis « Jouer » ;
  - Combat : les bots se battent ; seul et sans bot, le stage. Entraînement : ils ne se battent pas, et on n'y perd pas de vie, même sans bot ;
  - les bots et leur niveau, un par bot, se choisissent dans la sélection ; l'action et les dégâts, dans le panneau en jeu ;
  - `Changer` (`C`, `Select` bref) ouvre la sélection en pleine partie ; on y reste vulnérable ;
  - quitter une partie disputée la perd : on attend la suivante, et le dernier adversaire en vie gagne aussitôt.
  Détail dans `docs/interface.md`, « Menus », et `docs/combat.md`, « Entrer dans la partie, la quitter ».

Choix techniques qui en découlent :

- **Personnage :** rig R15 en blocs de Roblox, aux proportions fixes, le même pour tous ; une couleur unie par point
  d'apparition distingue les joueurs (`GameConfig.PLAYER_COLORS`). Détail dans `docs/movement.md`.
- **Contrôleur sur mesure :** le déplacement n'utilise pas la physique du `Humanoid`. Une simulation à pas fixe (60 Hz),
  en fonctions pures dans `src/shared`, calcule position et vitesse dans le plan à partir des entrées, des stats du
  personnage et de la géométrie du stage.
- **Marche et course :** aux règles de Super Smash Bros. (Nintendo 64) depuis l'issue #117 (demande de l'utilisateur du 2026-12-30). Une
  direction **donnée d'un coup sec** (au clavier, tout nouvel appui) lance un départ, puis la course si elle reste tenue ; tenue depuis
  l'air ou pendant un coup, elle fait marcher. `Maj gauche` fait toujours marcher. Alterner vite gauche et droite donne un départ à chaque
  changement et reste sur place. Un départ lâché va à son terme (9,4 studs). En pleine course, le demi-tour prend 22 images et le
  freinage 23 : on ne peut alors que sauter. L'atterrissage bloque 4 images, 8 après une chute rapide. Détail dans `docs/movement.md`,
  « Déplacement au sol ».
- **Valeurs du premier personnage** (`Characters.Novice`, mesures dans `docs/movement.md`) : marche 16,8 studs/s, départ
  de course 37,7 puis course 30,7 ; saut court 7,7 studs (appui bref), saut haut 15,8 en 1,22 s (touche tenue), saut en
  l'air +12,8 (28,5 au total, pour une plateforme haute à 17,9) ; chute 31 studs/s, chute rapide 49 ; vitesse max en l'air
  20,9 studs/s. Proportions de Super Smash Bros. (Nintendo 64) rapportées à la taille du personnage ; validées en jeu par l'utilisateur le
  2026-12-29, puis ramenées de 12 % à l'échelle exacte (issue #113, sa demande du 2026-12-30 : « tu fais pareil que Smash »). Le départ de course est immédiat, et **les sauts ne gardent pas l'élan** : la
  direction tenue donne leur vitesse, au sol comme en l'air.
- **Inertie** (issue #9, choix de l'utilisateur du 2026-12-06 ; **remplacée par le réglage du 2026-12-29**, retirée du moteur au sol avec
  l'issue #117 ; détail et variantes écartées dans `docs/movement.md`) :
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
    `Novice` donne à chaque coup un rôle : Direct (part à la 2e image, faible), Coup d'élan (coup de pied haut, fort), Montant
    (anti-aérien), Balayage (au ras du sol, sur place), Ruée (glissade qui traverse 11,7 studs), Toupie (tout autour, presque tout un saut), Fauchée (approche), Ruade (arrière, forte), Percée
    (en arc au-dessus de lui, immédiate), Talon plongeant (huit petits coups qui accompagnent la cible vers le bas).
  - **Un pied posé ne glisse pas** pendant un coup (issue #144, règle de l'utilisateur) : le corps n'avance que par un pas, une fente, un saut ou un appui
    sur les mains, et la portée vient du membre ou de l'accessoire. Chaque personnage prend ses coups au sol chez celui de la référence qui frappe comme
    lui : le Chud, avec ses objets, est plus lent et plus fort que le Novice (`docs/combat.md`, « Chacun son modèle »).
  - Un coup au sol immobilise (le combattant glisse sur son élan d'avant), sauf la Ruée, qui avance d'elle-même ; un coup aérien garde l'élan et s'interrompt à
    l'atterrissage, avec une courte récupération.
  - Éjection : celle de Super Smash Bros. (Nintendo 64), choix de l'utilisateur du 2026-12-30 après comparaison en jeu (issue #112). La
    force croît avec le pourcentage de la cible et les dégâts du coup, et décroît avec le poids de la cible. Elle part vite puis
    freine, étourdie d'autant plus longtemps, et la direction tenue n'y change rien. Un coup faible la fait glisser au sol. Une cible
    inerte sort du centre à 65 % sur un Coup d'élan, 135 % sur un Montant, 27 % sur une Frappe lourde, comme dans la référence.
    Remplace une formule propre à ce jeu, qui sortait bien plus tard (117, 202 et 81 %). Un coup assez fort met à terre (issue
    #103) : la cible culbute jusqu'au sol, s'écrase, reste allongée, puis se relève (haut ou bouclier), roule (côté) ou attaque. Bouclier pressé juste avant le sol : elle se rattrape.
    Allongée, elle ne se touche plus que par des coups bas, mais de plus loin : sa boîte est basse et longue (issue #109). Détail
    dans `docs/combat.md`, « Mis à terre ».
  - Coups au sol, attaque en course, attaques de remontée et de relevé, smashes, saisie et projections (issues #125 et #128, consigne de l'utilisateur du 2026-12-30 : « tu fais
    pareil que Smash ») : durées, portées, dégâts et avance du corps de Super Smash Bros. (Nintendo 64), les mêmes pour les deux personnages. Ils
    touchent presque deux fois plus loin et plus longtemps, contre une ouverture plus longue une fois ratés. La saisie, elle, ne coûte presque plus rien ratée, et la
    projection arrière fait tournoyer la cible, dont le corps frappe les autres. Pas de réglage à comparer. La charge des smashes, absente de l'original, est retirée
    (issue #143). Détail dans `docs/combat.md`, « Zones posées sur les membres ».
  - Coups aériens (issue #128, lot 3, même consigne) : ceux de la référence aussi. Ils durent environ 40 images au lieu de 25, touchent
    presque deux fois plus loin, forts au début puis plus faibles. Le Talon plongeant devient huit coups de 3 points : il ne tue plus sous le
    stage, il entraîne sa cible. La chute rapide ne se lance plus pendant une attaque aérienne ; lancée avant, elle continue. Détail dans
    `docs/combat.md`, « Coups aériens de la référence ».
  - On touche ce qu'on voit (issues #133 et #164, même consigne) : un combattant se touche sur sa tête, son tronc, ses bras et ses jambes, bras de garde compris, pas dans
    le vide à côté ; un coup touche là où passe le poing, le pied ou l'objet qui frappe. Un attaquant qui plonge s'expose donc, et celui qui replie ses jambes en l'air se protège. Frapper de loin un adversaire qui vient de rater paie donc davantage ; on ne le saisit que par le corps. Vaut pour tous les coups.
    Détail dans `docs/combat.md`, « Boîtes touchées ».
  - Deux attaques lancées au même instant s'annulent, connexion lente ou pas, et une Ruée lancée en pleine course aussi (issue #135). Avec du retard, on peut
    voir un bref impact avant le recul. Détail dans `docs/combat.md`, « Attaques qui se croisent ».
  - Usure des coups (issue #104, demande de l'utilisateur du 2026-12-30 ; règle de Super Smash Bros. sur Nintendo 64) : un coup
    qui vient de toucher fait × 0,75 de ses dégâts s'il est répété, et retrouve sa force à mesure que d'autres coups touchent
    (× 0,82, 0,89, 0,96, puis plein). Il éjecte donc moins et use moins le bouclier. Varier ses attaques paie. Rien ne l'affiche.
    Détail dans `docs/combat.md`, « Usure des coups ».
  - Vie perdue hors limites, retour sur un socle, invulnérable 2 s après l'avoir quitté ; éliminé sans vie ; fin de partie puis relance 5 s après.
  - Pause à l'impact (issue #105, règle de Super Smash Bros. sur Nintendo 64) : l'attaquant et la cible se figent 5 images plus un
    tiers des dégâts infligés (5 pour un Direct, 11 pour un Coup de bélier), sauf sur une projection. Pendant ce temps,
    la cible peut se décaler : chaque coup sec d'une direction la déplace de 1,95 stud. Se décaler vers l'attaquant fait survivre
    un peu plus longtemps. Se décaler vers le bas contre le sol empêche de décoller un coup qui ne met pas à terre (issue #118) ; un coup plus
    fort éjecte quand même. Choisi le 2026-12-30 pour la fidélité à la référence, ressenti non confirmé par l'utilisateur. Détail dans
    `docs/combat.md`, « Pause à l'impact ».
  - Regard d'un combattant frappé (issue #130, demande de l'utilisateur du 2026-12-30 : « tu fais pareil que Smash ») : il se tourne vers son
    attaquant à l'impact et part toujours en arrière. À terre, une roulade vers l'attaquant est donc une roulade avant. Ni un coup bloqué, ni
    deux attaques qui se croisent ne le retournent. Détail dans `docs/combat.md`, « Regard d'un combattant frappé ».
- **Stage en données :** un stage est une table (sol, plateformes traversables, limites d'éjection, points
  d'apparition, zone de suivi de la caméra) que le serveur construit en pièces ; la simulation lit la même table.
- **Stage :** un sol de 54 studs, deux plateformes basses et une haute au centre, en blocs unis, aux dimensions d'un stage de Super Smash
  Bros. (Nintendo 64) depuis l'issue #10 (demande de l'utilisateur du 2026-12-30). Détail dans `docs/stage-camera.md`, « Stage du jeu ».

## Feuille de route

1. Stage de test et caméra dynamique.
2. Mouvement du premier personnage.
3. Animations provisoires branchées sur les états.
4. Combat : coups de base, pourcentages, éjection, vies (fait, issue #17) ; bouclier (fait, issue #18) ; esquives
   et prises (fait, issue #30) ; accroche au rebord (fait, issue #22) ; spéciaux (fait, issue #29), dont le
   spécial haut qui sert de récupération.
5. Personnages : format de kit en données, deuxième personnage.
6. Partie : menu, sélection du personnage, règles et HUD (faits) ; écran de fin de partie.
7. Bots, puis partie avec des joueurs au hasard (matchmaking).
8. Animations originales, sons, habillage des stages.
