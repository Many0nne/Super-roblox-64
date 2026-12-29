-- Corps R15 en blocs reconstruit hors du moteur, pour les tests et les outils de rendu : place les pièces d'après les
-- transformations d'articulations et mesure ce qu'elles couvrent, vu de profil. Chargé par Loader:require.
local Body = {}

-- Articulations du R15 en blocs (attaches relevées sur le rig commun) : pièce portée, pièce parente, attache dans le parent,
-- attache dans la pièce, taille de la pièce
local JOINTS = {
	{ "Root", "LowerTorso", "HumanoidRootPart", { 0, -1, 0 }, { 0, -0.2, 0 }, { 2, 0.4, 1 } },
	{ "Waist", "UpperTorso", "LowerTorso", { 0, 0.2, 0 }, { 0, -0.8, 0 }, { 2, 1.6, 1 } },
	{ "Neck", "Head", "UpperTorso", { 0, 0.8, 0 }, { 0, -0.6, 0 }, { 1.2, 1.2, 1.2 } },
	{ "LeftShoulder", "LeftUpperArm", "UpperTorso", { -1, 0.563, 0 }, { 0.5, 0.394, 0 }, { 1, 1.169, 1 } },
	{ "LeftElbow", "LeftLowerArm", "LeftUpperArm", { 0, -0.334, 0 }, { 0, 0.259, 0 }, { 1, 1.052, 1 } },
	{ "LeftWrist", "LeftHand", "LeftLowerArm", { 0, -0.501, 0 }, { 0, 0.125, 0 }, { 1, 0.3, 1 } },
	{ "RightShoulder", "RightUpperArm", "UpperTorso", { 1, 0.563, 0 }, { -0.5, 0.394, 0 }, { 1, 1.169, 1 } },
	{ "RightElbow", "RightLowerArm", "RightUpperArm", { 0, -0.334, 0 }, { 0, 0.259, 0 }, { 1, 1.052, 1 } },
	{ "RightWrist", "RightHand", "RightLowerArm", { 0, -0.501, 0 }, { 0, 0.125, 0 }, { 1, 0.3, 1 } },
	{ "LeftHip", "LeftUpperLeg", "LowerTorso", { -0.5, -0.2, 0 }, { 0, 0.421, 0 }, { 1, 1.217, 1 } },
	{ "LeftKnee", "LeftLowerLeg", "LeftUpperLeg", { 0, -0.401, 0 }, { 0, 0.379, 0 }, { 1, 1.193, 1 } },
	{ "LeftAnkle", "LeftFoot", "LeftLowerLeg", { 0, -0.547, 0 }, { 0, 0.102, 0 }, { 1, 0.3, 1 } },
	{ "RightHip", "RightUpperLeg", "LowerTorso", { 0.5, -0.2, 0 }, { 0, 0.421, 0 }, { 1, 1.217, 1 } },
	{ "RightKnee", "RightLowerLeg", "RightUpperLeg", { 0, -0.401, 0 }, { 0, 0.379, 0 }, { 1, 1.193, 1 } },
	{ "RightAnkle", "RightFoot", "RightLowerLeg", { 0, -0.547, 0 }, { 0, 0.102, 0 }, { 1, 0.3, 1 } },
}
Body.JOINTS = JOINTS
-- Racine d'un personnage debout à l'origine, tourné vers +X
Body.ROOT = CFrame.new(0, 3, 0) * CFrame.Angles(0, -math.pi / 2, 0)

-- Cette méthode permet de placer les pièces du corps dans le monde lorsqu'une image est exportée ou mesurée.
function Body.place(joints: { [string]: any }, root: any): { any }
	local placed = { HumanoidRootPart = root }
	local frames = {}
	for _, joint in JOINTS :: { any } do
		local name, part, parent, at, inside = table.unpack(joint)
		placed[part] = placed[parent]
			* CFrame.new(at[1], at[2], at[3])
			* (joints[name] or CFrame.new())
			* CFrame.new(-inside[1], -inside[2], -inside[3])
		table.insert(frames, placed[part])
	end
	return frames
end

-- Cette méthode permet de donner le contour convexe d'une pièce vue de profil lorsqu'on mesure ce qu'elle couvre.
function Body.outline(frame: any, size: { number }): { { number } }
	local points = {}
	for _, sx in { -0.5, 0.5 } do
		for _, sy in { -0.5, 0.5 } do
			for _, sz in { -0.5, 0.5 } do
				local p = frame * Vector3.new(sx * size[1], sy * size[2], sz * size[3])
				table.insert(points, { p.X, p.Y })
			end
		end
	end
	table.sort(points, function(a, b)
		return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
	end)
	local hull = {}
	for pass = 1, 2 do
		local base = #hull
		for index = 1, #points do
			local p = points[if pass == 1 then index else #points + 1 - index]
			while #hull >= base + 2 do
				local a, b = hull[#hull - 1], hull[#hull]
				if (b[1] - a[1]) * (p[2] - a[2]) - (b[2] - a[2]) * (p[1] - a[1]) > 1e-9 then
					break
				end
				table.remove(hull)
			end
			table.insert(hull, p)
		end
		table.remove(hull)
	end
	return hull
end

-- Cette méthode permet de donner la distance d'un point à un contour convexe lorsqu'on mesure un écart (0 : dedans).
local function distance(hull: { { number } }, x: number, y: number): number
	local inside, best = true, math.huge
	for index, a in hull do
		local b = hull[index % #hull + 1]
		local dx, dy = b[1] - a[1], b[2] - a[2]
		if dx * (y - a[2]) - dy * (x - a[1]) < 0 then
			inside = false
		end
		local t = math.clamp(((x - a[1]) * dx + (y - a[2]) * dy) / math.max(dx * dx + dy * dy, 1e-9), 0, 1)
		best = math.min(best, math.sqrt((x - a[1] - dx * t) ^ 2 + (y - a[2] - dy * t) ^ 2))
	end
	return if inside then 0 else best
end

-- Direction dans laquelle chaque coup va chercher le bord de sa zone (avant, haut, arrière, bas) ; avant par défaut
local TOWARDS = {
	TiltUp = { 0, 1 },
	SmashUp = { 0, 1 },
	AirUp = { 0, 1 },
	AirDown = { 0, -1 },
	AirBack = { -1, 0 },
}

-- Cette méthode permet de mesurer ce que le corps couvre d'une zone lorsqu'elle touche : distance du centre de la zone au
-- corps (membres et tête), et ce qui manque pour atteindre son bord le plus lointain dans la direction du coup.
function Body.cover(frames: { any }, hitbox: any, slot: string): (number, number)
	local towards = TOWARDS[slot] or { if hitbox.x < -0.5 then -1 else 1, 0 }
	local half = if hitbox.shape == "circle"
		then hitbox.radius
		else hitbox.halfWidth * math.abs(towards[1]) + hitbox.halfHeight * math.abs(towards[2])
	local far = hitbox.x * towards[1] + hitbox.y * towards[2] + half
	local gap, reach = math.huge, -math.huge
	for index, frame in frames do
		if index > 2 then
			local hull = Body.outline(frame, JOINTS[index][6] :: any)
			gap = math.min(gap, distance(hull, hitbox.x, hitbox.y))
			for _, p in hull do
				reach = math.max(reach, p[1] * towards[1] + p[2] * towards[2])
			end
		end
	end
	return gap, far - reach
end

-- Cette méthode permet de donner le point le plus bas du corps lorsqu'on vérifie qu'il ne traverse pas le sol (hauteur 0) ;
-- `parts` : numéros des pièces données (toutes, dans l'ordre de JOINTS, par défaut).
function Body.lowest(frames: { any }, parts: { number }?): number
	local lowest = math.huge
	for index, frame in frames do
		for _, p in Body.outline(frame, JOINTS[if parts then parts[index] else index][6] :: any) do
			lowest = math.min(lowest, p[2])
		end
	end
	return lowest
end

return Body
