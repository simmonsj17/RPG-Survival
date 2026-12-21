-- RpgEnemyHooks.lua
-- Server side: gives robots a level (from the zone they are in) and sometimes an elite
-- rank, once per robot, and keeps it across reloads.
--
-- Hook: each robot class's server_onFixedUpdate. The first update of a robot that has
-- no rpgEnemy record in its saved table rolls one; later updates (and reloads) only
-- re-apply the runtime parts (tint, publicData, game registry). Hooking the update
-- rather than server_onCreate also covers robots created before the hook was in place.
--
-- Per robot (self.saved.rpgEnemy = { level, rank, minion }):
--   * saved.stats hp/maxhp scaled once, when rolled
--   * unit.publicData.rpg = { level, rank, damageMult }: the player script scales the
--     robot's hits on players with damageMult
--   * self.rpgUnitInfo = { level, rank }: kill XP multiplier (RpgKillHooks)
--   * elites: character tinted; minions spawned next to it when first rolled
--   * the game script is told (sv_e_rpgEnemyInfo) so clients can show "Elite Lv 14 Haybot"
--
-- Raid robots, quest/arena robots (deathEvent), minions and POI extras never roll elite.
--
-- POI density: a robot that first spawns at an overworld POI brings POI_EXTRAS more of
-- its kind (params.rpgExtra), capped per cell (RpgEnemyHooks.extras, runtime only;
-- extras re-register on reload from their saved record).
--
-- Warehouses: interiors are separate worlds, so the outside biome is recorded on the
-- vanilla warehouse record (rpgBiomeLevel, saved with it) when WarehouseManager creates
-- or finds it; the cell tags it is given are the overworld's. Fallback: the tags of the
-- warehouse's zero cell.

RpgEnemyHooks = RpgEnemyHooks or {}

local TAG = "[RPG]"
RpgEnemyHooks.VERSION = 3
RpgEnemyHooks.extras = RpgEnemyHooks.extras or {} -- cellKey -> { live = { character, ... }, pending = n }
RpgEnemyHooks.warehouseNoted = RpgEnemyHooks.warehouseNoted or {}

function RpgEnemyHooks.random() return math.random() end

-- Outside biome level of the warehouse a warehouse world belongs to, or nil.
function RpgEnemyHooks.warehouseBiomeLevel( world )
	local level, source = nil, nil
	pcall( function()
		local wh = WarehouseManager.Sv_GetWarehouseFromWorld( world )
		if type( wh ) ~= "table" then
			source = "no warehouse record"
			return
		end
		if type( wh.rpgBiomeLevel ) == "number" then
			level = wh.rpgBiomeLevel
			return
		end
		-- older warehouse: try the overworld tags of its zero cell
		local cell = wh.zeroCell or ( type( wh.exits ) == "table" and wh.exits[1] )
		if type( cell ) == "table" then
			local ok, tags = pcall( sm.cell.getTags, cell.x, cell.y )
			level = ok and RpgEnemies.biomeLevel( tags ) or nil
		end
		if level then
			wh.rpgBiomeLevel = level
			source = "zero cell tags"
		else
			source = "biome unknown"
		end
	end )
	local key = tostring( world and world.id )
	if source and not RpgEnemyHooks.warehouseNoted[key] then
		RpgEnemyHooks.warehouseNoted[key] = true
		print( TAG, "warehouse world", key, "outside level:", tostring( level ), "(" .. source .. ")" )
	end
	return level
end

-- Zone at a position: { worldType, warehouseFloor, outsideLevel, tags, poiType }.
function RpgEnemyHooks.zoneAt( character )
	local zone = {}
	pcall( function()
		local world = character:getWorld()
		local data = world.publicData
		if type( data ) == "table" then
			zone.worldType = data.type
			zone.warehouseFloor = data.level
		end
		if zone.worldType == "WarehouseWorld" then
			zone.outsideLevel = RpgEnemyHooks.warehouseBiomeLevel( world )
		end
		if zone.worldType == nil or zone.worldType == "Overworld" then
			local pos = character.worldPosition
			local cx, cy = math.floor( pos.x / 64 ), math.floor( pos.y / 64 )
			local ok, tags = pcall( sm.cell.getTags, cx, cy )
			zone.tags = ok and tags or nil
			if type( GetPoiTypeAtPosition ) == "function" then
				local okPoi, poi = pcall( GetPoiTypeAtPosition, world, pos )
				zone.poiType = okPoi and poi or nil
			end
		end
	end )
	return zone
end

local function colourOf( rank )
	local r = RpgConfig.ENEMY.RANKS[rank]
	return r and r.colour
end

-- Runtime parts, every load.
local function applyRuntime( self, className, record )
	self.rpgUnitInfo = { level = record.level, rank = record.rank }
	local scale = RpgEnemies.scaling( record.level, record.rank )
	pcall( function()
		local data = self.unit.publicData
		if type( data ) ~= "table" then
			data = {}
			self.unit.publicData = data
		end
		data.rpg = { level = record.level, rank = record.rank, damageMult = scale.damage }
	end )
	local colour = colourOf( record.rank )
	if colour then
		pcall( function() self.unit.character.color = sm.color.new( colour[1], colour[2], colour[3] ) end )
	end
	pcall( function()
		sm.event.sendToGame( "sv_e_rpgEnemyInfo", {
			id = self.unit.character.id, character = self.unit.character,
			className = className, level = record.level, rank = record.rank,
		} )
	end )
end

local function cellKeyOf( character )
	local key = nil
	pcall( function()
		local pos = character.worldPosition
		key = math.floor( pos.x / 64 ) .. "," .. math.floor( pos.y / 64 )
	end )
	return key
end

local function extrasAt( key )
	local e = RpgEnemyHooks.extras[key]
	if not e then
		e = { live = {}, pending = 0 }
		RpgEnemyHooks.extras[key] = e
	end
	local live = {}
	for _, c in ipairs( e.live ) do
		local ok, exists = pcall( sm.exists, c )
		if ok and exists then live[#live + 1] = c end
	end
	e.live = live
	return e
end

-- An extra's first update (or a reload): count it as alive in its POI cell.
local function registerExtra( self, record )
	if not record.extra or not record.cell then
		return
	end
	local e = extrasAt( record.cell )
	e.pending = math.max( 0, e.pending - ( self.rpgExtraPending and 1 or 0 ) )
	e.live[#e.live + 1] = self.unit.character
end

local function spawnPoiExtras( self, className, zone, special )
	local def = RpgEnemies.unitDef( className )
	local uuid = def and def.unit and _G[def.unit]
	local key = cellKeyOf( self.unit.character )
	if uuid == nil or key == nil then
		return 0
	end
	local e = extrasAt( key )
	local count = RpgEnemies.poiExtraCount( zone, special, #e.live + e.pending )
	local spawned = 0
	pcall( function()
		local pos = self.unit.character.worldPosition
		local spread = RpgConfig.ENEMY.POI_EXTRA_SPREAD
		for i = 1, count do
			local angle = RpgEnemyHooks.random() * 2 * math.pi
			local offset = sm.vec3.new( math.cos( angle ) * spread, math.sin( angle ) * spread, 0.5 )
			sm.unit.createUnit( uuid, pos + offset, angle, { rpgExtra = true, rpgCell = key } )
			e.pending = e.pending + 1
			spawned = spawned + 1
		end
	end )
	return spawned
end

-- A robot rolled under older level rules: new level for where it is now, same rank, HP
-- rescaled from the old level's multiplier to the new one.
local function relevel( self, saved, record )
	local oldScale = RpgEnemies.scaling( record.level, record.rank ).hp
	if not record.minion and not record.extra then
		local zoneLevel = RpgEnemies.zoneLevel( RpgEnemyHooks.zoneAt( self.unit.character ) )
		record.level = RpgEnemies.relevel( zoneLevel, record.rank, RpgEnemyHooks.random() )
	end
	local ratio = RpgEnemies.scaling( record.level, record.rank ).hp / oldScale
	if ratio ~= 1 and type( saved.stats.maxhp ) == "number" and type( saved.stats.hp ) == "number" then
		saved.stats.maxhp = math.max( 1, math.floor( saved.stats.maxhp * ratio + 0.5 ) )
		saved.stats.hp = math.max( 1, math.floor( saved.stats.hp * ratio + 0.5 ) )
	end
	record.rules = RpgConfig.ENEMY.LEVEL_RULES
	pcall( function() self.storage:save( saved ) end )
end

local function spawnMinions( self, className, record )
	local def = RpgEnemies.unitDef( className )
	local uuid = def and def.unit and _G[def.unit]
	local count = RpgEnemies.minionCount( record.rank )
	if uuid == nil or count <= 0 then
		return 0
	end
	local spawned = 0
	pcall( function()
		local character = self.unit.character
		local pos = character.worldPosition
		local spread = RpgConfig.ENEMY.MINION_SPREAD
		for i = 1, count do
			local angle = ( i / count ) * 2 * math.pi
			local offset = sm.vec3.new( math.cos( angle ) * spread, math.sin( angle ) * spread, 0.5 )
			sm.unit.createUnit( uuid, pos + offset, angle, { rpgMinion = true, rpgLevel = RpgEnemies.minionLevel( record.level ) } )
			spawned = spawned + 1
		end
	end )
	return spawned
end

-- Rolls (first time) or re-applies (reload) this robot's record.
function RpgEnemyHooks.assign( self, className )
	if self.rpgEnemyApplied then
		return false
	end
	local saved = self.saved
	if type( saved ) ~= "table" or type( saved.stats ) ~= "table" or not RpgEnemies.unitDef( className ) then
		self.rpgEnemyApplied = true
		return false
	end
	local okExists, exists = pcall( function() return sm.exists( self.unit ) and sm.exists( self.unit.character ) end )
	if not okExists or not exists then
		return false -- not ready yet; try next tick
	end
	self.rpgEnemyApplied = true
	local record = saved.rpgEnemy
	local fresh = type( record ) ~= "table" or type( record.level ) ~= "number"
	local zone, special = nil, false
	if not fresh and record.rules ~= RpgConfig.ENEMY.LEVEL_RULES then
		relevel( self, saved, record )
	end
	if fresh then
		local params = type( self.params ) == "table" and self.params or {}
		local minion = params.rpgMinion == true
		local extra = params.rpgExtra == true
		special = minion or extra or saved.raider ~= nil or params.deathEvent ~= nil or saved.deathEvent ~= nil
		local def = RpgEnemies.unitDef( className )
		if minion and type( params.rpgLevel ) == "number" then
			record = { level = params.rpgLevel, rank = "normal" }
		else
			zone = RpgEnemyHooks.zoneAt( self.unit.character )
			local zoneLevel = RpgEnemies.zoneLevel( zone )
			record = RpgEnemies.roll( zoneLevel, {
				spread = RpgEnemyHooks.random(), elite = RpgEnemyHooks.random(), champion = RpgEnemyHooks.random(),
			}, def.elite and not special )
			-- test switch (/rpgelite): force a rank on robots that could be elite
			local forced = RpgEnemyHooks.forceRank
			if forced and RpgConfig.ENEMY.RANKS[forced] and def.elite and not special and record.rank ~= forced then
				record = { level = math.min( RpgConfig.ENEMY.MAX_LEVEL, zoneLevel + RpgConfig.ENEMY.RANKS[forced].levelBonus ), rank = forced }
			elseif forced == "normal" and record.rank ~= "normal" then
				record = { level = zoneLevel, rank = "normal" }
			end
		end
		record.minion = minion or nil
		record.extra = extra or nil
		record.cell = extra and ( params.rpgCell or cellKeyOf( self.unit.character ) ) or nil
		record.rules = RpgConfig.ENEMY.LEVEL_RULES
		self.rpgExtraPending = extra
		local scale = RpgEnemies.scaling( record.level, record.rank )
		if type( saved.stats.maxhp ) == "number" and type( saved.stats.hp ) == "number" then
			saved.stats.maxhp = math.floor( saved.stats.maxhp * scale.hp + 0.5 )
			saved.stats.hp = math.floor( saved.stats.hp * scale.hp + 0.5 )
		end
		saved.rpgEnemy = record
		pcall( function() self.storage:save( saved ) end )
	end
	applyRuntime( self, className, record )
	registerExtra( self, record )
	if fresh and record.rank ~= "normal" then
		local n = spawnMinions( self, className, record )
		print( TAG, "enemy:", RpgEnemies.label( { className = className, level = record.level, rank = record.rank } ), "with", n, "minion(s)" )
	end
	if fresh and zone then
		spawnPoiExtras( self, className, zone, special )
	end
	return true
end

-- Tell the game script when a levelled robot's health changes (the target banner's
-- health bar). Checked every tick; sends only on a change.
function RpgEnemyHooks.reportHp( self )
	local stats = type( self.saved ) == "table" and self.saved.stats
	if type( stats ) ~= "table" or type( stats.hp ) ~= "number" or type( stats.maxhp ) ~= "number" then
		return false
	end
	if stats.hp == self.rpgHpSent and stats.maxhp == self.rpgMaxHpSent then
		return false
	end
	local okId, id = pcall( function() return self.unit.character.id end )
	if not okId or id == nil then
		return false
	end
	self.rpgHpSent, self.rpgMaxHpSent = stats.hp, stats.maxhp
	sm.event.sendToGame( "sv_e_rpgEnemyHp", { id = id, hp = stats.hp, maxhp = stats.maxhp } )
	return true
end

-- A levelled robot died: health 0 right away, so the banner drops at once. (Vanilla
-- destroys the unit in its death handler, so the per-tick report never sent the 0 and the
-- banner kept the last health for its 2.5 s linger.)
function RpgEnemyHooks.reportDeath( self )
	local okId, id = pcall( function() return self.unit.character.id end )
	if not okId or id == nil then
		return false
	end
	local maxhp = type( self.saved ) == "table" and type( self.saved.stats ) == "table" and self.saved.stats.maxhp
	if type( maxhp ) ~= "number" then
		return false
	end
	self.rpgHpSent, self.rpgMaxHpSent = 0, maxhp
	sm.event.sendToGame( "sv_e_rpgEnemyHp", { id = id, hp = 0, maxhp = maxhp } )
	return true
end

local function makeHook( className, original )
	return function( self, ... )
		local results = { original( self, ... ) }
		if self.rpgUnitInfo then
			local okHp, errHp = pcall( RpgEnemyHooks.reportHp, self )
			if not okHp and not self.rpgHpFailed then
				self.rpgHpFailed = true
				print( TAG, "enemy hp report failed:", className, tostring( errHp ) )
			end
		end
		if not self.rpgEnemyApplied then
			local ok, err = pcall( RpgEnemyHooks.assign, self, className )
			if not ok then
				self.rpgEnemyApplied = true
				print( TAG, "enemy assign failed:", className, tostring( err ) )
			end
		end
		return unpack( results )
	end
end

function RpgEnemyHooks.hookClass( className, cls )
	if type( cls ) ~= "table" or type( cls.server_onFixedUpdate ) ~= "function" then
		return false
	end
	local original = cls.server_onFixedUpdate
	if original == cls.rpg_enemyHook then
		if cls.rpg_enemyVersion == RpgEnemyHooks.VERSION then
			return false
		end
		original = cls.rpg_enemyOriginal
		if type( original ) ~= "function" then
			return false
		end
	end
	local hook = makeHook( className, original )
	cls.rpg_enemyOriginal = original
	cls.rpg_enemyHook = hook
	cls.rpg_enemyVersion = RpgEnemyHooks.VERSION
	cls.server_onFixedUpdate = hook
	return true
end

-- WarehouseManager.sv_createWarehouse( self, params ) creates or finds a warehouse when
-- someone rides its entrance elevator; params.cellTags are the overworld cell's tags.
function RpgEnemyHooks.recordWarehouseBiome( warehouse, cellTags )
	if type( warehouse ) ~= "table" or type( warehouse.rpgBiomeLevel ) == "number" then
		return false
	end
	local level = RpgEnemies.biomeLevel( cellTags )
	if not level then
		return false
	end
	warehouse.rpgBiomeLevel = level
	print( TAG, "warehouse", tostring( warehouse.index ), "outside level:", level )
	return true
end

function RpgEnemyHooks.hookWarehouses()
	local cls = WarehouseManager
	if type( cls ) ~= "table" or type( cls.sv_createWarehouse ) ~= "function" then
		return false
	end
	if cls.sv_createWarehouse == cls.rpg_warehouseHook and cls.rpg_warehouseVersion == RpgEnemyHooks.VERSION then
		return false
	end
	local original = cls.sv_createWarehouse == cls.rpg_warehouseHook and cls.rpg_warehouseOriginal or cls.sv_createWarehouse
	local hook = function( self, params, ... )
		local warehouse = original( self, params, ... )
		pcall( function()
			if RpgEnemyHooks.recordWarehouseBiome( warehouse, type( params ) == "table" and params.cellTags ) then
				self:sv_saveAndSynch()
			end
		end )
		return warehouse
	end
	cls.rpg_warehouseOriginal = original
	cls.rpg_warehouseHook = hook
	cls.rpg_warehouseVersion = RpgEnemyHooks.VERSION
	cls.sv_createWarehouse = hook
	print( TAG, "enemy levels: wrapped WarehouseManager.sv_createWarehouse" )
	return true
end

function RpgEnemyHooks.ensure()
	RpgEnemyHooks.hookWarehouses()
	local hooked = nil
	local names = {}
	for className in pairs( RpgConfig.ENEMY.UNITS ) do names[#names + 1] = className end
	table.sort( names )
	for _, className in ipairs( names ) do
		if RpgEnemyHooks.hookClass( className, _G[className] ) then
			hooked = hooked or {}
			hooked[#hooked + 1] = className
		end
	end
	if hooked then
		print( TAG, "enemy levels hooked:", table.concat( hooked, ", " ) )
	end
	return hooked
end
