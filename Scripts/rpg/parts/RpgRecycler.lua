-- RpgRecycler.lua
-- Recycler part (RpgConfig.RECYCLER, rules in RpgRecycle). Two containers: 0 = input
-- (only items with a crafting recipe fit, via the container filter), 1 = output. The server
-- recycles one input item at a time and puts what it returns in the output; the fraction of
-- an item it can't give yet is kept as credit (saved with the part).
--
-- Window: vanilla's chest window, the only kind whose grids hold items (a window from our
-- own layout drew no slots at all, 2026-12-22). E opens the input. The output has no
-- window: it goes down the vacuum pipe port on the right side into connected chests, and
-- with no chest connected the recycler waits (owner, 2026-12-22).

dofile( "$SURVIVAL_DATA/Scripts/game/util/pipes.lua" )

dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgConfig.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgUpgrades.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgRecycle.lua" )

RpgRecycler = class( nil )

local TAG = "[RPG]"
local RETRY_TICKS = 40 -- output full: try again this often

-- The recycle index, shared by every recycler; rebuilt when the game reloads its recipes
-- or our recipe set joins them.
local function recycleIndex()
	local sets = g_craftingRecipeSets
	if type( sets ) ~= "table" then
		return nil
	end
	local cache = RpgRecycle.cache
	local hasOurs = sets.rpg_craftbot ~= nil
	if not cache or cache.sets ~= sets or cache.hasOurs ~= hasOurs then
		local index, count = RpgRecycle.buildIndex( sets )
		cache = { sets = sets, hasOurs = hasOurs, index = index, count = count }
		RpgRecycle.cache = cache
		print( TAG, "recycler: items it can recycle:", count )
	end
	return cache.index, cache.count
end

local function craftDiscounts()
	local list = {}
	for _, player in ipairs( sm.player.getAllPlayers() ) do
		local ok, d = pcall( function()
			local data = player.publicData
			return data and data.rpg and data.rpg.mods and data.rpg.mods.craftDiscount
		end )
		if ok and type( d ) == "number" then
			list[#list + 1] = d
		end
	end
	return list
end

local function itemName( uuidString )
	if not uuidString then
		return nil
	end
	local ok, name = pcall( sm.shape.getShapeTitle, sm.uuid.new( uuidString ) )
	return ok and name or "item"
end

-- Server ------------------------------------------------------------------------------

function RpgRecycler.server_onCreate( self )
	local cfg = RpgConfig.RECYCLER
	local interactable = self.shape:getInteractable()
	local input = interactable:getContainer( 0 ) or interactable:addContainer( 0, cfg.inputSlots )
	-- container 1 was the output window before the pipe port; kept only on old placements
	-- (svDrainOld), and as the pipe definition's outputContainerIndex
	local output = interactable:getContainer( 1 ) or interactable:addContainer( 1, cfg.outputSlots )
	local saved = self.storage:load()
	self.sv = {
		input = input, output = output,
		credit = RpgRecycle.cleanCredit( type( saved ) == "table" and saved.credit ),
		job = nil, wait = 0, status = nil,
	}
	-- Anything goes in (owner, 2026-12-22). Recyclers placed before then had an input filter
	-- of every recyclable item, which in game let hardly anything in: clear it.
	pcall( function() input:setFilters( {} ) end )
	self:svSetStatus( "idle" )
end

function RpgRecycler.svSave( self )
	self.storage:save( { credit = self.sv.credit } )
end

function RpgRecycler.svSetStatus( self, state, uuidString, time )
	local rate = RpgRecycle.rate( craftDiscounts() )
	local s = self.sv.status
	if s and s.state == state and s.item == uuidString and s.rate == rate then
		return
	end
	self.sv.status = { state = state, item = uuidString, time = time, rate = rate }
	self.network:setClientData( self.sv.status )
end

-- Output goes down the vacuum pipe port (right side) into connected chests, like the
-- refinery's: each item to the first piped container with room for it. Call inside a
-- transaction; false if something doesn't fit. Returns the container shapes used.
function RpgRecycler.svDeliver( self, items )
	local targets = {}
	for _, item in ipairs( items ) do
		local remaining = item.quantity
		while remaining > 0 do
			local shape = sm.pipeGraph.getContainerShapeToCollectTo( self.shape, { item.uuid }, { 1 } )
			local container = shape and shape:getInteractable():getContainer( 0 )
			if not container then
				return false
			end
			local collected = sm.container.collect( container, item.uuid, remaining, false )
			if collected <= 0 then
				return false
			end
			remaining = remaining - collected
			targets[#targets + 1] = shape
		end
	end
	return true, targets
end

-- Moves items into the piped chests as one transaction; tells clients for the pipe effect.
function RpgRecycler.svSend( self, spendFrom, spendUuid, spendQuantity, items )
	sm.container.beginTransaction()
	if spendFrom then
		sm.container.spend( spendFrom, spendUuid, spendQuantity, true )
	end
	local ok, targets = self:svDeliver( items )
	if not ok then
		sm.container.abortTransaction()
		return false
	end
	if not sm.container.endTransaction() then
		return false
	end
	if #targets > 0 and #items > 0 then
		self.network:sendToClients( "cl_n_piped", { targets = targets, item = items[1].uuid } )
	end
	return true
end

-- Items with no crafting recipe (resources, food, ...) go straight down the pipe as they
-- are, so they never block the input.
function RpgRecycler.svPassThrough( self, item )
	return self:svSend( self.sv.input, item.uuid, item.quantity, { { uuid = item.uuid, quantity = item.quantity } } )
end

-- The first input item the recycler knows a recipe for; others pass through on the way.
function RpgRecycler.svNextJob( self, index )
	local input = self.sv.input
	for slot = 0, input:getSize() - 1 do
		local item = input:getItem( slot )
		if item and item.uuid and not item.uuid:isNil() and item.quantity > 0 then
			local id = tostring( item.uuid )
			local entry = index[id]
			if entry then
				return { id = id, uuid = item.uuid, entry = entry, time = RpgRecycle.itemTime( entry ), elapsed = 0 }
			end
			self:svPassThrough( item )
		end
	end
	return nil
end

-- Recyclers placed before the pipe port kept their output in a second container (no
-- window any more): it drains into the piped chests.
function RpgRecycler.svDrainOld( self )
	local old = self.sv.output
	if not old or not sm.exists( old ) or old:isEmpty() then
		return
	end
	for slot = 0, old:getSize() - 1 do
		local item = old:getItem( slot )
		if item and item.uuid and not item.uuid:isNil() and item.quantity > 0 then
			self:svSend( old, item.uuid, item.quantity, { { uuid = item.uuid, quantity = item.quantity } } )
			return
		end
	end
end

function RpgRecycler.server_onFixedUpdate( self, dt )
	local sv = self.sv
	if not sm.exists( sv.input ) then
		return
	end
	local index = recycleIndex()
	if not index then
		return
	end

	-- no chest on the pipe: nothing happens (checked every few ticks)
	sv.pipeCheck = ( sv.pipeCheck or 0 ) - 1
	if sv.pipeCheck <= 0 then
		sv.pipeCheck = 10
		sv.connected = #sm.pipeGraph.getOutputContainers( self.shape ) > 0
		if sv.connected then
			self:svDrainOld()
		end
	end
	if not sv.connected then
		self:svSetStatus( "nochest" )
		return
	end

	local job = sv.job
	if job and not sm.container.canSpend( sv.input, job.uuid, 1 ) then
		job = nil -- taken out
	end
	if not job then
		job = self:svNextJob( index )
		sv.job = job
		if not job then
			self:svSetStatus( "idle" )
			return
		end
	end

	job.elapsed = job.elapsed + dt
	if job.elapsed < job.time then
		self:svSetStatus( "working", job.id, job.time )
		return
	end
	if sv.wait > 0 then
		sv.wait = sv.wait - 1
		return
	end

	local out, credit = RpgRecycle.yield( job.entry, RpgRecycle.rate( craftDiscounts() ), sv.credit )
	local items = {}
	for i, item in ipairs( out ) do
		items[i] = { uuid = sm.uuid.new( item.uuid ), quantity = item.quantity }
	end
	if self:svSend( sv.input, job.uuid, 1, items ) then
		sv.credit = credit
		self:svSave()
		sv.job = nil
		self.network:sendToClients( "cl_n_recycled" )
	else
		sv.wait = RETRY_TICKS
		self:svSetStatus( "full", job.id, job.time )
	end
end

-- Client ------------------------------------------------------------------------------

local function vec( t ) return sm.vec3.new( t[1], t[2], t[3] ) end

-- Effects: the two shredder rollers (always shown, spun while working) and vanilla's
-- grinding, sparks and finish effects. Created once; a failure only loses the visuals.
function RpgRecycler.clCreateEffects( self )
	local cfg = RpgConfig.RECYCLER
	self.cl.rollers = {}
	for i, r in ipairs( cfg.rollers ) do
		local ok, effect = pcall( function()
			local e = sm.effect.createEffect( "ShapeRenderable", self.interactable )
			e:setParameter( "uuid", sm.uuid.new( r.uuid ) )
			e:setScale( sm.vec3.new( 0.25, 0.25, 0.25 ) ) -- the models are in blocks
			e:setOffsetPosition( vec( r.axis ) )
			e:start()
			return e
		end )
		if ok then
			self.cl.rollers[i] = { effect = effect, dir = r.dir }
		else
			print( TAG, "recycler: roller effect failed:", effect )
		end
	end
	local function make( name, pos, rot )
		local ok, e = pcall( function()
			local effect = sm.effect.createEffect( name, self.interactable )
			effect:setOffsetPosition( pos or vec( cfg.hopperCentre ) )
			if rot then
				effect:setOffsetRotation( rot )
			end
			return effect
		end )
		if not ok then
			print( TAG, "recycler: effect failed:", name, e )
		end
		return ok and e or nil
	end
	self.cl.spin, self.cl.angle, self.cl.sparkIn = 0, 0, 0
	self.cl.make = make
	local sawOk, sawErr = pcall( function() self:clMakeSaws() end )
	if not sawOk then
		print( TAG, "recycler: spark effects failed:", sawErr )
	end
	self.cl.finish = make( cfg.finishEffect )
	local ok, fx = pcall( function()
		local player = PipeEffectPlayer()
		player:onCreate()
		return player
	end )
	self.cl.pipeFx = ok and fx or nil
end

-- The saw's spinning sparks, three along the hopper between the rollers, turned to spin
-- the way the rollers do. Particle effects can't be resized from script (setScale did
-- nothing, 2026-12-22).
function RpgRecycler.clMakeSaws( self )
	local cfg = RpgConfig.RECYCLER
	for _, e in ipairs( self.cl.grind or {} ) do
		if sm.exists( e ) then
			e:stopImmediate()
			e:destroy()
		end
	end
	self.cl.grind = {}
	local turn = sm.quat.angleAxis( math.rad( cfg.sawTurn[4] ), sm.vec3.new( cfg.sawTurn[1], cfg.sawTurn[2], cfg.sawTurn[3] ) )
	for _, x in ipairs( cfg.sawX ) do
		local e = self.cl.make( cfg.grindEffect, sm.vec3.new( x, cfg.sawCentre[1], cfg.sawCentre[2] ), turn )
		if e then
			self.cl.grind[#self.cl.grind + 1] = e
		end
	end
end

function RpgRecycler.clDestroyEffects( self )
	if self.cl.pipeFx then
		self.cl.pipeFx:onDestroy()
		self.cl.pipeFx = nil
	end
	local list = { self.cl.finish }
	for _, e in ipairs( self.cl.grind or {} ) do list[#list + 1] = e end
	for _, r in ipairs( self.cl.rollers or {} ) do list[#list + 1] = r.effect end
	for _, e in ipairs( list ) do
		if e and sm.exists( e ) then
			e:stopImmediate()
			e:destroy()
		end
	end
	self.cl.rollers, self.cl.grind, self.cl.finish = nil, nil, nil
end

function RpgRecycler.client_onCreate( self )
	self.cl = { status = { state = "idle" }, elapsed = 0 }
	self:clCreateEffects()
end

function RpgRecycler.client_onDestroy( self )
	self:clDestroyEffects()
	if self.cl.gui and sm.exists( self.cl.gui ) then
		self.cl.gui:close()
		self.cl.gui:destroy()
	end
	self.cl.gui = nil
end

-- Rollers spin up while working and coast down after; the grinding and sparks loop
-- (vanilla's are one-shots, so they're restarted when they end) only while it works.
function RpgRecycler.clUpdateEffects( self, dt )
	if not self.cl.rollers then
		return
	end
	local working = self.cl.status.state == "working"
	self.cl.spin = RpgRecycle.spinStep( self.cl.spin, working, dt )
	if self.cl.spin > 0 then
		self.cl.angle = ( self.cl.angle + self.cl.spin * RpgConfig.RECYCLER.spinSpeed * dt ) % ( 2 * math.pi )
		local axis = sm.vec3.new( 1, 0, 0 )
		for _, r in ipairs( self.cl.rollers ) do
			if sm.exists( r.effect ) then
				r.effect:setOffsetRotation( sm.quat.angleAxis( self.cl.angle * r.dir, axis ) )
			end
		end
	end
	for _, e in ipairs( self.cl.grind or {} ) do
		if e and sm.exists( e ) then
			if working and not e:isPlaying() then
				e:start()
			elseif not working and e:isPlaying() then
				e:stop()
			end
		end
	end
	-- sparks: small one-shot bursts at random spots between the rollers
	if working then
		self.cl.sparkIn = self.cl.sparkIn - dt
		if self.cl.sparkIn <= 0 then
			local cfg = RpgConfig.RECYCLER
			self.cl.sparkIn = cfg.sparkEvery[1] + math.random() * ( cfg.sparkEvery[2] - cfg.sparkEvery[1] )
			local x = cfg.sparkSpan[1] + math.random() * ( cfg.sparkSpan[2] - cfg.sparkSpan[1] )
			local c = cfg.hopperCentre
			local pos = self.shape.worldPosition + self.shape.worldRotation * sm.vec3.new( x, c[2], c[3] )
			pcall( sm.effect.playEffect, cfg.sparkEffect, pos )
		end
	end
end

function RpgRecycler.client_onClientDataUpdate( self, status )
	local old = self.cl.status
	if type( status ) ~= "table" then
		return
	end
	if status.state == "working" and ( old.state ~= "working" or old.item ~= status.item ) then
		self.cl.elapsed = 0
	end
	self.cl.status = status
	self:clRefreshStatus()
end

-- The input window's title doubles as the status line.
function RpgRecycler.clRefreshStatus( self )
	local gui = self.cl.gui
	if not gui or not sm.exists( gui ) or not gui:isActive() or self.cl.window ~= "input" then
		return
	end
	local s = self.cl.status
	local progress = 0
	if s.state == "working" and s.time and s.time > 0 then
		progress = self.cl.elapsed / s.time
	end
	local title = RpgRecycle.titleText( s.state, itemName( s.item ), progress )
	if title ~= self.cl.title then
		self.cl.title = title
		gui:setText( "UpperName", title )
	end
end

function RpgRecycler.client_onUpdate( self, dt )
	self:clUpdateEffects( dt )
	if self.cl.pipeFx then
		self.cl.pipeFx:update( dt )
	end
	if self.cl.status.state == "working" then
		self.cl.elapsed = self.cl.elapsed + dt
	end
	self:clRefreshStatus()
end

function RpgRecycler.cl_n_recycled( self )
	self.cl.elapsed = 0
	local e = self.cl.finish
	if e and sm.exists( e ) then
		e:start()
	end
end

-- Vanilla's chest window (the only kind whose grids hold items): E opens the input, with
-- the backpack below. The output goes down the pipe port, so it has no window.
function RpgRecycler.clOpen( self, window )
	local container = self.shape:getInteractable():getContainer( 0 )
	if not container then
		return
	end
	if self.cl.gui and sm.exists( self.cl.gui ) and self.cl.gui:isActive() then
		self.cl.gui:close()
	end
	local gui = sm.gui.createContainerGui( true )
	self.cl.gui, self.cl.window, self.cl.title = gui, window, nil
	gui:setText( "UpperName", "RECYCLER INPUT" )
	gui:setContainer( "UpperGrid", container )
	gui:setText( "LowerName", "#{INVENTORY_TITLE}" )
	gui:setContainer( "LowerGrid", sm.localPlayer.getInventory() )
	gui:setOnCloseCallback( "cl_onGuiClosed" )
	gui:open()
	self:clRefreshStatus()
end

function RpgRecycler.cl_n_piped( self, params )
	if not self.cl.pipeFx or type( params ) ~= "table" then
		return
	end
	for _, target in ipairs( params.targets or {} ) do
		if sm.exists( target ) then
			local path = sm.pipeGraph.getContainerPath( self.shape, target )
			table.insert( path, 1, self.shape )
			self.cl.pipeFx:pushShapeEffectTask( path, params.item )
		end
	end
end

function RpgRecycler.cl_onGuiClosed( self )
	self.cl.window = nil
end

function RpgRecycler.client_canInteract( self )
	sm.gui.setInteractionText( "", sm.gui.getKeyBinding( "Use", true ), "Recycler input" )
	return true
end

function RpgRecycler.client_onInteract( self, character, state )
	if state == true then
		self:clOpen( "input" )
	end
end

-- Picked up with items inside, it's carried (like a chest) so nothing is lost.
function RpgRecycler.client_canCarry( self )
	local interactable = self.shape:getInteractable()
	for i = 0, 1 do
		local c = interactable:getContainer( i )
		if c and sm.exists( c ) and not c:isEmpty() then
			return true
		end
	end
	return false
end
