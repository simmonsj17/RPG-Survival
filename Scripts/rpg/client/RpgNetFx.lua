-- RpgNetFx.lua
-- Client: draws the Shock Net Launcher's nets. Each RpgPlayer instance keeps its own nets
-- (the shots of that player), on every client:
--   a flight: a bundled net flying the same path the server steps (RpgNet.step), until
--             the server says where it ended;
--   a trap:   the net over the robot it caught (a fake cloth falling over it, or a dome),
--             following it while it tumbles, with small blue sparks popping along its lines.
-- The net mesh is a dome of radius 1 and height 1 on z = 0 (Tools/Mesh/rpg_shock_net.dae).

RpgNetFx = RpgNetFx or {}

local FLIGHT_EFFECT = "RPG - Net Flight"
local TRAP_EFFECT = "RPG - Net Trap"
local SPARK_EFFECT = "RPG - Net Spark"
local END_EFFECT = "RPG - Net Fizzle"
local STRAND_EFFECT = "RPG - Net Strand" -- one strand of the cloth net
local GLOW_EFFECT = "RPG - Net Glow"     -- the cloth net's light and crackle
local GROUND_RAYS_PER_FRAME = 8
local SPARK_EVERY = 0.12   -- seconds between sparks on a trapped net
local RINGS, MERIDIANS = 4, 12 -- the mesh's lines: rings (the last is the hem) and meridians
local MAX_FLIGHT = 4        -- seconds: a flight with no word from the server goes away
-- the spark particle (p_totebot_sparks) loops until stopped: one-shots are cut off by RpgFx
local SPARK_SECONDS = 0.15
local SPARKS_PER_PULSE = 3 -- sparks at once, at different spots on the grid
local END_SECONDS = 0.35

local function cfg()
	return RpgConfig.NET_LAUNCHER
end

local function stopEffect( fx )
	if fx and sm.exists( fx ) then
		fx:stopImmediate()
		fx:destroy()
	end
end

local function store( self )
	self.rpgNetFx = self.rpgNetFx or { flights = {}, traps = {} }
	return self.rpgNetFx
end

-- A point on one of the net's lines (unit dome, model space, z up, z >= 0).
function RpgNetFx.gridPoint( rand )
	rand = rand or math.random
	local u, v = rand(), rand()
	local lat, lon
	if rand() < 0.5 then
		lat = ( math.floor( u * RINGS ) + 1 ) / RINGS * math.pi / 2 -- on a ring
		lon = v * 2 * math.pi
	else
		lat = u * math.pi / 2                                        -- on a meridian
		lon = math.floor( v * MERIDIANS ) / MERIDIANS * 2 * math.pi
	end
	return math.sin( lat ) * math.cos( lon ), math.sin( lat ) * math.sin( lon ), math.cos( lat )
end

-- Where a character is drawn: its tumbling body while it tumbles.
local function bodyPose( character )
	local ok, pos, rot = pcall( function()
		if character:isTumbling() then
			return character:getTumblingWorldPosition(), character:getTumblingWorldRotation()
		end
		return character.worldPosition, nil
	end )
	if ok and pos then
		return pos, rot
	end
	return character.worldPosition, nil
end

-- The ground under a point (terrain and static parts), or a little below it.
local function groundUnder( pos )
	local up = sm.vec3.new( 0, 0, 1 )
	local ok, hit, result = pcall( sm.physics.raycast, pos + up * 0.3, pos - up * 6, nil, sm.physics.filter.static )
	if ok and hit and result and result.pointWorld then
		return result.pointWorld
	end
	return pos - up * 0.4
end

-- Flights ------------------------------------------------------------------------------------

function RpgNetFx.startFlight( self, id, start, dir )
	local nets = store( self )
	RpgNetFx.endFlight( self, id, nil )
	local flight = { sim = RpgNet.newFlight( start, dir ), spin = 0 }
	local ok, fx = pcall( sm.effect.createEffect, FLIGHT_EFFECT )
	if ok and fx then
		local s = cfg().flightScale
		fx:setScale( sm.vec3.new( s, s, s ) )
		fx:setPosition( start )
		fx:start()
		flight.fx = fx
	end
	nets.flights[id] = flight
end

-- The server says the net with this id stopped (point: where; nil = nothing to show).
function RpgNetFx.endFlight( self, id, point )
	local nets = store( self )
	local flight = nets.flights[id]
	if flight then
		stopEffect( flight.fx )
		nets.flights[id] = nil
	end
	if point then
		RpgFx.play( END_EFFECT, point, END_SECONDS )
	end
end

-- Traps --------------------------------------------------------------------------------------
-- Two looks (RpgConfig.NET_LAUNCHER.netStyle):
--   "cloth": a fake cloth (RpgNetCloth) falling over the robot, drawn as one stretched
--            strand effect per strand, with a light at its middle;
--   "dome":  one dome mesh standing on the ground under the robot.

local function stopTrap( trap )
	stopEffect( trap.fx )
	if trap.strandFx then
		for _, fx in ipairs( trap.strandFx ) do
			stopEffect( fx )
		end
	end
end

-- The robot as a capsule: its height and radius, standing or along its tumbling body.
-- The robot's shape for the net: upright while it stands; once knocked down, it tips over
-- with the tumbling body, pivoting on its bottom end. The body only tips about 60 degrees
-- on a Totebot while the model lies flat, so its tilt is scaled by clothTiltScale (to 90
-- at most). Jumping straight to lying flat let the net fall through the still-standing
-- model for about a second (a flat sheet through a Tapebot's middle).
local function capsule( character )
	local height, radius = 1.5, 0.4
	pcall( function() height = character:getHeight() end )
	pcall( function() radius = character:getRadius() end )
	local r = radius * cfg().clothBodyScale
	local half = math.max( height / 2 - radius, 0 )
	local pos, rot = bodyPose( character )
	if not rot then
		local axis = sm.vec3.new( 0, 0, 1 )
		local a, b = pos - axis * half, pos + axis * half
		return { ax = a.x, ay = a.y, az = a.z, bx = b.x, by = b.y, bz = b.z, r = r, ux = 0, uy = 0, uz = 1 }, pos, height
	end
	-- the fall direction: where its up axis leans
	local up = rot * sm.vec3.new( 0, 0, 1 )
	local dx, dy = up.x, up.y
	local len = math.sqrt( dx * dx + dy * dy )
	if len < 1e-3 then
		dx, dy, len = 1, 0, 1
	end
	dx, dy = dx / len, dy / len
	local tilt = math.acos( math.max( -1, math.min( 1, up.z ) ) )
	tilt = math.min( math.pi / 2, tilt * cfg().clothTiltScale )
	local s, c = math.sin( tilt ), math.cos( tilt )
	local ax, ay, az = dx * s, dy * s, c
	-- pivot on the bottom: the centre sits half a body above the ground along the axis
	local cz = groundUnder( pos ).z + r + half * c
	return { ax = pos.x - ax * half, ay = pos.y - ay * half, az = cz - az * half,
		bx = pos.x + ax * half, by = pos.y + ay * half, bz = cz + az * half, r = r, ux = ax, uy = ay, uz = az }, pos, height
end

RpgNetFx.capsuleFor = capsule -- for the tests

-- What a cloth point rests on: terrain, static and loose parts. The robot is the capsule.
local surfaceMask = nil
local function surfaceFilter()
	if not surfaceMask then
		local f = sm.physics.filter
		surfaceMask = 0
		-- not characters: a knocked-down robot's upright collider stays behind and held the
		-- net up in the air; the lying capsule stands in for the robot
		for _, name in ipairs( { "static", "dynamicBody" } ) do
			if type( f[name] ) == "number" then
				surfaceMask = surfaceMask + f[name]
			end
		end
	end
	return surfaceMask
end

local function groundHeight( x, y, z )
	local up = sm.vec3.new( 0, 0, 1 )
	local pos = sm.vec3.new( x, y, z )
	local ok, hit, result = pcall( sm.physics.raycast, pos + up * 0.3, pos - up * 6, nil, surfaceFilter() )
	if ok and hit and result and result.pointWorld then
		return result.pointWorld.z
	end
	return groundUnder( pos ).z
end

local function startCloth( character, seconds )
	local c = cfg()
	local cap, pos, height = capsule( character )
	local tumbling = false
	pcall( function() tumbling = character:isTumbling() end )
	print( "[RPG] net cloth: robot height", height, "capsule r", cap.r, "tumbling", tumbling )
	-- wide robots get a wider net too, so it hangs down their sides (a Farmbot's 3 m ball of
	-- a capsule only got a cap on top)
	local width = math.max( height * c.netScale, cap.r * c.netRadiusScale, c.netMinWidth )
	local top = math.max( cap.az, cap.bz ) + cap.r + 0.4
	local cloth = RpgNetCloth.new( pos.x, pos.y, top, width * c.clothSide, c.clothGrid, 3 )
	for _, p in ipairs( cloth.nodes ) do
		p.ground = groundHeight( p.x, p.y, p.z )
	end
	local strandFx = {}
	for n = 1, #cloth.strands do
		local ok, fx = pcall( sm.effect.createEffect, STRAND_EFFECT )
		if ok and fx then
			strandFx[n] = fx
		end
	end
	local ok, glow = pcall( sm.effect.createEffect, GLOW_EFFECT )
	return { character = character, cloth = cloth, strandFx = strandFx, fx = ok and glow or nil,
		left = seconds, spark = 0, lastPos = pos, groundNext = 1, started = false }
end

local function startDome( character, seconds )
	local ok, fx = pcall( sm.effect.createEffect, TRAP_EFFECT )
	if not ok or not fx then
		return nil
	end
	local height = 1.5
	pcall( function() height = character:getHeight() end )
	local c = cfg()
	local width = math.max( height * c.netScale, c.netMinWidth )
	local tall = math.max( height * c.netHeight, c.netMinHeight )
	fx:setScale( sm.vec3.new( width, width, tall ) )
	local pos = bodyPose( character ) -- (one value: the game's setPosition refuses extras)
	fx:setPosition( groundUnder( pos ) )
	fx:start()
	return { character = character, fx = fx, left = seconds, width = width, tall = tall, spark = 0 }
end

function RpgNetFx.startTrap( self, character, seconds )
	if not character or not sm.exists( character ) then
		return
	end
	local nets = store( self )
	for i, trap in ipairs( nets.traps ) do
		if trap.character == character then
			stopTrap( trap )
			table.remove( nets.traps, i )
			break
		end
	end
	local trap
	if cfg().netStyle == "cloth" then
		trap = startCloth( character, seconds )
	else
		trap = startDome( character, seconds )
	end
	if trap then
		nets.traps[#nets.traps + 1] = trap
	end
end

-- The strand mesh (Tools/Mesh/rpg_net_strand.dae) runs 0..1 along its local Y: the game
-- does not swap a DAE's axes, so Y is the axis to turn onto the strand and stretch.
local AXIS = nil
local function placeStrand( fx, a, b )
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	local len = math.sqrt( dx * dx + dy * dy + dz * dz )
	if len < 1e-4 then
		return
	end
	AXIS = AXIS or sm.vec3.new( 0, 1, 0 )
	fx:setPosition( sm.vec3.new( a.x, a.y, a.z ) )
	fx:setRotation( sm.vec3.getRotation( AXIS, sm.vec3.new( dx / len, dy / len, dz / len ) ) )
	fx:setScale( sm.vec3.new( 1, len, 1 ) )
end

-- The net's frame on the robot, for a locked net (RpgNetCloth.stick / follow): the
-- capsule's centre, turned the least way from upright onto its axis. The capsule tips with
-- the robot (tilt scaled up, see capsule), so a net locked while the robot still stands
-- tips over with it and lies flat when it does. (The tumbling body itself only tips about
-- 60 degrees while the model lies flat: following it stood a locked net up in a "V".)
local function capsuleFrame( cap )
	local ux, uy, uz = cap.ux or 0, cap.uy or 0, cap.uz or 1
	-- rotation taking (0,0,1) to u: k = z x u = (-uy, ux, 0); R v = v c + k x v + k (k.v) / (1 + c)
	local c = uz
	local f = c > -0.999 and 1 / ( 1 + c ) or 0
	local kx, ky = -uy, ux
	local function rot( vx, vy, vz )
		local kv = kx * vx + ky * vy
		-- k x v with kz = 0: ( ky vz, -kx vz, kx vy - ky vx )
		return { vx * c + ky * vz + kx * kv * f, vy * c - kx * vz + ky * kv * f, vz * c + kx * vy - ky * vx }
	end
	return { ox = ( cap.ax + cap.bx ) / 2, oy = ( cap.ay + cap.by ) / 2, oz = ( cap.az + cap.bz ) / 2,
		x = rot( 1, 0, 0 ), y = rot( 0, 1, 0 ), z = { ux, uy, uz } }
end
RpgNetFx.capsuleFrame = capsuleFrame -- for the tests

-- TEMPORARY (2026-12-21): what the robot's fall looks like on this client, 4 times a second
-- for the first 2 s of each net, to fit the net's capsule to the fallen body. Remove once known.
local function logFall( trap, tumbling )
	if trap.age > 2 or ( trap.nextLog or 0 ) > trap.age then
		return
	end
	trap.nextLog = trap.age + 0.25
	pcall( function()
		local ch = trap.character
		local w = ch.worldPosition
		local line = string.format( "[RPG] net fall t=%.2f tumbling=%s world=(%.2f %.2f %.2f)", trap.age, tostring( tumbling ), w.x, w.y, w.z )
		if tumbling then
			local p, r = ch:getTumblingWorldPosition(), ch:getTumblingWorldRotation()
			local ax, ay, az = r * sm.vec3.new( 1, 0, 0 ), r * sm.vec3.new( 0, 1, 0 ), r * sm.vec3.new( 0, 0, 1 )
			line = line .. string.format( " tumble=(%.2f %.2f %.2f) X=(%.2f %.2f %.2f) Y=(%.2f %.2f %.2f) Z=(%.2f %.2f %.2f)",
				p.x, p.y, p.z, ax.x, ax.y, ax.z, ay.x, ay.y, ay.z, az.x, az.y, az.z )
		end
		print( line )
	end )
end

local function updateCloth( trap, dt )
	local cloth = trap.cloth
	local nodes = cloth.nodes
	trap.age = ( trap.age or 0 ) + dt
	-- when the knock-down reached this client (for the temporary fall log)
	local tumbling = false
	pcall( function() tumbling = trap.character:isTumbling() end )
	if tumbling and not trap.fellAt then
		trap.fellAt = trap.age
	end
	logFall( trap, tumbling )
	if cloth.stuck then
		-- locked on the robot: carried and tipped over with it, no more simulation
		local ok, cap = pcall( capsule, trap.character )
		if ok and cap then
			RpgNetCloth.follow( cloth, capsuleFrame( cap ) )
		end
	else
		local cap, pos = capsule( trap.character )
		local carry = pos - trap.lastPos
		trap.lastPos = pos
		-- the knock-back slides the robot about 1.5 m along the shot while it falls: the whole
		-- falling net slides with it (sideways only), or it lands on the ground beside it
		for _, p in ipairs( nodes ) do
			if not p.onBody then
				p.x, p.px = p.x + carry.x, p.px + carry.x
				p.y, p.py = p.y + carry.y, p.py + carry.y
			end
		end
		-- what a few points rest on, each frame; the ray starts just above the point, so a
		-- point hanging down the robot's side is not lifted onto its top
		for _ = 1, GROUND_RAYS_PER_FRAME do
			local p = nodes[trap.groundNext]
			p.ground = groundHeight( p.x, p.y, p.z )
			trap.groundNext = trap.groundNext % #nodes + 1
		end
		-- the cinch: once the net touches the robot, it tightens around it
		local c = cfg()
		if not trap.touchAt then
			for _, p in ipairs( nodes ) do
				if p.onBody then
					trap.touchAt = trap.age
					break
				end
			end
		end
		if trap.touchAt then
			cloth.cinch = math.min( 1, ( trap.age - trap.touchAt ) / c.clothCinchSeconds )
			cloth.cinchRate = c.clothCinchRate
		end
		RpgNetCloth.step( cloth, dt, cap, { x = carry.x, y = carry.y, z = carry.z } )
		-- lock to the body once it has draped and cinched (clothLockSeconds after it first
		-- touched the robot), whether or not the robot has fallen yet: from then on it tips
		-- over with it. The max time is a backstop for a net that never touches.
		local draped = trap.touchAt and trap.age - trap.touchAt >= c.clothLockSeconds
		if draped or trap.age >= c.clothStickMaxSeconds then
			RpgNetCloth.stick( cloth, capsuleFrame( cap ) )
		end
	end
	for n, s in ipairs( cloth.strands ) do
		local fx = trap.strandFx[n]
		if fx and sm.exists( fx ) then
			placeStrand( fx, nodes[s[1]], nodes[s[2]] )
			if not trap.started then
				fx:start()
			end
		end
	end
	local cx, cy, cz = RpgNetCloth.centre( cloth )
	if trap.fx and sm.exists( trap.fx ) then
		trap.fx:setPosition( sm.vec3.new( cx, cy, cz ) )
		if not trap.started then
			trap.fx:start()
		end
	end
	trap.started = true
	trap.spark = trap.spark - dt
	if trap.spark <= 0 then
		trap.spark = SPARK_EVERY
		for _ = 1, SPARKS_PER_PULSE do
			local s = cloth.strands[math.random( #cloth.strands )]
			local a, b, t = nodes[s[1]], nodes[s[2]], math.random()
			RpgFx.play( SPARK_EFFECT, sm.vec3.new( a.x + ( b.x - a.x ) * t, a.y + ( b.y - a.y ) * t, a.z + ( b.z - a.z ) * t ), SPARK_SECONDS )
		end
	end
end

local function updateDome( trap, dt )
	local base = groundUnder( ( bodyPose( trap.character ) ) )
	if trap.fx and sm.exists( trap.fx ) then
		trap.fx:setPosition( base )
	end
	trap.spark = trap.spark - dt
	if trap.spark <= 0 then
		trap.spark = SPARK_EVERY
		for _ = 1, SPARKS_PER_PULSE do
			local x, y, z = RpgNetFx.gridPoint()
			RpgFx.play( SPARK_EFFECT, base + sm.vec3.new( x * trap.width, y * trap.width, z * trap.tall ), SPARK_SECONDS )
		end
	end
end

-- Every frame, for this player's nets.
function RpgNetFx.update( self, dt )
	local nets = self.rpgNetFx
	if not nets then
		return
	end
	local down = sm.vec3.new( 0, 0, -1 )
	for id, flight in pairs( nets.flights ) do
		RpgNet.step( flight.sim, dt, down )
		flight.spin = flight.spin + dt * 10
		if flight.sim.age > MAX_FLIGHT or flight.sim.travelled > cfg().maxRange + 2 then
			RpgNetFx.endFlight( self, id, nil )
		elseif flight.fx and sm.exists( flight.fx ) then
			flight.fx:setPosition( flight.sim.pos )
			-- bundled at the muzzle, opening out as it flies: a flattening dome, mouth forward
			local c = cfg()
			local k = math.max( 0, math.min( 1, ( flight.sim.age - c.flightOpenDelay ) / c.flightOpenSeconds ) )
			k = 1 - ( 1 - k ) * ( 1 - k ) -- ease out
			local s = c.flightScale + ( c.flightOpenScale - c.flightScale ) * k
			flight.fx:setScale( sm.vec3.new( s, s, s * ( 1 - 0.5 * k ) ) )
			local v = flight.sim.vel
			local len = v:length()
			if len > 1e-4 then
				local back = v * ( -1 / len )
				flight.fx:setRotation( sm.quat.angleAxis( flight.spin, back ) * sm.vec3.getRotation( sm.vec3.new( 0, 0, 1 ), back ) )
			end
		end
	end
	for i = #nets.traps, 1, -1 do
		local trap = nets.traps[i]
		trap.left = trap.left - dt
		if trap.left <= 0 or not sm.exists( trap.character ) then
			stopTrap( trap )
			table.remove( nets.traps, i )
		elseif trap.cloth then
			updateCloth( trap, dt )
		else
			updateDome( trap, dt )
		end
	end
end

function RpgNetFx.clear( self )
	local nets = self.rpgNetFx
	if not nets then
		return
	end
	for _, flight in pairs( nets.flights ) do
		stopEffect( flight.fx )
	end
	for _, trap in ipairs( nets.traps ) do
		stopTrap( trap )
	end
	self.rpgNetFx = nil
end
