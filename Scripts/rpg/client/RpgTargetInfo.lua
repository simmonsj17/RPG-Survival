-- RpgTargetInfo.lua
-- Client side: what each robot is (level, rank), keyed by character id, as broadcast by
-- the game script. The HUD looks up the robot the local player is aiming at.

RpgTargetInfo = RpgTargetInfo or {}
RpgTargetInfo.known = RpgTargetInfo.known or {}
RpgTargetInfo.MAX_KNOWN = 2000

local count = 0

function RpgTargetInfo.set( info )
	if type( info ) ~= "table" or info.id == nil or type( info.level ) ~= "number" then
		return
	end
	if RpgTargetInfo.known[info.id] == nil then
		count = count + 1
		if count > RpgTargetInfo.MAX_KNOWN then
			RpgTargetInfo.known, count = {}, 1 -- forget old ones; live robots are resent on rejoin
		end
	end
	local old = RpgTargetInfo.known[info.id]
	local entry = { className = info.className, level = info.level, rank = info.rank }
	if type( info.hp ) == "number" and type( info.maxhp ) == "number" then
		entry.hp, entry.maxhp = info.hp, info.maxhp
	elseif old then
		entry.hp, entry.maxhp = old.hp, old.maxhp
	end
	RpgTargetInfo.known[info.id] = entry
end

-- data = { id, hp, maxhp }: health of a robot we already know.
function RpgTargetInfo.setHp( data )
	if type( data ) ~= "table" or type( data.hp ) ~= "number" or type( data.maxhp ) ~= "number" then
		return
	end
	local entry = RpgTargetInfo.known[data.id]
	if entry then
		entry.hp, entry.maxhp = data.hp, data.maxhp
	end
end

-- Health left, 0..1, or nil when not known yet.
function RpgTargetInfo.hpFraction( info )
	if type( info ) ~= "table" or type( info.hp ) ~= "number" or type( info.maxhp ) ~= "number" or info.maxhp <= 0 then
		return nil
	end
	return math.max( 0, math.min( 1, info.hp / info.maxhp ) )
end

function RpgTargetInfo.forget( id )
	if id ~= nil and RpgTargetInfo.known[id] then
		RpgTargetInfo.known[id] = nil
		count = math.max( 0, count - 1 )
	end
end

function RpgTargetInfo.get( id )
	return id ~= nil and RpgTargetInfo.known[id] or nil
end

-- Keep the label up for a while after the crosshair leaves the robot.
RpgTargetInfo.LINGER_TICKS = 100 -- 2.5 s

-- state: a table owned by the caller. aimedId: character id under the crosshair or nil.
-- Returns the info to show, or nil. Drops at once if the robot is forgotten (gone) or dead.
local function dead( info )
	return info ~= nil and type( info.hp ) == "number" and info.hp <= 0
end

function RpgTargetInfo.linger( state, aimedId, tick )
	local aimed = RpgTargetInfo.get( aimedId )
	if dead( aimed ) then
		aimed = nil
	end
	if aimed then
		state.id, state.seenTick = aimedId, tick
		return aimed
	end
	local last = RpgTargetInfo.get( state.id )
	if dead( last ) then
		last = nil
	end
	if last and state.seenTick and tick - state.seenTick <= RpgTargetInfo.LINGER_TICKS then
		return last
	end
	state.id, state.seenTick = nil, nil
	return nil
end
