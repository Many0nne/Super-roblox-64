# Combat

Coups de base, pourcentages de dégâts, éjection, vies et partie : format des données, formules, états, réseau, outils
de test, mesures et pièges. Les valeurs vivent dans `src/shared` ; ce document dit où, et pourquoi elles sont ainsi.

Périmètre de cette première passe (issue #17) : un kit « coups de base » sans coup spécial ni coup chargé, 3 vies, le
dernier en jeu gagne. Puis le bouclier (issue #18, section « Bouclier »). Pas encore : esquive, saisie, accroche au
rebord, bots, menus, autorité serveur du déplacement (issue #7). Coups, valeurs et formule d'éjection sont conçus pour ce jeu.

La structure complète du moveset, elle, est arrêtée (issue #27) : les 21 emplacements sont réservés dans le code, 9
sont remplis. La section suivante dit lesquels et ce qu'il reste.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.Combat.Types` | Format d'un coup, d'une zone, d'une pose, d'une éjection |
| `Shared.Characters.<id>.Moves` | Kit d'un personnage : une table par coup |
| `Shared.CombatConfig` | Réglages communs : vies, tampons d'entrée, éjection, étourdissement, réseau, noms d'attributs |
| `Shared.Combat.Moves` | Pur : emplacements du kit, choix du coup selon les entrées, phases image par image, contrôle des données |
| `Shared.Combat.Hitboxes` | Pur : zone placée dans le plan, boîte d'un combattant, recouvrement |
| `Shared.Combat.Knockback` | Pur : pourcentage, vitesse et direction d'éjection, étourdissement, arrêt sur image, stats du vol |
| `Shared.Combat.Fighter` | Pur : machine à états du combattant, au-dessus de `Shared.Movement` ; coups portés et reçus |
| `Shared.Combat.HitValidation` | Pur : ce que le serveur contrôle dans une annonce de client (coup, coup porté, bouclier) |
| `Shared.Combat.Shield`, `Shared.ShieldConfig` | Pur : coup bloqué, casse, taille de la bulle, réserve vue par le serveur ; réglages du bouclier |
| `Shared.Combat.Match` | Pur : vies, élimination, fin de partie, vainqueur |
| `Shared.Combat.EjectionMeter` | Pur : relevé d'une éjection (sonde, outil de mesure) |
| `Shared.CombatPresets`, `Shared.CombatTuning` | Préréglages globaux à comparer en jeu (aucun en ce moment), et réglages en vigueur dans la partie |
| `Client.MovementController` | Fait tourner `Fighter.step` pour le joueur local et pose son personnage |
| `Client.CombatController` | Annonce les coups, détecte ceux qui touchent, applique les éjections reçues |
| `Client.PoseController` | Joue les poses provisoires de tous les combattants |
| `Client.HudController` | Pourcentage et vies de chaque combattant, bandeau de fin de partie |
| `Client.ShieldDisplay` | Bulle du bouclier de chaque combattant, repère d'étourdissement après une casse |
| `Server.CombatService` | Reçoit les annonces, les valide, calcule dégâts et éjection |
| `Server.MatchService` | Applique les règles de la partie et publie son état (`ReplicatedStorage.MatchState`) |
| `Server.FighterSpawner` | Vie perdue hors limites, réapparition invulnérable, spectateur une fois éliminé |

`Fighter.step(état, entrées, personnage, stage)` enveloppe `Movement.step` : sans attaque ni coup reçu, un combattant se
déplace exactement comme avant (test « se déplace exactement comme la simulation du mouvement »). La simulation du
déplacement n'a reçu qu'un ajout, `Movement.launch`, qui arrache un combattant à ce qu'il faisait et lui donne une
vitesse.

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
| | `DashAttack`, `SmashForward`, `SmashUp`, `SmashDown` | réservés (issue #28) |
| Attaques aériennes | `AirNeutral`, `AirForward`, `AirBack`, `AirUp`, `AirDown` | implémentés |
| Attaques spéciales | `SpecialNeutral`, `SpecialUp`, `SpecialDown` | réservés (issue #29) |
| Actions défensives et prises | `Shield` | action commune du moteur, pas un coup du kit (section « Bouclier ») |
| | `DodgeRoll`, `Grab`, `ThrowForward`, `ThrowBack` | réservés (issue #30) |

Deux absences volontaires : **pas de spécial latéral** (trois spéciaux, neutre, haut et bas) et **pas de projection
haute ni basse** (deux projections, avant et arrière).

`Moves.REQUIRED` liste les emplacements qu'un kit doit remplir aujourd'hui ; `Moves.validate` n'exige que ceux-là, et
refuse toujours un emplacement inconnu. Un emplacement réservé mais vide se traverse sans bruit :
`Moves.filledSlots(kit)` donne, dans l'ordre du moveset, ceux que le kit remplit (c'est ce que parcourt
`tools/measure-combat.luau`).

Ce que la structure réserve mais que le moteur ne sait pas encore faire — à traiter avec l'issue de chaque catégorie,
pas avant :

- **Entrées** : un seul bouton d'attaque aujourd'hui. Séparer tilt et smash demande une attaque forte, la dash attack
  demande de connaître la course au moment de l'appui, les spéciaux demandent un bouton à eux, les prises aussi.
- **Phases** : `Moves.phase` ne connaît que préparation, active, récupération. Une charge (smash) est une quatrième
  phase, et le serveur doit savoir la valider.
- **Coup qui déplace son auteur** : `Types.Move` décrit des zones, pas un déplacement imposé. Le spécial haut, qui sert
  de récupération, en a besoin — et touche donc `Shared.Movement`.
- **État partagé entre deux combattants** : la simulation fait avancer un combattant à la fois. Une saisie lie le
  preneur et le pris ; c'est la question ouverte de l'issue #30.
- **`air`** : `validate` exige que `air` soit vrai pour les seuls emplacements préfixés `Air`. Un spécial utilisable au
  sol comme en l'air ne rentrera pas dans cette règle telle quelle.

## Format d'un coup

Une table `Types.Move`, enregistrée dans le kit du personnage sous son emplacement. Durées en ticks (1/60 s), distances
en studs, position des zones par rapport aux **pieds** de l'attaquant : `x` vers l'avant (son regard), `y` vers le haut.

| Champ | Rôle |
|---|---|
| `id`, `label` | Emplacement du kit (`Moves.Slots`, c'est aussi la clé) ; nom affiché dans les outils |
| `air` | Vrai : coup aérien (élan gardé, interrompu par l'atterrissage) |
| `startup`, `active`, `recovery` | Préparation (rien ne touche), fenêtre active, récupération |
| `landingLag` | Coups aériens : ticks sans contrôle si le coup est interrompu par l'atterrissage |
| `hit` | Ce que le coup inflige : `damage`, `angle`, `baseKnockback`, `knockbackGrowth`, `hitlag`, `stun`, `away` |
| `hitboxes` | Zones, dans l'ordre de priorité : `shape` (`circle` + `radius`, ou `box` + `halfWidth`, `halfHeight`), `x`, `y` |
| `pose` | Pose provisoire : rotation de chaque articulation en degrés |

- `angle` : 0 droit devant l'attaquant, 90 vers le haut, 180 derrière lui, 270 vers le bas.
- `baseKnockback` : vitesse d'éjection (studs/s) à 0 % ; `knockbackGrowth` : vitesse ajoutée par tranche de 100 %.
- `hitlag` : arrêt sur image à l'impact ; `stun` : ticks d'étourdissement ajoutés à ceux que donne la force.
- `away` : la cible part du côté où elle se trouve, pas selon le regard de l'attaquant (coup qui frappe tout autour).
- Une zone peut porter `from` et `to` (ticks du coup pendant lesquels elle touche, par défaut toute la fenêtre active)
  et son propre `hit` (zone plus forte ou plus faible). La première zone de la liste qui recouvre la cible décide.

`Moves.validate(kit)` liste les incohérences ; un test valide le kit de chaque personnage du registre.

## Kit du premier personnage (`Characters.Novice`)

Attaque : touche `J`, bouton `X`. Chaque coup a un rôle. Le kit remplit 9 emplacements : `GroundNeutral` (Direct),
`TiltForward` (Coup d'élan), `TiltUp` (Montant), `TiltDown` (Balayage), `AirNeutral` (Toupie), `AirForward` (Fauchée),
`AirBack` (Ruade), `AirUp` (Percée), `AirDown` (Talon plongeant).

| Coup | Entrée | Rôle | Prép. / active / récup. | Dégâts | Angle | Éjection (base + croissance) | Arrêt sur image |
|---|---|---|---|---|---|---|---|
| Direct | au sol, sans direction | Le plus rapide : interrompt, ouvre un enchaînement, soulève à peine | 3 / 3 / 9 | 3 | 68° | 18 + 6 | 3 |
| Coup d'élan | au sol + direction | Lent et fort, grande portée : le coup qui sort du stage | 14 / 4 / 22 | 14 | 38° | 34 + 46 | 8 |
| Montant | au sol + haut | Anti-aérien, couvre le dessus de la tête, envoie à la verticale | 6 / 5 / 15 | 8 | 86° | 40 + 60 | 5 |
| Balayage | au sol + bas | Touche au ras du sol, loin devant, soulève la cible pour la suite | 5 / 4 / 14 | 6 | 76° | 34 + 18 | 4 |
| Toupie | en l'air, sans direction | Touche tout autour, longtemps, faible : le coup aérien sûr | 3 / 12 / 12 | 5 | 48°, du côté de la cible | 22 + 20 | 3 |
| Fauchée | en l'air + avant | Jambe devant, bonne portée : le coup aérien d'approche | 7 / 4 / 16 | 9 | 40° | 28 + 36 | 5 |
| Ruade | en l'air + arrière | Fenêtre courte, le plus fort des coups aériens à l'horizontale | 6 / 3 / 17 | 11 | 142° (derrière) | 30 + 44 | 6 |
| Percée | en l'air + haut | Poursuit une cible soulevée, l'achève près du plafond | 5 / 5 / 14 | 7 | 84° | 32 + 50 | 4 |
| Talon plongeant | en l'air + bas | Lent, touche sous les pieds, envoie vers le bas | 12 / 4 / 20 | 10 | 282° (vers le bas) | 26 + 44 | 7 |

Récupération à l'atterrissage des coups aériens : Toupie 6, Percée 7, Fauchée 9, Ruade 10, Talon plongeant 14 ticks.

## Entrées

`Client.InputReader` ajoute `up` (haut tenu), `attack` et `attackPressed` aux entrées du déplacement. `Moves.select`
choisit le coup au tick où l'appui est servi :

- **Au sol** : haut, puis bas, l'emportent sur la direction ; une direction donne le Coup d'élan **vers cette
  direction** (le combattant se retourne), rien le Direct.
- **En l'air** : haut, puis bas ; sans direction la Toupie ; direction devant soi la Fauchée, dans son dos la Ruade.
- **Haut** : `Z`, `W`, flèche haut (pas `Espace`), croix vers le haut, stick au-delà de `STICK_UP_THRESHOLD`. Ces
  touches font aussi sauter : attaque pressée **pendant la préparation du saut** (3 ticks, 50 ms) avec haut tenu
  annule le saut et donne le Montant. Plus tard, le saut est parti et c'est la Percée qui sort.
- **Coup arrière** : le personnage se retourne en l'air vers la direction tenue (`MovementConfig.AIR_TURN`), ce qui
  rendrait la Ruade inaccessible. `Fighter` retient donc depuis combien de ticks il s'est retourné en l'air : direction
  dans le dos pressée au même tick que l'attaque, ou moins de `AIR_BACK_WINDOW_TICKS` (8 ticks, 0,13 s) avant,
  donne la Ruade en reprenant l'ancien regard. Direction tenue plus longtemps : le demi-tour est acquis, c'est la
  Fauchée.
- **Bas + attaque** : un coup lancé bas tenu annule la chute rapide que ce bas vient de déclencher, et ce bas ne
  déclenche plus rien tant qu'il reste tenu (`downLock`). Sans cela le Talon plongeant atterrissait avant de toucher.
- **Tampon** : un appui reste valable `ATTACK_BUFFER_TICKS` (6 ticks) : fait en fin de récupération ou
  d'étourdissement, le coup part dès que possible. Pendant la préparation d'un saut sans haut tenu, il attend le
  décollage.

## États

`Fighter.States` : ceux du déplacement (`Movement.States`), plus les états de combat. L'attribut `MoveState` du
personnage les porte tous ; un état porte le nom de ce que le tick a simulé (un coup de N ticks est « coup » pendant
N ticks exactement).

| État | Quand | Contrôle |
|---|---|---|
| `Attack` | Coup au sol en cours | Aucun déplacement ; le combattant glisse sur son élan (freinage du sol) |
| `AirAttack` | Coup aérien en cours | Élan gardé, dérive et chute rapide possibles, regard fixe, pas de saut |
| `AttackLand` | `landingLag` ticks après un coup aérien interrompu par l'atterrissage | Aucun |
| `Tumble` | Éjecté et étourdi en l'air, ou figé par l'arrêt sur image d'un coup reçu | Influence légère de la direction |
| `Stunned` | Étourdi, posé au sol | Aucun ; glisse sur son élan |
| `Shield`, `ShieldStun`, `ShieldDrop`, `ShieldBreak` | Bouclier : voir « Bouclier » | |

Un tick (`Fighter.step`), dans l'ordre :

1. **Appui** sur attaque : il ouvre le tampon.
2. **Arrêt sur image** (`hitlag`) : rien ne bouge, ni le coup ni le corps ; à la fin, l'éjection reçue part.
3. **Étourdissement** (`hitstun`) : vol d'éjection, ou glisse au sol.
4. **Étourdissement de casse** du bouclier, puis **figement** derrière le bouclier.
5. **Récupération d'atterrissage** (`landingLag`).
6. **Baisse du bouclier** (relâché sans saut).
7. **Coup** en cours, sinon **bouclier** tenu (saut excepté), sinon départ d'un coup si le tampon est ouvert. Un coup
   au sol s'arrête si l'élan emporte le combattant hors du bord ; un coup aérien s'arrête à l'atterrissage.
8. Sinon **déplacement libre** (`Movement.step`).
9. **Réserve du bouclier** : usure s'il est levé (casse à zéro), recharge sinon.

`Fighter.step` et `Fighter.newState` prennent en dernier argument les réglages en vigueur (`Types.Tuning`,
`CombatConfig.TUNING` par défaut) : le client et le mannequin leur passent `CombatTuning.current()`, pour qu'un
préréglage de debug qui touche au bouclier s'applique.

Coups portés : `Fighter.detectHits(état, personnage, cibles)` rend les cibles que recouvre une zone active ;
`Fighter.registerHit` les marque (un coup ne touche qu'une fois chaque cible) et fige l'attaquant. Coup reçu :
`Fighter.applyHit(état, éjection)` interrompt ce que faisait la cible.

## Dégâts et éjection

Chaque combattant a un pourcentage, à 0 au départ et à chaque vie. Un coup y ajoute ses dégâts, puis éjecte.

```
vitesse = (base + croissance × pourcentage / 100) × (100 / poids) ^ 0,6 × force globale
```

- `pourcentage` : celui de la cible **après** le coup. La vitesse croît donc avec lui, et décroît avec le poids
  (`Knockback.weightFactor` : 1 au poids de référence 100 ; 0,85 à 130 ; 1,24 à 70).
- `force globale` : `CombatConfig.TUNING.knockbackScale`, **0,8** (choix de l'utilisateur du 2026-12-06, voir
  « Comparer des réglages en jeu »). Les valeurs `base + croissance` du kit s'entendent avant ce facteur.
- Direction : l'angle du coup, miroir selon le regard de l'attaquant (ou le côté de la cible pour `away`).
- **Étourdissement** : `8 + 0,42 × vitesse` ticks, plus `stun` du coup. Coup d'élan : 22 ticks à 0 %, 45 à 150 %.
- **Arrêt sur image** : `hitlag` du coup × réglage global, pour l'attaquant comme pour la cible.

Vol pendant l'étourdissement (`Knockback.tumbleStats`) : c'est la simulation du déplacement, rejouée avec des stats
d'éjection. Les collisions avec le stage sont donc celles du déplacement (murs, dessous des blocs pleins,
plateformes traversables).

| Grandeur | Valeur | Réglage |
|---|---|---|
| Gravité | 75 % de celle du personnage (90 studs/s² pour `Novice`) | `TUMBLE_GRAVITY_SCALE` |
| Vitesse de chute maximale | 110 studs/s (45 en temps normal) | `TUMBLE_MAX_FALL_SPEED` |
| Frottement horizontal | 40 studs/s² | `TUMBLE_DRAG` |
| Influence de la direction tenue | contre l'élan : frottement + 14 studs/s² ; dans son sens : rien de plus | `TUMBLE_CONTROL` |
| Dérive d'un combattant éjecté à la verticale | jusqu'à 8 studs/s | `TUMBLE_DRIFT_SPEED` |

- **Sol touché pendant l'étourdissement** : à plus de 30 studs/s de chute, le combattant **rebondit** (55 % de la
  vitesse verticale rendue, 80 % de l'horizontale gardée) et reste éjecté ; en dessous il **se pose** et finit son
  étourdissement au sol (`Stunned`), en glissant.
- **Coup vers le bas reçu au sol** : la cible repart vers le haut avec 70 % de la vitesse verticale
  (`GROUND_REFLECT`). En l'air, elle part vers le bas, plus vite qu'une chute ordinaire.
- **Reprise de contrôle** : à la fin de l'étourdissement le combattant retrouve tout (saut en l'air, coups), mais
  tant qu'il vole plus vite que sa vitesse en l'air sur l'élan de l'éjection (`launched`), cet élan continue de se
  perdre à 40 studs/s² au lieu des 10 du déplacement, et tenir la direction opposée le freine à 88 studs/s²
  (`Knockback.recoveryStats`). Le saut en l'air, lui, annule l'élan contraire à la direction tenue : c'est l'outil de
  retour vers le stage.

## Bouclier

Issue #18. Une action défensive commune à tous les personnages, pas un coup du kit : l'emplacement `Shield` du
moveset reste vide, le moteur (`Shared.Combat.Fighter`) la donne à tout le monde avec les réglages de
`Shared.ShieldConfig` (`Types.ShieldStats`, portés par `Types.Tuning.shield` pour qu'un préréglage de debug puisse
les faire varier). Si un personnage doit un jour avoir son bouclier propre, ses réglages iront dans sa table.

Touche `L`, boutons `L1`/`R1`, **tenus**. Règles retenues avec l'utilisateur le 2026-12-06 (d'après les épisodes
modernes du genre ; seul le tout premier interdisait de sauter depuis le bouclier) :

- **Au sol seulement.** En l'air, le bouton ne fait rien : le genre y donne une esquive aérienne, qui reste à faire
  (issue #30). Le bouclier se lève hors d'un coup, d'un étourdissement, d'une récupération d'atterrissage et de la
  préparation d'un saut. Le combattant s'arrête en glissant sur son élan ; glissé (ou poussé) hors du bord, le
  bouclier tombe.
- **Saut autorisé depuis le bouclier**, sans délai : le bouclier tombe et le saut part. **Rien d'autre** : ni
  marcher ni attaquer avant d'avoir baissé le bouclier. Relâché, il se baisse en `dropLag` ticks (`ShieldDrop`), sans
  protection ni action ; un appui sur attaque fait pendant la baisse est perdu.
- **Protection totale** tant qu'il est levé : la bulle protège tout le corps, sa taille ne sert qu'à montrer la
  réserve (pas de coup qui passe à côté d'une bulle réduite).
- **Réserve** (`max` points) : s'use de `holdDrain` par tick levé (figement compris), se recharge de `regen` par tick
  sinon. Un coup bloqué en retire ses dégâts × `damageScale`.
- **Coup bloqué** : ni dégâts ni éjection. Arrêt sur image du coup pour les deux, puis le défenseur est poussé à
  l'opposé de l'attaquant (`pushBase + pushPerDamage × dégâts` studs/s, freiné par le sol) et figé
  (`stunBase + stunPerDamage × dégâts` ticks, état `ShieldStun`) ; s'il tient toujours le bouclier, il reste levé.
- **Casse** : réserve à zéro (en le tenant ou sous un coup). Le coup qui casse ne fait ni dégâts ni éjection ; le
  combattant reste debout sur place, étourdi `breakStun` ticks (`ShieldBreak`, pose à lui, boule jaune au-dessus de
  la tête), puis la réserve repart à `breakRefill` (la moitié). Touché pendant cet étourdissement, il est éjecté
  normalement et en sort aussitôt avec cette moitié.

| État | Quand | Contrôle |
|---|---|---|
| `Shield` | Bouclier levé | Saut seulement |
| `ShieldStun` | Figé après un coup bloqué (arrêt sur image compris) | Aucun ; glisse sur la poussée |
| `ShieldDrop` | Baisse du bouclier relâché | Aucun |
| `ShieldBreak` | Étourdi après une casse | Aucun |

Rendu provisoire (`Client.ShieldDisplay`) : une bulle centrée sur le corps, de 1,3 stud de rayon (vide) à 3,3
(pleine), bleue pleine et rouge vide, plus claire pendant le figement d'un coup bloqué. Poses `Shield` (accroupi,
avant-bras croisés, aussi jouée pendant `ShieldStun`) et `ShieldBreak` (sonné) dans `Characters.<id>.poses`.

**Réseau et contrôle du serveur.** Le client annonce `shield` (`up`, `down` ou `break` quand sa réserve s'est vidée en
le tenant). Le serveur tient sa propre réserve (`Shield.Guard`, avancée à chaque annonce et à chaque coup avec les
mêmes formules) et refuse un bouclier levé (`HitValidation.checkShield`) pendant l'étourdissement d'une casse ou
d'une éjection reçue, réserve vide, ou avant la fin possible du dernier coup annoncé (`START_TOLERANCE_TICKS` près).
Refusé, le bouclier reste baissé pour lui : les coups touchent. Un coup annoncé baisse le bouclier. Un bouclier
tenu sans fin par un client modifié s'use quand même côté serveur et casse au bout de la réserve. Sur un bouclier
levé, le serveur calcule le coup bloqué (`Shield.block`) et l'envoie au client (`block`), qui l'applique
(`Fighter.applyBlock`) avec la réserve du serveur. Pour les autres clients, il écrit `CombatShield` sur le modèle :
`numéro:up:réserve` (levé, à l'annonce ; chaque client en déduit l'usure), `numéro:break:ticks`, vide sinon. Le
mannequin, simulé par le serveur, donne directement son état (`Combatant.guard`).

## Vies et partie

Règles dans `Shared.Combat.Match`, appliquées par `Server.MatchService`.

- 3 vies par combattant (`CombatConfig.LIVES`). Sortir des limites d'éjection en coûte une et remet le pourcentage
  à 0 ; réapparition après `GameConfig.RESPAWN_DELAY` (1 s), invulnérable `RESPAWN_INVULNERABILITY` (2 s) : un
  `ForceField` nommé `SpawnShield`, que le serveur comme les clients reconnaissent.
- Sans vie, un combattant est **éliminé** : il perd son personnage et reste spectateur (la caméra cadre ceux qui
  restent) jusqu'à la partie suivante.
- **Fin de partie** : à plusieurs, dès qu'il reste au plus un combattant en jeu, qui gagne ; seul, quand il n'a plus
  de vie (pas de vainqueur). Les coups ne comptent plus, et `MATCH_RESTART_DELAY` (5 s) plus tard tout le monde
  réapparaît avec 3 vies.
- Un joueur qui arrive en cours de partie entre avec 3 vies ; un joueur qui part est retiré (la partie peut s'en
  trouver finie).
- HUD (`Client.HudController`) : un panneau par combattant (nom, pourcentage coloré du blanc au rouge, vies), et le
  bandeau « … gagne ! » ou « Partie terminée » avec le compte à rebours.

## Réseau

Le déplacement reste simulé par chaque client (issue #7). Le serveur est la référence des pourcentages, des vies et
de l'éjection appliquée.

Un seul `RemoteEvent`, `ReplicatedStorage.Combat` :

| Sens | Message | Contenu |
|---|---|---|
| client → serveur | `start` | emplacement du coup, regard (1 ou -1) |
| client → serveur | `end` | rien : coup interrompu avant son terme (atterrissage, coup reçu) |
| client → serveur | `hit` | modèle de la cible, index de la zone |
| client → serveur | `shield` | `up`, `down` ou `break` (réserve vidée en le tenant) |
| serveur → client | `launch` | vitesse x et y, ticks d'étourdissement, ticks d'arrêt sur image |
| serveur → client | `block` | poussée x, ticks de figement (ou d'étourdissement de casse), ticks d'arrêt sur image, réserve, casse |

Déroulé : le client de l'attaquant simule son coup, cherche à chaque tick les cibles que recouvrent ses zones (là où
il les voit), se fige tout de suite (arrêt sur image) et envoie `hit`. Le serveur valide, ajoute les dégâts, calcule
l'éjection avec **son** pourcentage et le poids de la cible, et la fait appliquer : `launch` au client d'un joueur
touché (c'est sa simulation qui l'applique), ou directement à la simulation du mannequin.

Ce que le serveur contrôle (`HitValidation`, `CombatService`) :

- `start` : le coup existe dans le kit ; le coup précédent a pu se terminer (sa durée au sol, sa récupération
  d'atterrissage en l'air, à `START_TOLERANCE_TICKS` près) ; le regard vaut 1 ou -1 ; l'attaquant est en jeu.
- `hit` : un coup est en cours ; la zone existe ; l'heure du serveur tombe dans la fenêtre de la zone, arrêts sur
  image accordés déduits, à `WINDOW_TOLERANCE_TICKS` (12 ticks, 0,2 s) près ; la cible est à portée : la zone,
  placée du côté du regard annoncé et agrandie de `RANGE_TOLERANCE` (8 studs), recouvre sa boîte là où le serveur
  la voit ; la cible est en jeu, a encore une vie, n'est ni invulnérable ni déjà touchée par ce coup ; la partie
  n'est pas finie.
- `shield` levé : voir « Bouclier » (`HitValidation.checkShield`) ; sur une cible au bouclier levé, `hit` donne un coup
  bloqué au lieu de dégâts et d'éjection.
- Chaque argument est contrôlé en type ; une annonce refusée est ignorée (et écrite dans la console par la sonde).

Attributs écrits par le serveur sur le modèle d'un combattant, pour les autres clients : `CharacterId`,
`CombatMove` (`numéro:emplacement`), `CombatStun` (`numéro:ticks`) et `CombatShield` (`numéro:up:réserve` ou
`numéro:break:ticks`).

**Limites restantes** (à lever avec l'autorité serveur du déplacement, issue #7) :

- Le serveur ne sait pas si l'attaquant est au sol ou en l'air : il ne refuse pas un coup aérien annoncé au sol.
- Les tolérances sont larges : un client modifié peut toucher jusqu'à 8 studs plus loin et 0,2 s hors fenêtre.
- La cible applique elle-même son éjection : un client modifié peut l'ignorer. Son pourcentage et ses vies restent
  ceux du serveur. Même chose pour un coup bloqué et l'étourdissement d'une casse ; le serveur, lui, refuse le
  bouclier tant que dure la casse.
- Le serveur ne sait pas si le défenseur est au sol : il ne refuse pas un bouclier annoncé en l'air.
- Un bouclier levé juste avant qu'un coup arrive peut, avec la latence, être annoncé après lui : le coup touche.
- L'attaquant se fige avant la réponse du serveur : un coup refusé laisse quelques ticks d'arrêt sur image sans effet.
- La détection se fait sur les positions vues par l'attaquant : avec de la latence, un coup peut toucher une cible
  qui, de son point de vue, était déjà partie.

## Poses provisoires

En attendant les animations originales (issue #12), chaque coup porte une pose : rotations d'articulations en degrés
(`x` positif lève un membre vers l'avant, négatif vers l'arrière), suivies pour certaines d'un décalage en studs.
`Characters.<id>.poses` porte celles des états `Tumble` et `Stunned`.

`Client.PoseController` les écrit dans `Transform` des 15 `AnimationConstraint` du rig pendant
`RunService.PreSimulation`, donc après l'`Animator` : les articulations de la pose sont tournées vers elle, les autres
gardent l'animation de fond (`DefaultR15` : repos pour un coup au sol, chute pour un coup aérien). La pose se met en
place pendant la préparation, tient pendant la fenêtre active et se défait pendant la récupération.

Chaque client joue les poses de tous les combattants : celles du joueur local d'après sa simulation, celles des
autres d'après `CombatMove` et `CombatStun`, minutées sur son horloge à la réception.

## Outils de test (Studio seulement)

| Outil | Usage |
|---|---|
| Mannequin | Simulé par le serveur avec `Fighter.step`, sans entrées : il encaisse, est éjecté, sort des limites, réapparaît |
| `T`, `Y`, `U` | Téléporter le mannequin sous la souris, le retirer ou le remettre, faire défiler son pourcentage (0, 50, 100, 150 %) |
| `G` | Le mannequin tient son bouclier (il le relève dès qu'il peut) ou le relâche |
| `H` | Afficher ou cacher la boîte de chaque combattant (verte, bleue s'il est invulnérable) et les zones actives du coup local (rouges) |
| Attributs du mannequin (DataModel **Server**) | `PlanePosition` (Vector2, centre du corps), `Enabled`, `DebugPercent`, `Participant`, `DebugShield` |
| Attribut `CombatProbe` de `Workspace` (Server) | Vrai : coups validés ou refusés, coups bloqués, boucliers refusés et relevé d'éjection dans la console |

- `Participant` vrai (par défaut) : le mannequin compte dans la partie, avec 3 vies. Faux : il réapparaît sans fin et
  la partie se joue sans lui, pour enchaîner des mesures.
- Réécrire la même valeur dans un attribut ne déclenche rien : écrire `nil` puis la valeur.
- Sonde : `[éjection] Coup d'élan de … sur Mannequin à 50 % : 50.8 studs/s à 38°, étourdi 29 ticks, éloignement max
  19.0 studs (dx 19.0, dy 5.2), repos à +19.0 studs en 0.95 s`. Le relevé va de l'impact au repos au sol, ou à la
  sortie des limites. Le client écrit le même relevé pour le joueur local.

### Comparer des réglages en jeu

`Shared.CombatPresets` porte des groupes de préréglages : chaque groupe fait varier un réglage global
(`Types.Tuning`), et la lettre en cours est un attribut de `Workspace` écrit par le serveur (l'attribut du groupe,
par exemple `KnockbackPreset`), donc valable pour tous. Un préréglage remplace un nombre, ou une table entière (les
réglages du bouclier). Le bandeau du haut de l'écran les affiche avec leur touche (`COMBAT_KEYS` de
`Client.Debug.PresetSwitcher`). `A` est le réglage en place ; une fois le choix fait, reporter la valeur dans
`CombatConfig.TUNING` ou `Shared.ShieldConfig` (ou dans les coups) et **retirer le groupe et sa touche**.

**Aucun groupe en ce moment** : tous les choix sont faits, le bandeau ne montre rien (sauf un groupe de mouvement
actif, `docs/movement.md`). La mécanique reste en place pour la prochaine question de ressenti
(`Server.Debug.PresetService` crée toujours le RemoteEvent `DebugPreset`, `Shared.CombatTuning` résout une liste vide en
`CombatConfig.TUNING`) ; un test la vérifie avec un groupe d'essai. Touches libres déjà utilisées et sans conflit :
`V`, `B`, `N`. `lune run tools/measure-combat.luau Novice groupe=B` mesure un préréglage avant de le retenir.

Choix retenus, à garder en tête :

| Réglage | Retenu | Variantes comparées | Décision |
|---|---|---|---|
| Force d'éjection | × 0,8 | × 1, × 0,65 (au départ × 1, × 0,8, × 1,25) | 2026-12-06 |
| Arrêt sur image | × 1 (3 à 8 ticks selon le coup) | aucun, × 2 | 2026-12-06 |
| Bouclier | « équilibré » (`Shared.ShieldConfig`) | « généreux », « fragile » (tableau ci-dessous) | 2026-12-06 |

Force d'éjection et arrêt sur image : l'utilisateur a joué une partie de 13 minutes au réglage × 1, mais **n'a pas pu
comparer en jeu** : la touche `O` de l'outil ne répondait pas chez lui (voir les pièges). Il a retenu × 0,8 sur
recommandation, parce que le retour vers le stage est court tant qu'il n'y a pas d'accroche au rebord (issue #22),
puis a confirmé son choix en demandant de retirer ces variantes (issue #18).

Bouclier (issue #18) : les trois préréglages proposés en jeu sur la touche `N` ; « équilibré » retenu après le
playtest, bulle et poses jugées lisibles.

| Réglage | A : équilibré (retenu) | B : généreux | C : fragile |
|---|---|---|---|
| Réserve | 50 | 60 | 40 |
| Usure tenu (par tick) | 0,12 | 0,08 | 0,16 |
| Recharge baissé (par tick) | 0,08 | 0,12 | 0,06 |
| Réserve retirée par point de dégâts | × 1,2 | × 0,9 | × 1,5 |
| Figement (ticks) | 2 + 0,5 × dégâts | 2 + 0,4 × dégâts | 3 + 0,6 × dégâts |
| Poussée (studs/s) | 5 + 1,1 × dégâts | 4 + 0,9 × dégâts | 6 + 1,3 × dégâts |
| Étourdissement de casse | 150 ticks | 110 ticks | 200 ticks |
| Baisse | 8 ticks | 6 ticks | 10 ticks |

## Mesures

`lune run tools/measure-combat.luau` rejoue la simulation : cible `Novice` au repos sur le sol, sans direction tenue,
attaquant tourné vers +X. À relancer après chaque réglage.

Éloignement maximal du point d'impact (studs), réglage en place (force d'éjection × 0,8) :

| Coup | 0 % | 50 % | 100 % | 150 % |
|---|---|---|---|---|
| Direct | 1,0 | 1,3 | 1,7 | 2,2 |
| Coup d'élan | 7,6 | 19,0 | 33,8 | sorti |
| Montant | 6,8 | 19,2 | 37,7 | 62,3 |
| Balayage | 3,9 | 6,3 | 9,2 | 12,6 |
| Toupie | 1,8 | 4,0 | 7,0 | 10,9 |
| Fauchée | 4,3 | 11,2 | 20,7 | 32,4 |
| Ruade | 5,5 | 15,5 | 28,5 | sorti |
| Percée | 4,2 | 12,4 | 24,9 | 41,6 |
| Talon plongeant (cible au sol : rebond) | 1,4 | 4,4 | 9,1 | 15,4 |

Vitesse d'éjection (studs/s) et étourdissement (ticks), réglage en place :

| Coup | 0 % | 50 % | 100 % | 150 % |
|---|---|---|---|---|
| Direct | 15, 14 | 17, 15 | 19, 16 | 22, 17 |
| Coup d'élan | 32, 22 | 51, 29 | 69, 37 | 88, 45 |
| Montant | 36, 23 | 60, 33 | 84, 43 | 108, 53 |
| Balayage | 28, 20 | 35, 23 | 42, 26 | 50, 29 |
| Toupie | 18, 16 | 26, 19 | 34, 22 | 42, 26 |
| Fauchée | 25, 18 | 39, 25 | 54, 31 | 68, 37 |
| Ruade | 28, 20 | 45, 27 | 63, 34 | 81, 42 |
| Percée | 28, 20 | 48, 28 | 68, 37 | 88, 45 |
| Talon plongeant | 24, 18 | 42, 26 | 60, 33 | 77, 40 |

Pourcentage, avant le coup, à partir duquel une cible **inerte** placée au centre du sol sort des limites :

| Coup | A : en place (× 0,8) | B : × 1 | C : × 0,65 |
|---|---|---|---|
| Coup d'élan | 117 % | 77 % | 165 % |
| Ruade | 136 % | 93 % | 185 % |
| Fauchée | 180 % | 127 % | 241 % |
| Montant | 203 % | 148 % | 267 % |
| Percée | 263 % | 197 % | au-delà de 300 % |
| Toupie | au-delà de 300 % | 295 % | au-delà de 300 % |

Une cible inerte « sort » le plus souvent en glissant hors du sol puis en tombant : elle ne freine pas et ne saute
pas. Un joueur qui tient la direction du stage et garde son saut en l'air survit plus longtemps.

### Mesures en jeu

Playtest Studio du 2026-12-06 (clavier simulé par le MCP, sonde `CombatProbe`), mannequin hors partie posé à côté du
joueur, 4 pourcentages par coup. Tous les relevés sont **identiques à la simulation** (le mannequin tourne la même
fonction sur le serveur) :

- les neuf coups, 36 relevés, avec le premier réglage (force d'éjection × 1, écarté depuis) ;
- après le choix de l'utilisateur, Coup d'élan et Montant, 8 relevés, avec le réglage en place (× 0,8) : 7,6 / 19,0 /
  33,8 / sorti en 2,52 s, et 6,8 / 19,2 / 37,7 / 62,3 studs.

### Bouclier

`lune run tools/measure-combat.luau`, réglage en place (préréglage « équilibré »). Cible à 0 %, réserve pleine :

| Coup | Sans bouclier : % après, éloignement (studs) | Bloqué : % après, poussée (studs) | Figement (ticks) | Réserve retirée |
|---|---|---|---|---|
| Direct | 3 %, 1,0 | 0 %, 0,22 | 4 | 3,6 |
| Coup d'élan | 14 %, 7,6 | 0 %, 1,57 | 9 | 16,8 |
| Montant | 8 %, 6,8 | 0 %, 0,68 | 6 | 9,6 |
| Balayage | 6 %, 3,9 | 0 %, 0,47 | 5 | 7,2 |
| Toupie | 5 %, 1,8 | 0 %, 0,38 | 5 | 6,0 |
| Fauchée | 9 %, 4,3 | 0 %, 0,81 | 7 | 10,8 |
| Ruade | 11 %, 5,5 | 0 %, 1,08 | 8 | 13,2 |
| Percée | 7 %, 4,2 | 0 %, 0,57 | 6 | 8,4 |
| Talon plongeant | 10 %, 1,4 | 0 %, 0,93 | 7 | 12,0 |

Coups répétés au plus vite (durée du coup + arrêt sur image) sur un bouclier plein tenu entre deux coups, pour les
trois préréglages comparés par l'utilisateur (A retenu ; l'outil ne mesure plus que le réglage en place) :

| Préréglage | Tenu jusqu'à la casse | Recharge de vide à plein | Coups d'élan avant casse | Directs avant casse | Étourdi après casse | Baisse |
|---|---|---|---|---|---|---|
| A | 7,0 s | 10,4 s | 3 (1,6 s) | 9 (2,4 s) | 2,50 s | 8 ticks |
| B | 12,5 s | 8,3 s | 4 (2,4 s) | 15 (4,2 s) | 1,83 s | 6 ticks |
| C | 4,2 s | 11,1 s | 2 (0,8 s) | 6 (1,5 s) | 3,33 s | 10 ticks |

En jeu (playtest Studio du 2026-12-06, clavier simulé, préréglage A) : Direct bloqué par le mannequin, réserve
−3,6 et figé 4 ticks, pourcentage resté à 0 ; coup bloqué envoyé au joueur, poussée de 1,57 stud (comme la
simulation) et bouclier toujours levé ; Coup d'élan qui casse le bouclier, puis Coup d'élan pendant l'étourdissement
éjecté normalement (0 → 14 %, 7,6 studs) ; bouclier du joueur tenu jusqu'à la casse, annoncé `break` aux autres ;
saut depuis le bouclier sans baisse (`Shield` → `JumpSquat`), baisse de 8 ticks au relâchement, `J` pendant la baisse
sans effet ; touches `N` et `G` pressées au clavier simulé ; bouclier annoncé pendant un coup refusé par le serveur
(« coup en cours »). Non vérifié en jeu : un coup bloqué entre deux joueurs réels, la manette (`L1`/`R1`).

Seules les durées de sortie dépendent de la position de la cible (à × 1, Coup d'élan à 150 % : sorti en 2,87 s en jeu
avec la cible en x = -6,5 ; la simulation donne 2,87 s avec `x=-6.5` et 2,65 s au centre).

| Vérification en jeu | Résultat |
|---|---|
| Chaque coup touche le mannequin (9 coups × 4 pourcentages) | 36 sur 36 après les deux corrections ci-dessous |
| Arrêt sur image, Direct qui touche | état `Attack` pendant 0,300 s (15 + 3 ticks) ; 0,349 s avec l'ancien préréglage × 2 (15 + 6) |
| Force d'éjection, Coup d'élan à 50 % | 19,0 studs à × 0,8 (en place), 28,8 à × 1 ; Direct à 0 % : 1,5 stud à × 1, 2,4 à × 1,25 |
| Touches de debug, pressées au clavier simulé | `V` et `B` changeaient le préréglage (groupes retirés depuis), `U` le pourcentage du mannequin, `H` l'affichage des zones |
| Poses pendant un vrai coup | épaule droite à 95° pendant le Direct, 175° pendant le Montant (valeurs des données) |
| Vie perdue par le mannequin, hors limites | 3 → 2 → 1 → 0 ; réapparition 1,02 s après, invulnérable |
| Vie perdue par le joueur (sorti en courant hors du stage) | 3 → 2 → 1 → 0 ; réapparition 1,02 s après, invulnérable 2,0 s |
| Élimination et fin de partie | panneau « Éliminé », bandeau « Mannequin gagne ! », relance 5,02 s plus tard, 3 vies chacun |
| Éjection reçue par un joueur (`launch` envoyé par le serveur) | appliquée par son client : 78,1 studs/s à 40°, +59,9 studs vus du serveur |
| Vue serveur | positions du joueur et du mannequin, pourcentages, vies et attributs identiques côté serveur et côté client |

Non vérifié en jeu : un deuxième joueur réel (coup d'un joueur sur un autre, poses d'un joueur vues par un autre,
latence), et la manette.

## Ajouter un coup, un personnage

- **Régler un coup** : changer ses valeurs dans `Characters/<id>/Moves.luau`, relancer `tools/measure-combat.luau` et
  reporter les tableaux ici et dans la PR.
- **Ajouter une zone** à un coup : une ligne dans `hitboxes`, placée dans la liste selon sa priorité.
- **Remplir un emplacement réservé** (dash attack, smash, spécial, prise) : l'ajouter à `Moves.REQUIRED`, dire dans
  `Moves.select` quelles entrées le donnent, puis l'écrire dans le kit de chaque personnage — un emplacement exigé
  mais absent fait échouer le test du registre. L'emplacement lui-même est déjà dans `Moves.Slots` et
  `Moves.BY_CATEGORY` : voir « Structure du moveset » pour ce qui manque au moteur avant de pouvoir le remplir.
- **Nouvelle catégorie ou nouvel emplacement hors structure** : la structure est arrêtée (issue #27). En sortir se
  décide avec l'utilisateur, pas en passant.
- **Nouveau personnage** : `moves`, `hurtbox` et `poses` dans sa table (`Characters.Types.Character`). Le moteur ne
  change pas.

## Pièges

- **Roblox charge un personnage au-dessus des limites** (y = 103, plafond du stage de test à 95), et le client, qui
  en est propriétaire, renvoie encore cette position quelques images après que le serveur l'a posé sur son point
  d'apparition (relevé : y = 102,2, tag `Fighter` déjà posé). Avant les vies cela ne se voyait pas (une réapparition
  de plus) ; avec, le joueur commençait à 2 vies. Les limites ne sont contrôlées que sur un personnage en jeu, passé
  `GameConfig.SPAWN_GRACE` (1 s) après son apparition.
- **Un coup aérien horizontal doit descendre sous les pieds.** Le sommet d'un saut court est à 5,5 studs, une cible
  debout mesure 5,2 studs : avec des zones à hauteur de hanche, Fauchée et Ruade passaient au-dessus de la cible
  pendant le tiers central du saut (0 sur 4 en jeu). Leurs zones, et celle de la Toupie, descendent maintenant sous
  les pieds ; le test « atteignent une cible debout pendant tout un saut court » le vérifie à chaque hauteur.
- **Bas + attaque en l'air lançait aussi la chute rapide** : au sommet d'un saut, le Talon plongeant tombait à
  70 studs/s et atterrissait avant sa fenêtre active (12 ticks de préparation). D'où `downLock`.
- **Le dernier tick d'un état lui appartient.** Première version : l'état était nommé d'après ce qui restait à
  faire, si bien que le dernier tick d'un coup ou d'un étourdissement portait déjà le nom de l'état suivant.
- **Les stats d'éjection sont dérivées, pas copiées à chaque tick** : `tumbleStats` et `recoveryStats` gardent une
  table par table de stats (clé faible). Un préréglage de mouvement, qui crée une nouvelle table, a donc la sienne.
- **Sans plafond propre, un coup vers le bas n'envoie pas plus vite qu'une chute** : la simulation borne la vitesse
  de chute à `maxFallSpeed`. D'où `TUMBLE_MAX_FALL_SPEED`. À la fin de l'étourdissement, la chute revient d'un coup
  à 45 studs/s.
- **Touches de l'outil de préréglages : `O` et `I` n'ont pas répondu chez l'utilisateur**, qui n'a donc pas pu
  comparer les variantes. Cause **non établie** : au clavier simulé du MCP, `O` et `I` changent bien le préréglage
  (appui reçu avec `gameProcessed` faux, aucune action liée à ces touches, pas de `PlayerModule` chargé). Deux
  pistes : une confusion de lecture (`O` et zéro, `I` et `l` ou `1`), ou un comportement propre à un vrai clavier.
  Les touches sont passées à `V` et `B`, puis `N` pour le bouclier, toutes vérifiées au clavier simulé seulement ;
  aucune n'a été confirmée explicitement sur un vrai clavier avant le retrait des groupes (issue #18). Deux règles à
  garder : **vérifier une touche de debug en la pressant** (un attribut écrit par le MCP ne prouve
  rien sur la touche), et choisir des lettres qui ne se lisent pas comme un chiffre.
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

## Limites connues

- **Coup bas au sol sur une plateforme traversable** : bas y fait descendre. Bas et attaque pressés au même tick
  donnent le Balayage ; bas d'abord, le personnage descend et c'est le Talon plongeant qui sort.
- **Le retour vers le stage est court** : un saut en l'air, 19 studs/s en l'air, pas d'accroche au rebord. Une cible
  envoyée à plus d'une quinzaine de studs du bord, à hauteur du sol, ne revient pas.
- **Invulnérabilité** : elle dure 2 s même si le combattant attaque.
- **Zones des autres joueurs** : l'affichage de debug ne dessine que les zones du coup du joueur local.
- **Bouclier** : pas de coup qui passe à côté d'une bulle réduite, pas d'esquive aérienne (le bouton ne fait rien en
  l'air, issue #30), pas de saisie pour punir un bouclier (issue #30), pas de poussée pour l'attaquant qui frappe un
  bouclier.
- **12 emplacements du moveset sur 21 sont vides** (dash attack, smashes, spéciaux, esquive, prises ; `Shield` reste vide, le bouclier venant du moteur) : voir
  « Structure du moveset ». Conséquence la plus lourde en jeu : sans spécial haut, un combattant éjecté n'a aucun
  moyen de récupération au-delà de son saut en l'air.
