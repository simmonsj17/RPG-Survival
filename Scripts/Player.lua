dofile "$SURVIVAL_DATA/Scripts/game/SurvivalPlayer.lua"

Player = class( SurvivalPlayer )

Player.RPG_LEVEL_CAP = 20
Player.RPG_STAT_POINTS_PER_LEVEL = 5
Player.RPG_PASSIVE_THRESHOLDS = {10, 20, 35}

function Player.server_onCreate( self )
    SurvivalPlayer.server_onCreate( self )
    
    self.sv = self.sv or {}
    self.sv.saved = self.sv.saved or {}
    
    self:rpg_initializeData()
    
    print("RPG Player initialized for:", self.player.name)
end

function Player.client_onCreate( self )
    SurvivalPlayer.client_onCreate( self )
    
    self.cl = self.cl or {}
    self.cl.rpgData = {
        level = 1,
        experience = 0,
        experienceToNext = 100,
        availableStatPoints = 0,
        stats = {
            strength = 0,
            vitality = 0,
            dexterity = 0,
            mechanic = 0
        },
        passives = {
            strength = {false, false, false},
            vitality = {false, false, false},
            dexterity = {false, false, false},
            mechanic = {false, false, false}
        }
    }
end

function Player.client_onUpdate( self, dt )
    SurvivalPlayer.client_onUpdate( self, dt )
    
    -- Render EXP bar
    if self.cl.rpgData then
        self:cl_renderExpBar()
    end
end

function Player:rpg_initializeData()
    print("RPG: Initializing player data")
    if not self.sv.saved.rpgData then
        self.sv.saved.rpgData = {
            level = 1,
            experience = 0,
            experienceToNext = self:rpg_getExperienceForLevel(2),
            availableStatPoints = 0,
            stats = {
                strength = 0,
                vitality = 0,
                dexterity = 0,
                mechanic = 0
            },
            passives = {
                strength = {false, false, false},
                vitality = {false, false, false},
                dexterity = {false, false, false},
                mechanic = {false, false, false}
            }
        }
        self.storage:save(self.sv.saved)
    end
    
    self:rpg_syncToClient()
end

function Player:rpg_getExperienceForLevel(level)
    print("RPG: Calculating EXP for level " .. level)
    return math.floor(100 * math.pow(1.5, level - 1))
end

function Player:rpg_addExperience(amount)
    print("RPG: Adding " .. amount .. " experience")
    if not sm.isServerMode() then return end
    if self.sv.saved.rpgData.level >= Player.RPG_LEVEL_CAP then return end
    
    local rpgData = self.sv.saved.rpgData
    rpgData.experience = rpgData.experience + amount
    
    while rpgData.experience >= rpgData.experienceToNext and rpgData.level < Player.RPG_LEVEL_CAP do
        rpgData.experience = rpgData.experience - rpgData.experienceToNext
        rpgData.level = rpgData.level + 1
        rpgData.availableStatPoints = rpgData.availableStatPoints + Player.RPG_STAT_POINTS_PER_LEVEL
        
        if rpgData.level < Player.RPG_LEVEL_CAP then
            rpgData.experienceToNext = self:rpg_getExperienceForLevel(rpgData.level + 1)
        else
            rpgData.experienceToNext = 0
            rpgData.experience = 0
        end
        
        print(self.player.name .. " reached level " .. rpgData.level .. "!")
        self.network:sendToClient(self.player, "cl_rpg_levelUp", rpgData.level)
    end
    
    self.storage:save(self.sv.saved)
    self:rpg_syncToClient()
end

function Player:rpg_allocateStatPoint(statName)
    print("RPG: Allocating stat point to " .. statName)
    if not sm.isServerMode() then return end
    
    local rpgData = self.sv.saved.rpgData
    if rpgData.availableStatPoints <= 0 then return end
    if not rpgData.stats[statName] then return end
    
    rpgData.stats[statName] = rpgData.stats[statName] + 1
    rpgData.availableStatPoints = rpgData.availableStatPoints - 1
    
    self:rpg_checkPassiveUnlocks(statName)
    self:rpg_applyStatEffects()
    
    self.storage:save(self.sv.saved)
    self:rpg_syncToClient()
end

function Player:rpg_checkPassiveUnlocks(statName)
    print("RPG: Checking passive unlocks for " .. statName)
    local rpgData = self.sv.saved.rpgData
    local statValue = rpgData.stats[statName]
    
    for i, threshold in ipairs(Player.RPG_PASSIVE_THRESHOLDS) do
        if statValue >= threshold and not rpgData.passives[statName][i] then
            rpgData.passives[statName][i] = true
            print(self.player.name .. " unlocked " .. statName .. " passive " .. i .. "!")
            self.network:sendToClient(self.player, "cl_rpg_passiveUnlocked", {stat = statName, tier = i})
        end
    end
end

function Player:rpg_applyStatEffects()
    print("RPG: Applying stat effects")
    if not sm.isServerMode() then return end
    
    local rpgData = self.sv.saved.rpgData
    local character = self.player.character
    
    if not character then return end
    
    local baseHealth = 100
    local healthBonus = rpgData.stats.vitality * 5
    local newMaxHealth = baseHealth + healthBonus
    
    if character:getMaxHealth() ~= newMaxHealth then
        character:setMaxHealth(newMaxHealth)
        print("Applied health bonus: " .. healthBonus)
    end
end

function Player:rpg_getEnemyExpValue(enemyType)
    local expValues = {
        ["Totebot"] = 25,
        ["Haybot"] = 15,
        ["Tapebot"] = 30,
        ["Farmbot"] = 50,
        ["Glowbug"] = 10,
        ["Spudgun"] = 20
    }
    return expValues[enemyType] or 15
end

function Player:rpg_onEnemyKilled(enemyType)
    print("RPG: Enemy killed - " .. enemyType)
    if not sm.isServerMode() then return end
    
    local expGained = self:rpg_getEnemyExpValue(enemyType)
    self:rpg_addExperience(expGained)
    
    -- Send EXP gain alert to client
    self.network:sendToClient(self.player, "cl_rpg_expGained", {exp = expGained, enemyType = enemyType})
    
    print(self.player.name .. " gained " .. expGained .. " EXP from killing " .. enemyType)
end

function Player:rpg_syncToClient()
    print("RPG: Syncing data to client")
    if not sm.isServerMode() then return end
    
    self.network:sendToClient(self.player, "cl_rpg_syncData", self.sv.saved.rpgData)
end

function Player:cl_rpg_syncData(data)
    print("RPG: Client received RPG data sync")
    self.cl.rpgData = data
end

function Player:cl_renderExpBar()
    if not self.cl.rpgData then 
        print("RPG: No client RPG data available for EXP bar")
        return 
    end
    
    -- Debug: Print that we're trying to render
    -- print("RPG: Rendering EXP bar - Level:", self.cl.rpgData.level, "EXP:", self.cl.rpgData.experience)
    
    -- EXP Bar positioning (fixed position at top center)
    local barWidth = 300
    local barHeight = 20
    local barX = 400  -- Fixed position assuming ~1200 screen width
    local barY = 50
    
    -- Calculate EXP progress
    local expProgress = 0
    if self.cl.rpgData.experienceToNext and self.cl.rpgData.experienceToNext > 0 then
        local totalExpForLevel = self.cl.rpgData.experience + self.cl.rpgData.experienceToNext
        expProgress = self.cl.rpgData.experience / totalExpForLevel
    end
    
    -- Draw background bar (dark gray)
    sm.gui.drawRectangle(barX, barY, barWidth, barHeight, sm.color.new(0.2, 0.2, 0.2, 0.8))
    
    -- Draw EXP progress bar (green)
    local progressWidth = barWidth * expProgress
    sm.gui.drawRectangle(barX, barY, progressWidth, barHeight, sm.color.new(0.0, 1.0, 0.0, 0.8))
    
    -- Draw border
    sm.gui.drawRectangle(barX - 2, barY - 2, barWidth + 4, barHeight + 4, sm.color.new(1.0, 1.0, 1.0, 0.6))
    sm.gui.drawRectangle(barX, barY, barWidth, barHeight, sm.color.new(0.0, 0.0, 0.0, 0.0))
    
    -- Draw text (Level and EXP)
    local levelText = "Level " .. (self.cl.rpgData.level or 1)
    local totalExpForLevel = (self.cl.rpgData.experience or 0) + (self.cl.rpgData.experienceToNext or 100)
    local expText = (self.cl.rpgData.experience or 0) .. " / " .. totalExpForLevel .. " EXP"
    
    sm.gui.drawText(levelText, barX - 100, barY + 2, sm.color.new(1.0, 1.0, 1.0, 1.0))
    sm.gui.drawText(expText, barX + barWidth + 10, barY + 2, sm.color.new(1.0, 1.0, 1.0, 1.0))
end

function Player:cl_rpg_levelUp(level)
    sm.gui.displayAlertText("Level Up! You are now level " .. level, 5)
end

function Player:cl_rpg_passiveUnlocked(data)
    sm.gui.displayAlertText("Passive Unlocked: " .. data.stat .. " tier " .. data.tier, 3)
end

function Player:cl_rpg_expGained(data)
    sm.gui.displayAlertText("#00ff00+" .. data.exp .. " EXP", 4)
end

function Player:sv_rpg_allocateStat(statName)
    self:rpg_allocateStatPoint(statName)
end

function Player.server_onFixedUpdate(self, dt)
    SurvivalPlayer.server_onFixedUpdate(self, dt)
    
    if self.player and self.player.character then
        self:rpg_updateEffects(dt)
    end
    
end

function Player:rpg_updateEffects(dt)
    if not sm.isServerMode() then return end
    
    local character = self.player.character
    if not character then return end
    
    local rpgData = self.sv.saved.rpgData
    if not rpgData then return end
    
    self.sv.rpgEffectTimer = (self.sv.rpgEffectTimer or 0) + dt
    if self.sv.rpgEffectTimer >= 1.0 then
        self.sv.rpgEffectTimer = 0
        
        if rpgData.passives.vitality[1] or rpgData.passives.vitality[3] then
            print("RPG: Applying health regeneration")
            local regenRate = 0
            if rpgData.passives.vitality[1] then regenRate = regenRate + 0.05 end
            if rpgData.passives.vitality[3] then regenRate = regenRate + 0.10 end
            
            local currentHealth = character:getHealth()
            local maxHealth = character:getMaxHealth()
            if currentHealth < maxHealth then
                local healAmount = maxHealth * regenRate
                character:setHealth(math.min(currentHealth + healAmount, maxHealth))
            end
        end
    end
end

function Player.server_onMelee(self, hitPos, attacker, damage, power, direction, normal)
    print("RPG: Player taking melee damage from attacker")
    local result = SurvivalPlayer.server_onMelee(self, hitPos, attacker, damage, power, direction, normal)
    return result
end

function Player:rpg_onCharacterDestroyed(character, params)
    if not sm.isServerMode() then return end
    if not params or not params.characterType then return end
    
    local nearbyPlayers = sm.player.getAllPlayers()
    for _, player in ipairs(nearbyPlayers) do
        local playerPos = player.character and player.character.worldPosition
        local characterPos = character.worldPosition
        
        if playerPos and sm.vec3.length(playerPos - characterPos) <= 50 then
            local playerScript = player:getPlayer()
            if playerScript and playerScript.rpg_onEnemyKilled then
                playerScript:rpg_onEnemyKilled(params.characterType)
            end
        end
    end
end

function Player:rpg_getStatMultipliers()
    print("RPG: Getting stat multipliers")
    local rpgData = self.sv.saved.rpgData
    if not rpgData then 
        return {
            meleeSpeed = 1.0,
            fireRate = 1.0,
            movementSpeed = 1.0,
            jumpHeight = 1.0,
            refineSpeed = 1.0,
            craftingCost = 1.0,
            harvestingBonus = 1.0
        }
    end
    
    local multipliers = {
        meleeSpeed = 1.0 + (rpgData.stats.dexterity * 0.02),
        fireRate = 1.0 + (rpgData.stats.mechanic * 0.03),
        movementSpeed = 1.0,
        jumpHeight = 1.0,
        refineSpeed = 1.0,
        craftingCost = 1.0,
        harvestingBonus = 1.0
    }
    
    if rpgData.passives.strength[1] then
        multipliers.jumpHeight = multipliers.jumpHeight * 1.25
    end
    
    if rpgData.passives.dexterity[1] then
        multipliers.movementSpeed = multipliers.movementSpeed * 1.05
    end
    
    if rpgData.passives.dexterity[2] then
        multipliers.refineSpeed = multipliers.refineSpeed * 1.20
    end
    
    if rpgData.passives.dexterity[3] then
        multipliers.movementSpeed = multipliers.movementSpeed * 1.10
    end
    
    if rpgData.passives.mechanic[1] then
        multipliers.craftingCost = multipliers.craftingCost * 0.90
    end
    
    if rpgData.passives.mechanic[2] then
        multipliers.harvestingBonus = multipliers.harvestingBonus * 1.20
    end
    
    return multipliers
end

function Player.sv_rpg_awardKillExp( self, enemyType )
    print("RPG: Player received kill EXP award for", enemyType)
    self:rpg_onEnemyKilled(enemyType)
end

