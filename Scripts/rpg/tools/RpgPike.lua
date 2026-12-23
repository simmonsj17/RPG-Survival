-- RpgPike.lua
-- Scrapfang Pike: a spear held out in front in both hands, on the vanilla potato rifle's
-- hold, camera and aiming code (class( PotatoRifle )), with the shooting replaced by stabs.
-- Third person: the spear sits on our own joint (jnt_rpg_pike) and our own animations
-- slide it along its shaft: a jab on the rifle's "shoot", drawn back while aiming, a lunge
-- on the way out of aiming (Tools/Renderables/rpg_pike_animlist.rend).
-- First person: our own arm animations (Tools/Renderables/rpg_char_male_fp_pike.rend,
-- made by scratchpad tools/pike_arms.py): both fists on the shaft, a jab, a draw-back
-- brace and a lunge, under the rifle's animation slots (idle, shoot, aimInto, ...).
--
-- Left click: a quick jab (RpgConfig.PIKE.jabDamage).
-- Hold right click: brace (the rifle's aim) and charge; release to lunge. The server
-- times the charge from its own ticks: minDamage at once, maxDamage at chargeSeconds,
-- when the spear glints for everyone.
-- Both hits are server-side melee hits, from the character's eye along its look
-- direction, credited to the owner (so Strength and the melee skills apply). They land
-- strikeDelay after the request, in server_onFixedUpdate.

dofile( "$SURVIVAL_DATA/Scripts/game/tools/PotatoRifle.lua" )
dofile( "$SURVIVAL_DATA/Scripts/game/survival_meleeattacks.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgConfig.lua" )

local ANIMS = "$CONTENT_DATA/Tools/Renderables/rpg_pike_animlist.rend"
local RENDERABLES_TP = {
	"$GAME_DATA/Character/Char_Male/Animations/char_male_tp_spudgun.rend",
	"$GAME_DATA/Character/Char_Tools/Char_spudgun/char_spudgun_tp_animlist.rend",
	ANIMS,
	"$CONTENT_DATA/Tools/Renderables/rpg_scrapfang_pike_tp.rend",
}
local RENDERABLES_FP = {
	"$CONTENT_DATA/Tools/Renderables/rpg_char_male_fp_pike.rend",
	"$CONTENT_DATA/Tools/Renderables/rpg_scrapfang_pike_fp.rend",
}
-- the rifle's first-person slots, played with our clips. Each clip in one slot only: the
-- animation update sends every slot's weight by clip name, so a second, idle slot on the
-- same clip would send weight 0 after the playing one and hide it. (No aimShoot: only the
-- rifle's own shot plays it.)
local FP_ANIMS = {
	equip = { "rpgpike_fp_equip", { nextAnimation = "idle" } },
	unequip = { "rpgpike_fp_unequip" },
	idle = { "rpgpike_fp_idle", { looping = true } },
	shoot = { "rpgpike_fp_jab", { nextAnimation = "idle" } },
	aimInto = { "rpgpike_fp_draw", { nextAnimation = "aimIdle" } },
	aimIdle = { "rpgpike_fp_hold", { looping = true } },
	aimExit = { "rpgpike_fp_lunge", { nextAnimation = "idle", blendNext = 0 } },
	sprintInto = { "rpgpike_fp_sprint_into", { nextAnimation = "sprintIdle", blendNext = 0.2 } },
	sprintExit = { "rpgpike_fp_sprint_exit", { nextAnimation = "idle", blendNext = 0 } },
	sprintIdle = { "rpgpike_fp_sprint_idle", { looping = true } },
}
sm.tool.preloadRenderables( RENDERABLES_TP )
sm.tool.preloadRenderables( RENDERABLES_FP )
local SHINE_EFFECT = "RPG - Pike Shine"
local UP = sm.vec3.new( 0, 0, 1 )
local TICKS = 40 -- server ticks per second
local AIM_ZOOM = 0.15 -- the rifle zooms right in while aiming; a braced spear only a little

RpgPike = class( PotatoRifle )

local function cfg()
	return RpgConfig.PIKE
end

-- Critical hits: a base chance plus the owner's Luck (published in publicData.rpg.mods).
function RpgPike.critChance( mods )
	local luck = type( mods ) == "table" and mods.pikeCritChance
	if type( luck ) ~= "number" or luck ~= luck or luck < 0 then
		luck = 0
	end
	return cfg().baseCritChance + luck
end

-- Returns the strike's damage and whether it crit. roll: random number in [0,1).
function RpgPike.critDamage( damage, mods, roll )
	if type( damage ) ~= "number" or type( roll ) ~= "number" or roll >= RpgPike.critChance( mods ) then
		return damage, false
	end
	return damage * cfg().critMult, true
end
function RpgPike.random() return math.random() end -- replaceable in tests

local function ownerMods( owner )
	local ok, data = pcall( function() return owner.publicData end )
	local rpg = ok and type( data ) == "table" and data.rpg or nil
	return type( rpg ) == "table" and rpg.mods or nil
end

-- Lunge damage for a charge held this many seconds (whole points).
function RpgPike.damageFor( seconds )
	local c = cfg()
	local t = type( seconds ) == "number" and seconds == seconds and seconds or 0
	local f = math.max( 0, math.min( t / c.chargeSeconds, 1 ) )
	return math.floor( c.minDamage + ( c.maxDamage - c.minDamage ) * f + 0.5 )
end

local function ownerCharacter( self )
	local owner = self.tool:getOwner()
	local character = owner and sm.exists( owner ) and owner.character or nil
	return ( character and sm.exists( character ) ) and character or nil
end

local function copy( list )
	local out = {}
	for i, v in ipairs( list ) do out[i] = v end
	return out
end

-- Client ----------------------------------------------------------------------------------

function RpgPike.client_onCreate( self )
	PotatoRifle.client_onCreate( self )
	self.rpgCooldown = 0
end

-- The rifle's equip, with the pike in place of the gun.
function RpgPike.client_onEquip( self, animate )
	if animate then
		local character = ownerCharacter( self )
		if character then
			sm.effect.playHostedEffect( "Mechanic - Sledgehammer Equip", character )
		end
	end
	self.wantEquipped = true
	self.aiming = false
	local cameraWeight, cameraFPWeight = self.tool:getCameraWeights()
	self.aimWeight = math.max( cameraWeight, cameraFPWeight )
	self.jointWeight = 0.0
	self.tool:setTpRenderables( copy( RENDERABLES_TP ) )
	if self.tool:isLocal() then
		-- our clips are found by name in these, so they go in before the animations load
		self.tool:setFpRenderables( copy( RENDERABLES_FP ) )
		self.rpgFpReady = true
	end
	self:loadAnimations()
	setTpAnimation( self.tpAnimations, "pickup", 0.0001 )
	if self.tool:isLocal() then
		swapFpAnimation( self.fpAnimations, "unequip", "equip", 0.2 )
	end
end

-- The rifle's animations, with our first-person clips once our renderables are on.
function RpgPike.loadAnimations( self )
	PotatoRifle.loadAnimations( self )
	if self.rpgFpReady and self.tool:isLocal() then
		self.fpAnimations = createFpAnimations( self.tool, FP_ANIMS )
	end
end

function RpgPike.client_onUnequip( self, animate )
	if self.rpgCharge and self.tool:isLocal() then
		self.network:sendToServer( "sv_rpgPikeCancel" )
	end
	self.rpgCharge = nil
	PotatoRifle.client_onUnequip( self, animate )
end

function RpgPike.client_onUpdate( self, dt )
	PotatoRifle.client_onUpdate( self, dt )
	self.rpgCooldown = math.max( ( self.rpgCooldown or 0 ) - dt, 0 )
	if not self.equipped then
		return
	end
	-- after the rifle's camera: only a slight zoom while braced
	local weight = ( self.aimWeight or 0 ) * AIM_ZOOM
	self.tool:updateCamera( 2.8, 30.0, sm.vec3.new( 0.65, 0.0, 0.05 ), weight )
	self.tool:updateFpCamera( 30.0, sm.vec3.new( 0.0, 0.0, 0.0 ), weight, self.aiming and 0.5 or 1 )
	if self.tool:isLocal() then
		self:rpgHoldPose()
		self.tool:setCrossHairAlpha( 1.0 )
		self.tool:setInteractionTextSuppressed( false )
		local charge = self.rpgCharge
		if charge then
			charge.time = charge.time + dt
			if not charge.full and charge.time >= cfg().chargeSeconds then
				charge.full = true
				self.network:sendToServer( "sv_rpgPikeFull" )
			end
		end
	end
end

-- TEST ONLY (/rpgpikepose): a first-person clip and time to hold still for screenshots.
local FROZEN_POSES = {
	idle = { "rpgpike_fp_idle", 0 },
	jab = { "rpgpike_fp_jab", 0.15 },     -- full extension
	draw = { "rpgpike_fp_hold", 0 },      -- braced, drawn back
	lunge = { "rpgpike_fp_lunge", 0.13 }, -- full extension
	sprint = { "rpgpike_fp_sprint_idle", 0 },
}
-- After the rifle's animation update has sent this frame's clips, send them again with
-- only the frozen one showing.
function RpgPike.rpgHoldPose( self )
	local pose = RpgUi and FROZEN_POSES[RpgUi.pikePose or ""]
	local fp = self.fpAnimations
	if not pose or not fp or not fp.animations then
		return
	end
	for _, animation in pairs( fp.animations ) do
		if animation.info and animation.info.name ~= pose[1] then
			self.tool:updateFpAnimation( animation.info.name, 0, 0, animation.looping )
		end
	end
	self.tool:updateFpAnimation( pose[1], pose[2], 1, false )
end

-- Third person jab (the rifle's shoot, without the muzzle flash).
function RpgPike.onShoot( self )
	self.tpAnimations.animations.idle.time = 0
	self.tpAnimations.animations.shoot.time = 0
	self.tpAnimations.animations.aimShoot.time = 0
	setTpAnimation( self.tpAnimations, self.aiming and "aimShoot" or "shoot", 10.0 )
end

-- Third person lunge.
function RpgPike.rpgLungeAnimation( self )
	self.tpAnimations.animations.aimShoot.time = 0
	setTpAnimation( self.tpAnimations, "aimShoot", 10.0 )
end

local function swingSound( self )
	local character = ownerCharacter( self )
	if character then
		sm.effect.playHostedEffect( "Mechanic - Sledgehammer Swing", character )
	end
end

-- Left click: jab.
function RpgPike.cl_onPrimaryUse( self, state )
	if state ~= sm.tool.interactState.start or self.aiming or self.rpgCharge or self.rpgCooldown > 0 then
		return
	end
	if not ownerCharacter( self ) then
		return
	end
	self.rpgCooldown = cfg().jabCooldown
	self.sprintCooldownTimer = self.sprintCooldown or 0.3
	setFpAnimation( self.fpAnimations, "shoot", 0.05 )
	self:onShoot()
	swingSound( self )
	self.network:sendToServer( "sv_rpgPikeJab" )
end

-- Right click: brace and charge; release to lunge.
function RpgPike.cl_onSecondaryUse( self, state )
	local states = sm.tool.interactState
	if state == states.start and not self.aiming and not self.rpgCharge then
		if self.rpgCooldown > 0 then
			return
		end
		PotatoRifle.cl_onSecondaryUse( self, state )
		self.rpgCharge = { time = 0, full = false }
		self.network:sendToServer( "sv_rpgPikeCharge" )
	elseif self.rpgCharge and ( state == states.stop or state == states.null ) then
		PotatoRifle.cl_onSecondaryUse( self, state )
		self.rpgCharge = nil
		self.rpgCooldown = cfg().cooldown
		self.sprintCooldownTimer = self.sprintCooldown or 0.3
		self:rpgLungeAnimation()
		-- first person: the whole lunge, however far the draw got (the rifle's swap would
		-- start it part way through)
		if self.fpAnimations and self.fpAnimations.animations and self.fpAnimations.animations.aimExit then
			setFpAnimation( self.fpAnimations, "aimExit", 0.05 )
		end
		swingSound( self )
		self.network:sendToServer( "sv_rpgPikeRelease" )
	end
end

function RpgPike.client_onEquippedUpdate( self, primaryState, secondaryState, forceBuild )
	if forceBuild and self.rpgCharge then
		secondaryState = sm.tool.interactState.null
	end
	return PotatoRifle.client_onEquippedUpdate( self, primaryState, secondaryState )
end

-- Watchers: the owner jabbed or lunged (the owner already plays its own).
function RpgPike.cl_rpgPikeAnim( self, name )
	if self.tool:isLocal() or not self.tool:isEquipped() then
		return
	end
	if name == "jab" then
		self:onShoot()
	elseif name == "lunge" then
		self:rpgLungeAnimation()
	end
end

-- Everyone: the pike is fully charged. The glint plays at the spear tip (our pejnt_barrel
-- joint), or in front of the chest if the bone cannot be read.
function RpgPike.cl_rpgPikeCritShine( self, point )
	local ok = pcall( function() return point.x + point.y + point.z end )
	if not ok then
		return
	end
	if RpgFx then
		RpgFx.play( SHINE_EFFECT, point, cfg().shineSeconds )
	end
end

function RpgPike.cl_rpgPikeShine( self )
	local character = ownerCharacter( self )
	if not character then
		return
	end
	local point
	local ok, pos = pcall( function()
		if self.tool:isLocal() and self.tool:isInFirstPersonView() then
			return self.tool:getFpBonePos( "pejnt_barrel" )
		end
		return self.tool:getTpBonePos( "pejnt_barrel" )
	end )
	if ok and pos and ( pos - character.worldPosition ):length() < 4 then
		point = pos
	else
		point = character.worldPosition + UP * 0.6 + character.direction * 1.2
	end
	if RpgFx then
		RpgFx.play( SHINE_EFFECT, point, cfg().shineSeconds )
	else
		sm.effect.playEffect( SHINE_EFFECT, point )
	end
end

-- Server ----------------------------------------------------------------------------------

local function senderCharacter( self, sender )
	local owner = self.tool:getOwner()
	if sender == nil or owner == nil or sender ~= owner or not sm.exists( owner ) then
		return nil
	end
	local character = owner.character
	return ( character and sm.exists( character ) ) and character or nil
end

local function busy( self, now )
	local sv = self.rpgSv or {}
	return sv.strikeTick ~= nil or ( sv.readyTick ~= nil and now < sv.readyTick )
end

local function scheduleStrike( self, now, damage, cooldown, anim )
	local sv = self.rpgSv or {}
	self.rpgSv = sv
	sv.strikeTick = now + math.floor( cfg().strikeDelay * TICKS + 0.5 )
	sv.damage = damage
	sv.readyTick = now + math.floor( cooldown * TICKS + 0.5 ) - 4 -- a few ticks of network slack
	self.network:sendToClients( "cl_rpgPikeAnim", anim )
end

function RpgPike.sv_rpgPikeJab( self, _, sender )
	if not senderCharacter( self, sender ) then
		return
	end
	local now = sm.game.getCurrentTick()
	if busy( self, now ) or ( self.rpgSv and self.rpgSv.chargeTick ) then
		return
	end
	scheduleStrike( self, now, cfg().jabDamage, cfg().jabCooldown, "jab" )
end

function RpgPike.sv_rpgPikeCharge( self, _, sender )
	if not senderCharacter( self, sender ) then
		return
	end
	local now = sm.game.getCurrentTick()
	if busy( self, now ) then
		return
	end
	local sv = self.rpgSv or {}
	self.rpgSv = sv
	sv.chargeTick, sv.shone = now, nil
end

function RpgPike.sv_rpgPikeCancel( self, _, sender )
	local sv = self.rpgSv
	if senderCharacter( self, sender ) and sv then
		sv.chargeTick, sv.shone = nil, nil
	end
end

-- The owner says it is full: believed only once the server has seen it held that long
-- (a few ticks of slack for the trip to the server).
function RpgPike.sv_rpgPikeFull( self, _, sender )
	local sv = self.rpgSv
	if not senderCharacter( self, sender ) or not sv or not sv.chargeTick or sv.shone then
		return
	end
	if sm.game.getCurrentTick() - sv.chargeTick < cfg().chargeSeconds * TICKS - 6 then
		return
	end
	sv.shone = true
	self.network:sendToClients( "cl_rpgPikeShine" )
end

-- The lunge carries the body forward along the look direction, harder the longer the
-- charge. Only from the ground, so lunges can't be chained in the air.
local function rpgLungePush( character, charge )
	if not character then
		return
	end
	local ok, grounded = pcall( function() return character:isOnGround() end )
	if not ok or not grounded then
		return
	end
	local dir = character.direction
	dir = sm.vec3.new( dir.x, dir.y, 0 )
	if dir:length() < 0.01 then
		return
	end
	local c = cfg()
	local push = c.lungePushMin + ( c.lungePushMax - c.lungePushMin ) * charge
	sm.physics.applyImpulse( character, ( dir:normalize() * push + sm.vec3.new( 0, 0, c.lungeLift ) ) * character.mass, true )
end

function RpgPike.sv_rpgPikeRelease( self, _, sender )
	local sv = self.rpgSv
	if not senderCharacter( self, sender ) or not sv or not sv.chargeTick then
		return
	end
	local now = sm.game.getCurrentTick()
	local held = now - sv.chargeTick
	local shone = sv.shone
	sv.chargeTick, sv.shone = nil, nil
	if held > cfg().maxHoldSeconds * TICKS then
		return
	end
	-- a glint the server confirmed always pays the full charge
	local damage = shone and cfg().maxDamage or RpgPike.damageFor( held / TICKS )
	scheduleStrike( self, now, damage, cfg().cooldown, "lunge" )
	rpgLungePush( senderCharacter( self, sender ), shone and 1 or math.min( held / ( cfg().chargeSeconds * TICKS ), 1 ) )
end

function RpgPike.server_onFixedUpdate( self )
	local sv = self.rpgSv
	if not sv or not sv.strikeTick or sm.game.getCurrentTick() < sv.strikeTick then
		return
	end
	local damage = sv.damage
	sv.strikeTick, sv.damage = nil, nil
	local owner = self.tool:getOwner()
	local character = owner and sm.exists( owner ) and owner.character or nil
	if not character or not sm.exists( character ) or not damage then
		return
	end
	local eye = character.worldPosition + UP * 0.6
	local crit
	damage, crit = RpgPike.critDamage( damage, ownerMods( owner ), RpgPike.random() )
	if crit then
		-- the full-charge glint, out at the spear tip. Played on each client through RpgFx,
		-- which stops it: sm.effect.playEffect from the server never stopped its looping
		-- sparkle, and its light stayed lit (owner, 2026-12-22)
		self.network:sendToClients( "cl_rpgPikeCritShine", eye + character.direction * ( cfg().reach * 0.8 ) )
	end
	sm.melee.meleeAttack( melee_sledgehammer, damage, eye, character.direction * cfg().reach, owner )
end
