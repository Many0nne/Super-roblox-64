# Bots d'entraînement

Issue #145, demande de l'utilisateur du 2026-12-30 : seul sur la place publiée, il ne pouvait rien tester. Un joueur seul ajoute et retire
des adversaires depuis l'écran, dans le jeu publié comme dans Studio. Réglages d'après le mode entraînement de la référence (Super Smash
Bros., Nintendo 64).

## À l'écran

**Dans la sélection** (`docs/interface.md`, « Menus »), avant ou pendant la partie : ajouter un bot (trois au plus), changer son personnage et son niveau
(`Facile`, `Moyen` au départ, `Difficile`), le retirer. Choisis au menu, ils entrent en jeu avec leur joueur et en sortent avec lui.

**En jeu**, bouton **« Bots »** à gauche de la barre du haut ; il ouvre un panneau juste dessous.

| Ligne | Boutons |
|---|---|
| Action | `Immobile`, `Marche`, `Saute`, `Attaque`, `Se protège`, `Se bat` : la même pour tous les bots |
| Dégâts | `0 %`, `50 %`, `100 %`, `150 %` pour les bots ; `Tous à 0 %`, joueur compris ; `Bots et niveau` ouvre la sélection |

- **Commandes** : souris, doigt, touche `R` ; à la manette, `Select` **tenu** 0,4 s (bref, il ouvre la sélection), puis croix,
  `A` pour valider, `B` pour fermer. Un clic ailleurs ferme aussi.
- **Place** : fermé, il n'occupe que la barre du haut (`Shared.TopbarLayout` la partage avec `Changer`). Ouvert, deux lignes : 146 points de haut en
  1080p, 104 sur un petit téléphone, où ses boutons font 44 points. Il passe sous les bulles des combattants hors de l'image.
- Au clavier, le panneau ouvert n'empêche pas de se battre. À la manette, la croix et `A` y servent : le combattant ne les reçoit plus
  tant qu'il est ouvert (`InputReader.setBlocked`).

## Décisions

- **Entraînement hors partie.** Avec des bots qui ne se battent pas, personne ne perd de vie et la partie ne finit pas : on répète un geste
  sans être interrompu. Les panneaux affichent « entraînement » à la place des vies. Changer de personnage y reste immédiat.
- **« Se bat » lance une vraie partie** : tout le monde réapparaît avec trois vies et 0 %, il y a un vainqueur, puis la partie suivante
  commence. Un combat sans enjeu ne dirait pas si l'on gagne. Repasser à un autre comportement ramène à l'entraînement.
- **« Combat » et « Entraînement »** (2026-12-31, issue #161) : en combat, les bots se battent ; à l'entraînement, ils reprennent le dernier geste choisi
  (immobiles au départ), et l'on ne perd pas de vie, même sans bot. Le panneau peut ensuite tout changer. Celui qui se retrouve seul après le départ
  des autres joueurs reprend ce qu'il avait choisi au menu, à la partie suivante ou en ajoutant un bot.
- **Un seul comportement pour tous les bots** : sinon une partie serait à moitié comptée. Le niveau, lui, se règle bot par bot.
- **Changer l'adversaire en pleine partie en commence une autre** : un bot neuf n'arrive pas au milieu.
- **Le pourcentage choisi est gardé** à l'entraînement : un bot éjecté réapparaît avec lui, pour essayer dix fois le même coup. En vraie partie, il
  ne se donne qu'une fois.
- **Retour sur un socle** (`docs/stage-camera.md`, « Réapparition »), comme un joueur. À l'entraînement, un bot en descend dès qu'il est debout
  (1,75 s), immobile compris, et sa protection finit là : on peut le frapper aussitôt. « Se bat » choisit son moment (5 à 45 ticks une
  fois debout, 2 s si on le guette dessous) et garde les 2 s de protection de tout le monde. Remis en jeu par le panneau, il n'est pas protégé.
- **Réservé à un joueur seul dans la partie.** Un autre joueur au menu ne change rien ; dès qu'il entre (ou s'inscrit pour la suivante), les bots partent, un
  message le dit 5 s, et le bouton disparaît jusqu'à ce que le joueur soit seul de nouveau. Deux joueurs au menu : le premier qui choisit un bot les a, et
  les perd si l'autre entre d'abord.
- **Bots l'un contre l'autre aussi** : à plusieurs, chacun vise le plus proche, comme dans une partie à quatre.

## Architecture

| Module | Rôle |
|---|---|
| `Shared.Bots.BotConfig` | Réseau, limites, textes, comportements, niveaux |
| `Shared.Bots.BotRules` | Pur : demande sensée, permise, pas trop fréquente ; place, nom, partie qui se joue |
| `Shared.Bots.BotMenu`, `Shared.TopbarLayout` | Pur : lignes du panneau, leur place et déplacement à la manette ; place des boutons dans la barre |
| `Shared.Bots.Drills` | Pur : comportements simples |
| `Shared.Bots.Brain` | Pur : le bot qui se bat |
| `Shared.Bots.Footing` | Pur : ne pas tomber, revenir, rebord, relevé ; commun aux deux |
| `Shared.Bots.Reach`, `Shared.Bots.Dice` | Pur : portée des coups lue dans les kits ; hasard à graine |
| `Server.Bots.BotService` | Demandes, création et retrait, état publié (`ReplicatedStorage.TrainingBots`) |
| `Server.Bots.BotSight` | Ce qu'un bot voit des autres |
| `Server.ServerFighter` | Combattant simulé par le serveur, commun aux bots et au mannequin de Studio |
| `Client.BotPanel`, `Client.SelectButton` | Panneau ; bouton `Select` bref ou tenu |
| `Shared.Menus.SelectionPlaces`, `Client.Menus.SelectScreen` | Choix des bots dans la sélection |

### Combattant simulé par le serveur

`Server.ServerFighter` porte tout ce que le mannequin et les bots ont en commun : corps, simulation (`Fighter.step`), coups et objets portés,
annonces aux clients, vies, réapparition. Ce qui change est donné à la création : `think` remplit les entrées du tick ; `onLaunch`, `onTick`
et `onPlaced` servent aux sondes. Il ne dépend pas de Studio. Le mannequin (`Server.Debug.TestDummy`) garde ses touches et ses attributs ; il
se retire quand un bot entre en jeu et revient quand il n'y en a plus.

### Réseau

`RemoteEvent` `TrainingBotRequest` (client → serveur) : action, valeur et détail (`BotConfig.Actions`). Le serveur ignore ce qui n'est pas proposé à
l'écran, ce que demande un joueur qui n'est pas seul, un quatrième bot, et tout ce qui dépasse
12 demandes d'affilée puis 6 par seconde. État publié en attributs du dossier `TrainingBots` (`Count`, `Behavior`, `Percent`, `Evicted`), une entrée
par bot (nom, personnage, place, niveau), et `BotsAllowed` sur chaque `Player` : s'il y a droit en ce moment. L'attribut `Training` de `MatchState` dit que les vies ne comptent pas.

## Le bot qui se bat

`Brain.think` remplit les mêmes entrées qu'un joueur : direction, boutons, impulsions. Il ne touche ni à la simulation ni aux dégâts.

**Ce qu'il voit** (`BotSight`) : la place et le regard des corps, l'attaque annoncée, le bouclier levé, l'invulnérabilité, le corps à terre ou
pendu, le pourcentage du HUD. Rien des entrées ni de la simulation d'un joueur. Et il le voit **en retard** de son temps de réaction : il
avance chacun tout droit depuis, comme on anticipe.

**Ce qu'il fait**, dans l'ordre :

1. Au-dessus du vide : direction vers le stage, saut en l'air une fois sous le bord, puis spécial haut, puis rebord. Au rebord : remontée,
   roulade ou attaque. À terre : relevé, roulade vers le centre, ou attaque si quelqu'un est tout près.
2. Une attaque vue venir, ou un adversaire trop proche : bouclier, parfois ; le Chud s'y sert aussi de son contre.
3. Un coup qui toucherait : il compare chaque coup possible, zone par zone et au bon tick, aux boîtes de sa cible à sa place prévue (mêmes formes et
   même règle que pour un coup porté, membres compris). Il préfère ce qui
   fait mal, évite ses quatre derniers coups, garde ses smashes pour une cible à 70 % et plus. Un coup qui avance (la Ruée) dont le contact
   est prévu à plus de 13 ticks (`FIGHT.trustTicks`) n'est lancé que sur une cible qui s'éloigne : sinon sa place est à deviner (issue #176).
4. Sinon il s'approche, saute, tire, attend ou recule, sans jamais marcher vers le vide.

Portées, durées et avances viennent du kit (`Reach.of`) : un coup modifié ou un personnage de plus ne demande rien ici.

**Volontairement absents**, des règles qui vont disparaître (2026-12-30) : esquive aérienne, petit coup et matraquage pendant une prise, saut
depuis le rebord. **Pas encore faits** : saisir (le serveur ne sait saisir que pour un joueur) et poser la bombe du Novice.

Tous ces réglages, niveaux compris, sont dans `BotConfig` (`LEVELS`, `FIGHT`, `FOOTING`).

| | Facile | Moyen | Difficile |
|---|---|---|---|
| Temps de réaction | 28 ticks (0,47 s) | 18 (0,30 s) | 12 (0,20 s) |
| Attente entre deux attaques | 45 à 90 ticks | 16 à 42 | 2 à 14 |
| Erreur de visée | ± 2,5 studs | ± 1,2 | ± 0,3 |
| Attaques vues qu'il bloque | 10 % | 40 % | 75 % |
| Retours sans erreur | 55 % | 85 % | 100 % |
| Chutes rattrapées | 0 % | 30 % | 75 % |

## Mesures

Studio, 2026-12-30, un client, combattants tous en mouvement :

| | Mesure |
|---|---|
| Serveur, trois bots à l'entraînement | 0,2 à 0,3 ms par image (pire image 1,6 ms) |
| Serveur, trois bots qui se battent (moyen) | 0,43 à 0,48 ms par image (pire image 2,5 ms), sur 16,7 ms |
| Téléphone simulé (Galaxy A06), trois bots difficiles | 60,0 images/s, 95e centile 18,3 ms, pire image 22 ms |
| Le même sans bot | 60,0 images/s, 95e centile 18,0 ms |

Décision d'un bot qui se bat (`Brain.think`, sous `Lune`, 15 s de combat, trois relevés) : 0,04 à 0,06 ms par tick en moyenne à deux bots, 0,08 à 0,09 à quatre, pire tick de 0,4 à 1,6. La cible n'est placée
qu'une fois par décision, et un coup trop loin de tout son corps est écarté sans regarder ses dix boîtes (`Reach.target`, `Reach.hits`) : sans cela, environ 5 fois plus.

C'est le poste de développement qui calcule : **non mesuré sur un vrai téléphone**. Contre un joueur presque immobile, trois bots moyens prennent
les trois vies en 40 s ; un seul (facile puis difficile en route), en 50 s.

Niveaux entre eux, sans Studio (`tools/measure-bots.luau`, 6 combats de 60 s, deux Novice), par minute de jeu :

| Combat | Dégâts infligés | Sorties du stage |
|---|---|---|
| Facile contre moyen | 68 contre 188 | 1,2 contre 0,2 |
| Moyen contre difficile | 98 contre 213 | 1,2 contre 0,3 |
| Facile entre eux, moyen entre eux, difficile entre eux | 112, 158, 164 en moyenne | 0,3, 0,8, 0,8 |

Aucun ne s'est jeté dans le vide. Refait avec les kits de l'issue #144 ; un test vérifie que le bot de chaque personnage touche avec chacun de ses huit coups
au sol.

Attaques en course (issues #171 et #176, `tools/measure-dash.luau 60 96`, mêmes graines, chaque personnage contre lui-même). La portée
compte l'avance du corps (Ruée du Novice vue à 12,7 studs devant au lieu de 8,5, attaque de remontée à 5,8 au lieu de 5,5), et un
contact tardif n'est plus tenté.

| Ruées : lancées, part qui touche (nombre) | Avant #171 | Portée juste seule | Avec la règle du contact tardif |
|---|---|---|---|
| Novice, moyen | 56, 54 % (30) | 119, 43 % (51) | 60, 60 % (36) |
| Novice, difficile | 89, 57 % (51) | 157, 34 % (53) | 95, 59 % (56) |
| Chud, moyen | 154, 47 % (72) | 162, 44 % (72) | 103, 62 % (64) |
| Chud, difficile | 199, 50 % (100) | 211, 48 % (101) | 160, 59 % (95) |

Contre le bot d'avant #171, dégâts par minute (nouveau contre ancien) : Novice 144,5 contre 142,0 en moyen et 159,9 contre 156,7 en
difficile, Chud 157,1 contre 155,9 en difficile (1 000 combats d'une minute chacun) ; Chud 142,6 contre 141,6 en moyen (4 000 combats).

## Régler, vérifier

- `lune run tools/measure-bots.luau [secondes] [combats]` fait jouer les niveaux entre eux sans Studio (`tests/lib/Arena.luau`), en
  quelques secondes. À relancer quand les kits changent. L'arène n'a ni l'usure, ni les attaques qui se croisent.
- `lune run tools/measure-dash.luau [secondes] [combats]` relève les attaques en course : écart au départ et part qui touche.
- Même graine, même partie : un comportement étrange se rejoue.
- Attribut `BotProbe` de `Workspace` à vrai, côté serveur : temps pris par les bots, toutes les 600 images.

## Pièges

- **Un coup lent se voit venir de plus loin** : en prenant à chaque tick le premier coup qui toucherait, le bot ne sortait presque que le Talon
  plongeant (12 ticks de préparation). D'où `eager` : une occasion se laisse passer, d'autant plus que le coup est peu tentant.
- **On ne bloque pas un Direct par réflexe** : il frappe avant n'importe quel temps de réaction. Un bot qui n'aurait que ses réflexes ne se
  protégeait jamais (0 blocage par minute) ; il lève donc aussi son bouclier d'avance quand on est tout près.
- **Une portée juste fait tirer de trop loin** : la Ruée voyant loin, le bot la lançait sur une place devinée et ratait (34 % en difficile).
  La vitesse de la cible ne suffit pas à trier : vue immobile, un contact à plus de 18 ticks ne touchait qu'à 34 à 39 % (issue #176).
- **Une zone peut bouger sans bouger sur le corps** : un coup qui avance la porte. La relire d'après son seul membre gardait la Ruée du Novice
  à sa première place (issue #171).
- **L'annonce d'une attaque reste écrite après sa fin** (`CombatMove`) : seule son arrivée compte, et la première lue peut dater.
- **Recréer l'état d'un combattant ne dit rien au combat** : posé ailleurs pendant qu'il pend au rebord ou qu'on le tient, il gardait le rebord
  occupé et restait affiché pendu. `ServerFighter` le fait oublier d'abord (`CombatService.reset`).
- **Un même appui arrive par deux chemins** (`InputAction` du panneau, `InputBegan` du combat), dans un ordre non garanti : B fermait le panneau
  et lançait le spécial. `InputReader` reste sourd jusqu'au relâchement.
- **Une réapparition prévue peut arriver après une autre** (partie relancée, bot retiré pendant l'attente) : `RebirthService.forget` et le
  numéro de partie de `MatchService` l'annulent.
- **`PreferredInput` ne change pas au premier bouton de manette** après un appui au clavier : un panneau ouvert par `Select` se parcourt à la
  manette quoi qu'il dise (`openedByPad`).
- **Clics simulés du MCP** : l'émulateur de manette se clique à 0,8 fois les coordonnées de sa capture (écran à 125 %) ; au téléphone, la barre du
  haut est à y négatif, viser ses boutons par `instance_path`.
- **Tester l'arrivée d'un second joueur** : `StudioTestService:AddPlayers(1)` côté serveur, pendant un test à un client.
- **Un bot choisi n'est pas un bot en jeu** (issue #161) : `BotService` retient les bots, et leur corps n'existe que tant que leur joueur joue. Chaque corps
  demandé porte un numéro (`body`) : retiré, changé ou parti pendant son chargement, il est jeté à l'arrivée.
- **Retirer trois bots un à un** désignait un vainqueur en route : `BotService` passe d'abord à l'entraînement.
