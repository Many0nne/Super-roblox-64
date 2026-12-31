-- Bouton du jeu dans la barre du haut de Roblox (issue #161) : une bande biaisée avec une vignette, un nom et le rappel de sa touche. Sert à
-- « Bots » (Client.BotPanel) et à « Changer » (Client.Menus.ChangeButton). Place : Shared.TopbarLayout.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterTypes = require(Shared.Characters.Types)
local InterfaceConfig = require(Shared.InterfaceConfig)
local TopbarLayout = require(Shared.TopbarLayout)

local InterfaceKit = require(script.Parent.Parent.InterfaceKit)
local InterfaceShapes = require(script.Parent.Parent.InterfaceShapes)
local MenuKit = require(script.Parent.MenuKit)

local TopbarButton = {}

-- Vignette et textes, en points
local PORTRAIT, NAME_SIZE = 32, 18
local SMALL_PORTRAIT = 28

-- Ce que montre le bouton : `character` et `color` : sa vignette (`shapes` : une autre) ; `key` : touche du clavier, `pad` : bouton de la
-- manette ; `open` : ce qu'il ouvre est ouvert
export type Content = {
	shown: boolean,
	character: CharacterTypes.Character?,
	shapes: { CharacterTypes.PortraitShape }?,
	color: Color3,
	key: string,
	pad: Enum.KeyCode?,
	open: boolean,
}
export type Button = {
	gui: ScreenGui,
	name: string,
	-- 0 : à gauche, 1 : à droite
	side: number,
	content: Content?,
	activate: () -> (),
}

-- Cette méthode permet de redessiner un bouton lorsque son contenu ou la place dans la barre change.
local function draw(button: Button)
	local content, gui = button.content, button.gui
	gui.Enabled = content ~= nil and content.shown
	gui:ClearAllChildren()
	if not content or not content.shown then
		return
	end
	local space = gui.AbsoluteSize
	local layout = TopbarLayout.fit(space.X, space.Y)
	local width = if button.side == 0 then layout.bots else layout.change
	local x = if button.side == 0 then TopbarLayout.EDGE_MARGIN else space.X - TopbarLayout.EDGE_MARGIN - width
	local y = (space.Y - layout.height) / 2
	local place = { x = x, y = y, width = width, height = layout.height, size = NAME_SIZE }
	local named = layout.named
	local side = math.min(if named then PORTRAIT else SMALL_PORTRAIT, layout.height - 8)
	local band = MenuKit.band(gui, place, if named then button.name else "", { outline = 0, padding = 4 + side + 9 })
	local background = if content.open then MenuKit.YELLOW else MenuKit.INK
	band.paint(background, if content.open then MenuKit.INK else MenuKit.WHITE, background)

	local slant = 0.325 * layout.height
	local character = content.character
	local portrait: Frame
	if character then
		local playerParts
		portrait, playerParts = InterfaceKit.portrait(band.frame, character)
		for _, part in playerParts do
			part.BackgroundColor3 = content.color
		end
	else
		portrait = InterfaceKit.shapes(band.frame, content.shapes or {})
	end
	portrait.BackgroundColor3 = MenuKit.WHITE
	portrait.Size = UDim2.fromOffset(side, side)
	portrait.Position = UDim2.fromOffset(if named then slant + 4 + side / 2 else width / 2, layout.height / 2)
	portrait.ZIndex = 4

	local right = width - slant - 4
	if named and content.pad then
		local icon = Instance.new("ImageLabel")
		icon.BackgroundTransparency = 1
		icon.Image = UserInputService:GetImageForKeyCode(content.pad)
		icon.AnchorPoint = Vector2.new(1, 0.5)
		icon.Position = UDim2.fromOffset(right, layout.height / 2)
		icon.Size = UDim2.fromOffset(22, 22)
		icon.ZIndex = 4
		icon.Parent = band.frame
	elseif named and content.key ~= "" then
		MenuKit.text(band.frame, {
			text = content.key,
			size = NAME_SIZE,
			x = right,
			y = layout.height / 2,
			color = if content.open then MenuKit.INK else InterfaceShapes.color(InterfaceConfig.YELLOW),
			align = Enum.TextXAlignment.Right,
			layer = 4,
		})
	end
	MenuKit.hit(gui, { id = button.name, x = x, y = y, width = width, height = layout.height }, 5, button.activate)
end

-- Cette méthode permet de créer un bouton lorsque le client démarre. `side` : 0 à gauche, 1 à droite.
function TopbarButton.create(playerGui: Instance, id: string, name: string, side: number, onActivated: () -> ()): Button
	local gui = Instance.new("ScreenGui")
	gui.Name = id .. "Button"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false
	local button: Button = { gui = gui, name = name, side = side, activate = onActivated }
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		draw(button)
	end)
	gui.Parent = playerGui
	return button
end

-- Cette méthode permet de mettre à jour un bouton lorsque ce qu'il montre change ; identique, il n'est pas redessiné.
function TopbarButton.update(button: Button, content: Content)
	local before = button.content
	local same = before ~= nil
	for key in { shown = 1, character = 1, color = 1, key = 1, pad = 1, open = 1 } do
		same = same and (before :: any)[key] == (content :: any)[key]
	end
	button.content = content
	if not same then
		draw(button)
	end
end

return TopbarButton
