-- Scènes de tools/preview-states.luau : qui se trouve où, ce que chacun presse, et ce qui lui arrive. `keys` : ticks montrés
-- sur la planche. `follow` : la caméra suit les combattants. Une scène = une table ; `events[tick][combattant]` donne un coup
-- (`hit`, venu de `from` : sens de la poussée), un coup bloqué (`block`) ou son attaque annulée (`rebound` : ses dégâts).
return function(novice: any, _fighter: any): { any }
	local moves = novice.moves
	local light, heavy = moves.GroundNeutral.hit, moves.SmashForward.hit
	local launcher = moves.SmashUp.hit
	local idle = 8

	-- Cette méthode permet de presser des touches pendant des intervalles de ticks lorsqu'on décrit une scène.
	local function press(steps: { any })
		return function(tick: number)
			local input = {}
			for _, step in steps do
				if tick >= step[1] and tick <= step[2] then
					for key, value in step[3] do
						input[key] = value
					end
				end
			end
			return input
		end
	end

	-- Cette méthode permet de décrire un coup reçu par un combattant seul lorsqu'on compare les réactions.
	local function struck(name: string, title: string, hit: any, from: number, percent: number, more: any?)
		local scene = {
			name = name,
			title = title,
			ticks = idle + 62,
			keys = { 6, 9, 11, 14, 18, 24, 32, 44, 60 },
			follow = true,
			A = { x = 0, facing = 1, percent = percent },
			events = { [idle] = { A = { hit = hit, from = from } } },
		}
		for key, value in more or {} do
			scene[key] = value
		end
		return scene
	end

	local shielding = press({ { 5, 60, { shield = true } } })
	-- Départ accroché : lâché juste au-dessus de la position d'accroche du bord gauche
	local ledge = { x = -14.9, y = -3.4, facing = 1 }

	local list: { any } = {
		struck("petit_face", "Petit coup, de face", light, -1, 0),
		struck("petit_dos", "Petit coup, dans le dos", light, 1, 0),
		struck("gros_face", "Gros coup, de face", heavy, -1, 40),
		struck("gros_dos", "Gros coup, dans le dos", heavy, 1, 40),
		struck("gros_haut", "Gros coup, vers le haut", launcher, -1, 40),
		struck("petit_air", "Petit coup, en l'air", light, -1, 0, { A = { x = 0, y = 9, facing = 1 } }),
		struck("rebond", "Rabattu au sol : rebond, puis étourdi", moves.AirDown.hit, -1, 60, {
			A = { x = 0, y = 7, facing = 1, percent = 60 },
			ticks = 90,
			keys = { 6, 9, 12, 16, 22, 30, 40, 55, 75 },
		}),
		{
			name = "bouclier",
			title = "Bouclier : levé, coup bloqué, baissé",
			ticks = 80,
			keys = { 4, 6, 8, 14, 31, 33, 38, 63, 72 },
			A = { x = 0, facing = 1, input = shielding },
			events = { [30] = { A = { block = moves.TiltForward.hit, from = -1 } } },
		},
		{
			name = "recul",
			title = "Coup d'élan annulé par une autre attaque : pause, puis recul",
			ticks = 66,
			keys = { 18, 21, 23, 31, 33, 36, 41, 48, 56 },
			A = { x = 1, facing = 1, input = press({ { 8, 8, { attack = true, moveX = 1, run = false } } }) },
			events = { [22] = { A = { rebound = 13, from = -1 } } },
		},
		{
			name = "bouclier_entame",
			title = "Bouclier entamé : 55, 41, 30 et 15 points",
			ticks = 80,
			keys = { 10, 30, 50, 70 },
			A = {
				x = 0,
				facing = 1,
				input = press({ { 3, 80, { shield = true } } }),
				set = function(tick: number, state: any)
					local reserves = { [20] = 41, [40] = 30, [60] = 15 }
					state.shield = reserves[tick] or state.shield
				end,
			},
		},
		{
			name = "casse",
			title = "Bouclier cassé",
			ticks = 230,
			keys = { 6, 20, 34, 48, 66, 76, 100, 122, 150, 190, 220 },
			A = {
				x = 0,
				facing = 1,
				input = press({ { 3, 12, { shield = true } } }),
				set = function(tick: number, state: any)
					if tick == 7 then
						state.shield, state.shieldUp = 1, 16
					end
				end,
			},
		},
		{
			name = "roulade_avant",
			title = "Roulade avant",
			ticks = 52,
			keys = { 6, 11, 14, 17, 21, 25, 29, 34, 44 },
			follow = true,
			A = { x = 0, facing = 1, input = press({ { 4, 9, { shield = true } }, { 9, 9, { tapX = 1, moveX = 1 } } }) },
		},
		{
			name = "roulade_arriere",
			title = "Roulade arrière",
			ticks = 52,
			keys = { 6, 11, 14, 17, 21, 25, 29, 34, 44 },
			follow = true,
			A = {
				x = 0,
				facing = 1,
				input = press({ { 4, 9, { shield = true } }, { 9, 9, { tapX = -1, moveX = -1 } } }),
			},
		},
		{
			name = "esquive_air",
			title = "Esquive aérienne sur place, puis réception",
			ticks = 75,
			keys = { 4, 7, 10, 16, 24, 32, 42, 50, 58 },
			follow = true,
			A = { x = 0, y = 12, facing = 1, input = press({ { 5, 6, { shield = true } } }) },
		},
		{
			name = "esquive_dirigee",
			title = "Esquive aérienne dirigée vers le sol",
			ticks = 60,
			keys = { 4, 7, 10, 13, 16, 19, 22, 28, 40 },
			follow = true,
			A = { x = 0, y = 7, facing = 1, input = press({ { 5, 6, { shield = true, moveX = 1, down = true } } }) },
		},
		{
			name = "saisie_vide",
			title = "Saisie dans le vide",
			ticks = 60,
			keys = { 4, 7, 9, 10, 11, 13, 15, 18, 26 },
			A = { x = 0, facing = 1, input = press({ { 5, 5, { grab = true, grabPressed = true } } }) },
		},
		{
			name = "projection_avant",
			title = "Saisie, maintien, petit coup, projection avant",
			ticks = 150,
			keys = { 10, 12, 30, 53, 55, 80, 87, 94, 102 },
			cx = 2,
			A = {
				x = 0,
				facing = 1,
				input = press({
					{ 5, 5, { grab = true, grabPressed = true } },
					{ 50, 50, { attack = true, attackPressed = true } },
					{ 81, 84, { moveX = 1, tapX = 1 } },
				}),
			},
			B = { x = 2.2, facing = -1 },
		},
		{
			name = "projection_arriere",
			title = "Projection arrière",
			ticks = 120,
			keys = { 34, 44, 50, 57, 64, 71, 77, 84, 92 },
			cx = 0,
			A = {
				x = 0,
				facing = 1,
				input = press({
					{ 5, 5, { grab = true, grabPressed = true } },
					{ 40, 43, { moveX = -1, tapX = -1 } },
				}),
			},
			B = { x = 2.2, facing = -1 },
		},
		{
			name = "liberation",
			title = "Prise lâchée sans projection",
			ticks = 90,
			keys = { 14, 30, 48, 50, 52, 55, 60, 66, 80 },
			cx = 1,
			A = { x = 0, facing = 1, input = press({ { 5, 5, { grab = true, grabPressed = true } } }) },
			B = { x = 2.2, facing = -1 },
			events = { [49] = { A = { release = -14 }, B = { release = 14 } } },
		},
		{
			name = "coil_sol",
			title = "Gravity coil depuis le sol, chute impuissante, réception",
			ticks = 150,
			keys = { 4, 7, 9, 11, 16, 24, 45, 90, 146 },
			follow = true,
			lift = 1.6,
			A = {
				x = 0,
				facing = 1,
				input = press({ { 5, 5, { special = true, up = true } }, { 6, 9, { up = true } } }),
			},
		},
		{
			name = "coil_air",
			title = "Gravity coil en l'air",
			ticks = 60,
			keys = { 4, 7, 9, 11, 14, 20, 28, 38, 55 },
			follow = true,
			lift = 1.6,
			A = {
				x = 0,
				y = 10,
				facing = 1,
				input = press({ { 5, 5, { special = true, up = true } }, { 6, 9, { up = true } } }),
			},
		},
		{
			name = "bombe_sol",
			title = "Bombe posée",
			ticks = 50,
			keys = { 4, 7, 10, 12, 13, 15, 19, 25, 40 },
			A = { x = 0, facing = 1, input = press({ { 5, 5, { special = true, down = true } } }) },
		},
		{
			name = "bombe_air",
			title = "Bombe lâchée en l'air",
			ticks = 45,
			keys = { 4, 7, 10, 12, 13, 15, 19, 25, 38 },
			follow = true,
			A = { x = 0, y = 12, facing = 1, input = press({ { 5, 5, { special = true, down = true } } }) },
		},
	}
	for _, exit in
		{
			{ "remontee", "Rebord : accroché, remontée", { up = true }, { 4, 8, 20, 46, 52, 60, 66, 72, 84 }, 95 },
			{
				"roulade_rebord",
				"Rebord : roulade de remontée",
				{ shield = true },
				{ 20, 46, 50, 56, 62, 70, 78, 86, 96 },
				108,
			},
			{ "saut_rebord", "Rebord : saut", { jump = true }, { 20, 44, 46, 48, 50, 52, 56, 64, 74 }, 80 },
			{
				"attaque_rebord",
				"Rebord : attaque de remontée",
				{ attack = true, attackPressed = true },
				{ 20, 46, 52, 58, 64, 68, 70, 76, 90 },
				100,
			},
		}
	do
		table.insert(list, {
			name = exit[1],
			title = exit[2],
			keys = exit[4],
			ticks = exit[5],
			cx = -11.5,
			cy = -2.2,
			A = { x = ledge.x, y = ledge.y, facing = 1, input = press({ { 44, 44, exit[3] } }) },
		})
	end

	-- Cette méthode permet de décrire un combattant mis à terre (issue #103) par une frappe qui l'envoie en l'air, puis une façon
	-- d'en sortir. `press` : touches pendant des ticks comptés depuis l'écrasement ; `before` : tenues avant le sol
	local function downed(
		name: string,
		title: string,
		hit: any,
		from: number,
		percent: number,
		keys: { number },
		more: any?
	)
		local extra = more or {}
		local landed = nil
		local exits = extra.press or {}
		return {
			name = name,
			title = title,
			ticks = extra.ticks or 150,
			keys = keys,
			follow = true,
			A = {
				x = 60,
				facing = 1,
				percent = percent,
				input = function(tick: number, state: any)
					if state.name == "Crash" and not landed then
						landed = tick - 1
					end
					local input = {}
					if extra.before and state.name ~= "Idle" and tick > idle and not landed then
						for key, value in extra.before do
							input[key] = value
						end
					end
					for _, step in exits do
						local since = if landed then tick - landed else -1
						if since >= step[1] and since <= step[2] then
							for key, value in step[3] do
								input[key] = value
							end
						end
					end
					return input
				end,
			},
			events = { [idle] = { A = { hit = hit, from = from } } },
		}
	end
	local spike = { damage = 13, push = { angle = 60, growth = 100, base = 40 } }
	local flat = moves.SmashForward.hit
	local held = { moveX = 1, run = false }
	local away = { moveX = -1, run = false }
	local strike = { attack = true, attackPressed = true }
	for _, scene in
		{
			downed(
				"sol_dos",
				"Envol, culbute, écrasement, allongé, relevé : frappé de face",
				spike,
				-1,
				40,
				{ 24, 62, 74, 77, 81, 86, 91, 96, 102 },
				{
					press = { { 60, 60, { up = true } } },
					ticks = 190,
				}
			),
			downed(
				"sol_ventre",
				"Le même, frappé dans le dos",
				spike,
				1,
				40,
				{ 24, 62, 74, 77, 81, 86, 91, 96, 102 },
				{
					press = { { 60, 60, { up = true } } },
					ticks = 190,
				}
			),
			downed(
				"sol_plat",
				"Frappe lourde de face, allongé, relevé",
				flat,
				-1,
				40,
				{ 9, 20, 30, 40, 44, 50, 60, 80, 100 },
				{
					press = { { 40, 40, { up = true } } },
				}
			),
			downed(
				"sol_haut",
				"Envoyé vers le haut, écrasement",
				launcher,
				-1,
				40,
				{ 24, 52, 58, 62, 66, 70, 76, 100, 127 },
				{ ticks = 170 }
			),
			downed(
				"roulade_sol_avant",
				"Allongé, roulade avant",
				spike,
				-1,
				40,
				{ 70, 95, 100, 104, 108, 114, 120, 126, 134 },
				{ press = { { 30, 34, held } } }
			),
			downed(
				"roulade_sol_arriere",
				"Allongé, roulade arrière",
				spike,
				-1,
				40,
				{ 70, 95, 100, 104, 108, 114, 120, 126, 134 },
				{ press = { { 30, 34, away } } }
			),
			downed(
				"roulade_ventre_avant",
				"Sur le ventre, roulade avant",
				spike,
				1,
				40,
				{ 70, 95, 100, 104, 108, 114, 120, 126, 134 },
				{ press = { { 30, 34, held } } }
			),
			downed(
				"roulade_ventre_arriere",
				"Sur le ventre, roulade arrière",
				spike,
				1,
				40,
				{ 70, 95, 100, 104, 108, 114, 120, 126, 134 },
				{ press = { { 30, 34, away } } }
			),
			downed(
				"attaque_dos",
				"Attaque de relevé, sur le dos",
				spike,
				-1,
				40,
				{ 103, 110, 115, 122, 126, 127, 130, 132, 138 },
				{ press = { { 30, 30, strike } }, ticks = 170 }
			),
			downed(
				"attaque_ventre",
				"Attaque de relevé, sur le ventre",
				spike,
				1,
				40,
				{ 103, 110, 115, 122, 126, 127, 130, 132, 138 },
				{ press = { { 30, 30, strike } }, ticks = 170 }
			),
			downed(
				"rattrapage",
				"Rattrapage sur place",
				spike,
				-1,
				40,
				{ 44, 60, 64, 67, 70, 74, 78, 82, 88 },
				{ before = { shieldTapped = true }, ticks = 110 }
			),
			downed(
				"rattrapage_avant",
				"Rattrapage en roulant vers l'avant",
				spike,
				-1,
				40,
				{ 44, 60, 64, 67, 70, 76, 82, 90, 98 },
				{ before = { shieldTapped = true, moveX = 1 }, ticks = 120 }
			),
			downed(
				"rattrapage_arriere",
				"Rattrapage en roulant vers l'arrière",
				spike,
				-1,
				40,
				{ 44, 60, 64, 67, 70, 76, 82, 90, 98 },
				{ before = { shieldTapped = true, moveX = -1 }, ticks = 120 }
			),
		}
	do
		table.insert(list, scene)
	end

	-- Séquence de combat à deux : B (rouge) prend une frappe lourde, vole hors du stage, revient par le coil et le rebord,
	-- bloque un coup, saisit A (bleu), le frappe du genou et le projette hors du stage. Chacun réagit à ce qu'il voit
	local step, since = 1, 0
	-- Cette méthode permet de passer à l'étape suivante du combat lorsque `done` est vrai ; rend l'âge de l'étape.
	local function follow(tick: number, done: boolean): number
		if done then
			step, since = step + 1, tick
		end
		return tick - since
	end
	table.insert(list, {
		name = "enchainement",
		title = "Combat",
		ticks = 520,
		keys = { 24, 36, 60, 110, 170, 230, 300, 340, 400 },
		follow = true,
		floor = -6,
		A = {
			x = -9.4,
			facing = -1,
			input = function(tick: number, state: any, actors: any)
				local other = actors.B.state
				local gap = math.abs(other.body.x - state.body.x)
				if tick == 12 then
					return { tapX = -1, moveX = -1, attack = true, attackPressed = true }
				elseif step == 6 and state.name ~= "Attack" and since > 0 then
					-- Il s'approche du bouclier et frappe
					if gap > 2.6 then
						return { moveX = -1, run = false }
					end
					return { moveX = -1, run = false, attack = true, attackPressed = true }
				end
				return {}
			end,
		},
		B = {
			x = -11.8,
			facing = 1,
			percent = 30,
			input = function(tick: number, state: any, actors: any)
				local other, name = actors.A.state, state.name
				if step == 1 then
					follow(tick, state.hitstun > 0)
				elseif step == 2 then
					-- Éjecté : il attend de reprendre le contrôle, puis revient vers le stage
					follow(tick, state.hitstun == 0 and state.pending == nil and state.body.y < -5)
					return { moveX = if state.body.y < 6 then 1 else 0 }
				elseif step == 3 then
					local age = follow(tick, state.moveId == "SpecialUp")
					return { moveX = 1, up = age > 2, special = age > 2 and age % 2 == 1 }
				elseif step == 4 then
					follow(tick, name == "LedgeHang" and state.ticksInState > 34)
					-- Il redescend le long du bord, à portée du rebord
					return { moveX = if name == "LedgeHang" then 0 else math.clamp((-15.4 - state.body.x) * 2, -1, 1) }
				elseif step == 5 then
					local age = follow(tick, name == "Idle" and state.body.grounded)
					return { up = age < 3 }
				elseif step == 6 then
					-- Bouclier levé jusqu'au coup bloqué
					follow(tick, name == "ShieldStun")
					return { shield = true }
				elseif step == 7 then
					follow(tick, name == "Hold")
					return { shield = true, grab = name == "Shield", grabPressed = name == "Shield" }
				elseif step == 8 then
					local age = follow(tick, state.moveId == "ThrowBack")
					local back = -state.body.facing
					if age == 26 or age == 46 then
						return { attack = true, attackPressed = true }
					end
					return if age > 72 and other.held then { moveX = back, tapX = back } else {}
				end
				return {}
			end,
		},
	})
	return list
end
