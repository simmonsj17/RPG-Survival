-- RpgAgility.lua
-- Client side: Agility's movement and sledgehammer swing speed for the LOCAL player.
-- Movement and the hammer swing are both simulated on the owner's client in vanilla.
--
-- Movement: vanilla MechanicCharacter.client_onUpdate rewrites
--   character.movementSpeedFraction every frame (water, goop), so we wrap it and
--   multiply the result (Phase 0: confirmed in game; water slowdown still applies).
-- Swing: vanilla Sledgehammer.client_onUpdate speeds up time during a swing for the
--   food perk (deltaTime * 1.25). We scale dt the same way, under the same condition,
--   before vanilla's perk check, so the two stack multiplicatively.
--
-- Wrappers are re-checked every frame (script reloads replace the class tables) and
-- use plain indexing only (the game sandbox has no rawget/rawset).

RpgAgility = RpgAgility or {}
RpgAgility.VERSION = 1
RpgAgility.move = RpgAgility.move or 1
RpgAgility.swing = RpgAgility.swing or 1

local TAG = "[RPG]"

-- skills: the snapshot's skill rank map (Swift Strikes, Adrenaline, Fleet Footed).
function RpgAgility.set( points, skills )
	skills = type( skills ) == "table" and skills or {}
	RpgAgility.move, RpgAgility.swing = RpgModifiers.agility( points, skills )
	local adrenaline = RpgConfig.skillValue( "adrenaline", skills.adrenaline )
	RpgAgility.adrenaline = adrenaline > 0 and 1 + adrenaline or false
	RpgAgility.fleetFooted = RpgConfig.skillValue( "fleetFooted", skills.fleetFooted ) == true
end

-- Adrenaline: +speed for a while after the local player takes damage.
function RpgAgility.onHurt( tick )
	if RpgAgility.adrenaline then
		RpgAgility.adrenalineUntil = tick + RpgConfig.HURT_WINDOW_TICKS
	end
end

local function boost()
	if RpgAgility.adrenaline and RpgAgility.adrenalineUntil
		and sm.game.getCurrentTick() <= RpgAgility.adrenalineUntil then
		return RpgAgility.adrenaline
	end
	return 1
end
-- Move speed is capped (RpgConfig.MAX_MOVE_SPEED_MULT): vanilla collision damage starts at
-- about 18 m/s. Swing speed has no cap.
function RpgAgility.moveMult() return math.min( RpgAgility.move * boost(), RpgConfig.MAX_MOVE_SPEED_MULT or math.huge ) end
function RpgAgility.swingMult() return RpgAgility.swing * boost() end

local function isLocalPlayer( player )
	return player ~= nil and player == sm.localPlayer.getPlayer()
end

local function characterIsLocal( charSelf )
	local ok, local_ = pcall( function()
		return sm.exists( charSelf.character ) and isLocalPlayer( charSelf.character:getPlayer() )
	end )
	return ok and local_ == true
end

local function toolIsLocal( toolSelf )
	local ok, local_ = pcall( function() return isLocalPlayer( toolSelf.tool:getOwner() ) end )
	return ok and local_ == true
end

-- Same test vanilla uses for its hammer-speed perk.
local function swinging( toolSelf )
	local swing = toolSelf.swings and toolSelf.swings[toolSelf.currentSwing]
	if swing == nil then
		return false
	end
	return ( toolSelf.fpAnimations ~= nil and toolSelf.fpAnimations.currentAnimation == swing )
		or ( toolSelf.tpAnimations ~= nil and toolSelf.tpAnimations.currentAnimation == swing )
end

local WRAPPERS = {
	MechanicCharacter = function( original )
		return function( charSelf, deltaTime, ... )
			local result = original( charSelf, deltaTime, ... )
			local mult = RpgAgility.moveMult()
			if ( mult ~= 1 or RpgAgility.fleetFooted ) and characterIsLocal( charSelf ) then
				-- Fleet Footed: start from full speed instead of vanilla's water/goop value
				local base = RpgAgility.fleetFooted and 1 or charSelf.character.movementSpeedFraction
				charSelf.character.movementSpeedFraction = base * mult
			end
			return result
		end
	end,
	Sledgehammer = function( original )
		return function( toolSelf, dt, ... )
			local mult = RpgAgility.swingMult()
			if mult ~= 1 and type( dt ) == "number" and swinging( toolSelf ) and toolIsLocal( toolSelf ) then
				dt = dt * mult
			end
			return original( toolSelf, dt, ... )
		end
	end,
}

function RpgAgility.wrap( className, cls )
	if type( cls ) ~= "table" or type( cls.client_onUpdate ) ~= "function" then
		return false
	end
	local original = cls.client_onUpdate
	if original == cls.rpg_agilityHook then
		if cls.rpg_agilityVersion == RpgAgility.VERSION then
			return false
		end
		original = cls.rpg_agilityOriginal
		if type( original ) ~= "function" then
			return false
		end
	end
	local hook = WRAPPERS[className]( original )
	cls.rpg_agilityOriginal = original
	cls.rpg_agilityHook = hook
	cls.rpg_agilityVersion = RpgAgility.VERSION
	cls.client_onUpdate = hook
	print( TAG, "agility: wrapped " .. className .. ".client_onUpdate" )
	return true
end

-- Classes load lazily (the hammer when first equipped), so call every frame.
function RpgAgility.ensure()
	RpgAgility.wrap( "MechanicCharacter", MechanicCharacter )
	RpgAgility.wrap( "Sledgehammer", Sledgehammer )
end
