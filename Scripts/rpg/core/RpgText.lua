-- RpgText.lua
-- Player-facing text built from RpgConfig, so the UI never disagrees with the rules.
-- Pure Lua: no sm.* calls.

RpgText = {}

local function pct( fraction )
	local value = fraction * 100
	if math.abs( value - math.floor( value + 0.5 ) ) < 1e-6 then
		return string.format( "%d%%", math.floor( value + 0.5 ) )
	end
	return string.format( "%.1f%%", value )
end

-- Current effect of `points` in `stat`, e.g. "+24% melee damage".
function RpgText.statEffect( stat, points )
	local def = RpgConfig.STATS[stat]
	if not def then
		return ""
	end
	local e = RpgModifiers.effectivePoints( points ) -- after soft caps
	if stat == "strength" then
		return "+" .. pct( e * def.meleeDamagePerPoint ) .. " melee damage"
	elseif stat == "agility" then
		return "+" .. pct( e * def.moveSpeedPerPoint ) .. " move speed, +" .. pct( e * def.swingSpeedPerPoint ) .. " swing speed"
	elseif stat == "vitality" then
		return "+" .. math.floor( e * def.maxHpPerPoint + 0.5 ) .. " max HP"
	elseif stat == "marksmanship" then
		return "+" .. pct( e * def.rangedDamagePerPoint ) .. " ranged damage"
	elseif stat == "luck" then
		return "+" .. pct( e * def.bonusLootPerPoint ) .. " bonus loot, +" .. pct( e * def.pikeCritPerPoint ) .. " pike crit chance"
	elseif stat == "resistance" then
		return "-" .. pct( e * def.physicalResistPerPoint ) .. " physical, -" .. pct( e * def.environmentalResistPerPoint ) .. " environmental damage"
	end
	return ""
end

-- Skills ------------------------------------------------------------------------------

local function number( n )
	if math.abs( n - math.floor( n + 0.5 ) ) < 1e-6 then
		return tostring( math.floor( n + 0.5 ) )
	end
	return string.format( "%.1f", n )
end

-- A skill's value at `rank`, formatted: "15%", "3 HP"-style numbers, "2.5 s", "x2.5".
function RpgText.skillValueText( id, rank )
	local def = RpgConfig.SKILLS[id]
	if not def or not def.fmt then
		return ""
	end
	local v = RpgConfig.skillValue( id, rank )
	if def.fmt == "pct" then
		return pct( v )
	elseif def.fmt == "sec" then
		return number( v ) .. " s"
	elseif def.fmt == "min" then
		return number( v ) .. " min"
	elseif def.fmt == "mult" then
		return "x" .. number( v )
	end
	return number( v )
end

-- What the skill does at `rank` (rank 0 shows rank 1), e.g. "+15% melee damage".
function RpgText.skillEffect( id, rank )
	local def = RpgConfig.SKILLS[id]
	if not def then
		return ""
	end
	rank = math.max( 1, math.min( type( rank ) == "number" and rank or 1, def.maxRank ) )
	if not def.fmt then
		return def.text
	end
	return ( string.gsub( def.text, "%%s", ( string.gsub( RpgText.skillValueText( id, rank ), "%%", "%%%%" ) ), 1 ) )
end

-- Why a skill can't be learned, for the details panel ("" when it can).
function RpgText.skillBlockerLine( id, blocker )
	local def = RpgConfig.SKILLS[id]
	if not def or not blocker then
		return ""
	end
	if blocker == "max_rank" then
		return "Fully learned"
	elseif blocker == "level" then
		return "Needs character level " .. RpgConfig.SKILL_TIER_LEVELS[def.tier]
	elseif blocker == "requires" then
		local names = {}
		for _, req in ipairs( def.requires or {} ) do
			names[#names + 1] = RpgConfig.SKILLS[req] and RpgConfig.SKILLS[req].name or req
		end
		return "Needs " .. table.concat( names, ", " )
	elseif blocker == "not_enough_points" then
		return "No skill points left"
	end
	return tostring( blocker )
end

-- Skills of a tree, in tier then column order.
function RpgText.skillsInTree( tree )
	local list = {}
	for id, def in pairs( RpgConfig.SKILLS ) do
		if def.tree == tree then
			list[#list + 1] = id
		end
	end
	table.sort( list, function( a, b )
		local da, db = RpgConfig.SKILLS[a], RpgConfig.SKILLS[b]
		if da.tier ~= db.tier then
			return da.tier < db.tier
		end
		return da.col < db.col
	end )
	return list
end

-- Points spent in a tree, from a rank map.
function RpgText.treePoints( tree, skills )
	local n = 0
	for _, id in ipairs( RpgText.skillsInTree( tree ) ) do
		n = n + ( type( skills ) == "table" and skills[id] or 0 )
	end
	return n
end

-- XP line for the HUD / menu, e.g. "120 / 533 XP" or "MAX LEVEL".
function RpgText.xpLine( snapshot )
	if snapshot.atCap then
		return "MAX LEVEL"
	end
	return snapshot.xpIntoLevel .. " / " .. snapshot.xpForLevel .. " XP"
end
