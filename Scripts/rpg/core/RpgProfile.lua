-- RpgProfile.lua
-- Player RPG profile: schema, validation of loaded data, point allocation, respec.
-- Pure Lua: no sm.* calls. Reads RpgConfig and RpgProgression.
--
-- Saved shape (lives in the player's saved table as `rpg`):
--   { v = 1, xp = 0, stats = { strength = 0, ... }, skills = { [skillId] = rank },
--     quests = { [questName] = true } }
-- (skills was added with the skill trees; older saves simply have none.)
-- Level and points are derived from xp, never stored.

RpgProfile = {}

local MAX_QUEST_ENTRIES = 200
local MAX_QUEST_NAME_LENGTH = 64

local function isStat( key )
	return RpgConfig.STATS[key] ~= nil
end

function RpgProfile.new()
	local stats = {}
	for _, key in ipairs( RpgConfig.STAT_ORDER ) do
		stats[key] = 0
	end
	return { v = RpgConfig.SCHEMA_VERSION, xp = 0, stats = stats, skills = {}, quests = {}, cleaverCharge = 0 }
end

function RpgProfile.level( profile )
	return RpgProgression.levelForXp( profile.xp )
end

function RpgProfile.spentPoints( profile )
	local total = 0
	for _, key in ipairs( RpgConfig.STAT_ORDER ) do
		total = total + profile.stats[key]
	end
	return total
end

function RpgProfile.unspentPoints( profile )
	return RpgProgression.earnedPoints( RpgProfile.level( profile ) ) - RpgProfile.spentPoints( profile )
end

-- Skills ----------------------------------------------------------------------------

function RpgProfile.skillRank( profile, id )
	local rank = type( profile.skills ) == "table" and profile.skills[id] or nil
	return type( rank ) == "number" and rank or 0
end

function RpgProfile.spentSkillPoints( profile )
	local total = 0
	for id in pairs( RpgConfig.SKILLS ) do
		total = total + RpgProfile.skillRank( profile, id )
	end
	return total
end

function RpgProfile.unspentSkillPoints( profile )
	return RpgProgression.earnedSkillPoints( RpgProfile.level( profile ) ) - RpgProfile.spentSkillPoints( profile )
end

function RpgProfile.skillLevelRequired( id )
	local def = RpgConfig.SKILLS[id]
	return def and RpgConfig.SKILL_TIER_LEVELS[def.tier] or nil
end

-- Why `id` can't take another rank right now, or nil if it can. Checks everything
-- except unspent points (see canLearn).
function RpgProfile.skillBlocker( profile, id )
	local def = RpgConfig.SKILLS[id]
	if not def then
		return "unknown_skill"
	end
	if RpgProfile.skillRank( profile, id ) >= def.maxRank then
		return "max_rank"
	end
	if RpgProfile.level( profile ) < RpgProfile.skillLevelRequired( id ) then
		return "level"
	end
	for _, req in ipairs( def.requires or {} ) do
		if RpgProfile.skillRank( profile, req ) < 1 then
			return "requires"
		end
	end
	return nil
end

function RpgProfile.canLearn( profile, id )
	local blocker = RpgProfile.skillBlocker( profile, id )
	if blocker then
		return false, blocker
	end
	if RpgProfile.unspentSkillPoints( profile ) < 1 then
		return false, "not_enough_points"
	end
	return true
end

-- Adds one rank. Returns true, or false and a reason code.
function RpgProfile.learnSkill( profile, id )
	local ok, reason = RpgProfile.canLearn( profile, id )
	if not ok then
		return false, reason
	end
	profile.skills[id] = RpgProfile.skillRank( profile, id ) + 1
	return true
end

-- True if every learned skill is allowed (rank, level, prerequisites, points).
local function skillsValid( profile )
	local level = RpgProfile.level( profile )
	for id, rank in pairs( profile.skills ) do
		local def = RpgConfig.SKILLS[id]
		if not def or rank > def.maxRank or level < RpgConfig.SKILL_TIER_LEVELS[def.tier] then
			return false
		end
		for _, req in ipairs( def.requires or {} ) do
			if RpgProfile.skillRank( profile, req ) < 1 then
				return false
			end
		end
	end
	return RpgProfile.unspentSkillPoints( profile ) >= 0
end

local function toWholeNonNegative( value )
	if type( value ) ~= "number" or value ~= value or value == math.huge then
		return 0
	end
	return math.max( 0, math.floor( value ) )
end

-- Turns whatever was loaded from storage into a valid profile.
-- Returns profile, issues (list of strings describing repairs). Never throws.
-- Returns nil, issues for data from a newer schema (caller must not overwrite it).
function RpgProfile.sanitize( data )
	local issues = {}
	if type( data ) ~= "table" then
		if data ~= nil then
			issues[#issues + 1] = "profile was not a table; reset"
		end
		return RpgProfile.new(), issues
	end
	if type( data.v ) == "number" and data.v > RpgConfig.SCHEMA_VERSION then
		issues[#issues + 1] = "profile schema " .. tostring( data.v ) .. " is newer than supported " .. RpgConfig.SCHEMA_VERSION
		return nil, issues
	end

	local profile = RpgProfile.new()

	profile.xp = math.min( toWholeNonNegative( data.xp ), RpgProgression.maxXp() )
	if profile.xp ~= data.xp then
		issues[#issues + 1] = "xp repaired"
	end

	if type( data.stats ) == "table" then
		for key, value in pairs( data.stats ) do
			if isStat( key ) then
				local clean = math.min( toWholeNonNegative( value ), RpgConfig.STAT_CAP )
				if clean ~= value then
					issues[#issues + 1] = "stat " .. key .. " repaired"
				end
				profile.stats[key] = clean
			else
				issues[#issues + 1] = "unknown stat " .. tostring( key ) .. " dropped"
			end
		end
	end

	-- More points spent than earned (e.g. config change): refund everything.
	if RpgProfile.unspentPoints( profile ) < 0 then
		issues[#issues + 1] = "spent points exceeded earned points; stats refunded"
		for _, key in ipairs( RpgConfig.STAT_ORDER ) do
			profile.stats[key] = 0
		end
	end

	if type( data.skills ) == "table" then
		for id, rank in pairs( data.skills ) do
			if RpgConfig.SKILLS[id] then
				local clean = toWholeNonNegative( rank )
				if clean ~= rank then
					issues[#issues + 1] = "skill " .. id .. " repaired"
				end
				if clean > 0 then
					profile.skills[id] = clean
				end
			else
				issues[#issues + 1] = "unknown skill " .. tostring( id ) .. " dropped"
			end
		end
		-- Anything not allowed any more (config change, edited save): refund all skills.
		if not skillsValid( profile ) then
			issues[#issues + 1] = "skills not valid for this level; skill points refunded"
			profile.skills = {}
		end
	end

	if data.cleaverCharge ~= nil then
		local clean = math.min( toWholeNonNegative( data.cleaverCharge ), RpgConfig.THROW_HAMMER.chargePerBattery )
		if clean ~= data.cleaverCharge then
			issues[#issues + 1] = "cleaver charge repaired"
		end
		profile.cleaverCharge = clean
	end

	if data.netCharge ~= nil then
		local clean = math.min( toWholeNonNegative( data.netCharge ), RpgConfig.NET_LAUNCHER.shotsPerBattery )
		if clean ~= data.netCharge then
			issues[#issues + 1] = "net launcher charge repaired"
		end
		profile.netCharge = clean
	end

	if type( data.quests ) == "table" then
		local count = 0
		for name, done in pairs( data.quests ) do
			if type( name ) == "string" and #name <= MAX_QUEST_NAME_LENGTH and done == true and count < MAX_QUEST_ENTRIES then
				profile.quests[name] = true
				count = count + 1
			end
		end
	end

	return profile, issues
end

-- Spends `amount` points on `stat`. Returns true, or false and a reason code.
function RpgProfile.allocate( profile, stat, amount )
	amount = amount or 1
	if not isStat( stat ) then
		return false, "unknown_stat"
	end
	if type( amount ) ~= "number" or amount ~= amount or amount < 1 or amount ~= math.floor( amount ) then
		return false, "bad_amount"
	end
	if RpgProfile.unspentPoints( profile ) < amount then
		return false, "not_enough_points"
	end
	if profile.stats[stat] + amount > RpgConfig.STAT_CAP then
		return false, "stat_cap"
	end
	profile.stats[stat] = profile.stats[stat] + amount
	return true
end

-- Refunds all spent stat and skill points. Item cost is handled by the caller.
-- Returns stat points refunded, skill points refunded.
function RpgProfile.respec( profile )
	local refunded = RpgProfile.spentPoints( profile )
	local skills = RpgProfile.spentSkillPoints( profile )
	for _, key in ipairs( RpgConfig.STAT_ORDER ) do
		profile.stats[key] = 0
	end
	profile.skills = {}
	return refunded, skills
end

-- Records a quest reward. Returns false if this profile already got it.
function RpgProfile.markQuestRewarded( profile, questName )
	if type( questName ) ~= "string" or #questName > MAX_QUEST_NAME_LENGTH or profile.quests[questName] then
		return false
	end
	profile.quests[questName] = true
	return true
end
