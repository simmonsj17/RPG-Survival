-- RpgThrow.lua
-- Flight of the thrown hammer (Thunder Cleaver). Pure logic: vectors are passed in
-- (sm.vec3 in game, a stand-in in tests) and only +, -, *, :length() are used.

RpgThrow = RpgThrow or {}

local function cfg()
	return RpgConfig.THROW_HAMMER
end

-- Candidate handle -> head axes of the hammer model, in model space.
RpgThrow.AXES = {
	{ name = "+Z", x = 0, y = 0, z = 1 }, { name = "-Z", x = 0, y = 0, z = -1 },
	{ name = "+Y", x = 0, y = 1, z = 0 }, { name = "-Y", x = 0, y = -1, z = 0 },
	{ name = "+X", x = 1, y = 0, z = 0 }, { name = "-X", x = -1, y = 0, z = 0 },
}

function RpgThrow.modelAxis()
	local i = cfg().modelAxis
	return RpgThrow.AXES[i] or RpgThrow.AXES[1]
end

function RpgThrow.faceAxis()
	return RpgThrow.AXES[cfg().faceAxis] or RpgThrow.AXES[1]
end

-- Steps the roll around the handle by 90 degrees; returns the new value.
function RpgThrow.nextRoll()
	cfg().rollDegrees = ( ( cfg().rollDegrees or 0 ) + 90 ) % 360
	return cfg().rollDegrees
end

-- Sizes tried by /rpghammersize, smallest first.
RpgThrow.SCALES = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.6, 0.7, 0.8, 1.0 }

-- Steps to the next size (wrapping); returns it.
function RpgThrow.nextScale()
	local cur, list = cfg().modelScale or 1, RpgThrow.SCALES
	local nextValue = list[1]
	for _, s in ipairs( list ) do
		if s > cur + 1e-6 then
			nextValue = s
			break
		end
	end
	cfg().modelScale = nextValue
	return nextValue
end

-- Steps to the next candidate axis; returns its name.
function RpgThrow.nextModelAxis()
	local i = ( cfg().modelAxis or 1 ) % #RpgThrow.AXES + 1
	cfg().modelAxis = i
	return RpgThrow.AXES[i].name
end

-- A new flight from start along a unit direction.
function RpgThrow.newFlight( start, dir )
	return { phase = "out", pos = start, dir = dir, travelled = 0, age = 0, spin = 0 }
end

local function tick( flight, dt )
	flight.age = flight.age + dt
	flight.spin = ( flight.spin + dt * cfg().spinPerSecond * 2 * math.pi ) % ( 2 * math.pi )
end

-- Moves an outbound hammer. Returns the segment it covered (for the hit test).
-- At max range the flight turns back on its own.
function RpgThrow.stepOut( flight, dt )
	tick( flight, dt )
	local c = cfg()
	local step = math.min( c.speed * dt, c.maxRange - flight.travelled )
	local from = flight.pos
	flight.pos = from + flight.dir * step
	flight.travelled = flight.travelled + step
	if flight.travelled >= c.maxRange - 1e-6 then
		flight.phase = "back"
	end
	return from, flight.pos
end

-- The hammer struck something at point: it starts flying back from there.
function RpgThrow.turnBack( flight, point )
	if flight.phase == "out" then
		flight.pos = point or flight.pos
		flight.phase = "back"
		return true
	end
	return false
end

-- Moves a returning hammer toward target. Returns true when it reaches the hand.
function RpgThrow.stepBack( flight, target, dt )
	tick( flight, dt )
	local toTarget = target - flight.pos
	local dist = toTarget:length()
	local step = cfg().returnSpeed * dt
	if dist <= math.max( step, 0.75 ) then
		flight.pos = target
		return true
	end
	flight.dir = toTarget * ( 1 / dist )
	flight.pos = flight.pos + flight.dir * step
	return false
end

-- True when the flight should end no matter what (lost owner, stuck, very old).
function RpgThrow.expired( flight )
	return flight.age > cfg().maxFlightSeconds
end

-- Server check of a client-reported hit point.
function RpgThrow.validHit( point, ownerPos )
	if point == nil or ownerPos == nil then
		return false
	end
	local d = ( point - ownerPos ):length()
	return d == d and d <= cfg().maxRange + cfg().hitSlack
end

-- Server check of a throw direction: returns a unit vector or nil.
function RpgThrow.cleanDirection( dir )
	if dir == nil then
		return nil
	end
	local len = dir:length()
	if len ~= len or len < 0.5 or len > 1.5 then
		return nil
	end
	return dir * ( 1 / len )
end

-- Battery coil ----------------------------------------------------------------------------

function RpgThrow.charge( profile )
	return type( profile ) == "table" and type( profile.cleaverCharge ) == "number" and profile.cleaverCharge or 0
end

-- True when the coil is empty and a battery should be loaded before this strike.
function RpgThrow.needsBattery( profile )
	return RpgThrow.charge( profile ) <= 0
end

-- One strike. batteryLoaded: a battery was just spent to refill the coil.
-- Returns true if the strike is charged (and uses one charge).
function RpgThrow.useCharge( profile, batteryLoaded )
	if batteryLoaded then
		profile.cleaverCharge = cfg().chargePerBattery
	end
	if RpgThrow.charge( profile ) > 0 then
		profile.cleaverCharge = RpgThrow.charge( profile ) - 1
		return true
	end
	return false
end

-- Is this profile owed its hammer? (RpgProgression.dueReward hands out all level rewards.)
function RpgThrow.shouldGrant( profile )
	return type( profile ) == "table" and type( profile.quests ) == "table"
		and RpgProfile.level( profile ) >= cfg().unlockLevel
		and not profile.quests[cfg().rewardKey]
end
