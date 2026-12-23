-- RpgGame.lua
-- Game script for the RPG Survival custom game. Extends vanilla SurvivalGame.
--
-- Kill XP and damage hooks, quest XP, chat commands.
--   /rpg            open or close the stats screen (same as R)
--   /rpgxp <amount> TEST ONLY, host only: give yourself XP. Remove before release.
--   /rpgquest <name> TEST ONLY, host only: run the quest-XP reward for a quest name
--                   (e.g. quest_tutorial), as if vanilla had completed it.
--   /rpgelite <rank> TEST ONLY, host only: robots rolled from now on get this rank
--                   (elite, champion, normal, or off = random again).
--   /rpgfx <n>      TEST ONLY: preview level-up effect n.
--   /rpgbtn <x> <y> TEST ONLY: nudge the stats button, prints values to bake in.

dofile( "$SURVIVAL_DATA/Scripts/game/SurvivalGame.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/RpgCore.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgLuckHooks.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgKillHooks.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgHitHooks.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgQuestXp.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgPassiveHooks.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgEnemyHooks.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgNetStun.lua" )

---@class RpgGame : SurvivalGame
RpgGame = class( SurvivalGame )

RpgGame.BUILD = "water-1"

local TAG = "[RPG]"

-- TEST ONLY (set false before release): give the host vanilla's dev chat commands
-- (/foodplease, /god, /spawn, ...). Vanilla only binds them when the global
-- g_survivalDev is set, which nothing sets in a custom game. Setting it for real would
-- also move respawns to the dev spawn point and skip the tutorial, so it is switched
-- on only while the commands are bound.
RpgGame.DEV_CHEATS = false

-- TEST ONLY (set false before release): bind the /rpg... test commands listed at the top
-- (/rpg itself always works). Packaged copies for other players have both switches off.
RpgGame.TEST_COMMANDS = false

-- Forgets robots that no longer exist (every 10 s).
local ENEMY_PRUNE_TICKS = 10 * 40
local function svPruneEnemies( self )
	local now = sm.game.getCurrentTick()
	if not self.sv.rpgEnemies or now - ( self.sv.rpgEnemyPruneTick or 0 ) < ENEMY_PRUNE_TICKS then
		return
	end
	self.sv.rpgEnemyPruneTick = now
	for id, info in pairs( self.sv.rpgEnemies ) do
		local ok, alive = pcall( sm.exists, info.character )
		if not ok or not alive then
			self.sv.rpgEnemies[id] = nil
		end
	end
end

function RpgGame.server_onCreate( self )
	SurvivalGame.server_onCreate( self )
	print( TAG, "RpgGame.server_onCreate", RpgGame.BUILD )
	RpgKillHooks.ensure()
	RpgHitHooks.ensure()
	RpgQuestXp.ensure()
	RpgPassiveHooks.ensure()
	RpgWorkshopHooks.ensure()
	RpgEnemyHooks.ensure()
	RpgLuckHooks.ensure()
	RpgNetStun.ensure()
	RpgCrafting.ensure()
end

-- Vanilla's recipe sets plus the mod's craftbot recipes (RpgCrafting). Runs on the host
-- and on every joining client.
function RpgGame.loadCraftingRecipes( self )
	SurvivalGame.loadCraftingRecipes( self )
	RpgCrafting.addRecipeSet()
end

function RpgGame.server_onFixedUpdate( self, timeStep )
	SurvivalGame.server_onFixedUpdate( self, timeStep )
	-- robot scripts can load after us (or reload), so keep the kill-XP hooks in place
	RpgKillHooks.ensure()
	RpgHitHooks.ensure()
	RpgQuestXp.ensure()
	RpgPassiveHooks.ensure()
	RpgWorkshopHooks.ensure()
	RpgNetStun.ensure()
	RpgEnemyHooks.ensure()
	RpgLuckHooks.ensure()
	RpgCrafting.ensure()
	RpgCrafting.unlock()
	svPruneEnemies( self )
end

-- Enemy registry ------------------------------------------------------------------------
-- Robots report their level/rank (RpgEnemyHooks); clients get it to label the robot the
-- player aims at. Kept server side so players who join later get the live ones.


function RpgGame.sv_e_rpgEnemyInfo( self, info, networkSender )
	if networkSender ~= nil or type( info ) ~= "table" or info.id == nil or type( info.level ) ~= "number" then
		return
	end
	self.sv.rpgEnemies = self.sv.rpgEnemies or {}
	self.sv.rpgEnemies[info.id] = info
	self.network:sendToClients( "cl_rpgEnemyInfo", { id = info.id, className = info.className, level = info.level, rank = info.rank } )
end

-- A levelled robot's health changed (RpgEnemyHooks.reportHp): pass it on for the health bar.
function RpgGame.sv_e_rpgEnemyHp( self, data, networkSender )
	if networkSender ~= nil or type( data ) ~= "table" or data.id == nil
		or type( data.hp ) ~= "number" or type( data.maxhp ) ~= "number" then
		return
	end
	local info = self.sv.rpgEnemies and self.sv.rpgEnemies[data.id]
	if not info then
		return
	end
	info.hp, info.maxhp = data.hp, data.maxhp
	self.network:sendToClients( "cl_rpgEnemyHp", { id = data.id, hp = data.hp, maxhp = data.maxhp } )
end


function RpgGame.server_onPlayerJoined( self, player, newPlayer )
	SurvivalGame.server_onPlayerJoined( self, player, newPlayer )
	local list = {}
	for id, info in pairs( self.sv.rpgEnemies or {} ) do
		list[#list + 1] = { id = id, className = info.className, level = info.level, rank = info.rank, hp = info.hp, maxhp = info.maxhp }
	end
	if #list > 0 then
		self.network:sendToClient( player, "cl_rpgEnemyList", list )
	end
end

function RpgGame.cl_rpgEnemyInfo( self, info )
	RpgTargetInfo.set( info )
end

function RpgGame.cl_rpgEnemyHp( self, data )
	RpgTargetInfo.setHp( data )
end

function RpgGame.cl_rpgEnemyList( self, list )
	for _, info in ipairs( type( list ) == "table" and list or {} ) do
		RpgTargetInfo.set( info )
	end
end

-- QuestManager event (sm.event.sendToGame). A network call passes the sender as the
-- second argument: refuse it.
function RpgGame.sv_e_rpgQuestCompleted( self, data, networkSender )
	if networkSender ~= nil or type( data ) ~= "table" or type( data.params ) ~= "table" then
		return
	end
	RpgQuestXp.onCompleted( self, data.params.questName )
end

function RpgGame.client_onCreate( self )
	SurvivalGame.client_onCreate( self )
	print( TAG, "RpgGame.client_onCreate", RpgGame.BUILD )
end

-- Chat commands --------------------------------------------------------------
-- Vanilla calls self:bindChatCommands() whenever game client data (channel 1)
-- arrives; every command routes to cl_onChatCommand.

function RpgGame.bindChatCommands( self )
	local devFlag = g_survivalDev
	if RpgGame.DEV_CHEATS and sm.isHost then
		g_survivalDev = true
	end
	SurvivalGame.bindChatCommands( self )
	g_survivalDev = devFlag
	sm.game.bindChatCommand( "/rpg", {}, "cl_onChatCommand", "Open or close the RPG stats screen" )
	if not RpgGame.TEST_COMMANDS then
		return
	end
	if sm.isHost then
		sm.game.bindChatCommand( "/rpgxp", { { "int", "amount", false } }, "cl_onChatCommand", "[RPG test] Give yourself XP (host only)" )
		sm.game.bindChatCommand( "/rpgelite", { { "string", "rank", false } }, "cl_onChatCommand", "[RPG test] Force the rank of new robots: elite, champion, normal, off (host only)" )
		sm.game.bindChatCommand( "/rpghammer", {}, "cl_onChatCommand", "[RPG test] Give yourself a Thunder Cleaver (host only)" )
		sm.game.bindChatCommand( "/rpgpike", {}, "cl_onChatCommand", "[RPG test] Give yourself a Scrapfang Pike (host only)" )
		sm.game.bindChatCommand( "/rpgnet", {}, "cl_onChatCommand", "[RPG test] Give yourself a Shock Net Launcher (host only)" )
		sm.game.bindChatCommand( "/rpgtank", {}, "cl_onChatCommand", "[RPG test] Give yourself a Big Fuel Tank (host only)" )
		sm.game.bindChatCommand( "/rpgrecycler", {}, "cl_onChatCommand", "[RPG test] Give yourself a Recycler (host only)" )
		sm.game.bindChatCommand( "/rpgsmg", {}, "cl_onChatCommand", "[RPG test] Give yourself a Bearing SMG and 64 Bearing Rounds (host only)" )
		sm.game.bindChatCommand( "/rpgpikepose", { { "string", "pose", true } }, "cl_onChatCommand", "[RPG test] Freeze the pike's first-person arms: idle, jab, draw, lunge, sprint, off" )
		sm.game.bindChatCommand( "/rpgbattery", { { "int", "amount", true } }, "cl_onChatCommand", "[RPG test] Give yourself batteries, default 10 (host only)" )
		sm.game.bindChatCommand( "/rpghammersize", {}, "cl_onChatCommand", "[RPG test] Next size for the thrown hammer" )
		sm.game.bindChatCommand( "/rpghammerroll", {}, "cl_onChatCommand", "[RPG test] Roll the thrown hammer's head 90 degrees" )
		sm.game.bindChatCommand( "/rpgquest", { { "string", "questName", false } }, "cl_onChatCommand", "[RPG test] Give quest XP as if the quest completed (host only)" )
	end
	sm.game.bindChatCommand( "/rpgfx", { { "int", "effect", false } }, "cl_onChatCommand", "[RPG test] Preview level-up effect 1-4" )
	sm.game.bindChatCommand( "/rpgbtn", { { "int", "x", false }, { "int", "y", false } }, "cl_onChatCommand", "[RPG test] Move the stats button by x y pixels" )
end

function RpgGame.cl_onChatCommand( self, params )
	local cmd = params[1]
	if cmd == "/rpg" then
		sm.event.sendToPlayer( sm.localPlayer.getPlayer(), "cl_e_rpgToggleMenu" )
	elseif cmd == "/rpgfx" then
		sm.event.sendToPlayer( sm.localPlayer.getPlayer(), "cl_e_rpgPreviewFx", params[2] )
	elseif cmd == "/rpgbtn" then
		sm.event.sendToPlayer( sm.localPlayer.getPlayer(), "cl_e_rpgNudgeButton", { x = params[2], y = params[3] } )
	elseif cmd == "/rpgquest" then
		self.network:sendToServer( "sv_rpgDevQuest", { questName = params[2] } )
	elseif cmd == "/rpgelite" then
		self.network:sendToServer( "sv_rpgDevElite", { rank = params[2] } )
	elseif cmd == "/rpghammersize" then
		sm.gui.chatMessage( "[RPG] thrown hammer size: " .. RpgThrow.nextScale() )
	elseif cmd == "/rpghammerroll" then
		sm.gui.chatMessage( "[RPG] thrown hammer roll: " .. RpgThrow.nextRoll() .. " degrees" )
	elseif cmd == "/rpghammer" then
		self.network:sendToServer( "sv_rpgDevHammer" )
	elseif cmd == "/rpgpikepose" then
		-- TEST ONLY: freeze the pike's first-person pose for screenshots (read by RpgPike)
		local pose = params[2] or "off"
		if pose == "off" then
			RpgUi.pikePose = nil
			sm.gui.chatMessage( "[RPG] pike pose: playing normally" )
		else
			RpgUi.pikePose = pose
			sm.gui.chatMessage( "[RPG] pike pose frozen: " .. pose .. " (/rpgpikepose off to play again)" )
		end
	elseif cmd == "/rpgpike" then
		self.network:sendToServer( "sv_rpgDevPike" )
	elseif cmd == "/rpgnet" then
		self.network:sendToServer( "sv_rpgDevNet" )
	elseif cmd == "/rpgtank" then
		self.network:sendToServer( "sv_rpgDevTank" )
	elseif cmd == "/rpgrecycler" then
		self.network:sendToServer( "sv_rpgDevRecycler" )
	elseif cmd == "/rpgsmg" then
		self.network:sendToServer( "sv_rpgDevSmg" )
	elseif cmd == "/rpgbattery" then
		self.network:sendToServer( "sv_rpgDevBattery", { amount = params[2] } )
	elseif cmd == "/rpgxp" then
		self.network:sendToServer( "sv_rpgDevXp", { amount = params[2] } )
	else
		SurvivalGame.cl_onChatCommand( self, params )
	end
end

-- TEST ONLY: host runs the quest reward for a quest name.
function RpgGame.sv_rpgDevElite( self, params, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() or not RpgGame.DEV_CHEATS then
		return
	end
	local rank = type( params ) == "table" and params.rank or nil
	if rank ~= "elite" and rank ~= "champion" and rank ~= "normal" then
		rank = nil
	end
	RpgEnemyHooks.forceRank = rank
	print( "[RPG]", "dev: new robots forced to rank", tostring( rank ) )
end

function RpgGame.sv_rpgDevQuest( self, params, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	local name = type( params ) == "table" and params.questName or nil
	if type( name ) ~= "string" or #name > 64 then
		return
	end
	if RpgQuestXp.onCompleted( self, name ) <= 0 then
		print( TAG, "dev quest", name, "already rewarded in this world" )
	end
end

-- TEST ONLY: host gives themselves a Thunder Cleaver.
function RpgGame.sv_rpgDevHammer( self, _, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	sm.event.sendToPlayer( sender, "sv_e_rpgDevHammer" )
end

-- TEST ONLY: host gives themselves a Scrapfang Pike.
function RpgGame.sv_rpgDevPike( self, _, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	sm.event.sendToPlayer( sender, "sv_e_rpgDevPike" )
end

-- TEST ONLY: host gives themselves a Shock Net Launcher.
function RpgGame.sv_rpgDevSmg( self, _, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	sm.event.sendToPlayer( sender, "sv_e_rpgDevSmg" )
end

function RpgGame.sv_rpgDevNet( self, _, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	sm.event.sendToPlayer( sender, "sv_e_rpgDevNet" )
end

-- TEST ONLY: host gives themselves a Big Fuel Tank.
function RpgGame.sv_rpgDevTank( self, _, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	sm.event.sendToPlayer( sender, "sv_e_rpgDevTank" )
end

-- TEST ONLY: host gives themselves a Recycler.
function RpgGame.sv_rpgDevRecycler( self, _, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	sm.event.sendToPlayer( sender, "sv_e_rpgDevRecycler" )
end

-- TEST ONLY: host gives themselves batteries for the Thunder Cleaver coil.
function RpgGame.sv_rpgDevBattery( self, params, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	local amount = type( params ) == "table" and type( params.amount ) == "number" and math.floor( params.amount ) or 10
	sm.event.sendToPlayer( sender, "sv_e_rpgDevBattery", math.max( 1, math.min( amount, 100 ) ) )
end

-- TEST ONLY: host gives themselves XP.
function RpgGame.sv_rpgDevXp( self, params, sender )
	if sender == nil or not sm.exists( sender ) or sender ~= sm.player.getHostPlayer() then
		return
	end
	local amount = type( params ) == "table" and RpgProgression.sanitizeAmount( params.amount ) or nil
	if not amount then
		return
	end
	print( TAG, "dev XP", amount, "to", sender:getName() )
	sm.event.sendToPlayer( sender, "sv_e_rpgAddXp", { amount = amount, reason = "dev command" } )
end
