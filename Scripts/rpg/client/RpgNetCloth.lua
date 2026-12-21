-- RpgNetCloth.lua
-- A fake cloth for the Shock Net Launcher's trapped net: a square grid of points joined
-- by strands (Verlet integration with distance constraints), falling onto the robot (a
-- capsule) and the ground, and dragged along when the robot moves. Pure logic: plain
-- numbers only (RpgNetFx turns the strands into effects), so it is tested offline.

RpgNetCloth = RpgNetCloth or {}

local GRAVITY = 12        -- m/s^2 fallback; RpgConfig.NET_LAUNCHER.clothGravity sets it
local DAMPING = 0.985     -- velocity kept per step
local ITERATIONS = 4      -- constraint passes per step
local STEP = 1 / 60       -- fixed sub-step (s)
local MAX_STEPS = 4       -- per frame, so a slow frame doesn't snowball
local SKIN = 0.04         -- strands rest this far off surfaces (m)
local GROUND_FRICTION = 0.6
local BODY_FRICTION = 0.3

-- A new net of n x n points, side metres wide, flat and level, centred at (cx, cy, cz).
-- Edge points are heavier (a throw net's weighted rim), so the edges hang down.
function RpgNetCloth.new( cx, cy, cz, side, n, fallSpeed )
	local cloth = { n = n, rest = side / ( n - 1 ), nodes = {}, strands = {}, acc = 0 }
	fallSpeed = fallSpeed or 0
	for j = 0, n - 1 do
		for i = 0, n - 1 do
			local x = cx - side / 2 + i * cloth.rest
			local y = cy - side / 2 + j * cloth.rest
			local edge = i == 0 or j == 0 or i == n - 1 or j == n - 1
			cloth.nodes[#cloth.nodes + 1] = {
				x = x, y = y, z = cz,
				px = x, py = y, pz = cz + fallSpeed * STEP, -- previous position: moving down
				w = edge and 0.5 or 1, -- inverse mass
				ground = nil,          -- ground height under it (set by the caller)
			}
		end
	end
	local function id( i, j ) return j * n + i + 1 end
	for j = 0, n - 1 do
		for i = 0, n - 1 do
			if i < n - 1 then cloth.strands[#cloth.strands + 1] = { id( i, j ), id( i + 1, j ) } end
			if j < n - 1 then cloth.strands[#cloth.strands + 1] = { id( i, j ), id( i, j + 1 ) } end
		end
	end
	return cloth
end

-- Pushes a point out of a capsule (segment a-b, radius r). Returns true if it touched.
local function pushOutOfCapsule( p, cap )
	local ax, ay, az = cap.ax, cap.ay, cap.az
	local dx, dy, dz = cap.bx - ax, cap.by - ay, cap.bz - az
	local len2 = dx * dx + dy * dy + dz * dz
	local t = 0
	if len2 > 1e-9 then
		t = ( ( p.x - ax ) * dx + ( p.y - ay ) * dy + ( p.z - az ) * dz ) / len2
		t = math.max( 0, math.min( 1, t ) )
	end
	local qx, qy, qz = ax + dx * t, ay + dy * t, az + dz * t
	local ox, oy, oz = p.x - qx, p.y - qy, p.z - qz
	local d = math.sqrt( ox * ox + oy * oy + oz * oz )
	local r = cap.r + SKIN
	if d >= r then
		return false
	end
	if d < 1e-6 then
		ox, oy, oz, d = 0, 0, 1, 1 -- dead centre: straight up
	end
	local k = r / d
	p.x, p.y, p.z = qx + ox * k, qy + oy * k, qz + oz * k
	return true
end

-- The cinch: pulls a point part of the way toward the capsule's surface (rate: the share
-- of the gap closed this sub-step). A plain position correction, like the strands, so it
-- comes to rest against gravity (moving the previous position too kept the net "moving").
local function cinchPoint( p, cap, rate )
	local ax, ay, az = cap.ax, cap.ay, cap.az
	local dx, dy, dz = cap.bx - ax, cap.by - ay, cap.bz - az
	local len2 = dx * dx + dy * dy + dz * dz
	local t = 0
	if len2 > 1e-9 then
		t = ( ( p.x - ax ) * dx + ( p.y - ay ) * dy + ( p.z - az ) * dz ) / len2
		t = math.max( 0, math.min( 1, t ) )
	end
	local ox, oy, oz = p.x - ( ax + dx * t ), p.y - ( ay + dy * t ), p.z - ( az + dz * t )
	local d = math.sqrt( ox * ox + oy * oy + oz * oz )
	local gap = d - ( cap.r + SKIN )
	if gap <= 0 or d < 1e-6 then
		return
	end
	local k = -gap * rate / d
	p.x, p.y, p.z = p.x + ox * k, p.y + oy * k, p.z + oz * k
end

local function substep( cloth, cap, carry )
	local gravity = GRAVITY
	if RpgConfig and RpgConfig.NET_LAUNCHER and RpgConfig.NET_LAUNCHER.clothGravity then
		gravity = RpgConfig.NET_LAUNCHER.clothGravity
	end
	local g = gravity * STEP * STEP
	for _, p in ipairs( cloth.nodes ) do
		local vx, vy, vz = ( p.x - p.px ) * DAMPING, ( p.y - p.py ) * DAMPING, ( p.z - p.pz ) * DAMPING
		p.px, p.py, p.pz = p.x, p.y, p.z
		p.x, p.y, p.z = p.x + vx, p.y + vy, p.z + vz - g
		if p.onBody and carry then -- resting on the robot: it carries the net along
			p.x, p.y, p.z = p.x + carry.x, p.y + carry.y, p.z + carry.z
			p.px, p.py, p.pz = p.px + carry.x, p.py + carry.y, p.pz + carry.z
		end
	end
	if cap and ( cloth.cinch or 0 ) > 0 then
		local rate = cloth.cinch * ( cloth.cinchRate or 0.08 )
		for _, p in ipairs( cloth.nodes ) do
			cinchPoint( p, cap, rate )
		end
	end
	local rest = cloth.rest
	for _ = 1, ITERATIONS do
		for _, s in ipairs( cloth.strands ) do
			local a, b = cloth.nodes[s[1]], cloth.nodes[s[2]]
			local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
			local d = math.sqrt( dx * dx + dy * dy + dz * dz )
			-- a net only resists stretching: slack strands are left alone
			if d > rest then
				local wsum = a.w + b.w
				local f = ( d - rest ) / ( d * wsum )
				a.x, a.y, a.z = a.x + dx * f * a.w, a.y + dy * f * a.w, a.z + dz * f * a.w
				b.x, b.y, b.z = b.x - dx * f * b.w, b.y - dy * f * b.w, b.z - dz * f * b.w
			end
		end
		for _, p in ipairs( cloth.nodes ) do
			p.onBody = cap and pushOutOfCapsule( p, cap ) or false
			if p.ground and p.z < p.ground + SKIN then
				p.z = p.ground + SKIN
				p.onGround = true
			else
				p.onGround = false
			end
		end
	end
	-- friction: points on a surface lose most of their sliding
	for _, p in ipairs( cloth.nodes ) do
		local f = p.onGround and GROUND_FRICTION or ( p.onBody and BODY_FRICTION or 0 )
		if f > 0 then
			p.px = p.px + ( p.x - p.px ) * f
			p.py = p.py + ( p.y - p.py ) * f
		end
	end
end

-- Advances the net dt seconds. cap: the robot's capsule { ax, ay, az, bx, by, bz, r } or
-- nil; carry: how far the robot moved since the last call { x, y, z } or nil.
function RpgNetCloth.step( cloth, dt, cap, carry )
	cloth.acc = math.min( cloth.acc + dt, STEP * MAX_STEPS )
	if carry then -- builds up until a sub-step uses it
		local c = cloth.carry or { x = 0, y = 0, z = 0 }
		c.x, c.y, c.z = c.x + carry.x, c.y + carry.y, c.z + carry.z
		cloth.carry = c
	end
	local steps = 0
	while cloth.acc >= STEP do
		cloth.acc = cloth.acc - STEP
		substep( cloth, cap, cloth.carry )
		cloth.carry = nil
		steps = steps + 1
	end
	return steps
end

-- Sticking: once the net has draped, each point keeps its place on the robot's body.
-- frame = { ox, oy, oz, x = { x, y, z }, y = {...}, z = {...} }: the body's position and
-- its three unit axes in world space.
function RpgNetCloth.stick( cloth, frame )
	for _, p in ipairs( cloth.nodes ) do
		local dx, dy, dz = p.x - frame.ox, p.y - frame.oy, p.z - frame.oz
		p.lx = dx * frame.x[1] + dy * frame.x[2] + dz * frame.x[3]
		p.ly = dx * frame.y[1] + dy * frame.y[2] + dz * frame.y[3]
		p.lz = dx * frame.z[1] + dy * frame.z[2] + dz * frame.z[3]
	end
	cloth.stuck = true
end

-- Moves a stuck net with the body: every point back to its place on it.
function RpgNetCloth.follow( cloth, frame )
	for _, p in ipairs( cloth.nodes ) do
		p.x = frame.ox + p.lx * frame.x[1] + p.ly * frame.y[1] + p.lz * frame.z[1]
		p.y = frame.oy + p.lx * frame.x[2] + p.ly * frame.y[2] + p.lz * frame.z[2]
		p.z = frame.oz + p.lx * frame.x[3] + p.ly * frame.y[3] + p.lz * frame.z[3]
		if p.ground and p.z < p.ground + SKIN then -- tipping over: the net folds on the ground
			p.z = p.ground + SKIN
		end
		p.px, p.py, p.pz = p.x, p.y, p.z
	end
end

-- The middle of the net (for its light).
-- The fastest point's speed over the last sub-step (m/s): near 0 once the net has settled.
function RpgNetCloth.speed( cloth )
	local most = 0
	for _, p in ipairs( cloth.nodes ) do
		local dx, dy, dz = p.x - p.px, p.y - p.py, p.z - p.pz
		local d = dx * dx + dy * dy + dz * dz
		if d > most then
			most = d
		end
	end
	return math.sqrt( most ) / STEP
end

function RpgNetCloth.centre( cloth )
	local x, y, z = 0, 0, 0
	for _, p in ipairs( cloth.nodes ) do
		x, y, z = x + p.x, y + p.y, z + p.z
	end
	local k = 1 / #cloth.nodes
	return x * k, y * k, z * k
end
