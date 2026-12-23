-- RpgSmg.lua
-- Bearing SMG magazine, reload and fire rate (pure: no sm.*). The server keeps one state
-- per gun and checks every shot with it; the owner's client keeps its own copy to show the
-- counter and reload bar straight away, corrected by the server.
--
-- state = { mag, reloadUntil (tick or nil), credit, lastTick }; ticks are 40 a second.
--
-- available: Bearing Rounds carried, or nil when ammo isn't used (unlimited). The
-- magazine never shows more than you carry, and a reload fills it to at most that
-- (owner, 2026-12-22: it read 16 / 16 with 0 rounds).

RpgSmg = RpgSmg or {}

local TICKS = 40

local function cfg()
	return RpgConfig.BEARING_SMG
end

function RpgSmg.newState()
	return { mag = cfg().magazine, reloadUntil = nil, credit = 1, lastTick = nil }
end

function RpgSmg.reloadTicks()
	return math.max( 1, math.floor( cfg().reloadSeconds * TICKS + 0.5 ) )
end

local function cap( st, available )
	if available ~= nil then
		st.mag = math.max( 0, math.min( st.mag, math.floor( available ) ) )
	end
end

-- Finishes a reload whose time is up; keeps the magazine within the rounds carried.
function RpgSmg.update( st, tick, available )
	if st.reloadUntil and tick >= st.reloadUntil then
		st.reloadUntil = nil
		st.mag = cfg().magazine
	end
	cap( st, available )
	return st
end

function RpgSmg.isReloading( st, tick, available )
	RpgSmg.update( st, tick, available )
	return st.reloadUntil ~= nil
end

-- Starts a reload (R, or the magazine ran dry). Nothing if already reloading, full, or
-- there's nothing more to load.
function RpgSmg.startReload( st, tick, available )
	RpgSmg.update( st, tick, available )
	local most = available ~= nil and math.min( cfg().magazine, math.floor( available ) ) or cfg().magazine
	if st.reloadUntil or st.mag >= most then
		return false
	end
	st.reloadUntil = tick + RpgSmg.reloadTicks()
	return true
end

-- Fire-rate credit: shotsPerSecond a second, at most burstCredit saved up.
local function refill( st, tick )
	local c = cfg()
	if st.lastTick then
		local dt = math.max( 0, tick - st.lastTick )
		st.credit = math.min( c.burstCredit, ( st.credit or 0 ) + dt * c.shotsPerSecond / TICKS )
	else
		st.credit = math.max( st.credit or 0, 1 )
	end
	st.lastTick = tick
end

-- One shot: true, or false and why ("reloading", "rate", "empty"). The last round in the
-- magazine starts the reload (when there are more to load).
function RpgSmg.tryFire( st, tick, available )
	RpgSmg.update( st, tick, available )
	refill( st, tick )
	if st.reloadUntil then
		return false, "reloading"
	end
	if st.mag <= 0 then
		if RpgSmg.startReload( st, tick, available ) then
			return false, "reloading"
		end
		return false, "empty"
	end
	if st.credit < 1 - 1e-6 then
		return false, "rate"
	end
	st.credit = st.credit - 1
	st.mag = st.mag - 1
	if st.mag <= 0 and ( available == nil or available - 1 >= 1 ) then
		st.reloadUntil = tick + RpgSmg.reloadTicks()
	end
	return true
end

-- 0..1 through the reload, or nil when not reloading.
function RpgSmg.reloadFraction( st, tick, available )
	RpgSmg.update( st, tick, available )
	if not st.reloadUntil then
		return nil
	end
	local left = st.reloadUntil - tick
	return math.max( 0, math.min( 1, 1 - left / RpgSmg.reloadTicks() ) )
end

-- Seconds between shots on the client.
function RpgSmg.fireInterval()
	return 1 / cfg().shotsPerSecond
end
