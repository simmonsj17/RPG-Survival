-- RpgThrowHammer.lua
-- Thunder Cleaver: a coil-powered axe on the vanilla sledgehammer's skeleton and
-- animations (left click swings as normal; model from the owner's Meshy asset) that can be
-- thrown with right click. It flies straight, hits the first thing in its path with a
-- sledgehammer melee hit, then flies back to the thrower's hand.
--
-- Flow: owner client starts the throw -> sv_rpgThrow (validated) -> cl_rpgThrow on all
-- clients draws the flight. The owner's client tests for hits along the path and reports
-- the point -> sv_rpgThrowHit (validated, does the melee hit) -> cl_rpgThrowReturn.

dofile( "$SURVIVAL_DATA/Scripts/game/tools/Sledgehammer.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgConfig.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgThrow.lua" )

local TAG = "[RPG]"
local HAMMER = "$CONTENT_DATA/Tools/Renderables/rpg_thunder_cleaver.rend"
local HANDS_TP = {
	"$GAME_DATA/Character/Char_Male/Animations/char_male_tp_sledgehammer.rend",
	"$GAME_DATA/Character/Char_Tools/Char_sledgehammer/char_sledgehammer_tp_animlist.rend",
}
local HANDS_FP = { "$GAME_DATA/Character/Char_Tools/Char_sledgehammer/char_sledgehammer_fp_animlist.rend" }
sm.tool.preloadRenderables( { HAMMER } )
local FLIGHT_EFFECT = "RPG - Thrown Hammer"
local THROW_SWING = "sledgehammer_attack1"
local RELEASE_DELAY = 0.12 -- seconds into the swing before the hammer leaves the hand
local UP = sm.vec3.new( 0, 0, 1 )

RpgThrowHammer = class( Sledgehammer )

local function cfg()
	return RpgConfig.THROW_HAMMER
end

local function ownerCharacter( self )
	local owner = self.tool:getOwner()
	local character = owner and sm.exists( owner ) and owner.character or nil
	return ( character and sm.exists( character ) ) and character or nil
end

-- Where the returning hammer flies to: roughly the thrower's right hand.
local function handPosition( character )
	return character.worldPosition + UP * 0.45 + character.direction * 0.4
end

-- Hammer in hand or not (hands keep the sledgehammer pose either way).
function RpgThrowHammer.rpgSetHammerInHand( self, inHand, keepAnimation )
	local tp, fp = {}, {}
	for _, r in ipairs( HANDS_TP ) do tp[#tp + 1] = r end
	for _, r in ipairs( HANDS_FP ) do fp[#fp + 1] = r end
	if inHand then
		tp[#tp + 1] = HAMMER
		fp[#fp + 1] = HAMMER
	end
	self.tool:setTpRenderables( tp )
	if self.isLocal then
		self.tool:setFpRenderables( fp )
	end
	self:loadAnimations()
	local anim = ( inHand or keepAnimation ) and "equip" or "idle"
	setTpAnimation( self.tpAnimations, anim, 0.0001 )
	if self.isLocal then
		setFpAnimation( self.fpAnimations, anim, 0.0 )
	end
end

-- Client: a hammer flight starts (for the owner and everyone watching).
function RpgThrowHammer.rpgBeginFlight( self, start, dir )
	self:rpgEndFlight( false )
	self.rpgFlight = RpgThrow.newFlight( start, dir )
	self.rpgFxScale = nil
	local ok, effect = pcall( sm.effect.createEffect, FLIGHT_EFFECT )
	if ok and effect then
		self.rpgFx = effect
		effect:setPosition( start )
		effect:start()
	else
		print( TAG, "thrown hammer effect missing:", tostring( effect ) )
	end
	if self.equipped then
		self:rpgSetHammerInHand( false )
	end
end

-- Client: the flight is over. caught = it reached the hand (play the catch).
function RpgThrowHammer.rpgEndFlight( self, caught )
	if self.rpgFx then
		if sm.exists( self.rpgFx ) then
			self.rpgFx:stopImmediate()
			self.rpgFx:destroy()
		end
		self.rpgFx = nil
	end
	if not self.rpgFlight then
		return
	end
	self.rpgFlight = nil
	self.rpgCooldown = cfg().cooldown
	if self.equipped and sm.exists( self.tool ) then
		self:rpgSetHammerInHand( true )
		if caught then
			local character = ownerCharacter( self )
			if character then
				sm.effect.playEffect( "Mechanic - Sledgehammer Equip", character.worldPosition )
			end
		end
	end
end

-- hand: where a returning hammer is heading (nil on the way out).
local function updateEffect( self, hand )
	local f, fx = self.rpgFlight, self.rpgFx
	if not f or not fx or not sm.exists( fx ) then
		return
	end
	-- Out: head first, spun end over end around the sideways axis ("tumble", the
	-- hammer) or around the flight line ("drill", for spears).
	-- Back: no spin, handle first toward the hand (the head trails), ready to catch.
	local lead = f.dir
	local returning = f.phase ~= "out"
	if returning and hand then
		local toHand = hand - f.pos
		if toHand:length() > 0.01 then
			lead = toHand:normalize() * -1
		end
	end
	local side = lead:cross( UP )
	if side:length() < 0.01 then
		side = sm.vec3.new( 1, 0, 0 ) -- thrown straight up or down
	end
	side = side:normalize()
	local a, face = RpgThrow.modelAxis(), RpgThrow.faceAxis()
	-- 1) handle along the flight line (this leaves the roll around it to chance)
	local headFirst = sm.vec3.getRotation( sm.vec3.new( a.x, a.y, a.z ), lead )
	-- 2) fix the roll: the striking faces go into the flip plane, so the head comes
	--    over face-first like a hammer blow
	local faceNow = headFirst * sm.vec3.new( face.x, face.y, face.z )
	local faceWanted = side:cross( lead ):normalize()
	local roll
	if faceNow:dot( faceWanted ) < -0.999 then
		roll = sm.quat.angleAxis( math.pi, lead )
	else
		roll = sm.vec3.getRotation( faceNow, faceWanted )
	end
	headFirst = sm.quat.angleAxis( math.rad( cfg().rollDegrees or 0 ), lead ) * roll * headFirst
	if returning then
		fx:setPosition( f.pos )
		fx:setRotation( headFirst )
		return
	end
	local spinAxis = cfg().spinStyle == "drill" and lead or side
	local scale = cfg().modelScale or 1
	if self.rpgFxScale ~= scale then
		self.rpgFxScale = scale
		fx:setScale( sm.vec3.new( scale, scale, scale ) )
	end
	fx:setPosition( f.pos )
	local angle = f.spin * ( cfg().spinDirection == -1 and -1 or 1 )
	fx:setRotation( sm.quat.angleAxis( angle, spinAxis ) * headFirst )
end

-- Owner client: did the segment hit anything? Reports the hit to the server.
local function testHit( self, from, to )
	local character = ownerCharacter( self )
	local hit, result = sm.physics.spherecast( from, to, cfg().hitRadius, character )
	if not hit or not result then
		return false
	end
	local point = result.pointWorld
	RpgThrow.turnBack( self.rpgFlight, point )
	self.network:sendToServer( "sv_rpgThrowHit", { point = point } )
	return true
end

-- Callbacks -------------------------------------------------------------------------------

function RpgThrowHammer.client_onCreate( self )
	Sledgehammer.client_onCreate( self )
	self.rpgCooldown = 0
end

function RpgThrowHammer.client_onDestroy( self )
	self:rpgEndFlight( false )
	if self.rpgGlow and sm.exists( self.rpgGlow ) then
		self.rpgGlow:destroy()
	end
	self.rpgGlow = nil
end

-- A faint blue light on the axe while it is in the hand and its coil is charged (the
-- server tells every client, in RpgUi.cleaverGlow), placed like the glowstick's.
local GLOW_EFFECT = "RPG - Cleaver Glow"
function RpgThrowHammer.rpgUpdateGlow( self )
	local owner = self.tool:getOwner()
	local character = ownerCharacter( self )
	local charged = owner and RpgUi and RpgUi.cleaverGlow and RpgUi.cleaverGlow[owner.id]
	local want = charged and character and self.equipped and not self.rpgFlight and not self.rpgPendingThrow
	if not want then
		if self.rpgGlow and sm.exists( self.rpgGlow ) and self.rpgGlow:isPlaying() then
			self.rpgGlow:stop()
		end
		return
	end
	if not self.rpgGlow or not sm.exists( self.rpgGlow ) then
		self.rpgGlow = sm.effect.createEffect( GLOW_EFFECT )
	end
	if self.isLocal and self.tool:isInFirstPersonView() then
		self.rpgGlow:detach()
		self.rpgGlow:setPosition( self.tool:getFpBonePos( "jnt_right_hand" ) )
	else
		self.rpgGlow:setHost( character, "jnt_right_hand" )
	end
	if not self.rpgGlow:isPlaying() then
		self.rpgGlow:start()
	end
end

-- Vanilla's equip sets the vanilla hammer; swap in the cleaver (or empty hands
-- while it is still flying).
function RpgThrowHammer.client_onEquip( self, animate )
	Sledgehammer.client_onEquip( self, animate )
	self:rpgSetHammerInHand( self.rpgFlight == nil, true )
end

function RpgThrowHammer.client_onUnequip( self, animate )
	self.rpgPendingThrow = nil
	Sledgehammer.client_onUnequip( self, animate )
end

function RpgThrowHammer.client_onUpdate( self, dt )
	Sledgehammer.client_onUpdate( self, dt )
	self.rpgCooldown = math.max( ( self.rpgCooldown or 0 ) - dt, 0 )
	self:rpgUpdateGlow()

	-- the swing has reached the release point: let go of the hammer
	if self.rpgPendingThrow and self.isLocal then
		self.rpgPendingThrow = self.rpgPendingThrow - dt
		if self.rpgPendingThrow <= 0 then
			self.rpgPendingThrow = nil
			local dir = sm.localPlayer.getDirection()
			local start = sm.localPlayer.getRaycastStart() + dir * 0.6
			self:rpgBeginFlight( start, dir )
			self.network:sendToServer( "sv_rpgThrow", { start = start, dir = dir } )
		end
	end

	local f = self.rpgFlight
	if not f then
		return
	end
	local character = ownerCharacter( self )
	if not character or RpgThrow.expired( f ) then
		self:rpgEndFlight( false )
		return
	end
	if f.phase == "out" then
		local from, to = RpgThrow.stepOut( f, dt )
		if self.isLocal and not f.reported then
			if testHit( self, from, to ) then
				f.reported = true
			end
		end
	elseif RpgThrow.stepBack( f, handPosition( character ), dt ) then
		self:rpgEndFlight( true )
		return
	end
	updateEffect( self, handPosition( character ) )
end

function RpgThrowHammer.client_onEquippedUpdate( self, primaryState, secondaryState, forceBuild )
	-- held: RpgPlayer shows the coil bar while this is recent
	RpgUi.coilSeenTick = sm.game.getCurrentTick()
	RpgUi.coilKind = "cleaver"
	-- no hammer in hand: nothing to swing or throw
	if self.rpgFlight or self.rpgPendingThrow then
		return true, true
	end
	if secondaryState == sm.tool.interactState.start and not forceBuild
		and self.rpgCooldown <= 0 and self.attackCooldownTimer <= 0 then
		self.rpgPendingThrow = RELEASE_DELAY
		self.network:sendToServer( "server_startEvent", { name = THROW_SWING } )
		sm.effect.playHostedEffect( "Mechanic - Sledgehammer Swing", self.tool:getOwner():getCharacter() )
		return true, true
	end
	-- The swing lands on the same frame vanilla's would, but we deal the blow ourselves
	-- with the cleaver's shorter reach (vanilla's sledgehammer reaches 3 m), then clear
	-- pendingRaycastFlag so vanilla doesn't hit again.
	local landed = false
	if self.pendingRaycastFlag and self.fpAnimations and self.swings and self.swingFrames then
		local swing = self.swings[self.currentSwing]
		local anim = self.fpAnimations.animations and self.fpAnimations.animations[swing]
		local frameTime = self.swingFrames[self.currentSwing] or 0
		if self.fpAnimations.currentAnimation == swing and anim and frameTime ~= 0 and anim.time >= frameTime then
			self.pendingRaycastFlag = false
			landed = true
			local start, dir = sm.localPlayer.getRaycastStart(), sm.localPlayer.getDirection()
			local reach = cfg().swingReach
			local hit, result = sm.localPlayer.getRaycast( reach, start, dir )
			sm.melee.meleeAttack( melee_sledgehammer, cfg().swingDamage, start, dir * reach, self.tool:getOwner() )
			if hit then
				self.freezeTimer = self.freezeDuration
			end
			if hit and result then
				self.network:sendToServer( "sv_rpgSwingHit", { point = result.pointWorld } )
			end
		end
	end
	Sledgehammer.client_onEquippedUpdate( self, primaryState, secondaryState )
	return true, true
end

function RpgThrowHammer.cl_rpgThrow( self, params )
	if self.isLocal or type( params ) ~= "table" then
		return -- the thrower already started its own flight
	end
	self:rpgBeginFlight( params.start, params.dir )
end

-- Watchers: the server confirmed a thrown hit, so the hammer flies back from there (the
-- thrower already turned back). The shock itself comes from RpgPlayer.cl_rpgCleaverFx.
function RpgThrowHammer.cl_rpgThrowReturn( self, params )
	if type( params ) ~= "table" or params.point == nil then
		return
	end
	if not self.isLocal and self.rpgFlight then
		RpgThrow.turnBack( self.rpgFlight, params.point )
	end
end

-- Server -----------------------------------------------------------------------------------

-- A real vector (Vec3 userdata in game): numeric x, y, z and vector maths that works.
-- A plain table sent over the network has no maths and is refused.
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

local function senderCharacter( self, sender )
	local owner = self.tool:getOwner()
	if sender == nil or owner == nil or sender ~= owner or not sm.exists( owner ) then
		return nil
	end
	local character = owner.character
	return ( character and sm.exists( character ) ) and character or nil
end

function RpgThrowHammer.sv_rpgThrow( self, params, sender )
	local character = senderCharacter( self, sender )
	if not character or type( params ) ~= "table" or not isVec3( params.start ) or not isVec3( params.dir ) then
		return
	end
	local dir = RpgThrow.cleanDirection( params.dir )
	if not dir or ( params.start - character.worldPosition ):length() > 4 then
		return
	end
	local now = sm.game.getCurrentTick()
	local sv = self.rpgSv or {}
	local minTicks = math.floor( cfg().cooldown * 40 )
	if sv.active and now - sv.tick < cfg().maxFlightSeconds * 40 then
		return -- still in the air
	end
	if sv.tick and now - sv.tick < minTicks then
		return
	end
	self.rpgSv = { active = true, tick = now, dir = dir }
	self.network:sendToClients( "cl_rpgThrow", { start = params.start, dir = dir } )
end

-- A swing landed: lightning for everyone. Visual only (the damage is vanilla's melee
-- hit), but still checked: the owner, within reach, and rate limited.
function RpgThrowHammer.sv_rpgSwingHit( self, params, sender )
	local character = senderCharacter( self, sender )
	if not character or type( params ) ~= "table" or not isVec3( params.point ) then
		return
	end
	if ( params.point - character.worldPosition ):length() > cfg().swingReach + 2 then
		return
	end
	local now = sm.game.getCurrentTick()
	if self.rpgSwingFxTick and now - self.rpgSwingFxTick < cfg().swingFxCooldown * 40 then
		return
	end
	self.rpgSwingFxTick = now
	local eye = character.worldPosition + UP * 0.6
	local dir = params.point - eye
	dir = dir:length() > 0.01 and dir:normalize() or character.direction
	sm.event.sendToPlayer( sender, "sv_e_rpgCleaverStrike", { point = params.point, dir = dir } )
end

function RpgThrowHammer.sv_rpgThrowHit( self, params, sender )
	local character = senderCharacter( self, sender )
	local sv = self.rpgSv
	if not character or not sv or not sv.active or type( params ) ~= "table" or not isVec3( params.point ) then
		return
	end
	local now = sm.game.getCurrentTick()
	local flightTicks = ( cfg().maxRange / cfg().speed + 1 ) * 40
	sv.active = false
	if now - sv.tick > flightTicks or not RpgThrow.validHit( params.point, character.worldPosition ) then
		return
	end
	-- a sledgehammer blow at the impact point, credited to the thrower
	local dir = sv.dir
	sm.melee.meleeAttack( melee_sledgehammer, cfg().damage, params.point - dir * 0.75, dir * 1.5, sender )
	self.network:sendToClients( "cl_rpgThrowReturn", { point = params.point } )
	sm.event.sendToPlayer( sender, "sv_e_rpgCleaverStrike", { point = params.point, dir = dir } )
end
