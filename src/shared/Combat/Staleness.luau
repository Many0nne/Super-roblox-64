-- Usure des coups (issue #104), en fonctions pures : un coup répété perd de la force tant qu'il est dans la file des derniers
-- coups portés par son auteur. Règle relevée dans la référence, valeurs dans CombatConfig.STALING. Le serveur seul tient les
-- files et applique le facteur (Server.CombatService). Aucun accès à workspace. Voir docs/combat.md, « Usure des coups ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Staleness = {}

-- Coup porté retenu : son identité (emplacement du kit) et le numéro de l'exécution qui a touché
export type Entry = { slot: string, number: number }
-- Derniers coups portés, le plus récent d'abord
export type Queue = { Entry }
-- File d'un combattant. Une nouvelle file remplace la table entière : un objet lancé avant n'écrit plus dans la nouvelle
export type History = { queue: Queue }
-- Exécution d'un coup : `number` est propre à chaque départ accepté ; `factor` : son usure, une fois lue (nil avant)
export type Use = { slot: string, number: number, history: History, factor: number? }

-- Suffixe de l'identité d'une riposte : un autre coup que le départ du contre, au même emplacement
local RIPOSTE_SUFFIX = ":Riposte"

-- Cette méthode permet de donner l'identité de la riposte d'un contre lorsqu'elle part.
function Staleness.riposteSlot(slot: string): string
	return slot .. RIPOSTE_SUFFIX
end

-- Cette méthode permet de donner le facteur d'usure d'un coup lorsque sa zone apparaît : le premier rang de la file qui porte
-- ce coup le donne, 1 sinon. La même exécution ne compte pas, et ne prend pas de rang si c'est la plus récente.
function Staleness.factor(queue: Queue, slot: string, number: number): number
	local factors = CombatConfig.STALING.factors
	local rank = 0
	for index, entry in queue do
		local own = entry.slot == slot and entry.number == number
		if not (own and index == 1) then
			rank += 1
		end
		if rank > #factors then
			break
		elseif entry.slot == slot and not own then
			return factors[rank]
		end
	end
	return 1
end

-- Cette méthode permet de retenir un coup lorsqu'il vient d'infliger des dégâts à un adversaire : en tête, le plus ancien sort.
-- Une exécution n'y entre qu'une fois. Retourne une nouvelle file.
function Staleness.push(queue: Queue, slot: string, number: number): Queue
	for _, entry in queue do
		if entry.slot == slot and entry.number == number then
			return queue
		end
	end
	local pushed = { { slot = slot, number = number } }
	for index = 1, math.min(#queue, CombatConfig.STALING.length - 1) do
		table.insert(pushed, queue[index])
	end
	return pushed
end

-- Cette méthode permet de calculer les dégâts d'un coup usé : arrondis au-dessus (à un millième près, pour les erreurs de
-- calcul), jamais plus que les dégâts pleins. Frais (facteur 1), ils ne changent pas, décimales comprises.
function Staleness.damage(damage: number, factor: number): number
	if factor == 1 then
		return damage
	end
	return math.min(damage, math.floor(damage * factor + 0.999))
end

-- Cette méthode permet de donner ce qu'inflige un coup usé lorsqu'il touche : seuls les dégâts changent, l'éjection en découle.
-- Le coup du kit n'est jamais modifié : c'est lui-même s'il est frais, une copie sinon.
function Staleness.hit(hit: Types.Hit, factor: number): Types.Hit
	if factor == 1 then
		return hit
	end
	local worn = table.clone(hit)
	worn.damage = Staleness.damage(hit.damage, factor)
	return worn
end

return Staleness
