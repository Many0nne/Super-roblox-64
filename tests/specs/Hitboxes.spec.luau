-- Vérifie la géométrie des coups (Shared.Combat.Hitboxes) : placement d'une zone selon le regard, boîte d'un
-- combattant, recouvrement cercle ou boîte contre boîte.
return function(T, Loader)
	local loader = Loader.new()
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")

	local HURTBOX = { left = -0.9, right = 0.9, height = 5.2 }

	T.describe("Hitboxes", function()
		T.it("place une zone devant l'attaquant selon son regard", function()
			local hitbox = { shape = "circle", x = 2, y = 3, radius = 1.5 }
			local right = Hitboxes.place(hitbox, 10, 4, 1)
			T.expectNear(right.x, 12)
			T.expectNear(right.y, 7)
			T.expectNear(right.radius, 1.5)
			local left = Hitboxes.place(hitbox, 10, 4, -1)
			T.expectNear(left.x, 8)
			T.expectNear(left.y, 7)
		end)

		T.it("agrandit une zone de la marge demandée", function()
			local circle = Hitboxes.place({ shape = "circle", x = 0, y = 0, radius = 1 }, 0, 0, 1, 2)
			T.expectNear(circle.radius, 3)
			local box = Hitboxes.place({ shape = "box", x = 0, y = 0, halfWidth = 1, halfHeight = 0.5 }, 0, 0, 1, 2)
			T.expectNear(box.halfWidth, 3)
			T.expectNear(box.halfHeight, 2.5)
		end)

		T.it("donne la boîte d'un combattant à partir de ses pieds", function()
			local rect = Hitboxes.hurtRect(5, 12, HURTBOX)
			T.expectNear(rect.left, 4.1)
			T.expectNear(rect.right, 5.9)
			T.expectNear(rect.bottom, 12)
			T.expectNear(rect.top, 17.2)
		end)

		T.it("détecte un cercle qui touche une boîte, bords et coins compris", function()
			local rect = Hitboxes.hurtRect(0, 0, HURTBOX)
			-- Cette méthode permet de placer un cercle de rayon 1 à un point du plan lorsqu'un cas est testé.
			local function circle(x: number, y: number)
				return Hitboxes.place({ shape = "circle", x = x, y = y, radius = 1 }, 0, 0, 1)
			end
			T.expect(Hitboxes.overlaps(circle(0, 2.6), rect), "centre dans la boîte")
			T.expect(Hitboxes.overlaps(circle(1.9, 2.6), rect), "tangent au côté")
			T.expect(not Hitboxes.overlaps(circle(1.95, 2.6), rect), "à côté de la boîte")
			T.expect(Hitboxes.overlaps(circle(0, 6.2), rect), "tangent au dessus")
			T.expect(not Hitboxes.overlaps(circle(0, 6.3), rect), "au-dessus de la boîte")
			T.expect(Hitboxes.overlaps(circle(0, -0.9), rect), "sous les pieds")
			-- Coin haut droit (0,9 ; 5,2) : à 0,99 stud le cercle touche, à 1,13 non
			T.expect(Hitboxes.overlaps(circle(1.6, 5.9), rect), "près du coin")
			T.expect(not Hitboxes.overlaps(circle(1.7, 6.0), rect), "au-delà du coin")
		end)

		T.it("détecte une boîte qui chevauche une boîte", function()
			local rect = Hitboxes.hurtRect(0, 0, HURTBOX)
			-- Cette méthode permet de placer une boîte de 2 × 1 studs à un point du plan lorsqu'un cas est testé.
			local function box(x: number, y: number)
				return Hitboxes.place({ shape = "box", x = x, y = y, halfWidth = 1, halfHeight = 0.5 }, 0, 0, 1)
			end
			T.expect(Hitboxes.overlaps(box(1.9, 0.5), rect), "bord contre bord")
			T.expect(not Hitboxes.overlaps(box(1.95, 0.5), rect), "à côté")
			T.expect(Hitboxes.overlaps(box(0, 5.7), rect), "posée sur le dessus")
			T.expect(not Hitboxes.overlaps(box(0, 5.8), rect), "au-dessus")
			T.expect(not Hitboxes.overlaps(box(0, -0.6), rect), "sous les pieds")
		end)

		T.it("touche une boîte penchée là où elle est, pas dans les coins du rectangle qui la contient", function()
			-- Un bras de 2 × 0,4 stud à 45 degrés
			local half = (1 + 0.2) * math.sqrt(0.5)
			local tilt = { cos = math.sqrt(0.5), sin = math.sqrt(0.5), halfWidth = 1, halfHeight = 0.2 }
			local arm = { left = -half, right = half, bottom = -half, top = half, tilt = tilt }
			-- Cette méthode permet de poser une petite zone de chaque forme.
			local function zone(shape: string, x: number, y: number)
				return { shape = shape, x = x, y = y, radius = 0.1, halfWidth = 0.1, halfHeight = 0.1 }
			end
			for _, shape in { "cube", "circle", "box" } do
				T.expect(Hitboxes.overlaps(zone(shape, 0.6, 0.6), arm), shape .. " sur le bras")
				T.expect(not Hitboxes.overlaps(zone(shape, 0.6, -0.6), arm), shape .. " dans le coin vide")
			end
			local x, y = Hitboxes.nearest(arm, 0.6, -0.6)
			T.expectNear(math.abs(x - y), 0.2 * math.sqrt(2), 1e-6, "le bord du bras")
			T.expect(
				not Hitboxes.meets({ left = 0.5, right = 0.7, bottom = -0.7, top = -0.5 }, arm),
				"un objet non plus"
			)
		end)

		T.it("agrandit un cube d'une marge ronde : le serveur ne tolère pas plus dans les coins", function()
			local rect = { left = -1, right = 1, bottom = -1, top = 1 }
			local cube = { shape = "cube", x = 0, y = 0, radius = 1 }
			T.expect(Hitboxes.overlaps(Hitboxes.place(cube, 2, 2, 1), rect), "un cube atteint les coins")
			T.expect(not Hitboxes.overlaps(Hitboxes.place(cube, 2.1, 0, 1), rect))
			T.expect(Hitboxes.overlaps(Hitboxes.place(cube, 9.9, 0, 1, 8), rect), "8 studs de marge devant")
			T.expect(not Hitboxes.overlaps(Hitboxes.place(cube, 8, 8, 1, 8), rect), "pas 11 en diagonale")
		end)

		T.it("suit le membre tick par tick, et tient ses bouts hors de sa fenêtre", function()
			local hitbox =
				{ shape = "cube", x = 1, y = 2, radius = 1, from = 5, to = 7, path = { { 1, 2 }, { 2, 3 }, { 3, 4 } } }
			for tick, x in { [4] = 1, [5] = 1, [6] = 2, [7] = 3, [9] = 3, [6.7] = 2 } do
				T.expectEqual((Hitboxes.center(hitbox, tick)), x, "tick " .. tick)
			end
			T.expectEqual(Hitboxes.place(hitbox, 10, 0, -1, 0, 7).x, 7, "regard à gauche")
		end)
	end)
end
