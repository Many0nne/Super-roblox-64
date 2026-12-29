-- Scènes de tools/preview-states.luau : qui se trouve où, ce que chacun presse, et ce qui lui arrive. `keys` : ticks montrés
-- sur la planche. `follow` : la caméra suit les combattants. Une scène = une table ; `events[tick][combattant]` donne un coup
-- (`hit`, venu de `from` : sens de la poussée) ou un coup bloqué (`block`).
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
			name = "casse",
			title = "Bouclier cassé",
			ticks = 175,
			keys = { 6, 10, 14, 20, 30, 45, 70, 110, 160 },
			A = {
				x = 0,
				facing = 1,
				input = press({ { 3, 12, { shield = true } } }),
				set = function(tick: number, state: any)
					if tick == 7 then
						state.shield = 0.05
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
			keys = { 4, 7, 10, 11, 13, 18, 26, 36, 50 },
			A = { x = 0, facing = 1, input = press({ { 5, 5, { grab = true, grabPressed = true } } }) },
		},
		{
			name = "projection_avant",
			title = "Saisie, maintien, petit coup, projection avant",
			ticks = 150,
			keys = { 11, 14, 30, 53, 55, 80, 86, 91, 100 },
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
			ticks = 105,
			keys = { 14, 30, 42, 46, 50, 53, 57, 62, 76 },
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
			A = {
				x = 0,
				facing = 1,
				input = press({ { 5, 5, { grab = true, grabPressed = true } } }),
				set = function(tick: number, state: any)
					if tick == 49 then
						state.holdLimit = 0
					end
				end,
			},
			B = {
				x = 2.2,
				facing = -1,
				set = function(tick: number, state: any)
					if tick == 49 then
						state.heldTicks = -100
					end
				end,
			},
		},
		{
			name = "coil_sol",
			title = "Gravity coil depuis le sol, chute impuissante, réception",
			ticks = 150,
			keys = { 4, 7, 9, 11, 16, 24, 45, 90, 146 },
			follow = true,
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
			cy = -4.5,
			A = { x = ledge.x, y = ledge.y, facing = 1, input = press({ { 44, 44, exit[3] } }) },
		})
	end

	-- Séquence de combat à deux : coup reçu, éjection hors du stage, retour par le rebord, bouclier, prise, projection
	table.insert(list, {
		name = "enchainement",
		title = "Combat",
		ticks = 640,
		keys = { 20, 60, 120, 200, 280, 360, 440, 520, 600 },
		follow = true,
		floor = -7,
		A = { x = -5, facing = -1 },
		B = { x = -7.2, facing = 1, percent = 35 },
	})
	return list
end
