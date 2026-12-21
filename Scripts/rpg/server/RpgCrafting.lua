-- RpgCrafting.lua
-- Craftbot recipes for the mod's own items (Big Fuel Tank, Shock Net Launcher, Thunder
-- Cleaver), in CraftingRecipes/rpg_craftbot.json.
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
RpgCrafting.VERSION = 1
RpgCrafting.SET = "rpg_craftbot"
RpgCrafting.PATH = "$CONTENT_DATA/CraftingRecipes/rpg_craftbot.json"
RpgCrafting.ITEMS = {
	"dd441fa0-65c8-4e1c-a06b-fff74bc61d03", -- Big Fuel Tank
	"bb43c76b-4273-4da7-acfa-aee0a7ccb14b", -- Shock Net Launcher
	"40436bdb-695f-4c7a-b53a-912ba4ba1aae", -- Thunder Cleaver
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
	g_craftingRecipeSets[RpgCrafting.SET] = { path = RpgCrafting.PATH, recipes = recipes, recipesByIndex = byIndex }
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
	return true
end

local function beforeUse( original )
	return function( self, ... )
		pcall( RpgCrafting.addToCrafter, self )
		return original( self, ... )
	end
end
RpgCrafting.CRAFTER_METHODS = { "cl_updateRecipeGrid", "getRecipeByUuid", "getRecipeByIndex" }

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

-- Server: unlock our recipes (silently) once the recipe manager is up.
function RpgCrafting.unlock()
	if RpgCrafting.unlocked or type( RecipeManager ) ~= "table" or g_recipeManager == nil then
		return false
	end
	for _, id in ipairs( RpgCrafting.ITEMS ) do
		if not RecipeManager.Sv_IsUnlocked( id ) then
			RecipeManager.Sv_UnlockRecipe( id, true )
		end
	end
	RpgCrafting.unlocked = true
	print( TAG, "craftbot recipes unlocked:", #RpgCrafting.ITEMS )
	return true
end

-- Both sides: keep the set loaded and the craftbot hooks in place.
function RpgCrafting.ensure()
	RpgCrafting.addRecipeSet()
	local any = false
	for _, method in ipairs( RpgCrafting.CRAFTER_METHODS ) do
		any = wrap( Crafter, method, beforeUse ) or any
	end
	if any then
		print( TAG, "craftbot recipe hooks installed" )
	end
end
