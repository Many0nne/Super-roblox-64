-- Vérifie la validation du serveur (Shared.Combat.HitValidation) : coup annoncé connu et enchaînable, coup porté
-- dans la fenêtre active de sa zone, cible à portée plausible.
return function(T, Loader)
	local loader = Loader.new()
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Moves = loader:require("src/shared/Combat/Moves")

	local NOVICE = Characters.Novice
	local MOVES = NOVICE.moves
	local HURTBOX = NOVICE.hurtbox
	local Reasons = HitValidation.Reasons

	T.describe("HitValidation", function()
		T.it("refuse un coup qui n'existe pas dans le kit", function()
			for _, moveId in { "Inconnu", 12, false, {} } do
				local ok, reason = HitValidation.checkStart(MOVES, moveId, nil, 0)
				T.expect(not ok, "coup refusé")
				T.expectEqual(reason, Reasons.UnknownMove)
			end
			T.expect(HitValidation.checkStart(MOVES, "GroundNeutral", nil, 0), "premier coup accepté")
		end)

		T.it("refuse un coup annoncé avant la fin possible du précédent", function()
			local total = Moves.duration(MOVES.GroundForward)
			local tolerance = CombatConfig.START_TOLERANCE_TICKS
			local ok, reason = HitValidation.checkStart(MOVES, "GroundNeutral", "GroundForward", total - tolerance - 1)
			T.expect(not ok, "trop tôt")
			T.expectEqual(reason, Reasons.TooEarly)
			T.expect(
				HitValidation.checkStart(MOVES, "GroundNeutral", "GroundForward", total - tolerance),
				"à la tolérance"
			)
			T.expect(HitValidation.checkStart(MOVES, "GroundNeutral", "GroundForward", total + 30), "bien après")
		end)

		T.it("accepte un coup après un coup aérien écourté par l'atterrissage", function()
			local landingLag = MOVES.AirDown.landingLag
			T.expect(HitValidation.checkStart(MOVES, "GroundNeutral", "AirDown", landingLag))
			local ok = HitValidation.checkStart(MOVES, "GroundNeutral", "AirDown", 0)
			T.expect(not ok, "pas dans le même instant")
		end)

		T.it("refuse un coup porté sans coup en cours ou sur une zone inconnue", function()
			local ok, reason = HitValidation.checkHit(nil, 1, 5, 1, 0, 0, 2, 0, HURTBOX)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.NoMove)
			for _, index in { 0, 9, "1", 1.5 } do
				ok, reason = HitValidation.checkHit(MOVES.GroundNeutral, index, 5, 1, 0, 0, 2, 0, HURTBOX)
				T.expect(not ok)
				T.expectEqual(reason, Reasons.UnknownHitbox)
			end
		end)

		T.it("n'accepte un coup porté que dans la fenêtre active, à la tolérance près", function()
			local move = MOVES.GroundForward
			local from, to = Moves.window(move, move.hitboxes[1])
			local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
			-- Cette méthode permet de valider un coup porté au contact, à un tick donné du coup.
			local function check(tick: number)
				return HitValidation.checkHit(move, 1, tick, 1, 0, 0, 3, 0, HURTBOX)
			end
			T.expect(check(from), "début de fenêtre")
			T.expect(check(to), "fin de fenêtre")
			T.expect(check(from - tolerance), "avance tolérée")
			T.expect(check(to + tolerance), "retard toléré")
			local ok, reason = check(from - tolerance - 1)
			T.expect(not ok, "trop tôt")
			T.expectEqual(reason, Reasons.OutOfWindow)
			ok, reason = check(to + tolerance + 1)
			T.expect(not ok, "trop tard")
			T.expectEqual(reason, Reasons.OutOfWindow)
		end)

		T.it("refuse une cible hors de portée plausible, du côté du regard annoncé", function()
			local move = MOVES.GroundForward
			local tick = move.startup + 1
			local reach = move.hitboxes[1].x + move.hitboxes[1].radius + HURTBOX.halfWidth
			local margin = CombatConfig.RANGE_TOLERANCE
			-- Cette méthode permet de valider le coup d'élan d'un attaquant posé en x = 10 sur une cible posée à
			-- `offset` studs de lui, selon son regard.
			local function check(facing: number, offset: number, height: number?)
				return HitValidation.checkHit(move, 1, tick, facing, 10, 0, 10 + offset, height or 0, HURTBOX)
			end
			T.expect(check(1, reach), "à portée devant")
			T.expect(check(-1, -reach), "à portée devant, regard vers la gauche")
			T.expect(check(1, reach + margin - 0.1), "dans la marge")
			local ok, reason = check(1, reach + margin + 0.5)
			T.expect(not ok, "au-delà de la marge")
			T.expectEqual(reason, Reasons.OutOfRange)
			-- Dans le dos : la marge couvre le contact, pas la portée du coup
			T.expect(check(1, -3), "au contact dans le dos : dans la marge")
			ok = check(1, -(reach + margin - 0.1))
			T.expect(not ok, "à portée de coup mais dans le dos")
			ok = check(1, 0, 40)
			T.expect(not ok, "bien au-dessus")
			ok = HitValidation.checkHit(move, 1, tick, 1, -60, 0, 60, 0, HURTBOX)
			T.expect(not ok, "à l'autre bout du stage")
		end)
	end)
end
