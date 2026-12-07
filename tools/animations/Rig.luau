-- Mesures du rig R15 en blocs commun à tous les joueurs (HumanoidDescription vide, BodyTypeScale et ProportionScale
-- à 0), relevées dans Studio sur `Players:CreateHumanoidModelFromDescription` (attaches des AnimationConstraint).
-- Repère : celui du HumanoidRootPart, `y` vers le haut, `f` vers l'avant (le rig regarde vers -Z : f = -z).
return {
	-- Hauteur des hanches (pivot de l'articulation Root, qui est aussi celui des hanches) sous le centre du
	-- HumanoidRootPart
	HIP_Y = -1,
	-- Écart latéral des hanches (x) de part et d'autre du bassin
	HIP_X = 0.5,
	-- Hanche -> genou, genou -> cheville
	THIGH = 0.8219,
	SHIN = 0.9262,
	-- Cheville -> semelle (pied à plat), et dessus du pied au-dessus de la cheville
	ANKLE_TO_SOLE = 0.2519,
	ANKLE_TO_TOP = 0.0481,
	-- Demi-longueur du pied (avant et arrière de la cheville)
	FOOT_HALF_LENGTH = 0.5,
	-- Sol sous le centre du HumanoidRootPart (RootHeight = 3 en jeu)
	GROUND_Y = -3,

	-- Articulation -> pièce animée (Part1), et pièce parente (Part0), pour l'arborescence des Pose d'une
	-- KeyframeSequence
	JOINTS = {
		Root = { part = "LowerTorso", parent = "HumanoidRootPart" },
		Waist = { part = "UpperTorso", parent = "LowerTorso" },
		Neck = { part = "Head", parent = "UpperTorso" },
		LeftShoulder = { part = "LeftUpperArm", parent = "UpperTorso" },
		LeftElbow = { part = "LeftLowerArm", parent = "LeftUpperArm" },
		LeftWrist = { part = "LeftHand", parent = "LeftLowerArm" },
		RightShoulder = { part = "RightUpperArm", parent = "UpperTorso" },
		RightElbow = { part = "RightLowerArm", parent = "RightUpperArm" },
		RightWrist = { part = "RightHand", parent = "RightLowerArm" },
		LeftHip = { part = "LeftUpperLeg", parent = "LowerTorso" },
		LeftKnee = { part = "LeftLowerLeg", parent = "LeftUpperLeg" },
		LeftAnkle = { part = "LeftFoot", parent = "LeftLowerLeg" },
		RightHip = { part = "RightUpperLeg", parent = "LowerTorso" },
		RightKnee = { part = "RightLowerLeg", parent = "RightUpperLeg" },
		RightAnkle = { part = "RightFoot", parent = "RightLowerLeg" },
	},
}
