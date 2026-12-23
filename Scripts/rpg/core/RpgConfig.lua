-- RpgConfig.lua
-- Every tunable number in the RPG system. Pure data: no sm.* calls.
-- Values are starting points from SCOPE.md; the balance pass changes them here only.

RpgConfig = {}

RpgConfig.SCHEMA_VERSION = 1

-- Progression ------------------------------------------------------------------

RpgConfig.LEVEL_CAP = 30 -- lowered from 50 on 2026-12-15
RpgConfig.POINTS_PER_LEVEL = 5 -- 145 points at level 30 (3 from 2026-12-15 to 2026-12-21)
RpgConfig.STAT_CAP = 50

-- XP needed to go from `level` to `level + 1`.
-- Early levels are quick; from level 20 on costs double (the run to the cap; higher-level
-- and elite kills pay more to match). The x2.5 band from 35 is unused while the cap is 30.
function RpgConfig.levelCost( level )
	local n = level - 1
	local cost = math.floor( 60 + 30 * n + 2.5 * n * n + 0.5 )
	if level >= 35 then
		cost = math.floor( cost * 2.5 + 0.5 )
	elseif level >= 20 then
		cost = cost * 2
	end
	return cost
end

-- Knockout: lose this fraction of the current level's cost (never drops a level).
RpgConfig.KNOCKOUT_XP_LOSS_FRACTION = 0.10

-- Respec price, paid in items by the game adapter. Item key resolved there.
RpgConfig.RESPEC_COST = { item = "component_kit", quantity = 5 } -- free with an unlimited inventory

-- Stats ------------------------------------------------------------------------

-- Display order and the only valid stat keys.
-- Endurance was merged into Resistance on 2026-12-15: saved Endurance points are dropped
-- by RpgProfile.sanitize and come back as unspent points.
RpgConfig.STAT_ORDER = { "strength", "agility", "vitality", "marksmanship", "resistance", "luck" }

RpgConfig.STATS = {
	-- raised about a third on 2026-12-21 (was 0.03 / 0.01, 0.015 / 3 / 0.03 / 0.010, 0.016 / 0.015)
	strength     = { name = "Strength",     meleeDamagePerPoint = 0.04 },
	agility      = { name = "Agility",      moveSpeedPerPoint = 0.012, swingSpeedPerPoint = 0.02 },
	vitality     = { name = "Vitality",     maxHpPerPoint = 4 },
	marksmanship = { name = "Marksmanship", rangedDamagePerPoint = 0.04 },
	resistance   = { name = "Resistance",   physicalResistPerPoint = 0.012, environmentalResistPerPoint = 0.02 },
	-- chance that a robot you kill or a loot crate you break drops a second loot roll
	luck         = { name = "Luck",         bonusLootPerPoint = 0.02, pikeCritPerPoint = 0.01 }, -- pike crits: 2026-12-21
}
-- Agility x Adrenaline move speed never goes past this (vanilla collision damage starts at
-- about 18 m/s; the design keeps the total near 1.56x). At the 2026-12-21 values the two
-- multiply to 1.86x at their maximums, so the cap decides there.
RpgConfig.MAX_MOVE_SPEED_MULT = 1.6

-- Luck counts for loot crates broken within this many metres of the player.
RpgConfig.LUCK_CRATE_RADIUS = 15

-- Weapons ----------------------------------------------------------------------------------

-- Thunder Cleaver: a sledgehammer that can be thrown with right click and flies back.
-- Left click is the vanilla sledgehammer swing. The thrown hit is a sledgehammer melee
-- hit at the impact point, so Strength and the melee skills apply to it.
RpgConfig.THROW_HAMMER = {
	damage = 30,          -- vanilla sledgehammer swing is 20
	speed = 32,           -- m/s outbound
	returnSpeed = 40,     -- m/s on the way back
	maxRange = 24,        -- turns back here if it hits nothing
	hitRadius = 0.35,     -- sphere cast radius while flying
	spinPerSecond = 3,    -- turns per second
	spinDirection = -1,   -- 1 or -1: which way it turns (-1 chosen in game 2026-12-16)
	spinStyle = "tumble", -- "tumble": end over end (hammer); "drill": around the flight line (spears)
	modelAxis = 3,        -- handle -> head axis of the model, index into RpgThrow.AXES (+Y, found in game 2026-12-16)
	faceAxis = 1,         -- the head's striking-face axis, index into RpgThrow.AXES (+Z: the head is longest along Z)
	rollDegrees = 0,      -- extra roll around the handle; /rpghammerroll steps it by 90
	hitEffectSeconds = 0.35, -- the lightning burst is cut off after this
	-- battery coil: a charged strike (swing or throw) adds shock damage and the big blue
	-- shock; empty, it only sparks. An empty coil loads a battery from the inventory.
	chargePerBattery = 20,
	chargedBonusDamage = 15,
	batteryUuid = "910a7f2c-52b0-46eb-8873-ad13255539af", -- obj_consumable_battery
	swingReach = 2.0,     -- metres: a left-click swing hits this far (vanilla sledgehammer: 3); hits crackle with lightning
	swingDamage = 20,     -- a left-click swing (vanilla sledgehammer: 20)
	swingFxCooldown = 0.25, -- server: at most one swing lightning per this many seconds
	modelScale = 0.5,     -- size of the flying hammer; /rpghammersize steps through RpgThrow.SCALES
	cooldown = 0.5,       -- seconds after the catch before the next throw
	maxFlightSeconds = 6, -- safety: a flight older than this ends at once
	hitSlack = 6,         -- metres of lag allowed when the server checks the hit point
	uuid = "40436bdb-695f-4c7a-b53a-912ba4ba1aae",
}

-- Shock Net Launcher: fires an electric net (on the vanilla spudgun's model and hold).
-- A robot it hits takes a small shock, is knocked down and stays trapped under a
-- crackling blue net for stunSeconds (bosses for bossStunSeconds). Runs on batteries:
-- shotsPerBattery shots per battery, loaded from the inventory when empty.
RpgConfig.NET_LAUNCHER = {
	damage = 10,          -- the shock on a hit
	stunSeconds = 5,      -- knocked down and trapped this long
	bossStunSeconds = 2,  -- for the classes in bossClasses
	bossClasses = { FarmbotUnit = true },
	shotsPerBattery = 5,
	reloadSeconds = 1.2,  -- between shots
	speed = 30,           -- m/s
	gravity = 4,          -- m/s^2 drop, a gentle arc
	maxRange = 40,        -- the net falls apart past this
	hitRadius = 0.4,      -- sphere cast radius of the flying net
	knockSpeed = 2,       -- push along the shot when it lands (m/s)
	knockLift = 2,        -- and up
	netStyle = "cloth",   -- trapped net: "cloth" (a fake cloth falling over the robot) or "dome" (one mesh)
	clothGrid = 9,        -- cloth: points per side (9 x 9 points, 144 strands)
	clothSide = 2.2,      -- cloth: side = this x the net width below
	clothCinchSeconds = 0.4, -- cloth: once it touches the robot, the net tightens around it, ramping up over this long
	clothCinchRate = 0.08, -- cloth: at full cinch, the share of each point's gap to the robot closed per 1/60 s
	clothTiltScale = 1.6, -- cloth: the knocked-down robot's tilt x this (its body tips ~60 degrees while the model lies flat)
	clothGravity = 6,     -- cloth: m/s^2 pulling the net down onto the robot (12 dropped it too fast)
	clothBodyScale = 1.1, -- cloth: the robot's capsule radius x this (bots are wider than their capsule)
	clothLockSeconds = 0.5, -- cloth: locks to the body this long after it first touches the robot (draped and cinched), then tips over with it
	clothStickMaxSeconds = 3.0, -- cloth: locks by then whatever happens (a net that never touches the robot)
	netScale = 0.6,       -- trapped net width (dome: its radius) = this x the robot's height
	netHeight = 0.45,     -- and its height = this x the robot's height
	netRadiusScale = 1.6, -- cloth: net width is at least the robot's capsule radius x this (wide robots, the Farmbot)
	netMinWidth = 0.9,    -- metres, for small robots (0.7 looked small on a Totebot; cloth side = 0.9 x 2.2 = 2 m)
	netMinHeight = 0.6,
	flightScale = 0.06,   -- the net leaves the muzzle bundled up this small...
	flightOpenScale = 0.55, -- ...and opens to this (dome radius, metres) as it flies
	flightOpenDelay = 0.08, -- stays bundled this long after leaving the muzzle...
	flightOpenSeconds = 0.5, -- ...then opens in this long (eased; 0.3 looked too quick)
	uuid = "bb43c76b-4273-4da7-acfa-aee0a7ccb14b",
	proxyUuid = "a322eb14-62c9-4830-b258-62eb179a4b55", -- obj_rpg_tool_shock_launcher (rpg_tool_parts: draws the dropped launcher; was the vanilla spudgun part)
}

-- Level rewards: craftbot blueprints (owner, 2026-12-21; until then the item itself was
-- given). Reaching the level unlocks the recipe for the world (vanilla's recipe unlocks
-- are shared, so in co-op the first player there unlocks it for both); each player gets
-- the yellow banner once, when they reach it (the key is a quest-style flag).
-- Bearing SMG (owner, 2026-12-22): full auto, 19 damage a shot (the spudgun does 25),
-- faster than the potato gatling (10/s), a 16-round magazine and a 1 s reload with a
-- counter and reload bar on screen. Fires Bearing Rounds (its own item: vanilla bearings
-- stack only to 20), 16 crafted from one Bearing. The server fires every shot (vanilla's
-- customProjectileAttack) after checking the owner, the magazine and the fire rate, and
-- spends the round itself.
RpgConfig.BEARING_SMG = {
	uuid = "dc90c3a5-ebec-4f11-982e-743fdadc609f",
	proxyUuid = "d034f974-c226-4494-b504-312df9feef74",      -- stand-in part when dropped
	roundsUuid = "5cc30487-12cf-4991-832d-76877be93139",     -- Bearing Rounds
	projectileUuid = "5a8e1193-597b-4b88-b02b-75cd3dc05535", -- Projectiles/projectiles.projectileset
	damage = 19,
	shotsPerSecond = 12,
	magazine = 16,
	reloadSeconds = 1.0,
	fireVelocity = 130,  -- m/s, the spudgun's
	spread = 2.5,        -- degrees from the hip
	aimSpread = 0.8,     -- degrees aiming
	burstCredit = 2,     -- shots the server lets arrive together (network bunching)
	maxStartDistance = 3, -- the client's muzzle must be this close to the character (metres)
}

RpgConfig.LEVEL_REWARDS = {
	{ level = 5, key = "rpgBlueprint:netLauncher", uuid = "bb43c76b-4273-4da7-acfa-aee0a7ccb14b", name = "Shock Net Launcher" },
	{ level = 8, key = "rpgBlueprint:thunderCleaver", uuid = "40436bdb-695f-4c7a-b53a-912ba4ba1aae", name = "Thunder Cleaver" },
	{ level = 10, key = "rpgBlueprint:scrapfangPike", uuid = "d0c5731d-741e-4f83-8076-378ee30b7152", name = "Scrapfang Pike" },
	{ level = 10, key = "rpgBlueprint:recycler", uuid = "9a0eb38b-cd2b-4f8b-8b86-a9f6e75973cc", name = "Recycler" },
	{ level = 12, key = "rpgBlueprint:bearingSmg", uuid = "dc90c3a5-ebec-4f11-982e-743fdadc609f", name = "Bearing SMG" },
	{ level = 12, key = "rpgBlueprint:bearingRounds", uuid = "5cc30487-12cf-4991-832d-76877be93139", name = "Bearing Rounds" },
}
-- Craftbot recipes open from the start.
RpgConfig.START_RECIPES = { "dd441fa0-65c8-4e1c-a06b-fff74bc61d03" } -- Big Fuel Tank

-- Scrapfang Pike: a spear held out in front in both hands (the potato rifle's hold).
-- Left click jabs. Holding right click braces and charges; releasing lunges with a
-- server-side melee hit whose damage grows with the charge time (measured by the
-- server), so Strength and the melee skills apply. It glints when fully charged.
RpgConfig.PIKE = {
	jabDamage = 20,       -- left click (the sledgehammer swing is 20)
	jabCooldown = 0.45,   -- seconds between jabs
	chargeSeconds = 1.2,  -- hold this long for a full charge (the glint)
	minDamage = 15,       -- a lunge released at once
	maxDamage = 55,       -- a full charge
	lungePushMin = 5,     -- forward shove on a quick-release lunge (x character mass; a blue totebot's retaliation shove is 20)
	lungePushMax = 15,    -- ... and on a full charge
	lungeLift = 1.5,      -- a little upward, so the ground doesn't eat the shove
	reach = 3.1,          -- metres (the sledgehammer reaches 3)
	cooldown = 0.6,       -- seconds after a lunge before the next jab or charge
	maxHoldSeconds = 30,  -- server: a charge held longer than this is dropped
	strikeDelay = 0.08,   -- seconds from the click to the hit (the spear's thrust)
	shineSeconds = 0.6,   -- the full-charge glint is cut off after this
	uuid = "d0c5731d-741e-4f83-8076-378ee30b7152",
	critMult = 2,         -- a critical hit doubles the strike
	baseCritChance = 0.12, -- every strike's crit chance; Luck adds STATS.luck.pikeCritPerPoint on top
}

-- Soft caps (Dark Souls style): the per-point values above are paid in full up to 20
-- points, at half rate up to 40, at a fifth up to the cap of 50. Early points are big;
-- the last ten still help, but spreading points beats stacking one stat only so far.
-- 50 points = 20 + 10 + 2 = 32 "effective" points.
RpgConfig.SOFTCAPS = {
	{ upTo = 20, rate = 1.0 },
	{ upTo = 40, rate = 0.5 },
	{ upTo = 50, rate = 0.2 },
}

-- Skill trees (Diablo 2 style) -------------------------------------------------------
-- 1 skill point per level gained (29 by level 30). Three trees of 6 tiers; a tier opens
-- at its character level. A skill needs at least 1 rank in each skill it `requires`.
-- Each rank adds `perRank` (or picks byRank[rank]); `fmt` says how the UI shows it:
--   pct = percentage, num = plain number, sec/min = time from byRank, nil = on/off.
-- There are ~128 ranks in all: a build fills about one tree, or dips into two.
RpgConfig.SKILL_POINTS_PER_LEVEL = 1
-- Two rows per set: level 1, 10, 20. Until 2026-12-21 it was 1, 15, 30, but 30 is the
-- cap, so the top rows only took points saved up for the end; at 20 they're a goal on
-- the way. No prerequisites.
RpgConfig.SKILL_TIER_LEVELS = { 1, 1, 10, 10, 20, 20 }
RpgConfig.SKILL_COLUMNS = 3

RpgConfig.SKILL_TREE_ORDER = { "brawler", "marksman", "mechanic" }
RpgConfig.SKILL_TREES = {
	brawler  = { name = "Brawler",  blurb = "Sledgehammer fighting" },
	marksman = { name = "Marksman", blurb = "Potato guns and footwork" },
	mechanic = { name = "Mechanic", blurb = "Toughness, hazards and the workshop" },
}

-- Knockback only tumbles these (small robots); others just take the hit.
RpgConfig.KNOCKBACK_CLASSES = {
	TapebotUnit = true, HaybotUnit = true,
	TotebotGreenUnit = true, TotebotLeafUnit = true, TotebotRedUnit = true, TotebotBlueUnit = true, TotebotYellowUnit = true,
}

RpgConfig.HURT_WINDOW_TICKS = 5 * 40   -- Adrenaline / Berserk: "after taking damage"
RpgConfig.LOW_HP_FRACTION = 0.25       -- Executioner (robot) / Last Stand (player)
RpgConfig.LONG_SHOT_DISTANCE = 15      -- metres
RpgConfig.POINT_BLANK_DISTANCE = 6     -- metres
RpgConfig.REGEN_DELAY_TICKS = 5 * 40
RpgConfig.WORKSHOP_RANGE = 40            -- metres: Quick Refining / Rich Yield reach a refinery bot this close

-- 2026-12-21 review: low-rank values too small to notice were raised (Heavy Swing and
-- Steady Aim 5% -> 8% and now multiply with Strength / Marksmanship instead of adding;
-- Executioner 15 -> 25%, Spring Step 4 -> 8%, Swift Strikes and Adrenaline 4 -> 7%,
-- Dodge 3 -> 5%, Crushing Blow and Critical Shot 4 -> 6%, Bloodthirst 1 -> 2 HP,
-- Last Stand 6 -> 10%).
RpgConfig.SKILLS = {
	-- Brawler ------------------------------------------------------------------------
	heavySwing   = { tree = "brawler", tier = 1, col = 1, maxRank = 5, name = "Heavy Swing",
		perRank = 0.08, fmt = "pct", text = "+%s melee damage" },
	lumberjack   = { tree = "brawler", tier = 1, col = 2, maxRank = 5, name = "Lumberjack",
		-- every rank removes a hit somewhere (vanilla: a trunk takes 3 hits of 34, a stone or
		-- burnt tree 4 of 25, all 100 HP): x1.35 stones 3 hits, x1.5 trees 2, x2 stones 2,
		-- x3 trees 1, x4 stones 1. (+10% a rank changed nothing until rank 5.)
		byRank = { 0.35, 0.5, 1.0, 2.0, 3.0 }, fmt = "pct", text = "Hammer hits on trees and stones deal +%s damage" },
	swiftStrikes = { tree = "brawler", tier = 1, col = 3, maxRank = 5, name = "Swift Strikes",
		perRank = 0.07, fmt = "pct", text = "+%s hammer swing speed" },
	-- 34/67/100% until 2026-12-21 (owner: far too strong at max), and it worked on every robot
	knockback    = { tree = "brawler", tier = 2, col = 1, maxRank = 3, name = "Knockback",
		byRank = { 0.10, 0.20, 0.30 }, fmt = "pct", text = "%s chance a hammer hit knocks a small robot back (Tapebot, Haybot, Totebots)" },
	executioner  = { tree = "brawler", tier = 3, col = 1, maxRank = 5, name = "Executioner",
		perRank = 0.25, fmt = "pct", text = "+%s melee damage to robots under 25% HP" },
	bloodthirst  = { tree = "brawler", tier = 3, col = 2, maxRank = 5, name = "Bloodthirst",
		perRank = 2, fmt = "num", text = "Hammer hits on robots heal you %s HP" },
	crushingBlow = { tree = "brawler", tier = 3, col = 3, maxRank = 5, name = "Crushing Blow",
		perRank = 0.06, fmt = "pct", text = "%s chance a hammer hit deals double damage" },
	adrenaline   = { tree = "brawler", tier = 5, col = 1, maxRank = 5, name = "Adrenaline",
		perRank = 0.07, fmt = "pct", text = "+%s move and swing speed for 5 s after taking damage" },
	berserk      = { tree = "brawler", tier = 5, col = 2, maxRank = 5, name = "Berserk",
		perRank = 0.08, fmt = "pct", text = "+%s melee damage for 5 s after taking damage" },

	-- Marksman -----------------------------------------------------------------------
	steadyAim    = { tree = "marksman", tier = 1, col = 1, maxRank = 5, name = "Steady Aim",
		perRank = 0.08, fmt = "pct", text = "+%s ranged damage" },
	springStep   = { tree = "marksman", tier = 1, col = 2, maxRank = 5, name = "Spring Step",
		perRank = 0.08, fmt = "pct", text = "+%s jump height" },
	longShot     = { tree = "marksman", tier = 1, col = 3, maxRank = 5, name = "Long Shot",
		perRank = 0.06, fmt = "pct", text = "+%s ranged damage to targets over 15 m away" },
	pointBlank   = { tree = "marksman", tier = 2, col = 1, maxRank = 5, name = "Point Blank",
		perRank = 0.08, fmt = "pct", text = "+%s ranged damage to targets within 6 m" },
	dodge        = { tree = "marksman", tier = 2, col = 2, maxRank = 5, name = "Dodge",
		perRank = 0.05, fmt = "pct", text = "%s chance to avoid a robot hit" },
	staggerShot  = { tree = "marksman", tier = 3, col = 1, maxRank = 3, name = "Stagger Shot",
		byRank = { 0.35, 0.7, 1.0 }, fmt = "pct", text = "Shots add %s of a full stagger to robots" },
	ammoSaver    = { tree = "marksman", tier = 3, col = 2, maxRank = 5, name = "Ammo Saver",
		perRank = 0.06, fmt = "pct", text = "%s chance a shot uses no ammo" },
	criticalShot = { tree = "marksman", tier = 3, col = 3, maxRank = 5, name = "Critical Shot",
		perRank = 0.06, fmt = "pct", text = "%s chance a shot deals double damage" },
	fleetFooted  = { tree = "marksman", tier = 4, col = 1, maxRank = 1, name = "Fleet Footed", -- tier 5 until 2026-12-21: a convenience, not a capstone
		text = "Water and goop no longer slow you down" },
	deadeye      = { tree = "marksman", tier = 5, col = 1, maxRank = 5, name = "Deadeye",
		perRank = 0.25, base = 2, fmt = "mult", text = "Critical shots deal %s damage" },

	-- Mechanic -----------------------------------------------------------------------
	ironLegs     = { tree = "mechanic", tier = 1, col = 1, maxRank = 5, name = "Iron Legs",
		perRank = 0.12, fmt = "pct", text = "-%s fall damage" },
	heartyEater  = { tree = "mechanic", tier = 1, col = 2, maxRank = 5, name = "Hearty Eater",
		perRank = 0.10, fmt = "pct", text = "Food heals %s more" },
	deepBreath   = { tree = "mechanic", tier = 3, col = 3, maxRank = 5, name = "Deep Breath",
		perRank = 0.20, fmt = "pct", text = "+%s oxygen" },
	regeneration = { tree = "mechanic", tier = 2, col = 1, maxRank = 5, name = "Regeneration",
		byRank = { 3, 2.5, 2, 1.5, 1 }, fmt = "sec", text = "Regain 1 HP every %s after 5 s without damage" },
	antitoxin    = { tree = "mechanic", tier = 4, col = 3, maxRank = 5, name = "Antitoxin",
		perRank = 0.10, fmt = "pct", text = "-%s poison and chemical damage" },
	unshakable   = { tree = "mechanic", tier = 3, col = 1, maxRank = 1, name = "Unshakable",
		text = "Robot hits don't knock you over" },
	lastStand    = { tree = "mechanic", tier = 4, col = 1, maxRank = 5, name = "Last Stand",
		perRank = 0.10, fmt = "pct", text = "-%s damage taken while under 25% HP" },
	hazardImmunity = { tree = "mechanic", tier = 5, col = 3, maxRank = 1, name = "Hazard Immunity",
		text = "Immune to shock and radiation" },
	secondWind   = { tree = "mechanic", tier = 5, col = 1, maxRank = 3, name = "Second Wind",
		byRank = { 10, 7, 5 }, fmt = "min", text = "A killing blow leaves you at 1 HP (%s cooldown)" },
	fortitude    = { tree = "mechanic", tier = 6, col = 1, maxRank = 5, name = "Fortitude",
		perRank = 8, fmt = "num", text = "+%s max HP" },
	elementalWard = { tree = "mechanic", tier = 6, col = 2, maxRank = 1, name = "Elemental Ward",
		text = "Immune to fire and poison" },
	-- refining by hand (hold E on a harvest piece)
	quickHands   = { tree = "mechanic", tier = 1, col = 3, maxRank = 5, name = "Quick Hands",
		perRank = 0.15, fmt = "pct", text = "Refine by hand %s faster" },
	carefulCuts  = { tree = "mechanic", tier = 2, col = 2, maxRank = 5, name = "Careful Cuts",
		perRank = 0.08, fmt = "pct", text = "Refining by hand gives %s more" },
	-- workshop
	thriftyCrafting = { tree = "mechanic", tier = 3, col = 2, maxRank = 5, name = "Thrifty Crafting",
		perRank = 0.06, fmt = "pct", text = "Crafting uses %s fewer ingredients (on average)" },
	quickRefining = { tree = "mechanic", tier = 4, col = 2, maxRank = 5, name = "Refinery Tuning",
		perRank = 0.15, fmt = "pct", text = "Refinery bots work %s faster near you" },
	richYield    = { tree = "mechanic", tier = 5, col = 2, maxRank = 5, name = "Refinery Yield",
		perRank = 0.08, fmt = "pct", text = "Refinery bots near you make %s more" },
}

-- Value of a skill at `rank` (0 = not learned): perRank x rank, byRank[rank], or
-- true/false for on/off skills. `base` is added for multipliers (Deadeye).
function RpgConfig.skillValue( id, rank )
	local def = RpgConfig.SKILLS[id]
	rank = type( rank ) == "number" and rank or 0
	if not def or rank <= 0 then
		if def and def.fmt == "mult" then
			return def.base
		end
		return def and ( def.perRank or def.byRank ) and 0 or false
	end
	rank = math.min( rank, def.maxRank )
	if def.byRank then
		return def.byRank[rank]
	elseif def.perRank then
		return ( def.base or 0 ) + def.perRank * rank
	end
	return true
end

-- Damage sources ---------------------------------------------------------------
-- `source` strings passed to SurvivalPlayer.sv_takeDamage. Anything not listed
-- (nil, "impact", robot hits) is physical.

RpgConfig.ENVIRONMENTAL_SOURCES = {
	fire = true, poison = true, radiation = true, shock = true, drown = true, fatigue = true,
}
RpgConfig.POISON_SOURCES = { poison = true }
RpgConfig.HAZARD_IMMUNE_SOURCES = { shock = true, radiation = true }
RpgConfig.WARD_IMMUNE_SOURCES = { fire = true, poison = true }

-- XP rewards -------------------------------------------------------------------

-- Keyed by unit script class name (the adapter maps a dying unit to its class).
RpgConfig.KILL_XP = {
	CablebotUnit = 5,
	LootbotUnit = 5,
	TotebotGreenUnit = 10,
	TotebotLeafUnit = 10, -- green Totebot variant (inherits its scripts)
	TotebotRedUnit = 10,
	TapebotUnit = 15,
	TotebotBlueUnit = 15,
	TotebotYellowUnit = 20,
	HaybotUnit = 25,
	SeedbotUnit = 25,
	GlobUnit = 25,
	MinerbotUnit = 35,
	WocUnit = 10,
	BabyWocUnit = 10,
	FarmbotUnit = 250,
	TrashbotUnit = 500,
	TrashBallUnit = 0,
	DrillbotUnit = 0,
	DrillbotLegsUnit = 0,
	ScannerbotUnit = 0,
}

-- Players within this many metres (same world) of a kill all get the full XP.
RpgConfig.SHARE_RADIUS = 50

-- Quest XP, keyed by the quest names vanilla's QuestManager uses (sob_quests.sobset).
-- Story and side quests get the default; builder-guide tasks (quest_build_*) are small
-- crafting goals, so they get less.
RpgConfig.QUEST_XP_DEFAULT = 200
RpgConfig.QUEST_XP_BUILD = 100
RpgConfig.QUEST_XP = {
	quest_tutorial = 50,
	quest_vault_1 = 500,
	quest_vault_2 = 500,
	quest_vault_3 = 500,
	quest_bosstrain = 500,
	quest_endgame = 500,
	quest_warehouse_destruction = 500,
	quest_clear_warehouse = 500,
}

-- Safety bound for any single award (guards against bad data).
RpgConfig.MAX_SINGLE_AWARD = 10000

-- Enemy levels and elites --------------------------------------------------------------
-- A robot's level comes from where it spawns: biome, then a POI bonus, or the dungeon
-- world it is in. Harder places also roll elites more often. Elites are tinted, tougher
-- and spawn with a pack of minions. Numbers are starting values for the balance pass.
RpgConfig.ENEMY = {
	MAX_LEVEL = 50,
	SPREAD = 2, -- a robot's level is the zone level +/- this (before elite bonus)

	-- overworld cell tags (sm.cell.getTags); the highest one present wins.
	-- Easiest to hardest: crash site (capped below), Forest, Meadow, Field, Lake,
	-- Autumn Forest, Desert, Burnt Forest (decided 2026-12-15).
	BIOME_LEVEL = { FOREST = 3, MEADOW = 5, FIELD = 8, LAKE = 10, AUTUMNFOREST = 13, DESERT = 17, BURNTFOREST = 22 },
	DEFAULT_LEVEL = 5,
	-- Bump when the level rules change: robots rolled under older rules are re-leveled
	-- once (rank kept, HP rescaled) on their next load.
	LEVEL_RULES = 2,
	-- POI bonus by name fragment (first match wins); the crash site start area is capped
	POI_BONUS = {
		{ match = "CRASHSITE", cap = 2 },
		{ match = "WAREHOUSE", bonus = 3 },
		{ match = "GROWLAB", bonus = 3 },
		{ match = "RUIN", bonus = 2 },
		{ match = "CAMP", bonus = 2 },
		{ match = "", bonus = 1 }, -- any other POI
	},
	-- POIs are busier rather than much harder: each robot that spawns at one (not the
	-- crash site) brings POI_EXTRAS more of its kind, up to POI_EXTRA_CAP live extras a cell.
	POI_EXTRAS = 1,
	POI_EXTRA_CAP = 6,
	POI_EXTRA_SPREAD = 3, -- metres
	-- worlds other than the overworld (world.publicData.type)
	WORLD_LEVEL = { UndergroundWorld = 26, DungeonWorld = 20 },
	-- Warehouse interiors: the biome level outside the building, plus a bonus per floor.
	-- The outside biome is recorded when the warehouse is created (RpgEnemyHooks).
	WAREHOUSE_FLOOR_BONUS = { 3, 5, 7, 9 },
	WAREHOUSE_UNKNOWN_BIOME = 10, -- if the outside biome couldn't be found

	-- per level above 1
	HP_PER_LEVEL = 0.06,     -- level 50: x3.94 HP
	DAMAGE_PER_LEVEL = 0.03, -- level 50: x2.47 damage
	XP_PER_LEVEL = 0.15,     -- level 50: x8.35 XP (0.05 until 2026-12-21: a level 2 and a level 7 Haybot gave 26 and 33)

	-- elite chance rises with the zone level: 3% at level 1 -> 15% at 50
	ELITE_CHANCE_MIN = 0.03,
	ELITE_CHANCE_MAX = 0.15,
	CHAMPION_MIN_ZONE = 20,  -- champions only roll in zones this hard or harder
	CHAMPION_SHARE = 0.25,   -- of elites there, this share are champions

	RANKS = {
		elite    = { name = "Elite",    levelBonus = 3, hpMult = 2.5, damageMult = 1.4, xpMult = 3, minions = 2, colour = { 1.0, 0.76, 0.15 } },
		champion = { name = "Champion", levelBonus = 6, hpMult = 4.0, damageMult = 1.7, xpMult = 6, minions = 3, colour = { 0.70, 0.25, 1.0 } },
	},
	MINION_LEVEL_OFFSET = -2,
	MINION_SPREAD = 2.5, -- metres around the leader

	-- robots that get levels; elite = can roll elite; unit = vanilla unit uuid global for minions
	UNITS = {
		TotebotGreenUnit  = { name = "Totebot",        elite = true, unit = "unit_totebot_green" },
		TotebotLeafUnit   = { name = "Leaf Totebot",   elite = true, unit = "unit_totebot_leaf" },
		TotebotRedUnit    = { name = "Red Totebot",    elite = true, unit = "unit_totebot_red" },
		TotebotBlueUnit   = { name = "Blue Totebot",   elite = true, unit = "unit_totebot_blue" },
		TotebotYellowUnit = { name = "Yellow Totebot", elite = true, unit = "unit_totebot_yellow" },
		HaybotUnit        = { name = "Haybot",         elite = true, unit = "unit_haybot" },
		TapebotUnit       = { name = "Tapebot",        elite = true, unit = "unit_tapebot" },
		SeedbotUnit       = { name = "Seedbot",        elite = true, unit = "unit_seedbot" },
		MinerbotUnit      = { name = "Minerbot",       elite = true, unit = "unit_minerbot" },
		FarmbotUnit       = { name = "Farmbot",        elite = false },
	},
}

-- Recycler (owner, 2026-12-22): a station that turns crafted items back into what they
-- were crafted from, at 75% (RpgRecycle has the rules). Items go in the input grid, one is
-- recycled at a time, the resources land in the output grid. Unlocked at level 10.
RpgConfig.RECYCLER = {
	uuid = "9a0eb38b-cd2b-4f8b-8b86-a9f6e75973cc",
	returnRate = 0.75,
	inputSlots = 10,
	outputSlots = 20,
	-- recycling one item takes this share of its crafting time, within these seconds
	timeFactor = 0.25, minTime = 0.25, maxTime = 10,
	-- recipe sets searched for what an item is made of, first match wins
	sets = { "rpg_craftbot", "craftbot_*", "workbench", "portablecrafter", "sawtable" },
	exclude = {},
	-- the shredder rollers: separate models (rpg_fx_parts, not items) drawn with vanilla's
	-- ShapeRenderable effect at their axis (part-local metres) and spun about X while working
	rollers = {
		{ uuid = "72d055c1-2114-417d-91c1-b209513a8359", axis = { 0, 0.6031, -0.2313 }, dir = 1 },
		{ uuid = "89b8a56c-057d-4493-a3a7-d48100bacc21", axis = { 0, 0.5750, 0.1741 }, dir = -1 },
	},
	spinSpeed = 7,     -- radians per second at full speed
	spinRamp = 2.5,    -- full speed is reached (and lost) in 1 / spinRamp seconds
	-- vanilla effects while working (part-local metres). The refinery's work effect and the
	-- mine elevator's cog sparks were far too big here (owner, 2026-12-22): the sawbot's saw
	-- loop instead, and the small environment sparks as bursts along the rollers.
	grindEffect = "Sawtable - Sawloop", sparkEffect = "Enviroment - Sparks_small",
	finishEffect = "Sawtable - Finish",
	hopperCentre = { 0, 0.62, -0.01 },
	-- the saw loop's spinning sparks: three along the hopper at these x (part-local metres),
	-- centred between the two rollers (sawCentre: y, z), turned by sawTurn (axis x, y, z and
	-- degrees) so they spin in the rollers' plane (owner, 2026-12-22). Particles can't be
	-- scaled from script, so the rings are the saw's own size.
	sawX = { -0.35, 0.1, 0.55 },
	sawCentre = { 0.589, -0.029 },
	sawTurn = { 0, 1, 0, 90 },
	sparkEvery = { 0.2, 0.55 },   -- seconds between bursts
	sparkSpan = { -0.55, 0.75 },  -- along the rollers (part-local x, metres)
}

-- Big Fuel Tank: a part 7 blocks across and 12 long (three Wood Cable Spools). Holds one
-- kind of fluid at a time from the list below; it unlocks again when empty. Vacuum pipe
-- ports on both flat ends; engines can draw gasoline from it like a gas canister.
RpgConfig.FUEL_TANK = {
	uuid = "dd441fa0-65c8-4e1c-a06b-fff74bc61d03",
	slots = 50,
	stackSize = 20, -- 50 x 20 = 1000 (Gasoline, Crude Oil, Chemicals and Water all stack to 20)
	accepts = {
		"d4d68946-aa03-4b8f-b1af-96b81ad4e305", -- Gasoline
		"1147e59d-6940-42b4-840b-07f05054f5e0", -- Crude Oil
		"f74c2891-79a9-45e0-982e-4896651c2e25", -- Chemical
		"869d4736-289a-4952-96cd-8a40117a2d28", -- Water (owner, 2026-12-23)
	},
}
