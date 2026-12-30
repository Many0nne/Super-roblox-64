-- Réglages de l'éjection aux règles de Super Smash Bros. (Nintendo 64) (issue #112), en comparaison avec l'éjection en place.
-- Valeurs relevées dans sa décompilation publique, gardées dans ses unités (longueurs en unités, durées en images de 1/60 s) ;
-- aucun code repris. Paramètres de chaque coup : champ `push` du kit. Voir docs/combat.md, « Éjection de la référence ».
local EjectionConfig = {
	-- Seule conversion : studs par unité (5,2 studs pour 399 unités, la même que le déplacement, docs/movement.md). Toutes les
	-- valeurs en studs de Shared.Combat.Ejection en sortent
	STUDS_PER_UNIT = 5.2 / 399,

	-- Réglage de l'éjection (Types.Tuning.ejection) : celle en place, ou celle de la référence
	Rules = table.freeze({ Current = "current", Reference = "reference" }),

	-- Force = ((p × percent + p × dégâts × cross) × poids × scale + constant) × croissance / 100 + base, au plus `max`.
	-- `p` : pourcentage après le coup. Force fixe w : la même, avec p = 1 et `fixedDamage` × w à la place des dégâts, sans `percent`
	FORCE = { percent = 0.1, cross = 0.05, scale = 1.4, constant = 18, fixedDamage = 10, max = 2500 },
	-- Force pour une image d'étourdissement (partie entière, 1 au moins)
	FORCE_PER_STUN_TICK = 1.875,
	-- Force à partir de laquelle un coup envoie en l'air et met à terre : la règle de CombatConfig.KNOCKDOWN_SPEED
	KNOCKDOWN_FORCE = 60,

	-- Angle automatique : valeur qui le demande dans le kit, puis l'angle (degrés) d'une cible en l'air, et d'une cible au sol selon
	-- la force : à plat sous `threshold`, puis de `low` à `high` sur `ramp` de force
	AUTO_ANGLE = 361,
	AUTO = { air = 43, threshold = 32, ramp = 0.1, low = 1, high = 42.5 },

	-- Poussée perdue par image, le long de sa direction : en vol, et au sol (adhérence 1,5 × frottement 4 × 0,25)
	AIR_WEAR = 1.7,
	GROUND_WEAR = 1.5,
	-- Poussée gardée au plus en touchant le sol
	GROUND_MAX = 250,
	-- Coup vers le bas qui met à terre une cible au sol : part de la vitesse verticale rendue vers le haut, au-delà de cet angle
	-- (degrés) sous l'horizontale
	REFLECT = 0.8,
	REFLECT_BELOW = 10,
}

return EjectionConfig
