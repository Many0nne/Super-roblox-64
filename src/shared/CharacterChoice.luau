-- Règles du choix du personnage en fonctions pures (issue #83) : une demande est appliquée tout de suite, attend un instant, ou
-- vaut pour la prochaine apparition. Le serveur décide (Server.CharacterService) ; le client n'y lit que l'état de ses
-- boutons. Changer fait réapparaître : en plein combat, ce serait un moyen d'échapper à un KO ou à une prise.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SelectionConfig = require(ReplicatedStorage.Shared.SelectionConfig)

-- Choix d'un joueur : personnage joué, personnage demandé (nil : aucun), et `waiting` si la demande sera jugée dès que
-- possible au lieu d'attendre la prochaine apparition.
export type Choice = {
	played: string,
	requested: string?,
	waiting: boolean,
}

-- Ce que le serveur sait d'un joueur au moment de juger. `inPlay` : son personnage est en jeu (ni sorti des limites, ni
-- éliminé) ; `sinceSpawn` : secondes depuis son apparition ; `engaged` : un coup ou une prise, donné ou reçu, dans cette
-- vie ; `occupation` : ce qui l'empêche de bouger librement ; `grounded` : posé sur un bloc.
export type Situation = {
	phase: string,
	loading: boolean,
	inPlay: boolean,
	sinceSpawn: number,
	percent: number,
	engaged: boolean,
	occupation: string?,
	grounded: boolean,
}

local CharacterChoice = {}

-- Enjeu de la partie : disputée, un seul joueur présent (pas commencée), ou finie
CharacterChoice.Phases = table.freeze({ Contested = "Contested", Alone = "Alone", Ended = "Ended" })
-- Décision : tout de suite, dès que ce sera possible, ou à la prochaine apparition
CharacterChoice.Verdicts = table.freeze({ Now = "Now", Wait = "Wait", Later = "Later" })
-- Ce qu'attend une demande retenue : la prochaine vie, ou la prochaine partie
CharacterChoice.Delays = table.freeze({ NextLife = "NextLife", NextMatch = "NextMatch" })
-- État d'un bouton
CharacterChoice.States = table.freeze({ Played = "Played", Requested = "Requested", Available = "Available" })

local Phases, Verdicts, States = CharacterChoice.Phases, CharacterChoice.Verdicts, CharacterChoice.States

-- Cette méthode permet de créer le choix d'un joueur lorsqu'il rejoint le jeu : le personnage par défaut, sans demande.
function CharacterChoice.new(played: string): Choice
	return { played = played, requested = nil, waiting = false }
end

-- Cette méthode permet de décider du sort d'un changement lorsqu'un joueur le demande. Partie disputée : sur une vie intacte, dès
-- qu'il est au sol et libre ; entamée, à la prochaine apparition. Seul en jeu : dès qu'il est au sol et libre, pour ne pas sauver
-- une vie en tombant. Partie finie : tout de suite.
function CharacterChoice.verdict(situation: Situation): string
	if situation.loading then
		return Verdicts.Wait
	elseif not situation.inPlay then
		return Verdicts.Later
	elseif situation.phase == Phases.Contested and (situation.engaged or situation.percent > 0) then
		return Verdicts.Later
	elseif situation.sinceSpawn < SelectionConfig.MIN_TIME_IN_PLAY then
		return Verdicts.Wait
	elseif situation.phase == Phases.Ended or (situation.grounded and situation.occupation == nil) then
		return Verdicts.Now
	end
	return Verdicts.Wait
end

-- Cette méthode permet de juger une demande retenue ou nouvelle lorsque la situation est connue. Retourne le choix mis à
-- jour, et vrai si le joueur doit réapparaître maintenant.
local function judge(choice: Choice, id: string, situation: Situation): (Choice, boolean)
	local verdict = CharacterChoice.verdict(situation)
	return { played = choice.played, requested = id, waiting = verdict == Verdicts.Wait }, verdict == Verdicts.Now
end

-- Cette méthode permet de traiter la demande d'un personnage connu (`id`) lorsqu'elle arrive : celui qu'il joue annule la
-- demande en attente, une demande répétée ne change rien, une autre remplace la précédente.
function CharacterChoice.request(choice: Choice, id: string, situation: Situation): (Choice, boolean)
	if id == choice.requested then
		return choice, false
	elseif id == choice.played then
		return if choice.requested then CharacterChoice.new(choice.played) else choice, false
	end
	return judge(choice, id, situation)
end

-- Cette méthode permet de rejuger une demande qui attendait un instant lorsque le temps passe ; les autres ne bougent pas.
function CharacterChoice.settle(choice: Choice, situation: Situation): (Choice, boolean)
	if not choice.waiting or not choice.requested then
		return choice, false
	end
	return judge(choice, choice.requested, situation)
end

-- Cette méthode permet de jouer le personnage demandé lorsque le joueur apparaît, quelle qu'en soit la raison.
function CharacterChoice.appear(choice: Choice): Choice
	return CharacterChoice.new(choice.requested or choice.played)
end

-- Cette méthode permet de donner l'état d'un bouton lorsque les attributs publiés par le serveur changent.
function CharacterChoice.stateOf(id: string, played: string, requested: string?): string
	if id == requested then
		return States.Requested
	end
	return if id == played then States.Played else States.Available
end

-- Cette méthode permet de dire ce qu'attend une demande retenue lorsqu'on l'explique au joueur : la prochaine partie s'il n'a
-- plus de vie, joue sa dernière ou que la partie est finie, sinon la prochaine vie. `inPlay` : son personnage est en jeu ;
-- entre deux vies, celle qui vient compte encore. Vies négatives : sans fin (entraînement).
function CharacterChoice.delayOf(lives: number, inPlay: boolean, ended: boolean): string
	local left = if inPlay then lives - 1 else lives
	local last = lives >= 0 and left <= 0
	return if ended or last then CharacterChoice.Delays.NextMatch else CharacterChoice.Delays.NextLife
end

-- Cette méthode permet de donner la demande à envoyer lorsqu'un bouton est cliqué : son personnage, l'annulation s'il est
-- déjà demandé, ou rien (nil) s'il est joué et qu'aucune demande n'attend.
function CharacterChoice.clicked(id: string, played: string, requested: string?): string?
	if id == requested then
		return played
	elseif id == played and not requested then
		return nil
	end
	return id
end

-- Cette méthode permet de donner la demande à envoyer lorsque le bouton de la manette est pressé : le personnage qui suit
-- celui demandé (ou joué) dans `ids` ; revenir sur celui qu'il joue annule.
function CharacterChoice.following(ids: { string }, played: string, requested: string?): string
	return ids[(table.find(ids, requested or played) or 0) % #ids + 1]
end

return CharacterChoice
