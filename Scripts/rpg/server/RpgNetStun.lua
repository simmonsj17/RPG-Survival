-- RpgNetStun.lua
-- Gives each robot class players fight (RpgConfig.KILL_XP) an event, sv_e_rpgNetStun, that
-- knocks it down for the Shock Net Launcher's stun. Vanilla's own sv_e_tumble only starts
-- a tumble that is not already running; this one also lengthens a running tumble (the
-- net's shock may already have knocked the robot over), so it stays down the full time.
-- Robots without vanilla's tumble (no initTumble) are left standing.

RpgNetStun = RpgNetStun or {}
RpgNetStun.VERSION = 1
local TAG = "[RPG]"

local function makeHandler( className )
	return function( unitSelf, params )
		if type( params ) ~= "table" or not unitSelf.canTumble or not unitSelf.tumbleReset or not unitSelf.idleState then
			return
		end
		local ok, err = pcall( function()
			local character = unitSelf.unit.character
			if not character or not sm.exists( character ) then
				return
			end
			local ticks = RpgNet.stunTicks( className )
			-- vanilla startTumble (unit_util.lua), but a running tumble gets the full time too
			if not character:isTumbling() then
				character:setTumbling( true )
				if unitSelf.currentState then
					unitSelf.currentState:stop()
				end
				unitSelf.currentState = unitSelf.idleState
				unitSelf.currentState:start()
			end
			unitSelf.tumbleReset:start( ticks )
			if params.velocity then
				character:applyTumblingImpulse( params.velocity * character.mass )
			end
		end )
		if not ok then
			print( TAG, "net stun failed on", className, err )
		end
	end
end

-- Installs the event on every listed class that is loaded (again after a reload).
function RpgNetStun.ensure()
	local added = nil
	for className in pairs( RpgConfig.KILL_XP ) do
		local cls = _G[className]
		-- (a subclass inherits its parent's markers, so the class name is checked too)
		if type( cls ) == "table" and ( cls.rpg_netStunVersion ~= RpgNetStun.VERSION or cls.rpg_netStunClass ~= className ) then
			cls.sv_e_rpgNetStun = makeHandler( className )
			cls.rpg_netStunVersion = RpgNetStun.VERSION
			cls.rpg_netStunClass = className
			added = added or {}
			added[#added + 1] = className
		end
	end
	if added then
		table.sort( added )
		print( TAG, "net stun:", table.concat( added, ", " ) )
	end
	return added
end
