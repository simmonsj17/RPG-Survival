-- RpgQuests.lua
-- Pure rules for quest XP (no sm.* calls).

RpgQuests = RpgQuests or {}

function RpgQuests.questXp( questName )
	if type( questName ) ~= "string" or questName == "" then
		return 0
	end
	local xp = RpgConfig.QUEST_XP[questName]
	if xp then
		return xp
	end
	if questName:find( "^quest_build_" ) then
		return RpgConfig.QUEST_XP_BUILD
	end
	return RpgConfig.QUEST_XP_DEFAULT
end

-- Quests are world-wide: XP once per quest per world. rewarded is the world's saved
-- set; returns the XP to give now (0 if already given) and marks it.
function RpgQuests.claim( rewarded, questName )
	local xp = RpgQuests.questXp( questName )
	if xp <= 0 or type( rewarded ) ~= "table" or rewarded[questName] then
		return 0
	end
	rewarded[questName] = true
	return xp
end
