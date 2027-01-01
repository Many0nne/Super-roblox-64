# Combat

Coups de base, pourcentages de dégâts, éjection, vies et partie : format des données, formules, états, réseau, outils
de test, mesures et pièges. Les valeurs vivent dans `src/shared` ; ce document dit où, et pourquoi elles sont ainsi.

Périmètre de cette première passe (issue #17) : un kit « coups de base » sans coup spécial, 3 vies, le
dernier en jeu gagne. Puis le bouclier (issue #18, section « Bouclier »), la dash attack et les smashes
(issue #28, section « Smashes »), les dégâts du kit alignés sur les ordres de grandeur du genre (issue #36), puis la roulade, l'esquive
aérienne, la saisie et les projections (issue #30, sections « Prises » et « Esquives »), puis l'accroche au rebord
(issue #22, section « Accroche au rebord »), puis les trois spéciaux (issue #29, section « Attaques spéciales »), puis
un deuxième personnage et le contre (issue #75, sections « Kit du Chud » et « Contre »), et l'éjection de Super Smash Bros. sur
Nintendo 64 (issue #112, section « Dégâts et éjection »).
Pas encore : bots, menus, autorité serveur du déplacement (issue #7). L'éjection suit la référence ; durées, zones et dégâts aussi pour
les coups au sol et aériens, l'attaque en course, les attaques de remontée et de relevé, les smashes, la saisie et les projections (issue #128,
lots 1 à 3), chacun prise chez le personnage de la référence qui frappe comme le nôtre (issue #144, « Chacun son modèle »). Seuls les spéciaux restent conçus pour ce jeu.

La structure complète du moveset, elle, est arrêtée (issue #27) : les 21 emplacements sont réservés dans le code ;
l'issue #22 y a ajouté le 22e, l'attaque de remontée (l'utilisateur a retenu cette action parmi celles du rebord), et
l'issue #103 le 23e, l'attaque de relevé. 22 sont remplis (tous sauf `Shield`, action du moteur). La section suivante dit lesquels.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.Combat.Types` | Format d'un coup, d'une zone, d'une pose, d'une éjection |
| `Shared.Characters.<id>.Moves` | Kit d'un personnage : une table par coup |
| `Shared.Characters.Novice.MoveAnimations` | Animations des 14 attaques du Novice : poses clés par coup |
| `Shared.Characters.ReferenceMoves`, `GroundMoves.json` | Zones de chaque coup (taille et images de la référence, membre qui les porte) et avance du corps, en unités de la référence, par personnage (« Zones posées sur les membres ») |
| `Shared.Combat.MoveAnimation`, `Shared.Combat.BodyPose` | Pur : pose d'un coup à un tick, poids, fondus ; pose de profil convertie en articulations |
| `Shared.CombatConfig` | Réglages communs : vies, tampons d'entrée, pause, usure, réseau, noms d'attributs |
| `Shared.Combat.Moves` | Pur : emplacements du kit, choix du coup selon les entrées, phases image par image, contrôle des données |
| `Shared.Combat.Hitboxes` | Pur : zone placée dans le plan à un tick, boîtes d'une posture, recouvrement (cube, cercle, boîte ; boîtes penchées) |
| `Shared.Combat.Hurtbox` | Pur : boîtes d'un combattant maintenant, coup en cours compris. **La seule à appeler pour viser ou juger** (« Boîtes touchées ») |
| `Shared.Combat.BodyBoxes` | Pur : dix boîtes et les points des membres tirés d'un geste ou d'un dessin ; postures d'un personnage |
| `Shared.Combat.LimbZones` | Pur : pose les zones de frappe d'un kit sur les membres, tick par tick, quand on écrit un personnage |
| `Shared.Combat.Clash` | Pur : deux attaques qui se croisent (zones, attaque annulée, recul ; section « Attaques qui se croisent ») |
| `Shared.Combat.Staleness` | Pur : usure des coups répétés (facteur, file, arrondi ; section « Usure des coups ») |
| `Shared.Combat.StruckLook` | Pur : regard d'un combattant frappé, son annonce, et ce qu'un autre client en montre (« Regard d'un combattant frappé ») |
| `Shared.Combat.Nudge`, `Shared.Combat.StrikePause` | Pur : coup sec de direction qui décale une cible pendant la pause ; pause de l'attaquant corrigée par le serveur (section « Pause à l'impact ») |
| `Shared.Combat.Knockback` | Pur : ce qu'inflige un coup : pourcentage, arrêt sur image, éjection d'après ses données |
| `Shared.Combat.Ejection`, `Shared.EjectionConfig` | Pur : règles de l'éjection (force, étourdissement, angle, usure de la poussée ; issue #112) ; leurs valeurs, dans les unités de la référence |
| `Shared.Combat.Fighter` | Pur : machine à états du combattant, au-dessus de `Shared.Movement` ; coups portés et reçus |
| `Shared.Combat.HitValidation` | Pur : ce que le serveur contrôle dans une annonce de client (coup, coup porté, bouclier, saisie, petit coup du maintien, esquive aérienne, intangibilité) |
| `Shared.Combat.Shield`, `Shared.ShieldConfig` | Pur : coup bloqué, usure, bulle et ce qu'elle arrête, coup percé ou non, casse, garde vue par le serveur ; réglages du bouclier |
| `Shared.Combat.Defense`, `Shared.DefenseConfig` | Pur : portée de saisie, durée du maintien, place de la cible tenue, projection, fenêtres intangibles, maintien tenu par le serveur (matraquage compté) ; réglages des prises et des esquives |
| `Shared.Combat.Ledge`, `Shared.LedgeConfig` | Pur : rebords d'un stage, détection de l'accroche, trajets pour quitter le rebord, intangibilité dégressive, contrôles du serveur ; réglages du rebord |
| `Shared.Combat.Downed`, `Shared.DownConfig` | Pur : culbute, écrasement, relevé, rattrapage (rotation, durées, mise à plat, contrôles du serveur) ; leurs réglages |
| `Shared.Combat.Projectile` | Pur : objet lancé qui survit au coup (départ, vol, pose au sol, contact, fin et explosion, trajet rejoué par le serveur) |
| `Shared.Combat.Explosion` | Pur : explosion de zone (combattants touchés, lanceur compris ou non, côté de l'éjection) |
| `Shared.Combat.Special`, `Shared.SpecialConfig` | Pur : réglages en vigueur appliqués au kit (montée et redescente flottante du spécial haut, vitesse de l'objet du spécial neutre) ; réglages communs des spéciaux |
| `Shared.Combat.Counter` | Pur : contre (dégâts rendus, fenêtre vue par le serveur, intangibilité de la riposte, ralentissement en l'air, annonce aux autres clients) |
| `Shared.CharacterRegistry` | Personnage joué par un modèle (attribut `CharacterId`, celui par défaut sinon) : tout module qui a besoin du kit ou de la boîte d'un combattant passe par `CharacterRegistry.of(modèle)` |
| `Shared.Combat.Match` | Pur : vies, élimination, fin de partie, vainqueur |
| `Shared.CharacterChoice`, `Shared.SelectionConfig` | Pur : changement de personnage permis tout de suite ou à la prochaine apparition, état des boutons ; délais et noms (section « Choix du personnage ») |
| `Shared.Combat.EjectionMeter` | Pur : relevé d'une éjection (sonde, outil de mesure) |
| `Shared.CombatPresets`, `Shared.CombatTuning` | Préréglages globaux à comparer en jeu (aucun en ce moment), et réglages en vigueur dans la partie |
| `Client.MovementController` | Fait tourner `Fighter.step` pour le joueur local et pose son personnage |
| `Client.CombatController` | Annonce les coups, détecte ceux qui touchent, applique les éjections reçues |
| `Client.PoseController` | Joue les animations de coups, les gestes des états et les poses provisoires de tous les combattants |
| `Client.StruckFacing` | Tourne aussitôt vers son attaquant tout combattant distant que le serveur dit frappé |
| `Client.DrawnFighters`, `Client.HookedPrey` | Personnages dessinés à la place de leur rig, proie pendue à l'hameçon (`docs/characters.md`, « Du modèle au jeu ») |
| `Client.RigJoints` | Articulations d'un personnage par nom, complétées à mesure qu'elles arrivent |
| `Client.HudController`, `Client.HudPanel` | Pourcentage et vies de chaque combattant, bandeau de fin de partie (`docs/interface.md`) |
| `Client.CharacterPicker` | Boutons de choix du personnage |
| `Client.ShieldDisplay` | Bulle du bouclier de chaque combattant, repère d'étourdissement après une casse |
| `Client.EffectsController`, `Server.EffectsService` | Éclats des coups, traînée, perte de vie (`docs/effects.md`) |
| `Shared.Characters.Novice.StateAnimations` et voisins | Gestes du Novice hors de ses attaques : coups reçus (`StateAnimations`), défense (`DefenseAnimations`), prises (`GrabAnimations`), spéciaux (`SpecialAnimations`), rebord (`LedgeAnimations`) ; postures communes (`Stances`) |
| `Shared.Combat.Gesture` | Pur : geste d'un état à montrer d'après la simulation (moment, circonstances du coup reçu) |
| `Shared.Combat.Props` | Accessoires tenus pendant un coup, en données : pièces, prise en main, place à chaque tick |
| `Client.PropDisplay` | Dessine ces accessoires, soudés à la main, au même tick que la pose |
| `Client.SpecialDisplay` | Effets des spéciaux : fusée en vol, bombe qui clignote, explosions, gravity coil dans la main |
| `Server.CombatService` | Reçoit les annonces, les valide, calcule dégâts et éjection |
| `Server.MatchService` | Applique les règles de la partie et publie son état (`ReplicatedStorage.MatchState`) |
| `Server.CharacterService` | Personnage choisi par chaque joueur : reçoit les demandes, les juge, les publie |
| `Server.FighterSpawner` | Vie perdue hors limites, retour sur un socle, spectateur une fois éliminé |
| `Shared.Combat.Rebirth`, `Shared.RebirthConfig`, `Server.RebirthService` | Retour sur un socle : trajet, colonnes, protection tenue par le serveur (`docs/stage-camera.md`, « Réapparition ») |
| `Server.RigBuilder` | Rig R15 commun, habillé d'après l'apparence d'un personnage : joueurs, mannequin et bots |
| `Server.ServerFighter` | Combattant simulé par le serveur : mannequin de Studio et bots d'entraînement (`docs/bots.md`) |

`Fighter.step(état, entrées, personnage, stage)` enveloppe `Movement.step` : sans attaque ni coup reçu, un combattant se
déplace exactement comme avant (test « se déplace exactement comme la simulation du mouvement »). La simulation du
déplacement n'a reçu que deux ajouts : `Movement.launch`, qui arrache un combattant à ce qu'il faisait et lui donne une
vitesse, et la poussée (`Movement.push`, issue #112), une seconde vitesse, nulle sans éjection en cours.

## Structure du moveset

Tous les personnages partagent la même structure : les mêmes catégories d'attaques et d'actions, aux mêmes
emplacements. Ce qui change d'un personnage à l'autre, c'est le contenu de chaque emplacement — animation et
transitions, forme, taille et position des zones, dégâts, puissance et trajectoire de l'éjection, portée, préparation,
fenêtre active, récupération, et les propriétés mécaniques particulières (plusieurs coups, effets, comportements
atypiques). Les stats de déplacement (vitesse, accélération, poids, hauteur et nombre de sauts) relèvent de la même
logique : elles vivent dans la table du personnage, pas dans le moteur (`docs/movement.md`).

Deux niveaux, donc : `Shared.Combat.Moves` tient la structure commune (`Slots`, `BY_CATEGORY`, `ORDER`, `REQUIRED`), et
`Shared.Characters.<id>.Moves` tient l'implémentation d'un personnage, un emplacement à la fois.

| Catégorie | Emplacements | État |
|---|---|---|
| Attaques au sol | `GroundNeutral`, `TiltForward`, `TiltUp`, `TiltDown` | implémentés |
| | `DashAttack`, `SmashForward`, `SmashUp`, `SmashDown` | implémentés (issue #28), section « Smashes » |
| Attaques aériennes | `AirNeutral`, `AirForward`, `AirBack`, `AirUp`, `AirDown` | implémentés |
| Attaques spéciales | `SpecialNeutral`, `SpecialUp`, `SpecialDown` | implémentés (issue #29), section « Attaques spéciales » |
| Actions défensives et prises | `Shield` | action commune du moteur, pas un coup du kit (section « Bouclier ») ; l'esquive aérienne aussi, sans emplacement (section « Esquives ») |
| | `DodgeRoll`, `Grab`, `ThrowForward`, `ThrowBack` | implémentés (issue #30) |
| Rebord | `LedgeAttack` | implémenté (issue #22) : lancé par le moteur à la fin de la remontée, pas par `Moves.select` |
| Au sol | `GetUpAttack` | implémenté (issue #103) : lancé par le moteur depuis la position allongée |

Deux absences volontaires : **pas de spécial latéral** (trois spéciaux, neutre, haut et bas) et **pas de projection
haute ni basse** (deux projections, avant et arrière).

`Moves.REQUIRED` liste les emplacements qu'un kit doit remplir aujourd'hui ; `Moves.validate` n'exige que ceux-là, et
refuse toujours un emplacement inconnu. Un emplacement réservé mais vide se traverse sans bruit :
`Moves.filledSlots(kit)` donne, dans l'ordre du moveset, ceux que le kit remplit (c'est ce que parcourt
`tools/measure-combat.luau`).

Ce que les spéciaux ont ajouté au moteur (issue #29), réutilisable par les autres emplacements :

- **Entrées** : la touche spéciale (`K`, bouton `B`) et son tampon (`SPECIAL_BUFFER_TICKS`).
- **Coup qui déplace son auteur** : `Types.Move.motion`, des segments de déplacement imposé (section « Attaques
  spéciales »). La Ruée et l'attaque de remontée du Novice s'en servent aussi, au sol (« Élan des coups au sol »).
- **Au sol comme en l'air** : `air` reste réservé aux emplacements préfixés `Air` ; un spécial porte `anywhere`
  (`Moves.validate` le réserve aux spéciaux).

## Format d'un coup

Une table `Types.Move`, enregistrée dans le kit du personnage sous son emplacement. Durées en ticks (1/60 s), distances
en studs, position des zones par rapport aux **pieds** de l'attaquant : `x` vers l'avant (son regard), `y` vers le haut.

| Champ | Rôle |
|---|---|
| `id`, `label` | Emplacement du kit (`Moves.Slots`, c'est aussi la clé) ; nom affiché dans les outils |
| `air` | Vrai : coup aérien (élan gardé, interrompu par l'atterrissage) |
| `startup`, `active`, `recovery` | Préparation (rien ne touche), fenêtre active, récupération |
| `landingLag`, `landingWindow` | Coups aériens : ticks sans contrôle si l'atterrissage interrompt le coup, et ticks du coup (`from`, `to`) pendant lesquels ils sont dus (« Atterrir pendant une attaque aérienne ») |
| `hit` | Ce que le coup inflige : `damage`, `push`. Absent pour la roulade et la saisie |
| `hitboxes` | Zones, dans l'ordre de priorité : `shape` (`cube` + `radius`, son demi-côté ; `circle` + `radius` ; `box` + `halfWidth`, `halfHeight`), et leur place : `limb` et `at` (posée sur un membre, « Zones posées sur les membres »), ou `x`, `y` fixes. Saisie : la zone qui attrape ; vide pour la roulade et la projection avant ; projection arrière : le corps de la cible qui tourne et frappe les autres (« Prises ») |
| `animation` | Poses clés calées sur les ticks du coup (section « Animations des coups ») |
| `pose` | À défaut d'animation, une seule pose provisoire : rotation de chaque articulation en degrés |
| `travel` | Roulade seulement : distance (studs) parcourue pendant la préparation et la fenêtre active (intangible) |
| `intangible` | Projections seulement : premier et dernier tick où rien ne touche le lanceur |
| `holdDistance`, `pummel` | Saisie seulement : écart (studs) entre les pieds du teneur et ceux de la cible tenue ; petit coup du maintien (`startup`, `active`, `recovery`, `damage`, `hitlag`, `pose`) |
| `anywhere`, `motion`, `helpless`, `grabsLedge` | Spéciaux : au sol comme en l'air ; segments de déplacement imposé (coups au sol qui avancent aussi) ; chute impuissante s'il finit en l'air ; accroche au rebord pendant sa récupération |
| `projectile`, `float` | Spéciaux : objet lancé qui explose (`Types.ProjectileDef`, le coup lui-même n'a alors ni `hit` ni zone) ; redescente flottante (`Types.Float`) |
| `counter` | Spéciaux : la fenêtre active encaisse au lieu de frapper (`Types.CounterDef`, section « Contre ») ; ni `hit`, ni zone, ni objet, ni déplacement |
| `steady` | Coup au sol annulé sans recul, seulement une pause (attaque de remontée ; section « Attaques qui se croisent ») |
| `prop` | Rendu seul : accessoire tenu pendant le coup (`RocketLauncher`, section « Accessoires tenus ») et sa chute impuissante (`GravityCoil`, `Client.SpecialDisplay`) |

`Moves.validate` contrôle la forme de chaque emplacement : un coup frappe (`hit` et au moins une zone), la roulade a
`travel` et ni `hit` ni zone, la saisie a sa zone, `holdDistance` et `pummel` mais pas de `hit`, une projection a
`hit`, et ses zones éventuelles frappent avant le départ de la cible, chacune avec son propre `hit`. `Moves.strikes(move)` dit si un coup frappe avec ses zones (`detectHits`, outil de mesure).

- `push` : éjection, dans les unités de la référence (« Dégâts et éjection »). `angle` : 0 à l'horizontale, 90 vers le haut, négatif
  vers le bas, 361 pour l'angle automatique ; `growth` : croissance, 100 pour entière ; `base` : part fixe ; `fixed` : force fixe, sans
  pourcentage ni dégâts ; `back` : projection arrière, qui part dans le dos du lanceur.
- Aucun coup ne dit sa pause à l'impact : elle suit les dégâts infligés (« Pause à l'impact »).
- La cible part toujours du côté de ses pieds, pas selon le regard de l'attaquant (« Dégâts et éjection »), et se tourne vers lui.
- Une zone peut porter `from` et `to` (ticks du coup pendant lesquels elle touche, par défaut toute la fenêtre active) et
  son propre `hit` (zone plus forte ou plus faible). La première zone de la
  liste qui recouvre la cible décide.
- `shieldDamage` : points retirés à la réserve d'un bouclier en plus des dégâts (règle de la référence : 1 pour la
  Ruée et l'attaque de relevé).
- **Coups multiples** (issue #29) : une zone porte un `group` (1 par défaut) ; un coup touche chaque cible une fois
  **par groupe** (`Fighter.State.struck` et le serveur retiennent les groupes). `push.fixed` donne une force
  fixe (ni pourcentage, ni dégâts) : elle garde la cible devant l'attaquant entre deux coups. Le Talon plongeant est le seul coup
  multiple du kit (« Coups aériens de la référence »). `push.fixed` sert aussi, sans coup multiple, aux attaques de remontée et de relevé.

`Moves.validate(kit)` liste les incohérences ; un test valide le kit de chaque personnage du registre.

## Kit du premier personnage (`Characters.Novice`)

Attaque : touche `J`, bouton `X` (et stick droit). Chaque coup a un rôle. Le kit remplit 21 emplacements, dont la
roulade, la saisie, les deux projections (tableau plus bas), l'attaque de remontée (section « Accroche au rebord ») et
les trois spéciaux, Fusée, Gravity coil et Bombe (section « Attaques spéciales »).
Les 13 coups :
`GroundNeutral` (Direct), `TiltForward` (Coup d'élan), `TiltUp` (Montant), `TiltDown` (Balayage), `DashAttack` (Ruée),
`SmashForward` (Frappe lourde), `SmashUp` (Coup de bélier), `SmashDown` (Grand balayage), `AirNeutral` (Toupie),
`AirForward` (Fauchée), `AirBack` (Ruade), `AirUp` (Percée), `AirDown` (Talon plongeant).

| Coup | Entrée | Rôle | Prép. / active / récup. | Dégâts | Angle | Sort une cible inerte au centre | Pause, coup frais |
|---|---|---|---|---|---|---|---|
| Direct | au sol, sans direction | Part à la 2e image, touche à 6,8 studs : interrompt. Faible seul, il vaudra par sa suite (issue #98) | 1 / 2 / 14 | 2 | auto | jamais | 5 |
| Coup d'élan | au sol + direction, à l'arrêt ou en marchant | Coup de pied haut, pied d'appui planté : fort, vite fini | 8 / 7 / 14 | 13 | auto | 65 % | 9 |
| Montant | au sol + haut | Anti-aérien : devant lui deux images, puis au-dessus de la tête et un peu derrière ; envoie à la verticale. Il saute sur place | 4 / 12 / 25 | 10 | 86° | 135 % | 8 |
| Balayage | au sol + bas | Au ras du sol, accroupi sur un pied planté ; la cible décolle bas, vers l'avant | 7 / 8 / 15 | 11 | 30° | 69 % | 8 |
| Ruée | en pleine course | Glissade basse qui traverse 11,7 studs, dangereuse presque tout du long ; plus faible après 4 images (10 dégâts, sort à 82 %) | 7 / 21 / 12 | 12 | auto | 61 % | 9 (fin : 8) |
| Frappe lourde | smash avant | Un pas court, puis tout le corps derrière le poing droit : le coup du Novice qui tue le plus tôt à l'horizontale, à 9,4 studs, et qui touche aussi au contact ; lent, longue récupération | 15 / 5 / 33 | 17 | auto | 27 % | 10 |
| Coup de bélier | smash haut | Sort vite : les deux poings passent de derrière à devant par-dessus la tête, il envoie à la verticale. Raté, 44 images d'ouverture | 6 / 9 / 44 | 19 | 85° | 73 % | 11 |
| Grand balayage | smash bas | En appui sur les mains : les deux jambes devant (8 à 12), puis derrière (19 à 22, 14 points, sort à 62 %) ; rien entre les deux. La cible part de son côté | 7 / 15 / 27 | 16 | 60° | 52 % | 10 |
| Toupie | en l'air, sans direction | Touche tout autour presque tout un saut : le coup aérien sûr. Forte 8 images, puis 11 dégâts (sort à 85 %) | 2 / 34 / 13 | 14 | auto | 51 % | 9 (fin : 8) |
| Fauchée | en l'air + avant | Pieds loin devant : le coup aérien d'approche, lent à sortir, dangereux 16 images. Fort 4 images, puis 10 dégâts (sort à 94 %) | 10 / 16 / 13 | 16 | auto | 46 % | 10 (fin : 8) |
| Ruade | en l'air + arrière | Le plus long derrière lui ; touche aussi au contact, devant, les deux premières images. Forte 4 images, puis 10 dégâts (sort à 94 %) | 9 / 10 / 20 | 16 | auto | 46 % | 10 (fin : 8) |
| Percée | en l'air + haut | Part à la 2e image et fauche en arc, de devant lui à derrière en passant au-dessus. Forte 3 images, puis 9 dégâts à 70° (sort à 135 %) | 1 / 10 / 28 | 12 | 80° | 149 % | 9 (fin : 8) |
| Talon plongeant | en l'air + bas | Martèle devant et sous ses pieds, 8 coups, un toutes les 3 images : la cible l'accompagne, elle n'est pas envoyée sous le stage | 9 / 23 / 6 | 8 × 3 | −70°, force fixe | jamais | 8 × 6 |
| Attaque de remontée | depuis le rebord, attaque | En appui sur les mains, les deux pieds partent devant et vers le haut ; avance de 4,5 studs. Met toujours à terre, sans sortir | 4 / 6 / 28 | 6 | auto | jamais | 7 |
| Attaque de relevé | allongé, attaque | Deux coups de tête : derrière lui (images 20 et 21), puis devant (25 et 26). Met toujours à terre, sans sortir | 19 / 7 / 23 | 6 | auto | jamais | 7 |

Récupération à l'atterrissage des coups aériens : Toupie 14, Ruade 15, Fauchée 30, Talon plongeant 35, Percée 40 ticks, seulement
posé pendant que le coup touche, et évitée par le bouclier (« Atterrir pendant une attaque aérienne »).

Prises (valeurs de la référence depuis l'issue #128) et roulade (issue #30, valeurs du 2026-12-07) :

| Emplacement | Nom | Entrée | Prép. / active / récup. | Ce qu'il fait |
|---|---|---|---|---|
| `DodgeRoll` | Roulade | bouclier levé + impulsion de côté | 4 / 14 / 12 | 9 studs dans la direction, intangible les 14 ticks actifs, finit tourné vers son point de départ |
| `Grab` | Saisie | `M` (ou `;` en QWERTY), `R2`/`L2`, ou bouclier + attaque | 5 / 1 / 9 | Attrape une cible dont le centre est à 5,3 studs au plus, tête et tronc seulement ; ratée, 15 ticks en tout (0,25 s), 9 punissables |
| (dans `Grab`) | Petit coup | attaque pendant le maintien | 4 / 1 / 10 | 1,5 point de dégâts, sans éjection ; le teneur se fige 5 ticks (3 avant l'issue #105) |
| `ThrowForward` | Projection avant | direction du regard pendant le maintien | 13 / 1 / 13 | Cible lâchée à la 14e image ; 12 dégâts, 45° : met toujours à terre, sort à 10 % |
| `ThrowBack` | Projection arrière | direction opposée pendant le maintien | 45 / 1 / 20 | Deux tours et demi, cible lâchée à la 46e image ; 16 dégâts, 45° derrière : met toujours à terre, sort à 13 %. Le corps qui tourne frappe les autres : 10 dégâts, images 18 à 45. Il finit tourné vers sa cible |

**Dégâts (issue #36, décision de l'utilisateur du 2026-12-07)** : alignés sur les ordres de grandeur du genre, sans
copier de kit. Les coups au sol et aériens, les smashes et les projections ont depuis ceux de la référence (issue #128). **Conséquence voulue, validée par l'utilisateur ce jour-là : les échanges sont plus courts.**
L'éjection, elle, vient depuis de la référence (issue #112) et les raccourcit encore.
Un bouclier plein casse en 5 Coups d'élan ou 22 Directs (« Mesures », « Bouclier »).

## Kit du Chud (`Characters.Chud`)

Issue #75. Deuxième personnage. Il se déplace comme le Novice (même table de stats). Il frappe avec des objets : plus lent et plus fort que lui.
Ses coups au sol et ses smashes ont leurs valeurs à lui depuis l'issue #144 (« Chacun son modèle ») ; ses coups aériens, prises, attaques de remontée
et de relevé gardent les durées, dégâts et tailles de zones du Novice (un test le tient), posés sur ses objets à lui. Ses boîtes touchées sont celles de
ses dessins (« Boîtes touchées »).

| Coup | Prép. / active / récup. | Dégâts | Angle | Portée debout | Met à terre / sort | Rôle |
|---|---|---|---|---|---|---|
| Coup de souris | 5 / 4 / 14 | 5 | auto | 6,9 | 171 % / jamais | Fouettée de haut en bas ; interrompt moins vite que le Direct |
| Clavier | 14 / 6 / 19 | 18 | auto | 7,3 | 12 % / 45 % | Passé par-dessus la tête, abattu jusqu'au sol ; lent, très fort |
| Écran | 4 / 15 / 15 | 7 | 100° | 3,5 | 0 % / jamais | Tenu au-dessus de lui : soulève toujours à peu près autant, pour enchaîner |
| Fil de souris | 11 / 8 / 20 | 12 | 80° | 7,9 | 6 % / 187 % | Le plus long coup sur place des deux kits ; soulève la cible devant lui |
| Chaise à roulettes | 4 / 15 / 38 | 12 | auto | 17,7 | 0 % / 65 % | Traverse 15,1 studs tête en avant, puis il finit sur le visage : raté, 38 images d'ouverture |
| All in | 11 / 4 / 26 | 18 | auto | 8,2 | 2 % / 34 % | Smash avant court et rapide |
| We're so back | 15 / 3 / 41 | 21 | 90° | 3,2 | 0 % / 73 % | Au-dessus de lui seulement, trois images ; use 4 points de bouclier de plus |
| It's over | 8 / 15 / 26 | 16 | 40° | 8,3 devant, 6,8 derrière | 0 % / 24 % | Devant (9 à 13), puis derrière (21 à 23) : le coup qui sort le plus tôt des deux kits |

| Emplacement | Nom | Emplacement chez le Novice |
|---|---|---|
| `GroundNeutral`, `TiltForward`, `TiltDown` | Coup de souris, Clavier, Fil de souris | Direct, Coup d'élan, Balayage |
| `TiltUp` | Écran | Montant |
| `SmashUp` | We're so back | Coup de bélier |
| `DashAttack`, `SmashForward`, `SmashDown` | Chaise à roulettes, All in, It's over | Ruée, Frappe lourde, Grand balayage |
| `AirNeutral`, `AirForward`, `AirBack`, `AirUp`, `AirDown` | Chaise tournante, Coup de boule, Écran cathodique, 29 ans, Charbon | Toupie, Fauchée, Ruade, Percée, Talon plongeant |
| `Grab`, `ThrowForward`, `ThrowBack` | Canne à pêche, Lancer de canne, Grand lancer | Saisie, projections |
| `LedgeAttack`, `GetUpAttack` | Clavier rasant, Clavier au sol | Attaques de remontée et de relevé |
| `SpecialNeutral` | Truth Nuke | Fusée ; boîte de 2,2 × 1 stud, à la taille de sa bombe |
| `SpecialUp` | Chuddha | Gravity coil |
| `SpecialDown` | Nothing ever happens | aucun : le contre (section suivante) |

**Apparence** : ses dessins, chez tous les joueurs (`docs/characters.md`, « Du modèle au jeu ») ; le rig en blocs, blanc et noir, ne
se voit que le temps de les charger. Dans Studio, `C` échange Novice et Chud ; le Novice reste le personnage par défaut.

## Contre

Issue #75. Générique et en données : `counter` dans un spécial du kit, règles en fonctions pures dans `Shared.Combat.Counter`.
Le Chud est le seul à en avoir un.

| Réglage | Chud | Rôle |
|---|---|---|
| `startup` / `active` / `recovery` | 5 / 24 / 14 ticks | Préparation, fenêtre, ouverture quand il est raté |
| `riposte` | 4 / 4 / 18 ticks, boîte de 0 à 4,2 studs devant, 1 à 4,8 de haut, 32°, croissance 100, base 20 | Un coup ordinaire (`Types.Move`), joué à la place du contre |
| `damageScale`, `minDamage`, `maxDamage` | × 1,3, 8, 30 | Dégâts rendus |
| `air` | gravité × 0,35, chute à 10 studs/s au plus, freinage 90 studs/s² | Ralentissement en l'air |

Déroulé : frappé dans la fenêtre, par un coup ou une explosion, il ne prend ni dégâts, ni éjection, et son bouclier ne s'use
pas. Il se tourne vers l'attaquant, les deux se figent (l'arrêt sur image du coup reçu ; un tireur, lui, n'est pas figé), puis
la riposte part. Elle suit la règle d'éjection commune : elle croît avec le pourcentage et se bloque au bouclier.

Règles retenues, cas par cas :

| Cas | Règle |
|---|---|
| Coup reçu pendant la préparation ou la récupération | Il touche normalement et interrompt le contre ; la fenêtre ne se rouvre pas |
| Saisie | Elle passe au travers, à tout moment de la fenêtre |
| Projectile | Absorbé par celui qui contre ; l'explosion touche les autres comme d'habitude. Il se tourne vers le **tireur**, la riposte ne touche que ce qui est à portée |
| Sa propre bombe | Elle ne se contre pas : elle le blesse. Sinon il déclencherait sa riposte à volonté |
| Coup usé (issue #104) | Il rend les dégâts usés. Contré, il n'entre pas dans la file de l'attaquant |
| Coup multiple, autre attaquant | La riposte est intangible pendant l'arrêt sur image, sa préparation et sa fenêtre active. Sa récupération (18 ticks) se punit |
| Deux contres face à face | Rien ne se passe tant que personne ne frappe. Une riposte se contre comme un coup ; l'échange s'arrête là, le premier étant encore en récupération |
| Au bord | Il glisse sur son élan ; sorti du bord, le contre continue en l'air, ralenti. Pas d'accroche au rebord avant sa fin |
| En l'air | Ralenti pendant la fenêtre, **une fois par passage en l'air** (rendu au sol, au rebord, par un coup reçu ; pas par un contre réussi). Les suivants encaissent mais tombent normalement. En montée, la gravité reste entière : le sommet ne change pas. La poussée d'une éjection compte dans la montée et dans la vitesse de chute : il ne remonte jamais |
| KO pendant la riposte | Celui qui contre sort du jeu : sa riposte ne touche plus. L'attaquant sort du jeu : elle ne le touche pas. Réapparu, un combattant n'a plus de fenêtre ouverte |
| Changement de personnage | Contre et riposte oubliés |

**Contrôle du serveur.** Le client n'annonce que le départ (`start`), jamais « j'ai contré ». Le serveur retient la fenêtre et
juge chaque coup dans `applyStrike`, avant le bouclier ; il arme lui-même la riposte et envoie `counter` au client, qui la
simule (`Fighter.applyCounter`) puis annonce son `hit`, jugé comme un autre coup (fenêtre, portée, une fois par cible, dégâts
du serveur).

- Un départ est refusé pendant l'éjection d'un coup reçu ou une casse (à `START_TOLERANCE_TICKS` près), derrière un bouclier
  levé, au rebord, tenu, ou avant la fin possible du coup précédent (`HitValidation.checkCounter`, `checkStart`). Refusé, il
  ne prolonge ni ne relance la fenêtre en cours.
- Accepté en avance grâce à la tolérance, il ne compte qu'à partir de la fin possible du coup précédent
  (`HitValidation.counterEarliest`), et le suivant depuis là. Sans cela, un client qui l'annonçait tous les 37 ticks au lieu de
  43 était protégé 24 ticks sur 37.
- Comme pour les esquives, la fenêtre commence à l'arrivée de l'annonce : avec de la latence, elle est décalée d'autant.
- Autres clients : `CombatMove` = `numéro:SpecialDown` au départ (pose bras croisés), puis `numéro:SpecialDown:Riposte:ticks`
  quand il a pris (pose de la riposte après l'arrêt sur image ; ils ne visent pas un combattant intangible).

Mesures (`lune run tools/measure-counter.luau`), attaquant Novice inerte au centre du sol :

| Coup reçu | Dégâts reçus → rendus | 0 % | 50 % | 100 % | Sortie |
|---|---|---|---|---|---|
| Direct | 2 → 8 | 5,2 studs (30 studs/s) | 17,4 (55) | sorti (79) | 79 % |
| Explosion de la fusée | 9 → 11,7 | 6,7 (34) | 26,8 (68) | sorti (101) | 52 % |
| Coup d'élan | 13 → 16,9 | 10,2 (42) | sorti (88) | sorti (134) | 29 % |
| Frappe lourde | 17 → 22,1 | 16,0 (53) | sorti (111) | sorti (170) | 14 % |
| Coup de bélier | 19 → 24,7 | 20,0 (59) | sorti (124) | sorti (189) | 8 % |

La riposte atteint un attaquant debout à 5,3 studs au plus (Coup d'élan : 5,7 ; Clavier : 7,2). Chute pendant les 43 ticks du contre :

| Départ | Sans contre | Avec contre | Second contre du même passage |
|---|---|---|---|
| Au repos | 17,6 studs plus bas | 9,6 | 17,6 |
| Chute à 30,7 studs/s, dérive à 19,5 | 22,0 plus bas, 11,8 plus loin | 11,8 et 3,4 | 22,0 et 11,8 |
| Saut haut qui part, dérive à 19,5 | sommet +15,8, 11,8 plus loin | +15,8 et 3,4 | +15,8 et 11,8 |

En jeu (playtest Studio du 2026-12-29, avant l'issue #112 : les éjections ont changé depuis), mannequin hors partie :

| Vérification | Résultat |
|---|---|
| Coup d'élan du mannequin contré, 0 % | aucun dégât reçu, 16,9 points rendus, 35,8 studs/s à 32°, 10,2 studs (= simulation) |
| Fusée du mannequin contrée à 14 studs | absorbée, 11,7 points à rendre, la riposte n'atteint pas le tireur |
| Direct du joueur sur le mannequin qui contre | contré, 8 points rendus au joueur, 3 fois sur 3 |
| Contre en l'air, après un double saut | chute tenue à 10,0 studs/s pendant la fenêtre, puis elle reprend |
| `C` pendant un contre, une chute hors du stage, une prise | réapparition, vies et pourcentage inchangés, mannequin libéré |

Non vérifié en jeu : deux joueurs réels (pose et riposte vues d'un autre client, latence), la manette, un vrai clavier pour `C`.
Le contre demande un appui au bon moment : un clavier simulé à cadence fixe tombe le plus souvent à côté de la fenêtre.

## Entrées

`Client.InputReader` ajoute `up` (haut tenu), `attack`, `attackPressed` et les impulsions de direction (`tapX`, `tapUp`,
`tapDown`, `aim`) aux entrées du déplacement. `Moves.select` choisit le coup au tick où l'appui est servi :

- **Au sol, smash** : une impulsion de direction retenue avec l'appui (voir ci-dessous) donne le smash de sa
  direction, quelles que soient les directions tenues : de côté la Frappe lourde **vers ce côté**, haut le Coup de
  bélier, bas le Grand balayage.
- **En départ ou en course** : toujours la Ruée, quelles que soient les directions et les impulsions (issue #117, règle de la référence). Un autre
  coup passe par la préparation d'un saut : haut se presse **avant** l'attaque, d'un à trois ticks (17 à 50 ms). Au même tick, c'est encore
  la Ruée : la référence lit l'attaque avant le saut. Au tout début d'un départ, c'est le smash ; pendant un freinage ou un
  demi-tour de course, rien. Tableau dans `docs/movement.md`, « Déplacement au sol ».
- **Au sol, sinon** : haut, puis bas, l'emportent sur la direction ; une direction donne le Coup d'élan **vers cette direction** (le
  combattant se retourne), rien le Direct.
- **En l'air** : haut, puis bas ; sans direction la Toupie ; direction devant soi la Fauchée, dans son dos la Ruade.
- **Haut** : `Z`, `W`, flèche haut (pas `Espace`), croix vers le haut, stick au-delà de `STICK_UP_THRESHOLD`. Ces
  touches font aussi sauter : attaque pressée **pendant la préparation du saut** (3 ticks, 50 ms) avec haut tenu
  annule le saut et donne le Montant. Plus tard, le saut est parti et c'est la Percée qui sort.
- **Coup arrière** : le regard ne change pas en l'air (décision du 2026-12-29, issue #70, à confirmer en jeu ;
  `docs/movement.md`, « Regard et saut arrière »). Direction dans le dos + attaque donne donc la Ruade, quelle que soit la
  durée d'appui. Pour une Fauchée de l'autre côté, se retourner au sol avant de sauter.
- **Bas pendant une attaque aérienne** (règle de la référence, issue #128) : il ne lance pas la chute rapide. Déjà lancée avant
  l'attaque, elle continue. Pressé sur les 3 derniers ticks de l'attaque (`FAST_FALL_BUFFER_TICKS`), il la lance dès qu'elle finit ; pressé plus tôt et
  gardé, il ne lance rien (`downLock`). Avant : elle se lançait pendant l'attaque, et bas + attaque annulait celle en cours. Un
  spécial lancé bas tenu l'annule encore.
- **Tampon** : un appui reste valable `ATTACK_BUFFER_TICKS` (6 ticks) : fait en fin de récupération ou
  d'étourdissement, le coup part dès que possible, avec l'impulsion retenue au moment de l'appui. Pendant la
  préparation d'un saut sans haut tenu ni impulsion, il attend le décollage.
- **Saisie** (issue #30) : touche `M`, à droite de `L` en AZERTY (`;`, même place en QWERTY), gâchettes `R2`/`L2`
  (`InputConfig.*.grab`), au sol seulement ; pas `I`, que la caméra par défaut capte (voir les pièges) ; même tampon que
  l'attaque, et elle passe avant un coup pressé au même moment ; elle annule un saut en préparation. Le bouclier tenu
  + attaque (`L` + `J`, `L1`/`R1` + `X`) donne aussi la saisie, qu'il soit déjà levé ou pressé au même tick ; le stick
  droit dans le bouclier ne saisit pas. En l'air, la saisie ne fait rien.
- **Roulade d'un départ** (issue #117) : bouclier pressé aux ticks 2 et 3 d'un départ lancé de l'arrêt (`DASH_ROLL_TICKS`), il roule devant lui. Le
  bouclier est levé un tick d'abord : le serveur refuse une roulade sans bouclier.
- **Roulade** : bouclier levé (état `Shield`, pas pendant un figement) + impulsion de côté (touche de direction
  fraîchement pressée, croix, stick gauche donné d'un coup, stick droit de côté). Une direction déjà tenue en levant
  le bouclier ne roule pas.
- **Esquive aérienne** : bouclier **pressé** en l'air (un bouclier tenu depuis le sol ne la déclenche pas en sautant),
  dans la direction tenue au moment de l'appui (huit directions, haut = touches de saut qui sont aussi haut). Une
  seule par passage en l'air.
- **Atterrissage d'une attaque aérienne** (issue #96) : bouclier pressé au plus 10 ticks avant le sol, pas de récupération.
- **Spécial** (issue #29) : touche `K`, bouton `B`, au sol comme en l'air ; haut tenu le spécial haut, bas tenu le
  spécial bas, sinon le spécial neutre (une direction de côté tourne le combattant vers elle : pas de spécial latéral).
  C'est la seule façon de se retourner en l'air : le spécial neutre ou haut est une action, pas un demi-tour gratuit.
  Même tampon que l'attaque, passe avant un coup pressé au même moment, annule un saut en préparation (`Z` puis `K`
  donne le coil depuis le sol). Haut ou bas pressé au plus `SPECIAL_LATE_TICKS` (2) ticks **après** `K` change le
  spécial neutre lancé en spécial haut ou bas (`Moves.canUpgrade`, accepté par le serveur) : au clavier, `Z` et `K`
  presque ensemble donnent le coil dans les deux ordres, sans consommer le saut en l'air. Ni depuis le bouclier, ni
  depuis le rebord, ni pendant la chute impuissante ; le spécial bas, pas tant que sa bombe est en jeu.
- **Pendant le maintien** : attaque = petit coup ; direction (tenue ou impulsion) vers le regard = projection avant,
  à l'opposé = projection arrière. La direction tenue au moment où la saisie attrape ne compte qu'une fois relâchée
  (sinon une saisie en marchant projetterait aussitôt). Tenu, chaque appui (attaque, saut, bouclier, saisie,
  impulsion, bas) matraque.

### Tilt, smash, dash attack

Décision de l'utilisateur du 2026-12-06 : **pas de bouton d'attaque forte** (`K` et `B` sont aux spéciaux, issue
#29) ; le smash sort d'une **impulsion de direction et de l'attaque dans la même courte fenêtre**.

- **Impulsion** (`Client.InputReader`) : touche de direction fraîchement pressée (`Q`/`A`/←, `D`/→, `Z`/`W`/↑,
  `S`/↓) **sans** la touche de marche (`Maj` gauche) ; croix fraîchement pressée ; stick gauche passé de la zone morte
  à au moins `STICK_FLICK_THRESHOLD` (0,8) en au plus `STICK_FLICK_TICKS` (3) lectures ; stick droit (ci-dessous).
- **Impulsion puis attaque** : l'attaque pressée au plus `SMASH_INPUT_WINDOW_TICKS` (4 ticks, 67 ms) après
  l'impulsion (0 : au même tick) donne le smash. **Attaque puis impulsion** : le Direct que l'attaque a lancé devient
  le smash si l'impulsion arrive au plus `SMASH_LATE_TICKS` (2) ticks après, tant qu'il n'a rien
  touché (il frappe dès son 2e tick : sa préparation ne sert plus de limite depuis l'issue #128) (`Moves.canUpgrade`) ; c'est un nouveau coup (`moveSeq`), que le serveur accepte à la place du Direct
  (`HitValidation.checkStart`). Les deux touches pressées « ensemble » au clavier donnent ainsi le smash dans les deux
  ordres. Ces deux fenêtres sont dans `CombatConfig` : on les élargit si les smashes sont ratés, on les resserre
  s'ils sortent par accident.
- **Tilt au clavier** : un appui sur une direction fait courir, et une attaque en course donne la Ruée. Le Coup d'élan se fait donc **en
  marchant** (`Maj` + direction + `J`, ou direction tenue depuis un saut). Le
  Montant : `Maj` + `Z` + `J` (ou haut tenu au sol), le Balayage : `S` tenu puis `J`, ou `Maj` +
  `S` + `J`. La touche de marche joue le rôle du stick incliné doucement.
- **Manette** : stick gauche incliné sans à-coup (marche) + `X` donne le tilt, donné d'un coup + `X` le smash, à fond
  en course + `X` la Ruée. **Stick droit** (comme le C-stick du genre) : sorti de la zone morte au-delà
  d'`AIM_STICK_THRESHOLD` (0,6), il attaque dans sa direction sans déplacer le personnage : smash au sol,
  coup aérien dirigé en l'air (vers l'arrière : la Ruade). La croix, numérique, donne toujours
  une impulsion : tilt avant inaccessible à la croix (issue #34, manette).
- **Haut est aussi le saut** : `Z` + `J` presque ensemble annule la préparation du saut (3 ticks) et donne le Coup de
  bélier ; `J` après le décollage donne la Percée.

## États

`Fighter.States` : ceux du déplacement (`Movement.States`), plus les états de combat. L'attribut `MoveState` du
personnage les porte tous ; un état porte le nom de ce que le tick a simulé (un coup de N ticks est « coup » pendant
N ticks exactement).

| État | Quand | Contrôle |
|---|---|---|
| `Attack` | Coup au sol en cours | Aucun contrôle ; le combattant glisse sur son élan (freinage des actions), sauf un coup qui avance de lui-même, qui le mène |
| `AirAttack` | Coup aérien en cours | Élan et chute rapide déjà lancée gardés, dérive possible, regard fixe, pas de saut |
| `AttackLand` | `landingLag` ticks après un coup aérien posé pendant sa fenêtre, sans bouclier pressé juste avant ; aussi après la chute impuissante | Aucun |
| `Tumble` | Éjecté et étourdi en l'air, ou figé par l'arrêt sur image d'un coup reçu qui le soulève | Aucun, pas même la direction |
| `TumbleFall`, `Crash`, `Downed`, `GetUp`, `DownRoll`, `Tech`, `TechRoll` | Mis à terre : culbute, écrasement, allongé, relevé, roulade, rattrapages (section « Mis à terre ») | Voir cette section |
| `Stunned` | Étourdi, posé au sol ; aussi figé par un coup trop faible pour le soulever | Aucun ; glisse sur la poussée |
| `Rebound` | Attaque annulée par une autre : pause, puis recul | Aucun ; glisse, tombe du bord |
| `Shield`, `ShieldStun`, `ShieldDrop`, `ShieldBreak` | Bouclier : voir « Bouclier » | |
| `Roll` | Roulade en cours | Aucun ; se déplace seul, s'arrête au bord |
| `Grab` | Saisie en cours (préparation, fenêtre, récupération d'une saisie ratée) | Aucun |
| `Hold`, `Pummel` | Il tient quelqu'un ; petit coup du maintien | Petit coup, projection |
| `Throw` | Projection en cours | Aucun |
| `Held` | Il est tenu | Matraquage seulement ; figé là où le serveur l'a placé |
| `GrabRelease` | Prise finie sans projection | Aucun ; glisse sur la poussée |
| `AirDodge`, `DodgeLand` | Esquive aérienne (jusqu'au bout de sa fin), récupération si elle touche le sol | Aucun |
| `LedgeHang` | Accroché à un rebord | Les façons de le quitter (section « Accroche au rebord ») |
| `LedgeClimb`, `LedgeRoll`, `LedgeJump` | Remontée (aussi avant l'attaque de remontée), roulade de remontée, le temps de se hisser avant le saut | Aucun ; trajet imposé |
| `Helpless` | Chute impuissante après le spécial haut, jusqu'au sol, au rebord ou à un coup reçu | Dérive seulement |

Un spécial en cours porte le nom `Attack` au sol et `AirAttack` en l'air, selon l'endroit où il se trouve à ce tick.

Un tick (`Fighter.step`), dans l'ordre :

1. **Appuis** sur attaque et saisie : ils ouvrent leur tampon.
2. **Arrêt sur image** (`hitlag`) : rien ne bouge, ni le coup ni le corps ; à la fin, l'éjection reçue part.
3. **Étourdissement** (`hitstun`) : vol d'éjection, ou glisse au sol.
4. **Tenu**, puis **libéré** (`releaseLag`), puis **il tient** (petit coup, projection).
   Puis **mis à terre** : culbute, écrasé, allongé, relevé (après le rebord).
5. **Recul** après une attaque annulée, puis **figement** derrière le bouclier. La **casse** du bouclier passe juste avant la mise à terre.
6. **Récupération d'atterrissage** (`landingLag`, après un coup aérien ou une esquive).
7. **Esquive aérienne** en cours, puis **chute impuissante** (redescente flottante après le coil).
8. **Baisse du bouclier** (relâché sans saut).
9. **Coup** en cours, sinon **bouclier** tenu (saut excepté ; roulade, saisie ou descente d'une plateforme depuis le bouclier), sinon esquive
   aérienne (bouclier pressé en l'air), sinon saisie, sinon spécial, sinon départ d'un coup si le tampon est ouvert.
   Un coup au sol s'arrête si l'élan emporte le combattant hors du bord ; un coup aérien s'arrête à l'atterrissage ;
   un spécial continue (sauf le coil, qui s'arrête à l'atterrissage).
10. Sinon **déplacement libre** (`Movement.step`).
11. **Rebord** : après la prise (point 4), accroché (ou en train de le quitter) ; et en fin
    de tick, un combattant libre (ou en esquive aérienne) qui passe à portée d'un rebord libre en tombant s'y accroche.
12. **Réserve du bouclier** : usure s'il est levé (casse à zéro), recharge sinon.

`Fighter.step` et `Fighter.newState` prennent en dernier argument les réglages en vigueur (`Types.Tuning`,
`CombatConfig.TUNING` par défaut) : le client et le mannequin leur passent `CombatTuning.current()`, pour qu'un
préréglage de debug qui touche au bouclier s'applique.

Coups portés : `Fighter.detectHits(état, personnage, cibles)` rend les cibles que recouvre une zone active ;
`Fighter.registerHit` les marque (un coup ne touche qu'une fois chaque cible) et fige l'attaquant. Coup reçu :
`Fighter.applyHit(état, éjection)` interrompt ce que faisait la cible.

### Un pied posé ne glisse pas (issue #144)

Règle de l'utilisateur, après avoir joué en ligne (2026-12-30) : « ça déplace littéralement le sprite ». Depuis l'issue #128, le corps glissait vers sa
cible, pieds au sol, pour atteindre la portée de la référence.

- **Un pied posé ne glisse pas.** Le corps n'avance que si le geste le montre : pas, fente, saut, appui sur les mains.
- **La portée vient du membre ou de l'accessoire.** Si elle ne peut pas être atteinte ainsi, c'est elle qui baisse.
- **La Ruée glisse exprès**, pour les deux.
- **Une zone de coup est posée sur ce qui frappe** (issue #164, « Zones posées sur les membres ») : jamais dans le vide, ni devant, ni dans le dos.

**Contrôle** (`tests/specs/Footing.spec.luau`) : pour chaque coup au sol des deux personnages, un pied à moins de 0,08 stud du sol ne bouge pas de plus de
0,15 stud d'un tick au suivant, avance du coup comprise. Un pied qui roule sur sa pointe ou son talon ne glisse pas. Les exceptions y sont nommées
une à une : la Ruée, les tours de la projection arrière, l'attaque de relevé tant qu'il est couché, et **chaque pas** du Chud (un dessin remplace
l'autre d'un coup : tick, et quel pied ; l'autre doit rester fixe). Le même fichier juge les zones (`tests/lib/Shown.luau`). `lune run tools/measure-footing.luau [coup]` donne les pieds tick par tick.

| Plus forte glisse d'un pied posé en un tick (studs) | Novice, avant → maintenant | Chud, avant → maintenant |
|---|---|---|
| Neutre | 1,84 → 0,15 au plus | 2,62 (les deux pieds) → un pas, l'autre pied fixe |
| Incliné avant | 1,56 → 0,15 au plus | 2,86 → un pas |
| Incliné haut | 0,84 → 0,15 au plus | 0,81 (les deux pieds) → aucune |
| Incliné bas | 3,50 → 0,15 au plus | 3,07 (les deux pieds) → un pas de 0,28 |
| Smash avant | 0,73 → 0,15 au plus | 3,36 → un pas |
| Smash haut | 0,28 → 0,15 au plus | 0,76 → un pas de 0,28 |
| Smash bas | 1,35 → 0,15 au plus | 2,00 (les deux pieds) → un pas |

**Coups aériens** : la Percée et le Talon plongeant projetaient le corps de 3,1 et 2,7 studs vers l'avant en deux images (Chud : 2,6 et 3,1). Il reste
à 1,6 stud au plus de sa trajectoire. La Fauchée avance encore de 2,3 studs, en deux images.

**Vérifié en jeu** (Studio, 2026-12-30, seul, touches simulées) :

- Pieds lus sur le vrai personnage : 0,14 stud au plus en un tick (Novice) ; chez le Chud, un seul pied bouge par pas.
- Coups touchés à la portée annoncée, ratés un stud plus loin : Balayage, Frappe lourde, Grand balayage ; Coup de souris, Fil de souris, All in, It's over.

Non vérifié en jeu : deux joueurs, la manette.

### Chacun son modèle (issue #144)

Un coup au sol ou un smash prend ses valeurs chez le personnage de Super Smash Bros. (Nintendo 64) qui frappe comme lui, pas chez le même pour tous.
Relevé des huit coups des douze personnages (durées, dégâts, portée, avance, appui des pieds, image par image) : `references/coups/persos/releve.md`, hors
du dépôt. Choix de l'agent, laissés par l'utilisateur.

| Coup | Novice | Pourquoi | Chud | Pourquoi |
|---|---|---|---|---|
| Neutre | Mario | Coup de poing en fente, pied arrière fixe : notre geste | Link | Objet fouetté au bout du bras, corps immobile |
| Incliné avant | Captain Falcon | Coup de pied haut sur un pied planté : ce que notre jambe atteint sans bondir | Link | Arme levée derrière l'épaule, abattue jusqu'au sol, pieds plantés |
| Incliné haut | Mario, sans son avance | Uppercut sauté ; il saute sur place | Ness | Les deux mains levées au-dessus de lui, tenues |
| Incliné bas | Captain Falcon | Balayage de la jambe, accroupi sur l'autre | Link | Lame rasante, le corps ne bouge pas : le fil fait la portée |
| Attaque en course | Mario | Glissade sur la hanche | Pikachu | Tête la première, puis étalé par terre |
| Smash avant | Mario | Un poing loin devant, le corps presque sur place | Samus | Une masse poussée à bout de bras, qui éclate |
| Smash haut | Mario | Tout le corps jaillit vers le haut | Donkey Kong | Les deux mains au-dessus de la tête, pieds plantés, une frappe énorme et brève |
| Smash bas | Captain Falcon | Un coup de pied devant, un derrière | Link | Lame devant puis derrière, sur les mêmes appuis |

**En somme** : les poings de Mario et les jambes de Captain Falcon pour l'un ; une arme (Link surtout) et du poids pour l'autre.

**Taille.** Un personnage de la référence ne mesure pas forcément nos 5,2 studs (447 unités, `Shared.ReferenceScale`) : ses distances sont ramenées à la hauteur du
personnage moyen avant la conversion (Link × 0,74, Captain Falcon × 0,69, Samus × 0,76, Donkey Kong × 0,61, Ness × 1,03, Pikachu × 1,18). Sinon un
géant prêterait une allonge qui n'est pas celle de son geste. Durées, dégâts et éjection ne changent pas.

**Équilibre des deux kits au sol**, huit coups additionnés (un test borne l'écart à 15 %) :

| | Préparation | Durée | Dégâts | Portée devant | Sort le plus tôt |
|---|---|---|---|---|---|
| Novice | 55 images | 318 | 100 | 61,2 studs | Frappe lourde, 27 % |
| Chud | 72 | 341 | 109 | 63,4 | It's over, 24 % |

Le Chud part 2 images plus tard en moyenne et frappe un peu plus fort. Son neutre part à la 6e image, celui du Novice à la 2e : de près, le Novice prend
l'initiative ; à 8 studs, le Fil de souris le tient à distance.

### Élan des coups au sol (issues #47, #125, #128)

Objectif de l'utilisateur (2026-12-30) : **reproduire le moteur de Super Smash Bros. (Nintendo 64)**. Règles relevées dans
sa décompilation publique (table des états communs), aucun code repris :

| Action | Référence | Ici |
|---|---|---|
| Ruée, attaque de remontée du Novice | la piste d'animation donne seule la vitesse, sans freinage | `motion`, un segment par tick tiré de la piste (`ReferenceMoves.motion`) |
| Les autres coups au sol, smashes, saisie, attaque de relevé, bouclier, récupération d'atterrissage | freinage | freinage des actions |
| Sorti du bord pendant un coup au sol, par l'élan ou par son avance | il tombe | il tombe, coup abandonné |

**L'élan d'avant ne compte plus** pendant un coup qui avance : lancé en pleine course ou à l'arrêt, il va au même endroit.

| Coup | Avance à la première image de frappe | Au plus loin | À la fin |
|---|---|---|---|
| Ruée | 5,1 studs (4,5 avant la frappe) | 11,7 | 11,7 |
| Ruée du Chud | 2,4 (1,7 avant la frappe) | 15,1 | 15,1 |
| Attaque de remontée | 1,8 | 4,5, à la 24e image, quand ses pieds se posent | 4,5 |

Le Montant (1,6 stud) et le Balayage (2,3) avançaient puis revenaient, comme là-bas : retiré à l'issue #144, nos pieds restaient posés.

**Lancé avec de l'élan, un coup au sol glisse, et c'est voulu** (décision du 2026-12-30, issue #156) : le freinage est celui de l'original. « Un pied posé ne
glisse pas » vise un corps que le geste déplace sans le montrer. Pour chaque coup au sol des deux personnages : 0,42 stud en marchant (16,8 studs/s), 0,64 à
20, 1,63 en pleine course (30,7) ; un test tient ces 0,64.

La Ruée avançait de 7,8 studs, à vitesse constante puis freinée (issue #47, distance choisie faute de relevé). La sienne vient de la piste
`609_FTMarioAnimDashAttack` : 900 unités × 1,12. Vive au départ (50 studs/s à la 2e image), elle ralentit jusqu'à l'arrêt.

**Cible collée :** à moins de 2,1 studs à l'appui, la Ruée la dépasse pendant sa préparation. Comme dans la référence : sa zone touche aussi 3 studs
derrière lui, mais il a déjà parcouru 5 studs.

### Zones posées sur les membres (issues #128, #164)

Règle de l'original : une zone est un cube accroché à une articulation, qui la suit à chaque image. Ici aussi depuis l'issue #164 :

- **Un membre, une place, une taille.** `limb` : `Arm` ou `Leg` (le plus tendu des deux à cette image), `RightLeg`, `LeftLeg`, `Head`, `Trunk`, ou `Prop`,
  l'accessoire d'un dessin. `at` : 0 l'épaule ou la hanche, 1 le coude ou le genou, 2 la main ou le pied ; pour un accessoire, 0 la prise, 1 son bout.
- **La place vient du geste ou du dessin.** `LimbZones.settle` la relève une fois par tick actif, quand on écrit le personnage (`hitbox.path`). Client, serveur, bots
  et affichage lisent la même (`Hitboxes.center`). Un geste retouché déplace sa zone.
- **Taille, images actives, dégâts et groupes sont ceux de la référence**, ramenés à notre taille (« Chacun son modèle »).
- **Un cube**, pas un disque : il se tourne comme la boîte qu'il teste (règle de l'original), donc il touche aussi dans ses coins. La tolérance du serveur, elle, est
  ronde autour de lui : dans un coin, elle vaudrait sinon une fois et demie.
- **Pas de balayage** entre deux images, contrairement à l'original : 96 à 100 % des mêmes cibles sur un coup entier.
- **Seules restent fixes** les zones conçues pour ce jeu (spéciaux, riposte) et la projection arrière, où c'est le corps de la cible qui frappe.

`tools/reference/fit_hitboxes.py` écrit `src/shared/Characters/GroundMoves.json`. Il ne choisit que l'endroit du membre, celui qui touche le mieux les mêmes cibles
que l'original : la zone du bout entre le coude (ou le genou) et la main (ou le pied), celle de la racine sur l'autre moitié ou sur le tronc. Une cible que
l'original touche et pas nous compte double. **Ne pas retoucher le fichier à la main** ; le relancer après un geste ou un dessin retouché. Il lit le moteur de la
référence gardé sur le poste (`references/hitboxes/`, hors du dépôt).

```bash
uv run --no-project --python 3.13 --with numpy python -I tools/reference/fit_hitboxes.py <checkout principal>/references/hitboxes [Novice.AirUp...] [--verifier]
```

Avant → maintenant, en %. « Communes » et « manquées » : cibles que l'original touche aussi, et cibles qu'il touche et pas nous, coup entier, sur sa vraie cible à dix
boîtes ; « en jeu » : sur la nôtre, le Novice pour les deux personnages. Portée sur lui debout, de face (en l'air, meilleure hauteur de 0 à 7 studs), en studs :

| Coup (modèle) | Zones | Communes | Manquées | Manquées en jeu | Portée : référence | Avant l'issue #164 | Maintenant |
|---|---|---|---|---|---|---|---|
| Direct (Mario) | bras 1,7, bras 0,0 | 83 → 92 | 6 → 2 | 3 → 5 | 1,1 à 6,9 | 1,1 à 6,9 | 1,2 à 6,8 |
| Coup d'élan (Captain Falcon) | jambe 1,8, jambe 1,0, tronc | 89 → 82 | 10 → 15 | 9 → 15 | −0,6 à 5,7 | −0,5 à 5,7 | −1,2 à 6,7 |
| Montant (Mario) | bras 1,7, tronc | 80 → 83 | 17 → 11 | 18 → 9 | −2,4 à 7,1 | −3,0 à 5,7 | −2,7 à 6,0 |
| Balayage (Captain Falcon) | jambe 2,0, jambe 0,4 | 75 → 76 | 15 → 10 | 9 → 7 | −1,3 à 5,4 | −1,3 à 5,4 | −1,0 à 5,0 |
| Ruée (Mario) | jambe 0,2 | 89 → 80 | 7 → 16 | 7 → 9 | 2,2 à 13,9 | 2,0 à 13,8 | 1,8 à 13,9 |
| Frappe lourde (Mario) | bras 2,0, tronc | 85 → 87 | 9 → 11 | 9 → 13 | −0,5 à 9,4 | 0,4 à 9,3 | 0,2 à 9,4 |
| Coup de bélier (Mario) | bras 1,0 | 90 → 92 | 8 → 7 | 9 → 9 | −3,8 à 6,0 | −3,8 à 6,0 | −3,0 à 6,2 |
| Grand balayage (Captain Falcon) | jambe 2,0, jambe 0,0 | 88 → 85 | 10 → 6 | 10 → 6 | −6,5 à 7,2 | −6,3 à 7,2 | −6,3 à 6,8 |
| Toupie (Mario) | jambe droite 0,6, jambe gauche 1,6, jambe 0,0 | 85 → 89 | 7 → 4 | 6 → 5 | −3,4 à 4,3 | −3,3 à 4,3 | −4,0 à 5,4 |
| Fauchée (Mario) | jambe 1,2, jambe 0,0 | 84 → 83 | 10 → 14 | 7 → 12 | −2,3 à 7,4 | −1,6 à 7,2 | −1,9 à 8,5 |
| Ruade (Mario) | jambe 2,0, jambe 0,0, jambe 0,5 | 87 → 93 | 7 → 3 | 6 → 5 | −6,6 à 4,1 | −6,6 à 4,0 | −7,3 à 5,1 |
| Percée (Mario) | jambe 2,0, jambe 0,6 | 78 → 81 | 21 → 18 | 19 → 14 | −4,2 à 8,1 | −3,7 à 6,0 | −2,7 à 7,4 |
| Talon plongeant (Mario) | jambe 2,0, jambe 1,0 | 79 → 84 | 13 → 13 | 13 → 11 | −2,4 à 8,1 | −2,8 à 6,4 | −2,8 à 7,9 |
| Saisie (Mario) | bras 1,1 | 65 → 100 | 35 → 0 | 2 → 18 | 0,0 à 5,3 | 0,0 à 5,3 | 0,1 à 5,3 |
| Attaque de remontée (Mario) | jambe 1,1, tronc | 76 → 78 | 23 → 22 | 22 → 21 | −0,5 à 7,2 | 0,4 à 7,5 | 0,1 à 7,9 |
| Attaque de relevé (Mario) | tête | 83 → 89 | 15 → 6 | 15 → 6 | −6,7 à 6,1 | −6,7 à 6,1 | −6,7 à 7,4 |
| Coup de souris (Link) | objet 0,62, bras 1,0 | 79 → 88 | 14 → 10 | 13 → 9 | −0,6 à 6,8 | −0,7 à 6,7 | −1,2 à 6,9 |
| Clavier (Link) | objet 0,5, bras 1,7 | 90 → 80 | 7 → 19 | 6 → 18 | −3,5 à 7,2 | −3,5 à 7,2 | −2,3 à 7,4 |
| Écran (Ness) | objet 0,57 | 87 → 86 | 13 → 14 | 14 → 15 | −3,8 à 3,7 | −3,8 à 3,7 | −2,1 à 3,4 |
| Fil de souris (Link) | objet 0,88, objet 0,25 | 86 → 87 | 14 → 4 | 14 → 5 | 0,5 à 8,2 | 0,7 à 8,1 | −0,3 à 7,9 |
| Chaise à roulettes (Pikachu) | tête, tronc | 89 → 83 | 7 → 10 | 7 → 7 | 0,4 à 16,4 | 0,4 à 16,6 | −0,2 à 17,7 |
| All in (Samus) | objet 0,75, objet 0,0, bras 0,3 | 87 → 81 | 12 → 19 | 13 → 17 | −0,3 à 6,9 | −0,3 à 6,8 | −0,3 à 8,2 |
| We're so back (Donkey Kong) | objet 0,45 | 87 → 89 | 12 → 9 | 13 → 10 | −2,8 à 2,7 | −2,7 à 2,7 | −1,6 à 3,2 |
| It's over (Link) | objet 1,0, objet 0,12, bras 1,5 | 84 → 85 | 13 → 4 | 13 → 2 | −7,0 à 8,3 | −6,7 à 8,3 | −6,7 à 8,3 |
| Chaise tournante (Mario) | objet 0,5, jambe 1,9, tronc | 85 → 74 | 7 → 0 | 6 → 1 | −3,4 à 4,3 | −3,3 à 4,3 | −4,0 à 6,0 |
| Coup de boule (Mario) | tête, tronc | 84 → 77 | 10 → 19 | 7 → 16 | −2,3 à 7,4 | −1,6 à 7,2 | −2,3 à 7,5 |
| Écran cathodique (Mario) | objet 0,5, tronc, bras 2,0 | 87 → 81 | 7 → 14 | 6 → 12 | −6,6 à 4,1 | −6,6 à 4,0 | −7,3 à 4,1 |
| 29 ans (Mario) | objet 0,88, bras 1,9 | 78 → 70 | 21 → 23 | 19 → 20 | −4,2 à 8,1 | −3,7 à 6,0 | −1,4 à 8,1 |
| Charbon (Mario) | objet 0,5, objet 0,0 | 79 → 74 | 13 → 25 | 13 → 24 | −2,4 à 8,1 | −2,8 à 6,4 | −2,4 à 7,6 |
| Canne à pêche (Mario) | objet 0,82 | 65 → 69 | 35 → 4 | 2 → 6 | 0,0 à 5,3 | 0,0 à 5,3 | 0,1 à 5,3 |
| Clavier rasant (Mario) | objet 0,88, tronc | 57 → 70 | 39 → 20 | 40 → 20 | −0,5 à 7,2 | −1,4 à 4,6 | −2,1 à 6,8 |
| Clavier au sol (Mario) | objet 0,75 | 83 → 78 | 15 → 17 | 15 → 14 | −6,7 à 6,1 | −6,7 à 6,1 | −6,5 à 7,4 |

**La part commune ne monte pas partout, et c'est le prix de la règle.** Les anciennes zones étaient calées librement sur cette mesure, y compris là où rien n'était
dessiné. Posées sur le membre, elles ne vont que là où va notre geste :

- **Le corps avance d'un pas ou frappe d'un autre membre** quand l'original reste en arrière : c'était le cas de la Frappe lourde et de l'Attaque de relevé, gestes refaits à
  l'issue #170 (ci-dessous).
- **Le membre passe plus haut ou plus bas** : Coup d'élan (pied à 2,7 studs de haut au lieu de 3,3), Balayage et Grand balayage (à 0,8 au lieu de 0,1).
- **Un seul dessin tient toute la fenêtre** chez le Chud quand la lame ou le poing de l'original tourne : Clavier, 29 ans, Charbon, Coup de boule.
- **Deux mains, un seul objet** : Écran et We're so back n'ont qu'une zone au milieu quand l'original en a une par main, à 1,3 stud l'une de l'autre.

Pour rapprocher un coup, retoucher son geste ou son dessin, jamais décaler sa zone.

**Gestes refaits d'après l'original (issue #170)** : Frappe lourde et Attaque de relevé. Images actives, dégâts, angles et durées inchangés.

| | Manquées en jeu | Tronc à la frappe | Portée | Surface touchable |
|---|---|---|---|---|
| Frappe lourde | 19 → 13 % | 4,0 → 2,1 studs devant ses pieds (épaule : 4,7 → 3,5 ; original 1,9) | 1,3 à 9,7 → 0,2 à 9,4 | 8,8 → 13,2 studs² (original 16,6) |
| Attaque de relevé | 27 → 6 % | | −6,0 à 7,8 → −6,7 à 7,4 | 7,6 → 6,9 studs² (original 11,4) |

- **L'épaule porte loin sans que le corps avance** : buste penché de 36°, bassin et buste tournés, l'épaule droite passe 2 studs devant les hanches. Plus couché, la même
  rotation l'abaisse au lieu de l'avancer : à 72°, le coup s'arrêtait à 7,8 studs.
- **Écarté, un bras très allongé** : à 1,4 stud au lieu de 0,45, il ne gagnait qu'un point de cibles manquées, et le coude s'ouvre à l'écran dès 0,85.
- **Écartés, les deux poings en un seul pas** : sans rotation du buste, 22 % de cibles manquées et 8,9 studs.
- **Ce qui manque encore à la Frappe lourde** : une cible qui n'offre que son corps entre 8 et 9,5 studs. Le poing géant de l'original y va, le nôtre a la taille de sa main.
- **Un bras allongé de 0,45 et tout droit montre déjà une fente au coude** à l'écran, sur l'image de frappe : 12° de pli la ferment presque (poing à la même place).
- **Vérifié en jeu** (Studio, 2027-01-01, seul, touches simulées) : Frappe lourde touchée à 0,5 et 9,1 studs, ratée à 10,6. Attaque de relevé, sur le ventre : tête du
  mannequin relevée à chaque image, à 0,04 stud au plus de sa place calculée aux quatre images de frappe. Non vérifié en jeu : départ sur le dos, deux joueurs, manette.

- **Portée devant qui baisse** : Balayage 5,4 → 5,1, Grand balayage 7,2 → 6,9 (Novice), Écran 3,7 → 3,5, Fil de souris 8,1 → 7,9 (Chud). Rien d'autre ne perd.
- **Portée devant qui monte d'un stud ou plus** : Coup d'élan, Fauchée, Toupie, Ruade, Percée, Talon plongeant, Attaque de relevé (1,3) ; Chaise à roulettes, All in, Chaise
  tournante, 29 ans, Charbon, Clavier rasant, Clavier au sol. Pour l'essentiel, c'est le bras de garde de la cible, qui se touche maintenant : sur la cible de la
  référence, ces coups gagnent 0,7 stud au plus, sauf 29 ans et Clavier rasant, dont l'objet est loin devant l'ancienne zone.
- **Dans le dos** : le Talon plongeant ne recule plus ; We're so back, Écran, Clavier et 29 ans touchent 1,1 à 2,3 studs moins loin derrière.
- **Vérifié en jeu** (Studio, 2026-12-31) : cible de face touchée à 6,7 studs et ratée à 7,3 (Direct, Coup de souris), touchée à 4,9 et ratée à 5,6 (Balayage). Bots :
  65 coups portés. Contre un bot qui se bat : six coups annoncés, six acceptés par le serveur (un septième sur le mannequin, accepté aussi). Non vérifié en jeu : deux joueurs, retard réseau, manette.
- **Ordre du relevé vérifié** sur le modèle de la référence : il frappe derrière lui, puis devant.
- **Attaque de remontée** : une seule version, celle d'en dessous de 100 %. Intangible jusqu'à sa 2e image de frappe (`LedgeConfig`, 26 ticks depuis
  l'appui) ; notre remontée dure 20 ticks, celle de la référence 19.
- **Projection arrière** : le corps de la cible décrit un cercle, donc passe devant et derrière le plan de combat. Aux images 21, 22 et 36, il est trop
  loin de ce plan : aucune zone, comme là-bas.
- **Coup de bélier, tête intangible aux images 7 à 10 : pas encore repris** (issue #139). La tête a maintenant sa boîte à elle : il reste à dire quand la retirer.
- **Un seul coup par cible** à l'attaque de relevé : la référence peut toucher deux fois, mais la première envoie déjà la cible à 16 studs.

**Ce qui se punit** (calculé), en ticks où l'attaquant ne peut rien faire :

| Coup | Raté, après sa dernière image de frappe | Bloqué à la première image, une fois le défenseur libre |
|---|---|---|
| Direct | 14 | 12 |
| Coup d'élan | 14 | 11 |
| Montant | 25 | 29 |
| Balayage | 15 | 14 |
| Ruée | 12 | 24 |
| Frappe lourde | 33 | 26 |
| Coup de bélier | 44 | 40 |
| Grand balayage | 27 | 31 |
| Saisie | 9 | passe au travers |
| Coup de souris, Clavier, Écran, Fil de souris | 14, 19, 15, 20 | 12, 13, 23, 19 |
| Chaise à roulettes, All in, We're so back, It's over | 38, 26, 41, 26 | 44, 18, 30, 30 |

**Smashes bas contre les esquives** : deux frappes courtes (4 à 5 images) séparées par 6 à 7 images sans zone, au lieu d'un seul balayage de 22 images. Une
roulade (14 images intangibles) ou une esquive aérienne (24) les traverse, au bon moment.

### Coups aériens de la référence (issue #128, lot 3)

Portées : tableau ci-dessus. Une zone ne chevauche pas les deux forces d'un coup.

- **Coup à deux forces** (`ReferenceMoves.fading`) : la partie faible est du même groupe, elle ne retouche pas une cible déjà touchée. Elle en touche
  une autre.
- **Coup multiple** : chaque paire de zones du Talon a son `group`, écrit par le script. L'image sans zone entre deux coups est celle de la référence.

**Talon plongeant de bout en bout** (`lune run tools/measure-aerials.luau multiple`), attaquant et cible en l'air, à 2,5 studs :

| | Avant | Maintenant |
|---|---|---|
| Dégâts | 15 en un coup | 8 × 3 = 24, à tout pourcentage |
| Durée vécue par l'attaquant | 46 ticks | 86 : 38, plus 8 pauses de 6 |
| Cible | envoyée vers le bas, sort dès 104 % | descend de 14,6 studs avec lui (15,0), s'écarte de 4,0, encore étourdie 14 ticks à la fin |

- **Les huit coups touchent une cible à 2,5 studs au plus** au départ (4,0 avant l'issue #144), 2 studs plus bas que lui : elle s'écarte de 4 studs pendant le coup.
  À sa hauteur, six.
- **Usure** : une seule entrée dans la file par exécution. Ses 3 points n'en perdent aucun : l'arrondi les rend, comme au Direct.
- **Bouclier** : 3 de réserve par coup, 24 pour les huit. Le défenseur reste figé d'un coup au suivant.
- **Contre du Chud** : il ne rend que le premier coup, soit le minimum (8). La riposte est intangible jusqu'à la fin de sa frappe ; le
  martèlement peut ensuite toucher sa récupération. Elle porte à 5,9 studs, le Talon à 7,9 : au loin, elle ne l'atteint pas.
- **Coup refusé par le serveur** (cible intangible, invulnérable ou hors de portée) : le client l'a vu toucher et s'est figé 6 ticks. Le serveur compte
  la même pause (`countRefused`), sinon trois refus de suite sortaient tous les coups suivants de leur fenêtre. Annuler la pause chez le client ne
  suffit pas : à 100 ms d'aller-retour, elle est déjà finie. Une fois par groupe, dans sa fenêtre, à 16 studs près
  (`REFUSED_RANGE_TOLERANCE`) : un client modifié ne gagne jamais plus que huit pauses, ce qu'obtient celui qui touche huit fois. Même règle
  pour le tiers que frappe le corps d'une projection arrière : le départ de la cible attend cette pause aussi. Rien pour un autre coup à un seul
  groupe : sa pause (7 ticks au gravity coil) tient dans la marge ordinaire de 12.
- **Croisements** : une fusée croisée disparaît, l'attaquant se fige 6 ticks sans reculer et continue de frapper.
- **Sur une cible au sol**, depuis 4 studs : 3 coups, puis il se pose et doit ses 35 ticks (bouclier pressé : aucun).

**Fenêtre du contre face aux coups longs** : il encaisse au premier contact, pas pendant toute la fenêtre du coup. La durée active de l'attaque ne
change donc pas l'instant où il faut le presser (5 à 28 ticks avant le contact). Ouvert trop tôt contre une Toupie, il finit pendant qu'elle
touche encore, et la prend en récupération.

**Depuis un saut**, cible debout au sol : ticks après le décollage où l'appui touche (`measure-aerials.luau sauts`) :

| Coup, distance | Saut court, avant | Maintenant | Saut haut, avant | Maintenant |
|---|---|---|---|---|
| Toupie, 2,5 studs | 1 à 5 ; 23 à 43 | 1 à 44 | 1 ; 50 et plus | 1 ; 30 et plus |
| Fauchée, 5 | 28 à 39 | 15 à 36 | 54 et plus | 41 et plus |
| Ruade, 4,5 derrière | 1 à 2 ; 29 à 40 | 22 à 36 | 56 et plus | 48 et plus |
| Percée, 4 | jamais | 1 à 6 ; 37 à 45 | jamais | 1 à 3 |
| Talon plongeant, 4 | jamais | 1 à 37 | jamais | 28 et plus |

**Avance de l'attaquant** qui se pose juste après avoir touché une cible debout (ticks ; négatif : la cible agit d'abord), avant → maintenant
(`measure-aerials.luau suites`). Les deux colonnes « Bloqué » sont celles du bouclier de l'issue #146, qui fige bien plus longtemps :

| Coup | Posé, 0 % | 30 % | 60 % | Bouclier pressé, 0 % | 60 % | Bloqué, posé | Bloqué, bouclier pressé |
|---|---|---|---|---|---|---|---|
| Toupie | +6 → +10 | +13 → +26 | +29 → +46 | +17 → +21 | +40 → +57 | +13 | +24 |
| Fauchée | −10 → −6 | 0 → +13 | +23 → +35 | +17 → +21 | +50 → +62 | 0 | +27 |
| Ruade | +7 → +9 | +21 → +28 | +43 → +50 | +19 → +21 | +55 → +62 | +15 | +27 |
| Percée | ne touchait pas → −21 | → +4 | → +44 | → +16 | → +81 | −16 | +21 |
| Talon plongeant, un seul des huit coups | ne touchait pas → −15 | → −15 | → −15 | → +17 | → +17 | −26 | +6 |

**Ce qui se punit** : raté en l'air, après la dernière image de frappe, avant → maintenant : Toupie 12 → 13, Fauchée 16 → 13, Ruade 17 → 20, Percée
14 → 28, Talon 20 → 6. Posé pendant la frappe : 14, 30, 15, 40 et 35 ticks, inchangés, mais la fenêtre où ils sont dus est bien plus longue.

**Avec les smashes et les prises** (`CombinedMoves.spec`) : usure partagée ; contre et bouclier sur chaque coup, corps lancé compris ; saisie dès
le premier tick libre après un coup aérien posé, puis projection. Un Talon plongeant sur un lanceur ne passe pas tant qu'il est intangible, puis touche et
libère la cible.

**Pas encore vérifié en jeu** (2026-12-30) : tout ce qui précède vient de la simulation, des tests et des planches.

### Atterrir pendant une attaque aérienne (issue #96)

Règles de Super Smash Bros. (Nintendo 64), relevées le 2026-12-30 dans sa décompilation publique, aucun code repris. Se poser
interrompt toujours le coup ; ce que cela coûte dépend du moment :

| Cas | Référence | Ici |
|---|---|---|
| Posé pendant que le coup touche | récupération longue | `landingLag`, pendant `landingWindow` |
| Posé avant ou après | atterrissage ordinaire | atterrissage ordinaire (`Land`) : libre au tick suivant |
| Bouclier (Z) pressé au plus 10 images avant le sol | atterrissage ordinaire | pareil, `CombatConfig.SMOOTH_LANDING_TICKS` (10, ou au tick même) |
| Glisse jusqu'au bord pendant la récupération | s'y arrête et reprend la main, s'il fait face au vide sans pousser la direction à fond ; sinon il tombe | pareil (`stepLanding`), quel que soit ce qui le déplace : élan ou poussée |
| Posé très lentement (moins de 20 unités par image, 14,0 studs/s) | l'atterrissage ordinaire est sauté ; la récupération longue reste due | non repris : l'atterrissage ordinaire bloque toujours ses 4 ticks (issue #117) |

**Fenêtres.** Dans la référence, le script d'animation de chaque coup ouvre et ferme la récupération longue. Pour le
personnage moyen, ce sont exactement les images où le coup touche (le Talon plongeant : du premier au dernier coup), sur ses cinq coups aériens ; chez dix autres personnages, 38
coups sur 50 suivent la même règle, 9 ont une fenêtre différente et 3 aucune (Kirby n'a pas été relevé). Choix de l'utilisateur du 2026-12-30 : la même règle ici, donc la fenêtre active.
Depuis l'issue #128, ces fenêtres sont celles de la référence.

**Durées.** Celles du personnage moyen de la référence (14, 30, 15, 40 et 35 images : longueur de son animation
d'atterrissage, divisée par sa vitesse de lecture), retenues le 2026-12-30. L'utilisateur a laissé ce choix à l'agent, sans
comparer en jeu : **ressenti à confirmer**. Écartés : les durées d'avant (6 à 14 ticks, rater l'appui ne coûtait presque rien)
et la moyenne des deux (10 à 25). Pour les adoucir, changer `landingLag` dans les deux kits.

Ticks perdus selon le tick d'atterrissage (`lune run tools/measure-landing.luau`), identiques pour le Chud ; avec le
bouclier pressé juste avant, 0 partout (avant : aucun effet) :

| Coup (Novice / Chud) | Avant #96 | Avant #128 | Maintenant |
|---|---|---|---|
| Toupie / Chaise tournante | 1 à 26 : 6 | **4 à 15 : 14** | **3 à 36 : 14** |
| Fauchée / Coup de boule | 1 à 26 : 9 | **8 à 11 : 30** | **11 à 26 : 30** |
| Ruade / Écran cathodique | 1 à 25 : 10 | **7 à 9 : 15** | **10 à 19 : 15** |
| Percée / 29 ans | 1 à 23 : 7 | **6 à 10 : 40** | **2 à 11 : 40** |
| Talon plongeant / Charbon | 1 à 35 : 14 | **13 à 16 : 35** | **10 à 32 : 35** |

Hors de ces ticks : l'atterrissage ordinaire (3 ticks perdus, ajoutés par l'issue #117).

- **Pas de conflit avec l'esquive :** pendant une attaque aérienne, le bouclier ne lance rien. Pressé une fois le coup fini en
  l'air, il esquive comme d'habitude. Gardé enfoncé, il lève le bouclier à l'atterrissage. C'est l'appui qui compte, pas le
  maintien, et il compte aussi pendant l'arrêt sur image.
- **Autres joueurs :** le tick exact et l'appui ne se devinent pas de l'extérieur. Le client dit avec `end` ce qu'il doit, le
  serveur l'écrit dans `CombatLanding` ; sans annonce, l'atterrissage se montre ordinaire. L'annonce devance le corps
  affiché : la pose attend qu'il touche le sol (`LANDING_WAIT_TICKS` au plus). Écourtée au bord, `recovered` y met fin.
- **Serveur :** après un coup aérien, le suivant attend sa fin annoncée plus sa récupération (`HitValidation.landingEnd`), ou
  sa durée entière sans annonce. La fin est comptée au tick annoncé, pas à l'arrivée du message : un retard du réseau ne
  fait pas refuser la suite. Un coup annoncé fini ne touche plus, et un coup qui a touché n'a pas pu finir avant sa
  frappe et son arrêt sur image : répété au plus vite, il n'enchaîne pas plus qu'avant #96. Le serveur ne sait pas si le
  bouclier a été pressé : un client modifié qui annonce toujours 0 obtient ce qu'un joueur parfait obtient.
- **Atterrissage ordinaire :** il bloque 4 ticks, 8 après une chute rapide (issue #117), y compris après une attaque aérienne sans récupération.
  Arrêté au bord pendant sa récupération, le combattant est libre aussitôt.

### Mis à terre (issue #103)

Règles et durées de Super Smash Bros. (Nintendo 64), relevées le 2026-12-30 dans sa décompilation publique
(`VetriTheRetri/ssb-decomp-re`), aucun code repris. Valeurs dans `Shared.DownConfig`, règles pures dans `Shared.Combat.Downed`,
déroulé dans `Fighter` (`stepTumble`, `stepTumbleFall`, `landTumble`, `stepDown`).

| Moment | Règle |
|---|---|
| Seuil d'envol | Éjection d'une force d'au moins **60 unités par image** (`EjectionConfig.KNOCKDOWN_FORCE`), soit 41,9 studs/s au départ. Le même seuil choisit le geste d'un gros coup. En dessous : étourdi, puis chute ou repos ordinaire |
| Culbute (`Tumble`, puis `TumbleFall`) | Dure jusqu'au sol, étourdissement fini compris. En sortent : spécial, attaque aérienne, saut en l'air, rebord. La direction seule dévie la chute, sans plus. Le bouclier n'y lance **pas** l'esquive |
| Sol touché | Bouclier pressé moins de 20 ticks avant : rattrapage, sur place ou en roulant du côté tenu. Sinon écrasement, sur le ventre ou sur le dos selon la rotation (`Downed.isProne`). Pas de rebond |
| Écrasé (`Crash`), allongé (`Downed`) | 26 ticks sans contrôle, puis allongé 180 au plus. Dégâts reçus × 0,5 ; allongé, insaisissable |
| Sortie | Attaque ou spécial : attaque de relevé (retenue 60 ticks si pressée pendant l'écrasement). Côté : roulade. Haut, bouclier ou saut : relevé, qu'un saut (ou bas, sur une plateforme traversable seulement) écourte passé le tick 22 |

| Façon | Durée (ticks) | Intangible | Distance | Source |
|---|---|---|---|---|
| Relevé | 30 | 22 | | script `DownStandD` |
| Roulade au sol, avant ou arrière | 36 | 20 | 13,7 studs (1 050 unités × 1,12, la taille du modèle), poussée restante en plus ou en moins | script `DownForwardD`, piste de déplacement |
| Attaque de relevé | 49 | 24 | | script `DownAttackD` |
| Rattrapage sur place | 26 | 24 | | script `Tech` |
| Rattrapage en roulant | 40 | 20 | 15,6 studs (1 200 unités × 1,12), poussée restante en plus ou en moins | script `TechF`, piste de déplacement |

- **Seuls les coups assez forts mettent à terre, en l'air aussi.** Dans la table des états de la référence, `DamageAir1` à `3` finissent
  par `ftCommonDamageCommonProcUpdate` (chute ordinaire) ; seuls `DamageFly*` et `DamageE2` passent par la culbute. L'issue
  disait l'inverse.
- **Attaque de relevé** (`GetUpAttack`, 23e emplacement) : frappe derrière aux ticks 20 et 21, devant aux ticks 25 et 26, 6
  points, force fixe de 82,4 unités (57,5 studs/s) à l'angle automatique. Elle met donc toujours à terre. Zones et ordre : ceux de la
  référence (« Zones posées sur les membres »).
- **Choix, pas des valeurs relevées :** rotation de la culbute (`ROTATION`), profil de vitesse des roulades (vive au départ),
  saut qui relève, freinage des actions pendant l'écrasement.
- **Boîtes touchées** : couchées pendant l'écrasement et l'allongé (« Boîtes touchées »).

Pourcentages qui mettent à terre et qui sortent des limites : « Mesures de l'éjection ». Projections, Frappe lourde, Coup de bélier et
attaques de remontée et de relevé mettent toujours à terre ; le Direct, jamais.

**Serveur :** il retient chaque combattant mis à terre (`Downed.Record`) depuis le coup qu'il a lui-même appliqué. Le client annonce
`down` ; `Downed.judge` l'accepte, la fait attendre ou la refuse. Tant qu'il n'est pas relevé, ni coup, ni bouclier, ni esquive
(`Downed.isBusy`), sauf l'attaque de relevé, une fois. Dégâts réduits, intangibilité et prise refusée viennent de là.

- **Le réseau seul ne fait rien perdre.** Le serveur voit le corps en retard sur l'annonce. Trop haut, trop loin du bord ou encore
  figé : l'annonce attend dans une file (4 au plus, dans l'ordre), rejugée à chaque image. En attendant, rien n'est accordé.
  Refuser d'emblée laissait un corps rapide sans écrasement, donc sans coup ni bouclier jusqu'au prochain choc.
- **Tolérances courtes**, puisque l'attente absorbe le retard : 8 studs de haut, 4 de côté, 12 jusqu'au bord. Les premières (18 et
  14) laissaient un client modifié se rattraper en plein vol.
- **Sortie arrivée trop tôt** : datée du premier tick permis (26 après l'écrasement). Son intangibilité et son attaque partent de là ;
  d'ici là il est encore écrasé, dégâts réduits compris.
- **Une fin (`Free`) en attente** cède la place à l'annonce suivante : sinon elle bloquait la file.
- L'attribut s'efface 60 ticks après la fin : un joueur qui arrive ensuite ne rejoue pas un vieux relevé.

**Affichage :** l'attribut `CombatDown` (`numéro:sorte:ventre`) est écrit avant `CombatStun` ; il devance le corps affiché, qui finit
d'abord de tomber. Dans ses dix derniers ticks de chute, le corps rejoint la première pose de son écrasement (`Downed.settle`) :
il arrive à plat, jamais debout. `contact` (« Gestes des états ») le pose sur le sol.

- **Le rebond de l'écrasement est dans le geste** (canal `rise`), pas dans la simulation : boîte touchée et place ne bougent pas.
  Hauteur du point le plus bas, moyenne de deux personnages de la référence ramenés à 5,2 studs :

  | | Premier sommet | Creux | Second sommet | Second contact |
  |---|---|---|---|---|
  | Ventre | 2,83 studs, tick 11 | | | tick 20 |
  | Dos | 1,08 stud, tick 4 | 0,53, tick 7 | 0,93, tick 15 | tick 20 |

  Il finit à 0,02 stud du sol au plus, sur la première pose de l'allongé.
- **Envoyé vers le haut**, il vrille debout pendant l'étourdissement seulement, puis bascule en 15 ticks dans la culbute commune
  (`fall`, `Downed.topple`). Un passage direct d'un geste à l'autre retournait le corps en une image.
- **Côté de la chute vu par un autre joueur :** prévu une fois à la fin de l'étourdissement et gardé, puis remplacé par celui
  qu'annonce le serveur. Le recalculer à chaque image faisait basculer le corps juste avant le sol (jusqu'à 173° en une image).
- **Allongé jusqu'à l'annonce suivante** : l'autre joueur ne le redresse jamais de lui-même, même si le relevé arrive tard.
- **Corps d'un autre joueur sous le sol** (`Downed.shownHeight`) : le moteur l'interpole et, à l'atterrissage, fait passer sa racine
  jusqu'à 2,1 studs sous le bloc une image ou deux. Annoncé à terre, il est posé sur le bloc quand même (`SINK_MAX`), à la
  hauteur de l'image dessinée. Avec une pose en retard d'une image et une chute prévue d'avance, son point le plus bas était passé de −3,2
  studs à −0,36 au pire (14 chutes) ; non remesuré en jeu depuis l'issue #163.

**Vérifié en jeu** (Studio, 2026-12-30) : joueur (Novice, Chud) et mannequin ; écrasement, allongé, relevé seul, rattrapage (`L`), attaque
(`J`), roulade (`D`, 13,7 studs). Corps du mannequin allongé : point le plus bas à 0,00 stud.

**Vérifié à deux joueurs** (deux fenêtres, chacun frappe l'autre, même date) : culbute, écrasement, allongé, chaque sortie. Chez les
deux : même geste et même côté, dégâts réduits de moitié allongé (6,5 au lieu de 13), aucun dégât pendant l'intangibilité. Réseau
simulé (`settings().Network`), latence mesurée d'environ 125 puis 400 ms : écrasement à 87 studs/s, sorties et attaques pressées
dès que possible, glissade hors du bord suivie d'un coup aérien, tout est accepté. **Non vérifié :** la manette.

### Boîtes touchées (issues #109, #133, #164)

Là-bas, dix boîtes penchées suivent les articulations de la cible, bras compris. Ici aussi : **un combattant se touche sur les parties de son corps affiché**, tête, tronc,
bras et avant-bras, cuisses et jambes. Rien n'est touchable là où le corps n'est pas : ni sous un attaquant qui replie ses jambes en l'air, ni à côté d'un bras.

- **Rien à écrire à la main.** `BodyBoxes` les tire du geste en poses clés (`BodyPose.eachFrame`) ou du dessin (`Drawings`, champs `half` et `body`) : chaque boîte est
  penchée comme son membre et serrée sur ses pièces. Un geste retouché déplace ses boîtes ; un personnage de plus les a d'office.
- **Prises : tronc et tête seulement** (`Hitboxes.grabRects`), comme là-bas. Coups, objets et explosions : tout (`Hitboxes.hurtRects`).
- **L'accessoire du Chud frappe mais ne se touche pas** : il frappe de loin sans tendre le bras, et c'est sa lenteur qui le punit.
- Le corps du déplacement (`bodyHalfWidth`, `bodyHeight`) est à part et n'a pas changé.

**Une seule règle**, `Hurtbox.of(personnage, posture, regard, coup en cours)`, lue par celui qui vise, le serveur, les bots, les objets, les prises, l'éclat des coups et
l'affichage (`H`). Le résultat est gardé en mémoire et partagé : ne pas le modifier.

**Niveau de détail.** Le serveur ne reçoit aucune pose : les boîtes ne dépendent que de ce qu'il a lui-même accepté.

| Moment | Boîtes | Corps affiché hors des boîtes |
|---|---|---|
| Pendant un coup (spéciaux, saisie, roulade, projections compris) | celles du geste à ce tick, fondus d'entrée et de sortie compris | 0 (au plus 0,7 stud de vide au bord d'un corps en boule) |
| `Standing` : au sol | la garde (Novice), le dessin moyen de la boucle de repos (Chud) | repos et marche 13 à 19 %, course 26 à 33 %, freinage 48 à 57 % |
| `Airborne` : en l'air, culbute et rebord compris | la chute | chute 3 à 6 %, sauts 21 à 34 %, culbute 33 à 39 % |
| `Prone`, `Supine` : allongé | le corps couché, sur le ventre ou sur le dos | 0 ; le rebond de l'écrasement n'est pas suivi |
| `Guarding` : bouclier levé | le geste de garde (Novice), le dessin de garde (Chud) | 1 % et 4 % (14 et 27 % avant) |
| `Blocking` : figé par un coup bloqué | le geste du coup bloqué (Novice), le dessin de garde (Chud) | 7 % et 16 % (le Chud s'écrase la première moitié du figement) |

La marche, la course et les sauts ont une phase que le serveur ne connaît pas : la suivre demanderait de croire le client. Leur corps reste proche de la posture (tête à
0,2 à 0,8 stud, 1,5 au départ de course et au saut arrière). Étourdi, tenu, pendu au rebord ou en culbute, l'écart est plus grand, surtout chez le Chud (39 à 65 %) :
ces états, le serveur les connaît, ils peuvent avoir leur posture (issue #169). Une posture de plus = une ligne dans `Hitboxes.Postures`, un corps dans `stances` (pose, geste ou dessin), et
`Hurtbox.posture` qui la choisit.

**Passage d'une posture à l'autre :** debout ou en l'air dès qu'il n'est plus couché (relevé, roulade, attaque, rattrapage). L'intangibilité couvre le changement. En finissant
une roulade au sol, il se touche comme debout alors que la référence est encore ramassée.

**Taille.** Au repos : bras de garde jusqu'à 2,4 studs devant (Novice), 2,5 (Chud, sa tête) ; tête à 4,9 et 5,2 de haut. Le Chud passe la moitié de son repos la tête
basse : sa posture est entre les deux, à un demi-stud près en moyenne. La cible de la référence va à 1,8 devant et 4,8 de haut.

**Surface où un attaquant se touche**, images actives (studs², avant → maintenant ; référence quand le modèle est le personnage moyen) :

| Coup | Novice | Chud | Référence |
|---|---|---|---|
| Direct ; Coup de souris | 14,6 → 11,6 | 13,1 → 9,5 | 13,6 |
| Coup d'élan ; Clavier | 16,2 → 10,0 | 14,6 → 9,4 | - |
| Montant ; Écran | 17,9 → 11,6 | 19,4 → 9,2 | 12,5 |
| Balayage ; Fil de souris | 13,3 → 8,3 | 13,0 → 9,5 | - |
| Ruée ; Chaise à roulettes | 12,8 → 9,1 | 21,7 → 9,8 | 8,6 |
| Frappe lourde ; All in | 13,0 → 13,2 | 13,3 → 9,9 | 16,6 |
| Coup de bélier ; We're so back | 13,3 → 7,4 | 15,9 → 9,3 | 10,4 |
| Grand balayage ; It's over | 13,6 → 7,9 | 13,9 → 9,7 | - |
| Toupie ; Chaise tournante | 15,5 → 11,1 | 14,6 → 8,4 | 11,2 |
| Fauchée ; Coup de boule | 16,4 → 9,3 | 23,4 → 14,5 | 10,7 |
| Ruade ; Écran cathodique | 16,3 → 7,6 | 18,2 → 9,3 | 7,6 |
| Percée ; 29 ans | 15,6 → 8,0 | 18,2 → 9,4 | 10,2 |
| Talon plongeant ; Charbon | 16,0 → 9,7 | 17,2 → 9,6 | 10,4 |
| Saisie ; Canne à pêche | 10,6 → 8,8 | 11,8 → 9,4 | 9,7 |
| Attaque de remontée ; Clavier rasant | 11,2 → 7,2 | 18,7 → 9,3 | 12,1 |
| Attaque de relevé ; Clavier au sol | 11,0 → 6,9 | 18,3 → 9,7 | 11,4 |

**Jusqu'où un coup touche un adversaire de face**, au repos puis pendant qu'il frappe (studs entre les pieds à cet instant), chacun contre son semblable :

| Coup du Novice | Au repos | Direct | Coup d'élan | Montant | Balayage | Ruée |
|---|---|---|---|---|---|---|
| Direct | 6,8 | 10,3 | 9,2 | 7,7 | 8,9 | 7,4 |
| Coup d'élan | 6,7 | 8,4 | 7,9 | 6,3 | 6,7 | 4,4 |
| Balayage | 5,1 | 8,5 | 5,9 | 5,9 | 7,3 | 5,9 |

| Coup du Chud | Au repos | Coup de souris | Clavier | Écran | Fil de souris | Chaise à roulettes |
|---|---|---|---|---|---|---|
| Coup de souris | 6,3 | 7,0 | 7,0 | 4,9 | 6,7 | 9,0 |
| Clavier | 6,4 | 7,5 | 7,4 | 5,4 | 6,8 | 9,5 |
| Fil de souris | 8,0 | 9,3 | 9,6 | 7,9 | 8,9 | 10,9 |

Entre deux coups au sol, le croisement passe toujours avant les corps : l'exposition compte surtout contre un coup déjà raté, un coup aérien ou un objet.

**Cible projetée** : ses boîtes restent en posture à sa place, alors que son corps affiché s'en éloigne de 1,0 stud (projection avant) et de 4,9 (arrière, image 31).
Un tiers qui la frappe derrière le lanceur la manque. À reprendre : issue à part.

**Serveur :** il juge avec le coup qu'il a accepté et sa propre horloge ; un coup refusé ou fini n'y change rien. Deux retards sont couverts :

- la cible a pu se redresser : ses boîtes d'il y a 4, 8 et 12 ticks comptent aussi (`CombatConfig.SEEN_PAST_TICKS`), pour les coups, les explosions et les saisies ;
- la zone suit un membre : toutes ses places à moins de `WINDOW_TOLERANCE_TICKS` de l'heure du serveur comptent (`HitValidation.checkHit`).

Un test rejoue chaque coup des deux personnages, à chaque tick, avec 12 ticks de décalage : ce qui touche chez celui qui vise est accepté (`LimbZones.spec`).

**Serveur, postures :** il juge avec la posture qu'il a acceptée (`Downed.postureOf`), jamais avec une annonce en attente ou refusée, et avec le regard donné par le coup. Le
ventre ou le dos se lit en touchant le sol, ensuite il ne change plus. Un client modifié peut encore annoncer un coup haut sur une cible allongée (tolérance de 8 studs).

**Coût** (`Lune`, huit combattants qui frappent tous et se visent tous) : 0,29 ms par tick, contre 2,3 avant : chaque corps n'est placé qu'une fois. Quatre combattants : 0,10 ms.

**Corps gardés** (`Hurtbox.bodyAt`) : un par geste ou image de dessin, et par tick du coup, partagé d'un combattant à l'autre. Leur nombre est donc
borné par les durées des kits.

**Où chaque coup touche**, écart entre les pieds, cible devant soi (`lune run tools/measure-reach.luau [Novice|Chud]`). Étoile : avec des trous entre ces bornes,
un corps couché n'est plus un bloc.

| Coup (Novice) | Debout, de face | Ventre, de face | Ventre, de dos | Dos, de face | Dos, de dos |
|---|---|---|---|---|---|
| Direct | 1,1 à 6,8 | −0,1 à 8,8 | −0,8 à 7,6 | −1,0 à 7,7 | 0,4 à 8,7 |
| Coup d'élan | −1,2 à 6,7 | 0,4 à 6,6 * | −0,9 à 5,3 * | −0,7 à 4,4 * | 1,3 à 4,9 * |
| Montant | −2,7 à 6,0 | −2,2 à −1,8 | 1,2 à 1,7 | −1,7 à 0,7 * | −1,3 à 2,4 * |
| Balayage | −1,0 à 5,1 | −2,4 à 7,3 | −3,2 à 6,2 | −3,1 à 6,0 | −2,1 à 7,1 |
| Ruée | 1,8 à 13,9 | 0,8 à 16,1 | 0,2 à 15,5 | 0,3 à 14,9 | 1,4 à 15,9 |
| Frappe lourde | 0,2 à 9,5 | −1,0 à 10,2 | −1,9 à 9,1 | −2,4 à 9,1 | −0,9 à 10,2 |
| Coup de bélier | −2,9 à 6,3 | 0,2 à 0,8 | 4,0 à 4,6 | 0,5 à 3,7 * | 1,1 à 3,9 * |
| Grand balayage | −6,4 à 6,9 | −7,3 à 9,0 | −8,0 à 8,3 | −7,9 à 7,9 | −6,9 à 8,9 |
| Toupie | −3,9 à 5,4 | −4,6 à 6,0 | −5,8 à 4,7 | −5,8 à 5,0 | −4,8 à 6,0 |
| Fauchée | −1,7 à 8,4 | −2,4 à 9,0 | −3,8 à 7,6 | −3,8 à 7,9 | −2,4 à 9,0 |
| Ruade | −7,3 à 5,1 | −7,6 à 5,7 | −8,1 à 4,6 | −7,7 à 4,7 | −6,2 à 5,8 |
| Percée | −2,8 à 7,3 | −1,5 à 8,1 | −2,0 à 6,8 | −1,8 à 7,0 | −0,8 à 8,1 |
| Talon plongeant | −2,8 à 7,9 | −3,9 à 8,7 | −4,5 à 7,9 | −4,5 à 7,4 | −3,4 à 8,5 |
| Fusée, contact en vol | −0,3 à 37,7 | **non** | **non** | **non** | **non** |
| Gravity coil | −2,9 à 4,9 | −2,6 à 4,3 * | −3,5 à 3,4 * | −2,2 à 2,3 | −1,5 à 3,0 |
| Bombe, explosion | −4,4 à 7,8 | −5,3 à 9,3 | −6,5 à 8,1 | −6,3 à 8,1 | −5,3 à 9,1 |
| Saisie | 0,1 à 5,3 | 1,9 à 6,9 | −1,7 à 3,3 | −2,0 à 4,2 | 1,0 à 7,1 |
| Projection arrière | −6,8 à 8,6 | −7,8 à 8,7 | −8,9 à 7,6 | −8,8 à 7,3 | −7,7 à 8,5 |
| Attaque de remontée | 0,1 à 8,0 | −0,3 à 8,0 * | −1,4 à 6,5 * | −0,5 à 5,6 | 0,6 à 6,0 |
| Attaque de relevé | −6,7 à 7,4 * | −7,2 à 7,4 * | −8,4 à 6,0 * | −7,5 à 5,1 * | −6,4 à 5,5 * |

| Coup (Chud) | Debout, de face | Ventre, de face | Ventre, de dos | Dos, de face | Dos, de dos |
|---|---|---|---|---|---|
| Coup de souris | −1,2 à 6,9 | −2,4 à 7,4 | −3,5 à 6,4 | −3,5 à 6,3 | −2,4 à 7,3 |
| Clavier | −2,2 à 7,3 | −1,9 à 8,1 | −2,8 à 7,0 | −2,7 à 7,0 | −1,6 à 8,0 |
| Écran | −2,2 à 3,5 | **non** | **non** | **non** | **non** |
| Fil de souris | −0,4 à 7,9 | −1,1 à 10,1 | −2,1 à 9,3 | −2,0 à 8,9 | −0,9 à 9,9 |
| Chaise à roulettes | −0,1 à 17,7 | −0,1 à 18,7 | −1,3 à 18,2 | −0,5 à 17,5 * | 0,6 à 18,5 |
| All in | −0,3 à 8,2 | −1,5 à 8,1 * | −2,8 à 6,8 | −2,7 à 5,9 | −1,6 à 6,4 |
| We're so back | −1,6 à 3,2 | **non** | **non** | **non** | **non** |
| It's over | −6,8 à 8,3 * | −8,0 à 10,5 * | −8,7 à 9,5 | −8,8 à 9,3 | −7,4 à 10,4 |
| Chaise tournante | −3,9 à 5,8 | −4,6 à 6,6 | −5,9 à 5,3 | −5,9 à 5,5 | −4,8 à 6,7 |
| Coup de boule | −2,3 à 7,6 | −1,8 à 8,2 | −3,2 à 6,8 | −2,6 à 6,8 | −1,6 à 8,2 |
| Écran cathodique | −7,3 à 4,1 | −7,6 à 2,0 * | −8,0 à 2,6 * | −7,2 à 1,6 * | −6,1 à 2,0 |
| 29 ans | −1,5 à 8,0 | −1,4 à 6,7 | −2,7 à 5,4 | −2,7 à 5,7 | −1,7 à 6,7 |
| Charbon | −2,3 à 7,6 | −3,3 à 8,1 | −4,1 à 7,5 | −3,9 à 7,1 | −2,9 à 8,1 |
| Truth Nuke, contact en vol | −0,4 à 37,9 | **non** | **non** | **non** | **non** |
| Chuddha | −2,9 à 4,9 | −2,6 à 4,3 * | −3,5 à 3,4 * | −2,2 à 2,3 | −1,5 à 3,0 |
| Pichenette | −1,1 à 6,6 | −2,3 à 7,6 | −3,4 à 6,5 | −3,3 à 6,4 | −2,2 à 7,5 |
| Canne à pêche | 0,1 à 5,3 | 6,0 à 6,1 | −1,5 à −1,4 | **non** | **non** |
| Grand lancer | −6,8 à 8,6 | −7,8 à 8,7 | −8,9 à 7,6 | −8,8 à 7,3 | −7,7 à 8,5 |
| Clavier rasant | −2,1 à 6,7 | −3,4 à 8,9 | −4,2 à 8,4 | −4,1 à 7,7 | −3,1 à 8,8 |
| Clavier au sol | −6,5 à 7,4 * | −5,7 à 2,3 * | −2,1 à 5,9 * | −5,1 à 4,9 * | −3,1 à 5,3 * |

- **Ne touchent pas une cible allongée** : le contact de la fusée. Le Montant, le Coup de bélier et l'Écran ne l'atteignent que par endroits (un genou, un bras levé), comme
  là-bas où leurs zones descendent aussi sous 2,6 studs.
- Un coup qui touche au sol porte environ 2 studs plus loin sur un corps allongé vers l'attaquant.

## Smashes

Issue #28. Les trois smashes (`Moves.SMASHES`) sont des coups ordinaires : préparation, fenêtre active, récupération.

**Un smash part dès l'appui, touche tenue ou non** (décision du 2026-12-30, issue #143, laissée à l'agent par l'utilisateur) :
Super Smash Bros. (Nintendo 64) n'a pas de charge, et avec ses valeurs un smash chargé à fond sortait une cible bien trop tôt
(Frappe lourde : 8 %). La charge, validée le 2026-12-06 quand Ultimate servait de modèle, a été retirée entièrement ; ses
réglages, poses et dessins sont dans l'historique git. Une attaque restée tenue ne relance rien et ne bloque rien.

**Vérifié en jeu** (Studio, 2026-12-31, touches simulées) : les trois smashes du Novice et du Chud, tapés puis tenus, partent au tick 1 et durent
autant ; à deux joueurs, l'autre voit le geste et les accessoires dès l'annonce ; les bots en smashent et touchent. Non vérifié : la manette.

## Attaques qui se croisent

Issue #97. Règle et valeurs relevées dans la décompilation publique de la référence (Nintendo 64), aucun code repris ; sources
et recoupements dans le premier commentaire de l'issue. Valeurs : `CombatConfig.CLASH`. Règles pures : `Shared.Combat.Clash`.

**Quand :** deux coups **au sol** dont les zones se touchent, corps à portée ou non (deux Ruées : bassin contre bassin, une jambe qui glisse devant peut donc être touchée d'abord). Jugé **avant** les corps : une attaque annulée
ne touche plus cet adversaire. Une attaque qui l'a déjà touché ne se croise plus avec lui.

**Qui passe :** chaque attaque est annulée si ses dégâts moins 10 sont sous ceux de l'autre. À moins de 10 points d'écart, les
deux sont donc annulées ; à 10 et plus, la plus forte continue sans pause et peut toucher aussitôt. Les dégâts comptent
sans arrondi, et ceux d'un coup répété sont usés (« Usure des coups ») : au plus usés, un Coup d'élan et la frappe arrière d'un Grand
balayage ne passent plus devant un Direct. Les tableaux ci-dessous valent pour des coups frais.

| Cas | Résultat |
|---|---|
| Un combattant en l'air, coup aérien, gravity coil | Aucun croisement entre attaques : les deux peuvent toucher |
| Saisie, projection, petit coup, riposte d'un contre, bombe, explosions | Hors règle |
| Attaque de remontée (`steady`) | Annulée : pause seule, le coup va à son terme |
| Fusée contre attaque, au sol **ou en l'air** | La fusée disparaît sans exploser. L'attaque est annulée sous 19 dégâts : recul au sol, pause seule en l'air |
| Fusée contre fusée | Les deux disparaissent |

**Recul**, selon les dégâts D de **sa propre** attaque : pause de 5 + D / 3 ticks (partie entière), puis 4 + 1,62 × D ticks
(arrondi au-dessus) sans contrôle, parti à 1,396 stud/s (2 unités par image) par tick de cette durée, à l'opposé de l'adversaire, freiné comme un
coup au sol. Il remplace l'élan. On en tombe du bord, et on y reprend la main ; un coup reçu ou une saisie l'interrompt.

Mesuré par la simulation (`lune run tools/measure-clash.luau [Novice|Chud]`) :

| Coup annulé (Novice ; Chud) | Dégâts | Pause | Recul | Total | Vitesse | Distance |
|---|---|---|---|---|---|---|
| Direct | 2 | 5 | 8 | 13 (0,22 s) | 10,1 studs/s | 0,13 stud |
| ; Coup de souris | 5 | 6 | 13 | 19 (0,32 s) | 16,9 | 0,43 |
| ; Écran | 7 | 7 | 16 | 23 (0,38 s) | 21,4 | 0,74 |
| Montant, Ruée en fin de fenêtre | 10 | 8 | 21 | 29 (0,48 s) | 28,2 | 1,35 |
| Balayage | 11 | 8 | 22 | 30 (0,50 s) | 30,5 | 1,60 |
| Ruée ; Fil de souris, Chaise à roulettes | 12 | 9 | 24 | 33 (0,55 s) | 32,7 | 1,86 |
| Coup d'élan | 13 | 9 | 26 | 35 (0,58 s) | 35,0 | 2,15 |
| Grand balayage, frappe arrière | 14 | 9 | 27 | 36 (0,60 s) | 37,2 | 2,45 |
| Grand balayage ; It's over | 16 | 10 | 30 | 40 (0,67 s) | 41,8 | 3,12 |
| Frappe lourde | 17 | 10 | 32 | 42 (0,70 s) | 44,0 | 3,50 |
| ; Clavier, All in | 18 | 11 | 34 | 45 (0,75 s) | 46,3 | 3,88 |
| Coup de bélier | 19 | 11 | 35 | 46 (0,77 s) | 48,6 | 4,29 |
| ; We're so back | 21 | 12 | 39 | 51 (0,85 s) | 53,1 | 5,17 |
| Attaques de remontée et de relevé, des deux | 6 | 7 | 0 | 7 | - | - |

Presque tout s'annule. Chez le Novice, seul le Direct (2 points) cède devant tout ce qui en fait 12 ou plus : Coup d'élan, début de la Ruée,
smashes ; plus le Balayage (11). Chez le Chud, le Coup de souris (5) cède à partir de 15 points et l'Écran (7) à partir de 17 : Clavier, All in, We're so
back ; It's over ne passe que le premier. Les smashes passent aussi devant l'attaque de remontée (6 points). La grille complète est dans `Clash.spec`.

**Le serveur détecte et juge seul** (`CombatService`) : un client qui l'annoncerait pourrait tout annuler, et les deux écrans
se contrediraient. À chaque `Heartbeat`, il place les zones actives de chaque attaque (son horloge, arrêts sur image déduits, pieds
qu'il voit) et cherche les paires ; sans cela, un croisement hors de portée des corps passerait inaperçu. **Le même contrôle
passe en tête de `onHit` et de `serverHit`**, et les fusées aussi en tête d'une explosion annoncée. Il envoie ensuite `rebound`.

- **Départ arrivé après un coup déjà reçu** (issue #135) : deux Directs lancés au même instant frappent dès leur 2e image, le premier coup arrivait donc
  avant le départ adverse. Le coup reste appliqué tout de suite. Si le départ suit, le serveur refait le contrôle de ce coup comme si le départ
  avait été là (`judgeLateStart`) ; croisées, il **reprend le coup** (dégâts, étourdissement, mise à terre, usure) et envoie les deux reculs.
  - Conditions : sa cible en est encore figée, et elle avait appuyé **avant d'être touchée**, à 1 tick près. Sinon le coup est acquis.
  - La connexion la plus lente des deux est créditée de la moitié de l'écart des pings, 6 ticks au plus (`Clash.lateTick`).
  - La cible voit l'impact, puis son recul, du regard de son attaque. Son client annule l'éjection (`Rebound.undo`),
    même partie depuis 6 ticks au plus (`CLASH.undoFlightTicks`) : la reprise a pu voyager plus lentement. Il revient alors où il a été touché.
- **Coureur vu en retard** (issue #135) : à l'appui d'une Ruée, le serveur voit le corps 5 à 9 studs en arrière. Le client joint sa place à `start` ; le
  serveur en retient l'élan pas encore vu, au plus 18 ticks à la vitesse **qu'il lui a vue avant l'appui** (`HitValidation.runLead`) : immobile, rien. Ce qu'il voit après est
  le déplacement du coup : en tenir compte donnait 11 studs de plus à un client modifié immobile.
- **Un coup porté plausible dit où est son auteur** : au contact de sa cible. Pour chercher le croisement, il y est placé (`Clash.touching`).
- **Tolérances propres** : une attaque est vraiment active, l'autre à 3 ticks près, et 0,5 stud. Rien n'est donc jugé tant
  qu'aucune des deux ne frappe, et deux Directs partis à 4 ticks d'écart se croisent encore, pas à 5. À 3 ticks près, une zone qui suit son membre compte aussi à
  ses places de ces ticks-là (`Clash.zones`) : essayée à une seule, elle manquait 201 croisements exacts du Novice avec une horloge en retard de 1 ou 2 ticks, aucun depuis. Celles de `hit` (12 ticks, 8 studs) feraient croiser
  un Direct pendant 26 ticks. Mesuré à deux joueurs simulés (2026-12-30, 32 paires de Directs, fenêtres à 10 images/s) : l'écart
  entre deux départs vu par le serveur diffère du vrai de 0,6 tick en médiane et 2,3 au plus (une fois 5,4, pendant le chargement), avec ou
  sans réseau irrégulier (20 ms ± 10). À 60 images/s et sur une vraie connexion : non mesuré. La marge de portée n'est pas mesurée non plus.
- **Image serveur longue** : chaque tick écoulé depuis la précédente est cherché (12 au plus), sinon un Direct, actif 2 ticks,
  passerait entre deux images. Les fusées ne sont cherchées qu'à l'image même.
- **Coup porté en avance** : l'annonce du départ peut arriver plus en retard que celle du coup. Le coup porté prouve que sa zone
  est active : l'horloge de l'attaque est décalée d'autant pour juger les croisements (`trustHit`).
- **Interrompue, une attaque ne croise plus** : fin annoncée, coup reçu ou bloqué, saisie (`Attack.over`).
- **Pendant le recul**, départ de coup et bouclier sont refusés tant que le serveur le voit au sol : tombé du bord, il est libre.
- **Fusée** : son vol part d'où le serveur voit le lanceur **quand elle part**, pas à l'appui (14 ticks plus tôt, il a pu sauter).
  L'explosion, elle, garde le trajet d'avant.
- **Fusée retirée par les clients** : celle dont l'âge est le plus proche de l'âge annoncé, de 6 ticks de moins à 30 de plus (le
  lanceur a un aller-retour d'avance). Au-delà de 0,5 s d'aller-retour, elle resterait à l'écran sans rien toucher.
- **Invulnérable** à la réapparition, un combattant peut déjà frapper : ses attaques se croisent aussi, et il recule.
- **Mannequin** : il fournit son attaque et ses objets (`swing`, `flying`) d'après sa simulation, jugés avec la même tolérance.

**Croisements bien jugés**, zones de l'issue #164 (`lune run tools/measure-clash-network.luau 60`, vrai serveur, réseau simulé). « Vraiment croisées » : les
zones se touchent avant que l'un des deux écrans ait vu un contact. Entre parenthèses, le nombre de ces rencontres.

| Rencontre (Novice) | 0 ms | 100 ms | 200 ms |
|---|---|---|---|
| Direct contre Direct | 100 % (1) | 100 % (2) | 100 % (4) |
| Ruée contre Direct | 100 % (32) | 100 % (37) | 100 % (32) |
| Ruée contre Ruée | 100 % (51) | 100 % (55) | 100 % (53) |
| Grand balayage contre Balayage | 100 % (25) | 100 % (33) | 100 % (34) |
| Frappe lourde contre Coup d'élan | 100 % (11) | 100 % (9) | 100 % (16) |

Nettement pas croisées, jugées croisées à tort : 2 sur 271. Avant l'issue #135, ces rencontres n'étaient bien jugées qu'à 50 % (Directs), 61 % (Ruée contre
Direct) et 0 % (deux Ruées) à 0 ms.

**Le Grand balayage ne croise plus le Coup d'élan** : sa zone au ras du sol passe sous le coup de pied haut (aucun croisement sur 493 départs essayés, de 5 à 13
studs et jusqu'à 14 ticks d'écart). Le premier qui frappe touche.

**En jeu** (Studio, deux joueurs, 2026-12-30, rencontres vraiment simultanées), sans puis avec l'issue #135 :

| Rencontre | 0 ms | 100 ms | 200 ms |
|---|---|---|---|
| Direct contre Direct | 1 sur 6 → 2 sur 3 | 0 sur 3 → 3 sur 3 | 0 sur 5 → 3 sur 3 |
| Ruée contre Direct | 0 sur 5 → 5 sur 6 | 1 sur 5 → 7 sur 7 | 3 sur 5 → 7 sur 7 |
| Ruée contre Ruée | 5 sur 5, 10 ticks trop tard → 7 sur 7 | 2 sur 5 → 6 sur 7 | 4 sur 5 → 7 sur 7 |

Deux des trois manqués viennent d'un poste saturé : annonce arrivée 2 ticks après l'appui, positions reçues par bonds de 5 à 8 ticks. Le troisième, une
Ruée contre un Direct à 0 ms, n'est pas expliqué.

**Rendu :** éclat blanc (`docs/effects.md`) ; geste `Rebound` du Novice et dessin `GrabRelease` du Chud, étirés sur le recul.

## Dégâts et éjection

Chaque combattant a un pourcentage, à 0 au départ et à chaque vie. Un coup y ajoute ses dégâts, puis éjecte.

**Règle de Super Smash Bros. (Nintendo 64), choisie par l'utilisateur le 2026-12-30 (issue #112)** après comparaison en jeu avec la
formule propre à ce jeu : « On fait comme Smash, le but c'est vraiment de reproduire le moteur. » Relevée dans la décompilation publique
(`VetriTheRetri/ssb-decomp-re`, version américaine : `ftParamGetCommonKnockback`, `ftParamGetHitStun`, `ftMainProcPhysicsMap`,
`ftCommonDamageInitDamageVars`), aucun code repris. Valeurs dans `Shared.EjectionConfig`, règles pures dans `Shared.Combat.Ejection`,
paramètres des coups dans le champ `push` des kits, en unités de la référence.

**Une seule conversion**, `Shared.ReferenceScale` (447 unités pour 5,2 studs, `docs/movement.md`, « Échelle de la référence ») : toutes
les vitesses en sortent, un test le vérifie.

| Point | Règle |
|---|---|
| Force F (unités par image ; 1 = 0,698 stud/s) | ((p × 0,1 + p × dégâts × 0,05) × poids × 1,4 + 18) × croissance / 100 + base, 2 500 au plus. `p` : pourcentage après le coup |
| Force fixe `fixed` (w) | ((1 + 0,5 × w) × poids × 1,4 + 18) × croissance / 100 + base |
| Poids | 100 / poids, sur la part en pourcentage seulement |
| Angle automatique (361) | Cible en l'air : 43°. Au sol : 0° sous 32 de force (elle glisse), 42,5° au-dessus (transition de 0,1) |
| Étourdissement | F / 1,875 ticks, partie entière, 1 au moins |
| Vol | L'élan d'avant est effacé. La poussée (`body.pushX`, `pushY`) perd 1,7 unité par image le long de sa direction (71,2 studs/s²) ; la chute du personnage, gravité et vitesse maximale normales, s'y ajoute |
| Direction tenue, étourdi | Aucun effet. Ensuite, déplacement normal ; la poussée qui reste (9 % de F au plus) s'use à part |
| Poussée au sol | Perd 1,5 unité par image (62,8 studs/s²) : adhérence 1,5 × frottement du sol 4 × 0,25. Plafonnée à 250 en touchant le sol |
| Coup vers le bas, cible au sol | Mise à terre (F ≥ 60) : renvoyée vers le haut avec 80 % de la vitesse verticale. Sinon elle glisse au sol |
| Sol touché étourdi, F < 60 | Pas de rebond : elle se pose et finit son étourdissement en glissant |
| Côté | Celui des **pieds** de la cible par rapport à ceux de l'attaquant, pour tous les coups (`damage_lr`, `ftmain.c`) : ni le regard, ni l'endroit touché ne comptent. Une cible dépassée, ou couchée les pieds derrière lui et la tête devant, part donc derrière lui (issue #109 ; avant, seuls les coups qui frappent tout autour le faisaient). Une projection suit son lanceur, un objet percuté en vol le sens de son vol. La cible se tourne à l'opposé (« Regard d'un combattant frappé ») |
| Projections | Même formule, avec les dégâts pleins ; cible en l'air (`ftcommonthrown2.c`) |

**Ce que devient la poussée** : un mur en annule la part horizontale, un plafond la part verticale (rebond : #106) ; une plateforme
traversable ne l'arrête qu'en descente ; le sol en garde la part horizontale. Saut en l'air, attaque et esquive la gardent (elles s'y
ajoutent), un spécial qui décolle du sol aussi. Rebord attrapé, prise et nouveau coup l'effacent.

**Au sol, rien d'autre ne l'efface**, comme dans la référence : changer d'état n'y touche pas (`ftMainSetStatus`), seule
`ftPhysicsStopVelAll` la remet à zéro (rebord, prise subie, réapparition). Elle est plafonnée à 250 (174 studs/s) au rattrapage et à
l'écrasement (`ftParamVelDamageTransferGround`), puis s'use en s'ajoutant à ce que fait le combattant :

- **Rattrapage, écrasement, relevé, roulades** : la distance prévue, plus ou moins v² / 126 studs (v : poussée en studs/s au contact).
- **Coup bloqué, bouclier cassé, attaques qui se croisent** : ils ne remplacent que l'élan (`vel_ground`, `vel_air`), pas la poussée.
- **Bord** : une roulade y est retenue (`mpCommonCheckSetFighterEdge`) sans que la poussée soit perdue. S'il en reste à la fin de la
  roulade, il glisse et tombe.

Distance réelle d'un rattrapage en roulant (simulation, sol sans fin), dans le sens de la poussée, puis à contresens :

| Coup reçu | Poussée au contact | Dans le sens | À contresens | Sur place, ou écrasé |
|---|---|---|---|---|
| Coup d'élan à 20 %, au sol | 11,2 studs/s | 16,7 | 14,5 | 1,1 |
| Coup d'élan à 50 %, au sol | 6,5 | 16,0 | 15,2 | 0,4 |
| Frappe lourde à 0 %, au sol | 11,0 | 16,7 | 14,5 | 1,1 |

**Qui décide quoi** : le serveur calcule la force avec **son** pourcentage et envoie force, angle et côté (`launch`). La **direction** est
décidée par la simulation de la cible, à l'impact (`Ejection.aim` dans `applyHit`) : elle seule sait si elle est au sol. Le serveur, qui la
voit en retard, ne s'en sert que pour l'éclat.

**Rythme des échanges à revoir :** les paramètres des coups et la formule sont ceux de la référence, ne pas les retoucher un à un. Notre
stage a ses dimensions (issue #10) : les pourcentages de sortie sont donc les siens.

### Paramètres des coups

Relevés dans les scripts `*MainMotion.c` du personnage dont vient chaque coup (« Chacun son modèle » ; sinon le personnage moyen). Dégâts, durées et zones : ceux de la référence, sauf pour les spéciaux (issue #128).

| Coup | Angle | Croissance | Base |
|---|---|---|---|
| Direct | 361 | 50 | 8 |
| Coup d'élan | 361 | 100 | 6 |
| Fauchée et Ruade (partie faible) | 361 | 100 | 10 (0) |
| Montant | 86 | 150 | 0 |
| Balayage | 30 | 80 | 25 |
| Ruée (fin de fenêtre) | 361 | 100 | 16 (10) |
| Frappe lourde | 361 | 100 | 30 |
| Coup de bélier | 85 | 120 | 26 |
| Grand balayage | 60 | 100 | 25 |
| Coup de souris | 361 | 50 | 8 |
| Clavier | 361 | 100 | 0 |
| Écran | 100 | 40 | 80 |
| Fil de souris | 80 | 85 | 30 |
| Chaise à roulettes | 361 | 70 | 40 |
| All in | 361 | 100 | 15 |
| We're so back | 90 | 100 | 40 |
| It's over | 40 | 100 | 35 |
| Toupie (partie faible) | 361 | 100 | 15 (0) |
| Percée (partie faible) | 80 (70) | 120 | 0 |
| Talon plongeant, chaque coup | −70 | 100 | 0, force fixe 30 |
| Projection avant / arrière | 45 | 70 | 80 / 70 |
| Projection arrière, corps de la cible sur un tiers | 361 | 80 | 30 |
| Attaque de remontée / de relevé | 361 | 100 | 0, force fixe 100 / 90 |

Sans équivalent, choisis pour garder leur rôle à la même échelle (angle d'avant l'issue #112) :

| Coup | Angle | Croissance | Base | Pourquoi |
|---|---|---|---|---|
| Fusée, Truth Nuke | 50 | 125 | 10 | Était aussi forte que la Fauchée d'alors avec 9 points au lieu de 12 : la croissance compense |
| Bombe | 60 | 110 | 10 | Était aussi forte que le Coup d'élan avec un point de moins |
| Gravity coil, Chuddha | 80 | 100 | 20 | Même vitesse qu'avant à 0 % (32 studs/s), soulève sans sortir (284 %) |
| Pichenette (contre) | 32 | 100 | 20 | Entre le Coup d'élan et la Frappe lourde, comme avant ; dégâts rendus × 1,3 inchangés |


### Mesures de l'éjection

`lune run tools/measure-ejection.luau [Novice|Chud] [force|sorties|vols|suites]`, cible inerte au centre du sol, pourcentages avant le
coup ; coups aériens et prises : mêmes valeurs pour le Chud. Vitesse de départ (studs/s) et étourdissement (ticks), puis pourcentages qui mettent à terre et qui
sortent des limites (un test les tient) :

| Coup | 0 % | 50 % | 100 % | 150 % | Met à terre | Sort |
|---|---|---|---|---|---|---|
| Direct | 12,1 ; 9 | 16,9 ; 12 | 21,8 ; 16 | 26,7 ; 20 | jamais | jamais |
| Coup d'élan | 26,3 ; 20 | 62,9 ; 48 | 99,6 ; 76 | 136,2 ; 104 | 22 % | 65 % |
| Montant | 27,6 ; 21 | 71,6 ; 54 | 115,6 ; 88 | 159,6 ; 121 | 17 % | 135 % |
| Balayage | 33,1 ; 25 | 58,5 ; 44 | 83,9 ; 64 | 109,3 ; 83 | 18 % | 69 % |
| Ruée | 31,9 ; 24 | 66,1 ; 50 | 100,3 ; 76 | 134,5 ; 102 | 15 % | 61 % |
| Ruée, zone 2 | 25,4 ; 19 | 54,7 ; 41 | 84,0 ; 64 | 113,4 ; 86 | 29 % | 82 % |
| Frappe lourde | 49,3 ; 37 | 95,7 ; 73 | 142,1 ; 108 | 188,5 ; 144 | 0 % | 27 % |
| Coup de bélier | 56,6 ; 43 | 118,2 ; 90 | 179,7 ; 137 | 241,3 ; 184 | 0 % | 73 % |
| Grand balayage | 44,1 ; 33 | 88,1 ; 67 | 132,0 ; 100 | 176,0 ; 134 | 0 % | 52 % |
| Grand balayage, derrière | 41,0 ; 31 | 80,0 ; 61 | 119,1 ; 91 | 158,2 ; 120 | 2 % | 62 % |
| Coup de souris | 12,7 ; 9 | 21,3 ; 16 | 29,8 ; 22 | 38,4 ; 29 | 171 % | jamais |
| Clavier | 30,2 ; 23 | 79,0 ; 60 | 127,9 ; 97 | 176,7 ; 135 | 12 % | 45 % |
| Écran | 62,1 ; 47 | 70,9 ; 54 | 79,7 ; 60 | 88,5 ; 67 | 0 % | jamais |
| Fil de souris | 38,6 ; 29 | 67,7 ; 51 | 96,7 ; 73 | 125,8 ; 96 | 6 % | 187 % |
| Chaise à roulettes | 42,5 ; 32 | 66,4 ; 50 | 90,3 ; 69 | 114,3 ; 87 | 0 % | 65 % |
| All in | 40,6 ; 31 | 89,5 ; 68 | 138,3 ; 105 | 187,2 ; 143 | 2 % | 34 % |
| We're so back | 64,1 ; 48 | 120,3 ; 91 | 176,5 ; 134 | 232,6 ; 177 | 0 % | 73 % |
| It's over | 51,1 ; 39 | 95,0 ; 72 | 139,0 ; 106 | 183,0 ; 139 | 0 % | 24 % |
| Toupie | 34,0 ; 25 | 73,1 ; 55 | 112,2 ; 85 | 151,2 ; 115 | 11 % | 51 % |
| Toupie, faible | 19,6 ; 14 | 51,3 ; 39 | 83,1 ; 63 | 114,8 ; 87 | 36 % | 85 % |
| Fauchée, Ruade | 33,6 ; 25 | 77,6 ; 59 | 121,6 ; 92 | 165,5 ; 126 | 10 % | 46 % |
| Fauchée, Ruade, faibles | 18,4 ; 14 | 47,7 ; 36 | 77,1 ; 58 | 106,4 ; 81 | 40 % | 94 % |
| Percée | 24,9 ; 19 | 66,0 ; 50 | 107,0 ; 81 | 148,1 ; 113 | 21 % | 149 % |
| Percée, faible | 20,9 ; 15 | 53,1 ; 40 | 85,4 ; 65 | 117,6 ; 89 | 33 % | 135 % |
| Talon plongeant, un coup (28,2 en l'air) | 9,6 ; 21 | 9,6 ; 21 | 9,6 ; 21 | 9,6 ; 21 | jamais | jamais |
| Fusée | 28,7 ; 21 | 62,3 ; 47 | 95,9 ; 73 | 129,5 ; 98 | 20 % | 75 % |
| Gravity coil | 28,9 ; 22 | 48,4 ; 36 | 68,0 ; 51 | 87,5 ; 66 | 34 % | jamais |
| Bombe | 29,8 ; 22 | 67,5 ; 51 | 105,1 ; 80 | 142,7 ; 109 | 17 % | 79 % |
| Projection avant | 70,4 ; 53 | 94,3 ; 72 | 118,3 ; 90 | 142,2 ; 108 | 0 % | 10 % |
| Projection arrière | 67,5 ; 51 | 98,3 ; 75 | 129,1 ; 98 | 159,8 ; 122 | 0 % | 13 % |
| Projection arrière, zone 1 (corps de la cible sur un tiers) | 35,7 ; 27 | 59,1 ; 45 | 82,6 ; 63 | 106,0 ; 81 | 14 % | 81 % |
| Attaque de remontée | 62,4 ; 47 | 62,4 ; 47 | 62,4 ; 47 | 62,4 ; 47 | 0 % | jamais |
| Attaque de relevé | 57,5 ; 43 | 57,5 ; 43 | 57,5 ; 43 | 57,5 ; 43 | 0 % | jamais |

Trajectoires (studs), Coup d'élan d'avant l'issue #144 :

| Coup | Hauteur | Distance au premier sol | Temps avant le sol |
|---|---|---|---|
| Coup d'élan à 0 % | 1,1 | 3,6 | 0,25 s |
| Coup d'élan à 50 % | 6,3 | 21,6 | 0,80 s |
| Coup d'élan à 100 % | 19,5 | aucun sol, 53,6 de côté | sorti par le bas à 3,10 s |
| Montant à 50 % | 15,8 | 2,5 | 1,30 s |

La plateforme haute est au-dessus du centre : une cible envoyée vers le haut la traverse, et peut s'y poser en retombant.

Ce qui s'enchaîne : ticks où l'attaquant est libre alors que la cible est encore étourdie, le coup ayant touché au premier tick de sa
fenêtre (négatif : c'est la cible qui agit d'abord), puis écart des deux en studs à ce moment-là :

| Coup | 0 % | 30 % | 60 % |
|---|---|---|---|
| Direct | -6 ; 1,1 | -4 ; 1,7 | -2 ; 2,4 |
| Balayage | +3 ; 6,2 | +14 ; 11,0 | +26 ; 16,0 |
| Montant | -15 ; 0,3 | +5 ; 5,4 | +25 ; 21,1 |
| Coup de souris | -8 ; 1,2 | -4 ; 2,4 | 0 ; 2,5 |
| Fil de souris | +2 ; 1,8 | +15 ; 8,7 | +29 ; 16,4 |
| Écran | +18 ; 11,3 | +22 ; 13,8 | +26 ; 16,4 |
| Toupie, posée, bouclier | +25 ; 0,0 | +43 ; 0,0 | +61 ; 0,0 |
| Toupie, posée | +11 ; 4,4 | +29 ; 9,6 | +47 ; 15,0 |

La Toupie valait +7, +19 et +31 avant l'issue #128 (posée). Les coups au sol, à 0, 30 et 60 % : Direct −2, +1, +3 ; Balayage −3, +10, +23 (puis −19, −3, +13 jusqu'à l'issue #144) ; Montant +2, +22, +42. Réussis à bas pourcentage, ces coups laissent
désormais la main à la cible : c'est la règle de la référence, où le Direct vaut par sa suite (issue #98).

**Recoupé avec les règles réécrites en unités** (`sim_ref.mjs`, hors du dépôt, échelle 447), sur le même stage : Coup d'élan 61 %, Montant
135 %, Coup de bélier 79 %, Grand balayage 38 %, projections 19 et 28 % (dégâts d'avant le lot 2 de l'issue #128), identiques. Frappe lourde : 26 % là-bas, 27 % ici. La
simulation de contrôle suit un point, notre corps a une largeur : il tient encore un demi-stud au bord du sol.

**Vérifié en jeu à l'échelle exacte** (Studio, 2026-12-30), relevés identiques à la simulation, usure comprise : Coup d'élan à 0 %
(29,1 studs/s, 4,1 studs, 22 ticks), usé à 50 % (15,0 studs) et à 100 % (sorti par le bas en 2,7 s) ; Frappe lourde à 0 % (12,4 studs),
usée à 50 % (sortie) ; Coup de bélier à 0, 50 et 100 % (8,4, 31,2 et 87,2 studs de haut).

**Vérifié en jeu avant l'échelle exacte** (même jour, vitesses 12 % plus grandes, ancien stage) : Coup d'élan (4,6 studs à 0 %, 24,5 à 50 %, sorti en 3,5 s à 100 %),
Montant (hauteur 2,2, 17,7 et 60,6 studs), projection avant (25,3 studs à 0 %, sortie à 50 et 100 %), Gravity coil, bombe (sortie à
100 %), Frappe lourde et Coup de bélier. Le joueur frappé par le mannequin et par son contre reçoit l'étourdissement attendu (22, 50 et
78 ticks aux trois pourcentages ; 67 ticks pour un contre à 50 %), sans refus du serveur. Coup d'élan à 0 % sur une cible à 1,5 stud du
sol : elle monte à 2,9 studs ; décalée vers le bas (touche `B`, `down`), elle se pose pendant la pause et glisse jusqu'à 5,8 studs.

### Regard d'un combattant frappé

Issue #130. Un combattant touché se tourne vers ce qui l'a frappé, en un tick, à l'impact : il part donc toujours dos à son éjection. Règle de
Super Smash Bros. (Nintendo 64), relevée dans la décompilation publique (`ftCommonDamageInitDamageVars` : `this_fp->lr = damage_lr`), aucun
code repris. Règles pures : `Shared.Combat.StruckLook`.

| Cas | Référence | Ici |
|---|---|---|
| Coup ordinaire, au sol ou en l'air, faible ou fort | vers l'attaquant, d'après les **pieds** (`ftMainProcessHitCollisionStatsMain`) | pareil |
| Coup reçu étourdi | pareil, à chaque coup | pareil |
| Objet qui percute en vol (5 unités par image de côté ou plus) | face à son vol, et poussé dans le sens du vol, même les pieds derrière lui | pareil : fusée, Truth Nuke (`Explosion.sideOf`, 3,5 studs/s) |
| Objet lent ou posé, combattant pris à côté d'une explosion | vers le centre, d'après les pieds | pareil : bombe, voisins d'une fusée |
| Projection | face au lanceur : à l'opposé de son départ (`ftCommonThrowProcUpdate`), donc retourné par une projection arrière | pareil |
| Saisi ; libéré sans projection | tourné vers son teneur ; garde son regard et part à reculons | pareil (déjà le cas) |
| Coup bloqué, bouclier cassé | regard gardé, seule la poussée suit le côté (`shield_lr`) | pareil |
| Attaques qui se croisent | regard gardé, seul le recul suit le côté (`hit_lr`) | pareil |
| Petit coup du maintien, tant qu'il ne fait pas lâcher | regard gardé | pareil |
| Décor qui blesse ; rebond sur un mur | regard gardé ; tourné selon le rebond (`ftCommonWallDamageSetStatus`) | sans objet ; #106 |

**Ce qui en découle :**

- **Un seul sens de culbute**, en arrière. Ventre ou dos ne dépend plus que du moment où il touche le sol, pas du regard d'avant.
- **À terre**, il regarde l'attaquant : boîte touchée, roulade « avant » vers lui, « arrière » à l'opposé, relevé et attaque de relevé.
- **Geste de coup reçu : toujours celui de face.** La référence n'en a pas d'autre. Les gestes « de dos » du Novice, devenus inatteignables, sont
  retirés (git les garde, avant la PR #137). Les dessins du Chud n'avaient pas de sens : rien à changer.
- **Un demi-tour ou un départ en cours s'arrête** (`Movement.face`) : son regard affiché s'inverserait encore pendant la pause.

**Sans pivot, sur tous les écrans.** Le corps se retourne en une image, jamais en tournant :

- **Chez lui**, le pivot affiché d'un demi-tour (`TURN_TIME`) est sauté tant qu'il est figé ou étourdi (`Fighter.isStruck`).
- **Chez les autres**, le réseau livre ce demi-tour après un aller-retour et le moteur l'étale. Le serveur annonce donc le regard avec
  l'étourdissement (`CombatStun` = `numéro:ticks:regard`), et `Client.StruckFacing` tourne le corps en tête d'image. Il tient ce regard jusqu'à la
  fin de l'étourdissement, ou à l'annonce suivante, puis tant que le réseau n'a pas livré ce regard sur un corps qui part
  en arrière (`TURN_LATE_TICKS`, 30 ticks de plus au plus : à 390 ms de ping, ce demi-tour arrive jusqu'à 0,6 s après l'annonce). Le regard seul ne
  prouve rien : à grande latence, celui d'avant le coup peut déjà être le bon, puis changer.
- **Projection arrière** : le geste de la cible tenue se lit en miroir au moment où elle se retourne, sinon son corps sautait de 1,3 stud.

**Serveur :** il ne lit pas ce regard sur le corps que le client oriente. Couché, la boîte suit celui du coup qu'il a appliqué
(`Downed.Record.facing`) : tourner son modèle ne la déplace pas.

**Vérifié en jeu** (Studio, 2026-12-30). À deux joueurs, Novice et Chud frappés tour à tour, 15 cas (face et dos, au sol et en l'air, faible et fort,
projections, bouclier, croisement, décalage vers le bas), sans latence puis à 125 ms de ping : regard, ventre ou dos et boîte identiques chez
l'attaquant, la cible et le serveur, relevé et roulades du bon côté. Cible **en mouvement** avant le coup, images montrées à l'autre joueur pendant
l'étourdissement :

| Ping | Sans `StruckFacing` : à l'envers (dont en train de pivoter) | Avec |
|---|---|---|
| 125 ms | 5 à 7 images (1 ou 2) sur 7 à 11 | 0 |
| 390 ms | 8 à 10 images (0 ou 1) sur 8 à 10 | 0 |

Mannequin frappé et joueur frappé par le mannequin, seul au clavier : pareil. Coup d'élan, cible au sol décalée vers le bas : 0,0 stud de haut au lieu de
1,1 ; Frappe lourde : elle part (3,0 studs).

Après la revue de la PR #137, à 390 ms de ping et avec les portées de l'issue #128 : fusée à bout portant (pieds de la cible derrière son centre), Ruée de
loin et partie assez près pour traverser la cible, bombe (cible et poseur, chacun de son côté), des deux côtés sauf la bombe. Cible qui se retourne
juste avant un Direct, étourdie 14 ticks : 8 coups, aucune image de travers ni à l'envers, demi-tour livré jusqu'à 0,6 s après l'annonce. **Non
vérifié en jeu :** la manette, plus de 15 images par seconde à deux fenêtres.

### Décalage et éjection

La pause (« Pause à l'impact ») précède l'éjection. Un décalage n'en change ni la force, ni l'étourdissement ; la direction est fixée à
l'impact. La référence replace la cible à chaque image, pause comprise (`mpCommonUpdateFighterKinetics`) :

- **Cible au sol, trop peu poussée pour décoller** (F < 32) : elle y reste, la décaler vers le haut ne fait rien ; de côté, elle se décale.
  Hors du bord, elle tombe avec sa poussée, encore étourdie.
- **Décalage vers le bas contre le sol ou une plateforme, coup qui ne met pas à terre (F < 60)** : elle s'y pose, ou y reste, frappée en l'air
  comme au sol (issue #118). Elle ne garde que la part horizontale de sa poussée et glisse, étourdie aussi longtemps. La décaler ensuite
  vers le haut ne la relève pas. En diagonale aussi. C'est `mpCommonUpdateFighterKinetics`, appelé à chaque image ; le contact compte dès
  que les pieds partent exactement de la ligne du sol (`mpCollisionCheckFCSurfaceFlat`).
- **Même décalage, coup qui met à terre (F ≥ 60)** : le sol l'arrête, mais **l'éjection part**. Pendant la pause, la référence pose le corps sur le
  sol sans compter le contact (`mpCommonProcFighterDamage`, branche `hitlag_tics > 0`) ; ni écrasement, ni rattrapage avant la fin. L'issue #118
  supposait l'inverse. Un coup vers le bas reçu en l'air, lui, écrase au premier tick qui suit.
- **Le nom de l'état ne change pas pendant la pause** : l'âge d'un coup sec se compte depuis l'impact dans cet état.

### Écarts avec la référence

- Arrêté au bord pendant la récupération d'une attaque aérienne, il perd le reste de sa poussée : la référence la garde, et il peut
  encore en glisser. Celui qui saisit une cible la perd aussi : la prise est tenue à une place fixe.
- Pourcentages à décimales (petit coup du maintien, dégâts réduits à terre) : la référence n'a que des entiers.
- Un second coup reçu pendant l'arrêt sur image remplace toujours le premier ; la référence l'ignore s'il n'est pas plus fort de 30.
- Le rebond sur un mur ou un plafond pendant une culbute manque (#106).
- Le corps qui culbute garde notre rotation ; la variante tirée au sort au-dessus de 100 % n'est pas reprise.

### Ancienne formule, écartée

Jusqu'au 2026-12-30, la vitesse valait (base + 0,75 × dégâts + croissance × pourcentage × (1 + 0,008 × dégâts) / 100) × 0,8, réglée à la
main ; l'étourdissement 8 + 0,42 × vitesse ; le vol avait une gravité allégée, un frottement horizontal, une légère influence de la
direction tenue et un rebond au sol. Elle sortait bien plus tard (Coup d'élan 117 %, Montant 202 %, Frappe lourde 81 %). Écartée parce qu'elle s'éloignait du moteur à reproduire. L'issue #52 (tomber à la vitesse ordinaire pendant
l'étourdissement) est réglée par la nouvelle règle : la chute y est normale, la poussée à part.

## Usure des coups

Issue #104. Un coup répété perd de la force tant qu'il est dans la file des derniers coups portés. Règle et valeurs de Super Smash
Bros. (Nintendo 64), relevées dans la décompilation publique (`VetriTheRetri/ssb-decomp-re`, `ftparam.c`, `ftcommonthrown2.c`,
`wpmanager.c`), aucun code repris. Valeurs : `CombatConfig.STALING`. Règles pures : `Shared.Combat.Staleness`. Le joueur n'en voit
rien, comme dans la référence ; la sonde `CombatProbe` écrit le facteur de chaque coup.

- **File** : une par combattant, ses 5 derniers coups qui ont fait des dégâts à un adversaire.
- **Facteur** : le même coup retrouvé au 1er rang (le plus récent) donne × 0,75, puis × 0,82, × 0,89, × 0,96. Le premier rang trouvé
  compte seul, sans cumul ; au-delà, le coup est frais. Répéter dix fois ne fait donc pas pire que répéter deux fois.
- **Dégâts usés** : dégâts × facteur, arrondis au-dessus, jamais plus que les dégâts pleins. Un coup frais n'est
  pas arrondi : il garde exactement les valeurs du kit.
- **Une exécution, une entrée**, quel que soit le nombre de cibles ou d'impacts, et le même facteur pour tous : un coup multiple ne
  s'use pas lui-même.
- **Lu quand la première zone apparaît** (`freezeUse`), ou quand l'objet part, puis figé. Deux fusées en vol sont donc fraîches
  toutes les deux si la seconde est partie avant que la première touche.

| Cas | Règle |
|---|---|
| Identité d'un coup | Son emplacement du kit : zone forte ou faible, sur le dos ou sur le ventre, même coup |
| Entre dans la file | Des dégâts infligés à un autre. Pas un coup dans le vide, bloqué, contré, croisé, ou sur une cible intangible |
| Ce que l'usure change | Dégâts, éjection, étourdissement, usure et recul du bouclier, attaques qui se croisent, dégâts rendus par un contre, pause à l'impact |
| Projection | Dégâts usés, **éjection d'une projection fraîche** |
| Petit coup du maintien | Hors règle : ni usé, ni dans la file |
| Fusée, bombe | L'explosion compte pour le spécial qui l'a lancée. La bombe blesse son poseur au facteur en cours, sans entrer dans la file |
| Contre | Rend les dégâts **usés** du coup reçu. La riposte a sa propre identité (`Staleness.riposteSlot`) et s'use comme un coup |
| Cible écrasée ou allongée | Usure et arrondi, puis moitié (13 → 11 → 5,5) |
| Remise à zéro | Nouvelle partie, changement de personnage. Une vie perdue garde la file |

**Écarts avec la référence**, voulus :

- Elle arrondit aussi au-dessus la moitié d'une cible au sol (11 → 6) ; ici 5,5, le choix de l'issue #103. L'ordre est le même
  (`ftParamGetCapturedDamage` reçoit des dégâts déjà usés).
- Chaque zone y lit la file à sa propre apparition ; ici une fois par exécution. La différence demande qu'un objet touche entre
  deux zones du même coup.
- Contre et changement de personnage n'y existent pas : règles à nous.

**Serveur seul.** `Attack.use` et `ThrownObject.use` portent l'exécution (`Staleness.Use`) : numéro donné par le serveur à chaque
départ accepté. Relancer `start` ne rafraîchit rien : un nouveau numéro use le coup, il ne le protège pas. L'usure s'applique à un
seul endroit pour les coups, explosions et ripostes (`applyStrike`), et dans `resolveThrow` pour les projections ; `Clash.zones` et
`clashObjects` la lisent pour comparer.

Dégâts (`lune run tools/measure-staling.luau [Novice|Chud]`, moins de 10 s). Coups aériens, spéciaux, prises, attaques de remontée et de relevé : mêmes valeurs
pour les deux.

| Coup | × 1 | × 0,96 | × 0,89 | × 0,82 | × 0,75 |
|---|---|---|---|---|---|
| Direct | 2 | 2 | 2 | 2 | 2 |
| Attaques de remontée et de relevé, Gravity coil | 6 | 6 | 6 | 5 | 5 |
| Talon plongeant, chaque coup | 3 | 3 | 3 | 3 | 3 |
| Percée (faible), Fusée | 9 | 9 | 9 | 8 | 7 |
| Montant, Ruée (fin), Fauchée et Ruade (faibles), corps lancé par la projection arrière | 10 | 10 | 9 | 9 | 8 |
| Balayage, Toupie (faible) | 11 | 11 | 10 | 10 | 9 |
| Ruée, Percée, Bombe, Projection avant | 12 | 12 | 11 | 10 | 9 |
| Coup d'élan | 13 | 13 | 12 | 11 | 10 |
| Toupie ; Grand balayage, frappe arrière | 14 | 14 | 13 | 12 | 11 |
| Grand balayage, Fauchée, Ruade, Projection arrière | 16 | 16 | 15 | 14 | 12 |
| Frappe lourde | 17 | 17 | 16 | 14 | 13 |
| Coup de bélier | 19 | 19 | 17 | 16 | 15 |

| Coup du Chud | × 1 | × 0,96 | × 0,89 | × 0,82 | × 0,75 |
|---|---|---|---|---|---|
| Coup de souris | 5 | 5 | 5 | 5 | 4 |
| Écran | 7 | 7 | 7 | 6 | 6 |
| Fil de souris, Chaise à roulettes | 12 | 12 | 11 | 10 | 9 |
| It's over | 16 | 16 | 15 | 14 | 12 |
| Clavier ; All in | 18 | 18 | 17 | 15 | 14 |
| We're so back | 21 | 21 | 19 | 18 | 16 |

- **Le Direct et le Talon plongeant ne s'usent jamais** : l'arrondi rend leurs 2 et 3 points. **Le 4e rang ne change rien** à un coup entier de moins de 25 points.
  Les deux viennent de l'arrondi de la référence.

Sortie des limites (cible inerte au centre), frais puis au plus usé :

| Coup du Novice | Frais | × 0,75 | Coup du Chud | Frais | × 0,75 |
|---|---|---|---|---|---|
| Coup d'élan | 65 % | 87 % | Clavier | 45 % | 64 % |
| Frappe lourde | 27 % | 42 % | All in | 34 % | 51 % |
| Grand balayage | 52 % | 75 % | It's over | 24 % | 40 % |
| Coup de bélier | 73 % | 99 % | We're so back | 73 % | 104 % |
| Ruade | 46 % | 67 % | Écran cathodique | 46 % | 67 % |

L'usure pèse plus qu'avec l'ancienne formule (15 à 31 points au lieu de 11 à 14) : les dégâts comptent davantage dans la force.

Nombre de coups, cible partie de 0 %, sans → avec l'usure :

| Coups, en boucle | Pour atteindre 100 % | Pour la sortir |
|---|---|---|
| Direct | 50 → 50 | jamais |
| Coup d'élan | 8 → 10 | 6 → 10 |
| Montant | 10 → 13 | 15 → 22 |
| Frappe lourde | 6 → 8 | 3 → 4 |
| Fauchée | 7 → 8 | 4 → 7 |
| Ruade | 7 → 8 | 4 → 7 |
| Coup d'élan, Montant | 9 → 10 | 7 → 9 |
| Coup d'élan, Fauchée | 7 → 8 | 6 → 6 |
| Cinq coups différents | 8 → 8 | 5 → 5 |
| Coup de souris (Chud) | 20 → 25 | 73 → 105 |
| Clavier (Chud) | 6 → 7 | 4 → 6 |
| Écran (Chud) | 15 → 17 | 71 → 92 |
| All in (Chud) | 6 → 7 | 3 → 5 |

**Vérifié en jeu** (Studio, 2026-12-30, clavier simulé, sonde) : cinq Coups d'élan (13, puis 10 quatre fois) ; alternance avec le
Balayage (11 et 9) ; bouclier (réserve −12 frais, −9,6 usé, et un coup bloqué n'use rien) ; trois fusées, deux en vol à la fois (9, 9, 7) ;
deux projections (9 puis 7, même étourdissement) ; mannequin qui contre (8 usés, 10,4 rendus) ; coups et fusées du mannequin ;
file gardée après une vie perdue, vidée au changement de personnage et à la partie suivante. **Non vérifié en jeu :** riposte
répétée d'un joueur, bombe, deux joueurs réels (couverts par `StalenessServer.spec`).

## Pause à l'impact

Issue #105. À l'impact, l'attaquant et la cible se figent ensemble, d'autant plus longtemps que le coup fait mal, et la cible peut se
décaler. Règle de Super Smash Bros. (Nintendo 64, version américaine), relevée dans la décompilation publique
(`VetriTheRetri/ssb-decomp-re` : `ftParamGetHitLag`, `ftMainProcParams`, `ftCommonDamageCommonProcLagUpdate`), aucun code repris.
Valeurs : `CombatConfig.PAUSE`.

**Retenu le 2026-12-30, ressenti non confirmé par l'utilisateur.** Trois préréglages étaient prêts à comparer ; il a laissé la
décision à l'orchestrateur, qui a pris la règle complète pour la fidélité au moteur de la référence.

| Variante | Durée | Décalage | Sort |
|---|---|---|---|
| A | propre à chaque coup, 3 à 10 ticks (retenue le 2026-12-06 sans comparaison en jeu) | non | écartée : ce n'est pas la règle de la référence, et un Direct ou une Toupie (3 ticks) marquaient à peine l'impact |
| B | celle de la référence | non | écartée : la règle sans sa seconde moitié |
| C | celle de la référence | oui | **retenue** |

- **Durée** : 5 + dégâts / 3 ticks, partie entière.
- **Dégâts vraiment infligés** : usure comprise, moitié à terre comprise. Attaquant et cible ont la même pause ; coup bloqué ou
  contré : pareil ; explosion : la cible seule. **Une projection n'en a aucune** : dans la référence, elle passe par un chemin
  qui n'en pose pas (`ftcommonthrown2.c`).
- **Décalage** (`Movement.displace`) : une direction donnée d'un coup sec déplace aussitôt la cible de 1,95 stud (168 unités) par axe. Jamais un
  bouclier, un attaquant ni une cible tenue. Force et étourdissement ne changent pas (« Décalage et éjection ») ; murs, sols, dessous et plateformes l'arrêtent.
- **Petit coup du maintien** : la référence n'en a pas, donc pas de règle. Il garde une pause à lui (`pummel.hitlag`, 5 ticks), pour le
  teneur seul.
- **Coup sec** (`Nudge`) : au clavier et à la croix, un appui frais, avec l'autre direction si elle est tenue ; pas `Espace`, ni avec la
  touche de marche. Au stick gauche, un axe sorti de la zone morte depuis moins de 4 ticks et une inclinaison d'au moins 53 / 80. Il
  faut revenir au centre pour recommencer. Un geste commencé avant l'impact ne compte pas.
- **Rien ne part ensuite tout seul** : la direction pressée ne donne ni saut, ni chute rapide, ni descente (test, du clavier à la simulation).

| Coup (Novice) | Avant | Frais | Au plus usé | Usé, cible à terre |
|---|---|---|---|---|
| Direct | 3 | 5 | 5 | 5 |
| Coup d'élan | 8 | 9 | 8 | 6 |
| Montant | 5 | 8 | 7 | 6 |
| Balayage | 4 | 8 | 8 | 6 |
| Ruée (fin) | 6 (4) | 9 (8) | 8 (7) | 6 (6) |
| Frappe lourde | 10 | 10 | 9 | 7 |
| Coup de bélier | 8 | 11 | 10 | 7 |
| Grand balayage ; frappe arrière | 8 | 10 ; 9 | 9 ; 8 | 7 ; 6 |
| Toupie (faible) | 3 | 9 (8) | 8 (8) | 6 (6) |
| Fauchée, Ruade (faibles) | 5, 6 | 10 (8) | 9 (7) | 7 (6) |
| Percée (faible) | 4 | 9 (8) | 8 (7) | 6 (6) |
| Talon plongeant, chacun de ses 8 coups | 7 | 6 | 6 | 5 |
| Fusée, Bombe | 6, 8 | 8, 9 | 7, 8 | 6, 6 |
| Gravity coil | 4 | 7 | 6 | 5 |
| Petit coup du maintien | 3 | 5 | 5 | 5 |
| Projection avant, arrière | 4, 5 | 0, 0 | 0, 0 | 0, 0 |
| Corps lancé sur un tiers | | 8 | 7 | 6 |
| Attaque de remontée, de relevé | 5, 5 | 7, 7 | 6, 6 | 5, 5 |

Le Chud a les mêmes pauses, sauf au sol :

| Coup du Chud | Frais | Au plus usé | Usé, cible à terre |
|---|---|---|---|
| Coup de souris | 6 | 6 | 5 |
| Écran | 7 | 7 | 6 |
| Fil de souris, Chaise à roulettes | 9 | 8 | 6 |
| It's over | 10 | 9 | 7 |
| Clavier ; All in | 11 | 9 | 7 |
| We're so back | 12 | 10 | 7 |

Temps vécu, en ticks (`lune run tools/measure-pause.luau [Novice|Chud]`, moins de 10 s), éjection de l'issue #112 comprise.
Attaquant : de l'appui à la fin du coup ; cible : de l'impact au contrôle rendu. La pause est la même pour les deux.

| Coup | Attaquant | Cible à 0 % | Cible à 100 % | Avance de l'attaquant, 0 % / 100 % |
|---|---|---|---|---|
| Direct | 22 | 14 | 21 | −6 / 1 |
| Balayage | 38 | 33 | 72 | 3 / 42 |
| Toupie ; Chaise tournante | 58 | 34 | 94 | −21 / 39 |
| Frappe lourde | 63 | 47 | 118 | 0 / 71 |
| Coup de souris | 29 | 15 | 28 | −8 / 5 |
| Fil de souris | 48 | 38 | 82 | 2 / 46 |
| All in | 52 | 42 | 116 | 2 / 76 |

**Sorties des limites** : se décaler les bouge ; vers l'attaquant, on survit plus longtemps (cible inerte au centre, un puis deux coups
secs) :

| Décalage | Coup d'élan (65 %) | Frappe lourde (27 %) | Clavier (45 %) | All in (34 %) |
|---|---|---|---|---|
| Vers l'attaquant (avec le haut) | 68 %, 72 % (70 %, 72 %) | 29 %, 32 % (31 %, 32 %) | 47 %, 50 % (49 %, 50 %) | 37 %, 39 % (38 %, 39 %) |
| Vers le haut, vers le bas | 65 %, 65 % | 27 %, 27 % | 45 %, 45 % | 34 %, 34 % |
| À l'opposé (avec le haut) | 61 %, 58 % (61 %, 60 %) | 24 %, 21 % (24 %, 23 %) | 42 %, 39 % (42 %, 41 %) | 31 %, 29 % (31 %, 31 %) |

**Décalages possibles au clavier** (le moins et le plus, selon l'instant du premier appui ; 1,95 stud chacun) :

| Pause | Un appui tous les 6 ticks | 8 ticks | 10 ticks |
|---|---|---|---|
| 6 ticks | 0 à 1 | 0 à 1 | 0 à 1 |
| 8 ticks (Montant, Balayage) | 1 à 2 | 0 à 1 | 0 à 1 |
| 9 ticks (Coup d'élan) | 1 à 2 | 1 | 0 à 1 |
| 10 ticks (Frappe lourde) | 1 à 2 | 1 à 2 | 0 à 1 |
| 11 ticks (Coup de bélier) | 1 à 2 | 1 à 2 | 1 |

**L'attaquant se fige avant la réponse du serveur**, d'après un coup frais sur une cible debout : trop longtemps si le coup est usé ou
si la cible est à terre. Le serveur répond donc à chaque coup par la vraie durée (`pause`),
et `StrikePause` raccourcit la pause en cours. Il ne la rallonge jamais.

- **Chaque coup a un numéro**, donné par le client avec `hit` et renvoyé tel quel : une réponse en retard ne vaut pas pour le coup
  suivant. Le serveur ne s'en sert pour rien d'autre.
- **La pause d'un croisement va à son terme**, qu'elle commence avant ou après le coup.

Écart restant (ticks) selon l'aller-retour :

| Coup | Prévue → vraie | Sans correction | Jusqu'à 50 ms | 125 ms | 200 ms | 400 ms |
|---|---|---|---|---|---|---|
| Direct | 5 → 5 | 0 | 0 | 0 | 0 | 0 |
| Coup d'élan usé | 9 → 8 | 1 | 0 | 0 | 1 | 1 |
| Coup d'élan, cible à terre | 9 → 7 | 2 | 0 | 1 | 2 | 2 |
| Coup de bélier usé | 11 → 10 | 1 | 0 | 0 | 1 | 1 |
| Le même, cible à terre | 11 → 7 | 4 | 0 | 1 | 4 | 4 |

Au-delà, il repart en retard, jamais en avance : aucun de ses coups suivants n'est refusé pour cela.

**Gravity coil** qui touche : même hauteur (22,54 studs), sommet au tick 72 (65 sans toucher).

**Écarts avec la référence :**

- Une pause de N y fige N − 1 images, son compteur repart à la dernière ; ici N ticks. Même décompte que le recul des attaques croisées.
- Elle arrondit au-dessus la moitié encaissée à terre ; ici non, comme les dégâts (« Usure des coups »).
- Diagonale : les deux axes comptent en entier (2,8 studs au clavier). Un vrai stick de Nintendo 64 n'atteint pas le bout des deux axes.
- Elle secoue le corps de la cible pendant la pause : non repris.

**Ce qu'un client modifié peut faire :** se décaler plus loin ou plus souvent, puisque son déplacement n'est pas contrôlé (issue #7) ; il
n'y gagne ni intangibilité, ni refus d'éjection. Un attaquant modifié qui saute sa pause repart plus tôt, comme avant : de 5 à 12 ticks
(3 à 10 avant).

**Vérifié en jeu** (Studio, 2026-12-30, touches simulées), pauses annoncées pour les deux combattants :

| Coup | Novice | Chud |
|---|---|---|
| Direct, Balayage | 6, 8 | 6, 8 |
| Direct bloqué ; projection avant | 6 ; 0 | non relevé |
| Fusée ; Direct contré, puis riposte | 8, cible seule ; 6, puis 7 | non relevé |

- Le mannequin et le joueur, Novice puis Chud, se décalent d'un cran par appui (`Q`, `D`, `Z` ; 2,19 studs à l'échelle d'alors), deux fois s'ils ont le temps ; `Z`
  n'y fait pas sauter. Le dessin du Chud suit sa boîte.
- **À deux joueurs**, sans latence puis avec 80 à 120 ms d'aller-retour et du bruit : Balayages usés à 7 ticks pour l'attaquant comme pour
  la cible (prévu 8), bouclier 9, projection 0. Deux Directs enchaînés touchent tous les deux, que la cible se décale vers l'attaquant
  ou à l'opposé. Chez l'attaquant, le corps décalé glisse sans élan et garde sa pose jusqu'à l'éjection.
- **Non vérifié en jeu :** la manette, deux joueurs sur une machine qui ne soit pas saturée, 400 ms de latence, et un décalage qui
  s'affiche à la même image que l'éjection (couvert par `PoseController.spec`).

## Bouclier

Issue #18, puis #146. Une action défensive commune à tous les personnages, pas un coup du kit : l'emplacement `Shield` du moveset reste
vide, le moteur (`Shared.Combat.Fighter`) la donne à tout le monde avec les réglages de `Shared.ShieldConfig` (`Types.ShieldStats`,
portés par `Types.Tuning.shield`). Touche `L`, boutons `L1`/`R1`, **tenus**.

**Décision du 2026-12-30** (l'utilisateur : « tu essayes de te rapprocher le plus possible du moteur de Smash 64 ») : règles et valeurs de Super
Smash Bros. (Nintendo 64, version américaine), relevées dans la décompilation publique (`VetriTheRetri/ssb-decomp-re` :
`ftcommonguard1.c`, `ftcommonguard2.c`, `ftcommonshieldbreak*.c`, `ftcommonfurafura.c`, `ftmain.c`), aucun code repris. Elles remplacent le
préréglage « équilibré » du 2026-12-06.

| Règle | Valeur | Avant |
|---|---|---|
| Réserve | 55 points | 50 |
| Usure en le tenant | 1 point tous les 16 ticks, compte repris à chaque levée : 14,7 s. Moins de 16 ticks à la fois ne coûtent rien | 7 s |
| Recharge | 1 point tous les 10 ticks : 9,2 s | 10,4 s |
| Coup bloqué | retire ses dégâts, plus `shieldDamage` | × 1,2 |
| Figement, après la pause commune | 4 + 1,62 × dégâts, arrondi au-dessus : 26 ticks pour 13. Rien ne s'use pendant ce temps | 2 + 0,5 × dégâts : 9 |
| Recul | parti à 2 unités par image (1,396 stud/s) par tick de figement, freiné par le sol : le recul des attaques croisées | 5 + 1,1 × dégâts |
| Relâché aussitôt | il finit de se lever (3 ticks), et la bulle protège encore jusqu'au 8e, pendant la baisse | aucune |
| Baisse (`ShieldDrop`) | 11 ticks sans action | 8 |
| Attaquant | même pause, aucun recul | pareil |

- **Au sol seulement.** Pressé en l'air, le bouton lance une esquive (section « Esquives ») ou, pendant une attaque aérienne, évite sa
  récupération au sol (issue #96). Le combattant s'arrête en glissant ; glissé (ou poussé) hors du bord, le bouclier tombe et il est libre.
- **Depuis le bouclier levé**, sans passer par la baisse : saut, roulade, saisie, et descente d'une plateforme traversable d'un coup sec vers le
  bas. **L'original permet les quatre**, saut compris : cette doc disait le contraire jusqu'au 2026-12-30. Rien pendant un figement.
- **Une saisie passe au travers.** Un appui sur attaque pendant la baisse est perdu.

### Bulle et ce qui en dépasse

Rayon = 3,39 studs × (0,35 + 0,65 × réserve / 55), centre à 2,54 studs du sol et 0,39 devant les pieds. Une seule règle, `Shield.judge`, pour
celui qui vise, le serveur, les objets, les explosions et l'affichage : **une zone touche la bulle, tout le coup est bloqué ; aucune ne la touche,
il atteint ce qui dépasse.** La bulle dessinée est celle qui arrête les coups.

**Contre la bulle, la zone d'un membre est une boule de son rayon**, pas un cube : là-bas, seules les boîtes du corps se testent en cube. L'affichage (`H`)
la dessine en carré dans les deux cas : un coin du carré peut mordre sur la bulle sans que le coup soit bloqué.

**Ce qui dépasse, ce sont les dix boîtes du corps en garde**, bras compris, tirées du geste ou du dessin (postures `Guarding` et `Blocking`, « Boîtes touchées ») :
rien n'est écrit à la main, et retoucher la garde déplace les seuils. Bulle pleine, tout le corps est dedans. Réserve sous laquelle chaque partie commence à sortir :

| Partie | Original | Novice | Chud |
|---|---|---|---|
| Première jambe | 41 | 48 | 50 |
| Autre jambe | 35 | 41 | 43 |
| Tête | 30 | 25 | 32 |
| Cuisses | 25 et 17 | 27 et 19 | 37 et 36 |
| Tronc | 16 | 7 | 40 (le bas du dos) |
| Bras et avant-bras | 11, les autres jamais | 30, 21, 16 et 7 | 14, les autres jamais |

- **Même ordre, jambes puis tête, mais les jambes sortent 6 à 9 points plus tôt** : nos gardes ont les pieds plus écartés (Novice) ou le corps plus bas et plus large
  (Chud). L'avant-bras du Novice sort aussi, tendu devant lui. Se corrige en resserrant la garde, pas les boîtes.
- **Percer demande de viser** : les zones sont larges et touchent souvent la bulle. Un coup au sol perce au mieux sous 36 points, un coup aérien sous 46 (Talon
  plongeant sur un pied). Colonne « Perce sous » de « Mesures », « Bouclier ».
- **Saisies** : elles visent le tronc et la tête de la garde. De face, le Novice saisit un Novice en garde à 5,7 studs au plus (5,4 debout), un Chud à 6,8 (6,2) ; le Chud,
  5,5 (5,4) et 5,5 (6,3).
- **Écart :** le stick n'incline pas la garde (issue #157).

### Casse

Réserve à zéro, sous un coup ou en le tenant. Le coup qui casse ne fait ni dégâts ni éjection.

| Temps | Durée | État, geste | Touchable |
|---|---|---|---|
| Pause du coup, puis projeté tout droit à 48,9 studs/s, 11,5 studs de haut | 61 ticks de vol | `TumbleFall`, la culbute | non |
| Écrasé | 26 | `Crash` | non |
| Relevé | 30 | `GetUp` | non |
| Sonné | 490 moins le pourcentage, 90 au moins | `ShieldBreak`, boule jaune | oui |

- **607 ticks en tout à 0 %, 10,1 s.** Chaque appui (attaque, spécial, saisie, bouclier) ou nouvelle direction retire 4 ticks une fois sonné ; ni le
  saut, ni une direction tenue ou répétée du même côté.
- **Intouchable jusqu'à ce qu'il soit relevé, vulnérable ensuite** : c'est le script de la référence (`SetHitStatusAll(3)`, levé par `FuraFura`).
- Ni rattrapage, ni rebord, ni attaque de relevé. Touché une fois sonné, il est éjecté et mis à terre comme un autre, et en sort.
- La réserve repart à 30. Sous une plateforme traversable, il retombe dessus. Le reste d'une poussée est effacé : le vol est droit.
- Sortes `BreakFly`, `BreakCrash` et `BreakStand` de `DownConfig` : mêmes gestes et mêmes annonces qu'une mise à terre, mais le client ne les
  annonce jamais.

### Réseau et contrôle du serveur

Le client annonce `shield` : `up` avec sa réserve, `down`, ou `break` quand elle s'est vidée en le tenant. Le serveur tient la sienne
(`Shield.Guard`), avec les mêmes fonctions (`Shield.drain`, `Shield.regen`).

- **Même réserve des deux côtés** : à un point près (test sur 50 s de tenues, blocages et relâchements), recalée à chaque coup bloqué. Un poste
  lent recharge la sienne moins vite (9 points d'écart vus en jeu) : à la levée, le serveur garde **la plus basse** des deux.
- **Percé ou bloqué : qui tranche ?** Le serveur, avec sa réserve et la bulle qu'elle donne. L'attaquant ne fournit que sa place par rapport à la
  cible et le tick de son coup (`hit`), ramenés près de ce que voit le serveur : 2,5 studs de côté, 5 en hauteur, 0,5 pour un coup au sol.
  **Le doute profite au bouclier** : le coup ne passe que si aucune zone ne touche la bulle agrandie de 0,1 stud (deux points de réserve
  environ) et qu'une au moins atteint ce qui dépasse. Un coup vu bloqué par le défenseur ne passe donc pas ; à l'inverse, au ras de la bulle, un
  coup que l'attaquant a cru porter est bloqué.
- **À quel tick ?** (`Shield.isPierced`) Une zone suit un membre : elle se place au tick annoncé, ramené à moins de `WINDOW_TOLERANCE_TICKS` de l'heure du serveur
  (la tolérance de tout coup porté), puis à la fenêtre de la zone. Sans tick valable, celui du serveur. **Au sol, les ticks d'avant comptent aussi** : si une zone du même
  groupe avait déjà touché la bulle, le coup a été bloqué à ce moment-là, et un client modifié ne peut pas choisir un tick plus favorable. En l'air, seul le tick
  annoncé compte : le serveur ne connaît pas le chemin du corps.
- **Un figement ne s'écourte pas** : coup, saisie, roulade et esquive sont refusés jusqu'à sa fin (6 ticks près), même bouclier annoncé baissé.
  Exceptions : tombé du bord, ou bouclier lâché avant d'avoir pu apprendre le coup (aller-retour du joueur).
- **Casse** : le serveur en fixe tout le déroulé au départ (vol prévu par `Shield.flightTicks`). Une casse annoncée sans raison sonne son auteur sans
  le rendre intouchable (`BREAK_TOLERANCE`). Vidée en le tenant et non annoncée dans les 6 ticks, le serveur casse et prévient le client.
  Appuis (`mash`) : un tous les 2 ticks en moyenne au plus.
- Un bouclier levé est refusé pendant une casse, une éjection, un coup en cours ou réserve vide (`HitValidation.checkShield`).
- **Aux autres clients** : `CombatShield` = `numéro:up:réserve:figement` (réserve moins la part du prochain point déjà usée) ou
  `numéro:break:fin:sonné` ; `CombatDown` pour les temps de la casse. Un combattant simulé par le serveur annonce les siens (`ServerFighter`).


## Prises

Issue #30. Référence de genre : Super Smash Bros, Ultimate pour le moderne ; on en reprend les comportements et les
ordres de grandeur, jamais les valeurs d'un personnage. Décisions de l'utilisateur du 2026-12-07 : saisie par touche
dédiée et par bouclier + attaque ; maintien plafonné selon le pourcentage de la cible, écourté par son matraquage,
petits coups (gardés après le test) ou projection pour le teneur ; pas de projection haute ni basse ; un coup d'un
tiers libère. Après comparaison en jeu des préréglages, même date : prises du préréglage A (portée, matraquage,
projections), **maintien du préréglage B**, plus long à bas pourcentage comme dans la référence : 90 ticks + 1,8 par
point de pourcentage, au plus 420 (1,5 s à 0 %, 4,5 s à 100 %, 7 s au plus).

**Depuis l'issue #128, ce que dit Super Smash Bros. (Nintendo 64)** (`ftcommoncatch2.c`, `ftcommonthrow.c`, `ftcommonthrown2.c`, aucun code repris) :

| Point | Référence | Ici |
|---|---|---|
| Durée, portée, dégâts, départ de la cible | tableau du kit | pareil |
| Avant d'agir | cible prise à l'image 6, tirée en 2 images, projection dès la 8e | pareil (`DefenseConfig.PULL_TICKS`) ; une attaque pressée pendant ce temps n'est pas perdue |
| Projeter sans choisir | vers l'avant au bout de 60 images ; attaque ou spécial aussi | **non repris** : personne ne peut s'y dégager, ni frapper la cible. Notre maintien (90 ticks et plus) sert au matraquage et aux petits coups, qui y perdraient leur raison d'être ; l'attaque donne le petit coup |
| Lanceur | ignore les coups de l'image 4 au départ de la cible (avant), ou jusqu'à la 17e (arrière) | pareil (`intangible`) |
| Projection arrière | il se retourne en lâchant la cible | pareil : il finit tourné vers elle |
| Corps de la cible pendant les tours | frappe les autres, 10 dégâts, un point de plus au bouclier ; les attaques qui le croisent sont annulées | pareil, sauf le croisement : une projection reste hors de cette règle |
| Pause, éjection | aucune pause ; dégâts pleins dans la force, usés dans le pourcentage | pareil |
| Saisie depuis le bouclier | dégâts de la projection réduits de moitié | **non repris** (issue #138) |
| Place de départ de la cible | là où l'animation l'a menée | devant le lanceur ; le rendu rejoint sa place en 8 ticks |

**Corps lancé, côté serveur.** Le client du lanceur annonce `hit` comme pour un coup ; `onHit` ne l'accepte que pendant sa projection, sur un autre que sa
cible. Il fige le lanceur : le départ de la cible (`throwAt`) recule d'autant. Il compte comme la projection pour l'usure.

Durée d'une prise, de l'appui au départ de la cible, projetée au plus vite : avant 18 → 21 ticks, arrière 20 → 53 ; lanceur libre après 36 → 34 et 40 → 73.

**Représentation : chacun reste simulé seul.** La simulation ne fait avancer qu'un combattant à la fois, et chaque
client simule le sien (issue #7). Une prise ne crée donc pas d'état commun : le teneur passe dans l'état `Hold`
(champ `holding` : identifiant de sa cible), la cible dans l'état `Held` (`held`), et **c'est le serveur qui les
lie** (`Shared.Combat.Defense.Hold`, tenu par `Server.CombatService`). Le teneur ne bouge pas pendant le maintien ; la
cible est placée une fois pour toutes par le serveur, devant les pieds du teneur à `holdDistance` (`Defense.anchor`),
tournée vers lui, et ne bouge plus jusqu'à la fin de la prise. Personne ne pilote la position de l'autre : le
client de la cible place lui-même son personnage au point reçu, les autres le voient par la réplication. Fonctions
pures : `Fighter.beginHold`, `confirmHold`, `cancelHold`, `applyHeld`, `applyRelease`, `detectGrab`,
`pummelLands`, `throwLands` ; le mannequin les rejoue sur le serveur à l'identique.

Déroulé :

1. Le client du teneur simule sa saisie ; pendant la fenêtre active, `Fighter.detectGrab` cherche la cible la plus
   proche que recouvre la zone (portée du réglage en vigueur), hors cibles invulnérables, intangibles (esquive
   annoncée, vue par ce client) ou déjà dans une prise (attribut `CombatGrab`). Trouvée : il passe aussitôt en
   `Hold` (sans attendre le serveur) et annonce `grab` (cible, zone).
2. Le serveur valide (`HitValidation.checkGrab` et `onGrab`) : la saisie est le coup en cours, dans sa fenêtre à
   `GRAB_WINDOW_TOLERANCE_TICKS` (8) près, la cible à portée à `GRAB_RANGE_TOLERANCE` (3 studs) près — des marges
   plus serrées que pour un coup (12 ticks, 8 studs) : une saisie abusive coûte un maintien plus une projection —,
   cible en jeu, ni invulnérable, ni intangible, ni déjà dans une prise, teneur libre. Accepté : durée maximale du
   maintien `Defense.holdLimit` (pourcentage de la cible au moment de la saisie), confirmée au teneur (`hold`),
   annoncée à la cible (`held` : position, regard, durée), bouclier de la cible baissé. Refusé : `grabRefused`, le
   teneur lâche et finit la récupération de sa saisie (`Fighter.cancelHold`).
3. Maintien : le serveur libère à `Defense.releaseAt` (début + durée − matraquage) et envoie `release` aux deux :
   le teneur recule, la cible part devant lui (`releaseSpeed`), chacun `releaseLag` ticks sans contrôle
   (`GrabRelease`). Sans confirmation au bout de `HOLD_CONFIRM_TICKS` (30), ou au-delà de la durée plus
   `HOLD_SAFETY_TICKS` (60) sans message, chacun se libère seul : la marge ne sert qu'à ne jamais rester bloqué. La cible attend
   `HELD_THROW_TICKS` (80) de plus, et son matraquage n'y change rien : une projection arrière la tient encore 46 images et plus.
4. Matraquage : chaque appui de la cible compte au plus une fois tous les `mashInterval` ticks côté client
   (`mashSeq`), qui l'annonce (`mash`) ; le serveur retire `mashTicks` par appui, tant que les appuis comptés ne
   dépassent pas la cadence permise depuis le début du maintien plus `MASH_BURST` (2) d'avance
   (`Defense.mash`). Juger la cadence moyenne et non l'écart entre deux messages absorbe l'irrégularité du réseau.
5. Petit coup : le client annonce `pummel` au tick où il porte et se fige (arrêt sur image) ; le serveur contrôle la
   prise et la cadence (`HitValidation.checkPummel`) et ajoute les dégâts, sans éjection. Il n'allonge pas le
   maintien.
6. Projection : annoncée comme un coup (`start`), acceptée seulement pendant une prise (et elle seule : le teneur ne
   peut lancer aucun autre coup). Le serveur la fait partir lui-même quand sa préparation est écoulée sur son horloge
   (`throwAt`, surveillé à chaque image) : dégâts, éjection du coup (réglage `throwScale` appliqué), pourcentage, fin
   de la prise. Le client du teneur se fige au premier tick actif. Rien n'est demandé au client du teneur pour
   toucher : un client modifié ne peut projeter qu'une cible qu'il tient.
7. Un tiers frappe la cible : le coup touche et éjecte normalement, la prise s'arrête, le teneur reprend la main
   aussitôt (`release` sans poussée ni délai). Un tiers frappe le teneur : il est éjecté, la cible est libérée comme
   au point 3. Un des deux sort du jeu, ou la partie finit : la prise s'arrête, l'autre est libéré.

Pendant une prise, le serveur refuse au teneur tout coup sauf une projection, au tenu tout coup, bouclier ou esquive
aérienne, et refuse de saisir un combattant qui tient ou est tenu. Pour les autres clients il écrit `CombatGrab`
(`numéro:Hold` / `numéro:Held`, vide à la fin) et `CombatMove` = `numéro:Pummel` à chaque petit coup.

## Esquives

**Roulade** (`DodgeRoll`, kit du personnage) : depuis le bouclier levé + impulsion de côté. Vitesse constante pendant
la préparation et la fenêtre active (`travel` studs), arrêt net pour la récupération ; elle ne tombe pas du bord
(elle s'y arrête). Intangible pendant la fenêtre active ; le préréglage multiplie cette fenêtre
(`rollIntangibleScale`), la récupération compense pour garder la durée totale (`Defense.rollPhases`). Le combattant
finit tourné vers son point de départ ; bouclier encore tenu, il se relève. Valeurs du préréglage A, retenues le
2026-12-07.

**Esquive aérienne** (moteur, sans emplacement du kit ; réglages `DefenseConfig.DODGE`), **façon Ultimate**
(décision de l'utilisateur du 2026-12-07, qui remplace la chute impuissante d'abord retenue) : bouclier pressé en
l'air. **On garde la maîtrise de sa trajectoire** (retour de l'utilisateur du 2026-12-07 : une première version
arrêtait net le personnage) :

- **sur place** (sans direction) : la vitesse acquise est conservée, la gravité s'applique normalement et la
  direction tenue fait dériver comme d'habitude en l'air, pendant toute l'esquive ;
- **dirigée** : déplacement imposé de `airDistance` (7) studs en `airTravel` (12) ticks dans la direction tenue (35
  studs/s, sans gravité), puis `airCarry` (35 %) de cette vitesse reste (12 studs/s, sous la vitesse en l'air de 19 :
  la dérive prend le relais sans à-coup), et la dérive normale reprend.

Seules les actions sont bloquées jusqu'à la fin de l'esquive : coups, saut, bouclier, et la chute rapide. Intangible
de `airStartup + 1` à `airStartup + airIntangible` (ticks 4 à 27), sur place comme dirigée. La fin est **nettement
plus longue dirigée que sur place** (`airDirectedDuration` 66 ticks, 1,1 s, contre `airDuration` 42, 0,7 s : un
rapport d'environ 1,5, de l'ordre de celui du genre), puis le combattant **reprend la main** : pas de chute
impuissante. **Une seule par passage en l'air** (`airDodgeUsed`), rendue à l'atterrissage et par un coup reçu (ou
une saisie). Si elle touche le sol, `airLandingLag` (10) ticks de récupération (`DodgeLand`), et l'intangibilité
s'arrête.

**Contrôle du serveur.** Une esquive n'est intangible pour le serveur que s'il l'a acceptée :

- roulade : annoncée par `start` ; refusée si le bouclier n'est pas levé pour le serveur. Le client n'annonce donc
  pas la baisse du bouclier quand il le quitte pour rouler ou saisir : c'est l'annonce du coup qui la baisse ;
- esquive aérienne : annoncée par `airdodge` (dirigée ou non) ; refusée pendant l'éjection d'un coup reçu, avant la
  fin possible du dernier coup, pendant une prise, ou moins de `HitValidation.airDodgeInterval` (fin de
  l'intangibilité + récupération d'atterrissage, 37 ticks) après la précédente, à `START_TOLERANCE_TICKS` près ; un
  coup reçu ou une saisie efface la précédente (l'esquive est rendue). Le serveur ne sait pas qui est au sol (issue
  #7) : il ne peut pas appliquer « une par passage en l'air » ; cet écart minimal est ce qui empêche un client modifié
  de rester intangible presque sans arrêt. En jeu, deux esquives sont séparées d'un atterrissage et d'un saut : seule
  une esquive relancée moins de ~0,5 s après un atterrissage pendant l'esquive précédente est refusée à tort ;
- le serveur retient la fenêtre (`HitValidation.dodgeWindow`, heure de l'annonce) et refuse coups et saisies sur une
  cible intangible (`HitValidation.isIntangible`) ;
- il écrit `CombatMove` = `numéro:DodgeRoll`, `numéro:AirDodge` ou `numéro:AirDodgeDirected` : les autres clients en déduisent la fenêtre et ne
  visent pas une cible intangible (sinon l'attaquant se figerait sur un coup refusé), et jouent la pose.

## Accroche au rebord

Issue #22. Référence de genre : Super Smash Bros Ultimate ; on en reprend comportements et ordres de grandeur, jamais
les valeurs. Décisions de l'utilisateur (2026-12-07) : accroche automatique, cinq façons de quitter le rebord,
intangibilité dégressive et lâcher forcé façon Ultimate, **mais un rebord tenu ne s'attrape pas** (règle de
Melee/Brawl, voir plus bas), et les valeurs de ressenti du préréglage A « équilibré » (comparé en jeu à B et C,
section « Comparer des réglages en jeu »).

- **Rebords** (`Ledge.list`) : les deux coins du dessus de chaque bloc plein, sauf un coin qu'un autre bloc plein
  recouvre (collé contre lui ou posé dessus). Les plateformes traversables n'en ont pas.
- **Accroche automatique**, sans bouton : un combattant libre ou en esquive aérienne, **en descente**, bas non tenu,
  sans coup ni prise en cours, dont les pieds passent à portée de la position d'accroche (2,5 studs vers l'extérieur,
  2,5 au-dessus, 3,5 en dessous) s'y accroche, quel que soit son regard, si personne d'autre n'y pend. Il est placé
  contre le bloc, la tête dépassant de `HANG_HEAD_ABOVE` (0,6 stud) au-dessus du dessus, tourné vers le stage ; son
  saut en l'air et son esquive aérienne lui sont rendus. Bas tenu, on tombe le long du bord sans s'accrocher.
- **Quitter le rebord**, passé `CATCH_TICKS` (6 ticks) :
  - **remonter** : direction du stage (tenue depuis l'accroche comprise), ou haut sans saut (stick) ; monte le long
    du bord puis avance de `STAND_INSET` (1,2 stud) sur le stage, debout : 0,50 s, intangible 0,40 s ;
  - **sauter** : une touche de saut ; 0,10 s pour se hisser au niveau du dessus, puis le saut haut du personnage,
    saut en l'air gardé ; intangible 0,20 s ;
  - **lâcher** : bas, ou la direction opposée au stage ; il tombe de là où il pendait, saut en l'air gardé ;
  - **attaque de remontée** : attaque ; 0,33 s de remontée, puis le coup `LedgeAttack` du kit (issue #128 : 6 dégâts, force
    fixe, 0,63 s ; 4,5 studs d'avance pour le Novice, sur place pour le Chud) ; intangible 0,43 s, jusqu'à la 2e image de sa frappe ;
  - **roulade de remontée** : bouclier ; monte puis roule jusqu'à 8 studs du bord, debout sur le stage : 0,77 s,
    intangible 0,60 s.
- **Contre l'abus** :
  - intangible à l'accroche 1 s, puis 0,67 s, 0,33 s, puis plus du tout à chaque nouvelle accroche sans être repassé
    par le sol ; le compte repart de zéro au sol et quand le combattant est touché. Chaque façon de quitter le rebord
    par le haut a sa propre intangibilité, comptée depuis son début ;
  - lâcher forcé au bout de 5 s ;
  - après un lâcher (ou un saut), pas de nouvelle accroche avant `REGRAB_TICKS` (30) ;
  - **un seul combattant par rebord, règle de Melee/Brawl** : tant qu'un combattant pend à un rebord, un autre ne
    peut pas s'y accrocher ; il passe à côté et continue de tomber. Le rebord se libère quand l'occupant le quitte
    (une remontée commencée le libère aussitôt), lâche au bout du temps maximal, ou est touché : **un coup qui le
    touche, une fois son intangibilité passée, le fait lâcher**. Si l'autre est encore à portée à ce moment, il s'y
    accroche normalement.
- **Coup reçu au rebord** : il lâche, sans délai pour se raccrocher (après son étourdissement). On ne saisit pas un
  combattant accroché.

**Le rebord occupé va contre Ultimate.** Dans Ultimate, celui qui arrive éjecte celui qui pend (première version de
cette issue, remplacée le 2026-12-07 à la demande de l'utilisateur). Ici, rester accroché devient une arme : tant que
l'on pend, l'adversaire hors du stage ne peut pas s'accrocher à ce rebord, et il faut le frapper (après son
intangibilité, qui diminue à chaque accroche) pour reprendre la place. Le lâcher forcé (5 s) et l'intangibilité
dégressive bornent cet usage.

**Réseau.** Chacun reste simulé par son client ; c'est le serveur qui tient les rebords (`CombatService.ledge`). Le
client annonce `ledge` (sorte, bloc, côté) à chaque accroche et à chaque façon de quitter le rebord
(`Fighter.ledgeEvent`) ; le mannequin passe par la même fonction côté serveur.

- Rebords tenus : la simulation reçoit dans ses entrées les rebords auxquels pend un autre combattant
  (`blockedLedges`, Ledge.key -> vrai) et `Ledge.detect` les écarte. Le client les tire de l'attribut `CombatLedge`
  des autres modèles (`MovementController.setLedgeBlocker`), le mannequin de l'occupation tenue par le serveur
  (`CombatService.blockedLedges`).
- Accroche : le serveur la juge plausible si les pieds qu'il voit sont à `GRAB_TOLERANCE` (6 studs) de la position
  d'accroche (`Ledge.checkGrab`), hors d'une prise, et si le rebord est libre. Rebord déjà tenu (deux annonces
  croisées) : il envoie `ledgeRefused` (bloc, côté) et le client lâche (`Fighter.applyLedgeRefused`). Acceptée : la
  fenêtre intangible vient du compte d'accroches **du serveur**, remis à zéro quand il voit les pieds posés sur un
  bloc (`Ledge.isGrounded`, à chaque image) ou quand il applique un coup. Refusée pour une autre raison : le client
  reste accroché chez lui, sans intangibilité ni occupation pour le serveur.
- Quitter : rebord libéré, fenêtre intangible de la façon choisie ; une attaque de remontée autorise le départ du coup
  `LedgeAttack` dans les `attackClimbTicks + ATTACK_TOLERANCE_TICKS` ticks (sinon « attaque de remontée hors du
  rebord »). Touché : le serveur libère le rebord et efface l'annonce.
- Pour les autres clients, le serveur écrit `CombatLedge` = `numéro:sorte:ticks intangibles:bloc:côté` (vide quand il
  n'y a plus rien) : pose (`Client.PoseController`), cible ignorée pendant l'intangibilité, non saisissable
  accrochée, rebord bloqué tant que la sorte est `Hang`.

## Attaques spéciales

Issue #29. Référence de genre : Super Smash Bros Ultimate ; on en reprend les comportements et les ordres de
grandeur, jamais les valeurs ni le kit d'un personnage. Décisions de l'utilisateur (2026-12-07) : chaque personnage a
un **thème** qui habille ses spéciaux. Celui du Novice, révisé le même jour après un premier playtest (moteur et
ressenti validés, mais la Brique, le Ressort et la Bulle ne faisaient pas assez « univers Roblox ») : **l'équipement
des parties classiques de combat à coups de briques**. Le contre et la brique ont été retirés. Poses provisoires qui
rappellent le thème (#12 pour les animations). Touche `K`, bouton `B`, direction tenue pour choisir (section
« Entrées »).

| Emplacement | Nom | Entrée | Prép. / active / récup. | Ce qu'il fait |
|---|---|---|---|---|
| `SpecialNeutral` | Fusée | `K` | 14 / 2 / 20 (0,60 s) | Tire au tick 15 une fusée qui file droit, lentement (22 studs/s), et explose au contact d'un combattant ou du stage, ou au bout de 1,5 s (35 studs) |
| `SpecialUp` | Gravity coil | haut + `K` | 4 / 4 / 26 | Saut très haut (+22,5 studs), le coil tenu dans la main droite, frappe légère au départ (6 dégâts), puis redescente flottante en chute impuissante |
| `SpecialDown` | Bombe | bas + `K` | 8 / 2 / 16 (0,43 s) | Pose au tick 9 une bombe devant soi (ou la lâche en l'air : elle tombe et se pose) ; elle clignote de plus en plus vite et explose 2 s plus tard, poseur compris. Une seule à la fois |

### Gravity coil (spécial haut) : déplacement imposé, redescente flottante et chute impuissante

- **Déplacement imposé** (`Types.Motion`, générique) : pendant les ticks `from` à `to` d'un segment, la gravité ne
  s'applique pas, `vy` est tenue (un vy positif fait décoller), la vitesse horizontale est imposée (`vx`) ou menée
  par la direction tenue vers ±`drift` (contrôle léger) ; au dernier tick, `carry` × vy reste, puis la gravité
  reprend (`Fighter` : `stepMotion`). Coil : ticks 1 à 4 ramassé (en l'air la chute s'arrête), ticks 5 à 14 saut à
  60 studs/s (× `upRiseScale` du réglage en vigueur), dérive ±10 studs/s (accélération 80), la moitié de la vitesse
  gardée à la fin : le sommet vient pendant la redescente flottante, 1,08 s après l'appui.
- **Frappe au départ** : une zone ronde autour du corps (rayon 2,3, centre 2,8 au-dessus des pieds) pendant la
  fenêtre active (ticks 5 à 8) : 6 dégâts, 80°. Elle soulève sans sortir (2,2 studs d'éloignement à 0 %,
  14,2 à 100 %).
- **Redescente flottante** (`Types.Float`, champ `float` du coup) : après le dernier segment imposé et pendant la
  chute impuissante qui suit, gravité × 0,35 (× `floatFallScale`), chute plafonnée à 13 studs/s (× `floatFallScale`),
  contrôle en l'air × 0,4 (vitesse maximale et accélération). Stats dérivées par `Special.floatStats`, en cache.
  Première version à × 0,8 de contrôle : saut + coil ramenaient de 72 studs du bord (contre 36,7 au Ressort) ; × 0,4
  garde un retour long (57,8 aujourd'hui) sans le rendre démesuré.
- **Chute impuissante** (`helpless`) : fini en l'air, le combattant passe en `Helpless` (`helplessSlot` retient le
  coup, pour sa redescente) : il dérive avec la direction tenue, mais ni saut, ni coup, ni spécial, ni esquive, ni
  chute rapide. Elle s'arrête **au sol** (récupération de `HELPLESS_LANDING_TICKS`, 10 ticks), **à l'accroche d'un
  rebord**, ou **quand il subit un coup** : c'est la recharge du spécial haut (décision de l'utilisateur). Atterri
  pendant le coil lui-même (sur une plateforme), il s'arrête avec `landingLag` (12 ticks).
- **Rebord** (`grabsLedge`) : pendant la récupération du coil (en redescente) comme pendant la chute impuissante, il
  s'accroche au rebord. Lancé sous le bloc du stage, il bute contre le dessous et tombe (retour raté, comme dans le
  genre).

### Fusée et bombe (spéciaux neutre et bas) : objets de combat qui explosent

`Shared.Combat.Projectile`, en fonctions pures, réutilisable par tout personnage (définition en données,
`Types.ProjectileDef`, sous `projectile` dans le coup) : départ devant le lanceur au tick `spawnTick`, vol tick par
tick (gravité, chute maximale), puis fin : au contact d'un combattant (`contact`), sur le dessus d'un bloc
(plateforme traversable comprise) ou contre le côté ou le dessous d'un bloc plein, hors des limites d'éjection, ou au
bout de `lifetime`. Un objet qui se pose (`rests`) reste immobile sur le dessus d'un bloc (et ne glisse plus contre
un mur) jusqu'au bout de sa durée de vie : c'est sa minuterie. **Tout objet explose à sa fin, sauf hors des
limites** (`Projectile.explodes`) ; le coup qui le lance n'a ni `hit` ni zone (`Moves.validate` exige l'explosion).

- **Fusée** : part à 1,8 stud devant et 3,4 au-dessus des pieds (hauteur d'épaule : elle touche un adversaire
  debout), 22 studs/s (× `neutralSpeedScale`, moins vite que la course), sans gravité, 90 ticks de vie (÷
  `neutralSpeedScale` : portée de 35 studs quel que soit le réglage). Boîte de 2 × 0,7 studs. Contact : elle finit
  sur le premier combattant qu'elle touche (pas son tireur).
- **Bombe** : part à 1,4 stud devant les pieds, centre à 0,8 au-dessus (posée tout de suite au sol), sans vitesse,
  gravité 90 (lâchée de 20 studs, elle se pose en 0,68 s), boîte de 1,6 × 1,6 studs, minuterie de 120 ticks (2 s)
  comptée depuis son départ, sans contact. **Une seule à la fois** (`single`) : `Fighter.State.objectTicks` compte la
  durée de vie de la bombe en jeu, `Fighter.canSpecial` refuse le spécial bas tant qu'elle court (l'appui est
  perdu) ; `Fighter.objectGone` la rend aussitôt si elle sort des limites avant. Choix évident appliqué (comme les
  bombes du genre) : pas de deuxième bombe qui remplacerait la première.

**Explosion de zone** (`Shared.Combat.Explosion`, `Types.ExplosionDef`, sous `explosion` dans l'objet), commune à la
fusée et à la bombe et réutilisable : un cercle de rayon `radius` centré sur l'objet touche chaque combattant dont la
boîte le recoupe (`Explosion.touches` : point de la boîte le plus proche du centre) ; le lanceur seulement si
`hurtsOwner` (`Explosion.targets`). L'éjection (`hit`) part **loin du centre** (`Explosion.side`) ; pile au
centre, dans le sens de l'objet. Celui que l'objet percute en vol, un seul, part dans le sens du vol (`Explosion.sideOf`, issue #130), ses voisins loin du centre : à bout portant, la
fusée poussait sa cible derrière le tireur.

| Explosion | Rayon | Touche son lanceur | Dégâts | Angle | Base + croissance |
|---|---|---|---|---|---|
| Fusée | 3,5 studs | non | 9 | 50° | 20 + 38 |
| Bombe | 4,5 studs | oui | 12 | 60° | 24 + 44 |

- Le client du lanceur fait voler ses objets (`Client.CombatController`) ; à la fin d'un objet qui explose, il
  cherche les combattants dans la zone (lui compris pour la bombe) et envoie `explode` (emplacement du coup, âge de
  l'objet, combattants touchés). Le lanceur n'est pas figé (l'objet vole seul).
- Le serveur retient chaque objet à l'annonce du coup (emplacement, pieds du lanceur, regard, heure de départ, objet
  au réglage en vigueur) et **rejoue son trajet** (`Projectile.replay`) : il retrouve l'objet dont l'âge annoncé est
  le sien (`WINDOW_TOLERANCE_TICKS`, 12, près), refuse une explosion plus tardive que la fin de son trajet (ou, sans
  contact, qui n'est pas à cette fin), et place l'explosion là où le trajet rejoué arrive à cet âge. Chaque combattant
  signalé (8 au plus) la prend s'il est dans la zone vue par le serveur, `RANGE_TOLERANCE` (8 studs) près ; le
  lanceur d'une bombe la prend dès que le serveur le voit dans la zone, **qu'il se soit signalé ou non**. Un bouclier
  levé la bloque (coup bloqué ordinaire). Un objet n'explose qu'une fois ; un coup remplacé ou interrompu avant son
  départ ne lance rien. Le serveur refuse aussi une deuxième bombe tant que la première court (« objet déjà en jeu »).
- Le serveur écrit `CombatExplosion` = `numéro:emplacement:x:y` sur le lanceur : les autres clients, qui rejouent ses
  objets depuis l'annonce du coup (`CombatMove`), retirent le plus ancien de ce coup et montrent l'explosion à cet
  endroit.

### Rendu provisoire (`Client.SpecialDisplay`, thème des parties classiques à coups de briques)

- **Fusée** : elle sort du lance-fusée (section « Accessoires tenus »), ailerons repliés, puis les ouvre
  (`ROCKET_FIN_TICKS`). Le tube est tenu à droite du lanceur : elle est dessinée de ce côté (`visual.side`), puis rejoint le
  plan de combat (`ROCKET_SIDE_TICKS`) ; sans cela, tournée à gauche, elle passerait devant le tube au lieu d'en sortir. La
  simulation ne change pas. Corps blanc de 2 × 0,7 studs couché dans le sens du vol, nez rond et ailerons bleus (couleur distincte
  du mannequin, rouge), flamme orange qui vacille derrière, fumée (`Smoke`) qui reste en traînée.
- **Bombe** : boule noire de 1,6 stud, mèche et étincelle jaune ; elle clignote en rouge (matière `Neon`), d'une
  période de 0,5 s au départ à 0,07 s à la fin (environ 9 éclats en 2 s).
- **Explosion** : l'explosion classique de Roblox (`Explosion`, pression nulle, aucune jointure cassée : rien que
  l'image) et une sphère orange qui grandit jusqu'au diamètre de la zone et s'efface (0,35 s pour la fusée, 0,45 s
  pour la bombe). Relevé en jeu : l'explosion classique domine l'image, la sphère se voit peu.
- **Gravity coil** : un `SpringConstraint` visible (violet, 8 spires, 2,2 studs, sans raideur ni amortissement : aucun
  effet physique) entre deux points de la main droite, dans l'axe de la main : il suit la pose sans calcul. Montré
  pendant le coil et sa chute impuissante. La première version (ressort sous les pieds, placé d'après la position du
  corps) flottait sous les pieds sur les captures.
- Animations en poses clés (sections « Animations des coups » et « Gestes des états »), qui remplacent les poses provisoires : Gravity coil (bras droit tendu vers le haut), Bombe (accroupi,
  bras qui pose), `Helpless` (bras en l'air, corps relâché).

### Comparer des réglages en jeu (issue #29)

Trois groupes de `Shared.CombatPresets` ont été comparés en jeu, puis retirés le 2026-12-07 : l'utilisateur a retenu
**le préréglage A de chacun**, qui est le réglage en place (`Shared.SpecialConfig.SPECIAL`, facteurs à 1, aucune valeur
du kit n'a changé). Plus de touche `V`, `N` ni `B` pour ces groupes, plus d'attribut de Workspace
(`CoilHeightPreset`, `CoilFloatPreset`, `RocketSpeedPreset`).

| Groupe | A (retenu) | B (écarté) | C (écarté) |
|---|---|---|---|
| Hauteur du gravity coil | × 1 | × 0,88 | × 1,12 |
| Flottement du gravity coil | × 1 : chute à 13 studs/s | × 1,4 : 18,2 studs/s | × 0,75 : 9,8 studs/s |
| Vitesse de la fusée | × 1 : 22 studs/s | × 0,7 : 15,4 studs/s | × 1,4 : 30,8 studs/s |

`lune run tools/measure-specials.luau` ne mesure plus que le réglage en place (lignes « Réglage en place », identiques
aux anciennes lignes A) ; pour comparer à nouveau, redéclarer un groupe sur `special` (voir « Comparer des réglages en
jeu » plus haut).

### Mesures

`lune run tools/measure-specials.luau` (simulation, échelle exacte) :

| Mesure | Valeur |
|---|---|
| Coil, hauteur gagnée (en l'air au repos comme depuis le sol) | +22,54 studs (21,17 avant l'issue #113) ; saut en l'air : +12,8 (14,2) |
| Coil, sommet / chute impuissante | sommet 1,08 s après l'appui, chute impuissante à 0,58 s |
| Coil, redescente du sommet à la hauteur de départ | 1,92 s, chute plafonnée à 13 studs/s |
| Coil, direction tenue | 1,9 stud parcouru à la fin du saut imposé |
| Coil, frappe sur une cible debout à 1,2 stud | 1 frappe au tick 5 (0,08 s), 6 dégâts ; éloignement 2,2 / 6,5 / 14,2 studs à 0 / 50 / 100 % |
| Fusée | part 0,25 s après l'appui ; à vide, explose à 34,8 studs des pieds après 1,50 s ; vol à 3,4 studs du sol |
| Bombe | part 0,15 s après l'appui, posée à 1,4 stud devant ; explose 2,00 s après son départ (120 ticks) ; touche un combattant debout dont les pieds sont à 5,6 studs au plus de son centre |
| Explosion de la fusée sur une cible inerte | 0 % : 3,5 studs (29 studs/s) ; 50 % : 17,2 (62) ; 100 % : sorti (96) |
| Explosion de la bombe sur une cible inerte | 0 % : 2,9 studs (30 studs/s) ; 50 % : 16,9 (67) ; 100 % : sorti (105) |

**Le coil est réglé en studs, pas converti** : sa poussée n'a pas changé, la gravité est plus faible, il monte donc un peu plus haut alors que
les sauts baissent (1,8 saut en l'air au lieu de 1,5). À revoir (issue #126).

Distance maximale au bord (studs, pieds → bord) depuis laquelle on revient, parti au repos en l'air, direction du
stage tenue, au meilleur moment (même méthode que `tools/measure-ledge.luau`), pour des limites à 77,7 studs du bord sur les côtés et
40,7 sous le sol. Mêmes valeurs des deux côtés, et pour le Chud :

| Échelle | +10 : saut | +10 : coil seul | +10 : saut + coil | 0 : saut | 0 : coil seul | 0 : saut + coil | −10 : saut | −10 : coil seul | −10 : saut + coil |
|---|---|---|---|---|---|---|---|---|---|
| Avant l'issue #113 (limites à 60 studs du bord) | 40,8 | 43,6 | 68,4 | 34,2 | 36,4 | 61,3 | 27,2 | 29,2 | 54,1 |
| Échelle exacte | 38,1 | 42,8 | 64,4 | 31,3 | 35,9 | 57,8 | 24,5 | 29,2 | 50,9 |

On ne revient donc plus de partout : à hauteur du sol, les 20 derniers studs avant la limite de côté sont perdus, alors qu'avant saut et
coil suffisaient jusqu'au bout.

Vérifié en jeu (2026-12-30, Novice et Chud, trajectoires égales à la simulation) : retour de 30 studs au saut, 34 au coil, 41 au saut et
à l'esquive, 55 au saut et au coil, chaque fois jusqu'au rebord puis debout sur le stage.

En jeu (playtest Studio du 2026-12-07, clavier simulé par le MCP, sonde `CombatProbe`, mannequin hors partie) :

| Vérification | Résultat |
|---|---|
| `Z` puis `K` depuis le sol | +20,56 studs (simulation : +20,47), coil visible dans la main droite pendant la redescente |
| Fusée sur le mannequin à 20 studs | « Fusée de manyonne sur Mannequin à 0 % : 0 % -> 9 % », 24,3 studs/s à 50°, 3,1 studs (= simulation) |
| Fusée tirée à vide | vole droit, flamme et fumée en traînée (capture) |
| Bombe posée, poseur resté à côté | « Bombe de manyonne sur manyonne à 0 % : 0 % -> 12 % », 31 studs/s à 60°, 4,7 studs (= simulation) |
| Bombe entre le poseur et le mannequin | les deux touchés (+12 chacun), éjectés chacun de son côté (mannequin à 60°, poseur à 120°) |

Non vérifié en jeu : la manette (`B`), deux joueurs réels (objets et explosions vus d'un autre client, latence), la
deuxième bombe refusée et la recharge du coil au rebord (couvertes par les tests Lune).

## Vies et partie

Règles dans `Shared.Combat.Match`, appliquées par `Server.MatchService`.

- 3 vies par combattant (`CombatConfig.LIVES`). Sortir des limites d'éjection en coûte une et remet le pourcentage
  à 0 ; retour d'en haut sur un socle après `GameConfig.RESPAWN_DELAY` (0,75 s), intouchable tant qu'il y est, puis invulnérable
  `RESPAWN_INVULNERABILITY` (2 s) **depuis qu'il l'a quitté** (`docs/stage-camera.md`, « Réapparition ») : un
  `ForceField` nommé `SpawnShield`, que le serveur comme les clients reconnaissent.
- Sans vie, un combattant est **éliminé** : il perd son personnage et reste spectateur (la caméra cadre ceux qui
  restent) jusqu'à la partie suivante.
- **Fin de partie** : à plusieurs, dès qu'il reste au plus un combattant en jeu, qui gagne ; seul, quand il n'a plus
  de vie (pas de vainqueur). Les coups ne comptent plus, et `MATCH_RESTART_DELAY` (5 s) plus tard tout le monde
  réapparaît avec 3 vies.
- Un joueur qui arrive en cours de partie entre avec 3 vies, une fois son jeu chargé et son client prêt à piloter
  (`docs/stage-camera.md`, « Apparition ») ; un joueur qui part est retiré (la partie peut s'en trouver finie).
- Un client qui ne prend pas la main de son personnage en `GameConfig.DRIVE_TIMEOUT` (30 s) perd aussi une vie : personne ne
  peut l'éjecter, la partie ne finirait pas.
- **Entraînement** (issue #145, `docs/bots.md`) : avec des bots qui ne se battent pas, aucune vie ne se perd et la partie ne finit pas.
- HUD (`Client.HudController`) : un bloc par combattant (emblème, pourcentage, une tête par vie, nom), décrit dans `docs/interface.md`, et
  le bandeau « … gagne ! » ou « Partie terminée » avec le compte à rebours.
- Pourcentage non entier (issue #41, petits coups à 1,5 %) : façon Smash Ultimate, partie entière en grand, puis
  décimale et « % » en plus petit (RichText, `<font size>`) sur la même ligne de base, virgule française. Le chiffre
  décimal est toujours affiché (« 12,0 % ») pour que la largeur ne saute pas. Arrondi au dixième le plus proche (la
  moitié monte), avec une marge de 1e-6 qui absorbe les erreurs de flottant (0,1 + 0,2 → 0,3) :
  `Shared.PercentFormat.split`, testé sous Lune. La couleur suit la valeur réelle, non arrondie.

## Choix du personnage

Issue #83. Un bouton par personnage du registre, utilisable avant et pendant la partie. Changer fait réapparaître : en plein
combat ce serait un moyen d'échapper à un KO ou à une prise, donc **le serveur décide** (`Shared.CharacterChoice`, pur, appliqué
par `Server.CharacterService`).

| Situation du joueur | Changement |
|---|---|
| Partie disputée (deux combattants qui comptent, ou plus), vie intacte, au sol et libre | tout de suite |
| Partie disputée, vie intacte, mais en l'air, occupé, tout juste apparu ou pas encore piloté par son client | dès qu'il est au sol et libre, si sa vie est toujours intacte |
| Partie disputée, vie entamée | à la prochaine apparition |
| Seul en jeu (partie pas commencée) | dès qu'il est au sol et libre, même abîmé : il ne se sauve pas d'une chute |
| Partie finie | tout de suite ; éliminé, à la partie suivante |

- **Vie intacte** : 0 %, et aucun coup ni prise, donné ou reçu, depuis le début de cette vie (`CombatService.isEngaged`). Bloqué ou
  contré, un coup compte pour les deux ; dans le vide, non.
- **Libre** (`CombatService.occupation`) : ni prise (des deux côtés), ni rebord, ni étourdissement, ni bouclier levé, ni coup,
  contre ou esquive en cours, ni objet en vol, le sien (il disparaîtrait) ou celui d'un autre (il serait esquivé).
- **Au sol** : vu par le serveur au ras d'un bloc depuis `GROUND_SETTLE` (0,1 s).
- **Rien à gagner** : vies et pourcentage ne changent pas, et l'invulnérabilité de réapparition garde sa fin d'origine. Sur son socle, une demande
  attend le sol : on ne s'y remet pas à l'abri. Pendant un
  chargement on ne peut pas être touché : il faut donc `MIN_TIME_IN_PLAY` (1,5 s) en jeu entre deux changements.
- **En attente d'un instant** (saut, coup dans le vide, objet en vol, délai de 1,5 s), une demande est rejugée à chaque image
  serveur : appliquée à la première occasion, ou retenue pour la prochaine apparition au premier coup donné ou reçu. Retenue,
  redevenir libre ne l'applique plus. Précisé le 2026-12-29 : un clic fait un instant trop tôt ne doit pas
  attendre toute une vie.
- Une demande qui attend se remplace, ou s'annule en demandant le personnage joué. Répétée ou inconnue, elle est ignorée.
- Le choix dure d'une vie et d'une partie à l'autre, tant que le joueur reste connecté ; `Novice` au début.
- État publié en attributs du `Player` : `CharacterPlayed`, `CharacterRequested` (absent sans demande), `CharacterHeld` (vrai
  si elle est retenue pour la prochaine apparition).

Interface (`Client.CharacterPicker`) :

- **Place** : à droite dans la barre du haut de Roblox (`ScreenInsets.TopbarSafeInsets`), que le combat, les vies, la liste des
  joueurs et de futurs contrôles tactiles n'occupent pas, encoche comprise. Sans place pour les noms, vignettes seules.
- **États** : joué, fond et liseré à la couleur du joueur ; demandé, liseré blanc qui bat et horloge ; disponible, éteint.
- **Explication** : une demande retenue montre 4 s sous son bouton « Prochaine vie », ou « Prochaine partie » si le joueur est
  éliminé, joue sa dernière vie ou que la partie est finie (`CharacterChoice.delayOf`). Pas dans le bouton : sous le nom il
  reste 56 points de large, et « Prochaine partie » n'y tiendrait qu'en dessous d'une taille lisible.
- **Commandes** : clic ou doigt sur un bouton (sur celui déjà demandé : annule) ; manette, `Select` pressé brièvement passe au suivant (tenu, il ouvre les bots, `docs/bots.md`), et revenir sur
  le personnage joué annule. Les boutons ne sont pas sélectionnables et la navigation de Roblox dans l'interface est coupée
  (`GuiNavigationEnabled`) : ouverte par `Select`, elle prendrait la croix et `R2` au combat.
- **Vignette** : des rectangles, sans image à publier (`Characters.Types.PortraitShape`, `Characters/<id>/Portrait.luau`). Un
  personnage sans la sienne reçoit un buste aux couleurs de son apparence (`CharacterRegistry.portrait`).

## Réseau

Le déplacement reste simulé par chaque client (issue #7). Le serveur est la référence des pourcentages, des vies et
de l'éjection appliquée.

Un seul `RemoteEvent`, `ReplicatedStorage.Combat` :

| Sens | Message | Contenu |
|---|---|---|
| client → serveur | `start` | emplacement du coup, regard (1 ou -1), place à l'appui (x, issue #135) |
| client → serveur | `end` | coup interrompu avant son terme (atterrissage, coup reçu) : ticks de récupération dus (0 : aucun), tick du coup à ce moment |
| client → serveur | `recovered` | rien : le bord a écourté la récupération d'une attaque aérienne, il est déjà libre |
| client → serveur | `hit` | modèle de la cible, index de la zone, numéro du coup (renvoyé avec `pause`, issue #105), place par rapport à la cible (x, y) et tick du coup (issue #146) |
| client → serveur | `shield` | `up` et sa réserve, `down` ou `break` (réserve vidée en le tenant) |
| client → serveur | `grab` | modèle de la cible attrapée, index de la zone |
| client → serveur | `pummel` | rien : petit coup du maintien, au tick où il porte |
| client → serveur | `mash` | rien : appui compté par le client tenu, ou sonné après une casse |
| client → serveur | `airdodge` | esquive aérienne lancée : dirigée (vrai) ou sur place |
| serveur → client | `counter` | à celui dont le contre a encaissé un coup : emplacement, regard, dégâts à rendre, ticks d'arrêt sur image (issue #75) |
| serveur → client | `rebound` | à celui dont l'attaque est annulée : modèle de l'adversaire (rien pour une fusée), pause, ticks de recul (0 : pause seule, ignorée si le coup annulé est déjà fini), vitesse, coup annulé (issue #97), et s'il remplace le coup que cette attaque vient de lui porter, le regard à reprendre (issue #135) |
| serveur → client | `objectCancelled` | au lanceur dont la fusée est annulée : emplacement, âge en ticks (issue #97) |
| serveur → client | `pause` | à l'attaquant, pour chaque coup porté : numéro du coup, ticks d'arrêt sur image (issue #105) |
| serveur → client | `launch` | force, angle du coup et côté, ticks d'arrêt sur image ; le client en tire vitesse, direction et étourdissement |
| serveur → client | `block` | poussée x, ticks de figement (cassé : ticks sonné), ticks d'arrêt sur image, réserve, casse |
| serveur → client | `hold` / `grabRefused` | au teneur : saisie confirmée (durée du maintien) ou refusée |
| serveur → client | `held` | à la cible : position x et y des pieds, regard, durée du maintien |
| serveur → client | `release` | à l'un ou l'autre : prise finie sans projection (poussée x, ticks sans contrôle) |
| client → serveur | `down` | mis à terre (issue #103) : sorte (`Crash`, `Stand`, `RollForward`, `RollBack`, `Attack`, `Tech`, `TechForward`, `TechBack`, `Free`), vrai sur le ventre |
| client → serveur | `ledge` | accroche (`Hang`) ou façon de quitter le rebord (`Climb`, `Roll`, `Attack`, `Jump`, `Drop`), bloc, côté |
| serveur → client | `ledgeRefused` | à celui qui s'est accroché à un rebord déjà tenu (annonces croisées) : bloc, côté |
| client → serveur | `explode` | l'un de ses objets explose : emplacement du coup, âge de l'objet (ticks), combattants pris dans la zone (issue #29), celui qu'il a percuté (rien contre le stage ; contrôlé à `CONTACT_TOLERANCE`, 2 studs, près) |

Déroulé : le client de l'attaquant simule son coup, cherche à chaque tick les cibles que recouvrent ses zones (là où
il les voit), se fige tout de suite (arrêt sur image) et envoie `hit`. Le serveur valide, ajoute les dégâts, calcule
l'éjection avec **son** pourcentage et le poids de la cible, et la fait appliquer : `launch` au client d'un joueur
touché (c'est sa simulation qui l'applique), ou directement à la simulation du mannequin.

Ce que le serveur contrôle (`HitValidation`, `CombatService`) :

- `start` : le coup existe dans le kit ; le coup précédent a pu se terminer (sa durée, ou sa fin
  annoncée et sa récupération pour un coup aérien écourté, à `START_TOLERANCE_TICKS` près), sauf un Direct tout juste parti qui n'a rien
  touché, remplacé par un smash ; le regard vaut 1 ou -1 ; l'attaquant est en jeu.
- `end` : la récupération annoncée est bornée à celle du coup (`HitValidation.landingLag`) ; la première annonce compte.
- `hit` : un coup est en cours (pas un coup aérien annoncé fini) ; la zone existe ; l'heure du serveur tombe dans la
  fenêtre de la zone, arrêts sur image accordés déduits, à `WINDOW_TOLERANCE_TICKS`
  (12 ticks, 0,2 s) près ; la cible est à portée : la zone,
  placée du côté du regard annoncé, à toute place qu'elle a eue dans cette tolérance (issue #164), et agrandie de `RANGE_TOLERANCE` (8 studs), recouvre une de ses boîtes là où le serveur
  la voit, depuis là où il voit l'attaquant ou, plus loin, de la part de son élan et de l'avance du coup qu'il n'a pas encore vue (`unseenAdvance`, issues #128 et #135) ; sa boîte d'il y a 4, 8 et 12 ticks compte aussi (issue #133) ; la cible est en jeu, a encore une vie, n'est ni invulnérable ni déjà touchée par ce coup ; la partie
  n'est pas finie.
- `shield` levé : voir « Bouclier » (`HitValidation.checkShield`) ; sur une cible au bouclier levé, `hit` donne un coup
  bloqué au lieu de dégâts et d'éjection.
- Usure : le serveur numérote chaque départ accepté et tient la file des coups portés ; aucun message n'en parle (« Usure des
  coups »).
- `grab`, `pummel`, `mash`, projections, roulade, `airdodge`, cible intangible : voir « Prises » et « Esquives ».
- Départ d'un contre, coup contré, riposte : voir « Contre ».
- Chaque argument est contrôlé en type ; une annonce refusée est ignorée (et écrite dans la console par la sonde).

L'apparition a le sien, `ReplicatedStorage.FighterDriven` (client → serveur : prêt à jouer, puis le modèle qu'il pilote à chaque
apparition, puis ce modèle et `left` quand il quitte son socle ; `docs/stage-camera.md`). Le choix du personnage aussi, `ReplicatedStorage.CharacterChoice` (client → serveur, l'identifiant demandé ; section « Choix du
personnage »).

Les effets visuels ont leurs propres messages (`Effects`, `MotionEffects` : `docs/effects.md`).

Attributs écrits par le serveur sur le modèle d'un combattant, pour les autres clients : `CharacterId`,
`CombatantId` (son entrée dans `MatchState`),
`CombatMove` (`numéro:emplacement` ; aussi `numéro:Pummel` et
`numéro:AirDodge`), `CombatStun` (`numéro:ticks:regard`, issue #130), `CombatFreeze` (`numéro:ticks`, issue #81 : arrêt sur image de celui qui porte
ou reçoit un coup, écrit avant `CombatStun`, qui le compte ; lu par les personnages dessinés, et par le Novice quand il reçoit), `CombatShield` (`numéro:up:réserve:figement` ou `numéro:break:fin:sonné`, issue #146) et
`CombatGrab` (`numéro:Hold` ou `numéro:Held`), `CombatLanding` (`numéro:ticks`, issue #96 : récupération due par un coup que
l'atterrissage interrompt, écrite avant de vider `CombatMove`, 0 si le bord l'écourte) et `CombatLedge` (`numéro:sorte:ticks:bloc:côté`, section « Accroche au
rebord »). Spéciaux (issue #29) : `CombatExplosion` (`numéro:emplacement:x:y`) sur le lanceur quand l'un de ses objets
explose, `CombatObjectCancelled` (`numéro:emplacement:âge`) quand une attaque l'annule. Issue #97 : `CombatRebound`
(`numéro:pause:ticks`), vidé si un coup reçu ou une saisie l'interrompt. Issue #103 : `CombatDown` (`numéro:sorte:ventre`). Issue #48 : `CombatHelpless` (booléen, absent hors chute impuissante) : le client annonce l'entrée et la sortie
(`helpless`, vrai/faux, refusée vraie accroché ou dans une prise), le serveur l'efface aussi à l'accroche d'un rebord,
sur un coup reçu, à la réapparition et au retrait du combattant ; `Client.PoseController` pose alors `Helpless` aux
autres combattants (après les poses de coup, de rebord et de prise).

**Limites restantes** (à lever avec l'autorité serveur du déplacement, issue #7) :

- Le serveur ne sait pas si l'attaquant est au sol ou en l'air : il ne refuse pas un coup aérien annoncé au sol.
- Les tolérances sont larges : un client modifié peut toucher jusqu'à 8 studs plus loin et 0,2 s hors fenêtre. Avec un coup qui avance, le serveur ajoute la part de l'avance qu'il n'a pas encore vue depuis la
  place au départ du coup : rien pour un attaquant à jour, ni pour un attaquant immobile (moins de 0,5 stud vu) ou vu trop en retard pour
  18 ticks de réseau. Reste un client modifié qui bouge à peine au début d'une Ruée : il gagne ce qu'un vrai joueur en retard aurait parcouru.
- Le serveur ne sait pas si l'attaquant court : il ne refuse pas une Ruée annoncée à l'arrêt.
- Place annoncée à l'appui (issue #135) : un client modifié qui court vraiment peut la dire plus loin qu'il n'est, jusqu'à 18 ticks de course. Il
  gagne au plus la différence avec son vrai retard (3 à 5 studs en Studio) ; à l'arrêt, rien.
- Départ arrivé en retard (issue #135) : un client modifié qui gonfle son ping peut faire croiser un coup qu'il vient de recevoir, dans les 7 ticks et tant
  que dure la pause. Il lui faut une attaque prête à frapper aussitôt (Direct), et il recule comme l'autre.
- Attaques qui se croisent : le recul arrive après un aller-retour, le coup continue de se jouer entre-temps. Si l'annonce d'une
  attaque arrive après le coup adverse, il est repris si elle est partie avant (issue #135) : la cible voit un bref impact, puis son recul. Un coup porté ou une explosion que le serveur refuse pour cette raison a
  déjà montré son éclat chez son auteur. Un client modifié peut ignorer son recul, pas frapper ni se protéger pendant.
- La cible applique elle-même son éjection : un client modifié peut l'ignorer. Son pourcentage et ses vies restent
  ceux du serveur. Même chose pour un coup bloqué et l'étourdissement d'une casse ; le serveur, lui, refuse le
  bouclier tant que dure la casse.
- Le serveur ne sait pas si le défenseur est au sol : il ne refuse pas un bouclier annoncé en l'air.
- Un bouclier levé juste avant qu'un coup arrive peut, avec la latence, être annoncé après lui : le coup touche.
- Baisse du bouclier : le serveur ne la contrôle pas (un saut en dispense, il ne sait pas lequel des deux). Un client modifié peut la sauter.
- L'attaquant se fige avant la réponse du serveur : un coup refusé laisse quelques ticks d'arrêt sur image sans effet.
- La détection se fait sur les positions vues par l'attaquant : avec de la latence, un coup peut toucher une cible
  qui, de son point de vue, était déjà partie.
- Le serveur ne sait pas si la cible d'une saisie est au sol : une cible en l'air, basse, peut être saisie ; ni si un
  client est en l'air quand il annonce une esquive aérienne (d'où l'écart minimal entre deux esquives). Un client
  modifié peut rester intangible au plus 24 ticks sur 37 en enchaînant des esquives aériennes annoncées.
- La fenêtre intangible commence à l'arrivée de l'annonce : avec de la latence, le serveur la voit un peu après le
  client qui esquive ; un coup arrivé juste au début de l'esquive peut toucher.
- La cible tenue est placée d'après la position du teneur vue par le serveur au moment de la saisie : une saisie
  en glissant (depuis une course) peut placer la cible à une fraction de stud de là où le teneur s'est arrêté chez
  lui.
- Le serveur ne sait pas qui est au sol ni en chute impuissante (issue #7) : il n'empêche pas un client modifié de
  relancer le coil sans attendre le sol (seul l'écart minimal entre deux coups compte). Le déplacement restant
  simulé par le client, cela ne lui donne rien qu'il n'ait déjà.
- Explosions : le serveur place l'objet d'après la position du lanceur à l'annonce du coup, pas au départ de l'objet
  (quelques ticks plus tard) ; un client modifié peut faire exploser une fusée plus tôt sur son trajet (jamais plus
  tard), ou ne pas signaler un adversaire touché. Le poseur d'une bombe, lui, est jugé par le serveur même s'il ne
  se signale pas.

## Animations des coups

Issue #12, lot 2, coups au sol refaits à l'issue #128 : les 14 attaques du Novice ont chacune une suite de **poses clés en données**
(`Characters/Novice/MoveAnimations.luau`). La pose affichée ne dépend que du **tick du coup** : l'image de frappe tombe au
tick près sur la fenêtre active, l'arrêt sur image la fige, et les autres clients la rejouent d'après
`CombatMove`, sans piste à publier.

**Format** (`Types.MoveAnimation`) : `legs` (`"ground"` : pieds placés par rapport au sol, `"air"` : angles libres), `keys`
(`at` : tick du coup, 1 = premier ; `pose` ; `ease` : façon d'y arriver, `smooth` par défaut), `enter` et `leave` (ticks de fondu en entrée et en sortie, 3 et 6 par défaut),
`cases` (variantes choisies par les circonstances, voir « Gestes des états » : un coup utilisable partout a ainsi son geste en
l'air, aux mêmes ticks ; décoller ou atterrir pendant le coup passe de l'un à l'autre par un fondu).

**Poses de profil** (`Shared.Combat.BodyPose`, liste des clés en tête du module) : les angles sont ceux qu'on voit à la
caméra, pas ceux des articulations. `ra = 90` tend le bras droit devant, que le buste soit droit ou couché ; `lean = 40`
penche le buste de 40° même si le bassin est incliné. Au sol, `rf`, `rh`, `rp` placent le pied droit, le genou en découle.

**Écrire un coup :**

- **Les pieds d'abord** (issue #144) : choisir le pied d'appui et ne plus changer son `rf` ou son `lf`. Talon qui décolle : `onToe(pointe, angle)`
  (`MoveAnimations.luau`) garde la pointe fixe. Pour déplacer un pied, le lever (`rh`, `lh`), puis le poser. `Footing.spec` échoue sinon.
- Une pose clé au dernier tick de préparation (l'armé), une au tick `startup + 1` (la frappe) : rien entre les deux, la frappe
  est sèche. Au plus une image de passage avant un smash. Un test exige la seconde et une dernière clé sur la durée du coup :
  **changer les durées d'un coup demande de recaler ses poses clés**.
- **Le corps ne tourne pas de plus de 90° d'une image à la suivante** (test) : au-delà, on voit deux poses sans lien et pas un
  élan. Un coup qui se retourne commence sa rotation pendant l'armé (Percée : couché sur le dos dès sa seule image de préparation) ; une
  grande vrille prend une image de passage (Ruée, Attaque de remontée, Grand balayage). L'attaque de remontée fait un tour entier en vingt images ; la projection
  arrière, un tour en quatorze, à vitesse constante (`linear`).
- L'armé recule à l'opposé du coup et le bassin, le buste et les appuis bougent avec le membre. La frappe tient
  quelques ticks après la fenêtre, puis le retour dépasse la garde (`REBOUND`) avant de s'y poser.
- Un geste qui fait un tour finit sur un multiple de 360 (`spin`, `roll`) : les angles sont interpolés tels quels.

**Le moteur** (`Client.PoseController`) : le coup tient tout le corps, puis rend la main à l'animation de fond pendant ses
derniers ticks. À chaque changement d'occupation (début, fin, atterrissage, coup reçu), le corps part de la dernière image
affichée et rejoint la nouvelle en quelques ticks : ni la course, ni le saut en cours, ni une interruption ne font de saut.
Près du sol, un coup aérien qui descend sous les pieds (Talon plongeant, 1,5 stud) pose son pied sur le bloc au lieu d'y
entrer : le corps est relevé d'autant (`MoveAnimation.aboveGround`), d'après sa hauteur à l'image dessinée. Elle se lit au
`RenderStep` : à cadence basse, plusieurs pas de simulation séparent deux images, et la physique y fait descendre la racine jusque
sous le sol.

**Le corps et sa zone à la même image** (issue #163). La simulation avance au `RenderStep` ; le corps prend sa pose juste après
(`Input + 2`), avant que l'image soit dessinée. Il montre donc le tick qui est jugé, comme la zone affichée et comme le Chud.

- **`Transform` ne suffit pas** : le moteur ne l'applique aux pièces qu'à la physique, après le dessin. Écrit au `RenderStep`, il ne
  se voit pas. Le `C0` d'un `Motor6D`, lui, est suivi aussitôt. `Client.PosedJoints` pose donc l'image par `C0`, en retirant le
  `Transform` encore en place ; à `PreSimulation`, après l'`Animator`, l'image passe dans `Transform` et `C0` reprend sa place.
  Ce que l'`Animator` a écrit attend dessous : c'est de là que part l'image suivante, jamais de la pose elle-même.
- **D'où les `Motor6D`** (`Server.RigBuilder`), alors que Roblox donne des `AnimationConstraint` : essayé en jeu, rien ne bouge
  une `AnimationConstraint` avant la physique (ni `Transform`, ni ses attaches, ni `Enabled`). Couper `IsKinematic` et placer les
  15 pièces marche, mais coûte environ 1 ms par corps et par image ; `C0`, 0,04 ms.
- **Ordre** : teneur, puis personnages dessinés (`Input + 3`), puis cibles tenues (`Input + 4`). Un corps dessiné lit le geste de
  son teneur, une proie pendue l'hameçon du sien : tous à la même image.
- **`Transform` relu n'est jamais exactement ce qu'on a écrit** (arrondi du moteur) : pour savoir si l'`Animator` a réécrit une
  articulation, comparer à la valeur relue.

**Zone et membre affichés**, mesurés en jeu (Studio, 2026-12-31, zones de l'issue #164), à chaque image de chaque fenêtre de frappe, au dernier `RenderStep` : distance du
centre de chaque zone à la pièce affichée la plus proche, en studs.

| Coups | Pire écart |
|---|---|
| Novice : Direct, Coup d'élan, Balayage, Ruée, trois smashes, Saisie, Toupie, Fauchée, Attaque de relevé | 0,00 |
| Novice : Percée ; Ruade ; Talon plongeant | 0,35 à la première image ; 0,32 ; 0,22 |
| Chud : Coup de souris, Fil de souris, trois smashes, Chaise tournante | 0,00 |
| Chud : Charbon | 0,04 |

Avant l'issue #163, le corps du Novice avait une image de retard : 2,2 studs au Direct, 3,1 à la Frappe lourde. Ce qui reste en l'air vient de deux choses que la zone ne
suit pas : le corps qui sort encore du saut, et celui qu'on relève au ras du sol. Montant : non relevé en jeu.

Plus grand écart d'une pièce à sa place calculée, avant puis après : 5,5 et 0,00 stud pour
le joueur (hors corps relevé près du sol, voulu) ; 3,3 et 0,16 pour le mannequin ; 0,08 après pour un second joueur (test à deux
clients) ; 3,3 et 0,00 pour une cible projetée. Pause à l'impact : corps immobile. Repos, départ, saut, chute : le corps de l'`Animator`,
à 0,000 près. Proie pendue à l'hameçon du Chud : 0,000.

**Le geste de chaque coup**, choisi parmi ceux de 12 personnages de référence (relevé et planches sur le poste,
`references/novice/releve-attaques.md`), et ce que le corps couvre de la zone, au pire tick de la fenêtre active. « Centre » :
distance du centre de la zone au membre le plus proche (0 : dedans) ; « bord » : ce qui manque pour atteindre le bout de la
zone. En studs, avant → après (`lune run tools/preview-moves.luau`) :

| Coup | Geste | Centre | Bord |
|---|---|---|---|
| Direct | Direct du droit en fente : le pied avant se pose loin, la pointe du pied arrière ne bouge pas | 0,13 | 0,88 |
| Coup d'élan | Un petit pas du pied gauche, qui reste planté, genou droit contre la poitrine, puis coup de pied haut, buste couché en arrière | 0,37 | 0,90 |
| Montant | Ramassé au sol, uppercut droit qui part de devant lui, l'arrache du sol et finit au-dessus de la tête ; il retombe à sa place | 0 | 1,42 |
| Balayage | Assis sur le talon gauche, planté ; la jambe droite passe sous lui et file au ras du sol | 0,21 | 0,88 |
| Ruée | Glissade sur la hanche, jambe droite devant, l'autre repliée, une main qui traîne, tenue 21 images | 0 | dépasse de 0,43 |
| Frappe lourde | Assis sur la jambe arrière, le poing droit loin dans le dos, le gauche qui vise ; un pas court du gauche, et tout se déroule, l'épaule droite devant, le poing un peu montant puis plongeant ; le pied arrière décolle, puis tout revient sur lui | 0 | 1,20 |
| Coup de bélier | Accroupi, bras derrière ; les poings passent derrière la tête puis au-dessus et devant, le corps décolle ; il retombe plié en deux et y reste | 0 | 1,99 |
| Grand balayage | Jeté sur les mains, posées là où il était, les deux jambes partent devant ; tout le corps tourne autour des mains, puis se détend derrière | 0,54 | 1,71 |
| Toupie | Coup de pied de haie tenu 34 images : jambe droite devant et vers le bas, gauche ouverte derrière. L'ancienne vrille n'aurait montré sa jambe qu'une image sur deux | 0 | 0,56 |
| Fauchée | Il se jette pieds devant, couché en arrière, et fauche en ciseaux : la droite de haut en bas, puis la gauche | 0 | 1,61 |
| Ruade | Genoux contre le ventre, devant lui, puis les deux pieds loin derrière, corps à plat, tenus | 0 | 1,84 |
| Percée | Renversé sur sa trajectoire, le pied droit part de devant lui et passe au-dessus en 10 images, le corps suit et finit son tour | 0,19 | 1,58 |
| Talon plongeant | Couché en arrière derrière ses talons, il martèle d'une jambe tendue pendant que l'autre se replie, genou haut ; elles s'inversent à chaque appui, toutes les 3 images. Bras écartés | 0,36 | 2,14 |
| Attaque de remontée | Mains au sol, au même endroit de la 4e à la 12e image, tête en bas, les deux pieds passent par-dessus et partent devant ; un tour complet le remet debout | 0,43 | 1,35 |
| Attaque de relevé | Accroupi, il se jette en arrière la tête la première, en planche sur ses talons ; ramassé, il bondit tête en avant, les pieds quittent le sol, et retombe en garde. Il ne se retourne pas | 0 | 0,42 |
| Saisie | Bras armés aux hanches, puis jetés devant ; il se redresse aussitôt | 0,08 | 0,64 |
| Projection arrière | Il passe sous la cible, l'arrache du sol et tourne deux fois et demie, elle à l'horizontale au bout de ses bras, puis la hisse et la lâche dans son dos | 0 à 0,70 (corps de la cible ; 1,72 à l'image 28) | |

Une seule valeur pour les coups refaits à l'issue #128, dont les zones ont changé (`preview-moves.luau` donne le détail). Un bras fait 1,8 stud, une jambe 2. La référence comble cet écart en grossissant le membre qui frappe et en faisant plonger le corps. Ici, le bassin n'avance
(`px`) que de ce que permettent des pieds plantés : 1,1 stud en fente, 1,45 quand le pied arrière décolle (Frappe lourde). Le membre s'allonge (`rax`, `lax`, `rlx`, `llx`, 0,45 stud
au plus : au-delà, le coude s'ouvre à l'écran). Boîtes touchées et zones de coup suivent ce corps (« Boîtes touchées », « Zones posées sur les membres »).

**Fusée** (lot 3, 2026-12-29), d'après le tir chargé de Samus et le laser de Fox : il hisse le lance-fusée (tick 4), se laisse
tomber en fente basse en l'abattant sur l'épaule (9), vise (12 à 14), tire (15) ; le tube recule à plat pendant que la fusée en
sort, puis le buste part en arrière, la bouche se lève et le pied avant décolle (20), et il redescend le tube à la hanche (30). En
l'air, même buste, les jambes partent devant. L'ancienne pose n'avait pas de tube : deux bras tendus dans le vide, et des jambes
posées sur le nouveau repos, dont elle ne reprenait que les hanches.

| Mesure (studs) | Avant | Après |
|---|---|---|
| Pied avant, pendant la mise en joue | glisse de 1,16 vers l'arrière, 0,31 sous le sol | posé (au plus 0,05 sous le sol) |
| Pied arrière au tir | 0,43 au-dessus du sol | posé |
| Axe du tube et axe de la fusée au tir | pas de tube ; mains à 2,9 et 3,0, fusée à 3,4 | 3,41 et 3,40 |
| Fusée sortie du tube | sans objet | 3 ticks après le départ |

La hauteur de la fusée (3,4) est celle d'une épaule debout ; un tube posé dessus serait à 4,4. C'est la fente basse qui l'y amène :
**changer `projectile.y` ou `spawnTick` demande de recaler ses poses** (test « l'objet part dans l'axe du tube »).

**Mesuré en jeu** (2026-12-29, Studio à deux joueurs, 97 s de scénario) : l'image affichée d'un coup du joueur local est celle
des poses clés à 0,04° près, les 14 coups, des deux côtés ; pendant l'arrêt sur image elle ne bouge pas. Chez
l'autre joueur, les ticks défilent dans l'ordre, avec 100 ms de latence aussi, et un coup interrompu ne reprend pas. Calcul d'une
pose : 10 à 15 µs.

### Gestes des états

Issue #12, lot 3. Un état de combat sans coup (coup reçu, bouclier, prise, esquive, rebord, chute impuissante) a son geste dans
`Characters.<id>.animations`, clé : nom d'état de `Fighter.States`. **Même format que les coups**, plus :

| Champ | Rôle |
|---|---|
| `cases` | Variantes : la première dont toutes les circonstances (`needs`) sont réunies. `air` : pas au sol ; `heavy` : coup qui met à terre (`EjectionConfig.KNOCKDOWN_FORCE`) ; `prone` : couché sur le ventre ; `backward` : roulade au sol ou rattrapage vers l'arrière ; `upward` : envoyé vers le haut ; `turned` : roulade commencée en se retournant |
| `rise` (pose clé) | Hauteur (studs) du corps au-dessus du sol pour un geste à `contact` : le rebond de l'écrasement |
| `fall` | Geste vers lequel il bascule une fois l'étourdissement fini (`Downed.topple`) : la vrille d'un envoi vers le haut |
| `loop` | Geste sans fin : après la dernière pose clé, il reprend à ce tick, sur la même image (test) |
| `stretch` | S'étire sur la durée réelle de l'état (la remontée dure 30 ticks, 20 avant l'attaque) |
| `victim` | Geste de la cible tenue pendant celui-ci, aux mêmes ticks |
| `whole` | Tête et mains respectent aussi le sol (corps qui culbute) |
| `contact` | Toutes les pièces du corps comptent (issue #103). `clear` : aucune n'entre dans le sol ; `laid` : en plus, la plus basse y repose |
| `before` | Poses décrites selon le regard d'avant le demi-tour : au départ pour la roulade avant, quand la cible part pour la projection arrière |
| `leave` | Ticks que met le corps à quitter le geste quand rien ne le remplace |

`Shared.Combat.Gesture` lit la simulation du joueur local ; pour les autres, `Client.PoseController` refait la même lecture
d'après les annonces existantes. **Un personnage sans `animations` garde ses `poses`**, à l'identique (le Chud).

| État | Geste | D'après |
|---|---|---|
| Petit coup | Le buste claque (−28°), les pieds restent, retour en garde | `Damaged 1` et `3` |
| Gros coup | Le corps se casse à 56° ou plus, puis culbute : en arrière, vrille debout vers le haut | `Damaged 2`, `Damage Fly X`, `Damage Fly Top` |
| Écrasement, allongé | À plat, il rebondit bras et jambes à la traîne, retombe, puis immobile ; il respire. Dos : genou levé, pieds devant. Ventre : tête et bras devant | `Down Bounce`, `Stun Land U` |
| Relevé, roulades au sol, attaque | Assis ou à quatre pattes, accroupi, debout ; boule ; attaque : assis ou à genoux, puis accroupi sur ses pieds, et deux coups de tête | `Down Stand`, `Down Forward`, `Down Back`, `Down Attack` |
| Rattrapages | Appui renversé sur les mains ; ou boule | `Tech`, `Tech F`, `Tech B` |
| Bouclier | Ramassé derrière les avant-bras, il respire ; un coup bloqué le repousse | `Shield On` |
| Recul d'une attaque annulée | Renversé sur le talon, tassé poings devant pendant la glisse, relevé ; attend sur sa première image pendant la pause | `Clang Recoil` |
| Casse | Soulevé bras en croix, retombé, titube jusqu'à la fin | `Shield Break` |
| Roulades | Boule ; l'avant finit par une volte-face | `Roll F`, `Roll B` |
| Esquive aérienne | Vrille ramassée, rouverte quand il redevient vulnérable (tick 28) | geste original (absent des modèles) |
| Prise | Soulevée par le col, elle se débat ; genou dans le ventre ; jetée à bout de bras, ou basculée par-dessus lui | `Catch`, `Throw F`, `Throw B` |
| Gravity coil | Ramassé, puis étiré sous le ressort ; ensuite assis dans le vide, il se balance | `Fall Special` |
| Bombe | Portée à deux mains, posée là où l'objet apparaît | geste original |
| Rebord | Pendu à bout de bras ; traction, genou sur le dessus ; roulade ; saut | `Cliff Wait`, `Cliff Climb`, `Cliff Escape` |

**Prises, à deux corps :** la simulation ne déplace pas la cible avant son départ ; c'est son corps (`px`, `py`) qui suit les mains.
Le client trouve le teneur d'une cible par sa place (le plus proche de `holdDistance` devant lui, à `DrawnConfig.HOOK_REACH` au plus) et lit le geste
au même tick. La prise l'y met d'un coup, et les autres ne le voient que jusqu'à 0,4 s plus tard (mesuré, avec ou sans vitesse donnée au corps) : elle
est dessinée à cette place sans attendre (`apart`). Avant, elle restait debout à 4 studs pendant que le lanceur projetait dans le vide. Main à cible :
0,08 stud au plus dès le deuxième tick, 0,38 pendant la projection arrière. Pour qu'elles tournent ensemble, le geste de la cible prend le lanceur pour centre
(`cf` = `holdDistance`) et les mêmes tours (`spin`). Projetée en arrière, elle reste dans ses mains pendant l'arrêt
sur image, puis part de là (`leave` du geste `victim`).

**Ce que l'autre joueur voit**, sans annonce nouvelle :

- Le côté d'un coup reçu est annoncé avec l'étourdissement (issue #130). S'il monte tout droit, le geste change une fois le corps à 0,6 stud de
  sa place.
- Le corps d'un autre joueur part une dizaine de ticks après l'annonce de son étourdissement : le geste reste sur l'impact
  jusqu'à ce départ (`CombatFreeze` dit la durée de l'arrêt sur image), sinon la culbute se jouait surtout au sol.
- Un bouclier levé annoncé avec un figement est un coup bloqué ; son geste s'étire sur ce figement.
- Une saisie réussie n'annonce pas la fin de son coup : l'annonce la plus récente l'emporte, sinon la fin de la saisie cachait le
  maintien pendant 28 ticks.
- Réceptions, bouclier baissé et prise lâchée se déduisent de la fin de ce qui précédait.
- L'arrêt sur image de l'attaquant est annoncé (`CombatFreeze`) : son geste s'y fige, une fois par coup d'un coup multiple (`readFreeze`,
  issue #78). Sans cela, le Talon plongeant aurait fini de se jouer 48 ticks avant de cesser de frapper.

**Mesuré en jeu** (2026-12-29, Studio à deux joueurs, 38 gestes, des deux côtés pour les coups, roulades et projections) : pour
le joueur local, l'image affichée est celle des poses clés à 0,04° près. Chez l'autre joueur, sens et force justes pour les neuf
coups reçus ; casse à 0,2° près ; mains à la cible tenue, 0,06 stud au plus dans les deux vues ; ressort du coil visible pendant
toute la chute impuissante. Captures des deux fenêtres comparées aux planches : mêmes poses. Après un appui bref, Novice et Chud
sont revenus à leur attente en 200 à 300 ms. Non vérifié : la fusée et son tube chez l'autre joueur à 60 images par seconde (une
fenêtre en arrière-plan n'en dessine que 15), la manette, une vraie latence.

**Voir sans Studio** : `tools/preview-states.luau` joue des scènes (`tools/preview-scenes.luau`) avec la vraie simulation et le
vrai `PoseController`, vue du joueur ou de l'adversaire (`remote`) ; `STATES_CHARACTER=Chud` change de personnage. Images :
`preview_novice.py` (`NOVICE_PARTS=scenes`), montage : `tools/preview-states-montage.py`. « Avant » : le même outil lancé dans une
copie de l'ancienne arborescence.

### Accessoires tenus

Un coup peut porter un accessoire (`prop`, nom dans `Shared.Combat.Props`) : une liste de pièces (cylindre, boule, bloc) dans
un repère dont `x` pointe vers la bouche, la pièce du corps qui le tient (`limb`), sa place dans la main (`grip`), et les ticks
qu'il met à grandir puis à disparaître. `from` et `to` bornent une pièce : le nez de la fusée chargée se voit jusqu'au tick 14,
les flammes de la bouche et de l'arrière à partir du tick 15.

`Client.PropDisplay` soude ces pièces à la main (sans masse ni collision) ; `Client.PoseController` lui donne le tick de la pose,
pour le joueur local comme pour les autres, et le range dès que le coup finit ou s'interrompt. La somme `ra + rel + rwr` d'une
pose donne l'inclinaison de l'accessoire : 90 à l'horizontale, plus : bouche en l'air.

- Une boule (`Ball`) de Roblox prend son plus petit côté : une flamme allongée se fait en cylindre.
- Tourné à droite, le tube passe devant le bas du visage ; à gauche, derrière la tête. Rien n'est inversé : comme pour tous
  les coups, le corps pivote et la caméra voit son autre côté.

**Voir sans Studio** : `tools/preview-moves.luau` exporte les coups avant et après (le kit d'avant se tire de `git show`) avec
leurs zones, `tools/blender/preview_novice.py` rend les images (`NOVICE_PARTS=keys` pour les seules planches, `moves,duel` pour
tout, `NOVICE_VIEW=480,13,3.3`, à donner aussi au montage ; 15 studs pour un objet lancé), `tools/preview-moves-montage.py` monte planches, silhouettes, vidéos et enchaînement.

## Poses provisoires

Un coup sans `animation` (ceux du Chud) porte une seule pose : rotations d'articulations en degrés
(`x` positif lève un membre vers l'avant, négatif vers l'arrière), suivies pour certaines d'un décalage en studs.
`Characters.<id>.poses` porte celles des états sans coup (`Tumble`, `Stunned`, bouclier, prises, rebord...), montrées par un
personnage qui n'a pas de geste pour cet état. Celles du Novice ne servent plus qu'au Chud, qui en part.

`Client.PoseController` les pose sur les 15 `Motor6D` du rig, par-dessus l'`Animator` (`Client.PosedJoints`) : les articulations
de la pose sont tournées vers elle, les autres gardent l'animation de fond (repos pour un coup au sol, chute pour un coup aérien). La pose se met en
place pendant la préparation, tient pendant la fenêtre active et se défait pendant la récupération.

Chaque client joue les poses de tous les combattants : celles du joueur local d'après sa simulation, celles des
autres d'après `CombatMove` et `CombatStun`, minutées sur son horloge à la réception.

## Outils de test (Studio seulement)

| Outil | Usage |
|---|---|
| Mannequin | Simulé par le serveur avec `Fighter.step`, sans entrées ; même corps articulé que les joueurs depuis l'issue #103 : il encaisse, est éjecté, sort des limites, réapparaît ; saisi, il reste tenu toute la durée du maintien (il ne matraque pas) |
| `T`, `Y`, `U` | Téléporter le mannequin sous la souris, le retirer ou le remettre, faire défiler son pourcentage (0, 50, 100, 150 %) |
| `G` | Le mannequin tient son bouclier (il le relève dès qu'il peut) ou le relâche |
| `F` | Fait défiler ce que le mannequin fait de lui-même (attribut `DebugBehavior`, issue #29) : rien ; toutes les 1,5 s vers le joueur le plus proche, `attack` (un Coup d'élan) ou `projectile` (son spécial neutre, issue #75) ; `counter` (il joue le Chud et contre sans arrêt, blanc pendant sa fenêtre) ; en réponse à chaque coup au sol du joueur, au moment qu'il faut pour que les deux se croisent (issue #97), `mirror` (le même coup ; Coup d'élan contre une Ruée) ou `jab` (un Direct) |
| `B` | Fait défiler où le mannequin se décale pendant la pause d'un coup reçu (attribut `DebugNudge`, issue #105) : nulle part, `up`, `down`, `toward` (vers l'attaquant), `away` |
| `N` | Fait défiler comment le mannequin quitte le sol une fois mis à terre (attribut `DebugRecovery`, issue #103) : rien (relevé seul après 180 ticks), `stand`, `forward`, `back`, `attack`, `tech`, `techforward`, `techback` |
| `C` | Jouer le personnage suivant (Chud, Novice), sans les règles des boutons (« Choix du personnage ») : réapparition immédiate sans perdre de vie, pourcentage gardé ; prise, rebord, contre et coup en cours oubliés (issue #75) |
| `H` | Afficher ou cacher les boîtes de chaque combattant, posées sur son corps (vertes, bleues s'il est invulnérable, ou pour le joueur local intangible pendant une esquive ou une riposte ; jaune pendant la fenêtre de son contre) et les zones actives du coup local (rouges, saisie comprise à la portée en vigueur) |
| Attributs du mannequin (DataModel **Server**) | `PlanePosition` (Vector2, centre du corps), `Enabled`, `DebugPercent`, `Participant`, `DebugShield`, `DebugBehavior`, `DebugRecovery`, `DebugNudge` |
| Attribut `CombatProbe` de `Workspace` (Server) | Vrai : coups portés reçus, validés, refusés ou ignorés (cible invulnérable, partie finie), coups bloqués, boucliers refusés, saisies, petits coups, matraquage, fins de prise, esquives refusées et relevé d'éjection dans la console ; pour chaque coup appliqué, son usure (`usure × 0.75 (13.0 -> 10.0 points)`) |
| Attribut `TargetProbe` de `Workspace` (issue #45) | Vrai : à chaque tick où un coup du joueur local a une zone active, le client écrit sa position, les zones placées et chaque autre combattant, là où il le voit, gardé comme cible ou écarté avec la raison (invulnérable à la réapparition, esquive ou rebord intangible, partie pas en cours), et le nombre de coups portés. Écrit côté Server, l'attribut se réplique aux clients |

- `Participant` vrai (par défaut) : le mannequin compte dans la partie, avec 3 vies. Faux : il réapparaît sans fin et
  la partie se joue sans lui, pour enchaîner des mesures.
- Réécrire la même valeur dans un attribut ne déclenche rien : écrire `nil` puis la valeur.
- Sonde : `[éjection] Coup d'élan de … sur Mannequin à 50 % : 50.8 studs/s à 38°, étourdi 29 ticks, éloignement max
  19.0 studs (dx 19.0, dy 5.2), repos à +19.0 studs en 0.95 s`. Le relevé va de l'impact au repos au sol, ou à la
  sortie des limites. Le client écrit le même relevé pour le joueur local.

### Tester à deux joueurs, sans clic

Le mannequin a le corps d'un joueur et joue coups et gestes, vus comme ceux d'un combattant distant, mais sans réseau. Pour un vrai
combattant distant, lancer un test à deux clients par code, depuis `execute_luau` en mode Edit :
`game:GetService("StudioTestService"):ExecuteMultiplayerTestAsync(2, arguments)`, dans un `task.spawn` (l'appel rend la main à
la fin du test), résultat gardé dans `_G` et lu par un appel suivant.

- Deux scripts **temporaires, jamais commités**, dans `src/client` et `src/server` : Rojo les synchronise, les retirer ensuite.
  Le serveur lit `GetTestArgs`, donne un rôle à chaque joueur, rassemble les relevés et finit par `EndTest(rapport)`.
- Piloter un joueur tick par tick : remplacer `InputReader.read` (même instance de module que `MovementController` dans un
  script client) par une fonction qui rend les entrées voulues d'après `MovementController.getState()`. Répéter d'abord le
  scénario sous Lune avec `Fighter.step`.
- Comparer l'affichage : lire le `CFrame` des pièces au dernier `RenderStep`, ou `Transform` des `Motor6D` pendant `PostSimulation`.
- Les fenêtres des clients sont en arrière-plan : Studio n'y dessine qu'une image sur quatre environ (`RenderStep` à 15 Hz)
  alors que `PreSimulation` et `PostSimulation` restent à 60 Hz. Compter en ticks. Pour
  juger ce qui est dessiné (un pied dans le sol), lire au dernier `RenderStep` le `CFrame` des **pièces**, pas les `Transform` : ils
  portent encore l'image d'avant.
- **Latence simulée** : les fenêtres d'essai ne reprennent pas toujours les réglages de la fenêtre d'édition. Écrire `InboundNetworkMinDelayMs` et
  `OutboundNetworkMinDelayMs` (`settings().Network`) dans chaque client par `execute_luau` (les fenêtres sont dans `list_roblox_studios`), puis lire le ping du rapport.
- Regarder le rendu, pas seulement les mesures : `PrintWindow` (option 2) photographie les fenêtres « Place1 » des deux clients même
  en arrière-plan ; noter l'heure (`DateTime.now().UnixTimestampMillis`) au début de chaque geste pour retrouver ses images. Mettre
  l'attribut `HitboxDisplay` de `Workspace` à faux pour cacher les boîtes.

### Manette et doigt, sans matériel (issue #83)

- **Manette :** les boutons envoyés par le clavier simulé du MCP arrivent comme des touches de clavier et ne déclenchent aucune
  `InputAction` de manette. Ouvrir plutôt l'émulateur de contrôleur de Studio (`open_plugin`, `ControlsEmulator`) pendant le
  playtest : il branche une vraie `Gamepad1`, et ses boutons se cliquent par `user_mouse_input` avec son `plugin_gui_id`.
- **Doigt :** simulateur d'appareil sur un téléphone, le clic simulé devient un toucher. Viser un bouton par `instance_path` tombe trop
  à gauche de la largeur de l'encoche (62 px sur iPhone 16 Pro) : donner `x` et `y`, encoche ajoutée.

### Comparer des réglages en jeu

`Shared.CombatPresets` porte des groupes de préréglages : chaque groupe fait varier un réglage global
(`Types.Tuning`), et la lettre en cours est un attribut de `Workspace` écrit par le serveur (l'attribut du groupe,
par exemple `PausePreset`), donc valable pour tous. Un préréglage remplace un nombre, ou une table entière (les
réglages du bouclier). Le bandeau du haut de l'écran les affiche avec leur touche (`COMBAT_KEYS` de
`Client.Debug.PresetSwitcher`). `A` est le réglage en place ; une fois le choix fait, reporter la valeur dans
`CombatConfig.TUNING` ou `Shared.ShieldConfig` (ou dans les coups) et **retirer le groupe et sa touche**.

Spéciaux (issue #29) : trois groupes comparés en jeu (hauteur et flottement du gravity coil, vitesse de la fusée),
retirés le 2026-12-07 après le choix de l'utilisateur (A pour chacun ; section « Comparer des réglages en jeu (issue
#29) »). Il ne reste **aucun groupe** : le bandeau ne montre rien (sauf un groupe de mouvement actif,
`docs/movement.md`) et `Shared.CombatTuning` rend `CombatConfig.TUNING`. Un préréglage peut ne
remplacer que des champs d'une table (`special = { upRiseScale = 1.12 }`) : plusieurs groupes règlent ainsi chacun un
champ de la même table. Les facteurs de `Shared.SpecialConfig.SPECIAL` et de `Shared.DefenseConfig` (`rangeScale`,
`throwScale`, `rollIntangibleScale`, à 1) permettent à un futur préréglage de moduler les valeurs du kit sans le
recopier. `lune run tools/measure-combat.luau Novice groupe=B` mesure un préréglage d'un groupe déclaré avant de le
retenir.

Prises et esquives (issue #30) : deux groupes comparés en jeu, touches `V` (prises) et `N` (esquives), retirés le
2026-12-07 après le choix de l'utilisateur (prises A avec le maintien de B, esquives A) :

| Prises | A : équilibrée (retenue, sauf le maintien) | B : forte (maintien retenu) | C : faible |
|---|---|---|---|
| Portée de saisie (centre de la cible au plus loin) | × 1 (3,81 studs) | × 1,3 (4,62) | × 0,75 (3,13) |
| Maintien : base + par point de pourcentage, plafond | 60 + 1,2 / %, 300 | 90 + 1,8 / %, 420 | 40 + 0,8 / %, 200 |
| Maintien à 0 % / 100 % | 1,00 s / 3,00 s | 1,50 s / 4,50 s | 0,67 s / 2,00 s |
| Matraquage : ticks retirés par appui (au plus un tous les 4 ticks) | 6 | 4 | 8 |
| Éjection des projections | × 1 | × 1,25 | × 0,8 |

| Esquives | A : équilibrées (en place) | B : généreuses | C : strictes |
|---|---|---|---|
| Roulade : ticks intangibles (sur 30) | 14 | 19 | 9 |
| Esquive aérienne : ticks intangibles, durée (alors suivie d'une chute impuissante) | 24, 42 | 30, 48 | 16, 36 |
| Esquive aérienne : distance | 7 studs | 10 studs | 4,5 studs |

Esquives A retenues ; la chute impuissante a été retirée le même jour (esquive façon Ultimate, section « Esquives »).

Rebord (issue #22) : un groupe comparé en jeu, touche `V`, retiré le 2026-12-07 après le choix de l'utilisateur (A).
`lune run tools/measure-ledge.luau` mesurait les trois (il mesure les préréglages d'un groupe `ledge` s'il en est
redéclaré un).

| Rebord | A : équilibré (retenu) | B : généreux | C : strict |
|---|---|---|---|
| Portée de détection (dehors / dessus / dessous, studs) | 2,5 / 2,5 / 3,5 | 3,5 / 3,5 / 5 | 1,5 / 1,5 / 2,5 |
| Intangible aux accroches 1 à 4 (s) | 1,00 / 0,67 / 0,33 / 0 | 1,33 / 1,00 / 0,67 / 0,33 | 0,67 / 0,33 / 0 / 0 |
| Lâcher forcé | 5 s | 7 s | 3 s |
| Remontée (intangible) | 0,50 s (0,40) | 0,37 s (0,30) | 0,67 s (0,53) |
| Roulade de remontée (intangible) | 0,77 s, finit à 8 studs du bord (0,60) | 0,60 s, 9 studs (0,47) | 0,93 s, 7 studs (0,73) |
| Attaque de remontée : remontée + coup (intangible) | 0,33 + 0,50 s (0,40) | 0,23 + 0,50 s (0,30) | 0,47 + 0,50 s (0,50) |

Choix retenus, à garder en tête :

| Réglage | Retenu | Variantes comparées | Décision |
|---|---|---|---|
| Éjection, étourdissement, vol | règle de Super Smash Bros. sur Nintendo 64 (« Dégâts et éjection »), comparée en jeu | formule propre à ce jeu, × 0,8 (choisie le 2026-12-06, terme en dégâts du 2026-12-07) | 2026-12-30 |
| Pause à l'impact | 5 + dégâts infligés / 3 ticks, et la cible se décale (« Pause à l'impact ») ; ressenti non confirmé | durées propres à chaque coup (× 1 du 2026-12-06, aucun, × 2) ; même règle sans décalage | 2026-12-30 |
| Bouclier | règles de Super Smash Bros. sur Nintendo 64 (`Shared.ShieldConfig`, issue #146), sans comparaison | « équilibré » du 2026-12-06, « généreux », « fragile » | 2026-12-30 |
| Prises | portée, matraquage et projections de A ; maintien de B (1,5 s à 0 %, 4,5 s à 100 %) | B forte, C faible (tableau ci-dessus) | 2026-12-07 |
| Esquives | A (roulade intangible 14 ticks, esquive aérienne 24 ticks sur 7 studs), sans chute impuissante | B généreuses, C strictes | 2026-12-07 |
| Rebord | A « équilibré » (`Shared.LedgeConfig`) ; rebord tenu qui ne s'attrape pas (Melee/Brawl) | B généreux, C strict ; éjection de l'occupant (Ultimate) | 2026-12-07 |

## Mesures

`lune run tools/measure-combat.luau` rejoue la simulation : cible `Novice` au repos sur le sol, sans direction tenue,
attaquant tourné vers +X. À relancer après chaque réglage.

Éloignement maximal du point d'impact (studs), pourcentage avant le coup. Vitesses, étourdissement et seuils : « Mesures de l'éjection ».

| Coup | 0 % | 50 % | 100 % | 150 % |
|---|---|---|---|---|
| Direct | 1,1 | 2,1 | 3,6 | 3,4 |
| Coup d'élan | 3,3 | 20,0 | sorti | sorti |
| Montant | 2,0 | 15,9 | 54,4 | sorti |
| Balayage | 6,4 | 20,3 | sorti | sorti |
| Ruée | 5,0 | 22,2 | sorti | sorti |
| Frappe lourde | 12,1 | sorti | sorti | sorti |
| Coup de bélier | 9,0 | 57,6 | sorti | sorti |
| Grand balayage | 6,6 | 32,0 | sorti | sorti |
| Toupie | 5,6 | 27,2 | sorti | sorti |
| Fauchée, Ruade | 5,5 | sorti | sorti | sorti |
| Percée | 1,6 | 13,2 | 45,4 | sorti |
| Talon plongeant, un seul coup | 0,7 | 0,7 | 0,7 | 0,7 |
| Gravity coil | 2,2 | 6,5 | 14,2 | 27,1 |
| Attaque de remontée | 19,7 | 19,7 | 19,7 | 19,7 |
| Attaque de relevé | 16,6 | 16,6 | 16,6 | 16,6 |

Une cible inerte « sort » le plus souvent en glissant hors du sol puis en tombant : elle ne freine pas et ne saute
pas. Depuis l'issue #22, elle s'accroche au rebord en tombant, y pend jusqu'au lâcher forcé, puis tombe : les
pourcentages de sortie n'en dépendent pas, seules les durées de sortie s'allongent. Un joueur qui tient la direction du stage et garde son saut en l'air survit plus longtemps.

### Mesures en jeu

Les relevés d'éjection de cette section datent de l'ancienne formule ; ceux de la règle en vigueur sont dans « Mesures de l'éjection ». Le
mannequin tourne la même simulation sur le serveur : ses relevés lui ont toujours été identiques.

Dash attack et smashes (issue #28), playtest Studio du 2026-12-07, clavier simulé par le MCP, sonde `CombatProbe` :

| Entrée | Coup sorti (`CombatMove`) |
|---|---|
| `D` et `J` pressés ensemble | Frappe lourde |
| `Maj` + `D` + `J` | Coup d'élan |
| `Z` et `J` ensemble ; `S` et `J` ensemble | Coup de bélier ; Grand balayage |
| `J` puis `D` 20 ms après | Direct, puis Frappe lourde accepté par le serveur |
| `Maj` + `Z` + `J` ; `S` tenu 0,3 s puis `J` | Montant ; Balayage |
| `D` tenu 0,4 s puis `J` ; `Q` tenu 0,13 s puis `J` | Ruée ; Ruée |
| Course vers la droite, puis `Q` et `J` ensemble | Frappe lourde vers la gauche (demi-tour) |

Non vérifié en jeu : la manette (stick gauche donné d'un coup, stick droit), deux joueurs réels.

### Bouclier

`lune run tools/measure-shield.luau [Novice|Chud]` (15 s), avant puis après l'issue #146, bouclier plein, coup bloqué à sa première image.
**Avance** : ticks où le défenseur peut agir et pas l'attaquant ; négative, l'attaquant est libre le premier. **Ce qui punit** : ce qui touche
l'attaquant avant qu'il soit libre, et sur quelle part des distances où le coup touche. **Pour casser** : au plus vite, bouclier tenu tout du long.
**Perce sous** : réserve la plus haute où le coup perce, au meilleur endroit, jugé comme par le serveur (remesuré le 2027-01-01 avec les dix boîtes et les zones posées
sur les membres ; figement, recul, réserve et casse n'ont pas bougé, l'avance sur l'attaque de relevé gagne un tick).

| Coup (Novice) | Dégâts | Figement | Recul (studs) | Avance | Ce qui punit à temps | Pour casser | Perce sous |
|---|---|---|---|---|---|---|---|
| Direct | 2 | 3 → 8 | 0,05 → 0,13 | 12 → 7 | Saisie (55 %) | 10 (3,5 s) → 22 (7,7 s) | 11 |
| Coup d'élan | 13 | 9 → 26 | 0,59 → 2,15 | 11 → −6 | rien | 3 (1,3 s) → 5 (2,5 s) | 18 |
| Montant | 10 | 7 → 21 | 0,38 → 1,35 | 29 → 15 | Saisie (46 %), Direct (73 %) | 3 (1,8 s) → 5 (3,3 s) | 31 |
| Balayage | 11 | 8 → 22 | 0,44 → 1,60 | 14 → 0 | rien | 3 (1,3 s) → 5 (2,5 s) | 28 |
| Ruée | 12 | 8 → 24 | 0,52 → 1,86 | 24 → 8 | Saisie (8 %) | 3 (1,6 s) → 4 (2,5 s) | 23 |
| Frappe lourde | 17 | 11 → 32 | 0,93 → 3,50 | 26 → 5 | rien | 2 (1,1 s) → 3 (3,0 s) | 16 |
| Coup de bélier | 19 | 12 → 35 | 1,12 → 4,29 | 40 → 17 | Saisie (20 %), Direct (33 %) | 2 (1,2 s) → 3 (2,3 s) | 32 |
| Grand balayage | 16 | 10 → 30 | 0,84 → 3,12 | 31 → 11 | Saisie (22 %) | 2 (1,4 s) → 4 (3,0 s) | 23 |
| Toupie | 14 | 9 → 27 | 0,66 → 2,45 | selon la chute |  |  | 40 |
| Fauchée | 16 | 10 → 30 | 0,84 → 3,12 | selon la chute |  |  | 38 |
| Ruade | 16 | 10 → 30 | 0,84 → 3,12 | selon la chute |  |  | 37 |
| Percée | 12 | 8 → 24 | 0,52 → 1,86 | selon la chute |  |  | 39 |
| Talon plongeant | 3 | 4 → 9 | 0,07 → 0,20 | selon la chute |  |  | 46 |
| Gravity coil | 6 | 5 → 14 | 0,18 → 0,58 | 24 → 15 | rien | 5 (2,7 s) → 8 (4,8 s) | 15 |
| Attaque de remontée | 6 | 5 → 14 | 0,18 → 0,58 | 28 → 19 | Saisie (61 %), Direct (44 %), Coup de bélier (66 %) | 4 (2,8 s) → 8 (5,2 s) | 36 |
| Attaque de relevé | 6 | 5 → 14 | 0,18 → 0,58 | 19 → 14 | Saisie (52 %), Direct (11 %) | 4 (2,8 s) → 6 (5,4 s) | 28 |

| Coup (Chud) | Dégâts | Figement | Recul (studs) | Avance | Ce qui punit à temps | Pour casser | Perce sous |
|---|---|---|---|---|---|---|---|
| Coup de souris | 5 | 5 → 13 | 0,14 → 0,43 | 12 → 4 | rien | 6 (2,4 s) → 10 (4,3 s) | 27 |
| Clavier | 18 | 11 → 34 | 1,02 → 3,88 | 13 → −10 | rien | 2 (0,8 s) → 3 (1,7 s) | 18 |
| Écran | 7 | 6 → 16 | 0,22 → 0,74 | 23 → 13 | Canne à pêche (90 %) | 4 (2,1 s) → 7 (4,1 s) | 6 |
| Fil de souris | 12 | 8 → 24 | 0,52 → 1,86 | 19 → 3 | rien | 3 (1,6 s) → 5 (3,2 s) | 21 |
| Chaise à roulettes | 12 | 8 → 24 | 0,52 → 1,86 | 44 → 28 | Coup de souris (4 %) | 3 (2,2 s) → 4 (3,9 s) | 13 |
| All in | 18 | 11 → 34 | 1,02 → 3,88 | 18 → −5 | rien | 2 (0,9 s) → 3 (1,7 s) | 12 |
| We're so back | 21 | 13 → 39 | 1,34 → 5,17 | 30 → 4 | rien | 2 (1,2 s) → 3 (2,4 s) | 4 |
| It's over | 16 | 10 → 30 | 0,84 → 3,12 | 30 → 10 | Canne à pêche (19 %) | 2 (1,4 s) → 4 (3,0 s) | 20 |
| Chaise tournante | 14 | 9 → 27 | 0,66 → 2,45 | selon la chute |  |  | 31 |
| Coup de boule | 16 | 10 → 30 | 0,84 → 3,12 | selon la chute |  |  | 22 |
| Écran cathodique | 16 | 10 → 30 | 0,84 → 3,12 | selon la chute |  |  | 13 |
| 29 ans | 12 | 8 → 24 | 0,52 → 1,86 | selon la chute |  |  | 27 |
| Charbon | 3 | 4 → 9 | 0,07 → 0,20 | selon la chute |  |  | 39 |
| Chuddha | 6 | 5 → 14 | 0,18 → 0,58 | 24 → 15 | rien | 5 (2,7 s) → 8 (4,8 s) | 15 |
| Clavier rasant | 6 | 5 → 14 | 0,18 → 0,58 | 28 → 19 | Canne à pêche (66 %), Coup de souris (66 %) | 4 (2,8 s) → 8 (5,2 s) | 23 |
| Clavier au sol | 6 | 5 → 14 | 0,18 → 0,58 | 19 → 15 | Canne à pêche (70 %) | 4 (2,8 s) → 6 (5,4 s) | 5 |

- **Avant, presque tout se punissait par un smash.** Maintenant une saisie, parfois un coup rapide ; un Coup d'élan, un Clavier ou un All in
  rendent même la main à l'attaquant d'abord. Avec les durées de l'original (avant l'issue #144), l'avance était la sienne : 7 pour le
  Direct, 8 pour le Coup d'élan, 5 pour la Frappe lourde, 17 pour le Coup de bélier, 4 pour le Grand balayage.
- **Tenu** : 7,0 → 14,7 s ; **rechargé** de vide à plein : 10,4 → 9,2 s.

| Casse à | Avant | Vol + écrasé + relevé + sonné | Total | Avec 8 appuis par seconde |
|---|---|---|---|---|
| 0 % | 2,5 s | 61 + 26 + 30 + 490 | 10,1 s | 7,3 s |
| 50 % | 2,5 s | 61 + 26 + 30 + 440 | 9,3 s | 6,8 s |
| 150 % | 2,5 s | 61 + 26 + 30 + 340 | 7,6 s | 5,7 s |

**Vérifié en jeu** (Studio, 2026-12-31), entrées simulées dans `InputReader` :

| Essai | Résultat |
|---|---|
| Seul : Coups d'élan sur le mannequin jusqu'à la casse, puis Frappe lourde | 26 ticks de figement à chaque fois ; vol, écrasement, relevé, sonné ; 0 → 17 % |
| Seul : tenu jusqu'au bout, Novice au bord et Chud au centre | cassé en 14,6 s, retombé à la même place, libre 10,1 s après |
| Montant sur un bouclier à 12 points | perce à 5 studs (0 → 10 %), bloqué à 4,3 |
| Deux joueurs, 1 puis 118 ms d'aller-retour : Direct, élan, haut, bas, smashes, fusée, saisie | même verdict chez l'attaquant et le serveur, sauf un Grand balayage parti avant de voir le bouclier se lever (bloqué) et un Coup de bélier d'une fenêtre au ralenti, refusé hors de sa fenêtre |
| Deux joueurs, 118 ms : casse à 0, 50 et 150 %, Novice puis Chud | sonné 490, 440 et 340 ticks ; mêmes gestes sur les deux écrans |
| Deux joueurs, 118 ms : Montant, 16 puis 9 points | percé, vu et jugé pareil |
| Bouclier sur une plateforme | coup sec vers le bas : il descend ; saut sans baisse ; appui bref : 3 ticks levé puis baisse |
| Deux bots difficiles, 40 s | Talon plongeant et Frappes lourdes bloqués, aucune erreur |
| Dix boîtes et zones sur les membres (2027-01-01), zones affichées : Novice à 45 et 29 points, Chud plein et à 27 | bulle pleine : tout le corps dedans ; entamée : les jambes dehors, puis la tête |
| Deux joueurs, 1 puis 123 ms : Montant et Coup de bélier sur un Novice vers 25 points, We're so back et Écran du Chud (1 ms) | percés, vus et jugés pareil |
| Deux joueurs, 1 puis 124 ms : Frappe lourde, Coup d'élan, Clavier, Talon plongeant et Charbon (cinq passages), Montant de près, casse du Novice et du Chud | bloqués, vus et jugés pareil, sauf un passage de Talon refusé hors de sa fenêtre après un à-coup de la machine |

Dans ces essais, la fenêtre du défenseur, au ralenti, usait son bouclier moins vite que le serveur (jusqu'à 12 points) : il se voyait mieux couvert qu'il ne l'était.

**Non vérifié :** la manette, une vraie connexion, une attaque aérienne qui perce en jeu, la bombe et la projection arrière sur un bouclier (tests seulement).

| Vérification en jeu | Résultat |
|---|---|
| Chaque coup touche le mannequin (9 coups × 4 pourcentages) | 36 sur 36 après les deux corrections ci-dessous |
| Arrêt sur image, Direct qui touche (avant l'issue #105) | état `Attack` pendant 0,300 s (15 + 3 ticks) ; 0,349 s avec l'ancien préréglage × 2 (15 + 6) |
| Touches de debug, pressées au clavier simulé | `V` et `B` changeaient le préréglage (groupes retirés depuis), `U` le pourcentage du mannequin, `H` l'affichage des zones |
| Poses pendant un vrai coup | épaule droite à 95° pendant le Direct, 175° pendant le Montant (valeurs des données) |
| Vie perdue par le mannequin, hors limites | 3 → 2 → 1 → 0 ; réapparition 1,02 s après, invulnérable |
| Vie perdue par le joueur (sorti en courant hors du stage) | 3 → 2 → 1 → 0 ; réapparition 1,02 s après, invulnérable 2,0 s |
| Élimination et fin de partie | panneau « Éliminé », bandeau « Mannequin gagne ! », relance 5,02 s plus tard, 3 vies chacun |
| Éjection reçue par un joueur (`launch` envoyé par le serveur) | appliquée par son client : 78,1 studs/s à 40°, +59,9 studs vus du serveur |
| Vue serveur | positions du joueur et du mannequin, pourcentages, vies et attributs identiques côté serveur et côté client |

Non vérifié en jeu : un deuxième joueur réel (coup d'un joueur sur un autre, poses d'un joueur vues par un autre,
latence), et la manette.

### Prises et esquives

`lune run tools/measure-combat.luau` (issue #30), réglages retenus le 2026-12-07. « Matraquage » : la cible matraque
au plus vite (un appui compté tous les 4 ticks, 15 par seconde, au-delà de ce qu'un joueur tient longtemps).

| Portée (studs) | Maintien à 0 % | à 50 % | à 100 % | à 100 %, matraquage | Plafond |
|---|---|---|---|---|---|
| 5,35 | 1,50 s (90 ticks) | 3,00 s | 4,50 s (270 ticks) | 1,80 s | 7,00 s |

Éloignement maximal (studs) d'une cible inerte au centre, pourcentage avant la projection, et sortie des limites :

| Projection | 0 % | 50 % | 100 % | 150 % | Sortie |
|---|---|---|---|---|---|
| Avant (12 dégâts, 45°) | 24,2 | sorti | sorti | sorti | 10 % |
| Arrière (16 dégâts, 45°) | 22,2 | sorti | sorti | sorti | 13 % |

| Esquive | Intangible | Durée sans action | Trajet imposé |
|---|---|---|---|
| Roulade | 14 ticks (5 à 18), 0,23 s | 30 ticks, 0,50 s | 9 studs |
| Esquive aérienne sur place | 24 ticks (4 à 27), 0,40 s | 42 ticks, 0,70 s (dérive libre), puis la main revient | aucun |
| Esquive aérienne dirigée | 24 ticks (4 à 27), 0,40 s | 66 ticks, 1,10 s (dérive après le trajet), puis la main revient | 7 studs en 12 ticks |

Les deux esquives aériennes : 10 ticks de récupération si elles touchent le sol. Déplacement pendant toute
l'esquive, depuis le repos haut en l'air (studs ; positif vers l'avant) :

| Esquive | Direction tenue pendant l'esquive | Trajet imposé | Toute l'esquive | Chute |
|---|---|---|---|---|
| Sur place | aucune | | 0,0 | 17,1 |
| Sur place | vers l'avant | | 11,9 | 17,1 |
| Dirigée vers l'avant | aucune | 7,0 | 14,6 | 23,2 |
| Dirigée vers l'avant | vers l'avant | 7,0 | 25,5 | 23,2 |
| Dirigée vers l'avant | vers l'arrière | 7,0 | −5,5 | 23,2 |

En jeu (playtests Studio du 2026-12-07, clavier simulé par le MCP, sonde `CombatProbe`, mannequin hors partie) :

| Vérification | Résultat |
|---|---|
| Saisie (`I`, avant le passage à `M`) du mannequin à 3 studs | acceptée ; maintien des préréglages A (comparaison) : 1,00 s à 0 %, 3,02 s à 100 % |
| Maintien retenu (90 + 1,8 / %) | 1,50 s à 0 % (90 ticks), 4,50 s à 100 % (270 ticks) |
| Portée | prise à 3,50 et 3,55 studs, ratée à 3,8 (calcul de l'ancienne boîte : 3,60 ; 3,81 depuis l'issue #109, non remesuré en jeu) ; portée × 1,3 (préréglage B) : prise à 4 studs vers la gauche |
| Projection avant, 0 % / 100 % (ancienne formule) | 6,8 / 23,0 studs, comme la simulation |
| Projection arrière, 0 % / 100 % (ancienne formule) | 6,8 / 28,6 studs vers l'arrière, partie 0,20 s (12 ticks) après l'appui |
| Petits coups (`J` pendant le maintien) | 0 → 1,5 → 3 % |
| Roulade (`L` tenu puis `D`) | 9,0 studs en 0,50 s, acceptée par le serveur, bouclier relevé à la fin |
| Esquive aérienne sur place, au sommet d'un double saut (première version, arrêt net) | 0,70 s d'esquive, puis la main revient (`Fall`) : `J` donne un coup aérien avant le sol ; un second `L` en l'air ne lance rien |
| Esquive aérienne dirigée (droite), même hauteur (première version, arrêt net) | 7,0 studs ; encore en esquive à l'atterrissage, 0,93 s plus tard (`J` sans effet), puis 10 ticks (0,17 s) de récupération |
| Esquive sur place après un saut en course, direction tenue pendant l'esquive | 13,0 studs pendant l'esquive (0,67 s, jusqu'au sol), vitesse 21,8 → 19 studs/s, la gravité s'applique : aucun arrêt |
| Même chose sans direction tenue | 12,1 studs, vitesse 21,8 → 15,2 studs/s (freinage de l'air seulement) |
| Esquive dirigée vers l'avant au sommet d'un saut, direction tenue | trajet de 7 studs puis dérive : 13,9 studs jusqu'au sol (0,67 s), sans arrêt sec ; annoncée « dirigée » au serveur |
| Saisie par `M`, puis par `;` | acceptées toutes les deux (maintien 1,50 s à 0 %) |
| Bandeau de préréglages | absent (groupes retirés) |
| Client modifié (annonces à la main) | roulade hors du bouclier, projection sans prise, saisie annoncée à 10 studs, seconde esquive aérienne 10 ticks après la première : refusées avec leur motif |

Non vérifié en jeu : le matraquage (le mannequin ne matraque pas et ne saisit pas ; couvert par les tests Lune),
la libération par un tiers et l'intangibilité face à un coup réel (il faut un deuxième joueur), la manette (`R2`/`L2`,
`L1`/`R1` en l'air), un vrai clavier pour `M` et `;`.

### Accroche au rebord

`lune run tools/measure-ledge.luau` (issue #22) : distance maximale au bord (studs, des pieds au coin du sol) depuis
laquelle `Novice` revient sur le stage, parti au repos en l'air à la hauteur indiquée par rapport au dessus du sol,
direction du stage tenue, au meilleur moment pour son saut en l'air (et pour une esquive aérienne en diagonale vers le
haut et le stage). « Sans accroche » : la même simulation, portée impossible. Un combattant seul : le blocage par un occupant ne joue pas ici.

| Réglage | +10 : saut | +10 : saut + esquive | 0 : saut | 0 : saut + esquive | −10 : saut | −10 : saut + esquive |
|---|---|---|---|---|---|---|
| Sans accroche | 30,5 | 42,2 | 23,7 | 35,6 | 15,9 | 28,6 |
| Réglage retenu (A) | 38,2 | 49,9 | 31,2 | 43,1 | 24,6 | 36,3 |

À hauteur du sol, avec le seul saut en l'air, on revient de 31,2 studs au lieu de 23,7 ; parti 10 studs sous le
sol, de 24,6 au lieu de 15,9 : l'accroche dispense de remonter au-dessus du dessus du stage.

En jeu (playtests Studio du 2026-12-07, sur l'ancien stage, bord en x = 40, clavier simulé par le MCP, sonde `CombatProbe`, préréglage A ; les cinq
dernières lignes après le passage au rebord tenu qui ne s'attrape pas) :

| Vérification | Résultat |
|---|---|
| Tomber du bord droit en marchant, direction du stage tapée | accroché en x = 40,50, y = −4,60 (position calculée), accepté par le serveur, intangible 60 ticks |
| Direction du stage tenue pendant l'accroche | remontée 0,13 s après l'accroche (temps de s'accrocher), debout en x = 38,80 0,47 s plus tard |
| Saut (`Espace`) | sommet 13,4 studs au-dessus du sol, retombé sur le coin du bloc |
| Attaque (`J`) | remontée puis attaque de remontée, acceptée par le serveur |
| Bouclier (`L`) | roulade, debout en x = 32,00 (8 studs du bord) |
| Lâcher (`S`), saut en l'air, retombée sur le rebord | seconde accroche comptée par le serveur : intangible 40 ticks |
| Rien tenu | lâcher forcé 5,00 s après l'accroche |
| Joueur accroché, mannequin lâché juste au-dessus du même rebord | le mannequin passe à côté et continue de tomber (y de 3,1 à −28,8 sans accroche) |
| Mannequin accroché, joueur qui tombe du bord à portée (x de 41,4 à 42,0, y de −0,7 à −15) | le joueur passe à côté et continue de tomber |
| Grand balayage sur le mannequin accroché, 1,5 à 2,6 s après son accroche | touche (0 → 16 %) : « Mannequin lâche le rebord 1:1 : touché » ; deux essais sur trois, le troisième n'a rien envoyé : mannequin encore invulnérable de sa réapparition (issue #45, voir les pièges) |
| Même coup, mannequin raccroché sans son invulnérabilité de réapparition (sonde `TargetProbe`, issue #45) | 12 touchés sur 12, de 0,9 à 2,1 s après l'accroche, joueur en x = 38,20 ; tous acceptés par le serveur |
| Joueur qui tombe du bord juste après ce coup | « manyonne accroché au rebord 1:1 » : place reprise |
| Bandeau de préréglages, attribut `LedgePreset` | absents |

Non vérifié en jeu : la manette (stick vers le haut pour remonter), deux joueurs réels (rebord bloqué par un joueur
pour un autre, intangibilité vue d'un autre client).

## Ajouter un coup, un personnage

- **Régler un coup** : changer ses valeurs dans `Characters/<id>/Moves.luau`, relancer `tools/measure-combat.luau` et
  `tools/measure-ejection.luau`, reporter les tableaux ici et dans la PR. Les dégâts comptent dans l'éjection : les changer change
  aussi la puissance du coup. `push` vient de la référence (« Paramètres des coups »). Tous les coups sauf les spéciaux : ne pas les régler, l'original décide (issue #128) ; relancer `fit_hitboxes.py`.
- **Changer les durées d'un coup** : recaler aussi ses poses clés (« Animations des coups »), les tests disent lesquelles.
- **Ajouter une zone** à un coup : une ligne dans `hitboxes`, placée dans la liste selon sa priorité : `{ shape = "cube", x = 0, y = 0, radius = 1, limb = "Arm" }` suffit, sa place
  vient du geste (« Zones posées sur les membres »).
- **Spéciaux d'un nouveau personnage** : les trois emplacements sont exigés. Le moteur sait faire un déplacement
  imposé (`motion`), une chute impuissante (`helpless`), l'accroche pendant la récupération (`grabsLedge`), des coups
  multiples (`group`, `push.fixed`), un objet lancé (`projectile`, rendu par sa `visual.kind` dans
  `Client.SpecialDisplay` : une nouvelle sorte d'objet y demande son dessin), qui explose (`explosion`, au contact ou
  à sa minuterie, lanceur compris ou non), un seul à la fois (`single`), une redescente flottante (`float`) et un contre
  (`counter`, section « Contre »). Un comportement
  hors de ces briques demande d'étendre le moteur, de façon générique.
- **Nouvelle catégorie ou nouvel emplacement hors structure** : la structure est arrêtée (issue #27). En sortir se
  décide avec l'utilisateur, pas en passant.
- **Nouveau personnage** : `moves` (roulade, saisie et projections comprises), `stances` (un corps par posture : pose, geste, ou `BodyBoxes.drawn` pour un dessin), dont viennent `hurtboxes`, et `poses` dans sa table
  (`Characters.Types.Character`), poses des états `Hold`, `Held`, `GrabRelease`, `AirDodge`, `Helpless`,
  `DodgeLand` et celles du rebord (`LedgeHang`, `LedgeClimb`, `LedgeRoll`, `LedgeJump`) comprises, et
  l'attaque de remontée (`LedgeAttack`) et les trois spéciaux dans son kit. Le moteur ne change pas. Son bouton de choix
  apparaît tout seul ; `portrait` lui donne sa vignette.

## Pièges

- **Au clavier, tenir une direction fait courir** : l'état `Run` arrive dès le premier tick de déplacement. Sans la
  touche de marche, direction + `J` donne donc la Ruée (ou le smash si `J` suit de près l'appui sur la direction),
  plus le Coup d'élan comme avant l'issue #28. Les tests le vérifient (« donne la dash attack en pleine course, le
  tilt en marchant »).

- **Roblox charge un personnage au-dessus des limites** (y = 103, plafond du stage à 96,6), et un client lent renvoie
  cette position pendant des secondes : le joueur commençait à 2 vies. Le serveur tient le personnage jusqu'à ce que son client
  le pilote, et ne juge ses sorties qu'à partir de là (`docs/stage-camera.md`, « Apparition », issue #64).
- **Un coup aérien ne touche une cible debout que dans le bas du saut.** Les zones de la référence s'arrêtent 0 à 1 stud sous les pieds (Talon
  plongeant : 3,7) et une cible debout fait 4,8 studs : au sommet d'un saut court (7,7), Fauchée et Ruade passent au-dessus. Presser en
  descendant (« Coups aériens de la référence », « Depuis un saut »). Avant l'issue #128, leurs zones avaient été baissées exprès.
- **Coup multiple chez les autres joueurs** : tout ce qui se minute depuis l'annonce du départ doit déduire les pauses, une par coup.
- **Le dernier tick d'un état lui appartient.** Première version : l'état était nommé d'après ce qui restait à
  faire, si bien que le dernier tick d'un coup ou d'un étourdissement portait déjà le nom de l'état suivant.
- **`body.vx`, `body.vy` ne sont pas toute la vitesse d'un éjecté** (issue #112) : la poussée est à part. Afficher,
  répliquer ou mesurer une vitesse passe par `Movement.velocity`. Première tentation écartée : deux déplacements par tick (la chute, puis
  la poussée) ; la chute seule reposait aussitôt au sol une cible soulevée. Les deux s'additionnent avant les collisions.
- **Ne pas calculer l'angle automatique avec ce que voit le serveur** : il voit la cible en retard, encore en l'air ou déjà au sol. Le
  message porte la force et l'angle, la simulation de la cible décide.
- **Le tick où l'étourdissement tombe à zéro est encore un tick de vol étourdi** : le contrôle revient au tick
  suivant. Une mesure ou un test de la reprise de contrôle regarde `hitstun` de l'état d'avant le tick.
- **`character.moves[state.moveId]` n'est pas toujours le coup joué** : après un contre réussi, l'emplacement est le même mais
  c'est la riposte qui se déroule. Passer par `Fighter.currentMove(state, character)` côté simulation et rendu, par `kitOf`
  dans `CombatService`.
- **Mesurer un coup demande une file fraîche** (issue #104) : sur un mannequin frappé en boucle, le deuxième coup vaut déjà
  × 0,75. Lire le facteur dans la sonde, porter cinq autres coups, ou changer de personnage deux fois (`C`).
- **Boîte de la cible : la lire avant d'appliquer l'éjection** (issue #109). Un coup reçu la relève aussitôt : lue après, l'éclat d'un coup sur un
  corps allongé se posait au-dessus de lui (`applyStrike`). Toujours `hurtboxOf` sur le serveur et `CombatController.seenHurtbox` sur un client.
- **Nouveau chemin de dégâts : lui donner une exécution** (`CombatService.newUse` au départ) et passer par `applyStrike`, qui use
  et remplit la file. Ne pas user le coup avant : il le serait deux fois. `hit` est la table du kit, partagée : `Staleness.hit` la copie.
- **Vider une file la remplace** (`histories[id] = nil`), sans la modifier : un objet lancé avant garde l'ancienne et n'écrit pas
  dans la nouvelle.
- **Une cible décalée pendant sa pause n'est pas encore partie** (issue #105) : chez les autres joueurs, `Client.PoseController` lisait
  dans ce déplacement le sens de son éjection. Une vitesse affichée presque nulle le distingue : le corps se décale sans élan. Et
  quand décalage et éjection s'affichent à la même image, c'est cette vitesse, pas le chemin parcouru, qui donne le sens.
- **`x % math.huge` vaut NaN en Luau** : un « jamais » écrit ainsi dans un outil de mesure ne mesure rien, sans erreur.
- **Essai à deux clients sur une machine saturée** : une fenêtre sous 12 images/s simule au ralenti (`MAX_TICKS_PER_FRAME`), et ses coups à
  longue préparation arrivent hors de la fenêtre du serveur. Mesuré : 15 ticks de Coup d'élan en 37 à 40 ticks réels, refusé, quelle que soit la pause.
- **Le demi-tour d'un corps distant arrive en retard et étalé** (issue #130) : le moteur interpole la rotation entre deux envois. Pour qu'un corps se
  retourne d'un coup, l'annoncer et tourner sa racine en tête d'image (`Client.StruckFacing`) ; ne changer que la rotation, la place reste au réseau.
- **Contact pendant la pause, dans la référence** : chaque état a sa propre fonction de sol, et elles ne traitent pas la pause pareil. Lire celle de
  l'état concerné (`ftcommonstatus.h`, « Proc Map ») avant d'en tirer une règle : #105 et #118 avaient généralisé celle des coups faibles.
- **`MoveState` d'un autre joueur ne se lit pas** : son client l'écrit, un attribut ne remonte pas au serveur.
- **Studio réduit ne dessine pas la 3D** : captures et vidéos sortent blanches, interface seule. Restaurer la fenêtre d'abord.
- **Une saisie réussie s'arrête avant sa durée** : le serveur, qui attend la fin possible du coup précédent avant
  d'accepter le suivant, refusait la projection (« coup précédent pas terminé ») tant que les 36 ticks de la saisie
  n'étaient pas écoulés. Pendant une prise, c'est la prise qui autorise la projection (trouvé en jeu, issue #30).
- **Touches de l'outil de préréglages : `O` et `I` n'ont pas répondu chez l'utilisateur**, qui n'a donc pas pu
  comparer les variantes. Cause **non établie** : au clavier simulé du MCP, `O` et `I` changent bien le préréglage
  (appui reçu avec `gameProcessed` faux, aucune action liée à ces touches, pas de `PlayerModule` chargé). Deux
  pistes : une confusion de lecture (`O` et zéro, `I` et `l` ou `1`), ou un comportement propre à un vrai clavier.
  Les touches sont passées à `V` et `B`, puis `N` pour le bouclier, toutes vérifiées au clavier simulé seulement ;
  aucune n'a été confirmée explicitement sur un vrai clavier avant le retrait des groupes (issue #18). Deux règles à
  garder : **vérifier une touche de debug en la pressant** (un attribut écrit par le MCP ne prouve
  rien sur la touche), et choisir des lettres qui ne se lisent pas comme un chiffre.
- **`I` et `O` sont pris par la caméra par défaut de Roblox (zoom) : ne jamais les donner au jeu.** Confirmé le
  2026-12-07 sur le clavier de l'utilisateur, avec `I` comme touche de saisie : elle ne répondait pas, alors qu'elle
  répondait au clavier simulé du MCP, dont le playtest ne charge pas le PlayerModule. C'est très probablement aussi
  la cause du point précédent. Une exception dans `Client.InputReader` (compter `I` même marquée « traitée ») n'a
  pas suffi chez l'utilisateur ; elle a été retirée et la saisie est passée à `M` (et `;` en QWERTY). Règle : une
  touche qui marche au clavier simulé du MCP n'est pas pour autant libre sur un vrai clavier ; écarter d'office les
  touches de la caméra (`I`, `O`, et `,` `.` qui la tournent) et la faire presser par l'utilisateur.
- **`px`, `py` d'une pose tournée (`roll`) se comptent dans le repère du corps :** couché, c'est `px` qui le descend, pas `py`. Un
  geste au sol écrit avec `py` flottait à 1,4 stud.
- **Un outil de test sans corps cache les animations :** jusqu'à l'issue #103, le mannequin était fait de blocs soudés. Frapper
  dessus ne montrait aucune réaction, et l'utilisateur en a conclu que le jeu n'en avait pas.
- **Une session de jeu lancée juste après une modification peut porter l'ancien code** : la synchro de Rojo vers
  Studio n'avait pas fini (relevé du 2026-12-06 : les préréglages retirés répondaient encore au premier Play). Avant
  de conclure d'un playtest qui suit une modification, lire un marqueur du nouveau code dans la `Source` du module,
  côté **Server**.
- **Ne pas lire `Transform` dans `PreSimulation` pour vérifier une pose** : les fonctions branchées sur un même
  signal ne s'exécutent pas dans l'ordre de branchement, la lecture peut passer avant l'écriture. Lire dans
  `PostSimulation` (c'est ainsi que les poses ont été vérifiées).
- **`Humanoid.Died` ne se déclenche pas** sur ces personnages (`EvaluateStateMachine` faux) : mettre `Health` à 0 ne
  fait rien. La seule sortie de jeu est la sortie des limites.
- **Le mannequin n'est pas ancré** : ancré, sa position se réplique sans interpolation et son éjection saccade. Il
  est libre, porté par une force qui annule la gravité, placé à chaque image par le serveur (qui garde la propriété
  réseau), avec sa vitesse donnée au moteur pour l'interpolation des clients.
- **Cloner un personnage côté client clone aussi son tag `Fighter`** : la caméra le cadre et il devient une cible.
  Retirer le tag d'un clone de contrôle.
- **Mesurer par le MCP** : une routine lancée sur le serveur (`task.spawn`) arme chaque mesure (pourcentage,
  téléportation à côté du joueur) quand le mannequin est au repos ; le clavier simulé presse à cadence fixe (8,5 s).
  Les attentes du clavier simulé varient de plusieurs dizaines de millisecondes : un coup qui ne touche que dans une
  fenêtre étroite manque une fois sur deux, ce qui a révélé les deux défauts ci-dessus.

- **L'intangibilité d'un autre combattant se minute depuis la réception de l'annonce.** Première version : le client
  ne lisait l'attribut (`CombatMove` pour les esquives, `CombatLedge` pour le rebord) qu'en cherchant des cibles,
  donc pendant un coup du joueur, et minutait la fenêtre depuis cette lecture : un mannequin accroché depuis 2 s
  paraissait encore intangible, le coup passait au travers sans rien envoyer (trouvé en jeu, issue #22 ; le défaut
  existait déjà pour les esquives). Le client relève maintenant les annonces à chaque tick (`watchAnnouncements`).
- **Le mannequin reste sur son socle 6,5 s** après une vie perdue s'il n'a rien à faire, comme le partenaire immobile de la référence, et le téléporter l'en
  fait partir. Il réagit à `F` et `G` comme un joueur : une attaque ou un bouclier l'en fait tomber.
- **Un mannequin réarmé dès sa réapparition est encore invulnérable 2 s** (`SpawnShield`, `RESPAWN_INVULNERABILITY`),
  téléportation comprise. Issue #45 : au protocole « le mannequin, touché, sort des limites, réapparaît et est aussitôt
  téléporté au-dessus du rebord », un Grand balayage lancé moins de 2 s après sa réapparition ne part pas : le client
  l'écarte des cibles, n'envoie pas `hit`, et le serveur n'a donc rien à refuser (seul `start` arrive).
  Reproduit sous la sonde `TargetProbe` : sur 6 coups à ce protocole, 1 touché, 2 « invulnérable (réapparition) »,
  1 « rebord intangible » (38 ticks sur 60), 2 sans mannequin au rebord ; puis 12 sur 12 en ne réarmant qu'une fois
  la bulle disparue. Ce n'est pas un défaut : l'invulnérabilité de réapparition est voulue, et sa bulle est visible.
  Règle : **armer une mesure seulement quand le mannequin n'a plus de `SpawnShield`**, et, si un coup ne part pas,
  activer `TargetProbe` avant de chercher plus loin. Ne pas non plus le téléporter pendant une chute pour le
  raccrocher : le serveur juge alors son intangibilité sur un compte d'accroches remis à zéro, différent de celui
  qu'il annonce, et refuse « cible intangible » un coup que le client croyait permis (issue #55). Le faire
  réapparaître au sol remet les deux comptes à zéro.
- **Sauter depuis le rebord sans dériver fait retomber sur le coin du bloc** : le corps, collé au côté, recouvre le
  bord d'une demi-largeur et s'y pose. Il faut une pichenette vers l'extérieur pour se raccrocher (test
  « intangibilité de plus en plus courte »).
- **On ne s'accroche pas en courant hors du bord** : le corps dépasse la portée avant d'être descendu à hauteur
  d'accroche, comme dans le genre. Depuis le 2026-12-29, la pleine marche (18,8 studs/s) dépasse aussi ; en marchant
  lentement (9 à 10 studs/s) et en relâchant la direction, on s'accroche ; en
  la tenant 0,2 s de trop, non (relevé en jeu). Le clavier simulé du MCP varie de cet ordre : pour tester une
  accroche en jeu, enchaîner plutôt une remontée (direction du stage tenue), puis repartir du bord à pied.

- **Annonces d'un combattant distant** : retenir chacune à son arrivée, avant de décider laquelle se voit. L'attaque de remontée
  est annoncée pendant que la pose de remontée finit ; lue seulement ensuite, elle se jouait 3 à 4 ticks trop tard.
- **Un corps arrive chez le client pièce par pièce** : relevé une seule fois trop tôt, il manque des articulations pour toute la
  vie du personnage (vu en jeu : tête et hanche droite figées pendant les coups et derrière le bouclier). `Client.RigJoints` suit
  leur arrivée ; ne pas relire `GetDescendants` une fois pour toutes.
- **Pose clé et tick affiché** : un coup de N ticks est affiché aux ticks 1 à N − 1, son dernier tick rend déjà la main. Une
  clé posée sur N sert d'arrivée, personne ne la voit.
- **Tibia sous le sol** : dans un accroupi profond, le bas d'un tibia en bloc penché passe sous la semelle d'un pied à plat
  (jusqu'à 0,25 stud). Lever le talon (`rp` de −20 à −45 selon la profondeur) et ramener le pied sous le corps ; un test
  refuse plus de 0,05 stud.

- **Un membre allongé s'ouvre en jeu, pas sur les rendus** (issue #128) : les pièces du rig ont les bouts arrondis, `preview_novice.py` les dessine en
  blocs pleins. À 0,85 stud, le bras du Direct était en deux morceaux à l'écran. Plafonds dans `BodyPose`, tenus par un test ; juger un
  allongement sur une capture Studio.
- **Le serveur voit un coup qui avance très en retard** : 8 à 11 studs pendant une Ruée, en Studio et sans latence ajoutée. Sa tolérance de 8 studs
  refusait trois Ruées sur cinq. Tout coup rapide doit porter son déplacement dans `motion` : le serveur en ajoute la part
  pas encore vue. N'ajouter que celle-là, depuis la place au départ : ajoutée à la place vue, l'avance comptait deux fois pour un joueur à jour. Vérifié à deux joueurs sous réseau 4G simulé (2026-12-30) : 14 Ruées
  sur 14 acceptées, de 5 à 13,3 studs, élan minimal compris.
- **Le serveur reçoit la place d'un corps par paliers** de 3 à 6 ticks (issue #135, relevé à deux joueurs) : une vitesse lue entre deux images vaut 0 ou
  le triple. La mesurer sur 5 ticks au moins (`trails`).
- **Un combattant distant est minuté en fractions de tick** : un tick de 7,4 cherche une image de dessin qui n'existe pas, et lève une erreur à
  chaque tick. Arrondir avant de lire une piste.
- **Attaquant placé au contact : par rapport à ce qu'il a pu voir** (`Clash.touching`, `seen`). Contre la seule boîte actuelle, un Grand balayage déjà retourné
  attirait l'attaquant et croisait à tort 9 coups justes sur 60.
- **`checkHit` : ce que le serveur voit en retard passe par une table** (`Late`), pas par un nombre de plus : deux nombres au même rang se confondraient à la
  fusion de deux branches, sans erreur.
- **Vérité d'un croisement : celle du réseau, pas d'une seule simulation.** Chacun voit l'autre en retard, donc touche plus tard ; comparé à une
  partie sans réseau, un serveur juste paraît croiser à tort.
- **Mesurer « avant » depuis une copie figée** (`git archive` servi par Rojo) : modifier les sources pendant un essai à deux joueurs change le code testé.
- **Changer une signature de `src/shared`** : `tests/`, `tools/` et les scripts de `references/` ne passent pas par luau-lsp. Un argument de trop n'y
  lève rien et décale les suivants (issue #143 : `Footing` lisait la piste de riposte). Chercher les appels, et comparer les sorties avant et après.
- **Une boîte par coup ne se règle pas** : pour viser, juger ou dessiner, `Hurtbox.of` (serveur : `hurtboxOf` ; client : `CombatController.seenHurtbox`), puis
  `Hitboxes.hurtRects`, ou `Hitboxes.grabRects` pour une saisie. `Hitboxes.hurtRect` ne donne que le rectangle qui contient tronc et tête.
- **Une cible n'est plus symétrique** : de face, son bras de garde va 1,1 stud plus loin que de dos. Un test ou une mesure de portée dit de quel côté elle regarde.
- **Une zone se lit à un tick** : `Hitboxes.center(zone, tick)` ou `Hitboxes.place(..., tick)`. `zone.x` et `zone.y` ne valent que pour sa première image.
- **Une boîte penchée dépasse sous le sol** au talon d'une jambe pliée (0,4 stud au plus), comme dans la référence : sans effet, rien ne frappe d'en dessous.

## Limites connues

- **Coup aérien au ras du sol** : le corps affiché est relevé pour ne pas entrer dans le bloc, pas ses boîtes ni ses zones.
- **Cible d'une projection arrière** : son corps tourne jusqu'à 4,9 studs hors de ses boîtes, qui restent à sa place devant le teneur (« Boîtes touchées »).

- **Coup bas au sol sur une plateforme traversable** : bas y fait descendre. Bas et attaque pressés au même tick
  donnent le Balayage ; bas d'abord, le personnage descend et c'est le Talon plongeant qui sort.
- **Retour vers le stage** : un saut en l'air, 20,9 studs/s en l'air, l'esquive aérienne, l'accroche au rebord et le
  gravity coil (issue #29, +22,5 studs contre +12,8 pour le saut en l'air). Parti au repos à hauteur du sol, on revient
  d'au plus 31,2 studs du bord au saut seul, 43,1 avec l'esquive, 57,8 avec le coil.
- **Zones des autres joueurs** : l'affichage de debug ne dessine que les zones du coup du joueur local.
- **Mis à terre** : en finissant une roulade au sol, il se touche comme debout alors que la référence est encore ramassée. Le Chud emprunte les
  images couchées de sa culbute, posées au sol (`Drawn.Choice`, `LYING`) : provisoire, ses dessins sont à faire.
- **Bouclier** : le stick n'incline pas la garde (issue #157). Le Chud emprunte sa culbute, ses images couchées et sa réception pour une casse : aucun
  dessin à lui.
- **Prises** : pas de saisie en course (dash grab) ni en l'air ; la cible d'une projection arrière part de devant le teneur (son corps
  affiché, lui, a tourné) ; pas d'esquive sur place au sol (spot dodge).
- **`Shield` reste le seul emplacement vide du moveset** : le bouclier vient du moteur.
- **Spéciaux** : pas de limite au nombre de fusées en vol (la durée du coup, 0,60 s, et le vol d'une fusée, 1,5 s,
  en laissent au plus trois à la fois) ; les autres clients ne voient ni la pose de la chute impuissante ni le coil
  pendant la redescente (elle n'est pas annoncée par le serveur : ils voient le coil le temps du coup seulement).
