dofile "$SURVIVAL_DATA/Scripts/game/SurvivalGame.lua"

Game = class( SurvivalGame )

-- Global tracker for who last attacked each unit
g_rpg_lastAttacker = {}

function Game.server_onCreate( self )
    SurvivalGame.server_onCreate( self )
    
    print("[RPG] RPG Survival Game initialized")
    
    -- Hook into all enemy unit damage systems to track attacks
    self:rpg_hookAllEnemyUnits()
    
    -- Hook into the global UnitManager death marker system
    if g_unitManager and g_unitManager.sv_addDeathMarker then
        local original_addDeathMarker = g_unitManager.sv_addDeathMarker
        g_unitManager.sv_addDeathMarker = function(unitManager, position, reason)
            print("[RPG] Death marker triggered at", position)
            
            -- Find the unit that just died by checking for recently damaged units near this position
            local killerPlayer = nil
            local enemyType = "Unknown"
            for unitId, attackerData in pairs(g_rpg_lastAttacker) do
                local distanceToDeathMarker = sm.vec3.length(attackerData.position - position)
                if distanceToDeathMarker <= 5 then -- Within 5 units of death marker
                    print("[RPG] Found matching attacker for death at", position, "- player", attackerData.playerName, "killed", attackerData.enemyType)
                    killerPlayer = attackerData.player
                    enemyType = attackerData.enemyType or "Unknown"
                    g_rpg_lastAttacker[unitId] = nil -- Clean up
                    break
                end
            end
            
            -- Award EXP to the killer
            if killerPlayer and sm.exists(killerPlayer) then
                -- Send a callback to the player to award EXP
                sm.event.sendToPlayer(killerPlayer, "sv_rpg_awardKillExp", enemyType)
                print("[RPG] Sent", enemyType, "kill EXP award to", killerPlayer.name)
            end
            
            -- Call original function
            return original_addDeathMarker(unitManager, position, reason)
        end
        print("[RPG] Hooked into UnitManager death marker system")
    else
        print("[RPG] Warning - Could not hook into UnitManager")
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

function Game:rpg_hookAllEnemyUnits()
    -- List of all enemy unit files and their class names (corrected)
    local enemyUnits = {
        {file = "HayBotUnit.lua", class = "HaybotUnit", name = "Haybot"},
        {file = "TapeBotUnit.lua", class = "TapebotUnit", name = "Tapebot"}, 
        {file = "FarmbotUnit.lua", class = "FarmbotUnit", name = "Farmbot"},
        {file = "TotebotGreenUnit.lua", class = "TotebotGreenUnit", name = "Totebot"},
        {file = "WocUnit.lua", class = "WocUnit", name = "Woc"},
        {file = "GlobUnit.lua", class = "GlobUnit", name = "Glowbug"}
    }
    
    -- Hook each enemy unit type with correct signatures
    for _, enemy in pairs(enemyUnits) do
        print("[RPG] Attempting to hook", enemy.name, "from", enemy.file, "class", enemy.class)
        dofile("$SURVIVAL_DATA/Scripts/game/units/" .. enemy.file)
        local unitClass = _G[enemy.class]
        
        if unitClass then
            print("[RPG] Class", enemy.class, "found, sv_takeDamage exists:", unitClass.sv_takeDamage ~= nil)
        else
            print("[RPG] Class", enemy.class, "NOT found in global namespace")
        end
        
        if unitClass and unitClass.sv_takeDamage then
            local original_takeDamage = unitClass.sv_takeDamage
            
            -- Different units have different sv_takeDamage signatures
            if enemy.class == "TapebotUnit" then
                -- TapebotUnit uses (damage, impact, headHit)
                unitClass.sv_takeDamage = function(self, damage, impact, headHit)
                    -- Track the attacker if it's a player and stored in eventTarget
                    if self.eventTarget and type(self.eventTarget) == "Character" and self.eventTarget:isPlayer() then
                        local player = self.eventTarget:getPlayer()
                        if player and sm.exists(player) then
                            local unitId = self.unit.id
                            print("[RPG] Tracking damage from player", player.name, "to", enemy.name, "unit", unitId)
                            g_rpg_lastAttacker[unitId] = {
                                player = player,
                                playerName = player.name,
                                enemyType = enemy.name,
                                position = self.unit.character.worldPosition,
                                tick = sm.game.getCurrentTick()
                            }
                        end
                    end
                    
                    -- Call original function with correct parameters
                    return original_takeDamage(self, damage, impact, headHit)
                end
            elseif enemy.class == "WocUnit" then
                -- WocUnit uses only (damage) and tracks attacker in fleeFrom instead of eventTarget
                unitClass.sv_takeDamage = function(self, damage)
                    -- Track the attacker if it's a player stored in fleeFrom
                    local player = nil
                    if self.fleeFrom then
                        if type(self.fleeFrom) == "Player" then
                            player = self.fleeFrom
                        elseif type(self.fleeFrom) == "Character" and self.fleeFrom:isPlayer() then
                            player = self.fleeFrom:getPlayer()
                        end
                    end
                    
                    if player and sm.exists(player) then
                        local unitId = self.unit.id
                        print("[RPG] Tracking damage from player", player.name, "to", enemy.name, "unit", unitId)
                        g_rpg_lastAttacker[unitId] = {
                            player = player,
                            playerName = player.name,
                            enemyType = enemy.name,
                            position = self.unit.character.worldPosition,
                            tick = sm.game.getCurrentTick()
                        }
                    end
                    
                    -- Call original function with correct parameters
                    return original_takeDamage(self, damage)
                end
                
                -- Also hook sv_onDeath for WocUnit since it may not trigger UnitManager death marker
                if unitClass.sv_onDeath then
                    local original_onDeath = unitClass.sv_onDeath
                    unitClass.sv_onDeath = function(self)
                        print("[RPG] WocUnit sv_onDeath called")
                        -- Award EXP directly since death marker may not trigger
                        local unitId = self.unit.id
                        if g_rpg_lastAttacker[unitId] then
                            local attackerData = g_rpg_lastAttacker[unitId]
                            print("[RPG] Found attacker data for dying Woc, awarding EXP to", attackerData.playerName)
                            sm.event.sendToPlayer(attackerData.player, "sv_rpg_awardKillExp", attackerData.enemyType)
                            g_rpg_lastAttacker[unitId] = nil -- Clean up
                        end
                        
                        -- Call original function
                        return original_onDeath(self)
                    end
                end
            else
                -- Most other units use (damage, impact, hitPos)
                unitClass.sv_takeDamage = function(self, damage, impact, hitPos)
                    -- Track the attacker if it's a player and stored in eventTarget
                    if self.eventTarget and type(self.eventTarget) == "Character" and self.eventTarget:isPlayer() then
                        local player = self.eventTarget:getPlayer()
                        if player and sm.exists(player) then
                            local unitId = self.unit.id
                            print("[RPG] Tracking damage from player", player.name, "to", enemy.name, "unit", unitId)
                            g_rpg_lastAttacker[unitId] = {
                                player = player,
                                playerName = player.name,
                                enemyType = enemy.name,
                                position = self.unit.character.worldPosition,
                                tick = sm.game.getCurrentTick()
                            }
                        end
                    end
                    
                    -- Call original function with correct parameters
                    return original_takeDamage(self, damage, impact, hitPos)
                end
            end
            print("[RPG] Hooked into", enemy.name, "damage system")
        else
            print("[RPG] Warning - Could not hook into", enemy.name, "damage system")
        end
    end
end
