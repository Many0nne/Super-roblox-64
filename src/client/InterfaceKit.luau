-- Pièces communes aux boutons du jeu (Client.CharacterPicker, Client.BotPanel) : couleurs, rectangles, vignettes des personnages.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)

local InterfaceKit = {
	PANEL_COLOR = Color3.fromRGB(18, 20, 26),
	PANEL_TRANSPARENCY = 0.25,
	HOVER_COLOR = Color3.fromRGB(52, 57, 72),
	TEXT_COLOR = Color3.new(1, 1, 1),
	MUTED_COLOR = Color3.fromRGB(150, 154, 165),
	PORTRAIT_COLOR = Color3.fromRGB(196, 204, 218),
	-- Marge autour d'une vignette dans son bouton
	PORTRAIT_INSET = 5,
}

-- Cette méthode permet d'arrondir les coins d'un élément lorsqu'il est créé ; `scale` : part du petit côté, `offset` : points.
function InterfaceKit.round(parent: Instance, scale: number, offset: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, offset)
	corner.Parent = parent
end

-- Cette méthode permet de créer un rectangle uni lorsqu'on dessine un bouton ou une vignette ; `round` : arrondi, en part du
-- petit côté.
function InterfaceKit.shape(parent: Instance, size: UDim2, position: UDim2, color: Color3, round: number?): Frame
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Parent = parent
	if round then
		InterfaceKit.round(frame, round, 0)
	end
	return frame
end

-- Cette méthode permet de dessiner la vignette d'un personnage lorsque son bouton est créé ; retourne le carré et les formes à
-- la couleur du joueur.
function InterfaceKit.portrait(parent: Instance, character: CharacterTypes.Character): (Frame, { Frame })
	local square = InterfaceKit.shape(parent, UDim2.new(), UDim2.new(), InterfaceKit.PORTRAIT_COLOR, 0.18)
	square.Name = "Portrait"
	local playerParts = {}
	for index, shape in CharacterRegistry.portrait(character) do
		local color = if shape.color
			then Color3.fromRGB(shape.color[1], shape.color[2], shape.color[3])
			else InterfaceKit.TEXT_COLOR
		local part = InterfaceKit.shape(
			square,
			UDim2.fromScale(shape.w / 100, shape.h / 100),
			UDim2.fromScale(shape.x / 100, shape.y / 100),
			color,
			shape.round
		)
		part.Rotation = shape.rotation or 0
		part.ZIndex = index
		if shape.player then
			table.insert(playerParts, part)
		end
	end
	return square, playerParts
end

-- Cette méthode permet de créer un bouton lorsqu'un module en a besoin. Jamais sélectionnable : ni A, ni Entrée, ni Espace ne
-- peuvent l'activer pendant le combat.
function InterfaceKit.button(parent: Instance, name: string, order: number, radius: number): (TextButton, UIStroke)
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = ""
	button.AutoButtonColor = false
	button.Selectable = false
	button.BorderSizePixel = 0
	button.LayoutOrder = order
	InterfaceKit.round(button, 0, radius)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = button
	button.Parent = parent
	return button, stroke
end

return InterfaceKit
