-- RpgFx.lua
-- Short one-shot effects that are cut off after a set time (particles fade on stop).
-- Timed by game tick, so calling update from several scripts in one frame is harmless.

RpgFx = RpgFx or {}
RpgFx.active = RpgFx.active or {}

function RpgFx.play( name, point, seconds )
	local ok, effect = pcall( sm.effect.createEffect, name )
	if not ok or not effect then
		print( "[RPG]", "effect missing:", name, tostring( effect ) )
		return nil
	end
	effect:setPosition( point )
	effect:start()
	RpgFx.active[#RpgFx.active + 1] = { effect = effect, untilTick = sm.game.getCurrentTick() + math.ceil( ( seconds or 0.35 ) * 40 ) }
	return effect
end

function RpgFx.update()
	local now = sm.game.getCurrentTick()
	local list = RpgFx.active
	for i = #list, 1, -1 do
		local h = list[i]
		if now >= h.untilTick then
			if sm.exists( h.effect ) then
				h.effect:stop()
				h.effect:destroy()
			end
			table.remove( list, i )
		end
	end
end
