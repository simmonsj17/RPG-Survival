dofile "$SURVIVAL_DATA/Scripts/game/SurvivalGame.lua"

Game = class( SurvivalGame )

-- Global tracker for who last attacked each unit
g_rpg_lastAttacker = {}

function Game.server_onCreate( self )
    SurvivalGame.server_onCreate( self )
    
    print("RPG Survival Game initialized")
    
    -- Hook into HaybotUnit damage system to track attacks
    dofile( "$SURVIVAL_DATA/Scripts/game/units/HayBotUnit.lua" )
    if HaybotUnit and HaybotUnit.sv_takeDamage then
        local original_takeDamage = HaybotUnit.sv_takeDamage
        HaybotUnit.sv_takeDamage = function(self, damage, impact, hitPos)
            -- Track the attacker if it's a player
            if self.eventTarget and type(self.eventTarget) == "Character" then
                local player = self.eventTarget:getPlayer()
                if player and sm.exists(player) then
                    local unitId = self.unit.id
                    print("RPG: Tracking damage from player", player.name, "to unit", unitId)
                    g_rpg_lastAttacker[unitId] = {
                        player = player,
                        playerName = player.name,
                        position = self.unit.character.worldPosition,
                        tick = sm.game.getCurrentTick()
                    }
                end
            end
            
            -- Call original function
            return original_takeDamage(self, damage, impact, hitPos)
        end
        print("RPG: Hooked into HaybotUnit damage system")
    else
        print("RPG: Warning - Could not hook into HaybotUnit damage system")
    end
    
    -- Hook into the global UnitManager death marker system
    if g_unitManager and g_unitManager.sv_addDeathMarker then
        local original_addDeathMarker = g_unitManager.sv_addDeathMarker
        g_unitManager.sv_addDeathMarker = function(unitManager, position, reason)
            print("RPG: Death marker triggered at", position)
            
            -- Find the unit that just died by checking for recently damaged units near this position
            local killerPlayer = nil
            for unitId, attackerData in pairs(g_rpg_lastAttacker) do
                local distanceToDeathMarker = sm.vec3.length(attackerData.position - position)
                if distanceToDeathMarker <= 5 then -- Within 5 units of death marker
                    print("RPG: Found matching attacker for death at", position, "- player", attackerData.playerName)
                    killerPlayer = attackerData.player
                    g_rpg_lastAttacker[unitId] = nil -- Clean up
                    break
                end
            end
            
            -- Award EXP to the killer
            if killerPlayer and sm.exists(killerPlayer) then
                -- Send a callback to the player to award EXP
                sm.event.sendToPlayer(killerPlayer, "sv_rpg_awardKillExp", "Haybot")
                print("RPG: Sent kill EXP award to", killerPlayer.name)
            end
            
            -- Call original function
            return original_addDeathMarker(unitManager, position, reason)
        end
        print("RPG: Hooked into UnitManager death marker system")
    else
        print("RPG: Warning - Could not hook into UnitManager")
    end
end

function Game.server_onFixedUpdate( self, dt )
    SurvivalGame.server_onFixedUpdate( self, dt )
    
    -- Clean up old attacker records every few seconds
    local currentTick = sm.game.getCurrentTick()
    local cleanupTime = 10 * 40 -- 10 seconds
    
    for unitId, attackerData in pairs(g_rpg_lastAttacker) do
        if currentTick - attackerData.tick > cleanupTime then
            g_rpg_lastAttacker[unitId] = nil
        end
    end
end
