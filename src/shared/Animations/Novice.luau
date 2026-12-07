-- Jeu d'animations original du premier personnage : une piste propre à chaque état de déplacement, style vif (garde
-- au repos, course penchée, salto au saut en l'air), et des pistes d'entrée qui posent et tiennent une pose franche
-- aux changements d'état (départ de course, remontées). Sources : tools/animations/Novice.luau, fabriquées par
-- `lune run tools/build-animations.luau Novice` puis publiées comme assets Animation. Voir docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Animations.Types)

-- Départ de course : grand écart buste penché, posé presque sans fondu et tenu 0,15 s, puis relâché vers le cycle
local RUN_START: Types.Lead = { clip = "RunStart", duration = 0.15, fade = 0.025, release = 0.08 }

local Novice: Types.AnimationSet = {
	fade = 0.1,
	-- Sous 0,4 la marche paraît figée (personnage contre un mur, stick à peine incliné) ; au-delà de 3 les jambes
	-- ne se lisent plus
	minRate = 0.4,
	maxRate = 3,

	clips = {
		-- Garde qui rebondit sur les jambes, pieds immobiles (boucle de 0,9 s)
		Idle = { id = "rbxassetid://72335461167234" },
		-- Vitesses au sol : le pied posé recule à vitesse constante pendant tout l'appui (cinématique inverse), à la
		-- vitesse donnée par l'outil de fabrication. Les deux cycles posent le pied gauche au début du cycle.
		Walk = { id = "rbxassetid://88299192466995", groundSpeed = 8.5, cycle = "Stride" },
		Run = { id = "rbxassetid://80592496224332", groundSpeed = 24, cycle = "Stride" },
		Skid = { id = "rbxassetid://138730040869308" },
		JumpSquat = { id = "rbxassetid://75331000612261" },
		Jump = { id = "rbxassetid://107438684375104" },
		AirJump = { id = "rbxassetid://84099934557069" },
		Fall = { id = "rbxassetid://140175793445898" },
		FastFall = { id = "rbxassetid://111754744244613" },
		Land = { id = "rbxassetid://93449857075934" },
		-- Pistes d'entrée (`leads` des états)
		RunStart = { id = "rbxassetid://100352530008799" },
		SkidRecover = { id = "rbxassetid://87153506443006" },
		LandRecover = { id = "rbxassetid://133330024994507" },
	},

	states = {
		-- Après un freinage ou une réception, une remontée (rebond au-delà de la garde) précède la garde
		Idle = {
			clip = "Idle",
			fade = 0.15,
			leads = {
				Skid = { clip = "SkidRecover", duration = 0.14, fade = 0.03, release = 0.1 },
				Land = { clip = "LandRecover", duration = 0.14, fade = 0.03, release = 0.1 },
			},
		},
		Walk = { clip = "Walk" },
		-- Le départ de course remplace l'accélération : plus de jambes au ralenti au démarrage, et le demi-tour finit
		-- sur cet accent. Au-delà, la vitesse de lecture ne descend pas sous 0,75 (course contre un mur).
		Run = {
			clip = "Run",
			minRate = 0.75,
			leads = { Idle = RUN_START, Walk = RUN_START, Land = RUN_START, Skid = RUN_START },
		},
		-- Freinage et demi-tour : pied avant planté, buste en arrière, atteint en 0,03 s et tenu (l'état dure 5 à
		-- 7 images)
		Skid = { clip = "Skid", fade = 0.02 },
		-- Préparation : accroupi bras en arrière ; le saut repart toujours du début
		JumpSquat = { clip = "JumpSquat", fade = 0.03, restart = true },
		Jump = { clip = "Jump", fade = 0.05 },
		-- Salto avant groupé, puis ouverture en ciseaux
		AirJump = { clip = "AirJump", fade = 0.05, restart = true },
		Fall = { clip = "Fall", fade = 0.2 },
		-- Corps gainé, bras plaqués en arrière : se distingue de la chute bras levés
		FastFall = { clip = "FastFall", fade = 0.08 },
		-- Impact recroquevillé, posé à la première image : l'état ne dure que 4 ticks
		Land = { clip = "Land", fade = 0 },

		-- États de combat : la piste sert de fond, les poses provisoires des coups tournent les articulations
		-- par-dessus (Client.PoseController, docs/combat.md)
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
	},
}

return Novice
