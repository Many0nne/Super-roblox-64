-- Vérifie les formes de l'interface faites de rectangles (Shared.ShapeGeometry) : elles couvrent la forme voulue, pas plus, et leur
-- contour la déborde du même nombre de points partout.
return function(T, Loader)
	local loader = Loader.new()
	local ShapeGeometry = loader:require("src/shared/ShapeGeometry")

	-- Cette méthode permet de savoir si un point est peint lorsqu'on dessine les pièces d'une forme.
	local function covers(pieces, x: number, y: number): boolean
		for _, piece in pieces do
			local clip = piece.clip
			local inside = not clip
				or (x >= clip.x and x <= clip.x + clip.width and y >= clip.y and y <= clip.y + clip.height)
			local angle = -math.rad(piece.rotation)
			local dx, dy = x - piece.x, y - piece.y
			local u, v = dx * math.cos(angle) - dy * math.sin(angle), dx * math.sin(angle) + dy * math.cos(angle)
			if piece.round then
				inside = inside and u * u + v * v <= (piece.width / 2) ^ 2
			end
			if inside and math.abs(u) <= piece.width / 2 and math.abs(v) <= piece.height / 2 then
				return true
			end
		end
		return false
	end

	-- Cette méthode permet de comparer une forme à un polygone convexe (points dans le sens des aiguilles d'une montre) lorsqu'on la balaie
	-- point par point ; `grow` : distance de plus autorisée au-delà de ses côtés. Près des bords, rien n'est jugé.
	local function expectPolygon(pieces, points, grow: number, label: string)
		for x = -20, 220, 3 do
			for y = -20, 120, 3 do
				local depth = math.huge
				for index, a in points do
					local b = points[index % #points + 1]
					local length = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
					local side = ((b[1] - a[1]) * (y - a[2]) - (b[2] - a[2]) * (x - a[1])) / length
					depth = math.min(depth, side + grow)
				end
				if math.abs(depth) > 0.05 then
					T.expect(covers(pieces, x, y) == (depth > 0), string.format("%s en %d, %d", label, x, y))
				end
			end
		end
	end

	local BAND_LEAN = 40 * math.tan(math.rad(18))
	local SHAPES = {
		Diamond = { { 50, 0 }, { 100, 50 }, { 50, 100 }, { 0, 50 } },
		Triangle = { { 50, 4 }, { 100, 92 }, { 0, 92 } },
		Hexagon = {
			{ 25, 50 - 25 * math.sqrt(3) },
			{ 75, 50 - 25 * math.sqrt(3) },
			{ 100, 50 },
			{ 75, 50 + 25 * math.sqrt(3) },
			{ 25, 50 + 25 * math.sqrt(3) },
			{ 0, 50 },
		},
	}

	T.describe("ShapeGeometry", function()
		T.it("dessine une bande biaisée à 18°, d'une pointe à l'autre", function()
			local points = { { BAND_LEAN, 0 }, { 200, 0 }, { 200 - BAND_LEAN, 40 }, { 0, 40 } }
			expectPolygon(ShapeGeometry.band(200, 40), points, 0, "bande")
			expectPolygon(ShapeGeometry.band(200, 40, 6), points, 6, "contour de bande")
		end)

		for name, points in SHAPES do
			T.it("dessine la forme " .. name .. " et son contour régulier", function()
				expectPolygon(ShapeGeometry.emblem(name, 100), points, 0, name)
				expectPolygon(ShapeGeometry.emblem(name, 100, 7), points, 7, "contour de " .. name)
			end)
		end

		T.it("dessine un disque, et le prend pour une forme inconnue", function()
			for _, name in { "Disc", "Inconnue" } do
				local pieces = ShapeGeometry.emblem(name, 100, 5)
				T.expect(covers(pieces, 50, -4), "contour en haut")
				T.expect(not covers(pieces, 50, -6), "rien au-delà")
				T.expect(not covers(pieces, 8, 8), "coin vide")
			end
		end)
	end)
end
