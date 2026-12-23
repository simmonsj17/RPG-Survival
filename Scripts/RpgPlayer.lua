-- RpgPlayer.lua
-- Player script for the RPG Survival custom game. Extends vanilla SurvivalPlayer.
--
-- Per-player profile (load, repair, save), private sync to the owning client, XP HUD,
-- stats screen with point spending, knockout XP penalty.
-- Phase 4 (tier-A stats): Vitality max HP, Resistance on damage taken here;
-- Strength/Marksmanship are read by RpgHitHooks from player.publicData.rpg.
-- Phase 5: Agility (client side, RpgAgility) from the snapshot.
-- Phase 6 (reworked into skill trees): skills (regeneration, Hearty Eater, Iron Legs, Unshakable,
-- Second Wind, Dodge, Deep Breath, ... here; robot/tool ones in RpgHitHooks and
-- RpgPassiveHooks), respec cost.
--
-- SECURITY: any method on this class can be invoked by a client through the network
-- by name. So:
--   * XP / save / profile logic lives in LOCAL functions (not reachable remotely).
--   * sv_e_* methods are engine-event entry points; they reject network calls
--     (a network call passes the sending Player as 2nd argument, sm.event passes nil).
--   * sv_rpg* network handlers check that the sender is this script's player.

dofile( "$SURVIVAL_DATA/Scripts/game/SurvivalPlayer.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/RpgCore.lua" )
dofile( "$SURVIVAL_DATA/Scripts/game/survival_meleeattacks.lua" )

---@class RpgPlayer : SurvivalPlayer
RpgPlayer = class( SurvivalPlayer )

local TAG = "[RPG]"
local SAVE_INTERVAL_TICKS = 5 * 40
local PENDING_TIMEOUT_TICKS = 3 * 40
local MAX_ALLOCATE_PER_REQUEST = 5
local LEVEL_FX_TICKS = 4 * 40 -- keep the effect box this long so the effect can finish
local XP_POPUP_TICKS = 100     -- "+N XP" popup lifetime (2.5 s)
local XP_POPUP_MERGE_TICKS = 20 -- gains this close together add up into one popup
local TARGET_RAYCAST_FRAMES = 6   -- aim check every few frames
local TARGET_RANGE = 60           -- metres

local function isLocal( self )
	return self.player == sm.localPlayer.getPlayer()
end

-- Character id of the leveled robot under the local player's crosshair, or nil.
local function clAimedRobot()
	local ok, info = pcall( function()
		local hit, result = sm.localPlayer.getRaycast( TARGET_RANGE )
		if not hit or result.type ~= "character" then
			return nil
		end
		local character = result:getCharacter()
		return character and RpgTargetInfo.get( character.id ) and character.id or nil
	end )
	return ok and info or nil
end

local function isOwnRequest( self, sender )
	return sender ~= nil and sm.exists( sender ) and sender == self.player
end

-- =============================================================================
-- Server
-- =============================================================================

local function svLog( self, ... )
	print( TAG, self.player:getName(), ... )
end

local function svSnapshot( self )
	local state = self.sv.rpg
	if state.disabled then
		return { disabled = true, revision = state.revision }
	end
	local snapshot = RpgModifiers.describe( self.sv.saved.rpg )
	snapshot.revision = state.revision
	snapshot.cleaverCharge = RpgThrow.charge( self.sv.saved.rpg )
	snapshot.netCharge = RpgNet.charge( self.sv.saved.rpg )
	return snapshot
end

-- Thunder Cleaver glow: whether this player's coil is charged (an unlimited inventory is
-- always charged). Everyone's client needs it to light the axe in this player's hand, so
-- it goes to all clients, only when it changes.
local function svCleaverCharged( self )
	local ok, limited = pcall( sm.game.getLimitedInventory )
	return RpgThrow.charge( self.sv.saved.rpg ) > 0 or ( ok and limited == false )
end

local function svGlow( self )
	if self.sv.rpg.disabled then
		return
	end
	local charged = svCleaverCharged( self )
	if charged ~= self.sv.rpg.glow then
		self.sv.rpg.glow = charged
		self.network:sendToClients( "cl_rpgCleaverGlow", charged )
	end
end

local function svPush( self )
	self.network:sendToClient( self.player, "cl_rpgSnapshot", svSnapshot( self ) )
	svGlow( self )
end

local function svSave( self )
	self.storage:save( self.sv.saved )
	self.sv.rpg.dirty = false
	self.sv.rpg.lastSaveTick = sm.game.getCurrentTick()
end

-- Call after every accepted profile change.
local function svChanged( self, saveNow )
	local state = self.sv.rpg
	state.revision = state.revision + 1
	state.dirty = true
	if saveNow then
		svSave( self )
	end
	svPush( self )
end

local function svNotice( self, text )
	self.network:sendToClient( self.player, "cl_rpgNotice", text )
end

-- Adds XP from a trusted server-side source. Returns the XP actually added.
local function svAwardXp( self, amount, reason )
	local state = self.sv.rpg
	if not state or state.disabled then
		return 0
	end
	local result = RpgProgression.addXp( self.sv.saved.rpg, amount )
	if not result or result.added <= 0 then
		return 0
	end
	local leveledUp = result.newLevel > result.oldLevel
	svChanged( self, leveledUp )
	self.network:sendToClient( self.player, "cl_rpgXpGain", { amount = result.added } )
	if leveledUp then
		svLog( self, "level", result.oldLevel, "->", result.newLevel, "(" .. tostring( reason ) .. ")" )
		self.network:sendToClient( self.player, "cl_rpgLevelUp", {
			level = result.newLevel,
			points = RpgProfile.unspentPoints( self.sv.saved.rpg ),
		} )
	end
	return result.added
end

-- Current tier-A modifiers, recomputed when the profile changes.
local function svMods( self )
	local state = self.sv.rpg
	if not state or state.disabled then
		return nil
	end
	if state.modsRevision ~= state.revision then
		state.mods = RpgModifiers.compute( self.sv.saved.rpg )
		state.modsRevision = state.revision
	end
	return state.mods
end

-- Shares the modifiers with the robot/tool hooks (they run in other scripts).
local function svPublish( self, mods )
	local ok, data = pcall( function() return self.player.publicData end )
	if not ok then
		return
	end
	if type( data ) ~= "table" then
		data = {}
		self.player.publicData = data
	end
	local melee, ranged = mods and mods.meleeDamageMult or 1, mods and mods.rangedDamageMult or 1
	local cur = data.rpg
	if type( cur ) ~= "table" or cur.melee ~= melee or cur.ranged ~= ranged or cur.mods ~= mods then
		cur = { melee = melee, ranged = ranged, mods = mods }
		data.rpg = cur
	end
	cur.hurtTick = self.sv.rpg and self.sv.rpg.lastHurtTick or nil -- Berserk
end

-- Vanilla's max HP: 100, plus the food perk's bonus while it lasts.
local VANILLA_MAX_HP = 100
local function svVanillaMaxHp( self )
	local stats = self.sv.saved.stats
	local perks = stats and stats.perks
	local bonusPerk = SurvivalPlayer.Perks and SurvivalPlayer.Perks.BonusHealth
	if type( perks ) == "table" and bonusPerk ~= nil and perks[bonusPerk] then
		return VANILLA_MAX_HP + ( SurvivalPlayer.BuffBonusHealthIncrease or 0 )
	end
	return VANILLA_MAX_HP
end

-- Keeps stats.maxhp = vanilla max HP + Vitality. Raising it heals by the same amount
-- (as vanilla's health perk does) while conscious.
local function svApplyMaxHp( self, mods )
	local stats = self.sv.saved.stats
	if type( stats ) ~= "table" or type( stats.maxhp ) ~= "number" or type( stats.hp ) ~= "number" then
		return
	end
	local target = RpgModifiers.maxHp( svVanillaMaxHp( self ), mods )
	if stats.maxhp == target then
		return
	end
	local gain = target - stats.maxhp
	stats.maxhp = target
	if gain > 0 and self.sv.saved.isConscious then
		stats.hp = stats.hp + gain
	end
	stats.hp = math.min( stats.hp, stats.maxhp )
	self.network:setClientData( self.sv.saved )
end

-- Deep Breath: stats.maxbreath = 100 x oxygen multiplier.
local VANILLA_MAX_BREATH = 100
local function svApplyMaxBreath( self, mods )
	local stats = self.sv.saved.stats
	if type( stats ) ~= "table" or type( stats.maxbreath ) ~= "number" or type( stats.breath ) ~= "number" then
		return
	end
	local target = VANILLA_MAX_BREATH * ( mods and mods.oxygenMult or 1 )
	if stats.maxbreath == target then
		return
	end
	stats.maxbreath = target
	stats.breath = math.min( stats.breath, target )
	self.network:setClientData( self.sv.saved )
end

-- Regeneration I/II: hp per interval once delayTicks have passed without damage.
local function svRegen( self, mods )
	local regen = mods and mods.regen
	local stats = self.sv.saved.stats
	if not regen or not self.sv.saved.isConscious or type( stats ) ~= "table"
		or type( stats.hp ) ~= "number" or stats.hp >= ( stats.maxhp or 0 ) then
		return
	end
	local state = self.sv.rpg
	local now = sm.game.getCurrentTick()
	if now - ( state.lastHurtTick or -math.huge ) < regen.delayTicks
		or now - ( state.lastRegenTick or -math.huge ) < regen.intervalTicks then
		return
	end
	state.lastRegenTick = now
	stats.hp = math.min( stats.hp + regen.hp, stats.maxhp )
	self.network:setClientData( self.sv.saved )
end

local function svApplyStats( self )
	local mods = svMods( self )
	svPublish( self, mods )
	svApplyMaxHp( self, mods )
	svApplyMaxBreath( self, mods )
	svRegen( self, mods )
end

local function svInit( self )
	self.sv.rpg = { disabled = false, dirty = false, lastSaveTick = sm.game.getCurrentTick(), revision = 0 }
	local profile, issues = RpgProfile.sanitize( self.sv.saved.rpg )
	if not profile then
		-- Newer schema than this build understands: keep the data untouched, run vanilla only.
		self.sv.rpg.disabled = true
		svLog( self, "RPG DISABLED:", table.concat( issues, "; " ) )
		return
	end
	for _, issue in ipairs( issues ) do
		svLog( self, "profile repair:", issue )
	end
	self.sv.saved.rpg = profile
	svSave( self )
	svLog( self, "profile loaded: level", RpgProfile.level( profile ), "xp", profile.xp,
		"unspent", RpgProfile.unspentPoints( profile ) )
end

function RpgPlayer.server_onCreate( self )
	SurvivalPlayer.server_onCreate( self )
	svInit( self )
	svPush( self )
end

-- Level rewards (RpgConfig.LEVEL_REWARDS): craftbot blueprints for the Shock Net Launcher
-- (5), Thunder Cleaver (8) and Scrapfang Pike (10). Checked every second: every reached
-- blueprint is unlocked for the world (RpgCrafting), and the player hears about one
-- new blueprint a second, so two at once arrive one after the other.
local GRANT_INTERVAL_TICKS = 40
local function svGrantRewards( self )
	local state = self.sv.rpg
	if not state or state.disabled or sm.game.getCurrentTick() % GRANT_INTERVAL_TICKS ~= 0 then
		return
	end
	local profile = self.sv.saved.rpg
	for _, reached in ipairs( RpgProgression.reachedRewards( profile ) ) do
		RpgCrafting.unlockBlueprint( reached.uuid )
	end
	local reward = RpgProgression.dueReward( profile )
	if not reward then
		return
	end
	RpgProfile.markQuestRewarded( profile, reward.key )
	svChanged( self, true )
	svLog( self, "blueprint: " .. reward.name )
	svNotice( self, "Blueprint unlocked: " .. reward.name .. ". Craft it at a Craftbot." )
	self.network:sendToClient( self.player, "cl_rpgReward", { level = reward.level, name = reward.name } )
end

-- Thunder Cleaver strike that landed (sent by the tool's server script after it checked
-- the hit). Decides charged or not, loads a battery into an empty coil, adds the shock
-- damage, and shows everyone the matching shock.
function RpgPlayer.sv_e_rpgCleaverStrike( self, params, networkSender )
	if networkSender ~= nil or type( params ) ~= "table" or params.point == nil or params.dir == nil then
		return
	end
	local state = self.sv.rpg
	if not state or state.disabled then
		return
	end
	local cfg = RpgConfig.THROW_HAMMER
	local profile = self.sv.saved.rpg
	local charged = true
	local ok, limited = pcall( sm.game.getLimitedInventory )
	if not ( ok and limited == false ) then
		local loaded = false
		if RpgThrow.needsBattery( profile ) then
			local inventory = self.player:getInventory()
			local battery = sm.uuid.new( cfg.batteryUuid )
			if inventory and sm.container.canSpend( inventory, battery, 1 ) then
				sm.container.beginTransaction()
				sm.container.spend( inventory, battery, 1, true )
				loaded = sm.container.endTransaction()
			end
		end
		charged = RpgThrow.useCharge( profile, loaded )
		if loaded then
			svNotice( self, "Coil charged: battery loaded" )
		end
		svChanged( self, false )
	end
	if charged then
		sm.melee.meleeAttack( melee_sledgehammer, cfg.chargedBonusDamage, params.point - params.dir * 0.75, params.dir * 1.5, self.player )
	end
	self.network:sendToClients( "cl_rpgCleaverFx", { point = params.point, charged = charged } )
end

-- Shock Net Launcher --------------------------------------------------------------------------
-- The tool checks the request (owner, reload) and passes the shot here: this side owns the
-- battery shots and flies the net, so the hit and the stun are decided by the server.

local NET_MAX_SECONDS = 5 -- safety: a net older than this is dropped

-- Uses one shot, loading a battery if empty. Returns true if the shot fires.
local function svUseNetShot( self )
	local ok, limited = pcall( sm.game.getLimitedInventory )
	if ok and limited == false then
		return true
	end
	local profile = self.sv.saved.rpg
	local loaded = false
	if RpgNet.needsBattery( profile ) then
		local inventory = self.player:getInventory()
		local battery = sm.uuid.new( RpgConfig.THROW_HAMMER.batteryUuid )
		if inventory and sm.container.canSpend( inventory, battery, 1 ) then
			sm.container.beginTransaction()
			sm.container.spend( inventory, battery, 1, true )
			loaded = sm.container.endTransaction()
		end
	end
	local fired = RpgNet.useShot( profile, loaded )
	if loaded then
		svNotice( self, "Net launcher: battery loaded" )
	end
	if fired then
		svChanged( self, false )
	end
	return fired
end

-- From RpgNetLauncher.sv_rpgNetFire (already checked to be this player's own launcher).
function RpgPlayer.sv_e_rpgNetFire( self, params, networkSender )
	if networkSender ~= nil or type( params ) ~= "table" then
		return
	end
	local state = self.sv.rpg
	local character = self.player.character
	if not state or state.disabled or not character or not sm.exists( character ) then
		return
	end
	local dir = RpgNet.cleanShot( params.start, params.dir, character.worldPosition )
	if not dir then
		return
	end
	if not svUseNetShot( self ) then
		svNotice( self, "Net launcher: no batteries" )
		self.network:sendToClient( self.player, "cl_rpgNetEmpty" )
		return
	end
	state.netId = ( state.netId or 0 ) + 1
	state.nets = state.nets or {}
	state.nets[state.netId] = { sim = RpgNet.newFlight( params.start, dir ), dir = dir }
	self.network:sendToClients( "cl_rpgNetFlight", { id = state.netId, start = params.start, dir = dir } )
end

local function svIsBoss( character )
	local ok, boss = pcall( function()
		return unit_farmbot ~= nil and character:getCharacterType() == unit_farmbot
	end )
	return ok and boss == true
end

-- A flying net hit something: a robot is shocked, knocked down and trapped.
local function svNetHit( self, id, net, result )
	local cfg = RpgConfig.NET_LAUNCHER
	local point = result.pointWorld
	local target = nil
	pcall( function()
		if result.type == "character" then
			target = result:getCharacter()
		end
	end )
	local unit = nil
	if target and sm.exists( target ) and not target:isPlayer() then
		pcall( function() unit = target:getUnit() end )
	end
	self.network:sendToClients( "cl_rpgNetEnd", { id = id, point = point } )
	if not unit then
		return
	end
	local dir = net.dir
	sm.melee.meleeAttack( melee_sledgehammer, cfg.damage, point - dir * 0.5, dir * 1.0, self.player )
	local velocity = dir * cfg.knockSpeed + sm.vec3.new( 0, 0, cfg.knockLift )
	sm.event.sendToUnit( unit, "sv_e_rpgNetStun", { velocity = velocity } )
	local seconds = svIsBoss( target ) and cfg.bossStunSeconds or cfg.stunSeconds
	self.network:sendToClients( "cl_rpgNetTrap", { character = target, seconds = seconds } )
end

-- Every tick: fly this player's nets.
local function svStepNets( self, dt )
	local state = self.sv.rpg
	local nets = state and state.nets
	if not nets or next( nets ) == nil then
		return
	end
	local cfg = RpgConfig.NET_LAUNCHER
	local character = self.player.character
	local ignore = ( character and sm.exists( character ) ) and character or nil
	local down = sm.vec3.new( 0, 0, -1 )
	for id, net in pairs( nets ) do
		local from, to, done = RpgNet.step( net.sim, dt, down )
		local ok, hit, result = pcall( sm.physics.spherecast, from, to, cfg.hitRadius, ignore )
		if ok and hit and result then
			nets[id] = nil
			svNetHit( self, id, net, result )
		elseif done or net.sim.age > NET_MAX_SECONDS then
			nets[id] = nil
			self.network:sendToClients( "cl_rpgNetEnd", { id = id } )
		end
	end
end

function RpgPlayer.cl_rpgNetFlight( self, params )
	if type( params ) == "table" and params.id and params.start and params.dir then
		RpgNetFx.startFlight( self, params.id, params.start, params.dir )
	end
end

function RpgPlayer.cl_rpgNetEnd( self, params )
	if type( params ) == "table" and params.id then
		RpgNetFx.endFlight( self, params.id, params.point )
	end
end

function RpgPlayer.cl_rpgNetTrap( self, params )
	if type( params ) == "table" and params.character and type( params.seconds ) == "number" then
		RpgNetFx.startTrap( self, params.character, params.seconds )
	end
end

-- Owner: the shot was refused (empty, no batteries).
function RpgPlayer.cl_rpgNetEmpty( self )
	sm.audio.play( "PotatoRifle - NoAmmo" )
end

-- Every client: the shock where a Thunder Cleaver strike landed.
function RpgPlayer.cl_rpgCleaverFx( self, params )
	if type( params ) ~= "table" or params.point == nil then
		return
	end
	local name = params.charged and "RPG - Hammer Lightning Charged" or "RPG - Hammer Lightning"
	RpgFx.play( name, params.point, RpgConfig.THROW_HAMMER.hitEffectSeconds )
end

-- TEST ONLY: host gives themselves another Thunder Cleaver (RpgGame /rpghammer).
function RpgPlayer.sv_e_rpgDevHammer( self, _, networkSender )
	if networkSender ~= nil then
		return
	end
	local inventory = self.player:getInventory()
	sm.container.beginTransaction()
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.THROW_HAMMER.uuid ), 1, true )
	sm.container.endTransaction()
end

-- TEST ONLY: host gives themselves a Shock Net Launcher (RpgGame /rpgnet).
function RpgPlayer.sv_e_rpgDevNet( self, _, networkSender )
	if networkSender ~= nil then
		return
	end
	local inventory = self.player:getInventory()
	sm.container.beginTransaction()
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.NET_LAUNCHER.uuid ), 1, true )
	sm.container.endTransaction()
end

-- TEST ONLY: host gives themselves a Bearing SMG and 64 rounds (RpgGame /rpgsmg).
function RpgPlayer.sv_e_rpgDevSmg( self, _, networkSender )
	if networkSender ~= nil then
		return
	end
	local inventory = self.player:getInventory()
	sm.container.beginTransaction()
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.BEARING_SMG.uuid ), 1, true )
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.BEARING_SMG.roundsUuid ), 64, true )
	sm.container.endTransaction()
end

-- TEST ONLY: host gives themselves a Big Fuel Tank (RpgGame /rpgtank).
function RpgPlayer.sv_e_rpgDevTank( self, _, networkSender )
	if networkSender ~= nil then
		return
	end
	local inventory = self.player:getInventory()
	sm.container.beginTransaction()
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.FUEL_TANK.uuid ), 1, true )
	sm.container.endTransaction()
end

-- TEST ONLY: host gives themselves a Recycler (RpgGame /rpgrecycler).
function RpgPlayer.sv_e_rpgDevRecycler( self, _, networkSender )
	if networkSender ~= nil then
		return
	end
	local inventory = self.player:getInventory()
	sm.container.beginTransaction()
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.RECYCLER.uuid ), 1, true )
	sm.container.endTransaction()
end

-- TEST ONLY: host gives themselves a Scrapfang Pike (RpgGame /rpgpike).
function RpgPlayer.sv_e_rpgDevPike( self, _, networkSender )
	if networkSender ~= nil then
		return
	end
	local inventory = self.player:getInventory()
	sm.container.beginTransaction()
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.PIKE.uuid ), 1, true )
	sm.container.endTransaction()
end

-- TEST ONLY: host gives themselves batteries (RpgGame /rpgbattery).
function RpgPlayer.sv_e_rpgDevBattery( self, amount, networkSender )
	if networkSender ~= nil or type( amount ) ~= "number" or amount < 1 or amount > 100 then
		return
	end
	local inventory = self.player:getInventory()
	sm.container.beginTransaction()
	sm.container.collect( inventory, sm.uuid.new( RpgConfig.THROW_HAMMER.batteryUuid ), amount, true )
	sm.container.endTransaction()
end

function RpgPlayer.server_onFixedUpdate( self, dt )
	SurvivalPlayer.server_onFixedUpdate( self, dt )
	svApplyStats( self )
	svGrantRewards( self )
	svStepNets( self, dt )
	local state = self.sv.rpg
	if state and state.dirty and sm.game.getCurrentTick() - state.lastSaveTick >= SAVE_INTERVAL_TICKS then
		svSave( self )
	end
end

-- Hits that reach sv_takeDamage through these engine callbacks are physical, whatever
-- source string vanilla gives them (robot shots and falls are labelled "shock").
-- hit: { fromUnit = robot did it (Dodge), collision = fall/impact (Iron Legs),
--        noTumble = don't knock the player over (Unshakable) }
local function svPhysical( self, hit, fn, ... )
	hit.physical = true
	self.sv.rpgHit = hit
	local ok, err = pcall( fn, self, ... )
	self.sv.rpgHit = nil
	if not ok then
		error( err, 0 )
	end
end

-- A leveled robot's damage multiplier (RpgEnemyHooks puts it in unit.publicData).
local function unitDamageMult( unit )
	local ok, mult = pcall( function() return unit.publicData.rpg.damageMult end )
	return ( ok and type( mult ) == "number" and mult > 0 and mult < 100 ) and mult or 1
end

local function robotOfCharacter( character )
	local ok, unit = pcall( function() return character:getUnit() end )
	return ok and unit or nil
end

local function svUnshakable( self )
	local mods = svMods( self )
	return mods ~= nil and mods.unshakable == true
end

function RpgPlayer.server_onProjectile( self, hitPos, hitTime, hitVelocity, unused, attacker, damage, userData, hitNormal, projectileUuid )
	local fromUnit = RpgModifiers.isUnit( attacker )
	svPhysical( self, { fromUnit = fromUnit, noTumble = fromUnit and svUnshakable( self ), unitMult = fromUnit and unitDamageMult( attacker ) or 1 },
		SurvivalPlayer.server_onProjectile, hitPos, hitTime, hitVelocity, unused, attacker, damage, userData, hitNormal, projectileUuid )
end

function RpgPlayer.server_onMelee( self, hitPos, attacker, damage, power, hitDirection )
	local fromUnit = RpgModifiers.isUnit( attacker )
	if fromUnit and svUnshakable( self ) then
		power = 0 -- no knockback push
	end
	svPhysical( self, { fromUnit = fromUnit, unitMult = fromUnit and unitDamageMult( attacker ) or 1 }, SurvivalPlayer.server_onMelee, hitPos, attacker, damage, power, hitDirection )
end

function RpgPlayer.server_onExplosion( self, center, destructionLevel, destructionRadius, damage, src, srcTypeUid )
	svPhysical( self, {}, SurvivalPlayer.server_onExplosion, center, destructionLevel, destructionRadius, damage, src, srcTypeUid )
end

function RpgPlayer.server_onCollision( self, other, collisionPosition, selfPointVelocity, otherPointVelocity, collisionNormal )
	local rammedByRobot = RpgModifiers.isRobotCharacter( other )
	svPhysical( self, { collision = true, fromUnit = rammedByRobot, noTumble = rammedByRobot and svUnshakable( self ),
		unitMult = rammedByRobot and unitDamageMult( robotOfCharacter( other ) ) or 1 },
		SurvivalPlayer.server_onCollision, other, collisionPosition, selfPointVelocity, otherPointVelocity, collisionNormal )
end

-- Unshakable: robots can't knock the player over.
function RpgPlayer.sv_startTumble( self, tumbleTickTime )
	if self.sv.rpgHit and self.sv.rpgHit.noTumble then
		return false
	end
	return SurvivalPlayer.sv_startTumble( self, tumbleTickTime )
end

-- Hearty Eater: food heals more. Vanilla only calls this when eating.
function RpgPlayer.sv_restoreHealth( self, health )
	local mods = svMods( self )
	if mods and type( health ) == "number" and health > 0 then
		health = health * mods.foodHealMult
	end
	SurvivalPlayer.sv_restoreHealth( self, health )
end

local function difficultyTakenMult()
	local ok, settings = pcall( function() return GetDifficultySettings() end )
	return ok and type( settings ) == "table" and settings.playerTakeDamageMultiplier or 1
end

-- Resistance reduces damage taken; then the knockout penalty: detect the
-- conscious -> unconscious transition caused by damage.
function RpgPlayer.sv_takeDamage( self, damage, source, typeUuid )
	local mods = svMods( self )
	local hit = self.sv.rpgHit or {}
	-- leveled / elite robots hit harder (applies even if RPG is disabled for this player)
	if type( damage ) == "number" and damage > 0 and type( hit.unitMult ) == "number" then
		damage = damage * hit.unitMult
	end
	if mods and type( damage ) == "number" and damage > 0 then
		local outcome
		local stats0 = self.sv.saved.stats
		local hpFraction = type( stats0 ) == "table" and type( stats0.hp ) == "number" and ( stats0.maxhp or 0 ) > 0
			and stats0.hp / stats0.maxhp or nil
		damage, outcome = RpgModifiers.incomingDamage( mods, damage, {
			source = RpgModifiers.damageSource( source, hit.physical ),
			fromUnit = hit.fromUnit, roll = math.random(), hpFraction = hpFraction,
		} )
		if hit.collision then
			damage = damage * mods.fallDamageMult
		end
		if outcome == "dodged" then
			svNotice( self, "Dodged!" )
		end
		local state = self.sv.rpg
		local stats = self.sv.saved.stats
		local now = sm.game.getCurrentTick()
		if damage > 0 then
			state.lastHurtTick = now
		end
		if mods.secondWindCooldownTicks and self.sv.saved.isConscious and not g_godMode and type( stats ) == "table"
			and now >= ( state.secondWindReadyTick or 0 ) then
			local saved = RpgModifiers.secondWind( damage, stats.hp, difficultyTakenMult() )
			if saved then
				damage = saved
				state.secondWindReadyTick = now + mods.secondWindCooldownTicks
				svNotice( self, "Second Wind! You cling on at 1 HP." )
			end
		end
	end
	local wasConscious = self.sv.saved.isConscious
	SurvivalPlayer.sv_takeDamage( self, damage, source, typeUuid )
	local state = self.sv.rpg
	if wasConscious and not self.sv.saved.isConscious and state and not state.disabled then
		local lost = RpgProgression.applyKnockout( self.sv.saved.rpg )
		if lost > 0 then
			svChanged( self, true )
			svNotice( self, "Knocked out: -" .. lost .. " XP" )
		end
	end
end

-- Network handlers (client -> server) -------------------------------------------

-- Any client (also one that joined later) asks for this player's cleaver glow. Read only.
function RpgPlayer.sv_rpgGlowSync( self, _, sender )
	if sender == nil or not self.sv or not self.sv.rpg or self.sv.rpg.disabled then
		return
	end
	self.network:sendToClient( sender, "cl_rpgCleaverGlow", svCleaverCharged( self ) )
end

function RpgPlayer.sv_rpgHello( self, _, sender )
	if not isOwnRequest( self, sender ) or not self.sv.rpg then
		return
	end
	svPush( self )
end

-- Respec price: component kits from the player's inventory; free when the game uses an
-- unlimited inventory (creative-style). Returns true if paid.
local function svPayRespec( self )
	local qty = RpgConfig.RESPEC_COST.quantity
	local ok, limited = pcall( sm.game.getLimitedInventory )
	if ok and limited == false then
		return true
	end
	local paid = false
	pcall( function()
		local inventory = self.player:getInventory()
		if sm.container.canSpend( inventory, obj_consumable_component, qty ) then
			sm.container.beginTransaction()
			sm.container.spend( inventory, obj_consumable_component, qty, true )
			paid = sm.container.endTransaction()
		end
	end )
	return paid == true
end

-- Respec: refunds every spent point, for RESPEC_COST component kits.
function RpgPlayer.sv_rpgRespec( self, _, sender )
	if not isOwnRequest( self, sender ) or not self.sv.rpg then
		return
	end
	if self.sv.rpg.disabled then
		svPush( self )
		return
	end
	if RpgProfile.spentPoints( self.sv.saved.rpg ) + RpgProfile.spentSkillPoints( self.sv.saved.rpg ) <= 0 then
		svPush( self )
		return
	end
	if not svPayRespec( self ) then
		svNotice( self, "Reset needs " .. RpgConfig.RESPEC_COST.quantity .. " Component Kits" )
		svPush( self )
		return
	end
	local refunded, skills = RpgProfile.respec( self.sv.saved.rpg )
	if refunded + skills > 0 then
		svLog( self, "respec: refunded", refunded, "stat and", skills, "skill points" )
		svChanged( self, true )
		svNotice( self, "Reset: " .. refunded .. " stat and " .. skills .. " skill points refunded" )
	else
		svPush( self )
	end
end

function RpgPlayer.sv_rpgAllocate( self, params, sender )
	if not isOwnRequest( self, sender ) or not self.sv.rpg then
		return
	end
	if self.sv.rpg.disabled then
		svPush( self )
		return
	end
	local stat = type( params ) == "table" and params.stat or nil
	local amount = type( params ) == "table" and params.amount or nil
	if type( stat ) ~= "string" or type( amount ) ~= "number" or amount > MAX_ALLOCATE_PER_REQUEST then
		svPush( self )
		return
	end
	local ok, reason = RpgProfile.allocate( self.sv.saved.rpg, stat, amount )
	if ok then
		svChanged( self, true )
	else
		svNotice( self, "Can't add points: " .. tostring( reason ) )
		svPush( self )
	end
end

-- Learn one rank of a skill. params = { skill = id }; the server re-checks everything.
function RpgPlayer.sv_rpgLearn( self, params, sender )
	if not isOwnRequest( self, sender ) or not self.sv.rpg then
		return
	end
	if self.sv.rpg.disabled then
		svPush( self )
		return
	end
	local id = type( params ) == "table" and params.skill or nil
	if type( id ) ~= "string" then
		svPush( self )
		return
	end
	local ok, reason = RpgProfile.learnSkill( self.sv.saved.rpg, id )
	if ok then
		svChanged( self, true )
	else
		svNotice( self, "Can't learn: " .. RpgText.skillBlockerLine( id, reason ) )
		svPush( self )
	end
end

-- Engine-event entry points (sm.event only) ---------------------------------------

-- params = { amount = number, reason = string }. Sent by trusted server scripts.
-- Bloodthirst heal, sent by the robot hit hooks (server events only).
function RpgPlayer.sv_e_rpgHeal( self, params, networkSender )
	if networkSender ~= nil or type( params ) ~= "table" or type( params.hp ) ~= "number" then
		return
	end
	local stats = self.sv.saved.stats
	local amount = math.max( 0, math.min( params.hp, 50 ) )
	if not self.sv.saved.isConscious or type( stats ) ~= "table" or type( stats.hp ) ~= "number" or amount <= 0 then
		return
	end
	stats.hp = math.min( stats.hp + amount, stats.maxhp or stats.hp )
	self.network:setClientData( self.sv.saved )
end

function RpgPlayer.sv_e_rpgAddXp( self, params, networkSender )
	if networkSender ~= nil then
		return -- called over the network by a client: refuse
	end
	if type( params ) ~= "table" then
		return
	end
	svAwardXp( self, params.amount, params.reason )
end

-- =============================================================================
-- Client
-- =============================================================================

local function clKeyName()
	local ok, binding = pcall( sm.gui.getKeyBinding, "Reload", false )
	if ok and type( binding ) == "string" and binding ~= "" then
		local plain = binding:gsub( "<[^>]*>", "" )
		if plain ~= "" then
			return plain
		end
	end
	return "R"
end

local function clCloseGui( gui )
	if gui then
		pcall( function() gui:close() end )
	end
end

-- Vanilla renders its status panel (health bar + food-buff icons) every frame with
-- self.cl.statusPanelGui:render( tree ) and calls nothing else on it. Put a small proxy
-- in front so the buff row is moved above the XP bar before each render.
local function clWrapStatusPanel( self )
	local gui = self.cl.statusPanelGui
	if gui == nil or ( type( gui ) == "table" and gui.rpgProxy ) then
		return
	end
	self.cl.statusPanelGui = {
		rpgProxy = true,
		gui = gui,
		render = function( proxy, tree )
			RpgUi.raiseBuffRow( tree )
			local stats = self.cl.stats
			if type( stats ) == "table" then
				RpgUi.setHealthText( tree, stats.hp, stats.maxhp )
			end
			proxy.gui:render( tree )
		end,
	}
end

local function clRenderMenu( self )
	local st = self.cl.rpg
	if st.menuGui and st.snapshot then
		st.view = RpgUi.normalizeView( st.view )
		st.menuGui:render( RpgUi.buildMenu( st.snapshot, st.pending, st.view ) )
	end
end

local function clOpenMenu( self )
	local st = self.cl.rpg
	if st.menuGui or not st.snapshot then
		if not st.snapshot then
			sm.gui.displayAlertText( "RPG data not loaded yet", 2 )
			self.network:sendToServer( "sv_rpgHello" )
		end
		return
	end
	st.menuGui = sm.jsonGui.createGui( { isInteractive = true, needsCursor = true, name = "RpgMenu" } )
	clRenderMenu( self )
end

local function clCloseMenu( self )
	local st = self.cl.rpg
	clCloseGui( st.menuGui )
	st.menuGui = nil
	st.pending = false
end

-- True if our menu window is really still open. The engine can close it without
-- telling us in some paths, so ask the window when it supports isActive().
local function clMenuIsOpen( self )
	local gui = self.cl.rpg.menuGui
	if not gui then
		return false
	end
	local ok, active = pcall( function() return gui:isActive() end )
	if ok and active == false then
		self.cl.rpg.menuGui = nil
		self.cl.rpg.pending = false
		return false
	end
	return true
end

-- While the window is open it has keyboard focus, so R never reaches the player
-- script: R only opens. Esc / the Close button close it.
local function clToggleMenu( self )
	if clMenuIsOpen( self ) then
		clCloseMenu( self )
	else
		clOpenMenu( self )
	end
end

local function clRequestAllocate( self, stat, amount )
	local st = self.cl.rpg
	if not st.snapshot or st.snapshot.disabled then
		return
	end
	-- press flash: the button shows its gold state for a moment
	st.view = RpgUi.normalizeView( st.view )
	st.view.pressed = "Add" .. amount .. "_" .. stat
	st.pressUntil = sm.game.getCurrentTick() + RpgUi.PRESS_TICKS
	if st.pending then
		clRenderMenu( self )
		return
	end
	st.pending = true
	st.pendingSince = sm.game.getCurrentTick()
	clRenderMenu( self )
	self.network:sendToServer( "sv_rpgAllocate", { stat = stat, amount = amount } )
end

-- Thunder Cleaver coil bar: shown while the tool says it is held (RpgUi.coilSeenTick).
local function clRenderCoil( self, st, w, h )
	if not st.coilGui then
		return
	end
	local info = nil
	local seen = RpgUi.coilSeenTick
	if seen and sm.game.getCurrentTick() - seen <= 2 then
		local ok, limited = pcall( sm.game.getLimitedInventory )
		local batteries = 0
		pcall( function()
			batteries = sm.container.totalQuantity( self.player:getInventory(), sm.uuid.new( RpgConfig.THROW_HAMMER.batteryUuid ) )
		end )
		if RpgUi.coilKind == "smg" then
			-- Bearing SMG: rounds in the magazine, reload bar, Bearing Rounds carried
			local smg = RpgUi.smgInfo or {}
			local rounds = 0
			pcall( function()
				rounds = sm.container.totalQuantity( self.player:getInventory(), sm.uuid.new( RpgConfig.BEARING_SMG.roundsUuid ) )
			end )
			local ammoOk, ammoOn = pcall( sm.game.getEnableAmmoConsumption )
			info = { charge = smg.mag or 0, max = smg.max or RpgConfig.BEARING_SMG.magazine, batteries = rounds,
				unlimited = not ( ammoOk and ammoOn ), reload = smg.reload, reserveWord = "round", low = 4,
				icon = "rpg_smg_round.png", loadHint = "press R", chunks = true }
		elseif RpgUi.coilKind == "net" then
			info = { charge = st.snapshot.netCharge or 0, max = RpgConfig.NET_LAUNCHER.shotsPerBattery,
				batteries = batteries, unlimited = ok and limited == false, loadHint = "fire to load" }
			-- the launcher clicks empty instead of asking the server
			RpgUi.netCanFire = info.unlimited or info.charge > 0 or batteries > 0
		else
			info = { charge = st.snapshot.cleaverCharge or 0, max = RpgConfig.THROW_HAMMER.chargePerBattery,
				batteries = batteries, unlimited = ok and limited == false }
		end
	end
	local key = info and ( w .. "x" .. h .. ":" .. tostring( RpgUi.coilKind ) .. ":" .. info.charge .. ":" .. info.batteries .. ":" .. tostring( info.unlimited )
		.. ":" .. ( info.reload and math.floor( info.reload * 20 ) or -1 ) ) or "hidden"
	if key ~= st.coilKey then
		st.coilKey = key
		st.coilGui:render( RpgUi.buildCoil( info, w, h ) )
	end
end

function RpgPlayer.client_onCreate( self )
	SurvivalPlayer.client_onCreate( self )
	self.network:sendToServer( "sv_rpgGlowSync" )
	if not isLocal( self ) then
		return
	end
	self.cl.rpg = {
		snapshot = nil,
		hudGui = sm.jsonGui.createGui( { isHud = true, isInteractive = false, needsCursor = false } ),
		hudTree = nil,
		hudKey = nil,
		btnGui = sm.jsonGui.createGui( { isHud = true, isInteractive = false, needsCursor = false } ),
		btnTree = nil,
		btnKey = nil,
		btnOffset = { x = 0, y = 0 },
		targetGui = sm.jsonGui.createGui( { isHud = true, isInteractive = false, needsCursor = false } ),
		targetKey = nil,
		coilGui = sm.jsonGui.createGui( { isHud = true, isInteractive = false, needsCursor = false } ),
		coilKey = nil,
		targetInfo = nil,
		targetFrame = 0,
		targetHold = {},
		menuGui = nil,
		pending = false,
		keyName = clKeyName(),
	}
	clWrapStatusPanel( self )
	self.network:sendToServer( "sv_rpgHello" )
end

function RpgPlayer.client_onDestroy( self )
	SurvivalPlayer.client_onDestroy( self )
	RpgNetFx.clear( self )
	if self.cl and self.cl.rpg then
		clCloseGui( self.cl.rpg.menuGui )
		clCloseGui( self.cl.rpg.hudGui )
		clCloseGui( self.cl.rpg.btnGui )
		clCloseGui( self.cl.rpg.targetGui )
		clCloseGui( self.cl.rpg.coilGui )
		self.cl.rpg = nil
	end
end

function RpgPlayer.client_onUpdate( self, dt )
	SurvivalPlayer.client_onUpdate( self, dt )
	RpgFx.update()
	RpgNetFx.update( self, dt )
	RpgToolProxy.ensure()
	if isLocal( self ) then
		RpgAgility.ensure()
		RpgWorkshopHooks.ensureClient()
		RpgCrafting.ensure() -- craftbot recipes on this client (joining players too)
		RpgPlayer.rpgShowRewardBanners( self )
		-- Adrenaline: notice HP going down (vanilla syncs stats to the owner)
		local hp = type( self.cl.stats ) == "table" and self.cl.stats.hp or nil
		if type( hp ) == "number" then
			if self.cl.rpgLastHp and hp < self.cl.rpgLastHp then
				RpgAgility.onHurt( sm.game.getCurrentTick() )
			end
			self.cl.rpgLastHp = hp
		end
	end
	local st = self.cl and self.cl.rpg
	if not st or not st.snapshot or not st.hudGui then
		return
	end
	if st.pending and sm.game.getCurrentTick() - ( st.pendingSince or 0 ) > PENDING_TIMEOUT_TICKS then
		st.pending = false
		clRenderMenu( self )
	end
	if st.view and st.view.hover and sm.game.getCurrentTick() - ( st.hoverTick or 0 ) > RpgUi.HOVER_TICKS then
		-- the mouse left: the tooltip callbacks stopped (logged to check in-game reports)
		print( "[RPG] hover end", st.view.hover, "calls", st.hoverCalls or 0 )
		st.view.hover = nil
		st.hoverCalls = 0
		clRenderMenu( self )
	end
	if st.pressUntil and sm.game.getCurrentTick() >= st.pressUntil then
		st.pressUntil = nil
		if st.view then st.view.pressed = nil end
		clRenderMenu( self )
	end
	local w, h = sm.jsonGui.getViewSize()
	-- level-up effect: one frame "play", then "off" until it has finished, then removed
	local fx = nil
	if st.fx then
		if sm.game.getCurrentTick() > st.fx.untilTick then
			st.fx = nil
		else
			fx = { index = st.fx.index, play = st.fx.play }
			st.fx.play = false
		end
	end
	-- "+N XP" popup: rebuilt every frame while it animates
	local popup = nil
	if st.xpPopup then
		local age = sm.game.getCurrentTick() - st.xpPopup.startTick
		if age > XP_POPUP_TICKS then
			st.xpPopup = nil
		else
			popup = { amount = st.xpPopup.amount, t = age / XP_POPUP_TICKS }
		end
	end
	local hudKey = w .. "x" .. h .. ":" .. tostring( st.snapshot.revision )
		.. ":" .. ( fx and ( fx.index .. tostring( fx.play ) ) or "-" )
		.. ":" .. ( popup and ( popup.amount .. "@" .. popup.t ) or "-" )
	if hudKey ~= st.hudKey then
		st.hudTree = RpgUi.buildHud( st.snapshot, w, h, fx, popup )
		st.hudKey = hudKey
	end
	st.hudGui:render( st.hudTree )
	clRenderCoil( self, st, w, h )

	local menuOpen = st.menuGui ~= nil
	local shine = RpgUi.alertShineFrame( sm.game.getCurrentTick() )
	local btnKey = hudKey .. ":" .. tostring( menuOpen ) .. ":" .. st.btnOffset.x .. "," .. st.btnOffset.y .. ":" .. shine
	if btnKey ~= st.btnKey then
		st.btnTree = RpgUi.buildStatsButton( st.snapshot, w, h, st.keyName, menuOpen, st.btnOffset, shine )
		st.btnKey = btnKey
	end
	st.btnGui:render( st.btnTree )

	-- label for the robot under the crosshair (raycast a few times a second)
	if st.targetGui then
		st.targetFrame = st.targetFrame + 1
		if st.targetFrame >= TARGET_RAYCAST_FRAMES then
			st.targetFrame = 0
			st.targetInfo = RpgTargetInfo.linger( st.targetHold, clAimedRobot(), sm.game.getCurrentTick() )
		end
		local info = st.targetInfo
		local hpFrac = info and RpgTargetInfo.hpFraction( info )
		local targetKey = w .. "x" .. h .. ":" .. ( info and RpgEnemies.label( info ) .. ":" .. tostring( info.rank )
			.. ":" .. ( hpFrac and math.floor( hpFrac * RpgUi.TARGET_BAR_WIDTH ) or "-" ) or "-" )
		if targetKey ~= st.targetKey then
			st.targetKey = targetKey
			st.targetGui:render( RpgUi.buildTarget( info, w, h ) )
		end
	end

end

-- R (Reload): open the stats screen (see clToggleMenu for why R can't close it).
function RpgPlayer.client_onReload( self )
	if isLocal( self ) and self.cl.rpg then
		clToggleMenu( self )
	end
end

-- Esc: close the stats screen if it's open.
function RpgPlayer.client_onCancel( self )
	SurvivalPlayer.client_onCancel( self )
	if isLocal( self ) and self.cl.rpg and self.cl.rpg.menuGui then
		clCloseMenu( self )
	end
end

-- /rpg chat command (sent by RpgGame via sm.event on the client).
function RpgPlayer.cl_e_rpgToggleMenu( self )
	if isLocal( self ) and self.cl.rpg then
		clToggleMenu( self )
	end
end

-- TEST ONLY: /rpgbtn x y nudges the stats button; prints the values to bake in.
function RpgPlayer.cl_e_rpgNudgeButton( self, params )
	local st = isLocal( self ) and self.cl.rpg
	if not st or type( params ) ~= "table" then
		return
	end
	st.btnOffset.x = st.btnOffset.x + ( tonumber( params.x ) or 0 )
	st.btnOffset.y = st.btnOffset.y + ( tonumber( params.y ) or 0 )
	sm.gui.chatMessage( string.format( "#ffcc00[RPG]#ffffff button moved x=%d y=%d -> RIGHT=%d BOTTOM=%d",
		st.btnOffset.x, st.btnOffset.y, RpgUi.BUTTON_RIGHT - st.btnOffset.x, RpgUi.BUTTON_BOTTOM - st.btnOffset.y ) )
end

-- Server -> client ---------------------------------------------------------------------

-- Every client: is this player's Thunder Cleaver charged (RpgThrowHammer lights it)?
function RpgPlayer.cl_rpgCleaverGlow( self, charged )
	RpgUi.cleaverGlow = RpgUi.cleaverGlow or {}
	RpgUi.cleaverGlow[self.player.id] = charged == true
end

function RpgPlayer.cl_rpgSnapshot( self, snapshot )
	local st = self.cl and self.cl.rpg
	if not st or type( snapshot ) ~= "table" then
		return
	end
	if st.snapshot and snapshot.revision < st.snapshot.revision then
		return -- stale
	end
	st.snapshot = snapshot
	st.pending = false
	if isLocal( self ) then
		RpgAgility.set( type( snapshot.stats ) == "table" and snapshot.stats.agility or 0, snapshot.skills )
		RpgWorkshopHooks.clientSkills = type( snapshot.skills ) == "table" and snapshot.skills or {}
	end
	clRenderMenu( self )
end

local function clPlayLevelFx( self, index )
	local st = self.cl and self.cl.rpg
	if st and RpgUi.LEVEL_FX[index] then
		st.fx = { index = index, play = true, untilTick = sm.game.getCurrentTick() + LEVEL_FX_TICKS }
	end
end

-- TEST ONLY: /rpgfx <n> previews level-up effect n.
function RpgPlayer.cl_e_rpgPreviewFx( self, index )
	if not isLocal( self ) then
		return
	end
	local def = RpgUi.LEVEL_FX[index]
	if not def then
		sm.gui.chatMessage( "#ffcc00[RPG]#ffffff /rpgfx 1-" .. #RpgUi.LEVEL_FX )
		return
	end
	clPlayLevelFx( self, index )
	sm.gui.chatMessage( "#ffcc00[RPG]#ffffff Effect " .. index .. ": " .. def.name )
end

local ALERT_SECONDS = 5
-- When the centre alert is free again (alerts replace each other, so the reward banner
-- waits for the level-up alert).
local function clAlertFreeTick( self )
	return self.cl.rpgAlertFreeTick or 0
end

function RpgPlayer.cl_rpgLevelUp( self, data )
	if not isLocal( self ) then
		return
	end
	clPlayLevelFx( self, RpgUi.LEVEL_UP_FX )
	sm.gui.displayAlertText( string.format( "Level up! Level %d - %d points to spend (%s)",
		data.level, data.points, self.cl.rpg and self.cl.rpg.keyName or "R" ), ALERT_SECONDS )
	self.cl.rpgAlertFreeTick = sm.game.getCurrentTick() + ALERT_SECONDS * 40
end

-- "Level 5 reached - Blueprint unlocked (Shock Net Launcher)" in yellow, after any
-- level-up alert.
RpgPlayer.REWARD_COLOUR = "#ffd200"
function RpgPlayer.rewardBannerText( level, name )
	return string.format( "%sLevel %d reached - Blueprint unlocked (%s)", RpgPlayer.REWARD_COLOUR, level, name )
end

function RpgPlayer.cl_rpgReward( self, data )
	if not isLocal( self ) or type( data ) ~= "table" or type( data.level ) ~= "number" or type( data.name ) ~= "string" then
		return
	end
	self.cl.rpgRewardQueue = self.cl.rpgRewardQueue or {}
	table.insert( self.cl.rpgRewardQueue, RpgPlayer.rewardBannerText( data.level, data.name ) )
end

function RpgPlayer.rpgShowRewardBanners( self )
	local queue = self.cl.rpgRewardQueue
	if not queue or #queue == 0 then
		return
	end
	local now = sm.game.getCurrentTick()
	if now < clAlertFreeTick( self ) then
		return
	end
	sm.gui.displayAlertText( table.remove( queue, 1 ), ALERT_SECONDS )
	self.cl.rpgAlertFreeTick = now + ALERT_SECONDS * 40
end

function RpgPlayer.cl_rpgXpGain( self, data )
	local st = isLocal( self ) and self.cl and self.cl.rpg
	if not st or type( data ) ~= "table" or type( data.amount ) ~= "number" or data.amount <= 0 then
		return
	end
	local now = sm.game.getCurrentTick()
	if st.xpPopup and now - st.xpPopup.startTick <= XP_POPUP_MERGE_TICKS then
		st.xpPopup.amount = st.xpPopup.amount + data.amount
		st.xpPopup.startTick = now
	else
		st.xpPopup = { amount = data.amount, startTick = now }
	end
end

function RpgPlayer.cl_rpgNotice( self, text )
	if isLocal( self ) then
		sm.gui.chatMessage( "#ffcc00[RPG]#ffffff " .. tostring( text ) )
	end
end

-- Stats screen buttons (onClick names built by RpgUi) ------------------------------------

for _, stat in ipairs( RpgConfig.STAT_ORDER ) do
	for _, amount in ipairs( RpgUi.ADD_AMOUNTS ) do
		RpgPlayer[RpgUi.addCallbackName( stat, amount )] = function( self )
			clRequestAllocate( self, stat, amount )
		end
		local name = "Add" .. amount .. "_" .. stat
		RpgPlayer[RpgUi.statHoverCallbackName( stat, amount )] = function( self )
			local st = self.cl and self.cl.rpg
			if not st or not st.menuGui or not st.view or st.view.tab ~= "stats" then
				return
			end
			st.hoverTick = sm.game.getCurrentTick()
			st.hoverCalls = ( st.hoverCalls or 0 ) + 1
			if st.view.hover ~= name then
				st.view.hover = name
				clRenderMenu( self )
			end
		end
	end
end

-- Skills screen: tabs, tree tabs, selecting and learning skills.
local function clSetView( self, changes )
	local st = self.cl and self.cl.rpg
	if not st then
		return
	end
	st.view = RpgUi.normalizeView( st.view )
	for k, v in pairs( changes ) do
		st.view[k] = v
	end
	clRenderMenu( self )
end

for _, view in ipairs( RpgUi.VIEWS ) do
	RpgPlayer[RpgUi.viewCallbackName( view )] = function( self )
		clSetView( self, { tab = view } )
	end
end

for _, tree in ipairs( RpgConfig.SKILL_TREE_ORDER ) do
	RpgPlayer[RpgUi.treeCallbackName( tree )] = function( self )
		clSetView( self, { tab = "skills", tree = tree, selected = false } )
	end
end

for id, def in pairs( RpgConfig.SKILLS ) do
	-- hover: called every frame while the skill's tooltip is up; re-render only on change
	RpgPlayer[RpgUi.hoverCallbackName( id )] = function( self )
		local st = self.cl and self.cl.rpg
		if not st or not st.menuGui or not st.view or st.view.tab ~= "skills" then
			return
		end
		st.hoverTick = sm.game.getCurrentTick()
		st.hoverCalls = ( st.hoverCalls or 0 ) + 1
		if st.view.selected == id and st.view.hover == id then
			return -- called every frame while hovering: render only on change
		end
		st.view.tree, st.view.selected, st.view.hover = def.tree, id, id
		clRenderMenu( self )
	end
	RpgPlayer[RpgUi.learnCallbackName( id )] = function( self )
		local st = self.cl and self.cl.rpg
		if not st or not st.snapshot or st.snapshot.disabled then
			return
		end
		-- press flash: the button shows its bright state for a moment on every click
		st.view = RpgUi.normalizeView( st.view )
		st.view.tab, st.view.tree, st.view.selected, st.view.pressed = "skills", def.tree, id, id
		st.pressUntil = sm.game.getCurrentTick() + RpgUi.PRESS_TICKS
		if st.pending then
			clRenderMenu( self )
			return
		end
		st.pending = true
		st.pendingSince = sm.game.getCurrentTick()
		clRenderMenu( self )
		self.network:sendToServer( "sv_rpgLearn", { skill = id } )
	end
end

RpgPlayer[RpgUi.RESET_CALLBACK] = function( self )
	local st = self.cl and self.cl.rpg
	if not st or st.pending or not st.snapshot or st.snapshot.disabled then
		return
	end
	st.pending = true
	st.pendingSince = sm.game.getCurrentTick()
	clRenderMenu( self )
	self.network:sendToServer( "sv_rpgRespec" )
end

RpgPlayer[RpgUi.CLOSE_CALLBACK] = function( self )
	clCloseMenu( self )
end

-- Engine notification that the window closed (Esc, close(), ...). Just forget it.
RpgPlayer[RpgUi.ON_CLOSE_CALLBACK] = function( self )
	if self.cl and self.cl.rpg then
		self.cl.rpg.menuGui = nil
		self.cl.rpg.pending = false
	end
end

