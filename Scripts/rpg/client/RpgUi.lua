-- RpgUi.lua
-- Builds the widget trees for the XP HUD and the stats screen (sm.jsonGui format,
-- the same table format as vanilla's Gui/JsonGuis/*.gui files).
-- Builders are pure: they take a UI snapshot and return tables. The player script
-- renders them with gui:render( tree ). Button clicks call methods on RpgPlayer.
--
-- Skins and sizes are copied from vanilla files so they draw correctly:
--   HUD   : StatusPanel.gui health bar (StatusPanelBgIcon / StatusPanelBg / StatusPanelBgInset)
--   Screen: Vendor.gui (BackgroundHideout 440x556 + BackgroundCraftbotTooltip 200x556)

RpgUi = {}

local WHITE = "1 1 1 1"
local GREY = "0.62 0.62 0.62 1"
local GOLD = "1 0.80 0.25 1"
local RED = "1 0.38 0.32 1"
local BLUE = "0.55 0.75 1 1"
local SHADOW = "0 0 0 0.85"

-- Widget helpers -------------------------------------------------------------------

local function panel( name, skin, x, y, w, h, childs )
	return { Name = name, Type = "Widget", Skin = skin, x = x, y = y, width = w, height = h,
		NeedKey = false, NeedMouse = false, Childs = childs or {} }
end

-- opts: font, align, colour, shadow (true = dark outline for HUD text over the world)
local function text( name, caption, x, y, w, h, opts )
	opts = opts or {}
	local t = { Name = name, Type = "EditBox", Skin = "EditBoxEmpty", Static = true, WordWrap = true,
		Caption = caption, FontName = opts.font or "SM_Text", TextAlign = opts.align or "Left",
		TextColour = opts.colour or WHITE,
		x = x, y = y, width = w, height = h, NeedKey = false, NeedMouse = false, Childs = {} }
	if opts.shadow then
		t.TextShadow = true
		t.TextShadowColour = SHADOW
	end
	return t
end

local function button( name, caption, x, y, w, h, onClick, enabled, skin )
	return { Name = name, Type = "Button", Skin = skin or "PrimaryButton", Caption = caption,
		FontName = "SM_ButtonSmall", TextAlign = "Center", onClick = onClick, Enabled = enabled ~= false,
		x = x, y = y, width = w, height = h, NeedKey = true, NeedMouse = true, Childs = {} }
end

local function line( name, x, y, w )
	local l = panel( name, "WhiteSkin", x, y, w, 1 )
	l.Colour = "1 1 1 0.12"
	return l
end

local function fillWidth( inner, fraction )
	fraction = math.max( 0, math.min( 1, fraction or 0 ) )
	return math.floor( inner * fraction )
end

-- Dressbot-style progress bar (background + fill), used on the stats screen.
local function progressBar( name, x, y, w, h, fraction )
	local fw = fillWidth( w - 4, fraction )
	return panel( name, "PanelEmpty", x, y, w, h, {
		{ Name = name .. "Bg", Type = "ProgressBar", Skin = "DressbotProgressBackground",
			x = 0, y = 0, width = w, height = h, NeedKey = false, NeedMouse = false, Childs = {} },
		{ Name = name .. "Fill", Type = "Widget", Skin = "DressbotProgress", Visible = fw > 0,
			x = 2, y = 2, width = math.max( fw, 1 ), height = h - 4, NeedKey = false, NeedMouse = false, Childs = {} },
	} )
end

local function xpFraction( s )
	if s.atCap then
		return 1
	end
	if not s.xpForLevel or s.xpForLevel <= 0 then
		return 0
	end
	return s.xpIntoLevel / s.xpForLevel
end

-- HUD --------------------------------------------------------------------------------

RpgUi.HUD_WIDTH = 196  -- vanilla StatusPanel width
RpgUi.HUD_HEIGHT = 80
RpgUi.HUD_BAR_INNER = 126 -- vanilla health bar fill width

-- Mod images. jsonGui finds bare names only in the game's own folders, and does not
-- resolve $CONTENT_DATA; $CONTENT_<localId>/... works (in-game test, 2026-12-14).
RpgUi.MOD_ID = "24e93916-ee54-4aa7-b04b-11f7ccc1cf47"
RpgUi.IMAGE_DIR = "$CONTENT_" .. RpgUi.MOD_ID .. "/Gui/Images/"
function RpgUi.image( file )
	return RpgUi.IMAGE_DIR .. file
end
RpgUi.STATS_ICON = "rpg_hud_stats.png" -- player's own design
RpgUi.ALERT_ICON = "rpg_hud_alert.png" -- red starburst with a white "!" (player's own art): points to spend
-- Every SHINE_PERIOD ticks the HUD alert plays a glint: rpg_hud_alert_shine_1..N.png,
-- SHINE_FRAME_TICKS each (40 ticks a second).
RpgUi.SHINE_FRAMES, RpgUi.SHINE_FRAME_TICKS, RpgUi.SHINE_PERIOD = 8, 2, 160

-- Which shine frame shows at `tick`: 0 = plain badge, 1..SHINE_FRAMES = the glint.
function RpgUi.alertShineFrame( tick )
	local t = ( tick or 0 ) % RpgUi.SHINE_PERIOD
	local f = math.floor( t / RpgUi.SHINE_FRAME_TICKS ) + 1
	return f <= RpgUi.SHINE_FRAMES and f or 0
end

function RpgUi.alertFile( shine )
	return ( shine and shine > 0 ) and ( "rpg_hud_alert_shine_" .. shine .. ".png" ) or RpgUi.ALERT_ICON
end

-- Where the XP bar's top edge sits, in jsonGui units above the bottom of the screen:
-- just above vanilla's health bar. Vanilla's food-buff icons used to sit there; they
-- are moved above the XP bar instead (RpgUi.raiseBuffRow).
RpgUi.BAR_FROM_BOTTOM = 73
-- How far the buff row is raised: from its vanilla place to just above the XP bar.
RpgUi.BUFF_ROW_RAISE = 38

-- Rearranges vanilla's StatusPanel tree (StatusPanel.gui) so the food-buff row sits
-- above the XP bar: the panel grows by BUFF_ROW_RAISE and everything except the buff
-- row moves down by the same amount. Vanilla positions the panel from its height every
-- frame, so the health bar stays exactly where it was.
--
-- Idempotent from the tree alone: it is called every frame, and this file is loaded
-- more than once (game and player scripts, hot reloads), so no "already done" memory
-- can be trusted. In vanilla the health row sits 26 below the buff row; once raised the
-- distance is 26 + BUFF_ROW_RAISE, so a distance of at least BUFF_ROW_RAISE means done.
-- "85 / 110 HP" inside vanilla's health bar, styled like the XP bar's number (the two
-- bars use the same skins and size). Adds one widget to HealthHolder > HealthBar the
-- first time and updates its caption after that. Fractional HP rounds up, so a player
-- who is still standing never reads 0.
function RpgUi.healthLine( hp, maxhp )
	local function up( v ) return string.format( "%d", math.max( 0, math.ceil( v - 1e-6 ) ) ) end
	return up( hp ) .. " / " .. up( maxhp ) .. " HP"
end

function RpgUi.setHealthText( tree, hp, maxhp )
	if type( tree ) ~= "table" or type( tree.Childs ) ~= "table" or type( hp ) ~= "number" or type( maxhp ) ~= "number" then
		return
	end
	local bar
	for _, child in ipairs( tree.Childs ) do
		if child.Name == "HealthHolder" and type( child.Childs ) == "table" then
			for _, inner in ipairs( child.Childs ) do
				if inner.Name == "HealthBar" and type( inner.Childs ) == "table" then
					bar = inner
				end
			end
		end
	end
	if not bar then
		return
	end
	local label
	for _, child in ipairs( bar.Childs ) do
		if child.Name == "RpgHealthText" then
			label = child
		end
	end
	if not label then
		label = text( "RpgHealthText", "", 17, 4, 130, 18, { font = "SM_TextTiny", align = "Center", shadow = true } )
		bar.Childs[#bar.Childs + 1] = label -- last child: drawn over the fill
	end
	label.Caption = RpgUi.healthLine( math.max( 0, hp ), math.max( 1, maxhp ) )
end

function RpgUi.raiseBuffRow( tree )
	if type( tree ) ~= "table" or type( tree.Childs ) ~= "table" then
		return
	end
	local buff, health
	for _, child in ipairs( tree.Childs ) do
		if child.Name == "BuffHolder" then
			buff = child
		elseif child.Name == "HealthHolder" then
			health = child
		end
	end
	if not buff or not health then
		return -- not the panel we know: leave it alone
	end
	if ( health.y or 0 ) - ( buff.y or 0 ) >= RpgUi.BUFF_ROW_RAISE then
		return -- already raised
	end
	tree.height = tree.height + RpgUi.BUFF_ROW_RAISE
	for _, child in ipairs( tree.Childs ) do
		if child ~= buff then
			child.y = ( child.y or 0 ) + RpgUi.BUFF_ROW_RAISE
		end
	end
end

local BAR_TOP = 50 -- room above the bar for the rising XP popup
-- Level digits (images are 15x24 px; drawn at these jsonGui sizes)
local DIGIT_W, DIGIT_H = 10, 16   -- one digit
local DIGIT_W2, DIGIT_H2 = 8, 13  -- two digits

local function image( name, file, x, y, w, h )
	return { Name = name, Type = "ImageBox", Skin = "ImageBox", ImageTexture = RpgUi.image( file ),
		x = x, y = y, width = w, height = h, NeedKey = false, NeedMouse = false, Childs = {} }
end

-- XP bar: vanilla health bar shape, just above the food-perk row, with an "Lv N"
-- circle over its left end.
-- Level-up effects: vanilla GUI effects, each placed the way vanilla uses it.
-- target: where on the HUD it plays. /rpgfx <n> previews one in game.
RpgUi.LEVEL_FX = {
	{ name = "Perk flash-shine (food buffs)", effect = "Gui - Perks_flashshine", target = "circle" },
	{ name = "Level-increase ping (raid meter)", effect = "Gui - Raid_Levelincrease", target = "circlePing" },
	{ name = "Bar glow (raid bar start)", effect = "Gui - RaidbarActiveStart", target = "bar" },
	{ name = "Edge shine (raid meter)", effect = "Gui - Raid_Levelmeter_edgeshine", target = "edge" },
}
RpgUi.LEVEL_UP_FX = 2 -- chosen in game 2026-12-14

-- fx = { index = n, play = true (first frame: start it) / false (afterwards) }
local function effectBox( fx, barFill )
	local def = RpgUi.LEVEL_FX[fx.index]
	if not def then
		return nil
	end
	local cx, cy = 30, BAR_TOP - 1 -- level circle (28x28)
	local x, y, w, h, ox, oy
	if def.target == "circle" then
		-- vanilla: 100x100 box on a 20x20 buff icon, offset -39; centred here on the circle
		x, y, w, h, ox, oy = cx + 4, cy + 4, 100, 100, -39, -39
	elseif def.target == "circlePing" then
		-- vanilla: 10x10 box on a raid milestone marker
		x, y, w, h, ox, oy = cx + 9, cy + 9, 10, 10, 0, 0
	elseif def.target == "bar" then
		-- vanilla: box over the raid bar, offset 30 from its left
		x, y, w, h, ox, oy = 44, BAR_TOP - 3, 150, 32, 14, 0
	else
		-- vanilla: 1x20 box at the end of the raid meter fill, offset 6
		x, y, w, h, ox, oy = 44 + 19 + barFill, BAR_TOP + 3, 1, 20, 6, 0
	end
	return { Name = "RpgHudLevelFx", Type = "EffectBox", Skin = "EffectBox", CropEffect = false,
		Enabled = true, Visible = true, NeedKey = false, NeedMouse = false,
		x = x, y = y, width = w, height = h, Childs = {},
		Effects = { {
			EffectName = def.effect, Name = "levelup", Offset = { x = ox, y = oy },
			PlayState = fx.play and "Auto play once" or "Auto play off",
			ResetPlayOnce = fx.play == true,
		} } }
end

-- "+N XP" popup above the level circle (clear of the buff icons, which line up
-- from the right). t = 0..1 through its life: it rises and fades out.
RpgUi.XP_POPUP_RISE = 20
local function xpPopup( popup )
	local t = math.max( 0, math.min( 1, popup.t or 0 ) )
	local fade = t < 0.65 and 1 or ( 1 - ( t - 0.65 ) / 0.35 )
	local label = text( "RpgHudXpPopup", "+" .. popup.amount .. " XP", 30, BAR_TOP - 26 - math.floor( RpgUi.XP_POPUP_RISE * t ), 90, 24,
		{ font = "SM_HeaderMedium", colour = GOLD, shadow = true } )
	label.Alpha = fade
	return label
end

-- fx: optional level-up effect state (see effectBox). popup: optional { amount, t }.
-- Banner for the robot the player aims at, top centre, in the style of the game's alert
-- banner but red: a diamond on the top line, "Elite Lv 14 Haybot", the robot's health
-- bar, and a bottom line. info = { className, level, rank, hp, maxhp } or nil (hidden).
-- Elites/champions keep their tint on the name. No health bar until the health is known.
RpgUi.TARGET_WIDTH, RpgUi.TARGET_HEIGHT, RpgUi.TARGET_FROM_TOP = 560, 96, 40
RpgUi.TARGET_LINE_WIDTH, RpgUi.TARGET_BAR_WIDTH, RpgUi.TARGET_BAR_HEIGHT = 440, 300, 8
function RpgUi.targetColour( rank )
	local r = RpgConfig.ENEMY.RANKS[rank]
	if not r then
		return WHITE
	end
	return string.format( "%.2f %.2f %.2f 1", r.colour[1], r.colour[2], r.colour[3] )
end

function RpgUi.buildTarget( info, screenWidth, screenHeight )
	local w, h = RpgUi.TARGET_WIDTH, RpgUi.TARGET_HEIGHT
	local root = panel( "RpgTarget", "PanelEmpty", 0, math.floor( -screenHeight / 2 + RpgUi.TARGET_FROM_TOP + h * 0.5 ), w, h )
	root.Visible = info ~= nil
	if info then
		local c = root.Childs
		c[1] = text( "RpgTargetLabel", RpgEnemies.label( info ), 0, 34, w, 32,
			{ font = "SM_HeaderLarge_Medium", align = "Center", colour = RpgUi.targetColour( info.rank ), shadow = true } )
		local lw = RpgUi.TARGET_LINE_WIDTH
		local lx = math.floor( ( w - lw ) / 2 )
		c[2] = image( "RpgTargetLineTop", "rpg_banner_line_red.png", lx, 18, lw, 4 )
		c[3] = image( "RpgTargetLineBottom", "rpg_banner_line_red.png", lx, h - 8, lw, 4 )
		c[4] = image( "RpgTargetDiamond", "rpg_banner_diamond_red.png", math.floor( ( w - 40 ) / 2 ), 0, 40, 40 )
		local fraction = RpgTargetInfo.hpFraction( info )
		if fraction then
			local bw, bh = RpgUi.TARGET_BAR_WIDTH, RpgUi.TARGET_BAR_HEIGHT
			local bar = panel( "RpgTargetHp", "WhiteSkin", math.floor( ( w - bw ) / 2 ), 72, bw, bh )
			bar.Colour = "0 0 0 0.55"
			local fw = fillWidth( bw - 2, fraction )
			local fill = panel( "RpgTargetHpFill", "WhiteSkin", 1, 1, math.max( fw, 1 ), bh - 2 )
			fill.Colour = "0.86 0.20 0.16 1"
			fill.Visible = fw > 0
			bar.Childs[1] = fill
			c[5] = bar
		end
	end
	return root
end

function RpgUi.buildHud( s, screenWidth, screenHeight, fx, popup )
	local w, h = RpgUi.HUD_WIDTH, RpgUi.HUD_HEIGHT
	local root = panel( "RpgHud", "PanelEmpty", 0, 0, w, h )
	root.x = math.floor( -screenWidth / 2 + w * 0.5 )
	root.y = math.floor( screenHeight / 2 - RpgUi.BAR_FROM_BOTTOM - BAR_TOP + h * 0.5 )

	local c = root.Childs
	if s.disabled then
		c[#c + 1] = text( "RpgHudLevel", "RPG disabled (see log)", 44, BAR_TOP + 3, 150, 18, { font = "SM_TextTiny", colour = GREY, shadow = true } )
		return root
	end

	local barFill = fillWidth( RpgUi.HUD_BAR_INNER, xpFraction( s ) )
	local bar = panel( "RpgHudBar", "StatusPanelBg", 44, BAR_TOP, 150, 26, {
		panel( "RpgHudBarInset", "StatusPanelBgInset", 17, 3, 130, 20 ),
	} )
	-- StatusPanelBarEnergy: vanilla's square-cornered status bar fill (from the old energy
	-- bar) in yellow-orange; same place and size as the health fill.
	local fill = panel( "RpgHudBarFill", "StatusPanelBarEnergy", 19, 5, math.max( barFill, 1 ), 16 )
	fill.Visible = barFill > 0
	bar.Childs[2] = fill
	bar.Childs[3] = text( "RpgHudXp", RpgText.xpLine( s ), 17, 4, 130, 18, { font = "SM_TextTiny", align = "Center", shadow = true } )
	c[#c + 1] = bar

	-- "Lv N" circle: the vanilla heart circle (StatusPanelBgIcon 28x28, same place
	-- relative to its bar as the heart), covering the bar's left cap. The level is drawn
	-- with digit images in the HUD-icon style (rpg_lv_0..9.png), centred.
	local cx, cy = 30, BAR_TOP - 1
	local circle = panel( "RpgHudLevelCircle", "StatusPanelBgIcon", cx, cy, 28, 28 )
	local digits = tostring( math.min( s.level, 99 ) )
	local dw, dh, gap = DIGIT_W, DIGIT_H, 0
	if #digits > 1 then
		dw, dh, gap = DIGIT_W2, DIGIT_H2, 1
	end
	local total = #digits * dw + ( #digits - 1 ) * gap
	local x0, y0 = math.floor( ( 28 - total ) / 2 ), math.floor( ( 28 - dh ) / 2 )
	for i = 1, #digits do
		circle.Childs[i] = image( "RpgHudLevelDigit" .. i, "rpg_lv_" .. digits:sub( i, i ) .. ".png",
			x0 + ( i - 1 ) * ( dw + gap ), y0, dw, dh )
	end
	c[#c + 1] = circle
	if fx then
		c[#c + 1] = effectBox( fx, barFill )
	end
	if popup and popup.amount and popup.amount > 0 then
		c[#c + 1] = xpPopup( popup )
	end
	return root
end

-- Thunder Cleaver coil bar -----------------------------------------------------------------

-- Bottom centre above the hotbar while the Thunder Cleaver is held (the place Crashlander
-- uses for its powered tools). Same parts as the XP bar: a bolt in the round icon
-- background over the bar's left end, a blue fill (amber when low), the count on top
-- and the battery count beside it.
RpgUi.COIL_TOP = 0.829 -- bar top, as a fraction of the screen height
RpgUi.COIL_LOW = 5      -- at or below this many charges the fill turns amber
RpgUi.COIL_WIDTH, RpgUi.COIL_HEIGHT = 240, 28
-- the tool notes the tick it was last held; the bar shows while that is recent
RpgUi.coilSeenTick = RpgUi.coilSeenTick or nil

-- info = { charge, max, batteries, unlimited } or nil (hidden). The Bearing SMG adds
-- reload (0..1 while reloading: the bar fills gold with "Reloading"), reserveWord
-- ("round" in place of batteries; with unlimited ammo the count still shows), low and icon.
function RpgUi.buildCoil( info, screenWidth, screenHeight )
	local w, h = RpgUi.COIL_WIDTH, RpgUi.COIL_HEIGHT
	local root = panel( "RpgCoil", "PanelEmpty", 0, 0, w, h )
	root.x = 0
	root.y = math.floor( -screenHeight / 2 + screenHeight * RpgUi.COIL_TOP + h * 0.5 )
	root.Visible = info ~= nil
	if not info then
		return root
	end
	local max = math.max( info.max or 1, 1 )
	local charge = math.max( 0, math.min( info.charge or 0, max ) )
	local fraction = ( info.unlimited and not info.reserveWord ) and 1 or charge / max
	local barFill = fillWidth( RpgUi.HUD_BAR_INNER, fraction )
	local caption, colour
	local reloading = info.reload ~= nil
	if reloading then
		fraction = math.max( 0, math.min( 1, info.reload ) )
		barFill = fillWidth( RpgUi.HUD_BAR_INNER, fraction )
		caption, colour = "Reloading", GOLD
	elseif info.unlimited and not info.reserveWord then
		caption, colour = "Unlimited", WHITE
	elseif charge > 0 then
		caption, colour = charge .. " / " .. max, WHITE
	elseif info.unlimited or ( info.batteries or 0 ) > 0 then
		caption, colour = "Empty - " .. ( info.loadHint or "hit to load" ), GOLD
	else
		caption, colour = "Empty - no " .. ( info.reserveWord and ( info.reserveWord .. "s" ) or "batteries" ), RED
	end
	local bar = panel( "RpgCoilBar", "StatusPanelBg", 14, 1, 150, 26, {
		panel( "RpgCoilInset", "StatusPanelBgInset", 17, 3, 130, 20 ),
	} )
	local low = reloading or ( ( info.reserveWord or not info.unlimited ) and charge <= ( info.low or RpgUi.COIL_LOW ) )
	local fillImage = low and "rpg_coil_fill_low.png" or "rpg_coil_fill.png"
	if info.chunks then
		-- one chunk per round (owner, 2026-12-22); while reloading they fill up in gold
		local n = max
		local lit = reloading and math.floor( fraction * n + 1e-6 ) or charge
		local gap = 1
		local cw = math.max( 1, math.floor( ( RpgUi.HUD_BAR_INNER - ( n - 1 ) * gap ) / n ) )
		local x0 = 19 + math.floor( ( RpgUi.HUD_BAR_INNER - ( n * cw + ( n - 1 ) * gap ) ) / 2 )
		for i = 1, n do
			local chunk = image( "RpgCoilChunk" .. i, fillImage, x0 + ( i - 1 ) * ( cw + gap ), 5, cw, 16 )
			chunk.Visible = i <= lit
			bar.Childs[#bar.Childs + 1] = chunk
		end
	else
		local fill = image( "RpgCoilFill", fillImage, 19, 5, math.max( barFill, 1 ), 16 )
		fill.Visible = barFill > 0
		bar.Childs[#bar.Childs + 1] = fill
	end
	bar.Childs[#bar.Childs + 1] = text( "RpgCoilText", caption, 17, 4, 130, 18, { font = "SM_TextTiny", align = "Center", colour = colour, shadow = true } )
	root.Childs[1] = bar
	local circle = panel( "RpgCoilCircle", "StatusPanelBgIcon", 0, 0, 28, 28, {
		image( "RpgCoilBolt", info.icon or "rpg_coil_bolt.png", 5, 5, 18, 18 ),
	} )
	root.Childs[2] = circle
	if not info.unlimited then
		local n = info.batteries or 0
		local word = info.reserveWord
		local label = word and ( n .. " " .. word .. ( n == 1 and "" or "s" ) ) or ( n == 1 and "1 battery" or ( n .. " batteries" ) )
		root.Childs[3] = text( "RpgCoilBatteries", label, 170, 6, 70, 18,
			{ font = "SM_TextTiny", colour = n > 0 and WHITE or GREY, shadow = true } )
	end
	return root
end

-- Stats button --------------------------------------------------------------------------

-- Sizes measured against vanilla's Inventory/Logbook/Handbook buttons in game: they
-- draw smaller than their 54 px skin, so these are what matches on screen.
RpgUi.BUTTON_SIZE = 38
local ICON_W, ICON_H = 19, 16 -- matches the drawn size of vanilla's icons
local TAG_W, TAG_H = 16, 10
local ALERT_W, ALERT_H = 22, 22
local TAB_ALERT_W, TAB_ALERT_H = 18, 18
-- Measured from a full 1920x1080 screenshot (1 jsonGui unit = 1.5 px there): I/L/H
-- centres are 57.5 px apart, Inventory's centre is 189.5 px from the right edge and
-- 53 px from the bottom. Our button takes the next slot to the left.
RpgUi.BUTTON_SPACING = 39 -- 58.25 px measured
local INVENTORY_RIGHT, INVENTORY_BOTTOM = 126, 36
-- Button centre, measured from the bottom-right corner. /rpgbtn nudges it in game.
RpgUi.BUTTON_RIGHT = INVENTORY_RIGHT + RpgUi.BUTTON_SPACING
RpgUi.BUTTON_BOTTOM = INVENTORY_BOTTOM

-- Round button like vanilla's Inventory / Logbook / Handbook: HudBackgroundIcon (orange
-- "selected" state while the screen is open), the icon, key tag under it, and a red star
-- with the unspent point count. offset = { x, y } nudge from /rpgbtn.
function RpgUi.buildStatsButton( s, screenWidth, screenHeight, keyName, menuOpen, offset, shine )
	local size = RpgUi.BUTTON_SIZE
	local bx, by = 2, 8 -- button inside root (room for the star above-right, tag below)
	local w, h = bx + size + 10, by + size + 4
	local root = panel( "RpgStats", "PanelEmpty", 0, 0, w, h )
	local ox, oy = offset and offset.x or 0, offset and offset.y or 0
	-- root.x/y are the root's centre relative to the screen centre
	local cx = screenWidth / 2 - RpgUi.BUTTON_RIGHT + ox
	local cy = screenHeight / 2 - RpgUi.BUTTON_BOTTOM + oy
	root.x = math.floor( cx - ( bx + size / 2 ) + w / 2 )
	root.y = math.floor( cy - ( by + size / 2 ) + h / 2 )

	local c = root.Childs
	c[#c + 1] = { Name = "RpgHudStats", Type = "Button", Skin = "HudBackgroundIcon", StateSelected = menuOpen == true,
		x = bx, y = by, width = size, height = size, NeedKey = false, NeedMouse = false, Childs = {
			image( "RpgHudStatsIcon", RpgUi.STATS_ICON, ( size - ICON_W ) / 2, math.floor( ( size - ICON_H ) / 2 ), ICON_W, ICON_H ),
		} }
	c[#c + 1] = { Name = "RpgHudStatsKey", Type = "Button", Skin = "HotbarItemKeybindingBackground",
		Caption = keyName or "R", FontName = "SM_HotbarBinding", TextAlign = "Center", TextColour = WHITE,
		x = bx + ( size - TAG_W ) / 2, y = by + size - 7, width = TAG_W, height = TAG_H, NeedKey = false, NeedMouse = false, Childs = {} }
	local unspent = s.disabled and 0 or ( s.unspent or 0 ) + ( s.skillUnspent or 0 )
	if unspent > 0 then
		c[#c + 1] = image( "RpgHudAlert", RpgUi.alertFile( shine ), bx + size - 14, 0, ALERT_W, ALERT_H )
	end
	return root
end

-- Stats screen ---------------------------------------------------------------------

RpgUi.MAIN_WIDTH, RpgUi.MAIN_HEIGHT = 440, 556 -- BackgroundHideout, as in Vendor.gui
RpgUi.SIDE_WIDTH = 200                          -- BackgroundCraftbotTooltip, as in Vendor.gui
RpgUi.PANEL_GAP = 6
RpgUi.MENU_WIDTH = RpgUi.MAIN_WIDTH + RpgUi.PANEL_GAP + RpgUi.SIDE_WIDTH
RpgUi.MENU_HEIGHT = RpgUi.MAIN_HEIGHT

-- Callback method names (defined on RpgPlayer).
function RpgUi.addCallbackName( stat, amount )
	return "cl_rpgMenuAdd" .. amount .. "_" .. stat
end
RpgUi.CLOSE_CALLBACK = "cl_rpgMenuClose"
RpgUi.RESET_CALLBACK = "cl_rpgMenuReset"
-- Called by the engine whenever the window closes (Esc, our close(), anything else).
RpgUi.ON_CLOSE_CALLBACK = "cl_rpgMenuOnClose"
RpgUi.ADD_AMOUNTS = { 1, 5 }

-- Screen tabs and skill buttons.
RpgUi.VIEWS = { "stats", "skills" }
RpgUi.VIEW_NAMES = { stats = "Stats", skills = "Skills" }
function RpgUi.viewCallbackName( view ) return "cl_rpgMenuView_" .. view end
function RpgUi.treeCallbackName( tree ) return "cl_rpgMenuTree_" .. tree end
function RpgUi.learnCallbackName( id ) return "cl_rpgSkillLearn_" .. id end
function RpgUi.hoverCallbackName( id ) return "cl_rpgSkillHover_" .. id end
function RpgUi.statHoverCallbackName( stat, amount ) return "cl_rpgStatHover_" .. stat .. "_" .. amount end

local ROW_TOP, ROW_HEIGHT = 92, 72

-- Value colour by soft-cap band: white = full value per point, gold = half, orange =
-- a fifth (see RpgConfig.SOFTCAPS).
RpgUi.BAND_COLOURS = { WHITE, "0.95 0.79 0.30 1", "0.91 0.53 0.23 1" }
function RpgUi.valueColour( points )
	if points <= 0 then
		return GREY
	end
	local rate = RpgModifiers.nextPointRate( points - 1 )
	for i, band in ipairs( RpgConfig.SOFTCAPS ) do
		if math.abs( rate - band.rate ) < 1e-9 then
			return RpgUi.BAND_COLOURS[i] or WHITE
		end
	end
	return WHITE
end

RpgUi.SOFTCAP_NOTE = "Points count in full up to 20, half up to 40, a fifth up to 50."

-- +1 / +5 buttons: the player's own art, Gui/Images/rpg_stat_add<n>[_on|_off].png.
-- Dark normally, brighter with a gold rim under the mouse (view.hover), gold for a
-- moment after a click (view.pressed = the button's name, like the skill badges), grey
-- when it can't be used.
RpgUi.STAT_BUTTON_W, RpgUi.STAT_BUTTON_H, RpgUi.STAT_BUTTON_STEP = 56, 28, 60
function RpgUi.statButtonFile( amount, state )
	local suffix = ( state == "on" or state == "off" or state == "hover" ) and ( "_" .. state ) or ""
	return "rpg_stat_add" .. amount .. suffix .. ".png"
end

local function buildStatRows( s, pending, c, pressed, hover )
	local y = ROW_TOP
	for i, stat in ipairs( RpgConfig.STAT_ORDER ) do
		local points = s.stats[stat] or 0
		local def = RpgConfig.STATS[stat]
		if i > 1 then
			c[#c + 1] = line( "Line_" .. stat, 24, y - 6, RpgUi.MAIN_WIDTH - 48 )
		end
		c[#c + 1] = text( "Name_" .. stat, def.name, 24, y, 170, 22, { font = "SM_HeaderSmall" } )
		c[#c + 1] = text( "Value_" .. stat, points .. " / " .. RpgConfig.STAT_CAP, 196, y, 90, 22,
			{ font = "SM_HeaderSmall", align = "Right", colour = RpgUi.valueColour( points ) } )
		c[#c + 1] = text( "Effect_" .. stat, RpgText.statEffect( stat, points ), 24, y + 26, 290, 18, { font = "SM_TextSmall", colour = GREY } )
		local bx = 300
		for _, amount in ipairs( RpgUi.ADD_AMOUNTS ) do
			local affordable = s.unspent >= amount and points + amount <= RpgConfig.STAT_CAP
			local name = "Add" .. amount .. "_" .. stat
			local state = pressed == name and "on" or ( not affordable and "off" ) or ( hover == name and "hover" ) or ""
			local w, h = RpgUi.STAT_BUTTON_W, RpgUi.STAT_BUTTON_H
			c[#c + 1] = { Name = name, Type = "Button", Skin = "PanelEmpty", onClick = RpgUi.addCallbackName( stat, amount ),
				Enabled = affordable and not pending, x = bx, y = y + 16, width = w, height = h,
				NeedKey = false, NeedMouse = true, NeedToolTip = true,
				ToolTip = { Text = "+" .. amount .. " " .. def.name, onToolTip = RpgUi.statHoverCallbackName( stat, amount ) },
				Childs = {
					image( name .. "Image", RpgUi.statButtonFile( amount, state ), 0, 0, w, h ),
				} }
			bx = bx + RpgUi.STAT_BUTTON_STEP
		end
		y = y + ROW_HEIGHT
	end
end

-- Vanilla-style tab (MininghubTrader.gui): InventoryTab skin, StateSelected on the active
-- one, dimmed text on the others.
local function tab( name, caption, x, y, w, h, onClick, selected, alert )
	local b = { Name = name, Type = "Button", Skin = "InventoryTab", StateSelected = selected == true, onClick = onClick,
		x = x, y = y, width = w, height = h, NeedKey = false, NeedMouse = true, Childs = {} }
	b.Childs[1] = { Name = name .. "Text", Type = "TextBox", Skin = "TextBox", Caption = caption,
		FontName = "SM_TabSmall", TextAlign = "Center", TextColour = selected and WHITE or "1 1 1 0.5",
		TextShadow = true, TextShadowColour = "1.0 1.0 1.0 0.3",
		x = 0, y = 0, width = w, height = h, NeedKey = false, NeedMouse = false, Childs = {} }
	if alert then
		b.Childs[2] = image( name .. "Alert", RpgUi.ALERT_ICON, w - TAB_ALERT_W - 6, math.floor( ( h - TAB_ALERT_H ) / 2 ),
			TAB_ALERT_W, TAB_ALERT_H )
	end
	return b
end

local function learnedSkillsText( s )
	local lines = {}
	for _, tree in ipairs( RpgConfig.SKILL_TREE_ORDER ) do
		for _, id in ipairs( RpgText.skillsInTree( tree ) ) do
			local rank = s.skills and s.skills[id] or 0
			if rank > 0 then
				lines[#lines + 1] = RpgConfig.SKILLS[id].name .. " " .. rank .. "/" .. RpgConfig.SKILLS[id].maxRank
			end
		end
	end
	if #lines == 0 then
		return "None yet.\n\nYou get 1 skill point per level. Spend them on the Skills tab."
	end
	return table.concat( lines, "\n" )
end

-- The profile functions only need xp and skills, so the snapshot can stand in.
local function asProfile( s )
	return { xp = s.xp or 0, skills = s.skills or {} }
end

-- Skill tree view ------------------------------------------------------------------------

RpgUi.TREE_TOP = 112      -- first tier's top
RpgUi.TIER_HEIGHT = 70
RpgUi.CELL_WIDTH, RpgUi.CELL_HEIGHT = 124, 68 -- one column; the button plus its rank line
RpgUi.CELL_GAP = 10
-- Each badge is a plain clickable area (no button skin behind it). Hover draws a gold
-- glow over it (rpg_skill_hover.png); a click draws a stronger one (rpg_skill_press.png)
-- for a moment (view.pressed, cleared by RpgPlayer after PRESS_TICKS).
RpgUi.BUTTON_CELL, RpgUi.BADGE_INSET = 54, 2
RpgUi.PRESS_TICKS = 8
-- Hover: the game has no mouse-enter event, but ToolTip.onToolTip is called every frame
-- while the mouse rests on a widget (after the tooltip delay). view.hover is set from it
-- and cleared by RpgPlayer once the calls stop for HOVER_TICKS.
RpgUi.HOVER_TICKS = 10
-- The glow layer is always in the tree (blank when idle), so lighting a badge changes only
-- an image, never the widget layout: a layout change can rebuild the badge, which ends its
-- tooltip and with it the hover calls.
RpgUi.BLANK_ICON = "rpg_blank.png"
RpgUi.SKILL_HOVER_ICON = "rpg_skill_hover.png"
RpgUi.SKILL_PRESS_ICON = "rpg_skill_press.png"
RpgUi.BADGE_SIZE = RpgUi.BUTTON_CELL - 2 * RpgUi.BADGE_INSET
local NAME_W = RpgUi.CELL_WIDTH

-- Skill badges (the player's own art, Gui/Images/rpg_skill_<id>.png). Locked skills
-- (level not reached) use the grey copy, rpg_skill_<id>_off.png.
function RpgUi.badgeFile( id, locked )
	return "rpg_skill_" .. id .. ( locked and "_off" or "" ) .. ".png"
end

RpgUi.SET_GAP = 10         -- extra room for each level divider above a row

-- How many level dividers sit above row `tier` (a divider wherever the unlock level changes).
local function dividersAbove( tier )
	local n = 0
	for t = 2, tier do
		if RpgConfig.SKILL_TIER_LEVELS[t] ~= RpgConfig.SKILL_TIER_LEVELS[t - 1] then
			n = n + 1
		end
	end
	return n
end

function RpgUi.rowTop( tier )
	return RpgUi.TREE_TOP + ( tier - 1 ) * RpgUi.TIER_HEIGHT + dividersAbove( tier ) * RpgUi.SET_GAP
end

function RpgUi.cellPos( def )
	local x = 24 + ( def.col - 1 ) * ( RpgUi.CELL_WIDTH + RpgUi.CELL_GAP )
	return x, RpgUi.rowTop( def.tier )
end

-- "LEVEL 15" dividers between the level sets: a line with the level in the middle,
-- gold once the player has reached it.
local DIVIDER_LABEL_W = 90
local function levelDividers( s, c )
	local levels = RpgConfig.SKILL_TIER_LEVELS
	local left, right = 24, RpgUi.MAIN_WIDTH - 24
	local mid = math.floor( ( left + right ) / 2 )
	for t = 2, #levels do
		if levels[t] ~= levels[t - 1] then
			local prevBottom = RpgUi.rowTop( t - 1 ) + RpgUi.CELL_HEIGHT - 4
			local y = math.floor( ( prevBottom + RpgUi.rowTop( t ) ) / 2 )
			local reached = ( s.level or 1 ) >= levels[t]
			local colour = reached and GOLD or GREY
			local lineColour = reached and "1 0.80 0.25 0.45" or "1 1 1 0.18"
			local half = math.floor( DIVIDER_LABEL_W / 2 )
			local a = panel( "Divider_" .. levels[t] .. "_a", "WhiteSkin", left, y, mid - half - left, 1 )
			a.Colour = lineColour
			local b = panel( "Divider_" .. levels[t] .. "_b", "WhiteSkin", mid + half, y, right - mid - half, 1 )
			b.Colour = lineColour
			c[#c + 1] = a
			c[#c + 1] = b
			c[#c + 1] = text( "DividerText_" .. levels[t], "LEVEL " .. levels[t], mid - half, y - 8, DIVIDER_LABEL_W, 16,
				{ font = "SM_HeaderTiny", align = "Center", colour = colour } )
		end
	end
end

-- Prerequisite connector: down from the required skill, across, down into the skill.
local function connector( c, fromId, toId, learned )
	local a, b = RpgConfig.SKILLS[fromId], RpgConfig.SKILLS[toId]
	local ax, ay = RpgUi.cellPos( a )
	local bx, by = RpgUi.cellPos( b )
	local x1, x2 = ax + NAME_W / 2, bx + NAME_W / 2
	local top, bottom = ay + RpgUi.CELL_HEIGHT, by - 2
	local colour = learned and "1 0.80 0.25 0.7" or "1 1 1 0.18"
	local function seg( name, x, y, w, h )
		local l = panel( name, "WhiteSkin", math.floor( x ), math.floor( y ), math.max( 2, math.floor( w ) ), math.max( 2, math.floor( h ) ) )
		l.Colour = colour
		c[#c + 1] = l
	end
	local key = "Link_" .. fromId .. "_" .. toId
	if x1 == x2 then
		seg( key, x1 - 1, top, 2, bottom - top )
	else
		local mid = bottom - 7
		seg( key .. "_a", x1 - 1, top, 2, mid - top )
		seg( key .. "_b", math.min( x1, x2 ) - 1, mid - 1, math.abs( x2 - x1 ) + 2, 2 )
		seg( key .. "_c", x2 - 1, mid, 2, bottom - mid )
	end
end

-- Skill info in Diablo 2's tooltip format: name on top, skill level, current level's
-- effect, next level's effect, then what a click will do. Shown in the side panel for
-- the hovered (or last clicked) skill. The game's own tooltip box is one line tall, so
-- it can't hold this.
local function tipLines( s, id, pending )
	local def = RpgConfig.SKILLS[id]
	local rank = type( s.skills ) == "table" and s.skills[id] or 0
	local lines = {}
	local function add( caption, colour, font ) lines[#lines + 1] = { caption = caption, colour = colour, font = font } end
	add( def.name, GOLD, "SM_HeaderSmall" )
	add( "Skill Level: " .. rank .. " / " .. def.maxRank, WHITE )
	if rank > 0 then
		add( "Current Level: " .. RpgText.skillEffect( id, rank ), WHITE )
	else
		add( "Current Level: not learned", GREY )
	end
	if rank < def.maxRank then
		add( "Next Level: " .. RpgText.skillEffect( id, rank + 1 ), BLUE )
	else
		add( "Maximum Level Reached", GOLD )
	end
	local ok, blocker = RpgProfile.canLearn( asProfile( s ), id )
	if ok and not pending then
		add( "Click the skill to learn", GREY )
	elseif blocker and blocker ~= "max_rank" then
		add( RpgText.skillBlockerLine( id, blocker ), RED )
	end
	return lines
end

-- The side panel box as plain text lines (tests, logs).
function RpgUi.skillTooltipLines( s, id, pending )
	local out = {}
	if RpgConfig.SKILLS[id] then
		for _, l in ipairs( tipLines( s, id, pending ) ) do out[#out + 1] = l.caption end
	end
	return out
end

local function buildTree( s, pending, tree, c, pressed, hover )
	local profile = asProfile( s )
	local ids = RpgText.skillsInTree( tree )
	levelDividers( s, c )
	for _, id in ipairs( ids ) do
		for _, req in ipairs( RpgConfig.SKILLS[id].requires or {} ) do
			connector( c, req, id, ( s.skills[req] or 0 ) > 0 )
		end
	end
	for _, id in ipairs( ids ) do
		local def = RpgConfig.SKILLS[id]
		local x, y = RpgUi.cellPos( def )
		local rank = s.skills[id] or 0
		local blocker = RpgProfile.skillBlocker( profile, id )
		local open = blocker == nil or blocker == "max_rank"
		-- click = learn a rank (the server checks). Hover: the game calls ToolTip.onToolTip
		-- every frame while the tooltip is up, and the side panel shows that skill (like the
		-- backpack's item panel). The small tooltip itself shows just the name.
		local size = RpgUi.BUTTON_CELL
		local bx = x + math.floor( ( NAME_W - size ) / 2 )
		local cell = { Name = "Skill_" .. id, Type = "Button", Skin = "PanelEmpty",
			onClick = RpgUi.learnCallbackName( id ),
			x = bx, y = y, width = size, height = size,
			NeedKey = false, NeedMouse = true, NeedToolTip = true, ToolTip = { Text = def.name, onToolTip = RpgUi.hoverCallbackName( id ) },
			Childs = {} }
		cell.Childs[1] = image( "SkillBadge_" .. id, RpgUi.badgeFile( id, not open ),
			RpgUi.BADGE_INSET, RpgUi.BADGE_INSET, RpgUi.BADGE_SIZE, RpgUi.BADGE_SIZE )
		local fx = pressed == id and RpgUi.SKILL_PRESS_ICON or ( hover == id and RpgUi.SKILL_HOVER_ICON ) or RpgUi.BLANK_ICON
		cell.Childs[2] = image( "SkillFx_" .. id, fx, 0, 0, size, size )
		c[#c + 1] = cell
		c[#c + 1] = text( "SkillRank_" .. id, rank .. " / " .. def.maxRank, x, y + size, NAME_W, 14,
			{ font = "SM_TextTiny", align = "Center", colour = rank > 0 and GOLD or GREY } )
	end
end

-- The last clicked skill in the side panel, in Diablo 2's tooltip format (tipLines).
local DETAIL_LINE, DETAIL_CHARS = 16, 26 -- SM_TextTiny in the side panel: about 26 characters a line
local function skillDetails( s, id, pending, x, y, w, maxH, c )
	if not RpgConfig.SKILLS[id] then
		return
	end
	-- no background of its own: it sits on the side panel's vanilla skin, with a gold rule
	-- under the name like the backpack's item panel
	local box = panel( "SkillBox", "PanelEmpty", x - 4, y, w + 8, maxH )
	local ty = 8
	for i, l in ipairs( tipLines( s, id, pending ) ) do
		local lineH = i == 1 and 24 or DETAIL_LINE
		local rows = i == 1 and 1 or math.max( 1, math.ceil( #l.caption / DETAIL_CHARS ) )
		local h = rows * lineH
		box.Childs[#box.Childs + 1] = text( i == 1 and "SkillTitle" or ( "SkillLine" .. i ), l.caption, 4, ty, w, h,
			{ font = l.font or "SM_TextTiny", align = "Center", colour = l.colour } )
		ty = ty + h + ( i == 1 and 4 or 8 )
		if i == 1 then
			local rule = panel( "SkillBoxEdge", "WhiteSkin", 4, ty, w, 2 )
			rule.Colour = "1 0.80 0.25 1"
			box.Childs[#box.Childs + 1] = rule
			ty = ty + 10
		end
	end
	c[#c + 1] = box
end

local function buildSidePanel( s, view, pending, c )
	local x, w = 14, RpgUi.SIDE_WIDTH - 28
	c[#c + 1] = text( "LevelHeader", "LEVEL", x, 24, w, 16, { font = "SM_HeaderTiny", colour = GREY } )
	c[#c + 1] = text( "Level", tostring( s.level ), x, 40, w, 40, { font = "SM_HeaderLarge_Wide" } )
	c[#c + 1] = text( "Xp", RpgText.xpLine( s ), x, 86, w, 20, { font = "SM_TextSmall", colour = GREY } )
	c[#c + 1] = progressBar( "XpBar", x, 108, w, 14, xpFraction( s ) )
	local half = math.floor( w / 2 )
	local skillUnspent = s.skillUnspent or 0
	c[#c + 1] = text( "PointsHeader", "STAT PTS", x, 136, half, 16, { font = "SM_HeaderTiny", colour = GREY } )
	c[#c + 1] = text( "Points", tostring( s.unspent ), x, 152, half, 26, { font = "SM_HeaderSmall", colour = s.unspent > 0 and GOLD or WHITE } )
	c[#c + 1] = text( "SkillPointsHeader", "SKILL PTS", x + half, 136, w - half, 16, { font = "SM_HeaderTiny", colour = GREY } )
	c[#c + 1] = text( "SkillPoints", tostring( skillUnspent ), x + half, 152, w - half, 26,
		{ font = "SM_HeaderSmall", colour = skillUnspent > 0 and GOLD or WHITE } )
	c[#c + 1] = line( "SideLine", x, 188, w )
	if view.tab == "skills" then
		skillDetails( s, view.selected, pending, x, 196, w, 250, c )
	else
		c[#c + 1] = text( "SkillsHeader", "SKILLS", x, 198, w, 16, { font = "SM_HeaderTiny", colour = GREY } )
		c[#c + 1] = text( "Skills", learnedSkillsText( s ), x, 218, w, 222, { font = "SM_TextTiny", colour = GOLD } )
	end
end

local function spentPoints( s )
	local n = 0
	for _, key in ipairs( RpgConfig.STAT_ORDER ) do
		n = n + ( type( s.stats ) == "table" and s.stats[key] or 0 )
	end
	for _, rank in pairs( type( s.skills ) == "table" and s.skills or {} ) do
		n = n + rank
	end
	return n
end

-- Fills in the menu's view state: which tab, tree and skill are showing.
function RpgUi.normalizeView( view )
	view = type( view ) == "table" and view or {}
	local tab = RpgUi.VIEW_NAMES[view.tab] and view.tab or "stats"
	local tree = RpgConfig.SKILL_TREES[view.tree] and view.tree or RpgConfig.SKILL_TREE_ORDER[1]
	local selected = view.selected
	if not RpgConfig.SKILLS[selected] or RpgConfig.SKILLS[selected].tree ~= tree then
		selected = RpgText.skillsInTree( tree )[1]
	end
	local pressed = type( view.pressed ) == "string" and view.pressed or nil -- a skill id or an Add<n>_<stat> button
	local hover = type( view.hover ) == "string" and view.hover or nil
	return { tab = tab, tree = tree, selected = selected, pressed = pressed, hover = hover }
end

-- pending: true while an allocation request is waiting for the server (buttons off).
-- view: { tab = "stats" | "skills", tree, selected } (see normalizeView).
function RpgUi.buildMenu( s, pending, view )
	view = RpgUi.normalizeView( view )
	local root = panel( "RpgMenu", "PanelEmpty", 0, 0, RpgUi.MENU_WIDTH, RpgUi.MENU_HEIGHT )
	root.Anchor = "Center"
	root.InheritsPick = true
	root.onClose = RpgUi.ON_CLOSE_CALLBACK

	local main = panel( "MainPanel", "BackgroundHideout", 0, 0, RpgUi.MAIN_WIDTH, RpgUi.MAIN_HEIGHT )
	main.NeedMouse = true
	local side = panel( "SidePanel", "BackgroundCraftbotTooltip", RpgUi.MAIN_WIDTH + RpgUi.PANEL_GAP, 0, RpgUi.SIDE_WIDTH, RpgUi.MAIN_HEIGHT )
	side.NeedMouse = true
	root.Childs = { main, side }

	local mc = main.Childs
	local tabW = 130
	for i, v in ipairs( RpgUi.VIEWS ) do
		local unspent = v == "skills" and ( s.skillUnspent or 0 ) or ( s.unspent or 0 )
		mc[#mc + 1] = tab( "View_" .. v, RpgUi.VIEW_NAMES[v], math.floor( RpgUi.MAIN_WIDTH / 2 - tabW + ( i - 1 ) * tabW ), 30, tabW, 32,
			RpgUi.viewCallbackName( v ), v == view.tab, not s.disabled and unspent > 0 )
	end

	local sc = side.Childs
	if s.disabled then
		mc[#mc + 1] = text( "Disabled", "RPG is disabled for this save. Check the game log for [RPG] messages.",
			40, 120, RpgUi.MAIN_WIDTH - 80, 80, { align = "Center", colour = GREY } )
	else
		if view.tab == "skills" then
			local treeW = 130
			for i, tree in ipairs( RpgConfig.SKILL_TREE_ORDER ) do
				local caption = RpgConfig.SKILL_TREES[tree].name
				mc[#mc + 1] = tab( "Tree_" .. tree, caption, 25 + ( i - 1 ) * treeW, 72, treeW, 28,
					RpgUi.treeCallbackName( tree ), tree == view.tree )
			end
			buildTree( s, pending, view.tree, mc, view.pressed, view.hover )
		else
			buildStatRows( s, pending, mc, view.pressed, view.hover )
			mc[#mc + 1] = text( "SoftCapNote", RpgUi.SOFTCAP_NOTE, 24, 526, RpgUi.MAIN_WIDTH - 48, 18,
				{ font = "SM_TextTiny", align = "Center", colour = GREY } )
		end
		buildSidePanel( s, view, pending, sc )
		-- Respec, paid in component kits by the server (free with an unlimited inventory).
		sc[#sc + 1] = button( "Reset", "Reset all points (" .. RpgConfig.RESPEC_COST.quantity .. " kits)", 14, 452, RpgUi.SIDE_WIDTH - 28, 40, RpgUi.RESET_CALLBACK,
			not pending and spentPoints( s ) > 0 )
	end
	sc[#sc + 1] = button( "Close", "Close", 14, 500, RpgUi.SIDE_WIDTH - 28, 40, RpgUi.CLOSE_CALLBACK, true, "StyledButtonLarge" )
	return root
end
