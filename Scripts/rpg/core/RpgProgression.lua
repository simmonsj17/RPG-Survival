-- RpgProgression.lua
-- XP curve and level math. Pure Lua: no sm.* calls. Reads RpgConfig.
--
-- Model: a profile stores only total XP (profile.xp). Level, XP into the level and
-- earned stat points are all derived from it, so they can never drift out of sync.
-- Total XP is clamped to the cap threshold (no overflow past the max level).

RpgProgression = {}

local cache = { levelCost = nil, cap = nil, thresholds = nil }

-- thresholds[L] = total XP needed to reach level L (thresholds[1] = 0).
function RpgProgression.thresholds()
	local cfg = RpgConfig
	if cache.levelCost ~= cfg.levelCost or cache.cap ~= cfg.LEVEL_CAP then
		local t = { [1] = 0 }
		for level = 1, cfg.LEVEL_CAP - 1 do
			t[level + 1] = t[level] + cfg.levelCost( level )
		end
		cache.levelCost, cache.cap, cache.thresholds = cfg.levelCost, cfg.LEVEL_CAP, t
	end
	return cache.thresholds
end

function RpgProgression.maxXp()
	return RpgProgression.thresholds()[RpgConfig.LEVEL_CAP]
end

-- Level for a total XP value (binary search over thresholds).
function RpgProgression.levelForXp( xp )
	local t = RpgProgression.thresholds()
	local lo, hi = 1, RpgConfig.LEVEL_CAP
	while lo < hi do
		local mid = math.floor( ( lo + hi + 1 ) / 2 )
		if xp >= t[mid] then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return lo
end

-- Returns level, xpIntoLevel, xpForThisLevel (xpForThisLevel is 0 at the cap).
function RpgProgression.progress( xp )
	local level = RpgProgression.levelForXp( xp )
	if level >= RpgConfig.LEVEL_CAP then
		return level, 0, 0
	end
	local t = RpgProgression.thresholds()
	return level, xp - t[level], t[level + 1] - t[level]
end

function RpgProgression.earnedPoints( level )
	return ( level - 1 ) * RpgConfig.POINTS_PER_LEVEL
end

function RpgProgression.earnedSkillPoints( level )
	return ( level - 1 ) * RpgConfig.SKILL_POINTS_PER_LEVEL
end

-- Validates an XP amount: whole, positive, finite, bounded. Returns integer or nil.
function RpgProgression.sanitizeAmount( amount )
	if type( amount ) ~= "number" or amount ~= amount or amount == math.huge or amount == -math.huge then
		return nil
	end
	amount = math.floor( amount )
	if amount <= 0 or amount > RpgConfig.MAX_SINGLE_AWARD then
		return nil
	end
	return amount
end

-- Adds XP. Returns { added, oldLevel, newLevel } or nil if the amount is invalid.
-- The first level reward (RpgConfig.LEVEL_REWARDS) this profile has reached and not been
-- told about yet, or nil.
function RpgProgression.dueReward( profile )
	if type( profile ) ~= "table" or type( profile.quests ) ~= "table" then
		return nil
	end
	local level = RpgProfile.level( profile )
	for _, reward in ipairs( RpgConfig.LEVEL_REWARDS ) do
		if level >= reward.level and not profile.quests[reward.key] then
			return reward
		end
	end
	return nil
end

-- Every level reward this profile has reached (their blueprints should be unlocked).
function RpgProgression.reachedRewards( profile )
	local out = {}
	if type( profile ) ~= "table" then
		return out
	end
	local level = RpgProfile.level( profile )
	for _, reward in ipairs( RpgConfig.LEVEL_REWARDS ) do
		if level >= reward.level then
			out[#out + 1] = reward
		end
	end
	return out
end

function RpgProgression.addXp( profile, amount )
	amount = RpgProgression.sanitizeAmount( amount )
	if not amount then
		return nil
	end
	local oldLevel = RpgProgression.levelForXp( profile.xp )
	local newXp = math.min( profile.xp + amount, RpgProgression.maxXp() )
	local added = newXp - profile.xp
	profile.xp = newXp
	return { added = added, oldLevel = oldLevel, newLevel = RpgProgression.levelForXp( newXp ) }
end

-- Knockout penalty: lose a fraction of the current level's cost, but never drop
-- below the start of the current level. Nothing is lost at the level cap.
-- Returns the XP lost (0 if none).
function RpgProgression.applyKnockout( profile )
	local level = RpgProgression.levelForXp( profile.xp )
	if level >= RpgConfig.LEVEL_CAP then
		return 0
	end
	local t = RpgProgression.thresholds()
	local penalty = math.floor( RpgConfig.levelCost( level ) * RpgConfig.KNOCKOUT_XP_LOSS_FRACTION )
	local newXp = math.max( profile.xp - penalty, t[level] )
	local lost = profile.xp - newXp
	profile.xp = newXp
	return lost
end
