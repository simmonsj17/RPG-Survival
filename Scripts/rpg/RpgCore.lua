-- RpgCore.lua
-- Loads the RPG modules inside the game. The offline tests load the same files
-- directly (tests/run_tests.lua), so keep the two lists in sync.

dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgConfig.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgProgression.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgProfile.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgModifiers.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgEnemies.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgKills.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgQuests.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgText.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgThrow.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgUpgrades.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgRecycle.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgNet.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgSmg.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/client/RpgUi.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/client/RpgFx.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/client/RpgNetCloth.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/client/RpgNetFx.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/client/RpgToolProxy.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/client/RpgAgility.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/client/RpgTargetInfo.lua" )
-- loaded here, not only by RpgGame: it has a client half (refining by hand) for RpgPlayer
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgWorkshopHooks.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/server/RpgCrafting.lua" )
