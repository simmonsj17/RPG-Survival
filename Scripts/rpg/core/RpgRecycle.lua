-- RpgRecycle.lua
-- The Recycler's rules (the part is Scripts/rpg/parts/RpgRecycler.lua). Pure Lua: no sm.*.
--
--   * What an item recycles into comes from the crafting recipes the game has loaded
--     (g_craftingRecipeSets): our own set first, then the craftbot sets, the workbench and
--     the portable craftbot. Items with no such recipe (refined resources, food, outfits,
--     trader goods) are not accepted.
--   * One item returns rate x (each ingredient / items the recipe makes). Fractions are not
--     rounded away: they build up per ingredient as credit in the recycler and pay out as
--     whole items once they reach 1, so 75% is exact over time.
--   * rate = RECYCLER.returnRate (75%) x (1 - the best Thrifty Crafting discount among the
--     players in the world). Without that, crafting at 30% off and recycling at 75% would
--     make resources out of nothing; with it, the Recycler gives back 75% of what crafting
--     the item costs the thriftiest player.

RpgRecycle = RpgRecycle or {}

local EPS = 1e-6

local function cfg() return RpgConfig.RECYCLER end

-- Recipe sets to search, in order: the names listed in RECYCLER.sets, with "craftbot_*"
-- standing for every loaded set whose name starts with craftbot_ (sorted, so it's stable).
function RpgRecycle.setOrder( recipeSets )
	local order = {}
	if type( recipeSets ) ~= "table" then
		return order
	end
	for _, name in ipairs( cfg().sets ) do
		if name == "craftbot_*" then
			local names = {}
			for setName in pairs( recipeSets ) do
				if type( setName ) == "string" and setName:match( "^craftbot_" ) then
					names[#names + 1] = setName
				end
			end
			table.sort( names )
			for _, n in ipairs( names ) do order[#order + 1] = n end
		elseif recipeSets[name] then
			order[#order + 1] = name
		end
	end
	return order
end

-- itemId (string) -> { quantity, craftTime, ingredients = { { uuid = string, quantity } } }
-- for every item the Recycler accepts. The first recipe found for an item wins.
function RpgRecycle.buildIndex( recipeSets )
	local index, count = {}, 0
	local excluded = {}
	for _, id in ipairs( cfg().exclude or {} ) do excluded[id] = true end
	for _, name in ipairs( RpgRecycle.setOrder( recipeSets ) ) do
		local set = recipeSets[name]
		local list = type( set ) == "table" and set.recipesByIndex
		if type( list ) == "table" then
			for _, recipe in ipairs( list ) do
				local id = recipe.itemId and tostring( recipe.itemId )
				local made = tonumber( recipe.quantity ) or 1
				if id and not index[id] and not excluded[id] and made >= 1 and type( recipe.ingredientList ) == "table" then
					-- a recipe that uses one of its own item (Ember: 50 scrap wood + 1 ember makes
					-- 5) counts what it adds: 4 ember for 50 scrap wood
					local ingredients, selfUsed = {}, 0
					for _, ing in ipairs( recipe.ingredientList ) do
						local u, q = tostring( ing.itemId ), tonumber( ing.quantity ) or 0
						if u == id then
							selfUsed = selfUsed + q
						elseif q > 0 then
							ingredients[#ingredients + 1] = { uuid = u, quantity = q }
						end
					end
					local net = made - selfUsed
					if #ingredients > 0 and net >= 1 then
						index[id] = { quantity = net, craftTime = tonumber( recipe.craftTime ) or 0, ingredients = ingredients }
						count = count + 1
					end
				end
			end
		end
	end
	count = count + RpgRecycle.addUpgrades( index, RpgUpgrades and RpgUpgrades.chains, RpgUpgrades and RpgUpgrades.kit, excluded )
	return index, count
end

-- Upgraded parts (sport suspension level 2+, engines, seats, drills...) have no recipe:
-- each level is the one below plus Component Kits at the Tinker. Their entry is the level
-- below's recipe plus those kits (per crafted batch, so the quantities stay whole).
-- Returns how many entries it added.
function RpgRecycle.addUpgrades( index, chains, kit, excluded )
	if type( chains ) ~= "table" or not kit then
		return 0
	end
	excluded = excluded or {}
	local added, progress = 0, true
	while progress do
		progress = false
		for _, step in ipairs( chains ) do
			local base, id, cost = index[step.from], step.to, tonumber( step.cost ) or 0
			if base and id and not index[id] and not excluded[id] and cost > 0 then
				local ingredients, hasKit = {}, false
				for i, ing in ipairs( base.ingredients ) do
					local q = ing.quantity
					if ing.uuid == kit then
						q, hasKit = q + cost * base.quantity, true
					end
					ingredients[i] = { uuid = ing.uuid, quantity = q }
				end
				if not hasKit then
					ingredients[#ingredients + 1] = { uuid = kit, quantity = cost * base.quantity }
				end
				index[id] = { quantity = base.quantity, craftTime = base.craftTime, ingredients = ingredients, upgradeOf = step.from }
				added, progress = added + 1, true
			end
		end
	end
	return added
end

-- Share of the crafting cost an item returns, given every player's craft discount.
function RpgRecycle.rate( discounts )
	local best = 0
	for _, d in ipairs( discounts or {} ) do
		d = tonumber( d )
		if d and d == d and d > best then best = d end
	end
	return cfg().returnRate * ( 1 - math.min( best, 0.9 ) )
end

-- Seconds to recycle one item: a share of its crafting time, within limits.
function RpgRecycle.itemTime( entry )
	local c = cfg()
	local t = ( entry.craftTime or 0 ) / ( entry.quantity or 1 ) * c.timeFactor
	return math.max( c.minTime, math.min( c.maxTime, t ) )
end

-- Recycling one item: the whole items to give ({ { uuid, quantity } }) and the credit
-- table after it (a new table; credit is only kept once the items are actually given).
function RpgRecycle.yield( entry, rate, credit )
	local out, nextCredit = {}, {}
	for u, v in pairs( credit or {} ) do nextCredit[u] = v end
	for _, ing in ipairs( entry.ingredients ) do
		local amount = ( nextCredit[ing.uuid] or 0 ) + ing.quantity / entry.quantity * rate
		local whole = math.floor( amount + EPS )
		local rest = amount - whole
		nextCredit[ing.uuid] = rest > EPS and rest or nil
		if whole > 0 then
			out[#out + 1] = { uuid = ing.uuid, quantity = whole }
		end
	end
	return out, nextCredit
end

-- A credit table from storage, keeping only sane entries.
function RpgRecycle.cleanCredit( saved )
	local credit = {}
	if type( saved ) == "table" then
		for u, v in pairs( saved ) do
			v = tonumber( v )
			if type( u ) == "string" and v and v == v and v > 0 and v < 1 then
				credit[u] = v
			end
		end
	end
	return credit
end

-- Roller speed (0..1) after dt: up towards 1 while working, down to 0 when not.
function RpgRecycle.spinStep( speed, working, dt )
	speed = tonumber( speed ) or 0
	local step = cfg().spinRamp * ( tonumber( dt ) or 0 )
	if working then
		return math.min( 1, speed + step )
	end
	return math.max( 0, speed - step )
end

-- The input window's title: what it's doing.
function RpgRecycle.titleText( state, itemName, progress )
	if state == "working" then
		return string.format( "RECYCLING %s %d%%", string.upper( itemName or "item" ),
			math.floor( math.max( 0, math.min( 1, progress or 0 ) ) * 100 ) )
	elseif state == "full" then
		return "CHEST FULL"
	elseif state == "nochest" then
		return "CONNECT A CHEST TO THE PIPE PORT"
	end
	return "RECYCLER INPUT"
end
