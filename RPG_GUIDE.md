# RPG Survival: Player Guide

RPG Survival is a Scrap Mechanic Survival custom game that adds levels, stats, skill trees and levelled enemies with elites. Everything else plays like vanilla Survival.

The numbers here are the mod's current values and may change in a later balance pass.

## Controls

| Key | What it does |
|---|---|
| **R** (Reload) | Opens the RPG menu, or uses whatever key Reload is bound to |
| **Esc** or **Close** | Closes the menu |

R can't close the menu, because the open menu takes the keyboard, just like vanilla windows.

The RPG button next to your inventory on the HUD shows a red **!** badge when you have points to spend.

The menu has two tabs:
- **Stats:** spend stat points with the **+1** and **+5** buttons.
- **Skills:** three skill trees. Hover a skill badge to see what it does now and at its next level. Click it to learn a rank.

The side panel shows your level, XP and unspent points. It also has the **Reset** button.

## Levels and XP

- **Max level: 30.**
- Each level gives **5 stat points** and **1 skill point**. That's 145 stat points and 29 skill points at level 30.
- A level-up plays a short effect and pops up the XP you gained.

### Level rewards
Reaching these levels unlocks a **blueprint** at the Craftbot, with a yellow banner such as "Level 5 reached - Blueprint unlocked (Shock Net Launcher)". You don't get the item itself: craft it (see Crafting).

| Level | Blueprint |
|---|---|
| 5 | Shock Net Launcher |
| 8 | Thunder Cleaver |
| 10 | Scrapfang Pike, Recycler |
| 12 | Bearing SMG, Bearing Rounds |

Blueprints are shared by the world, like the base game's: in co-op, the first player to reach the level unlocks it for everyone, and each player still sees the banner when they get there. The weapons are tools, so like the vanilla tools they stay in your inventory when you die (the Recycler is a part and drops like any other).

### XP needed (total)

| Level | Total XP |
|---|---|
| 2 | 60 |
| 5 | 456 |
| 10 | 2,132 |
| 15 | 5,621 |
| 20 | 11,547 |
| 25 | 29,525 |
| 30 | 54,877 |

From level 20 on, each level costs double.

### Where XP comes from

**Killing robots (base XP):**

| Robot | XP |
|---|---|
| Cablebot, Lootbot | 5 |
| Green / red Totebot | 10 |
| Tapebot, blue Totebot | 15 |
| Yellow Totebot | 20 |
| Haybot, Seedbot, Glowbug | 25 |
| Minerbot | 35 |
| Woc | 10 |
| Farmbot | 250 |
| Trashbot (boss) | 500, once when destroyed |

Higher-level robots and elites give more (see [Enemies](#enemies)). In co-op, every player within about 50 m gets the full kill XP.

**Completing quests:** each player online gets the XP once per quest per world.

| Quest | XP |
|---|---|
| Tutorial | 50 |
| Build quests | 100 |
| Story and side quests | 200 |
| Major milestones (vaults, boss train, end game, warehouse quests) | 500 |

**Being knocked out** costs 10% of your current level's XP. You never lose a level.

## Stats

Each stat can take up to **50 points**.

**Soft caps:** points count in full up to 20, at half value from 21 to 40, and at a fifth from 41 to 50. So 50 points is worth 32 full points. The menu colours a stat's value white, gold or orange to show which band it's in.

| Stat | Per point | At 20 points | At 50 points |
|---|---|---|---|
| **Strength** | +4% melee damage | +80% | +128% |
| **Agility** | +1.2% move speed, +2% hammer swing speed | +24% / +40% | +38% / +64% |
| **Vitality** | +4 max HP (base 100) | +80 HP | +128 HP |
| **Marksmanship** | +4% ranged damage | +80% | +128% |
| **Resistance** | −1.2% physical and −2% environmental damage taken | −24% / −40% | −38% / −64% |
| **Luck** | +2% chance of bonus loot, +1% Scrapfang Pike crit chance (on top of its 12% base) | +40% loot, +20% crit | +64% loot, +32% crit |

What each stat affects:
- **Strength:** sledgehammer hits on robots. It doesn't affect guns, explosions or breaking resources.
- **Agility:** walking, sprinting and sledgehammer swings. It doesn't affect vehicles or seats.
- **Marksmanship:** all potato guns (rifle, shotgun, gatling, launcher and scrap rifle). It doesn't affect vehicle or turret guns.
- **Resistance, physical:** robot hits and shots, explosions, falls and collisions.
- **Resistance, environmental:** fire, poison and chemicals, radiation, shock, drowning, and bad food.
- **Luck:** gives a chance of a second full loot drop from robots killed within 50 m of you and from loot crates broken within 15 m. In co-op, the luckiest player nearby counts. It doesn't affect harvesting, mining or quest rewards.

Stats stack with vanilla food perks; they don't replace them.

## Skills

There are three trees: **Brawler**, **Marksman** and **Mechanic**. They have no prerequisites, but each tree's skills unlock in three sets by character level:

| Set | Unlocks at |
|---|---|
| Set 1 | Level 1 |
| Set 2 | Level 10 |
| Set 3 | Level 20 |

Each skill has up to 5 ranks, and some have 1 or 3. The table shows rank 1 and max rank.

### Brawler: sledgehammer fighting

| Skill | Set | Ranks | Rank 1 | Max rank |
|---|---|---|---|---|
| Heavy Swing | L1 | 5 | +8% melee damage (multiplies with Strength) | +40% |
| Lumberjack | L1 | 5 | Hammer hits on trees and stones deal +35% damage: stones take 3 hits instead of 4 | +300%: trees and stones in 1 hit (each rank takes a hit off one or the other: rank 2 trees in 2, rank 3 stones in 2, rank 4 trees in 1) |
| Swift Strikes | L1 | 5 | +7% hammer swing speed | +35% |
| Knockback | L1 | 3 | 10% chance a hammer hit knocks a small robot back | 30% (ranks: 10 / 20 / 30%) |
| Executioner | L10 | 5 | +25% melee damage to robots under 25% HP | +125% |
| Bloodthirst | L10 | 5 | Hammer hits on robots heal 2 HP | 10 HP |
| Crushing Blow | L10 | 5 | 6% chance of a double-damage hammer hit | 30% |
| Adrenaline | L20 | 5 | +7% move and swing speed for 5 s after taking damage | +35% (move speed tops out at 1.6× in all) |
| Berserk | L20 | 5 | +8% melee damage for 5 s after taking damage | +40% |

### Marksman: potato guns and footwork

| Skill | Set | Ranks | Rank 1 | Max rank |
|---|---|---|---|---|
| Steady Aim | L1 | 5 | +8% ranged damage (multiplies with Marksmanship) | +40% |
| Spring Step | L1 | 5 | +8% jump height | +40% |
| Long Shot | L1 | 5 | +6% ranged damage to targets over 15 m away | +30% |
| Point Blank | L1 | 5 | +8% ranged damage to targets within 6 m | +40% |
| Dodge | L1 | 5 | 5% chance to avoid a robot hit | 25% |
| Stagger Shot | L10 | 3 | Shots add 35% of a full stagger to robots | 100% (ranks: 35 / 70 / 100%) |
| Ammo Saver | L10 | 5 | 6% chance a shot uses no ammo | 30% |
| Critical Shot | L10 | 5 | 6% chance of a double-damage shot | 30% |
| Fleet Footed | L10 | 1 | Water and goop no longer slow you down | — |
| Deadeye | L20 | 5 | Critical shots deal ×2.25 damage | ×3.25 |

### Mechanic: toughness, hazards and the workshop

| Skill | Set | Ranks | Rank 1 | Max rank |
|---|---|---|---|---|
| Iron Legs | L1 | 5 | −12% fall damage | −60% |
| Hearty Eater | L1 | 5 | Food heals 10% more | 50% more |
| Quick Hands | L1 | 5 | Refining by hand (hold E on harvested pieces) is 15% faster | 75% faster |
| Regeneration | L1 | 5 | Regain 1 HP every 3 s after 5 s without damage | every 1 s (ranks: 3 / 2.5 / 2 / 1.5 / 1 s) |
| Careful Cuts | L1 | 5 | Refining by hand gives 8% more | 40% more |
| Unshakable | L10 | 1 | Robot hits don't knock you over | — |
| Thrifty Crafting | L10 | 5 | Crafting uses 6% fewer ingredients (on average) | 30% fewer |
| Deep Breath | L10 | 5 | +20% oxygen | +100% |
| Last Stand | L10 | 5 | −10% damage taken while under 25% HP | −50% |
| Refinery Tuning | L10 | 5 | Refinery bots near you work 15% faster | 75% faster |
| Antitoxin | L10 | 5 | −10% poison and chemical damage | −50% |
| Second Wind | L20 | 3 | A killing blow leaves you at 1 HP (10 min cooldown) | 5 min cooldown (ranks: 10 / 7 / 5 min) |
| Refinery Yield | L20 | 5 | Refinery bots near you make 8% more | 40% more |
| Hazard Immunity | L20 | 1 | Immune to shock and radiation | — |
| Fortitude | L20 | 5 | +8 max HP | +40 max HP |
| Elemental Ward | L20 | 1 | Immune to fire and poison | — |

Notes:
- **Thrifty Crafting:** the recipe really costs less (the Craftbot's list still shows the full price). Each ingredient costs the listed amount minus the discount, and a leftover fraction is a chance: at 30%, 10 of an item costs 7, 2 costs 1 or 2 (1.4 on average), and a single item is free 3 crafts in 10. So even rank 1 saves on small recipes over time. Crafts started by pipes pay full price.
- **Refinery Tuning and Refinery Yield:** these work when the player with the skill is within 40 m of the refinery. With several players nearby, the best ranks count.
- **Stagger Shot:** only works on robots with a stagger meter (Haybots and Totebots).
- **Knockback:** only works on small robots: Tapebots, Haybots and Totebots (all colours). Bigger robots just take the hit.
- **Second Wind:** the cooldown resets when you rejoin.

## Weapons

### Thunder Cleaver
Craft it at a Craftbot once its blueprint unlocks at **level 8**.

- **Left click:** a sledgehammer swing (20 damage) with a shorter reach of 2 m, and a lightning crackle when it lands.
- **Right click:** throw it. It flies straight up to 24 m, strikes the first robot, block or object it touches for **30 damage**, then flies straight back to your hand, handle first. Strength and the Brawler skills apply to the hit.
- You can't swing while it's in the air. There's a short cooldown after you catch it.

**Battery coil.** The axe runs on batteries. While it has charge, the axe glows faintly blue in your hand; when the coil is empty the glow goes out. One battery gives **20 charged strikes**, and swings and throws both use charge.
- **Charged:** each hit adds **+15 shock damage** (Strength applies to it too) with a big blue shock.
- **Empty:** normal damage and only a small spark.
- When the coil is empty, your next hit loads a battery from your inventory automatically. While you hold the axe, a coil bar above the hotbar shows the charge (blue, amber when 5 or fewer are left) and how many batteries you carry. The charge is saved with your character.
- With an unlimited inventory the coil never runs out.

### Scrapfang Pike
A scrap-metal spear, held out in front in both hands. Craft it at a Craftbot once its blueprint unlocks at **level 10**.

- **Left click:** a quick jab (20 damage, 3.1 m reach).
- **Hold right click:** brace and draw the spear back to charge. Release to lunge. The lunge carries you forward and does **15 damage** on a quick release, rising to **55** (and a bigger step) after 1.2 seconds. At full charge the spear tip glints. You move slower while braced.
- Strength and the Brawler skills apply to both. There's a short cooldown after each lunge.
- **Critical hits:** each jab or lunge has a **12% base crit chance**, plus **1% per Luck point** (soft caps apply: 32% at 20 Luck, 44% at 50). A crit deals **double damage** and flashes the glint at the spear tip.

### Shock Net Launcher
Fires an electric net. Craft it at a Craftbot once its blueprint unlocks at **level 5**. It is a pipe-built coil cannon with a wide funnel muzzle, held like the spudgun.

- **Left click:** fire a net. A robot it hits takes a small shock (10 damage), is knocked down, and stays trapped under a crackling blue net for **5 seconds**. The Farmbot shakes it off after 2 seconds.
- **Right click:** aim, like the spudgun.
- **Batteries:** each battery gives 5 shots, loaded automatically when the launcher is empty. The bar above your hotbar shows the shots left while you hold it. There's a short reload between shots.

### Bearing SMG
A fully automatic gun built from pipes, with a brush on the back. Craft it at a Craftbot once its blueprint unlocks at **level 12**. Held like the spudgun.

- **Hold left click:** fire steel bearings, 12 a second, **19 damage** each (the spudgun does 25). Marksman skills (ranged damage, critical shots, Ammo Saver) work with it.
- **Magazine:** 16 rounds, then it reloads for **1 second**. Press **R** to reload early.
- **Right click:** aim, like the spudgun; shots spread less while aiming.
- **On screen:** while you hold it, the bar above your hotbar has one chunk per round left in the magazine (with the count, e.g. 12 / 16) and shows how many Bearing Rounds you carry. The magazine never holds more than you carry. While reloading the chunks fill up gold and it says "Reloading".
- **Ammo: Bearing Rounds**, small orange bearings (that's what it fires; they clank off metal). Bearings only stack to 20, so the SMG has its own ammo: one Bearing makes 16 rounds (a full magazine) at the Craftbot, and rounds stack to 256. With ammo use turned off in the world settings, it fires without rounds but still reloads.

## Parts

### Big Fuel Tank
A large box tank in the style of the vanilla containers, as long as three Wood Cable Spools. Craft it at a Craftbot (unlocked from the start).

- Holds **1000** Gasoline, Crude Oil, Chemicals or Water, but only one kind at a time. Once it is empty it takes any of the four again.
- A gauge on each side shows how full it is: five bars, one per 200.
- Each square end has a vacuum pipe port near the top edge, so you can pump in one end and out the other.
- Connect it to an engine like a gas canister to run the engine on its gasoline.
- The body panels take paint; the straps, frames and ports stay bare metal.

### Recycler
A station that breaks crafted items back down into what they were crafted from. Unlocked at level 10; craft it at a Craftbot.

- **Connect a chest:** the blank right side has a green vacuum pipe port. Run a vacuum pipe from it to a chest (or several): the resources go down the pipe into the first chest with room, like the Refinery's output. With no chest connected it waits, and its window says "CONNECT A CHEST TO THE PIPE PORT".
- Press **E** to open its input, with your backpack below. Anything fits. Items with a crafting recipe (Craftbot, Workbench, portable Craftbot, Sawbot wedges, and this mod's items) are recycled, and so are upgraded parts (suspensions, engines, seats, drills level 2 and up), which give back the level-1 part's materials plus the Component Kits spent upgrading them; anything else (resources, food) goes straight down the pipe as it is.
- It recycles one item at a time, taking a quarter of the item's crafting time (at least 0.25 s, at most 10 s). The window's title shows what it's recycling.
- You get back **75%** of the item's crafting cost. Fractions aren't lost: the Recycler keeps them and pays out a whole item once they add up, so 40 wood blocks that took 4 wood to craft give back 3 wood.
- Thrifty Crafting lowers the return to 75% of what crafting the item costs the thriftiest player in the world (at 30% off, 52.5%), so crafting and recycling can't make resources from nothing.
- While it works, the shredder rollers in the hopper spin, it grinds like the Sawbot, and small sparks fly off the rollers.
- If the chests are full it waits ("CHEST FULL") until there's room. Picking it up with items inside carries it like a chest.

## Crafting

Any Craftbot (every level) has these at the end of its list. The Big Fuel Tank is unlocked from the start; the others show as locked until their level blueprint (see Level rewards).

| Item | Ingredients | Time |
|---|---|---|
| Big Fuel Tank | 80 Metal Block, 10 Circuit Board, 4 Component Kit, 4 Glue | 60 s |
| Shock Net Launcher | 30 Metal Block, 6 Circuit Board, 2 Component Kit, 5 Battery | 30 s |
| Thunder Cleaver | 50 Metal Block, 8 Circuit Board, 4 Component Kit, 8 Battery | 45 s |
| Scrapfang Pike | 30 Scrap Metal, 20 Wood Block, 2 Component Kit, 2 Glue | 25 s |
| Recycler | 60 Metal Block, 10 Circuit Board, 5 Component Kit, 4 Glue | 60 s |
| Bearing SMG | 40 Metal Block, 6 Circuit Board, 3 Component Kit, 10 Bearing | 40 s |
| Bearing Rounds (16) | 1 Bearing | 3 s |

## Reset (respec)

**Reset all points** refunds every stat and skill point. It costs **5 component kits**, and is free with an unlimited inventory.

## Enemies

Every robot gets a **level** from where it spawns. Aim at a robot to see it in a red banner at the top of the screen, such as "Lv 14 Haybot" or "Elite Lv 17 Haybot", with a bar showing how much health it has left.

### Levels by area

| Area | Level |
|---|---|
| Crash site (start) | up to 2 |
| Forest | 3 |
| Meadow | 5 |
| Field | 8 |
| Lake | 10 |
| Autumn Forest | 13 |
| Desert | 17 |
| Burnt Forest | 22 |
| Mines | 26 |
| Dungeons | 20 |

- Each robot varies by up to 2 levels either way. The highest robot level is 50.
- **Points of interest** add a small bonus: +3 at warehouses and growlabs, +2 at ruins and camps, +1 elsewhere.
- **Points of interest are busier.** Each robot that spawns there brings one more of its kind, up to 6 extras per area. The crash site gets none.
- **Warehouse interiors** use the level of the area outside, plus 3 / 5 / 7 / 9 by floor. A Meadow warehouse is about 8–14, and a Burnt Forest one about 25–31.

### What a level does (per level above 1)

| Effect | Per level | At level 30 | At level 50 |
|---|---|---|---|
| Robot HP | +6% | ×2.74 | ×3.94 |
| Robot damage | +3% | ×1.87 | ×2.47 |
| Kill XP | +15% | ×5.35 | ×8.35 |

### Elites and champions

Some robots spawn as elites. The chance rises with the area's level, from 3% at level 1 to 15% at level 50. Champions only appear in areas of level 20 or higher, and a quarter of elites there are champions.

| Rank | Colour | Levels | HP | Damage | XP | Brings |
|---|---|---|---|---|---|---|
| Elite | Gold | +3 | ×2.5 | ×1.4 | ×3 | 2 minions |
| Champion | Purple | +6 | ×4 | ×1.7 | ×6 | 3 minions |

Minions are normal robots of the same type, 2 levels lower.

**Which robots:**
- Can be elites: Totebots, Haybots, Tapebots, Seedbots and Minerbots.
- Get a level only: Farmbots.
- Not levelled: Wocs, the Trashbot, Lootbots, Cablebots, Drillbots and other bosses.
- Never elites: raid and quest robots.
