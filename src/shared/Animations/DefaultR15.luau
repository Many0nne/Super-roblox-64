-- Jeu d'animations provisoire : les pistes R15 par défaut de Roblox (celles du script Animate standard), le temps de
-- valider le ressenti du mouvement. Les animations originales le remplaceront. Mesures et méthode : docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Animations.Types)

local DefaultR15: Types.AnimationSet = {
	fade = 0.1,
	-- Sous 0,4 la marche paraît figée (personnage contre un mur, stick à peine incliné) ; au-delà de 3 les jambes
	-- ne se lisent plus
	minRate = 0.4,
	maxRate = 3,

	clips = {
		Idle = { id = "rbxassetid://507766388" },
		-- Vitesses au sol mesurées en jeu sur le rig commun (sonde Client.Debug.AnimationProbe) : recul du pied d'appui
		-- quand il passe sous le corps, ramené à une lecture à vitesse 1. Les deux cycles durent 0,625 s et posent le
		-- même pied au même instant.
		Walk = { id = "rbxassetid://913402848", groundSpeed = 6.2, cycle = "Stride" },
		Run = { id = "rbxassetid://913376220", groundSpeed = 11.3, cycle = "Stride" },
		Jump = { id = "rbxassetid://507765000" },
		-- Même asset que le saut, mais piste à part : le saut en l'air repart du début de la piste, avec un fondu
		AirJump = { id = "rbxassetid://507765000" },
		Fall = { id = "rbxassetid://507767968" },
	},

	states = {
		Idle = { clip = "Idle", fade = 0.15 },
		Walk = { clip = "Walk" },
		Run = { clip = "Run" },
		Dash = { clip = "Run" },
		Turn = { clip = "Run", keepCycle = true },
		TurnRun = { clip = "Run", keepCycle = true },
		-- Freinage et demi-tour : la marche ou la course en cours continue, ralentie avec le personnage (la pose ne
		-- saute pas) ; venu d'une autre piste (atterrissage avec de l'élan), le freinage prend la course ralentie
		Skid = { clip = "Run", keepCycle = true },
		-- La préparation lance déjà la piste de saut : la pose est en place au décollage
		JumpSquat = { clip = "Jump", fade = 0.05, restart = true },
		Jump = { clip = "Jump", fade = 0.05 },
		-- Lue au ralenti : le corps reste tendu, bras le long du corps, pendant la montée, et les bras ne se lèvent
		-- qu'au sommet ; c'est ce qui distingue le saut en l'air du saut du sol (bras levés dès le décollage)
		AirJump = { clip = "AirJump", fade = 0.08, rate = 0.6 },
		Fall = { clip = "Fall", fade = 0.2 },
		-- Même piste que la chute, plus vive : les pistes par défaut n'ont pas de pose de chute rapide
		FastFall = { clip = "Fall", fade = 0.1, rate = 1.8 },
		-- Pas de piste d'atterrissage dans les pistes par défaut : retour direct à la pose de repos
		Land = { clip = "Idle", fade = 0.08 },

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
		-- Sur son socle de réapparition (issue #124)
		RebirthDown = { clip = "Idle", fade = 0 },
		RebirthStand = { clip = "Idle", fade = 0.05 },
		RebirthWait = { clip = "Idle", fade = 0.05 },
	},
}

return DefaultR15
