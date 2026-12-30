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
	end)
end
