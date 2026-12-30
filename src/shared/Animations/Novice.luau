-- Jeu d'animations original du premier personnage : une piste propre à chaque état de déplacement, style vif (garde
-- au repos, course penchée, salto au saut en l'air), et des pistes d'entrée qui posent et tiennent une pose franche
-- aux changements d'état (départ de course, remontées). Sources : tools/animations/Novice.luau, fabriquées par
-- `lune run tools/build-animations.luau Novice` puis publiées comme assets Animation. Voir docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Animations.Types)

-- Départ de course : le buste plonge, posé presque sans fondu, puis la poussée mène au cycle ; il dure autant que le
-- départ de course de la simulation (dashTicks, 14 ticks)
local RUN_START: Types.Lead = { clip = "RunStart", duration = 0.233, fade = 0.025, release = 0.06 }
-- Sortie de freinage : au demi-tour, le personnage glisse encore dos à son regard, il se retient puis bascule ; s'il repart
-- dans le même sens, c'est un départ de course
local TURN_RUN: Types.Lead = { clip = "RunStart", backClip = "TurnRun", duration = 0.233, fade = 0.025, release = 0.06 }

local Novice: Types.AnimationSet = {
	fade = 0.1,
	-- Sous 0,4 la marche paraît figée (personnage contre un mur, stick à peine incliné) ; au-delà de 3 les jambes
	-- ne se lisent plus
	minRate = 0.4,
	maxRate = 3,

	clips = {
		-- Garde qui rebondit sur les jambes, pieds immobiles (boucle de 0,83 s)
		Idle = { id = "rbxassetid://84732131320389" },
		-- Vitesses au sol : celles de la marche et de la course du personnage, où les cycles sont lus à vitesse 1 (4,4 et
		-- 4,8 pas par seconde). En course le pied posé ne glisse pas ; en marche il glisse, pour ne pas emballer les
		-- jambes (docs/animations.md, « Cadence des jambes »). Les deux cycles posent le pied gauche au début du cycle.
		Walk = { id = "rbxassetid://117322421692366", groundSpeed = 18.77, cycle = "Stride" },
		Run = { id = "rbxassetid://83754372747094", groundSpeed = 34.41, cycle = "Stride" },
		Skid = { id = "rbxassetid://139258666854178" },
		JumpSquat = { id = "rbxassetid://111164120791983" },
		Jump = { id = "rbxassetid://80041015093382" },
		-- `finish` : le tour du salto ne se coupe pas, même si la montée est écourtée
		AirJump = { id = "rbxassetid://97085833929621", finish = 23 / 60 },
		-- Sauts arrière (`backClip` des états de saut)
		JumpBack = { id = "rbxassetid://74890192242175", finish = 23 / 60 },
		AirJumpBack = { id = "rbxassetid://118440670516939", finish = 24 / 60 },
		Fall = { id = "rbxassetid://131815926202172" },
		FastFall = { id = "rbxassetid://111754744244613" },
		Land = { id = "rbxassetid://106661637964347" },
		-- Pistes d'entrée (`leads` des états)
		RunStart = { id = "rbxassetid://76845503974678" },
		TurnRun = { id = "rbxassetid://71216968382530" },
		SkidRecover = { id = "rbxassetid://119436056907139" },
		LandRecover = { id = "rbxassetid://119110094921333" },
	},

	states = {
		-- Après un freinage ou une réception, une remontée (rebond au-delà de la garde) précède la garde ; celle du
		-- freinage tient d'abord sa pose, le temps que la glisse finisse
		Idle = {
			clip = "Idle",
			fade = 0.15,
			leads = {
				Skid = {
					clip = "SkidRecover",
					duration = 0.283,
					fade = 0.03,
					release = 0.1,
					-- Après un petit pas, la glisse est courte : seulement le redressement (6 images à partir de la
					-- 11e), sans tenir la pose basse
					brief = { clip = "SkidRecover", offset = 11 / 60, duration = 6 / 60, fade = 0.03, release = 0.1 },
				},
				Land = { clip = "LandRecover", duration = 0.15, fade = 0.03, release = 0.1 },
			},
		},
		Walk = { clip = "Walk" },
		-- Le départ de course remplace l'accélération : plus de jambes au ralenti au démarrage, et le demi-tour finit
		-- sur cet accent. Au-delà, la vitesse de lecture ne descend pas sous 0,75 (course contre un mur).
		Run = {
			clip = "Run",
			minRate = 0.75,
			leads = { Idle = RUN_START, Walk = RUN_START, Land = RUN_START, Skid = TURN_RUN },
		},
		-- Freinage et demi-tour : ramassé en arrière, jambe avant tendue, atteint en 0,03 s et tenu (l'état dure 3 ticks
		-- au demi-tour, 10 au freinage)
		Skid = { clip = "Skid", fade = 0.02 },
		-- Préparation : accroupi bras en arrière ; le saut repart toujours du début
		JumpSquat = { clip = "JumpSquat", fade = 0.03, restart = true },
		-- Vers l'avant ou sur place, une pose tenue ; dos au regard, un tour vers l'arrière
		Jump = { clip = "Jump", backClip = "JumpBack", fade = 0.05 },
		-- Salto avant groupé, ou salto arrière jambes tendues
		AirJump = { clip = "AirJump", backClip = "AirJumpBack", fade = 0.05, restart = true },
		Fall = { clip = "Fall", fade = 0.2, waits = true },
		-- Corps gainé, bras plaqués en arrière : se distingue de la chute bras écartés
		FastFall = { clip = "FastFall", fade = 0.08, waits = true },
		-- Impact recroquevillé, posé à la première image : l'état ne dure que 4 ticks
		Land = { clip = "Land", fade = 0 },

		-- États de combat : la piste sert de fond, les animations de coups et les poses provisoires tournent les
		-- articulations par-dessus (Client.PoseController, docs/combat.md)
		Attack = { clip = "Idle", fade = 0.05 },
		AirAttack = { clip = "Fall", fade = 0.05 },
		AttackLand = { clip = "Idle", fade = 0.08 },
		Tumble = { clip = "Fall", fade = 0.05, rate = 1.6 },
		Stunned = { clip = "Idle", fade = 0.05 },
		Shield = { clip = "Idle", fade = 0.05 },
		ShieldStun = { clip = "Idle", fade = 0.05 },
		ShieldDrop = { clip = "Idle", fade = 0.08 },
		ShieldBreak = { clip = "Idle", fade = 0.05 },
		-- Prises et esquives (issue #30) : poses provisoires par-dessus le repos, ou la chute en l'air
		Roll = { clip = "Idle", fade = 0.05 },
		Grab = { clip = "Idle", fade = 0.05 },
		Hold = { clip = "Idle", fade = 0.05 },
		Pummel = { clip = "Idle", fade = 0.05 },
		Throw = { clip = "Idle", fade = 0.05 },
		Held = { clip = "Idle", fade = 0.05 },
		GrabRelease = { clip = "Idle", fade = 0.08 },
		AirDodge = { clip = "Fall", fade = 0.05 },
		DodgeLand = { clip = "Idle", fade = 0.08 },
		-- Rebord (issue #22) : poses provisoires par-dessus la chute (accroché), le repos (remontée, roulade) ou le saut
		LedgeHang = { clip = "Fall", fade = 0.08, rate = 0.5 },
		LedgeClimb = { clip = "Idle", fade = 0.05 },
		LedgeRoll = { clip = "Idle", fade = 0.05 },
		LedgeJump = { clip = "Jump", fade = 0.05, restart = true },
		-- Spéciaux (issue #29) : chute impuissante sur la chute
		Helpless = { clip = "Fall", fade = 0.1 },
		-- Recul après une attaque annulée (issue #97) : geste ou pose par-dessus le repos
		Rebound = { clip = "Idle", fade = 0.05 },
		-- Mis à terre (issue #103) : gestes par-dessus la chute (culbute), puis le repos
		TumbleFall = { clip = "Fall", fade = 0.05, rate = 1.6 },
		Crash = { clip = "Idle", fade = 0.05 },
		Downed = { clip = "Idle", fade = 0.05 },
		GetUp = { clip = "Idle", fade = 0.08 },
		DownRoll = { clip = "Idle", fade = 0.05 },
		Tech = { clip = "Idle", fade = 0.05 },
		TechRoll = { clip = "Idle", fade = 0.05 },
	},
}

return Novice
