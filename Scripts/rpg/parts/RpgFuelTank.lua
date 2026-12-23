-- RpgFuelTank.lua
-- Big Fuel Tank part (RpgConfig.FUEL_TANK). A vanilla-style consumable container
-- (class( ConsumableContainer ): carrying, closing the menu) with 50 slots of 20 that
-- takes Gasoline, Crude Oil, Chemicals or Water, one kind at a time: the server re-checks the
-- contents every tick and narrows the filter to the fluid inside (RpgTank.lockedType),
-- opening it to all four again when empty. Vacuum pipe ports come from the shapeset.
-- Engines connect to it like a gas canister and burn its gasoline. The gauge screens on its
-- sides use the vanilla container screen (UV frames 0-5, RpgTank.gaugeFrame).

dofile( "$SURVIVAL_DATA/Scripts/game/containers/ConsumableContainer.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgConfig.lua" )
dofile( "$CONTENT_DATA/Scripts/rpg/core/RpgTank.lua" )

RpgFuelTank = class( ConsumableContainer )
RpgFuelTank.maxChildCount = 255
RpgFuelTank.connectionOutput = sm.interactable.connectionType.gasoline
RpgFuelTank.colorNormal = sm.color.new( 0xff8000ff )
RpgFuelTank.colorHighlight = sm.color.new( 0xffc45aff )
RpgFuelTank.connectIcon = "gas"
RpgFuelTank.connectIconScale = 0.75

local function contents( container )
	local items = {}
	for slot = 0, container:getSize() - 1 do
		local item = container:getItem( slot )
		if item and item.uuid and not item.uuid:isNil() then
			items[#items + 1] = { uuid = tostring( item.uuid ), quantity = item.quantity }
		end
	end
	return items
end

function RpgFuelTank.server_onCreate( self )
	local cfg = RpgConfig.FUEL_TANK
	local interactable = self.shape:getInteractable()
	local container = interactable:getContainer( 0 )
	if container and ( container:getSize() ~= cfg.slots or container:getMaxStackSize() ~= cfg.stackSize ) then
		-- Placed before the slot change (10 x 100; the fluids only stack to 20): move the
		-- contents into a new container of the current size.
		local items = contents( container )
		interactable:removeContainer( 0 )
		container = interactable:addContainer( 0, cfg.slots, cfg.stackSize )
		if #items > 0 then
			sm.container.beginTransaction()
			for _, item in ipairs( items ) do
				sm.container.collect( container, sm.uuid.new( item.uuid ), item.quantity, true )
			end
			sm.container.endTransaction()
		end
	elseif not container then
		container = interactable:addContainer( 0, cfg.slots, cfg.stackSize )
	end
	for i = 1, 15 do
		if interactable:getContainer( i ) then
			interactable:removeContainer( i )
		end
	end
	self.sv = { container = container }
	self:svRefilter( true )
end

function RpgFuelTank.svRefilter( self, force )
	local container = self.sv.container
	if not container or not sm.exists( container ) then
		return
	end
	local locked = RpgTank.lockedType( contents( container ) )
	if force or locked ~= self.sv.locked then
		self.sv.locked = locked
		local filters = {}
		for i, uuid in ipairs( RpgTank.filterFor( locked ) ) do
			filters[i] = sm.uuid.new( uuid )
		end
		container:setFilters( filters )
	end
end

function RpgFuelTank.server_onFixedUpdate( self )
	self:svRefilter( false )
end

function RpgFuelTank.client_onInteract( self, character, state )
	if state ~= true then
		return
	end
	local container = self.shape.interactable:getContainer( 0 )
	if not container then
		return
	end
	self.gui = sm.gui.createContainerGui( true )
	self.gui:setText( "UpperName", "BIG FUEL TANK" )
	self.gui:setContainer( "UpperGrid", container )
	self.gui:setText( "LowerName", "#{INVENTORY_TITLE}" )
	self.gui:setContainer( "LowerGrid", sm.localPlayer.getInventory() )
	self.gui:setOnCloseCallback( "cl_e_onClose" )
	self.gui:open()
end

-- Fill gauge: one bar per fifth of the 1000 capacity (the vanilla update assumes 5 x stackSize).
function RpgFuelTank.client_onUpdate( self, dt )
	local container = self.shape.interactable:getContainer( 0 )
	if not container then
		return
	end
	local total = 0
	for _, q in ipairs( sm.container.quantity( container ) ) do
		total = total + q
	end
	local cfg = RpgConfig.FUEL_TANK
	local frame = RpgTank.gaugeFrame( total, cfg.slots * cfg.stackSize )
	if frame ~= self.clGaugeFrame then
		self.clGaugeFrame = frame
		self.interactable:setUvFrameIndex( frame )
	end
end
