-- Réglages de la lecture des animations communs à tous les jeux d'animations (les pistes et la correspondance état
-- -> piste sont dans Shared.Animations).
local AnimationConfig = {
	-- Niveau de priorité (nom d'Enum.AnimationPriority) donné à toutes les pistes des combattants : au même niveau,
	-- un fondu entre deux pistes est un vrai mélange des poses (les assets par défaut ne sont pas tous au même niveau)
	TRACK_PRIORITY = "Movement",
	-- Écart de vitesse de lecture en dessous duquel une piste n'est pas réajustée (chaque réglage est répliqué)
	RATE_EPSILON = 0.02,
	-- Marge (secondes) avant la fin d'une piste non bouclée : elle y est figée sur sa dernière pose. Large devant le
	-- délai de réplication, pour que la piste ne soit pas déjà finie chez les autres joueurs quand l'ordre leur arrive
	HOLD_MARGIN = 0.15,
	-- Vitesse horizontale (studs/s) dos au regard à partir de laquelle un état prend sa variante arrière (`backClip`) :
	-- au-dessus d'un tick de contrôle aérien (saut depuis le rebord, lancé sans élan), en dessous d'un saut donné par un
	-- stick à peine incliné
	BACKWARD_SPEED = 3,
	-- Coup reçu : arrêt sur image et étourdissement (ticks) à partir desquels il se montre comme un gros coup, et part
	-- verticale de l'éjection (vitesse verticale / horizontale) à partir de laquelle il se montre comme reçu vers le haut
	HEAVY_STUN_TICKS = 32,
	UPWARD_RATIO = 2.5,
}

return AnimationConfig
