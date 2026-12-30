-- Réglages de la bulle qui montre un combattant sorti de l'image (issue #121), transposés de la référence (Super Smash Bros.,
-- Nintendo 64). Longueurs du monde : ses unités, par Shared.ReferenceScale. Dessin : en points de son image, haute de
-- IMAGE_HEIGHT, à la taille 1 de la bulle. Relevé et écarts : docs/stage-camera.md, « Bulle d'un combattant hors de l'image ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

local length = ReferenceScale.length

return {
	-- Combattant sorti : le point du corps, BODY au-dessus des pieds puis INWARD vers le centre de l'image, a passé le bord. La
	-- bulle ne part que s'il est revenu de RETURN en deçà : un corps sur le bord ne la fait pas clignoter
	BODY = length(250),
	INWARD = length(250),
	RETURN = length(45),
	-- Point visé, et centre de ce que montre la bulle : cette hauteur au-dessus des pieds
	AIM = length(300),

	-- Taille : celle qu'aurait à l'image une longueur de LENS, ramenée à WINDOW points ; elle suit donc le zoom, sans dépasser
	-- MAX_SIZE
	LENS = length(600),
	MAX_SIZE = 3,
	IMAGE_HEIGHT = 220,

	-- Place gardée autour du centre, flèche comprise (× taille), et écart de plus avec les bords gauche et droit
	ROOM = 20,
	SIDE_GAP = 5,
	-- Rayon extérieur et épaisseur de l'anneau (× taille)
	RING_RADIUS = 11.2,
	RING_THICKNESS = 2.3,
	-- Fenêtre carrée où se dessine le personnage (× taille), et longueur du monde qu'elle montre
	WINDOW = 18,
	WINDOW_VIEW = length(900),
	-- Flèche : distance de sa base et de sa pointe au centre, largeur de sa base (× taille)
	ARROW_BASE = 13,
	ARROW_TIP = 19.7,
	ARROW_WIDTH = 6,

	-- Fond de la bulle (RVB) : le bleu ciel de la référence, opaque comme là-bas
	FILL_COLOR = { 174, 243, 253 },

	-- Un combattant qui apparaît n'a pas de bulle tant qu'il n'est pas entré dans l'image, ou resté ce temps (secondes) dans les
	-- limites : le moteur le charge au-dessus du stage, et la caméra met un instant à le rejoindre
	ENTRY_DELAY = 1,
}
