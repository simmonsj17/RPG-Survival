-- RpgEnemies.lua
-- Pure rules for enemy levels and elites (no sm.* calls). The server adapter
-- (server/RpgEnemyHooks.lua) reads the zone, rolls once per robot and applies these.

RpgEnemies = RpgEnemies or {}

local function cfg() return RpgConfig.ENEMY end

local function clampLevel( level )
	return math.max( 1, math.min( cfg().MAX_LEVEL, math.floor( level + 0.5 ) ) )
end

-- Biome level from overworld cell tags (the highest biome present), or nil.
function RpgEnemies.biomeLevel( tags )
	local level = nil
	for _, tag in ipairs( type( tags ) == "table" and tags or {} ) do
		local biome = cfg().BIOME_LEVEL[tag]
		if biome and ( level == nil or biome > level ) then
			level = biome
		end
	end
	return level
end

-- The POI rule a zone falls under (first match), or nil off POIs / outside the overworld.
local function poiRule( zone )
	if zone.worldType ~= nil and zone.worldType ~= "Overworld" then
		return nil
	end
	if type( zone.poiType ) == "string" and zone.poiType ~= "" then
		for _, rule in ipairs( cfg().POI_BONUS ) do
			if zone.poiType:find( rule.match, 1, true ) then
				return rule
			end
		end
	end
	return nil
end

-- zone = { worldType, warehouseFloor, outsideLevel, tags = { "FOREST", ... }, poiType = "POI_..." }
-- outsideLevel: a warehouse's outside biome level (nil if unknown).
function RpgEnemies.zoneLevel( zone )
	local c = cfg()
	zone = type( zone ) == "table" and zone or {}
	if zone.worldType == "WarehouseWorld" then
		local floor = math.max( 1, math.min( #c.WAREHOUSE_FLOOR_BONUS, math.floor( tonumber( zone.warehouseFloor ) or 1 ) ) )
		local outside = type( zone.outsideLevel ) == "number" and zone.outsideLevel or c.WAREHOUSE_UNKNOWN_BIOME
		return clampLevel( outside + c.WAREHOUSE_FLOOR_BONUS[floor] )
	end
	local worldBase = zone.worldType and c.WORLD_LEVEL[zone.worldType]
	if worldBase then
		return clampLevel( worldBase )
	end
	local level = RpgEnemies.biomeLevel( zone.tags ) or c.DEFAULT_LEVEL
	local rule = poiRule( zone )
	if rule and rule.cap then
		level = math.min( level, rule.cap )
	elseif rule then
		level = level + rule.bonus
	end
	return clampLevel( level )
end

-- How many extra robots a robot spawning in `zone` brings (POI density). special:
-- raid / quest robots, minions and extras bring none. live: extras already alive there.
function RpgEnemies.poiExtraCount( zone, special, live )
	local c = cfg()
	local rule = poiRule( type( zone ) == "table" and zone or {} )
	if special or not rule or rule.cap then
		return 0
	end
	return math.max( 0, math.min( c.POI_EXTRAS, c.POI_EXTRA_CAP - ( live or 0 ) ) )
end

-- A robot rolled under older level rules, re-leveled for `zoneLevel`: same rank.
function RpgEnemies.relevel( zoneLevel, rank, spreadRoll )
	local c = cfg()
	local spread = math.floor( ( spreadRoll or 0.5 ) * ( 2 * c.SPREAD + 1 ) ) - c.SPREAD
	local bonus = c.RANKS[rank] and c.RANKS[rank].levelBonus or 0
	return clampLevel( zoneLevel + spread + bonus )
end

function RpgEnemies.eliteChance( zoneLevel )
	local c = cfg()
	local t = ( clampLevel( zoneLevel ) - 1 ) / ( c.MAX_LEVEL - 1 )
	return c.ELITE_CHANCE_MIN + ( c.ELITE_CHANCE_MAX - c.ELITE_CHANCE_MIN ) * t
end

-- rolls = { spread, elite, champion } each in [0,1). canBeElite: class allows elites.
-- Returns { level = n, rank = "normal" | "elite" | "champion" }.
function RpgEnemies.roll( zoneLevel, rolls, canBeElite )
	local c = cfg()
	rolls = rolls or {}
	local spread = math.floor( ( rolls.spread or 0.5 ) * ( 2 * c.SPREAD + 1 ) ) - c.SPREAD
	local level = clampLevel( zoneLevel + spread )
	local rank = "normal"
	if canBeElite and ( rolls.elite or 1 ) < RpgEnemies.eliteChance( zoneLevel ) then
		rank = "elite"
		if zoneLevel >= c.CHAMPION_MIN_ZONE and ( rolls.champion or 1 ) < c.CHAMPION_SHARE then
			rank = "champion"
		end
		level = clampLevel( level + c.RANKS[rank].levelBonus )
	end
	return { level = level, rank = rank }
end

-- Multipliers for a level and rank.
function RpgEnemies.scaling( level, rank )
	local c = cfg()
	local n = clampLevel( type( level ) == "number" and level or 1 ) - 1
	local r = c.RANKS[rank]
	return {
		hp = ( 1 + n * c.HP_PER_LEVEL ) * ( r and r.hpMult or 1 ),
		damage = ( 1 + n * c.DAMAGE_PER_LEVEL ) * ( r and r.damageMult or 1 ),
		xp = ( 1 + n * c.XP_PER_LEVEL ) * ( r and r.xpMult or 1 ),
	}
end

function RpgEnemies.minionCount( rank )
	local r = cfg().RANKS[rank]
	return r and r.minions or 0
end

function RpgEnemies.minionLevel( leaderLevel )
	return clampLevel( leaderLevel + cfg().MINION_LEVEL_OFFSET )
end

function RpgEnemies.unitDef( className )
	return cfg().UNITS[className]
end

-- "Elite Lv 14 Haybot", "Lv 3 Totebot".
function RpgEnemies.label( info )
	if type( info ) ~= "table" then
		return ""
	end
	local def = RpgEnemies.unitDef( info.className )
	local name = def and def.name or "Robot"
	local r = cfg().RANKS[info.rank]
	return ( r and ( r.name .. " " ) or "" ) .. "Lv " .. tostring( info.level or "?" ) .. " " .. name
end
