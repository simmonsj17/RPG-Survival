-- RpgPassiveHooks.lua
-- Server side: passives that live in other vanilla scripts.
--
--   Lumberjack  : trees/stones hit by a hammer take more damage. Their server_onMelee
--                 calls self:sv_onHit( DamagerPerHit ) with a fixed value, so the
--                 melee wrapper marks the instance and the sv_onHit wrapper scales it.
--   Ammo Saver  : guns tell the server about each shot (sv_n_onShoot); by chance the
--                 shooter gets the ammo back. Only potatoes the server has actually
--                 seen leave the inventory can be refunded, so a client spamming
--                 sv_n_onShoot gains nothing.
--   Spring Step : MechanicCharacter.sv_updatePerks sets the jump multiplier (vanilla
--                 food perk) every tick; we multiply it and resend only on change.
--
-- Same install pattern as the other hooks: ensure() every tick, plain indexing only.

RpgPassiveHooks = RpgPassiveHooks or {}

local TAG = "[RPG]"
RpgPassiveHooks.VERSION = 1

RpgPassiveHooks.RESOURCE_CLASSES = { "TreeTrunk", "TreeLog", "BurntTree", "WoodHarvestable", "StoneChunk" }
-- gun class -> potatoes per shot
RpgPassiveHooks.GUNS = { PotatoRifle = 1, ScrapPotatoRifle = 1, PotatoGatling = 1, PotatoShotgun = 2 }

function RpgPassiveHooks.isPlayer( x )
	return type( x ) == "Player"
end

local function modsOf( player )
	if player == nil then
		return nil
	end
	local ok, data = pcall( function() return player.publicData end )
	local rpg = ok and type( data ) == "table" and data.rpg or nil
	return type( rpg ) == "table" and type( rpg.mods ) == "table" and rpg.mods or nil
end
RpgPassiveHooks.modsOf = modsOf

local function wrap( cls, method, make )
	if type( cls ) ~= "table" or type( cls[method] ) ~= "function" then
		return false
	end
	local hookKey, origKey, verKey = "rpg_p_" .. method .. "Hook", "rpg_p_" .. method .. "Original", "rpg_p_" .. method .. "Version"
	local original = cls[method]
	if original == cls[hookKey] then
		if cls[verKey] == RpgPassiveHooks.VERSION then
			return false
		end
		original = cls[origKey]
		if type( original ) ~= "function" then
			return false
		end
	end
	local hook = make( original )
	cls[origKey] = original
	cls[hookKey] = hook
	cls[verKey] = RpgPassiveHooks.VERSION
	cls[method] = hook
	return true
end
RpgPassiveHooks.wrap = wrap

-- Lumberjack ------------------------------------------------------------------------

local function resourceMelee( original )
	return function( self, position, attacker, ... )
		local mods = RpgPassiveHooks.isPlayer( attacker ) and modsOf( attacker ) or nil
		local mult = mods and mods.resourceDamageMult or 1
		if mult == 1 then
			return original( self, position, attacker, ... )
		end
		self.rpgResourceMult = mult
		local results = { pcall( original, self, position, attacker, ... ) }
		self.rpgResourceMult = nil
		if not results[1] then
			error( results[2], 0 )
		end
		return unpack( results, 2 )
	end
end

local function resourceHit( original )
	return function( self, damage, ... )
		local mult = self.rpgResourceMult
		if type( mult ) == "number" and type( damage ) == "number" then
			damage = damage * mult
		end
		return original( self, damage, ... )
	end
end

-- Ammo Saver ------------------------------------------------------------------------

RpgPassiveHooks.ammo = RpgPassiveHooks.ammo or {} -- per player: { seen = count, credit = n }
function RpgPassiveHooks.random() return math.random() end

-- Returns how many potatoes were refunded.
function RpgPassiveHooks.ammoSaver( owner, perShot )
	local mods = modsOf( owner )
	if not mods or not ( mods.ammoSaveChance and mods.ammoSaveChance > 0 ) then
		return 0
	end
	local okAmmo, consumes = pcall( sm.game.getEnableAmmoConsumption )
	if okAmmo and consumes == false then
		return 0
	end
	local inventory, count
	local ok = pcall( function()
		inventory = owner:getInventory()
		count = sm.container.totalQuantity( inventory, obj_plantables_potato )
	end )
	if not ok or type( count ) ~= "number" then
		return 0
	end
	local key = owner.id or owner
	local entry = RpgPassiveHooks.ammo[key] or { seen = count, credit = 0 }
	RpgPassiveHooks.ammo[key] = entry
	entry.credit = math.min( entry.credit + math.max( 0, entry.seen - count ), 20 )
	entry.seen = count
	if entry.credit < perShot then
		return 0
	end
	entry.credit = entry.credit - perShot
	if RpgPassiveHooks.random() >= mods.ammoSaveChance then
		return 0
	end
	local given = pcall( function()
		sm.container.beginTransaction()
		sm.container.collect( inventory, obj_plantables_potato, perShot, false )
		sm.container.endTransaction()
	end )
	if not given then
		return 0
	end
	entry.seen = entry.seen + perShot
	return perShot
end

local function gunShot( perShot )
	return function( original )
		return function( self, dir, sender, ... )
			local results = { original( self, dir, sender, ... ) }
			pcall( function()
				local owner = self.tool:getOwner()
				-- network call from the owner's own client only
				if owner ~= nil and sender == owner then
					RpgPassiveHooks.ammoSaver( owner, perShot )
				end
			end )
			return unpack( results )
		end
	end
end

-- Spring Step -----------------------------------------------------------------------

local function jumpPerks( original )
	return function( self, ... )
		local sv = self.sv
		if type( sv ) ~= "table" then
			return original( self, ... )
		end
		local shown = sv.jumpSpeedMultiplier
		-- let vanilla compare against its own value, not ours
		if sv.rpgVanillaJump ~= nil then
			sv.jumpSpeedMultiplier = sv.rpgVanillaJump
		end
		local results = { original( self, ... ) }
		sv.rpgVanillaJump = sv.jumpSpeedMultiplier
		local mult = 1
		pcall( function()
			local mods = modsOf( self.character:getPlayer() )
			mult = mods and mods.jumpMult or 1
		end )
		local want = ( sv.jumpSpeedMultiplier or 1 ) * mult
		sv.jumpSpeedMultiplier = want
		if want ~= shown and type( self.sv_setClientData ) == "function" then
			self:sv_setClientData()
		end
		return unpack( results )
	end
end

function RpgPassiveHooks.ensure()
	local hooked = nil
	local function note( ok, name )
		if ok then
			hooked = hooked or {}
			hooked[#hooked + 1] = name
		end
	end
	for _, className in ipairs( RpgPassiveHooks.RESOURCE_CLASSES ) do
		local cls = _G[className]
		note( wrap( cls, "server_onMelee", resourceMelee ), className .. ".server_onMelee" )
		note( wrap( cls, "sv_onHit", resourceHit ), className .. ".sv_onHit" )
	end
	for className, perShot in pairs( RpgPassiveHooks.GUNS ) do
		note( wrap( _G[className], "sv_n_onShoot", gunShot( perShot ) ), className .. ".sv_n_onShoot" )
	end
	note( wrap( MechanicCharacter, "sv_updatePerks", jumpPerks ), "MechanicCharacter.sv_updatePerks" )
	if hooked then
		table.sort( hooked )
		print( TAG, "passive hooks:", table.concat( hooked, ", " ) )
	end
	return hooked
end
