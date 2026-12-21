-- RpgNetLauncher.lua
-- Shock Net Launcher: the vanilla spudgun (class( PotatoRifle ): its hold, aiming and shot
-- animation) with our own model (the user's Meshy coil cannon, Tools/Renderables/
-- rpg_shock_launcher.rend, skinned to the spudgun's root_spudgun joint in place of the five
-- spudgun parts), firing an electric net instead of potatoes.
--
-- Left click: the owner's client asks to fire (sv_rpgNetFire, checked: the owner, the
-- reload). The server passes the shot to the owner's RpgPlayer, which spends the battery
-- shot, flies the net and stuns what it hits (RpgPlayer.sv_e_rpgNetFire; RpgNetFx draws
-- it on every client). Right click aims, as the spudgun does.

dofile( "$SURVIVAL_DATA/Scripts/game/tools/PotatoRifle.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgConfig.lua" )

RpgNetLauncher = class( PotatoRifle )

local MODEL = "$CONTENT_DATA/Tools/Renderables/rpg_shock_launcher.rend"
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
	return RpgConfig.NET_LAUNCHER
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

-- Client ----------------------------------------------------------------------------------

function RpgNetLauncher.cl_onPrimaryUse( self, state )
	local owner = self.tool:getOwner()
	if not owner or owner.character == nil or state ~= sm.tool.interactState.start or self.fireCooldownTimer > 0 then
		return
	end
	-- the HUD knows the charge and batteries (RpgPlayer); the server checks again
	if RpgUi and RpgUi.netCanFire == false then
		self.fireCooldownTimer = 0.3
		sm.audio.play( "PotatoRifle - NoAmmo" )
		return
	end
	local start = self:calculateFirePosition()
	local dir = sm.localPlayer.getDirection()
	self.network:sendToServer( "sv_rpgNetFire", { start = start, dir = dir } )
	self.fireCooldownTimer = cfg().reloadSeconds
	self.sprintCooldownTimer = self.sprintCooldown
	self:onShoot()
	setFpAnimation( self.fpAnimations, self.aiming and "aimShoot" or "shoot", 0.05 )
end

-- The rifle's equip, with our model in place of the spudgun parts.
function RpgNetLauncher.client_onEquip( self, animate )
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

function RpgNetLauncher.client_onEquippedUpdate( self, primaryState, secondaryState )
	if RpgUi then
		RpgUi.coilSeenTick = sm.game.getCurrentTick()
		RpgUi.coilKind = "net"
	end
	return PotatoRifle.client_onEquippedUpdate( self, primaryState, secondaryState )
end

-- Server -----------------------------------------------------------------------------------

function RpgNetLauncher.sv_rpgNetFire( self, params, sender )
	local owner = self.tool:getOwner()
	if sender == nil or owner == nil or sender ~= owner or not sm.exists( owner ) then
		return
	end
	if type( params ) ~= "table" or not isVec3( params.start ) or not isVec3( params.dir ) then
		return
	end
	local now = sm.game.getCurrentTick()
	local minTicks = math.floor( cfg().reloadSeconds * 40 ) - 4 -- a little slack for lag
	if self.rpgLastShotTick and now - self.rpgLastShotTick < minTicks then
		return
	end
	self.rpgLastShotTick = now
	sm.event.sendToPlayer( sender, "sv_e_rpgNetFire", { start = params.start, dir = params.dir } )
	self.network:sendToClients( "cl_n_onShoot" )
end
