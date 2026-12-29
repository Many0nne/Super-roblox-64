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
	-- Écart (secondes) entre la piste d'un coup et la simulation au-delà duquel la piste est recalée : un tick
	MOVE_DRIFT = 1 / 60,
	-- Enfoncement (studs) d'un pied dans le sol laissé tel quel sur un modèle 3D ; au-delà, le corps est relevé
	-- (Shared.FootPlant). Au-dessus de ce que font ses propres pistes : elles ne sont jamais retouchées
	FOOT_TOLERANCE = 0.05,
}

return AnimationConfig
