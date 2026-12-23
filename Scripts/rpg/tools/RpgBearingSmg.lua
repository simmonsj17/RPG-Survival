-- RpgBearingSmg.lua
-- Bearing SMG: the vanilla spudgun (class( PotatoRifle ): its hold, aiming and shot
-- animation) with our own model (the owner's Meshy "Steambrush Blaster",
-- Tools/Renderables/rpg_bearing_smg.rend, skinned to the spudgun's root_spudgun joint),
-- firing steel bearings full auto from a 16-round magazine (RpgConfig.BEARING_SMG).
--
-- Holding left click: the owner's client asks for each shot (sv_rpgSmgFire). The server
-- checks the owner, the muzzle position, the magazine and the fire rate (RpgSmg), spends
-- one Bearing Rounds and fires the bearing itself with the configured damage. The client
-- keeps its own magazine copy for the counter and reload bar (RpgUi), corrected by the
-- server (cl_rpgSmgSync). R reloads early. Right click aims, as the spudgun does.

dofile( "$SURVIVAL_DATA/Scripts/game/tools/PotatoRifle.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgConfig.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgSmg.lua" )

RpgBearingSmg = class( PotatoRifle )

local TAG = "[RPG]"
local MODEL = "$CONTENT_DATA/Tools/Renderables/rpg_bearing_smg.rend"
local RENDERABLES_TP = {
	"$GAME_DATA/Character/Char_Male/Animations/char_male_tp_spudgun.rend",
	"$GAME_DATA/Character/Char_Tools/Char_spudgun/char_spudgun_tp_animlist.rend",
	MODEL,
}
local RENDERABLES_FP = {
	"$GAME_DATA/Character/Char_Tools/Char_spudgun/char_spudgun_fp_animlist.rend",
	MODEL,
}
sm.tool.preloadRenderables( RENDERABLES_TP )
sm.tool.preloadRenderables( RENDERABLES_FP )

local function list( t )
	local out = {}
	for i, v in ipairs( t ) do out[i] = v end
	return out
end

local function cfg()
	return RpgConfig.BEARING_SMG
end

-- A real vector (Vec3 userdata in game): numeric x, y, z and vector maths that works.
local function isVec3( v )
	if v == nil then
		return false
	end
	local ok, len = pcall( function()
		local s = v.x + v.y + v.z
		return s == s and ( v - v ):length()
	end )
	return ok and len == 0
end

local function ammoUsed()
	local ok, on = pcall( sm.game.getEnableAmmoConsumption )
	return ok and on == true
end

-- Bearing Rounds in this inventory, or nil when ammo isn't used (the magazine is capped to it).
local function available( inventory )
	if not ammoUsed() then
		return nil
	end
	local ok, n = pcall( sm.container.totalQuantity, inventory, sm.uuid.new( cfg().roundsUuid ) )
	return ok and n or 0
end

-- Client ----------------------------------------------------------------------------------

function RpgBearingSmg.clState( self )
	if not self.rpgSmg then
		self.rpgSmg = RpgSmg.newState()
	end
	return self.rpgSmg
end

-- The counter and reload bar read this (RpgPlayer's coil bar, coilKind "smg").
function RpgBearingSmg.clPublish( self )
	if not RpgUi then
		return
	end
	local st = self:clState()
	local tick = sm.game.getCurrentTick()
	RpgUi.coilSeenTick = tick
	RpgUi.coilKind = "smg"
	local reload = RpgSmg.reloadFraction( st, tick, available( sm.localPlayer.getInventory() ) ) -- caps the magazine first
	RpgUi.smgInfo = { mag = st.mag, max = cfg().magazine, reload = reload }
end

function RpgBearingSmg.clFire( self )
	local owner = self.tool:getOwner()
	if not owner or owner.character == nil or self.fireCooldownTimer > 0 then
		return
	end
	if ammoUsed() and not sm.container.canSpend( sm.localPlayer.getInventory(), sm.uuid.new( cfg().roundsUuid ), 1 ) then
		self.fireCooldownTimer = 0.3
		sm.audio.play( "PotatoRifle - NoAmmo" )
		return
	end
	local st = self:clState()
	local ok = RpgSmg.tryFire( st, sm.game.getCurrentTick(), available( sm.localPlayer.getInventory() ) )
	if not ok then
		return
	end
	local firstPerson = self.tool:isInFirstPersonView()
	local dir = sm.localPlayer.getDirection()
	dir = dir:rotate( math.rad( 0.955 ), sm.camera.getRight() ) -- the spudgun's 50 m sight calibration
	dir = sm.noise.gunSpread( dir, self.aiming and cfg().aimSpread or cfg().spread )
	local tp = self:calculateTpMuzzlePos()
	local fp = firstPerson and self:calculateFpMuzzlePos() or tp
	self.network:sendToServer( "sv_rpgSmgFire", { start = self:calculateFirePosition(), dir = dir, tp = tp, fp = fp } )
	self.fireCooldownTimer = RpgSmg.fireInterval()
	self.sprintCooldownTimer = self.sprintCooldown
	self:onShoot()
	setFpAnimation( self.fpAnimations, self.aiming and "aimShoot" or "shoot", 0.05 )
end

-- The rifle's equip, with our model in place of the spudgun parts.
function RpgBearingSmg.client_onEquip( self, animate )
	if animate then
		sm.audio.play( "PotatoRifle - Equip", self.tool:getPosition() )
	end
	self.wantEquipped = true
	self.aiming = false
	local cameraWeight, cameraFPWeight = self.tool:getCameraWeights()
	self.aimWeight = math.max( cameraWeight, cameraFPWeight )
	self.jointWeight = 0.0
	self.tool:setTpRenderables( list( RENDERABLES_TP ) )
	self:loadAnimations()
	setTpAnimation( self.tpAnimations, "pickup", 0.0001 )
	if self.tool:isLocal() then
		self.tool:setFpRenderables( list( RENDERABLES_FP ) )
		swapFpAnimation( self.fpAnimations, "unequip", "equip", 0.2 )
	end
end

-- Full auto: fires while left click is held (start or hold), as fast as the rate allows.
function RpgBearingSmg.client_onEquippedUpdate( self, primaryState, secondaryState )
	if secondaryState ~= self.prevSecondaryState then
		self:cl_onSecondaryUse( secondaryState )
		self.prevSecondaryState = secondaryState
	end
	self.prevPrimaryState = primaryState
	if primaryState == sm.tool.interactState.start or primaryState == sm.tool.interactState.hold then
		self:clFire()
	end
	self:clPublish()
	return true, true
end

-- R: reload early.
function RpgBearingSmg.client_onReload( self )
	if RpgSmg.startReload( self:clState(), sm.game.getCurrentTick(), available( sm.localPlayer.getInventory() ) ) then
		self.network:sendToServer( "sv_rpgSmgReload" )
	end
	return true
end

-- The server's magazine, to correct ours.
function RpgBearingSmg.cl_rpgSmgSync( self, params )
	if type( params ) ~= "table" then
		return
	end
	local st = self:clState()
	st.mag = tonumber( params.mag ) or st.mag
	local left = tonumber( params.reloadLeft ) or 0
	st.reloadUntil = left > 0 and ( sm.game.getCurrentTick() + left ) or nil
end

-- Server -----------------------------------------------------------------------------------

function RpgBearingSmg.svState( self )
	if not self.rpgSvSmg then
		self.rpgSvSmg = RpgSmg.newState()
	end
	return self.rpgSvSmg
end

function RpgBearingSmg.svSync( self, owner )
	local st = self:svState()
	local tick = sm.game.getCurrentTick()
	RpgSmg.update( st, tick, available( owner:getInventory() ) )
	self.network:sendToClient( owner, "cl_rpgSmgSync", { mag = st.mag, reloadLeft = st.reloadUntil and ( st.reloadUntil - tick ) or 0 } )
end

function RpgBearingSmg.sv_rpgSmgReload( self, _, sender )
	local owner = self.tool:getOwner()
	if sender == nil or owner == nil or sender ~= owner or not sm.exists( owner ) then
		return
	end
	RpgSmg.startReload( self:svState(), sm.game.getCurrentTick(), available( owner:getInventory() ) )
	self:svSync( owner )
end

function RpgBearingSmg.sv_rpgSmgFire( self, params, sender )
	local owner = self.tool:getOwner()
	if sender == nil or owner == nil or sender ~= owner or not sm.exists( owner ) then
		return
	end
	local character = owner.character
	if character == nil or not sm.exists( character ) then
		return
	end
	if type( params ) ~= "table" or not isVec3( params.start ) or not isVec3( params.dir ) then
		return
	end
	local c = cfg()
	local origin = character.worldPosition
	if ( params.start - origin ):length() > c.maxStartDistance or params.dir:length() < 0.5 then
		return
	end
	local function near( v )
		return isVec3( v ) and ( v - origin ):length() <= c.maxStartDistance and v or params.start
	end
	local rounds = sm.uuid.new( c.roundsUuid )
	local inventory = owner:getInventory()
	local spend = ammoUsed()
	if spend and not sm.container.canSpend( inventory, rounds, 1 ) then
		self:svSync( owner )
		return
	end
	local st = self:svState()
	local tick = sm.game.getCurrentTick()
	if not RpgSmg.tryFire( st, tick, available( inventory ) ) then
		self:svSync( owner )
		return
	end
	-- Marksman's Ammo Saver: a chance the shot uses no round
	local mods = RpgPassiveHooks and RpgPassiveHooks.modsOf and RpgPassiveHooks.modsOf( owner )
	local save = mods and tonumber( mods.ammoSaveChance ) or 0
	if spend and save > 0 and math.random() < math.min( save, 0.9 ) then
		spend = false
	end
	if spend then
		sm.container.beginTransaction()
		sm.container.spend( inventory, rounds, 1, true )
		if not sm.container.endTransaction() then
			st.mag = st.mag + 1
			self:svSync( owner )
			return
		end
	end
	local velocity = params.dir:normalize() * c.fireVelocity
	local ok, err = pcall( sm.projectile.customProjectileAttack, nil, sm.uuid.new( c.projectileUuid ), c.damage,
		params.start, velocity, owner, near( params.tp ), near( params.fp ) )
	if not ok and not self.rpgFireErrorLogged then
		self.rpgFireErrorLogged = true
		print( TAG, "bearing smg: shot failed:", err )
	end
	self.network:sendToClients( "cl_n_onShoot" )
	if st.mag <= 0 then
		self:svSync( owner )
	end
end
