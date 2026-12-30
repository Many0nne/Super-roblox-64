-- Réglages de la réapparition par le haut (issue #124) : un combattant qui a perdu une vie redescend couché sur un socle, s'y
-- relève, puis le quitte. Règles et durées relevées dans la décompilation publique de Super Smash Bros. (Nintendo 64) ; aucun code
-- repris. Durées en ticks de simulation (1/60 s) depuis le début de la descente. Voir docs/stage-camera.md, « Réapparition ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

local length = ReferenceScale.length
-- Fin du temps couché : il se relève, comme un combattant mis à terre
local RISE_TICK = 75

return {
	-- La descente part du haut des limites et ralentit jusqu'au point de retour du stage
	DESCENT_TICKS = 90,
	-- La caméra ne le suit pas avant ce tick
	FOLLOW_TICK = 45,
	RISE_TICK = RISE_TICK,
	-- Il peut agir une fois debout ; sans rien faire, le socle disparaît sous lui à MAX_TICKS
	READY_TICK = RISE_TICK + DownConfig.ACTIONS.Stand.ticks,
	MAX_TICKS = 390,
	-- Écart de côté au point de retour, selon le rang parmi ceux qui sont sur leur socle au même moment
	OFFSETS = { 0, length(-1000), length(1000), length(-2000) },
	-- Sur le socle, ses marges de caméra sont multipliées
	CAMERA_SCALE = 0.6,

	-- Protection jugée par le serveur (secondes). Un client qui tarde à prendre la main reste protégé ce temps au plus ; ensuite le
	-- temps du socle s'écoule depuis sa prise en main, avec cette marge pour le réseau. Passé ce temps, le serveur lui dit de le quitter
	DRIVE_GRACE = 10,
	NETWORK_MARGIN = 0.5,
	-- Temps laissé ensuite à un appareil figé ou lent pour obéir ; au-delà, le serveur met fin au socle sans lui
	EVICTION_GRACE = 3,
	-- Écart (studs) au trajet du socle au-delà duquel le serveur considère qu'il l'a quitté
	STRAY_TOLERANCE = 3,

	-- Attribut du modèle écrit par le serveur tant qu'il est sur son socle : WAITING (son client ne le pilote pas encore), puis
	-- l'heure du serveur (secondes) où la descente est partie ; absent sinon
	ATTRIBUTE = "Rebirth",
	WAITING = "waiting",
	-- Avec le modèle, sur GameConfig.DRIVEN_REMOTE. Du client : il vient de quitter son socle ; du serveur : il doit le quitter
	LEFT = "left",

	-- Socle : largeur, épaisseur et profondeur des deux dalles (studs) ; la première, à la couleur du joueur, porte les pieds
	SLABS = {
		{ width = 5.4, height = 0.45, depth = 3.6 },
		{ width = 3.6, height = 0.4, depth = 2.4 },
	},
	-- La dalle du dessous est de la même couleur, assombrie de cette part
	UNDERSIDE_SHADE = 0.45,
}
