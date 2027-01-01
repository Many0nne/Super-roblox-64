-- Formes de l'interface à l'écran (issue #161) : bande biaisée, disque, losange, triangle, hexagone, faits de cadres d'après
-- Shared.ShapeGeometry, sans image. Aussi les couleurs et polices de Shared.InterfaceConfig en valeurs de Roblox. Voir docs/interface.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShapeGeometry = require(Shared.ShapeGeometry)

-- Forme dessinée : son cadre, et les pièces à peindre
export type Shape = { frame: Frame, parts: { Frame } }

local InterfaceShapes = {}

-- Cette méthode permet de convertir une couleur des réglages (RVB, 0-255) lorsqu'elle est affichée.
function InterfaceShapes.color(values: { number }): Color3
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- Cette méthode permet de convertir une police des réglages lorsqu'un texte est créé.
function InterfaceShapes.font(font: { family: string, weight: string }): Font
	return Font.new(font.family, (Enum.FontWeight :: any)[font.weight])
end

-- Cette méthode permet de créer un cadre invisible lorsqu'il ne sert qu'à placer ce qu'il contient.
function InterfaceShapes.holder(parent: Instance, x: number, y: number, width: number, height: number): Frame
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Position = UDim2.fromOffset(x, y)
	frame.Size = UDim2.fromOffset(width, height)
	frame.Parent = parent
	return frame
end

-- Cette méthode permet de dessiner une forme lorsqu'un élément est créé ; `x`, `y` : son coin haut gauche.
local function draw(parent: Instance, pieces: { ShapeGeometry.Piece }, x: number, y: number, color: Color3): Shape
	local frame = InterfaceShapes.holder(parent, x, y, 0, 0)
	local parts = {}
	for _, piece in pieces do
		local owner, left, top = frame, piece.x, piece.y
		local clip = piece.clip
		if clip then
			owner = InterfaceShapes.holder(frame, clip.x, clip.y, clip.width, clip.height)
			owner.ClipsDescendants = true
			left -= clip.x
			top -= clip.y
		end
		local part = Instance.new("Frame")
		part.AnchorPoint = Vector2.new(0.5, 0.5)
		part.BorderSizePixel = 0
		part.BackgroundColor3 = color
		part.Position = UDim2.fromOffset(left, top)
		part.Size = UDim2.fromOffset(piece.width, piece.height)
		part.Rotation = piece.rotation
		if piece.round then
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(piece.round, 0)
			corner.Parent = part
		end
		part.Parent = owner
		table.insert(parts, part)
	end
	return { frame = frame, parts = parts }
end

-- Cette méthode permet de dessiner une bande biaisée lorsqu'on crée une étiquette ou un bouton ; `grow` : son contour, dessiné à part.
function InterfaceShapes.band(
	parent: Instance,
	x: number,
	y: number,
	width: number,
	height: number,
	color: Color3,
	grow: number?
): Shape
	return draw(parent, ShapeGeometry.band(width, height, grow), x, y, color)
end

-- Cette méthode permet de dessiner des pièces déjà décrites (Shared.ShapeGeometry) lorsqu'un écran a les siennes.
function InterfaceShapes.pieces(parent: Instance, pieces: { ShapeGeometry.Piece }, color: Color3): Shape
	return draw(parent, pieces, 0, 0, color)
end

-- Cette méthode permet de dessiner la forme d'un joueur lorsqu'on crée son emblème ; `grow` : son contour, dessiné à part.
function InterfaceShapes.emblem(
	parent: Instance,
	shape: string,
	x: number,
	y: number,
	size: number,
	color: Color3,
	grow: number?
): Shape
	return draw(parent, ShapeGeometry.emblem(shape, size, grow), x, y, color)
end

-- Cette méthode permet de changer la couleur d'une forme lorsque son état change.
function InterfaceShapes.paint(shape: Shape, color: Color3)
	for _, part in shape.parts do
		part.BackgroundColor3 = color
	end
end

-- Cette méthode permet d'effacer une forme en partie lorsqu'elle apparaît en fondu.
function InterfaceShapes.fade(shape: Shape, transparency: number)
	for _, part in shape.parts do
		part.BackgroundTransparency = transparency
	end
end

return InterfaceShapes
