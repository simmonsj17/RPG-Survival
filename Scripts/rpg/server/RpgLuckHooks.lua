-- RpgLuckHooks.lua
-- Server side: the Luck stat. While a robot dies (RpgKillHooks) or a loot crate breaks
-- (LootCrate.sv_onHit), RpgLuckHooks.chance holds the best bonus-loot chance among the
-- players nearby; the wrapped global SelectLoot then rolls the same loot source a
-- second time with that chance and adds the result ("bonus loot").
--
-- SelectLoot is a global from vanilla's survival_loot.lua, shared by the game and unit
-- scripts. A script that loads survival_loot.lua again replaces it, so ensure() runs
-- every server tick and re-wraps it (and LootCrate, whose class table can be reloaded).

RpgLuckHooks = RpgLuckHooks or {}

local TAG = "[RPG]"
RpgLuckHooks.VERSION = 1
RpgLuckHooks.chance = nil

-- Replaceable in tests.
function RpgLuckHooks.random() return math.random() end
function RpgLuckHooks.distance( a, b ) return ( a - b ):length() end

local function modsOf( player )
	local ok, data = pcall( function() return player.publicData end )
	local rpg = ok and type( data ) == "table" and data.rpg or nil
	return type( rpg ) == "table" and type( rpg.mods ) == "table" and rpg.mods or nil
end

-- Best bonus-loot chance among players within radius of position (same world, if given).
function RpgLuckHooks.bestChance( position, world, radius )
	local best = 0
	pcall( function()
		for _, player in ipairs( sm.player.getAllPlayers() ) do
			local mods = modsOf( player )
			local character = player.character
			if mods and character and sm.exists( character )
				and ( world == nil or character:getWorld() == world )
				and RpgLuckHooks.distance( character.worldPosition, position ) <= radius then
				best = math.max( best, tonumber( mods.bonusLootChance ) or 0 )
			end
		end
	end )
	return math.max( 0, math.min( 1, best ) )
end

local function pack( ... ) return { n = select( "#", ... ), ... } end

-- Calls fn( ... ) with luck `chance` active for SelectLoot; always restores the previous value.
function RpgLuckHooks.withChance( chance, fn, ... )
	local previous = RpgLuckHooks.chance
	RpgLuckHooks.chance = chance
	local results = pack( pcall( fn, ... ) )
	RpgLuckHooks.chance = previous
	if not results[1] then
		error( results[2], 0 )
	end
	return unpack( results, 2, results.n )
end

local function makeSelectHook( original )
	return function( ... )
		local list = original( ... )
		local chance = RpgLuckHooks.chance
		if type( list ) == "table" and type( chance ) == "number" and chance > 0 and RpgLuckHooks.random() < chance then
			local ok, extra = pcall( original, ... )
			if ok and type( extra ) == "table" and #extra > 0 then
				for _, item in ipairs( extra ) do
					list[#list + 1] = item
				end
				print( TAG, "luck: bonus loot,", #extra, "more item(s)" )
			end
		end
		return list
	end
end

function RpgLuckHooks.hookSelectLoot()
	if type( SelectLoot ) ~= "function" or SelectLoot == RpgLuckHooks.selectHook then
		return false
	end
	local hook = makeSelectHook( SelectLoot )
	RpgLuckHooks.selectOriginal = SelectLoot
	RpgLuckHooks.selectHook = hook
	SelectLoot = hook
	print( TAG, "luck: wrapped SelectLoot" )
	return true
end

function RpgLuckHooks.hookCrates()
	local cls = LootCrate
	if type( cls ) ~= "table" or type( cls.sv_onHit ) ~= "function" then
		return false
	end
	local original = cls.sv_onHit
	if original == cls.rpg_luckHook then
		if cls.rpg_luckVersion == RpgLuckHooks.VERSION then
			return false
		end
		original = cls.rpg_luckOriginal
	end
	local hook = function( self, ... )
		local chance = 0
		pcall( function()
			chance = RpgLuckHooks.bestChance( self.harvestable.worldPosition, nil, RpgConfig.LUCK_CRATE_RADIUS )
		end )
		return RpgLuckHooks.withChance( chance, original, self, ... )
	end
	cls.rpg_luckOriginal = original
	cls.rpg_luckHook = hook
	cls.rpg_luckVersion = RpgLuckHooks.VERSION
	cls.sv_onHit = hook
	print( TAG, "luck: wrapped LootCrate.sv_onHit" )
	return true
end

function RpgLuckHooks.ensure()
	RpgLuckHooks.hookSelectLoot()
	RpgLuckHooks.hookCrates()
end
