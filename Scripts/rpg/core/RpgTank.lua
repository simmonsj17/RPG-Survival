-- RpgTank.lua
-- Pure rules for the Big Fuel Tank (RpgConfig.FUEL_TANK): which fluid it is locked to and
-- which items it may take. Uuids are plain strings here; the part script converts them.

RpgTank = {}

local function cfg()
	return RpgConfig.FUEL_TANK
end

function RpgTank.isAccepted( uuid )
	for _, accepted in ipairs( cfg().accepts ) do
		if accepted == uuid then
			return true
		end
	end
	return false
end

-- items: list of { uuid = string, quantity = number }. Returns the accepted fluid it holds
-- the most of (the tank is locked to it), or nil when it holds none.
function RpgTank.lockedType( items )
	local totals, order = {}, {}
	for _, item in ipairs( items ) do
		if RpgTank.isAccepted( item.uuid ) and ( item.quantity or 0 ) > 0 then
			if not totals[item.uuid] then
				totals[item.uuid] = 0
				order[#order + 1] = item.uuid
			end
			totals[item.uuid] = totals[item.uuid] + item.quantity
		end
	end
	local best
	for _, uuid in ipairs( order ) do
		if not best or totals[uuid] > totals[best] then
			best = uuid
		end
	end
	return best
end

-- Fill gauge frame, as on the vanilla containers' screen: 0 = five bars (full) ... 5 = empty.
-- Each bar is a fifth of the capacity; any fluid at all shows at least one bar.
function RpgTank.gaugeFrame( total, capacity )
	if not total or total <= 0 or not capacity or capacity <= 0 then
		return 5
	end
	local bars = math.min( 5, math.ceil( total * 5 / capacity ) )
	return 5 - bars
end

-- The uuids the tank lets in: only its fluid when locked, all accepted ones when empty.
function RpgTank.filterFor( locked )
	if locked then
		return { locked }
	end
	local all = {}
	for i, uuid in ipairs( cfg().accepts ) do
		all[i] = uuid
	end
	return all
end
