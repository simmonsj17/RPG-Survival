-- RpgHitHooks.lua
-- Server side: wraps robot hit handlers so a player's Strength / Marksmanship and their
-- combat skills (Heavy Swing, Executioner, Crushing Blow, Berserk, Bloodthirst, Knockback,
-- Steady Aim, Long Shot, Point Blank, Critical Shot, Deadeye, Stagger Shot) apply to robots. Same install pattern as RpgKillHooks (re-checked every tick,
-- plain indexing only: the game sandbox has no rawget/rawset).
--
--   server_onMelee( self, hitPos, attacker, damage, power, hitDirection )        sledgehammer
--   server_onProjectile( self, hitPos, hitTime, hitVelocity, _, attacker, damage, ... ) guns
--
-- The attacker's multipliers are read from player.publicData.rpg, which RpgPlayer
-- keeps up to date (publicData is how vanilla scripts share per-player state).

RpgHitHooks = RpgHitHooks or {}

local TAG = "[RPG]"
RpgHitHooks.VERSION = 3 -- 3: hooks know their robot class (Knockback: small robots only)

-- The engine's type() names userdata ("Player", "Unit", "Shape"). Replaceable in tests.
function RpgHitHooks.isPlayer( x )
	return type( x ) == "Player"
end

-- The attacker's published RPG data, or nil (robots, traps, players without RPG).
local function attackerRpg( attacker )
	if not RpgHitHooks.isPlayer( attacker ) then
		return nil
	end
	local ok, data = pcall( function() return attacker.publicData end )
	local rpg = ok and type( data ) == "table" and data.rpg or nil
	return type( rpg ) == "table" and rpg or nil
end

local function validMult( mult )
	return type( mult ) == "number" and mult == mult and mult >= 0
end

local function attackerMult( attacker, key )
	local rpg = attackerRpg( attacker )
	local mult = rpg and rpg[key]
	return validMult( mult ) and mult or 1
end
RpgHitHooks.attackerMult = attackerMult

-- Unit HP fraction before the hit (Executioner), nil if unknown.
local function hpFraction( unitSelf )
	local stats = type( unitSelf.saved ) == "table" and unitSelf.saved.stats
	if type( stats ) == "table" and type( stats.hp ) == "number" and type( stats.maxhp ) == "number" and stats.maxhp > 0 then
		return stats.hp / stats.maxhp
	end
	return nil
end

-- Metres from the shooter to the hit (Long Shot), nil if unknown.
local function shotDistance( attacker, hitPos )
	local ok, dist = pcall( function() return ( attacker:getCharacter().worldPosition - hitPos ):length() end )
	return ok and type( dist ) == "number" and dist or nil
end

-- Crit rolls (Crushing Blow, Critical Shot). Replaceable in tests.
function RpgHitHooks.random() return math.random() end

-- Berserk: did the attacker take damage in the last few seconds? (RpgPlayer publishes
-- hurtTick, the server tick of their last damage.)
function RpgHitHooks.now() return sm.game.getCurrentTick() end -- replaceable in tests

local function recentlyHurt( rpg )
	if type( rpg.hurtTick ) ~= "number" then
		return false
	end
	local ok, now = pcall( RpgHitHooks.now )
	return ok and type( now ) == "number" and now - rpg.hurtTick <= RpgConfig.HURT_WINDOW_TICKS
end

function RpgHitHooks.meleeDamage( unitSelf, attacker, damage )
	local rpg = attackerRpg( attacker )
	if type( damage ) ~= "number" or not rpg then
		return damage
	end
	if type( rpg.mods ) == "table" then
		return RpgModifiers.meleeDamage( rpg.mods, damage, hpFraction( unitSelf ), RpgHitHooks.random(), recentlyHurt( rpg ) )
	end
	return validMult( rpg.melee ) and damage * rpg.melee or damage
end

function RpgHitHooks.rangedDamage( attacker, damage, hitPos )
	local rpg = attackerRpg( attacker )
	if type( damage ) ~= "number" or not rpg then
		return damage
	end
	if type( rpg.mods ) == "table" then
		return RpgModifiers.rangedDamage( rpg.mods, damage, shotDistance( attacker, hitPos ), RpgHitHooks.random() )
	end
	return validMult( rpg.ranged ) and damage * rpg.ranged or damage
end

local function alive( unitSelf )
	local ok, yes = pcall( function() return sm.exists( unitSelf.unit ) and not unitSelf.destroyed end )
	return ok and yes == true
end

-- Bloodthirst: hammer hits on a living robot heal the attacker (their player script).
function RpgHitHooks.bloodthirst( unitSelf, attacker )
	local rpg = attackerRpg( attacker )
	local hp = rpg and type( rpg.mods ) == "table" and rpg.mods.bloodthirstHp
	if type( hp ) ~= "number" or hp <= 0 or not alive( unitSelf ) then
		return false
	end
	return pcall( sm.event.sendToPlayer, attacker, "sv_e_rpgHeal", { hp = hp } )
end

-- Knockback: a short tumble pushed along the swing, small robots only
-- (RpgConfig.KNOCKBACK_CLASSES; className is the class the hook was installed on).
RpgHitHooks.KNOCKBACK_TICKS = 20
RpgHitHooks.KNOCKBACK_SPEED = 7
RpgHitHooks.KNOCKBACK_LIFT = 3
function RpgHitHooks.afterMelee( unitSelf, attacker, hitDirection, className )
	if not RpgConfig.KNOCKBACK_CLASSES[className or ""] then
		return false
	end
	local rpg = attackerRpg( attacker )
	local chance = rpg and type( rpg.mods ) == "table" and rpg.mods.knockbackChance
	if type( chance ) ~= "number" or chance <= 0 or not alive( unitSelf )
		or type( unitSelf.sv_e_tumble ) ~= "function" or hitDirection == nil
		or RpgHitHooks.random() >= chance then
		return false
	end
	return pcall( function()
		local velocity = hitDirection * RpgHitHooks.KNOCKBACK_SPEED + sm.vec3.new( 0, 0, RpgHitHooks.KNOCKBACK_LIFT )
		unitSelf:sv_e_tumble( { tumbleTickTime = RpgHitHooks.KNOCKBACK_TICKS, tumbleVelocity = velocity } )
	end )
end

-- Stagger Shot: robots with a stagger meter (Haybot, Totebots) get some stagger per shot
-- (a full stagger at rank 3).
function RpgHitHooks.afterShot( unitSelf, attacker )
	local rpg = attackerRpg( attacker )
	local amount = rpg and type( rpg.mods ) == "table" and rpg.mods.staggerAmount
	if type( amount ) ~= "number" or amount <= 0 or not alive( unitSelf )
		or type( unitSelf.sv_addStagger ) ~= "function" then
		return false
	end
	return pcall( unitSelf.sv_addStagger, unitSelf, amount )
end

local WRAPPERS = {
	server_onMelee = function( original, className )
		return function( self, hitPos, attacker, damage, power, hitDirection, ... )
			local living = alive( self )
			local results = { original( self, hitPos, attacker, RpgHitHooks.meleeDamage( self, attacker, damage ), power, hitDirection, ... ) }
			if living then
				RpgHitHooks.bloodthirst( { unit = self.unit }, attacker ) -- counts the killing blow too
			end
			RpgHitHooks.afterMelee( self, attacker, hitDirection, className )
			return unpack( results )
		end
	end,
	server_onProjectile = function( original )
		return function( self, hitPos, hitTime, hitVelocity, unused, attacker, damage, ... )
			local results = { original( self, hitPos, hitTime, hitVelocity, unused, attacker,
				RpgHitHooks.rangedDamage( attacker, damage, hitPos ), ... ) }
			RpgHitHooks.afterShot( self, attacker )
			return unpack( results )
		end
	end,
}

-- Wraps cls[method] once. A class that only inherits a wrapped handler inherits the
-- markers too and is left alone (no double scaling).
function RpgHitHooks.hookMethod( cls, method, className )
	if type( cls ) ~= "table" or type( cls[method] ) ~= "function" then
		return false
	end
	local hookKey, origKey, verKey = "rpg_" .. method .. "Hook", "rpg_" .. method .. "Original", "rpg_" .. method .. "Version"
	local original = cls[method]
	if original == cls[hookKey] then
		if cls[verKey] == RpgHitHooks.VERSION then
			return false
		end
		original = cls[origKey]
		if type( original ) ~= "function" then
			return false
		end
	end
	local hook = WRAPPERS[method]( original, className )
	cls[origKey] = original
	cls[hookKey] = hook
	cls[verKey] = RpgHitHooks.VERSION
	cls[method] = hook
	return true
end

-- Robots worth XP are the ones players fight.
local function classNames()
	local names = {}
	for className in pairs( RpgConfig.KILL_XP ) do
		names[#names + 1] = className
	end
	table.sort( names )
	return names
end

function RpgHitHooks.ensure()
	RpgHitHooks.names = RpgHitHooks.names or classNames()
	local hooked = nil
	for _, className in ipairs( RpgHitHooks.names ) do
		local cls = _G[className]
		for method in pairs( WRAPPERS ) do
			if RpgHitHooks.hookMethod( cls, method, className ) then
				hooked = hooked or {}
				hooked[#hooked + 1] = className .. "." .. method
			end
		end
	end
	if hooked then
		table.sort( hooked )
		print( TAG, "damage hooks:", table.concat( hooked, ", " ) )
	end
	return hooked
end
