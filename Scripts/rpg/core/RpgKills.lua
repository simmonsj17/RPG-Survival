-- RpgKills.lua
-- Pure rules for kill XP (no sm.* calls; tested offline).
--   * which deaths count
--   * how much XP a kill is worth (base table x multiplier; elites/levels plug in here)
--   * which players share it (everyone within SHARE_RADIUS in the same world, full XP each)

RpgKills = {}

-- Base XP for a unit class name (0 if unknown or worth nothing).
function RpgKills.baseXp( className )
	local xp = RpgConfig.KILL_XP[className]
	if type( xp ) ~= "number" or xp <= 0 then
		return 0
	end
	return xp
end

-- Multiplier for one particular unit. unitInfo is a plain table describing the unit
-- (later: { elite = true, level = n }). Always 1 in Phase 3.
-- unitInfo = { level, rank } set on the unit by the enemy hooks (nil: plain robot).
function RpgKills.multiplier( unitInfo )
	if type( unitInfo ) ~= "table" or type( unitInfo.level ) ~= "number" then
		return 1
	end
	return RpgEnemies.scaling( unitInfo.level, unitInfo.rank ).xp
end

function RpgKills.killXp( className, unitInfo )
	local base = RpgKills.baseXp( className )
	if base <= 0 then
		return 0
	end
	return math.max( 0, math.floor( base * RpgKills.multiplier( unitInfo ) + 0.5 ) )
end

-- Does this sv_onDeath call count as a kill?
-- unit: the unit script instance (only plain fields are read).
function RpgKills.shouldCount( className, unit )
	if type( unit ) ~= "table" then
		return false
	end
	if unit.rpgKillCounted or unit.destroyed then
		return false -- already counted / already dead
	end
	if className == "TrashbotUnit" then
		-- sv_onDeath also runs when the Trashbot escapes; only its destroy state is a kill
		return unit.currentState ~= nil and unit.currentState == unit.destroyEventState
	end
	return true
end

local function distanceSq( a, b )
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return dx * dx + dy * dy + dz * dz
end

-- candidates: list of { player = <any>, position = {x,y,z}, sameWorld = bool }
-- Returns the players within radius of position in the same world.
function RpgKills.recipients( candidates, position, radius )
	local out = {}
	if type( candidates ) ~= "table" or position == nil then
		return out
	end
	local r2 = ( radius or RpgConfig.SHARE_RADIUS ) ^ 2
	for _, c in ipairs( candidates ) do
		if c.sameWorld and c.position and distanceSq( c.position, position ) <= r2 then
			out[#out + 1] = c.player
		end
	end
	return out
end
