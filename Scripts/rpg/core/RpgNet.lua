-- RpgNet.lua
-- Shock Net Launcher: battery shots, the net's flight and the stun length. Pure logic:
-- vectors are passed in (sm.vec3 in game, a stand-in in tests) and only +, -, *,
-- :length() are used.

RpgNet = RpgNet or {}

local function cfg()
	return RpgConfig.NET_LAUNCHER
end

-- Battery shots -----------------------------------------------------------------------------

function RpgNet.charge( profile )
	return type( profile ) == "table" and type( profile.netCharge ) == "number" and profile.netCharge or 0
end

-- True when the launcher is empty and a battery should be loaded before this shot.
function RpgNet.needsBattery( profile )
	return RpgNet.charge( profile ) <= 0
end

-- One shot. batteryLoaded: a battery was just spent to refill it.
-- Returns true if the shot fires (and uses one charge).
function RpgNet.useShot( profile, batteryLoaded )
	if batteryLoaded then
		profile.netCharge = cfg().shotsPerBattery
	end
	if RpgNet.charge( profile ) > 0 then
		profile.netCharge = RpgNet.charge( profile ) - 1
		return true
	end
	return false
end

-- Flight ------------------------------------------------------------------------------------

-- A new net from start along a unit direction.
function RpgNet.newFlight( start, dir )
	return { pos = start, vel = dir * cfg().speed, travelled = 0, age = 0 }
end

-- Moves the net dt seconds (straight, with a gentle drop). Returns the segment covered
-- and true once it has flown its range.
function RpgNet.step( flight, dt, down )
	local c = cfg()
	flight.age = flight.age + dt
	flight.vel = flight.vel + down * ( c.gravity * dt )
	local from = flight.pos
	local move = flight.vel * dt
	flight.pos = from + move
	flight.travelled = flight.travelled + move:length()
	return from, flight.pos, flight.travelled >= c.maxRange
end

-- Server check of a client-sent shot: start near the shooter, a unit-ish direction.
-- Returns the unit direction or nil.
function RpgNet.cleanShot( start, dir, ownerPos )
	if start == nil or dir == nil or ownerPos == nil then
		return nil
	end
	local d = ( start - ownerPos ):length()
	local len = dir:length()
	if d ~= d or d > 4 or len ~= len or len < 0.5 or len > 1.5 then
		return nil
	end
	return dir * ( 1 / len )
end

-- Stun ----------------------------------------------------------------------------------------

-- Seconds a robot of this class stays down.
function RpgNet.stunSeconds( className )
	local c = cfg()
	if type( className ) == "string" and c.bossClasses[className] then
		return c.bossStunSeconds
	end
	return c.stunSeconds
end

-- Ticks the robot's tumble timer should count (40 per second).
function RpgNet.stunTicks( className )
	return math.floor( RpgNet.stunSeconds( className ) * 40 + 0.5 )
end
