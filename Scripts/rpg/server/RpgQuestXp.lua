-- RpgQuestXp.lua
-- Server side: quest completion XP.
--
-- Vanilla's QuestManager (a scriptable object, created after the game script) sends
-- QuestEvent.QuestCompleted to its subscribers; the subscriber "Game" receives it via
-- sm.event.sendToGame( callbackName, { event, params = { questName } } ).
-- Subscriptions are not saved, so ensure() re-subscribes whenever a new QuestManager
-- instance appears (world load, reload).
--
-- Quests are world-wide: every player online gets the XP, once per quest per world.
-- The set of rewarded quests lives in the game's saved table under rpgQuestXp.

RpgQuestXp = RpgQuestXp or {}

local TAG = "[RPG]"
RpgQuestXp.CALLBACK = "sv_e_rpgQuestCompleted"

function RpgQuestXp.ensure()
	local manager = g_questManagerServer
	if manager == nil or manager == RpgQuestXp.subscribedTo then
		return false
	end
	if type( QuestManager ) ~= "table" or type( QuestEvent ) ~= "table" or not QuestEvent.QuestCompleted then
		return false
	end
	QuestManager.Sv_SubscribeEvent( QuestEvent.QuestCompleted, "Game", RpgQuestXp.CALLBACK )
	RpgQuestXp.subscribedTo = manager
	print( TAG, "quest XP: subscribed to quest completion" )
	return true
end

-- game: the RpgGame instance (server). Returns the XP given to each player.
function RpgQuestXp.onCompleted( game, questName )
	local saved = game.sv and game.sv.saved
	if type( saved ) ~= "table" then
		return 0
	end
	if type( saved.rpgQuestXp ) ~= "table" then
		saved.rpgQuestXp = {}
	end
	local xp = RpgQuests.claim( saved.rpgQuestXp, questName )
	if xp <= 0 then
		return 0
	end
	game.storage:save( saved )
	local players = sm.player.getAllPlayers()
	for _, player in ipairs( players ) do
		sm.event.sendToPlayer( player, "sv_e_rpgAddXp", { amount = xp, reason = "quest " .. questName } )
	end
	print( TAG, "quest", questName, "xp", xp, "->", #players, "player(s)" )
	return xp
end
