-- RpgKillHooks.lua
-- Server side: wraps each robot class's sv_onDeath so real deaths give kill XP.
--
-- Unit scripts share globals with the game script (they test `if SurvivalGame then`).
-- The engine can load or reload a unit script after us, which replaces its class table
-- and drops the hook, so RpgKillHooks.ensure() runs every server tick and re-installs
-- whatever is missing. A per-unit flag makes each unit count once, even if handlers
-- end up nested.
--
-- Only sv_onDeath is hooked: unloading/despawning goes through server_onDestroy and
-- never counts.

RpgKillHooks = RpgKillHooks or {}

local TAG = "[RPG]"
RpgKillHooks.VERSION = 3

local function classesToHook()
	local names = {}
	for className in pairs( RpgConfig.KILL_XP ) do
		if RpgKills.baseXp( className ) > 0 then
			names[#names + 1] = className
		end
	end
	table.sort( names )
	return names
end

local function unitPlace( unit )
	local ok, position, world = pcall( function()
		local character = unit.unit:getCharacter()
		return character.worldPosition, character:getWorld()
	end )
	if ok then
		return position, world
	end
	return nil, nil
end

-- Gives xp to every player near position in world.
function RpgKillHooks.award( xp, position, world, reason )
	local candidates = {}
	for _, player in ipairs( sm.player.getAllPlayers() ) do
		local character = player.character
		if character and sm.exists( character ) then
			candidates[#candidates + 1] = {
				player = player,
				position = character.worldPosition,
				sameWorld = character:getWorld() == world,
			}
		end
	end
	local players = RpgKills.recipients( candidates, position, RpgConfig.SHARE_RADIUS )
	for _, player in ipairs( players ) do
		sm.event.sendToPlayer( player, "sv_e_rpgAddXp", { amount = xp, reason = reason } )
	end
	return #players
end

local function makeHook( className, original )
	return function( self, ... )
		local luck = 0
		if RpgKills.shouldCount( className, self ) then
			self.rpgKillCounted = true
			if RpgEnemyHooks and RpgEnemyHooks.reportDeath then
				pcall( RpgEnemyHooks.reportDeath, self ) -- the target banner drops at once
			end
			local xp = RpgKills.killXp( className, self.rpgUnitInfo )
			local position, world = unitPlace( self )
			if xp > 0 and position and world then
				local n = RpgKillHooks.award( xp, position, world, className )
				print( TAG, "kill", className, "xp", xp, "->", n, "player(s)" )
			end
			-- Luck: the vanilla death handler rolls the loot; the best Luck nearby can double it
			if position and world and RpgLuckHooks then
				luck = RpgLuckHooks.bestChance( position, world, RpgConfig.SHARE_RADIUS )
			end
		end
		if luck > 0 then
			return RpgLuckHooks.withChance( luck, original, self, ... )
		end
		return original( self, ... )
	end
end

-- Installs or refreshes the hook on one class. Returns true if it (re)hooked.
-- The game's Lua sandbox has no rawget/rawset, so markers are read through normal
-- indexing: a class that only inherits a hooked handler also inherits the markers and
-- is left alone (its kills count under the parent's name, same XP).
function RpgKillHooks.hookClass( className, cls )
	if type( cls ) ~= "table" or type( cls.sv_onDeath ) ~= "function" then
		return false
	end
	local original = cls.sv_onDeath
	if original == cls.rpg_deathHook then
		if cls.rpg_deathHookVersion == RpgKillHooks.VERSION then
			return false -- ours and current
		end
		original = cls.rpg_deathOriginal -- ours from an older build: rewrap the original
		if type( original ) ~= "function" then
			return false
		end
	end
	local hook = makeHook( className, original )
	cls.rpg_deathOriginal = original
	cls.rpg_deathHook = hook
	cls.rpg_deathHookVersion = RpgKillHooks.VERSION
	cls.sv_onDeath = hook
	return true
end

-- Call every server tick; cheap when everything is already hooked.
function RpgKillHooks.ensure()
	RpgKillHooks.names = RpgKillHooks.names or classesToHook()
	local hooked = nil
	for _, className in ipairs( RpgKillHooks.names ) do
		if RpgKillHooks.hookClass( className, _G[className] ) then
			hooked = hooked or {}
			hooked[#hooked + 1] = className
		end
	end
	if hooked then
		print( TAG, "kill XP hooked:", table.concat( hooked, ", " ) )
	end
	return hooked
end
