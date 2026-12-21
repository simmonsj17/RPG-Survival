-- RpgModifiers.lua
-- Turns a profile into gameplay modifiers, and does the damage math.
-- Pure Lua: no sm.* calls. Reads RpgConfig and RpgProfile.
--
-- A profile with all stats at 0 must produce identity modifiers (vanilla behaviour).
-- Modifiers are always recomputed from the profile, never stored.

RpgModifiers = {}

local function value( id, rank )
	return RpgConfig.skillValue( id, rank )
end

-- Points after soft caps (see RpgConfig.SOFTCAPS).
function RpgModifiers.effectivePoints( points )
	points = type( points ) == "number" and math.max( 0, points ) or 0
	local effective, from = 0, 0
	for _, band in ipairs( RpgConfig.SOFTCAPS ) do
		if points <= from then
			break
		end
		effective = effective + ( math.min( points, band.upTo ) - from ) * band.rate
		from = band.upTo
	end
	return effective
end
local eff = RpgModifiers.effectivePoints

-- Value of the next point in a stat, as a fraction of a full-rate point (1, 0.5, 0.2, 0).
function RpgModifiers.nextPointRate( points )
	return eff( ( points or 0 ) + 1 ) - eff( points or 0 )
end

-- Skill ranks as a plain map (only learned skills), from a profile or a snapshot.
local function rankMap( skills )
	local ranks = {}
	for id, def in pairs( RpgConfig.SKILLS ) do
		local rank = type( skills ) == "table" and skills[id] or nil
		if type( rank ) == "number" and rank > 0 then
			ranks[id] = math.min( math.floor( rank ), def.maxRank )
		end
	end
	return ranks
end
RpgModifiers.rankMap = rankMap

function RpgModifiers.compute( profile )
	local s = profile.stats
	local cfgStats = RpgConfig.STATS
	local r = rankMap( profile.skills )
	local function v( id ) return value( id, r[id] ) end

	local regenInterval = v( "regeneration" )
	local secondWindMinutes = v( "secondWind" )
	local moveMult, swingMult = RpgModifiers.agility( s.agility, r )

	return {
		skills = r,

		-- Stats (after soft caps); Heavy Swing / Steady Aim multiply with them (added, a few
		-- skill percent were lost next to a big stat bonus)
		meleeDamageMult        = ( 1 + eff( s.strength ) * cfgStats.strength.meleeDamagePerPoint ) * ( 1 + v( "heavySwing" ) ),
		rangedDamageMult       = ( 1 + eff( s.marksmanship ) * cfgStats.marksmanship.rangedDamagePerPoint ) * ( 1 + v( "steadyAim" ) ),
		maxHpBonus             = math.floor( eff( s.vitality ) * cfgStats.vitality.maxHpPerPoint + 0.5 ) + v( "fortitude" ),
		physicalTakenMult      = 1 - eff( s.resistance ) * cfgStats.resistance.physicalResistPerPoint,
		environmentalTakenMult = 1 - eff( s.resistance ) * cfgStats.resistance.environmentalResistPerPoint,
		bonusLootChance        = eff( s.luck ) * cfgStats.luck.bonusLootPerPoint,
		pikeCritChance         = eff( s.luck ) * cfgStats.luck.pikeCritPerPoint,
		moveSpeedMult          = moveMult,
		swingSpeedMult         = swingMult,

		-- Brawler
		resourceDamageMult = 1 + v( "lumberjack" ),
		knockbackChance    = v( "knockback" ),
		executionerMult    = 1 + v( "executioner" ),
		bloodthirstHp      = v( "bloodthirst" ),
		crushingChance     = v( "crushingBlow" ),
		berserkMult        = 1 + v( "berserk" ),
		-- Marksman
		longShotMult       = 1 + v( "longShot" ),
		pointBlankMult     = 1 + v( "pointBlank" ),
		dodgeChance        = v( "dodge" ),
		staggerAmount      = v( "staggerShot" ),
		ammoSaveChance     = v( "ammoSaver" ),
		criticalChance     = v( "criticalShot" ),
		criticalMult       = v( "deadeye" ),
		jumpMult           = 1 + v( "springStep" ),
		-- Mechanic
		fallDamageMult     = 1 - v( "ironLegs" ),
		foodHealMult       = 1 + v( "heartyEater" ),
		oxygenMult         = 1 + v( "deepBreath" ),
		poisonMult         = 1 - v( "antitoxin" ),
		lastStandMult      = 1 - v( "lastStand" ),
		unshakable         = v( "unshakable" ) == true,
		hazardImmunity     = v( "hazardImmunity" ) == true,
		elementalWard      = v( "elementalWard" ) == true,
		craftDiscount      = v( "thriftyCrafting" ),
		handRefineSpeedMult = 1 + v( "quickHands" ),
		handRefineYield    = v( "carefulCuts" ),
		refineSpeedMult    = 1 + v( "quickRefining" ),
		refineYield        = v( "richYield" ),
		regen              = regenInterval ~= 0 and {
			hp = 1, intervalTicks = math.floor( regenInterval * 40 + 0.5 ), delayTicks = RpgConfig.REGEN_DELAY_TICKS,
		} or nil,
		secondWindCooldownTicks = secondWindMinutes ~= 0 and secondWindMinutes * 60 * 40 or nil,
	}
end

-- Engine type checks (the engine's type() names userdata). Replaceable in tests.
function RpgModifiers.isUnit( x )
	return type( x ) == "Unit"
end

-- A robot/creature body (not a player's) -- e.g. a Totebot ramming you.
function RpgModifiers.isRobotCharacter( x )
	if type( x ) ~= "Character" then
		return false
	end
	local ok, isPlayer = pcall( function() return x:isPlayer() end )
	return ok and isPlayer == false
end

-- Second Wind: the damage that leaves exactly 1 HP, if this hit would knock out.
-- takenMult: vanilla's difficulty multiplier, applied after us.
function RpgModifiers.secondWind( damage, hp, takenMult )
	takenMult = ( type( takenMult ) == "number" and takenMult > 0 ) and takenMult or 1
	if type( damage ) ~= "number" or type( hp ) ~= "number" or hp <= 1 or damage * takenMult < hp then
		return nil
	end
	return ( hp - 1 ) / takenMult
end

-- Move and swing speed from Agility points and Swift Strikes (the client has the
-- snapshot, not the mods). skills: rank map (optional).
function RpgModifiers.agility( points, skills )
	points = type( points ) == "number" and points or 0
	local cfg = RpgConfig.STATS.agility
	local e = eff( points )
	local swift = value( "swiftStrikes", type( skills ) == "table" and skills.swiftStrikes or 0 )
	return 1 + e * cfg.moveSpeedPerPoint, 1 + e * cfg.swingSpeedPerPoint + swift
end

-- Max HP: vanilla's own value (100, +25 with the food perk) plus Vitality.
function RpgModifiers.maxHp( vanillaMaxHp, mods )
	return vanillaMaxHp + ( mods and mods.maxHpBonus or 0 )
end

-- Damage source for the incoming-damage rules. Vanilla labels robot shots and falls
-- "shock" too, so hits that arrived as a projectile/melee/explosion/collision are
-- always physical; otherwise the vanilla source decides.
function RpgModifiers.damageSource( source, physicalHit )
	if physicalHit then
		return "impact"
	end
	return source
end

-- Is this damage source environmental rather than physical? (Resistance reduces both, by different amounts.)
function RpgModifiers.isEnvironmental( source )
	return source ~= nil and RpgConfig.ENVIRONMENTAL_SOURCES[source] == true
end

-- Damage the player takes.
--   ctx.source  : vanilla source string (nil for robot hits/projectiles/explosions)
--   ctx.fromUnit: true when a robot/creature dealt the hit (only these can be dodged)
--   ctx.roll    : random number in [0,1) supplied by the caller (keeps this pure)
--   ctx.hpFraction: the player's hp / maxhp before the hit (Last Stand), nil if unknown
-- Returns finalDamage, outcome ("dodged", "immune" or nil).
function RpgModifiers.incomingDamage( mods, damage, ctx )
	if type( damage ) ~= "number" or damage <= 0 then
		return damage, nil
	end
	ctx = ctx or {}
	local source = ctx.source

	local lastStand = 1
	if type( ctx.hpFraction ) == "number" and ctx.hpFraction < RpgConfig.LOW_HP_FRACTION then
		lastStand = mods.lastStandMult
	end

	if RpgModifiers.isEnvironmental( source ) then
		if mods.hazardImmunity and RpgConfig.HAZARD_IMMUNE_SOURCES[source] then
			return 0, "immune"
		end
		if mods.elementalWard and RpgConfig.WARD_IMMUNE_SOURCES[source] then
			return 0, "immune"
		end
		local result = damage * mods.environmentalTakenMult
		if RpgConfig.POISON_SOURCES[source] then
			result = result * mods.poisonMult
		end
		return result * lastStand, nil
	end

	if ctx.fromUnit and mods.dodgeChance > 0 and type( ctx.roll ) == "number" and ctx.roll < mods.dodgeChance then
		return 0, "dodged"
	end
	return damage * mods.physicalTakenMult * lastStand, nil
end

-- Melee damage the player deals to a robot/creature.
-- targetHpFraction: target's hp / maxhp before the hit (nil if unknown).
-- roll: random number in [0,1) for Crushing Blow (nil: no crit).
-- recentlyHurt: the attacker took damage in the last few seconds (Berserk).
function RpgModifiers.meleeDamage( mods, damage, targetHpFraction, roll, recentlyHurt )
	local result = damage * mods.meleeDamageMult
	if type( targetHpFraction ) == "number" and targetHpFraction < RpgConfig.LOW_HP_FRACTION then
		result = result * mods.executionerMult
	end
	if recentlyHurt then
		result = result * mods.berserkMult
	end
	if type( roll ) == "number" and roll < mods.crushingChance then
		result = result * 2
	end
	return result
end

-- Ranged damage the player deals to a robot/creature.
-- distance: metres between shooter and target (nil if unknown).
-- roll: random number in [0,1) for Critical Shot (nil: no crit).
function RpgModifiers.rangedDamage( mods, damage, distance, roll )
	local result = damage * mods.rangedDamageMult
	if type( distance ) == "number" then
		if distance >= RpgConfig.LONG_SHOT_DISTANCE then
			result = result * mods.longShotMult
		elseif distance <= RpgConfig.POINT_BLANK_DISTANCE then
			result = result * mods.pointBlankMult
		end
	end
	if type( roll ) == "number" and roll < mods.criticalChance then
		result = result * mods.criticalMult
	end
	return result
end

-- Snapshot of numbers for the UI (sent to the owning client only).
function RpgModifiers.describe( profile )
	local level, into, need = RpgProgression.progress( profile.xp )
	local stats = {}
	for _, key in ipairs( RpgConfig.STAT_ORDER ) do
		stats[key] = profile.stats[key]
	end
	return {
		level = level,
		xp = profile.xp,
		xpIntoLevel = into,
		xpForLevel = need,
		atCap = level >= RpgConfig.LEVEL_CAP,
		unspent = RpgProfile.unspentPoints( profile ),
		skillUnspent = RpgProfile.unspentSkillPoints( profile ),
		stats = stats,
		skills = rankMap( profile.skills ),
	}
end
