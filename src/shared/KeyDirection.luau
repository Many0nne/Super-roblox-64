-- Direction de côté donnée par deux touches (clavier, croix), en fonctions pures : elle les fait valoir le stick de la
-- référence, qui n'est jamais des deux côtés à la fois et passe de l'un à l'autre sans blanc. Voir docs/movement.md, « Entrées ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)

-- `last` : dernier côté pressé ; `shown` : dernier côté donné, et ticks écoulés depuis (0 : encore tenu)
export type Keys = { last: number, shown: number, age: number }

local KeyDirection = {}

-- Cette méthode permet de créer le suivi des deux touches lorsque le lecteur d'entrées démarre.
function KeyDirection.new(): Keys
	return { last = 0, shown = 0, age = 0 }
end

-- Cette méthode permet de lire la direction lorsqu'un tick commence : `left`, `right` touches tenues, `pressed` côté pressé depuis
-- le tick précédent (0 : aucun). Les deux tenues, la dernière pressée l'emporte ; un appui plus court qu'un tick compte.
-- Retourne la direction, et le côté encore tenu pour tenu quand la touche vient d'être relâchée.
function KeyDirection.read(keys: Keys, left: boolean, right: boolean, pressed: number): (number, number)
	if pressed ~= 0 then
		keys.last = pressed
	end
	local direction = if left and right then keys.last elseif left then -1 elseif right then 1 else pressed
	if direction ~= 0 then
		keys.shown, keys.age = direction, 0
	else
		keys.age = math.min(keys.age + 1, MovementConfig.KEY_LINGER_TICKS + 1)
	end
	return direction, if keys.age <= MovementConfig.KEY_LINGER_TICKS then keys.shown else 0
end

return KeyDirection
