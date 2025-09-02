dofile "$SURVIVAL_DATA/Scripts/game/SurvivalPlayer.lua"

Player = class( SurvivalPlayer )

Player.RPG_LEVEL_CAP = 30
Player.RPG_STAT_POINTS_PER_LEVEL = 5
Player.RPG_PASSIVE_THRESHOLDS = {10, 20, 35}

function Player.server_onCreate( self )
    SurvivalPlayer.server_onCreate( self )
    
    self.sv = self.sv or {}
    self.sv.saved = self.sv.saved or {}
    
    self:rpg_initializeData()
    
    print("[RPG] Player initialized for:", self.player.name)
end

function Player.client_onCreate(self)
    SurvivalPlayer.client_onCreate(self)

    self.cl = self.cl or {}
    self.cl.rpgData = self.cl.rpgData or {
        level = 1, experience = 0, experienceToNext = 100, availableStatPoints = 0,
        stats = { strength = 0, vitality = 0, dexterity = 0, mechanic = 0 },
        passives = {
            strength = {false,false,false}, vitality = {false,false,false},
            dexterity = {false,false,false}, mechanic = {false,false,false}
        }
    }

    if self.player == sm.localPlayer.getPlayer() then
        print("[RPG] Local player detected, will create EXP bar on first update")
    end
end


function Player.client_onDestroy(self)
    if self.cl and self.cl.expBarGui then
        self.cl.expBarGui:close()
        self.cl.expBarGui = nil
    end
end

function Player.client_onRefresh(self)
    SurvivalPlayer.client_onRefresh(self)
    if self.player == sm.localPlayer.getPlayer() then
        if not (self.cl and self.cl.expBarGui) then
            -- cl may be nil right after refresh; ensure it exists
            self.cl = self.cl or {}
            self.cl.guiCreationAttempted = false -- Allow recreation after refresh
        else
            self:cl_updateExpBarGui()
        end
    end
end





function Player:cl_createExpBarGui()
    -- Some SM builds are picky about HUD flags; wrap in pcall to avoid BugSplat
    local ok, gui = pcall(function()
        return sm.gui.createGuiFromLayout(
            "$CONTENT_DATA/Gui/Layouts/ExpBar.layout",
            false,
            { isHud = true, isInteractive = false, needsCursor = false, hidesHotbar = false }
        )
    end)

    if ok and gui then
        self.cl.expBarGui = gui
        self.cl.expBarGui:open()
        self.cl._xp_last = { cur = -1, max = -1, lvl = -1, sp = -1 }
        self:cl_updateExpBarGui()
        print("[RPG] EXP bar GUI created and opened")
    else
        self.cl.expBarGui = nil
        print("[RPG] ERROR: Failed to create EXP bar GUI: " .. tostring(gui))
    end
end


function Player:cl_updateExpBarGui()
    if not (self.cl and self.cl.expBarGui and self.cl.rpgData) then return end

    local d   = self.cl.rpgData
    local cur = d.experience or 0
    local max = (d.experienceToNext and d.experienceToNext > 0) and d.experienceToNext or 100
    local lvl = d.level or 1
    local sp  = d.availableStatPoints or 0

    local last = self.cl._xp_last or {}
    if last.cur == cur and last.max == max and last.lvl == lvl and last.sp == sp then return end
    self.cl._xp_last = { cur = cur, max = max, lvl = lvl, sp = sp }

    -- Texts
    self.cl.expBarGui:setText("LevelText", "Level " .. lvl)
    self.cl.expBarGui:setText("StatPointsText", "Stat Points: " .. sp)
    self.cl.expBarGui:setText("ExpText",
        (d.experienceToNext == 0) and "MAX LEVEL" or (tostring(cur) .. " / " .. tostring(max) .. " EXP"))

    -- Update EXP bar image when EXP actually changes
    local percentage = (max > 0) and (cur / max) or 0
    local imagePercentage = math.floor(percentage * 10) * 10
    imagePercentage = math.min(imagePercentage, 100)
    
    local imagePath = "$CONTENT_DATA/Gui/Images/exp_bar_" .. imagePercentage .. ".png"
    
    if self.cl.expBarGui.setImage then
        self.cl.expBarGui:setImage("ExpBarImage", imagePath)
        print("[RPG] EXP changed - updated bar image to " .. imagePath .. " (" .. imagePercentage .. "%)")
    end
end


function Player.client_onClientDataUpdate(self, data)
    SurvivalPlayer.client_onClientDataUpdate(self, data)
    
    -- Update EXP bar when client data updates (like vanilla HUD)
    if sm.localPlayer.getPlayer() == self.player then
        if self.cl.expBarGui and self.cl.rpgData then
            self:cl_updateExpBarGui()
        end
    end
end

function Player.client_onRender( self, dt )
    SurvivalPlayer.client_onRender( self, dt )
end


function Player.client_onUpdate( self, dt )
    SurvivalPlayer.client_onUpdate( self, dt )
    
    -- Create EXP bar GUI on first update for local player
    if self.player == sm.localPlayer.getPlayer() and not self.cl.expBarGui and not self.cl.guiCreationAttempted then
        self.cl.guiCreationAttempted = true
        self:cl_createExpBarGui()
    end
end

function Player:rpg_initializeData()
    print("[RPG] Initializing player data")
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
    print("[RPG] Calculating EXP for level " .. level)
    -- Fast progression 1-20, then much slower 20-30
    if level <= 2 then
        return 60  -- Level 1->2: 60 EXP (3-4 haybots)
    elseif level <= 5 then
        return 60 + (level - 2) * 20  -- 80, 100, 120
    elseif level <= 10 then
        return 120 + (level - 5) * 25  -- 145, 170, 195, 220, 245
    elseif level <= 15 then
        return 245 + (level - 10) * 35  -- 280, 315, 350, 385, 420
    elseif level <= 20 then
        return 420 + (level - 15) * 45  -- 465, 510, 555, 600, 645
    elseif level <= 25 then
        -- Levels 20-25: Much slower progression
        return 645 + (level - 20) * 150  -- 795, 945, 1095, 1245, 1395
    else
        -- Levels 25-30: Even slower
        return 1395 + (level - 25) * 200  -- 1595, 1795, 1995, 2195, 2395
    end
end

function Player:rpg_addExperience(amount)
    print("[RPG] Adding " .. amount .. " experience")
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
    print("[RPG] Allocating stat point to " .. statName)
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
    print("[RPG] Checking passive unlocks for " .. statName)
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
    print("[RPG] Applying stat effects")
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
        -- Basic enemies (ordered by difficulty: woc < totebot < haybot < tapebot < farmbot)
        ["Woc"] = 8,          -- Lowest (passive)
        ["Totebot"] = 12,     -- Second lowest
        ["Haybot"] = 24,      -- Middle (2-3 haybots for level 1->2)
        ["Tapebot"] = 60,     -- Second highest
        ["Farmbot"] = 75,     -- Highest basic enemy
        
        -- Flying enemies  
        ["Glowbug"] = 10,
        ["Red Glowbug"] = 15,
        
        -- Aggressive variants
        ["Red Tapebot"] = 45,
        ["Red Farmbot"] = 65,
        
        -- Boss enemies
        ["Wok"] = 180,
        
        -- Miscellaneous
        ["Spudgun"] = 20,
        ["Scrap Walker"] = 30,
        
        -- Generic fallback
        ["Robot"] = 15,
        ["Enemy"] = 12
    }
    return expValues[enemyType] or 12
end

function Player:rpg_onEnemyKilled(enemyType)
    print("[RPG] Enemy killed - " .. enemyType)
    if not sm.isServerMode() then return end
    
    local expGained = self:rpg_getEnemyExpValue(enemyType)
    self:rpg_addExperience(expGained)
    
    -- Send EXP gain alert to client
    self.network:sendToClient(self.player, "cl_rpg_expGained", {exp = expGained, enemyType = enemyType})
    
    print(self.player.name .. " gained " .. expGained .. " EXP from killing " .. enemyType)
end

function Player:rpg_syncToClient()
    print("[RPG] Syncing data to client")
    if not sm.isServerMode() then return end
    
    self.network:sendToClient(self.player, "cl_rpg_syncData", self.sv.saved.rpgData)
end

function Player:cl_rpg_syncData(data)
    print("[RPG] Client received RPG data sync")
    self.cl.rpgData = data
    
    -- Update the EXP bar GUI with new data
    if self.cl.expBarGui then
        self:cl_updateExpBarGui()
    end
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

function Player.sv_rpg_allocateStat(self, statName)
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
            print("[RPG] Applying health regeneration")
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
    print("[RPG] Player taking melee damage from attacker")
    local result = SurvivalPlayer.server_onMelee(self, hitPos, attacker, damage, power, direction, normal)
    return result
end


function Player:rpg_getStatMultipliers()
    print("[RPG] Getting stat multipliers")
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
    print("[RPG] Player received kill EXP award for", enemyType)
    self:rpg_onEnemyKilled(enemyType)
end

