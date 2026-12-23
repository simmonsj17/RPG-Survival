-- RpgCrafting.lua
-- Craftbot recipes for every item the mod adds (Big Fuel Tank, Shock Net Launcher,
-- Thunder Cleaver, Scrapfang Pike), in CraftingRecipes/rpg_craftbot.json. (The
-- obj_rpg_tool_* parts are only the models of dropped tools, not items.)
--
--   * The set is added to vanilla's g_craftingRecipeSets whenever the game (re)loads its
--     recipes (RpgGame.loadCraftingRecipes, server and joining clients). Its name does not
--     start with "craftbot_", so it is not in vanilla's random schematic pool.
--   * Every craftbot level shares one recipe-set list (local to Crafter.lua). Our set is
--     appended to it the first time a craftbot builds its recipe grid or looks a recipe
--     up (hooks on those, not on init: craftbots can initialise before the game script's
--     first tick), and only once the set is loaded (the craftbot asserts on a set name it
--     can't find).
--   * The craftbot only crafts unlocked recipes, so the server unlocks ours, silently.
--
-- Same install pattern as the other hooks: ensure() every tick, plain indexing only.

RpgCrafting = RpgCrafting or {}

local TAG = "[RPG]"
RpgCrafting.VERSION = 2 -- 2: hooks every crafter class (Craftbot has its own copies of Crafter's methods)
RpgCrafting.SET = "rpg_craftbot"
RpgCrafting.PATH = "$CONTENT_DATA/CraftingRecipes/rpg_craftbot.json"
-- The craftbot's recipe grid reads the set's file itself (addGridItemsFromFile), and GUI
-- code doesn't resolve $CONTENT_DATA (same as jsonGui images), so the set's path names
-- the mod by its localId.
RpgCrafting.GUI_PATH = "$CONTENT_24e93916-ee54-4aa7-b04b-11f7ccc1cf47/CraftingRecipes/rpg_craftbot.json"
RpgCrafting.ITEMS = {
	"dd441fa0-65c8-4e1c-a06b-fff74bc61d03", -- Big Fuel Tank
	"bb43c76b-4273-4da7-acfa-aee0a7ccb14b", -- Shock Net Launcher
	"40436bdb-695f-4c7a-b53a-912ba4ba1aae", -- Thunder Cleaver
	"d0c5731d-741e-4f83-8076-378ee30b7152", -- Scrapfang Pike
	"9a0eb38b-cd2b-4f8b-8b86-a9f6e75973cc", -- Recycler
	"dc90c3a5-ebec-4f11-982e-743fdadc609f", -- Bearing SMG
	"5cc30487-12cf-4991-832d-76877be93139", -- Bearing Rounds
}

local function exists( uid )
	return sm.shape.uuidExists( uid ) or sm.tool.uuidExists( uid )
end

-- Adds our recipe set to g_craftingRecipeSets (as vanilla's LoadCraftingRecipes would).
function RpgCrafting.addRecipeSet()
	if type( g_craftingRecipeSets ) ~= "table" or g_craftingRecipeSets[RpgCrafting.SET] then
		return false
	end
	local ok, json = pcall( sm.json.open, RpgCrafting.PATH )
	if not ok or type( json ) ~= "table" then
		print( TAG, "craftbot recipes: could not read", RpgCrafting.PATH )
		return false
	end
	local recipes, byIndex = {}, {}
	for _, recipe in ipairs( json ) do
		local valid = exists( sm.uuid.new( recipe.itemId ) )
		recipe.craftTime = math.ceil( recipe.craftTime )
		for _, ingredient in ipairs( recipe.ingredientList ) do
			ingredient.itemId = sm.uuid.new( ingredient.itemId )
			valid = valid and exists( ingredient.itemId )
		end
		if valid then
			recipes[recipe.itemId] = recipe
			byIndex[#byIndex + 1] = recipe
		end
	end
	g_craftingRecipeSets[RpgCrafting.SET] = { path = RpgCrafting.GUI_PATH, recipes = recipes, recipesByIndex = byIndex }
	print( TAG, "craftbot recipes loaded:", #byIndex )
	return true
end

-- A craftbot's recipe-set list (shared by every craftbot level) gets our set, once.
function RpgCrafting.addToCrafter( crafterSelf )
	local def = type( crafterSelf ) == "table" and crafterSelf.crafter
	local sets = type( def ) == "table" and def.recipeSets
	if type( sets ) ~= "table" or type( g_craftingRecipeSets ) ~= "table" or not g_craftingRecipeSets[RpgCrafting.SET] then
		return false
	end
	local isCraftbot = false
	for _, set in ipairs( sets ) do
		if set.name == RpgCrafting.SET then
			return false
		end
		isCraftbot = isCraftbot or set.name == "craftbot_core"
	end
	if not isCraftbot then
		return false
	end
	sets[#sets + 1] = { name = RpgCrafting.SET }
	print( TAG, "craftbot recipes added to the craftbot list" )
	return true
end

local function beforeUse( original )
	return function( self, ... )
		pcall( RpgCrafting.addToCrafter, self )
		return original( self, ... )
	end
end
RpgCrafting.CRAFTER_METHODS = { "cl_updateRecipeGrid", "getRecipeByUuid", "getRecipeByIndex" }
-- class( Crafter ) copies Crafter's methods, so the real craftbot (Craftbot, from
-- Crafter.lua) needs its own hooks; addToCrafter only adds the set to craftbot lists.
RpgCrafting.CRAFTER_CLASSES = { "Crafter", "Craftbot", "PortableCraftbot" }

local function wrap( cls, method, make )
	if type( cls ) ~= "table" or type( cls[method] ) ~= "function" then
		return false
	end
	local hookKey, origKey, verKey = "rpg_c_" .. method .. "Hook", "rpg_c_" .. method .. "Original", "rpg_c_" .. method .. "Version"
	local original = cls[method]
	if original == cls[hookKey] then
		if cls[verKey] == RpgCrafting.VERSION then
			return false
		end
		original = cls[origKey]
		if type( original ) ~= "function" then
			return false
		end
	end
	local hook = make( original )
	cls[origKey] = original
	cls[hookKey] = hook
	cls[verKey] = RpgCrafting.VERSION
	cls[method] = hook
	return true
end

-- Server: the start recipes (RpgConfig.START_RECIPES) are unlocked silently once the
-- recipe manager is up. The level blueprints (RpgConfig.LEVEL_REWARDS) are unlocked by
-- RpgPlayer when a player reaches the level. Worlds from before 2026-12-21 had every
-- recipe unlocked at start: those blueprints are locked again once (players already past
-- the level unlock them again within a second).
RpgCrafting.MIGRATION_KEY = "rpgBlueprintsV1"
function RpgCrafting.unlock()
	if RpgCrafting.unlocked or type( RecipeManager ) ~= "table" or g_recipeManager == nil then
		return false
	end
	local ok, err = pcall( function()
		local sv = g_recipeManager.sv
		if type( sv ) == "table" and type( sv.saved ) == "table" and type( sv.saved.unlockedRecipes ) == "table"
			and not sv.saved[RpgCrafting.MIGRATION_KEY] then
			for _, reward in ipairs( RpgConfig.LEVEL_REWARDS ) do
				sv.saved.unlockedRecipes[reward.uuid] = nil
			end
			sv.saved[RpgCrafting.MIGRATION_KEY] = true
			sv.dirty = true
			print( TAG, "blueprints: level-locked recipes locked again (one-time)" )
		end
	end )
	if not ok then
		print( TAG, "blueprints: migration failed:", err )
	end
	for _, id in ipairs( RpgConfig.START_RECIPES ) do
		if not RecipeManager.Sv_IsUnlocked( id ) then
			RecipeManager.Sv_UnlockRecipe( id, true )
		end
	end
	RpgCrafting.unlocked = true
	print( TAG, "craftbot start recipes unlocked:", #RpgConfig.START_RECIPES )
	return true
end

-- Server: unlocks one blueprint (silently: the player gets our banner). True if newly.
function RpgCrafting.unlockBlueprint( id )
	if type( RecipeManager ) ~= "table" or g_recipeManager == nil or type( id ) ~= "string" then
		return false
	end
	if RecipeManager.Sv_IsUnlocked( id ) then
		return false
	end
	RecipeManager.Sv_UnlockRecipe( id, true )
	print( TAG, "blueprint unlocked:", id )
	return true
end

-- Both sides: keep the set loaded and the craftbot hooks in place.
function RpgCrafting.ensure()
	RpgCrafting.addRecipeSet()
	local hooked = nil
	for _, className in ipairs( RpgCrafting.CRAFTER_CLASSES ) do
		for _, method in ipairs( RpgCrafting.CRAFTER_METHODS ) do
			if wrap( _G[className], method, beforeUse ) then
				hooked = hooked or {}
				hooked[#hooked + 1] = className .. "." .. method
			end
		end
	end
	if hooked then
		print( TAG, "craftbot recipe hooks:", table.concat( hooked, ", " ) )
	end
end
