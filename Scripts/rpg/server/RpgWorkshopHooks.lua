-- RpgWorkshopHooks.lua
-- The Mechanic tree's workshop skills, which live in vanilla scripts.
--
--   Thrifty Crafting : a player's craft (Crafter.sv_craft) is charged from a copy of the
--                      recipe with fewer of each ingredient, rounded at random so the
--                      average saving is exact even for 1 or 2 of an item. The craftbot's
--                      list still shows vanilla's numbers.
--   Quick Hands      : refining by hand (HarvestCore) is timed on the refining player's
--                      own client, so its clock runs faster there (client half).
--   Careful Cuts     : when HarvestCore.sv_refine pays out, the player gets extra output.
--   Refinery Tuning  : a refinery bot's production clock runs faster.
--   Refinery Yield   : when a refinery bot finishes, extra output goes where vanilla's
--                      went (pipe container first, then its own output slot).
--
-- Refinery bots belong to nobody, so the two bot skills use the best rank among
-- players within WORKSHOP_RANGE of the bot.
--
-- Same install pattern as the other hooks: ensure() every tick, plain indexing only.

RpgWorkshopHooks = RpgWorkshopHooks or {}

local TAG = "[RPG]"
RpgWorkshopHooks.VERSION = 1

RpgWorkshopHooks.CRAFTER_CLASSES = { "Crafter", "Workbench", "Dispenser", "Craftbot", "PortableCraftbot", "MininghubDispenser", "Cookbot" }
RpgWorkshopHooks.REFINERY_CLASSES = { "Refinery" }
RpgWorkshopHooks.HAND_CLASSES = { "HarvestCore" }
RpgWorkshopHooks.NEARBY_REFRESH_TICKS = 40

-- Refinery recipes (vanilla's table is local to Refinery.lua): harvest item -> output.
local RECIPES = {
	{ input = "obj_harvest_wood",   output = "blk_scrapwood",  quantity = 20 },
	{ input = "obj_harvest_wood2",  output = "blk_scrapwood",  quantity = 40 },
	{ input = "obj_harvest_metal",  output = "blk_scrapmetal", quantity = 20 },
	{ input = "obj_harvest_metal2", output = "blk_metal1",     quantity = 20 },
	{ input = "obj_harvest_stone",  output = "blk_scrapstone", quantity = 20 },
}
local recipeMap = nil
-- refining by hand (HarvestCore's MultitoolRecipes): the same, plus blue crystal
local HAND_RECIPES = {
	{ input = "obj_harvest_wood",    output = "blk_scrapwood",   quantity = 20 },
	{ input = "obj_harvest_wood2",   output = "blk_scrapwood",   quantity = 40 },
	{ input = "obj_harvest_metal",   output = "blk_scrapmetal",  quantity = 20 },
	{ input = "obj_harvest_metal2",  output = "blk_metal1",      quantity = 20 },
	{ input = "obj_harvest_stone",   output = "blk_scrapstone",  quantity = 20 },
	{ input = "obj_harvest_crystal", output = "blk_mineralblue", quantity = 20 },
}
local handMap = nil

local function buildMap( list )
	local map = {}
	for _, r in ipairs( list ) do
		local input, output = ITEMS[r.input], ITEMS[r.output]
		if input ~= nil and output ~= nil then
			map[tostring( input )] = { output = output, quantity = r.quantity }
		end
	end
	return map
end

function RpgWorkshopHooks.recipeFor( inputUuid )
	if recipeMap == nil then
		if type( ITEMS ) ~= "table" then
			return nil
		end
		recipeMap = buildMap( RECIPES )
	end
	return inputUuid ~= nil and recipeMap[tostring( inputUuid )] or nil
end
function RpgWorkshopHooks.handRecipeFor( inputUuid )
	if handMap == nil then
		if type( ITEMS ) ~= "table" then
			return nil
		end
		handMap = buildMap( HAND_RECIPES )
	end
	return inputUuid ~= nil and handMap[tostring( inputUuid )] or nil
end
function RpgWorkshopHooks.resetRecipes() recipeMap, handMap = nil, nil end

function RpgWorkshopHooks.isPlayer( x )
	return type( x ) == "Player"
end
function RpgWorkshopHooks.random() return math.random() end
function RpgWorkshopHooks.distance( a, b ) return ( a - b ):length() end

local function modsOf( player )
	if player == nil then
		return nil
	end
	local ok, data = pcall( function() return player.publicData end )
	local rpg = ok and type( data ) == "table" and data.rpg or nil
	return type( rpg ) == "table" and type( rpg.mods ) == "table" and rpg.mods or nil
end

-- floor( amount ), plus one more with chance equal to the fraction.
function RpgWorkshopHooks.roll( amount )
	if type( amount ) ~= "number" or amount <= 0 then
		return 0
	end
	local whole = math.floor( amount )
	if RpgWorkshopHooks.random() < amount - whole then
		whole = whole + 1
	end
	return whole
end

local function wrap( cls, method, make )
	if type( cls ) ~= "table" or type( cls[method] ) ~= "function" then
		return false
	end
	local hookKey, origKey, verKey = "rpg_w_" .. method .. "Hook", "rpg_w_" .. method .. "Original", "rpg_w_" .. method .. "Version"
	local original = cls[method]
	if original == cls[hookKey] then
		if cls[verKey] == RpgWorkshopHooks.VERSION then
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
	cls[verKey] = RpgWorkshopHooks.VERSION
	cls[method] = hook
	return true
end

-- Thrifty Crafting ----------------------------------------------------------------------

-- What one ingredient costs with discount (0..1): quantity x (1 - discount), the fraction
-- paid as one more item with that chance (RpgWorkshopHooks.roll). Rounding to the nearest
-- (until 2026-12-21, never below 1) meant 1 of an item never got cheaper and 2 only at
-- 25%+; now 1 at 30% is free 3 crafts in 10, and 2 averages 1.4. 10 at 30% -> 7.
-- (An ingredient that comes to 0 is skipped by vanilla's sv_craft.)
function RpgWorkshopHooks.discountedCost( quantity, discount )
	quantity = tonumber( quantity ) or 0
	if quantity <= 0 or type( discount ) ~= "number" or discount <= 0 then
		return quantity
	end
	return RpgWorkshopHooks.roll( quantity * ( 1 - math.min( discount, 0.9 ) ) )
end

-- A copy of recipe with cheaper ingredients, or nil if nothing changes.
function RpgWorkshopHooks.discountedRecipe( recipe, discount )
	if type( recipe ) ~= "table" or type( recipe.ingredientList ) ~= "table" or type( discount ) ~= "number" or discount <= 0 then
		return nil
	end
	local changed = false
	local list = {}
	for i, ingredient in ipairs( recipe.ingredientList ) do
		local copy = {}
		for k, v in pairs( ingredient ) do copy[k] = v end
		copy.quantity = RpgWorkshopHooks.discountedCost( ingredient.quantity, discount )
		changed = changed or copy.quantity ~= ingredient.quantity
		list[i] = copy
	end
	if not changed then
		return nil
	end
	local out = {}
	for k, v in pairs( recipe ) do out[k] = v end
	out.ingredientList = list
	return out
end

local function crafterCraft( original )
	return function( self, params, player, ... )
		if RpgWorkshopHooks.isPlayer( player ) and type( params ) == "table" then
			local mods = modsOf( player )
			local cheaper = mods and RpgWorkshopHooks.discountedRecipe( params.recipe, mods.craftDiscount )
			if cheaper then
				local p = {}
				for k, v in pairs( params ) do p[k] = v end
				p.recipe = cheaper
				return original( self, p, player, ... )
			end
		end
		return original( self, params, player, ... )
	end
end

-- Quick Hands / Careful Cuts (refining by hand) --------------------------------------------

-- Client: the local player's skill ranks, set from the RPG snapshot.
RpgWorkshopHooks.clientSkills = RpgWorkshopHooks.clientSkills or {}
function RpgWorkshopHooks.clientHandSpeed()
	local rank = RpgWorkshopHooks.clientSkills.quickHands or 0
	return 1 + ( RpgConfig.skillValue( "quickHands", rank ) or 0 )
end

local function handUpdate( original )
	return function( self, dt, ... )
		if self.c_refining == true and type( dt ) == "number" then
			dt = dt * RpgWorkshopHooks.clientHandSpeed()
		end
		return original( self, dt, ... )
	end
end

-- Server: extra output for the player who refined. data is vanilla's payload (the player);
-- only that player's own request counts.
local function handRefine( original )
	return function( self, data, sender, ... )
		local player = data
		if not RpgWorkshopHooks.isPlayer( player ) or ( sender ~= nil and sender ~= player ) then
			return original( self, data, sender, ... )
		end
		local mods = modsOf( player )
		local yield = mods and tonumber( mods.handRefineYield ) or 0
		local recipe, inventory, before
		if yield > 0 then
			pcall( function()
				recipe = RpgWorkshopHooks.handRecipeFor( self.shape.shapeUuid )
				inventory = player:getInventory()
				before = recipe and sm.container.totalQuantity( inventory, recipe.output ) or nil
			end )
		end
		local results = { original( self, data, sender, ... ) }
		if recipe and type( before ) == "number" then
			pcall( function()
				if sm.container.totalQuantity( inventory, recipe.output ) > before then -- vanilla paid out
					local extra = RpgWorkshopHooks.roll( recipe.quantity * yield )
					if extra > 0 then
						sm.container.beginTransaction()
						sm.container.collect( inventory, recipe.output, extra, false )
						sm.container.endTransaction()
					end
				end
			end )
		end
		return unpack( results )
	end
end

-- Refinery Tuning / Refinery Yield (refinery bot) -----------------------------------------------------------

-- Best refinery skills among players near position: speed multiplier, yield share.
function RpgWorkshopHooks.nearbyBonus( position )
	local speed, yield = 1, 0
	pcall( function()
		for _, player in ipairs( sm.player.getAllPlayers() ) do
			local mods = modsOf( player )
			local character = player.character
			if mods and character and sm.exists( character )
				and RpgWorkshopHooks.distance( character.worldPosition, position ) <= RpgConfig.WORKSHOP_RANGE then
				speed = math.max( speed, tonumber( mods.refineSpeedMult ) or 1 )
				yield = math.max( yield, tonumber( mods.refineYield ) or 0 )
			end
		end
	end )
	return speed, yield
end

local function refineryBonus( self, sv )
	local cache = sv.rpgWorkshop
	if type( cache ) ~= "table" or cache.wait <= 0 then
		local speed, yield = 1, 0
		pcall( function() speed, yield = RpgWorkshopHooks.nearbyBonus( self.shape.worldPosition ) end )
		cache = { wait = RpgWorkshopHooks.NEARBY_REFRESH_TICKS, speed = speed, yield = yield }
		sv.rpgWorkshop = cache
	end
	cache.wait = cache.wait - 1
	return cache.speed, cache.yield
end

-- Puts count of item where the refinery's own output would go. Returns how many fit.
function RpgWorkshopHooks.giveOutput( self, item, count )
	local given = 0
	pcall( function()
		sm.container.beginTransaction()
		local own = self:getOutputContainer()
		local remaining = count
		for _ = 1, 8 do
			if remaining <= 0 then
				break
			end
			local pipeShape = sm.pipeGraph.getContainerShapeToCollectTo( self.shape, { item }, { 1 } )
			local container = pipeShape and pipeShape:getInteractable():getContainer( 0 ) or own
			local got = sm.container.collect( container, item, remaining, false )
			if got == 0 and container ~= own then
				got = sm.container.collect( own, item, remaining, false )
			end
			if got == 0 then
				break
			end
			remaining = remaining - got
		end
		if sm.container.endTransaction() then
			given = count - remaining
		end
	end )
	return given
end

local function refineryUpdate( original )
	return function( self, dt, ... )
		local sv = self.sv
		if type( sv ) ~= "table" or not sv.isProducing or type( dt ) ~= "number" then
			return original( self, dt, ... )
		end
		local input, inputUuid, recipe, before
		pcall( function()
			input = self:getInputContainer()
			inputUuid = sm.container.itemUuid( input )[1]
			recipe = RpgWorkshopHooks.recipeFor( inputUuid )
			before = recipe and sm.container.totalQuantity( input, inputUuid ) or nil
		end )
		if not recipe or type( before ) ~= "number" then
			return original( self, dt, ... )
		end
		local speed, yield = refineryBonus( self, sv )
		local results = { original( self, dt * speed, ... ) }
		if yield > 0 and not sv.isProducing then
			local after
			pcall( function() after = sm.container.totalQuantity( input, inputUuid ) end )
			if type( after ) == "number" and after < before then -- a harvest item was refined
				local extra = RpgWorkshopHooks.roll( recipe.quantity * yield )
				if extra > 0 then
					RpgWorkshopHooks.giveOutput( self, recipe.output, extra )
				end
			end
		end
		return unpack( results )
	end
end

function RpgWorkshopHooks.ensure()
	local hooked = nil
	local function note( ok, name )
		if ok then
			hooked = hooked or {}
			hooked[#hooked + 1] = name
		end
	end
	for _, className in ipairs( RpgWorkshopHooks.CRAFTER_CLASSES ) do
		note( wrap( _G[className], "sv_craft", crafterCraft ), className .. ".sv_craft" )
	end
	for _, className in ipairs( RpgWorkshopHooks.REFINERY_CLASSES ) do
		note( wrap( _G[className], "server_onFixedUpdate", refineryUpdate ), className .. ".server_onFixedUpdate" )
	end
	for _, className in ipairs( RpgWorkshopHooks.HAND_CLASSES ) do
		note( wrap( _G[className], "sv_refine", handRefine ), className .. ".sv_refine" )
	end
	if hooked then
		table.sort( hooked )
		print( TAG, "workshop hooks:", table.concat( hooked, ", " ) )
	end
	return hooked
end

-- Client half: called from the local player's client_onUpdate.
function RpgWorkshopHooks.ensureClient()
	local hooked = nil
	for _, className in ipairs( RpgWorkshopHooks.HAND_CLASSES ) do
		if wrap( _G[className], "client_onUpdate", handUpdate ) then
			hooked = hooked or {}
			hooked[#hooked + 1] = className .. ".client_onUpdate"
		end
	end
	if hooked then
		print( TAG, "workshop client hooks:", table.concat( hooked, ", " ) )
	end
	return hooked
end
