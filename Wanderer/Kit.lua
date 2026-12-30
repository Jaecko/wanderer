local _, ns = ...

-- The pieces every Wanderer window is built of, Wanderer's and its
-- modules' alike (Wanderer.Skin): texts in a role's color, captions,
-- thin rules and edges, panels, chips, buttons, rows of choices, an item's
-- square, a window's heading, its resize corner, a table (titles that sort,
-- rows with an item's square, a chip, a button, a scroll bar), an amount of
-- money, a question asked before acting, a tooltip on hover. One way to draw
-- each: the windows look alike and nothing is written twice.

local Skin, U = ns.Skin, ns.Util

-- Colors ------------------------------------------------------------------------------------------------

-- The colors, by role.
-- The family's one palette: every addon draws its words and accents from these roles (never its own numbers), so
-- every window reads as one hand. Against the windows' dark ground, even at its 0.9 opacity over a bright world, the
-- word roles hold at least 4.5:1, and the hint roles (muted, done) at least 3:1 (done stays a step under objective).
--   gold: titles, the chosen, the main accent        kicker: small capitals over a section, the scroll rails
--   label: a line's name beside its value           text: what is read; soft: what is read second
--   muted: hints, what steps back                   good / bad / warn / blue: done, lost or danger, care, a link
--   goldDeep: the ground of the main button, a switch on (onGold: its words)
--   title / objective / done: the objectives' list (a quest's name, what it asks, what is done)
--   edge: the main button's and a switch's outline   night: the dark ground of the pieces laid on the screen
-- (2.0: deep blue-green and ember, as wanderer-addon.com. The warnings are yellow: the accent is an ember, and the
-- game's orange keeps its meaning, a hard quest or recipe, a legendary.)
Skin.COLORS = {
	gold = { 0.98, 0.62, 0.3 }, kicker = { 0.62, 0.78, 0.73 }, label = { 0.62, 0.76, 0.72 }, text = { 0.97, 0.93, 0.86 },
	soft = { 0.8, 0.85, 0.8 }, muted = { 0.56, 0.68, 0.65 }, good = { 0.56, 0.88, 0.64 }, bad = { 0.97, 0.52, 0.49 },
	warn = { 0.96, 0.8, 0.36 }, blue = { 0.61, 0.78, 0.96 }, violet = { 0.77, 0.66, 0.97 },
	edge = { 1, 0.69, 0.42 }, night = { 0.027, 0.098, 0.106 },
	goldDeep = { 0.957, 0.569, 0.239 }, onGold = { 0.114, 0.059, 0.016 },
	title = { 0.93, 0.9, 0.83 }, objective = { 0.7, 0.77, 0.73 }, done = { 0.54, 0.64, 0.61 },
}
-- The colors of before 2.0 (gold on black): kept with every other style (the game's own tooltip, parchment, royal...),
-- made for them, and so with the game's look of the windows.
local CLASSIC_COLORS = {
	gold = { 1, 0.82, 0 }, kicker = { 0.85, 0.75, 0.5 }, label = { 0.75, 0.68, 0.5 }, text = { 0.9, 0.88, 0.82 },
	soft = { 0.81, 0.78, 0.72 }, muted = { 0.64, 0.6, 0.52 }, good = { 0.56, 0.88, 0.64 }, bad = { 0.95, 0.54, 0.49 },
	warn = { 0.88, 0.63, 0.25 }, blue = { 0.61, 0.78, 0.96 }, violet = { 0.77, 0.66, 0.97 },
	edge = { 0.79, 0.64, 0.15 }, night = { 0.055, 0.059, 0.071 },
	goldDeep = { 0.48, 0.38, 0.06 }, onGold = { 1, 0.96, 0.84 },
	title = { 0.88, 0.85, 0.77 }, objective = { 0.7, 0.66, 0.58 }, done = { 0.6, 0.57, 0.5 },
}
-- A row's tint under the mouse (white), and the chosen one's (gold): the same in every list. (chosen 0.07: the
-- hint and status roles keep their contrast on it)
Skin.HOVER, Skin.CHOSEN = 0.05, 0.07
-- The heights of the family's buttons: the main one of a window, the others (as tall as the main one when beside it), a small one in a
-- bar or a row. And how far under the top an empty page says so.
Skin.BUTTON = { main = 36, normal = 30, small = 22 }
Skin.EMPTY_TOP = 50
-- A drawer opened from the bar closes by itself after this long without the mouse (seconds).
Skin.DRAWER_CLOSE_AFTER = 1.5
local COLORS = Skin.COLORS

-- The game look's words: the game's own colors (its gold titles and labels, white text, grey hints, its green, red,
-- orange and blue), read from the game when it has them. Changed in place: every piece reading a role follows.
-- (the objectives' list keeps its own: it is no window)
local WANDERER_COLORS, NEW_COLORS = {}, {}
for role, c in pairs(COLORS) do
	WANDERER_COLORS[role] = { c[1], c[2], c[3] }
	NEW_COLORS[role] = { c[1], c[2], c[3] }
end
local GAME_COLORS = {
	gold = { "NORMAL_FONT_COLOR", 1, 0.82, 0 }, kicker = { "NORMAL_FONT_COLOR", 1, 0.82, 0 },
	label = { "NORMAL_FONT_COLOR", 1, 0.82, 0 }, text = { "HIGHLIGHT_FONT_COLOR", 1, 1, 1 },
	soft = { "VERY_LIGHT_GRAY_COLOR", 0.9, 0.9, 0.9 }, muted = { "LIGHTGRAY_FONT_COLOR", 0.6, 0.6, 0.6 },
	good = { "GREEN_FONT_COLOR", 0.1, 1, 0.1 }, bad = { "RED_FONT_COLOR", 1, 0.1, 0.1 },
	warn = { "ORANGE_FONT_COLOR", 1, 0.5, 0.25 }, blue = { "LIGHTBLUE_FONT_COLOR", 0.53, 0.67, 1 }, violet = { "EPIC_PURPLE_COLOR", 0.72, 0.45, 1 },
}
-- The pieces of the screen that are no windows (the bar of links, the loot recap, the objectives, the chat, the
-- arrow, the minimap, the label): Wanderer's own colors in either look, never the game's windows' ones.
Skin.SCREEN_COLORS = WANDERER_COLORS
-- A palette's three words: a role's color as numbers (r, g, b; then alpha when given) for the calls that take
-- them (SetColorTexture, SetVertexColor, Skin.Edges, Skin.CreateText...), words in that color, a text in it.
local function Palette(colors)
	local function RGB(role, alpha)
		local c = colors[role] or colors.text
		if alpha then return c[1], c[2], c[3], alpha end
		return c[1], c[2], c[3]
	end
	local function Colorize(text, role) return U.Colorize(text, RGB(role)) end
	local function Text(parent, template, role)
		local c = colors[role or "text"] or colors.text
		return Skin.CreateText(parent, template or "GameTooltipText", c[1], c[2], c[3])
	end
	return RGB, Colorize, Text
end
Skin.ScreenRGB, Skin.ScreenColorize, Skin.ScreenText = Palette(WANDERER_COLORS)
-- (the windows' own)
Skin.RGB, Skin.Colorize, Skin.Text = Palette(COLORS)
-- A color or a set of numbers of a piece's own, by palette: the table given back is the one to keep, its numbers
-- change in place when the palette does (read once, before the windows are built).
Skin.gamePalette, Skin.classicPalette = false, false
local tints, followers = {}, {}
function Skin.Tint(classic, new)
	local tint = { classic = classic, new = new, now = {} }
	tints[#tints + 1] = tint
	for index, v in ipairs(Skin.classicPalette and classic or new) do tint.now[index] = v end
	return tint.now
end
-- An accent at this strength, for a table kept by its piece: { r, g, b, alpha }, following the palette.
function Skin.TintOf(role, alpha)
	local c = {}
	Skin.OnPalette(function() c[1], c[2], c[3], c[4] = WANDERER_COLORS[role][1], WANDERER_COLORS[role][2], WANDERER_COLORS[role][3], alpha end)
	return c
end
-- fn() now, and again each time the palette changes (words made once out of its colors).
function Skin.OnPalette(fn)
	followers[#followers + 1] = fn
	fn()
end
-- (the roles a colour-vision mode writes: the game's own greens and reds never come back over them)
local modeWords
-- game: the windows in the game's own colors. classic: Wanderer's colors of before 2.0 (any style but its own).
function Skin.UsePalette(game, classic)
	game, classic = game and true or false, classic and true or false
	if Skin.gamePalette == game and Skin.classicPalette == classic then return end
	Skin.gamePalette, Skin.classicPalette = game, classic
	for role, c in pairs(COLORS) do
		local from = WANDERER_COLORS[role]
		local base = modeWords and modeWords[role] or (classic and CLASSIC_COLORS or NEW_COLORS)[role]
		from[1], from[2], from[3] = base[1], base[2], base[3]
		local wanted = game and not (modeWords and modeWords[role]) and GAME_COLORS[role]
		if wanted then
			local color = rawget(_G, wanted[1])
			local ok, r, g, b = false, nil, nil, nil
			if type(color) == "table" and color.GetRGB then ok, r, g, b = pcall(color.GetRGB, color) end
			if ok and type(r) == "number" then c[1], c[2], c[3] = r, g, b else c[1], c[2], c[3] = wanted[2], wanted[3], wanted[4] end
		else
			c[1], c[2], c[3] = from[1], from[2], from[3]
		end
	end
	for _, tint in ipairs(tints) do
		for index, v in ipairs(classic and tint.classic or tint.new) do tint.now[index] = v end
	end
	for _, fn in ipairs(followers) do fn() end
end

-- Colour vision (2026-12-12) -----------------------------------------------------------------------------------
-- One setting, per character (ns.Mine().colorMode), for the whole family: "normal", "redgreen" (deuteranopia and
-- protanopia: the common case) and "blueyellow" (tritanopia). Code reads the role (good, bad, warn, blue), the
-- bar colors (Skin.BarRGB) or a set of its own by mode (Skin.ModeSet), never a raw green or red. The palettes lean
-- on the Okabe-Ito set (blue and orange in place of green and red), lightened to hold their contrast on the dark
-- glass. Where a meaning rests on color alone in an important place, words or a shape say it too.
Skin.COLOR_MODES = { "normal", "redgreen", "blueyellow" }
-- (gold: the ember of 2.0 is too near their oranges)
local MODES = {
	redgreen = {
		words = { gold = { 1, 0.82, 0 }, good = { 0.36, 0.66, 1 }, bad = { 0.97, 0.52, 0.26 }, warn = { 0.96, 0.87, 0.35 }, blue = { 0.8, 0.82, 1 } },
		ink = { good = { 0.05, 0.2, 0.5 }, bad = { 0.55, 0.2, 0 }, warn = { 0.34, 0.28, 0.02 }, blue = { 0.28, 0.2, 0.5 } },
		bars = { good = { 0.25, 0.62, 0.9 }, warn = { 0.96, 0.85, 0.25 }, bad = { 0.9, 0.4, 0.1 } },
		-- (a level against yours: grey, easy, even, hard, far above)
		tiers = { { 0.5, 0.5, 0.5 }, { 0.4, 0.7, 1 }, { 0.96, 0.87, 0.35 }, { 0.98, 0.6, 0.22 }, { 0.86, 0.24, 0.16 } },
	},
	blueyellow = {
		words = { gold = { 1, 0.82, 0 }, good = { 0.4, 0.9, 0.5 }, bad = { 0.98, 0.42, 0.42 }, warn = { 0.96, 0.62, 0.25 }, blue = { 0.84, 0.72, 0.98 } },
		ink = { good = { 0.05, 0.3, 0.07 }, bad = { 0.55, 0.08, 0.08 }, warn = { 0.45, 0.22, 0.02 }, blue = { 0.35, 0.15, 0.5 } },
		bars = { good = { 0.24, 0.8, 0.4 }, warn = { 0.96, 0.6, 0.2 }, bad = { 0.8, 0.14, 0.2 } },
		tiers = { { 0.5, 0.5, 0.5 }, { 0.4, 0.9, 0.5 }, { 0.98, 0.9, 0.5 }, { 0.96, 0.6, 0.24 }, { 0.82, 0.16, 0.2 } },
	},
}
local NORMAL_BARS = { good = { 0.24, 0.78, 0.3 }, warn = { 0.96, 0.78, 0.18 }, bad = { 0.86, 0.22, 0.2 } }
local BASE_INK = {}
local colorMode = "normal"
local colorSignal = U.Signal()

function Skin.ColorMode() return colorMode end
-- A set kept by mode ({ normal = ..., redgreen = ..., blueyellow = ... }): the one for the mode now.
function Skin.ModeSet(sets)
	if type(sets) ~= "table" then return nil end
	if sets[colorMode] ~= nil then return sets[colorMode] end
	return sets.normal
end
-- What a bar says by its meaning ("good", "warn", "bad"), as numbers: a monster's threat, a health: r, g, b.
function Skin.BarRGB(kind)
	local c = (MODES[colorMode] and MODES[colorMode].bars or NORMAL_BARS)[kind] or NORMAL_BARS.warn
	return c[1], c[2], c[3]
end
-- A level's difficulty color (the game's: grey, green, yellow, orange, red) in the mode's own set; the color
-- itself in "normal" or when it is none of the five. The five are matched by value (QuestDifficultyColors of the
-- game, and the lifted tones of the Professions module's skill words), with a small tolerance, never by hue: a gold
-- or a blue of another use passes unchanged.
local DIFFICULTY_TONES = {
	{ 1, 0.5, 0.5, 0.5 }, { 1, 0.498, 0.498, 0.498 }, { 1, 0.6, 0.6, 0.6 }, -- trivial, disabled, Professions' grey
	{ 2, 0.25, 0.75, 0.25 }, { 2, 0.3, 0.8, 0.3 },
	{ 3, 1, 0.82, 0 }, { 3, 1, 0.85, 0.1 },
	{ 4, 1, 0.5, 0.25 },
	{ 5, 1, 0.1, 0.1 }, { 5, 1, 0.38, 0.35 },
}
local TONE_TOLERANCE = 0.04
function Skin.DifficultyRGB(r, g, b)
	local mode = MODES[colorMode]
	if not (mode and type(r) == "number" and type(g) == "number" and type(b) == "number") then return r, g, b end
	for _, tone in ipairs(DIFFICULTY_TONES) do
		if math.abs(r - tone[2]) <= TONE_TOLERANCE and math.abs(g - tone[3]) <= TONE_TOLERANCE
			and math.abs(b - tone[4]) <= TONE_TOLERANCE then
			local c = mode.tiers[tone[1]]
			return c[1], c[2], c[3]
		end
	end
	return r, g, b
end
-- Listens to the mode changing (the words' colors then already follow it): fn(mode).
function Skin.OnColorMode(fn) colorSignal.On(fn) end

-- Sets the mode (nothing redrawn here: Skin.ChooseColorMode does that).
function Skin.SetColorMode(mode)
	if mode ~= "redgreen" and mode ~= "blueyellow" then mode = "normal" end
	local set = MODES[mode]
	-- (the roles' own tables are rewritten in place: every piece holding one follows)
	for _, role in ipairs({ "good", "bad", "warn", "blue" }) do
		local ink = Skin.INK[role]
		BASE_INK[role] = BASE_INK[role] or { ink[1], ink[2], ink[3] }
		local paper = set and set.ink[role] or BASE_INK[role]
		ink[1], ink[2], ink[3] = paper[1], paper[2], paper[3]
	end
	modeWords = set and set.words or nil
	colorMode = mode
	-- (the windows' own set: Wanderer's, or the game's with the mode over it)
	local game = Skin.gamePalette
	Skin.gamePalette = nil
	Skin.UsePalette(game, Skin.classicPalette)
end

-- This character's mode, read from its settings (once they are there).
function Skin.ReadColorMode()
	if not (ns.root and ns.Mine) then return colorMode end
	local mine = ns.Mine()
	-- (the unit frames' older colour-blind switch, for a character not played since it became this mode)
	if mine.colorMode == nil and ns.db and ns.db.unitFrames and ns.db.unitFrames.colourBlind then mine.colorMode = "redgreen" end
	local kept = mine.colorMode
	if (kept or "normal") ~= colorMode then Skin.SetColorMode(kept) end
	return colorMode
end

-- The player's choice: kept, the colors changed, what is on screen redrawn (no reload).
function Skin.ChooseColorMode(mode)
	if mode ~= "redgreen" and mode ~= "blueyellow" then mode = "normal" end
	if ns.root and ns.Mine then ns.Mine().colorMode = mode end
	Skin.SetColorMode(mode)
	-- (the listeners first, to put their own colors right; then everything redraws)
	colorSignal.Fire(mode)
	if ns.RefreshAll then ns.RefreshAll() end
end

-- The game look's rows: the game's own hover and chosen pictures (its options' list), else Wanderer's tints.
function Skin.HoverTint(texture)
	if not Skin.GameAtlas(texture, "Options_List_Hover") then texture:SetColorTexture(1, 1, 1, Skin.HOVER) end
	return texture
end
function Skin.ChosenTint(texture)
	if not Skin.GameAtlas(texture, "Options_List_Active") then texture:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], Skin.CHOSEN) end
	return texture
end
-- A class's round icon on a texture ("WARRIOR"; style: "game" unless said, "classic", "ink"): false, nothing drawn,
-- when the class is unknown.
function Skin.ClassIcon(texture, class, style) return ns.DrawClassIcon(texture, class, style) end
-- An icon's light under the mouse (a texture laid over it): the game's own over its item buttons in its look, else
-- Wanderer's hover tint.
function Skin.IconHover(texture)
	if Skin.GameWindows() then
		texture:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
		texture:SetBlendMode("ADD")
	else
		texture:SetColorTexture(1, 1, 1, Skin.HOVER)
	end
	return texture
end
-- A list's fold sign in the game look: the game's own small plus and minus squares (its options' list, its old quest
-- log), on the texture given (14 px). False (nothing done) in Wanderer's look: its chevron then.
function Skin.FoldSign(texture, folded)
	if not Skin.GameWindows() then return false end
	texture:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
	texture:SetTexCoord(0, 1, 0, 1)
	texture:SetSize(14, 14)
	texture:SetVertexColor(1, 1, 1)
	return true
end
-- (the game look drawn: its windows' frames there)
function Skin.GameWindows() return Skin.Game("DefaultPanelTemplate") end
-- (Util's plain separator, in the palette's quiet color now that it is known)
Skin.OnPalette(function()
	U.SEPARATOR = "  " .. Skin.ScreenColorize("\194\183", "muted") .. "  "
end)

-- The heights of a row every window shares: a window drawn with them reads as one hand.
local ROWS = { compact = 24, normal = 34, rich = 54 }
Skin.ROW = { compact = 24, normal = 34, rich = 54 }
-- (as tall as the size chosen for the words asks: Skin.ApplyFont; a window already made keeps its rows)
local function RowGrowth() return 1 + (math.max(1, Skin.TextScale()) - 1) * 0.8 end
function Skin.SizeRows()
	local more = RowGrowth()
	for name, height in pairs(ROWS) do Skin.ROW[name] = math.floor(height * more + 0.5) end
end

-- The sounds, each for one kind of touch (a few of the game's, quiet): Skin.Play(kind).
Skin.SOUNDS = {
	click = "IG_MAINMENU_OPTION_CHECKBOX_ON", confirm = "IG_MAINMENU_OPTION", mark = "IG_CHARACTER_INFO_TAB",
	refuse = "IG_QUEST_LOG_ABORT", open = "IG_CHARACTER_INFO_OPEN", close = "IG_CHARACTER_INFO_CLOSE",
}
function Skin.Play(kind) U.PlaySound(Skin.SOUNDS[kind] or Skin.SOUNDS.click) end

-- A chip's tones: its ground (r, g, b, a), its words (r, g, b); "warn" is made from the palette (Tone).
local TONES = {
	gold = Skin.Tint({ 1, 0.82, 0, 0.12, 0.95, 0.81, 0.42 }, { 0.957, 0.569, 0.239, 0.16, 1, 0.75, 0.52 }), red = { 0.94, 0.54, 0.49, 0.15, 1, 0.7, 0.65 },
	green = { 0.31, 0.78, 0.43, 0.15, 0.56, 0.88, 0.64 }, blue = { 0.31, 0.59, 0.9, 0.16, 0.61, 0.78, 0.96 },
	grey = { 1, 1, 1, 0.07, 0.78, 0.75, 0.69 },
}
-- (red and green in a colour-vision mode: the mode's bad and good, words a little lighter on the ground)
local function Tone(tone)
	if tone == "warn" then
		local r, g, b = Skin.RGB("warn")
		return { r, g, b, 0.14, r, g, b }
	end
	local role = colorMode ~= "normal" and (tone == "red" and "bad" or tone == "green" and "good")
	if not role then return TONES[tone or "grey"] or TONES.grey end
	local c = COLORS[role]
	local function Light(v) return v + (1 - v) * 0.3 end
	return { c[1], c[2], c[3], 0.15, Light(c[1]), Light(c[2]), Light(c[3]) }
end

-- The ground behind a model.
local HOLDER_GROUND = Skin.Tint({ 0.09, 0.11, 0.16, 1 }, { 0.055, 0.19, 0.2, 1 })

-- Glyphs ----------------------------------------------------------------------------------------------------
-- Wanderer's own small signs, on two sheets (Media/Glyphs.tga, eight squares; Media/Glyphs2.tga, sixteen): a
-- texture of one of them, in the label's color unless colored after. Skin.SetGlyph(texture, name, flipped)
-- changes it. (the first sheet keeps its size: other addons read it by it)
local GLYPH_SHEET = "Interface\\AddOns\\Wanderer\\Media\\Glyphs"
local GLYPH_SHEET2 = "Interface\\AddOns\\Wanderer\\Media\\Glyphs2"
local GLYPHS = { close = 0, back = 1, chevron = 2, check = 3, up = 4, down = 5, dot = 6, plus = 7 }
local GLYPHS2 = { cog = 0, undo = 1, move = 2, camera = 3, grid = 4, bell = 5, star = 6, reload = 7, home = 8, eyeoff = 9, minus = 10, pencil = 11, speaker = 12, speakerstop = 13 }
-- A glyph's place: its square, how many squares its sheet has, the sheet (an unknown name: the first square).
local function GlyphPlace(name)
	if GLYPHS[name] then return GLYPHS[name], 8, GLYPH_SHEET end
	if GLYPHS2[name] then return GLYPHS2[name], 16, GLYPH_SHEET2 end
	return 0, 8, GLYPH_SHEET
end
function Skin.SetGlyph(texture, name, flipped)
	local index, squares, sheet = GlyphPlace(name)
	texture:SetTexture(sheet)
	local left, right = index / squares, (index + 1) / squares
	if flipped then texture:SetTexCoord(left, right, 1, 0) else texture:SetTexCoord(left, right, 0, 1) end
end
function Skin.GlyphOn(texture, name)
	Skin.SetGlyph(texture, name)
	texture:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
	return texture
end
function Skin.Glyph(parent, name, size, layer)
	local texture = parent:CreateTexture(nil, layer or "ARTWORK")
	texture:SetSize(size or 12, size or 12)
	Skin.SetGlyph(texture, name)
	texture:SetVertexColor(COLORS.label[1], COLORS.label[2], COLORS.label[3])
	return texture
end

-- A glyph inside words ("|T...|t"): Skin.GlyphText(name, role, size). role: a color's role (label unless
-- said) or { r, g, b }; size: its height in the line (0: the line's own, the default).
function Skin.GlyphText(name, role, size)
	local index, squares, sheet = GlyphPlace(name)
	local c = type(role) == "table" and role or COLORS[role or "label"] or COLORS.label
	size = math.floor((tonumber(size) or 0) + 0.5)
	-- (the sheet's pixels: squares of 16 on a line)
	return ("|T%s:%d:%d:0:0:%d:16:%d:%d:0:16:%d:%d:%d|t"):format(sheet, size, size, squares * 16, index * 16,
		(index + 1) * 16, math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- Texts -----------------------------------------------------------------------------------------------------

-- A small title in capitals: "kicker" for the title of a section or of a card, muted (no role) for what names a column, a field or a figure.
function Skin.Caps(parent, text, role)
	-- (the game look: the game's small gold titles, GameFontNormalSmall, written as they are)
	if Skin.GameWindows() then
		local caps = Skin.Text(parent, "GameFontNormalSmall", role or "label")
		caps:SetText(text or "")
		return caps
	end
	local caps = Skin.Text(parent, "GameTooltipTextSmall", role or "muted")
	caps:SetText(U.Upper(text or ""))
	return caps
end

-- An item's name in its quality's color.
function Skin.Quality(text, quality)
	text:SetTextColor(U.QualityColor(quality or 1))
end

-- Lines and grounds ----------------------------------------------------------------------------------------

-- A thin frame around something: four lines, one color (edges.Color(r, g, b, a) changes it), 1 thick
-- (edges.Size(thickness) changes it: a pixel's size at the frame's scale, for one). around (optional): a piece of the
-- frame (a ground placed inside or outside it) the lines go around instead of the frame's own edge.
function Skin.Edges(frame, r, g, b, a, around)
	local edges = {}
	for index, points in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
		local edge = frame:CreateTexture(nil, "BORDER")
		if around then
			edge:SetPoint(points[1], around, points[1])
			edge:SetPoint(points[2], around, points[2])
		else
			edge:SetPoint(points[1])
			edge:SetPoint(points[2])
		end
		edges[index] = edge
	end
	function edges.Size(thickness)
		for index, edge in ipairs(edges) do
			if index <= 2 then edge:SetHeight(thickness) else edge:SetWidth(thickness) end
		end
	end
	edges.Size(1)
	function edges.Color(red, green, blue, alpha)
		for _, edge in ipairs(edges) do edge:SetColorTexture(red, green, blue, alpha or 1) end
	end
	edges.Color(r or 1, g or 1, b or 1, a or 0.1)
	return edges
end

-- A thin golden rule, across or down (placed by its owner).
function Skin.Rule(parent, vertical, alpha)
	local rule = parent:CreateTexture(nil, "ARTWORK")
	-- (the game look: across, the game's options' divider; down, a quiet grey line, the game drawing none in gold)
	if not (vertical or alpha) and Skin.GameAtlas(rule, "Options_HorizontalDivider") then
		rule:SetHeight(1)
		return rule
	end
	if Skin.GameWindows() then rule:SetColorTexture(1, 1, 1, (alpha or 0.16) * 0.6)
	else rule:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], alpha or 0.16) end
	if vertical then rule:SetWidth(1) else rule:SetHeight(1) end
	return rule
end

-- A texture fading out to its right (reversed: to its left), in gold or the color given: a golden rule
-- fading out, a dark band (made and placed by its owner).
function Skin.FadingRule(texture, alpha, reversed, color)
	local c = color or COLORS.gold
	local full, clear = CreateColor(c[1], c[2], c[3], alpha), CreateColor(c[1], c[2], c[3], 0)
	texture:SetColorTexture(1, 1, 1, 1)
	texture:SetGradient("HORIZONTAL", reversed and clear or full, reversed and full or clear)
	return texture
end

-- A soft panel (a card): a light ground, a thin edge.
function Skin.Panel(parent)
	if Skin.Game("InsetFrameTemplate") then
		-- The game look: the game's sunken area (InsetFrameTemplate, its dark ground and its frame). Wanderer's ground
		-- and edges are kept, clear, for the windows that tint them (a chosen card, a hovered one).
		local ok, panel = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
		if ok and panel then
			panel.ground = panel:CreateTexture(nil, "BACKGROUND", nil, 2)
			panel.ground:SetAllPoints()
			panel.ground:SetColorTexture(1, 1, 1, 0)
			panel.edges = Skin.Edges(panel, 1, 1, 1, 0)
			return panel
		end
	end
	local panel = CreateFrame("Frame", nil, parent)
	panel.ground = panel:CreateTexture(nil, "BACKGROUND")
	panel.ground:SetAllPoints()
	panel.ground:SetColorTexture(1, 1, 1, 0.035)
	panel.edges = Skin.Edges(panel, 1, 1, 1, 0.07)
	return panel
end

-- A card you click (a button of yours made one): the panel's light ground and thin edge, its light under the mouse, and, chosen, the gold
-- tint and edge with its title in gold (title optional). The one look of every tile and card to choose from.
--   card:Choose(on[, title])
function Skin.ChoiceCard(card)
	card.ground = card:CreateTexture(nil, "BACKGROUND", nil, -2)
	card.ground:SetAllPoints()
	card.edges = Skin.Edges(card, 1, 1, 1, 0.07)
	card.hover = card:CreateTexture(nil, "BACKGROUND", nil, 1)
	card.hover:SetAllPoints()
	Skin.HoverTint(card.hover)
	card.hover:Hide()
	local function Edge(self, over)
		if self.chosen then self.edges.Color(Skin.RGB("gold", 0.9)) elseif over then self.edges.Color(Skin.RGB("gold", 0.45)) else self.edges.Color(1, 1, 1, 0.07) end
	end
	card:HookScript("OnEnter", function(self) self.hover:Show() Edge(self, true) end)
	card:HookScript("OnLeave", function(self) self.hover:Hide() Edge(self) end)
	card:HookScript("OnHide", function(self) self.hover:Hide() Edge(self) end)
	function card:Choose(on, title)
		self.chosen = on and true or false
		if on then Skin.ChosenTint(self.ground) else self.ground:SetColorTexture(1, 1, 1, 0.035) end
		Edge(self, self.hover:IsShown())
		if title then title:SetTextColor(Skin.RGB(on and "gold" or "text")) end
	end
	card:Choose(false)
	return card
end

-- What an empty page or list says: quiet words, in the middle of the width, a little under the top (as Skin.Table's own). Hidden at first.
function Skin.Empty(parent, words, top)
	top = top or Skin.EMPTY_TOP
	local empty = Skin.Text(parent, "GameTooltipText", "muted")
	empty:SetPoint("TOPLEFT", parent, "TOPLEFT", 20, -top)
	empty:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -20, -top)
	empty:SetJustifyH("CENTER")
	if empty.SetWordWrap then empty:SetWordWrap(true) end
	empty:SetText(words or "")
	empty:Hide()
	return empty
end

-- A chip: a few words on a tinted ground (gold, red, green, blue, warn, grey). chip:Set(nil) hides it. tip (optional):
-- what it says under the mouse (Skin.ShowTip's lines, or a function of the chip giving them), a controller reaching it
-- then; onClick (optional): a click on it.
function Skin.Chip(parent, tip, onClick)
	local chip = CreateFrame(onClick and "Button" or "Frame", nil, parent)
	chip:SetHeight(17)
	if tip or onClick then chip:EnableMouse(true) end
	if tip then
		chip.padTip = true
		Skin.Tooltip(chip, tip, "ANCHOR_BOTTOM")
	end
	if onClick then
		chip:SetScript("OnClick", function(self)
			Skin.Play("click")
			onClick(self)
		end)
	end
	chip.ground = chip:CreateTexture(nil, "BACKGROUND")
	chip.ground:SetAllPoints()
	chip.text = Skin.CreateText(chip, "GameTooltipTextSmall")
	chip.text:SetPoint("CENTER")
	function chip:Set(text, tone)
		self:SetShown(text ~= nil)
		if not text then return end
		local t = Tone(tone)
		-- (the game look: the words in their tone on a plain dark ground, as the game's own small labels)
		if Skin.GameWindows() then self.ground:SetColorTexture(0, 0, 0, 0.5)
		else self.ground:SetColorTexture(t[1], t[2], t[3], t[4]) end
		self.text:SetTextColor(t[5], t[6], t[7])
		self.text:SetText(text)
		self:SetWidth(U.Measure(self.text, "GetStringWidth", 40) + 14)
	end
	chip:Hide()
	return chip
end

-- Hover ------------------------------------------------------------------------------------------------------

-- The standard tooltip, shown now beside owner (anchor: "ANCHOR_RIGHT" unless said, one of the game's ANCHOR_ words, or
-- a place of your own: { point, owner's point, x, y }). lines: a line, or lines
-- ({ title, { words, r, g, b }, ... }: the first in gold, unless it is itself { words, r, g, b }), or a function
-- of the owner giving either (nil or "": nothing shown). True when shown.
-- Words alone (a hint, a help: a string) go on the help card (Skin.ShowHelp), in Wanderer's look and its size of
-- words; lines (a table) stay on the game's tooltip, as their callers built them for it.
function Skin.ShowTip(owner, lines, anchor)
	local words = lines
	if type(words) == "function" then
		local ok, made = pcall(words, owner)
		words = ok and made or nil
	end
	-- (asked first: a hidden value cannot even be compared)
	local secret = U.IsSecret(words)
	if not secret and (words == nil or words == "" or (type(words) == "table" and words[1] == nil)) then return false end
	if type(words) ~= "table" and not secret then
		-- (one tip at a time: the game's own put away first)
		if GameTooltip:IsShown() then GameTooltip:Hide() end
		return Skin.ShowHelp(owner, tostring(words), anchor, owner.wandererHelpTitle or false)
	end
	Skin.HideHelp()
	if type(anchor) == "table" then
		GameTooltip:SetOwner(owner, "ANCHOR_NONE")
		GameTooltip:ClearAllPoints()
		GameTooltip:SetPoint(anchor[1], owner, anchor[2], anchor[3], anchor[4])
	else
		GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	end
	if type(words) == "table" then
		for index, line in ipairs(words) do
			if type(line) == "table" then GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true)
			elseif index == 1 then GameTooltip:AddLine(line, COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
			else GameTooltip:AddLine(line, 1, 1, 1, true) end
		end
	else
		GameTooltip:AddLine(tostring(words), 1, 1, 1, true)
	end
	GameTooltip:Show()
	return true
end

-- Where something opened by a click should stand, in the screen's own units (as GetCursorPosition): the mouse's
-- place, or under a controller the chosen button's corner. nil, nil when neither is known.
function Skin.CursorPoint()
	if ns.Pad and ns.Pad.Point then return ns.Pad.Point() end
	if GetCursorPosition then return GetCursorPosition() end
	return nil, nil
end

-- What to say of a text that may be cut short (one line, a room too small): the whole text in gold, then tip under
-- it; tip alone when nothing is cut. tip: Skin.ShowTip's lines, or a function of owner giving them. whole: the words
-- when the text does not hold them all. For Skin.ShowTip: Skin.ShowTip(row, Skin.WholeTip(row.name, hint, row)).
function Skin.WholeTip(text, tip, owner, whole)
	if type(tip) == "function" then
		local ok, made = pcall(tip, owner)
		tip = ok and made or nil
	end
	if not (text.IsTruncated and text:IsTruncated()) then return tip end
	local lines = { whole or text:GetText() or "" }
	if type(tip) == "table" then
		for index, line in ipairs(tip) do
			lines[#lines + 1] = (index == 1 and type(line) ~= "table") and { line, Skin.RGB("gold") } or line
		end
	elseif tip ~= nil and tip ~= "" then
		lines[2] = { tostring(tip), 1, 1, 1 }
	end
	return lines
end

-- A few words under the mouse (Skin.ShowTip's lines), gone when it leaves.
function Skin.Tooltip(frame, text, anchor)
	frame:HookScript("OnEnter", function(self) Skin.ShowTip(self, text, anchor) end)
	frame:HookScript("OnLeave", function(self) Skin.HideTip(self, true) end)
end

-- The help card --------------------------------------------------------------------------------------------------
-- What a window's "?" says, and every hint given as words: one small card in the tooltips' layer, beside its owner
-- as a tooltip, never under the mouse's clicks. A title in gold, then the paragraphs (the help's lines, split on
-- its line breaks) each on its own short line with a small dot before it and air between them; "Words: rest" (or
-- "Mots : reste") gets its words in the label's color. Wanderer's font objects (they follow the size of words
-- chosen), the style chosen in Wanderer's look, the game's tooltip frame and colors in the game's look. Clamped to
-- the screen; gone when the mouse leaves its owner, the owner hides, or the game's tooltip is shown or hidden.
-- With a controller, the chosen button's OnEnter shows it and its OnLeave hides it, as with the mouse.
local HELP_WIDTH, HELP_PAD, HELP_GAP, HELP_DOT = 340, 12, 7, 8
local HELP_POINTS = {
	ANCHOR_RIGHT = { "BOTTOMLEFT", "TOPRIGHT", 4, 0 }, ANCHOR_LEFT = { "BOTTOMRIGHT", "TOPLEFT", -4, 0 },
	ANCHOR_TOP = { "BOTTOM", "TOP", 0, 4 }, ANCHOR_BOTTOM = { "TOP", "BOTTOM", 0, -4 },
	ANCHOR_TOPRIGHT = { "BOTTOMRIGHT", "TOPRIGHT", 0, 4 }, ANCHOR_TOPLEFT = { "BOTTOMLEFT", "TOPLEFT", 0, 4 },
	ANCHOR_BOTTOMRIGHT = { "TOPLEFT", "BOTTOMRIGHT", 0, -4 }, ANCHOR_BOTTOMLEFT = { "TOPRIGHT", "BOTTOMLEFT", 0, -4 },
}
local helpCard

-- A help's paragraphs: its lines, empty ones dropped ("\n", "\n\n" and the game's "|n" alike).
local function HelpParagraphs(text)
	local list = {}
	if type(text) == "table" then
		for _, line in ipairs(text) do
			if type(line) == "table" or (type(line) == "string" and line ~= "") then list[#list + 1] = line end
		end
		return list
	end
	text = (tostring(text or ""):gsub("|n", "\n"))
	for line in (text .. "\n"):gmatch("(.-)\r?\n") do
		line = line:match("^%s*(.-)%s*$")
		if line ~= "" then list[#list + 1] = line end
	end
	return list
end

-- A line's words before its colon ("Click: ...", "Clic : ...", "点击：..."), a few words only, with the rest; nil
-- when the line has none (a sentence, an hour, colored words).
local FULL_COLON = "\239\188\154"
local function HelpLabel(line)
	local words, rest = line:match("^([^:|]-[^%s:|])%s?:%s+(.+)$")
	if not words then words, rest = line:match("^([^:|]-[^%s:|])%s?" .. FULL_COLON .. "%s*(.+)$") end
	if not words or #words > 32 or words:find("^[%d%s]+$") then return nil end
	-- (a few words: "Clic droit", "Shift-right-click"; more is a sentence)
	local _, spaces = words:gsub("%s", "")
	if spaces > 3 then return nil end
	return line:sub(1, #line - #rest):match("^(.-)%s*$"), rest
end
Skin.HelpParagraphs, Skin.HelpLabel = HelpParagraphs, HelpLabel -- (tests)

local function HelpLine(card, index)
	local line = card.lines[index]
	if line then return line end
	line = { dot = Skin.Glyph(card, "dot", HELP_DOT), text = Skin.CreateText(card, "GameTooltipText") }
	line.text:SetJustifyH("LEFT")
	if line.text.SetWordWrap then line.text:SetWordWrap(true) end
	card.lines[index] = line
	return line
end

-- Gone when its owner is: hidden, or left by the mouse (a moment after); the controller's choice says itself.
local function WatchHelp(self, elapsed)
	self.wait = (self.wait or 0) - elapsed
	if self.wait > 0 then return end
	self.wait = 0.1
	local owner = self.owner
	if not (owner and owner.IsVisible and owner:IsVisible()) then return self:Hide() end
	if U.UsingPad() then return end
	-- (a fight may hide the answer: unknown counts as still over, the owner's leave and the tooltip's hide close it)
	-- (the owner's reach, not only its drawing: a thin piece heard a little beyond its edges, as its hit rect says)
	local left, right, top, bottom
	if owner.GetHitRectInsets then left, right, top, bottom = U.Safe(owner.GetHitRectInsets, owner) end
	local over
	if owner.IsMouseOver then
		if type(left) == "number" and type(right) == "number" and type(top) == "number" and type(bottom) == "number" then
			over = U.Clean(U.Safe(owner.IsMouseOver, owner, -top, bottom, left, -right))
		else
			over = U.Clean(U.Safe(owner.IsMouseOver, owner))
		end
	end
	if over == nil or over == true then
		self.away = 0
		return
	end
	self.away = (self.away or 0) + 0.1
	if self.away >= 0.2 then self:Hide() end
end

function Skin.HelpCard()
	if helpCard then return helpCard end
	local card, skin = Skin.CreateWindow("WandererHelpCard", "TOOLTIP")
	-- (a tip, not a window: the tooltips' least opacity, never brought in front nor reached by the controller)
	skin.minOpacity, skin.isWindow = Skin.TOOLTIP_MIN_OPACITY, false
	card.padSkip, card.noFadeIn = true, true
	card:EnableMouse(false)
	if card.SetClampedToScreen then card:SetClampedToScreen(true) end
	card:SetFrameLevel(200)
	card.title = Skin.CreateText(card, "GameTooltipHeaderText")
	card.title:SetJustifyH("LEFT")
	card.rule = Skin.Rule(card)
	card.lines = {}
	card:SetScript("OnUpdate", WatchHelp)
	card:HookScript("OnHide", function(self) self.owner, self.away = nil, 0 end)
	-- (the game's tooltip shown or put away: this card goes too, one tip at a time)
	if GameTooltip and hooksecurefunc then
		hooksecurefunc(GameTooltip, "Hide", function() if card:IsShown() then card:Hide() end end)
		hooksecurefunc(GameTooltip, "SetOwner", function() if card:IsShown() then card:Hide() end end)
	end
	helpCard = card
	return card
end

-- Placed as a tooltip: beside its owner by the anchor given (the game's ANCHOR_ words, its right unless said),
-- on its left when the screen has no room on its right; at the mouse (or the controller's button) for a cursor.
local function PlaceHelp(card, owner, anchor)
	card:ClearAllPoints()
	if anchor == "ANCHOR_CURSOR" or anchor == "ANCHOR_CURSOR_RIGHT" then
		local x, y = Skin.CursorPoint()
		local scale = card:GetEffectiveScale()
		if x and y and scale and scale > 0 then
			card:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 14, y / scale - 14)
			return
		end
	end
	local point = type(anchor) == "table" and anchor or HELP_POINTS[anchor] or HELP_POINTS.ANCHOR_RIGHT
	if point == HELP_POINTS.ANCHOR_RIGHT then
		local ok, right = pcall(owner.GetRight, owner)
		local screen = UIParent.GetRight and UIParent:GetRight()
		right = ok and U.Clean(right) or nil
		if right and screen and right * owner:GetEffectiveScale() + card:GetWidth() * card:GetEffectiveScale()
			> screen * UIParent:GetEffectiveScale() then
			point = HELP_POINTS.ANCHOR_LEFT
		end
	end
	card:SetPoint(point[1], owner, point[2], point[3], point[4])
end

-- Shows the help card beside owner: text (the help's words, or lines as Skin.ShowTip takes them, or a function of
-- the owner giving either), anchor (Skin.ShowTip's), title (its title; nil: the first line when short, else
-- "Help"; false: none). True when shown.
function Skin.ShowHelp(owner, text, anchor, title)
	if type(text) == "function" then
		local ok, made = pcall(text, owner)
		text = ok and made or nil
	end
	if type(title) == "function" then
		local ok, made = pcall(title, owner)
		title = ok and made or nil
	end
	if not owner or U.IsSecret(text) or text == nil or text == "" then return false end
	local paragraphs = HelpParagraphs(text)
	if title == nil then
		-- (the first line its title when it reads as one: short, no "Words: rest", no end of sentence)
		local first = paragraphs[1]
		if type(text) == "table" and type(first) == "string" then
			title = table.remove(paragraphs, 1)
		elseif paragraphs[2] and type(first) == "string" and #first <= 48 and not HelpLabel(first) and not first:find("[%.!?]$") then
			title = table.remove(paragraphs, 1)
		else
			title = ns.L.HELP
		end
	end
	if not paragraphs[1] and not title then return false end
	local card = Skin.HelpCard()
	card.owner, card.away, card.wait = owner, 0, 0.1
	-- The look: the game's tooltip frame in the game's look; the style chosen in Wanderer's.
	local skin = Skin.Get(card)
	if skin then
		if Skin.GameWindows() then skin:SetFixedStyle("blizzard", 95)
		elseif skin.fixedStyle then skin:SetFixedStyle(nil, nil)
		else skin:ApplyStyle() end
	end
	card:SetScale(Skin.WindowScale())
	local textScale = Skin.TextScale()
	local bodyFont, titleFont = Skin.FontFor("GameTooltipText"), Skin.FontFor("GameTooltipHeaderText")
	local lineHeight = Skin.LineHeight(bodyFont)
	local inner = math.floor(HELP_WIDTH * textScale) - HELP_PAD * 2
	local bullets = (title and true or false) or paragraphs[2] ~= nil
	local dot = math.floor(HELP_DOT * textScale + 0.5)
	local indent = bullets and dot + 7 or 0
	-- Words first, measured unbounded: the card as narrow as its longest line allows.
	local width = 0
	card.title:SetShown(title and true or false)
	card.rule:SetShown(title and paragraphs[1] ~= nil and true or false)
	if title then
		card.title:SetFontObject(titleFont)
		card.title:SetTextColor(Skin.RGB("gold"))
		card.title:SetWidth(0)
		card.title:SetText(title)
		width = U.Measure(card.title, "GetStringWidth", 120)
	end
	for index, words in ipairs(paragraphs) do
		local line = HelpLine(card, index)
		line.text:SetFontObject(bodyFont)
		local r, g, b = Skin.RGB("text")
		if type(words) == "table" then
			r, g, b = words[2] or r, words[3] or g, words[4] or b
			words = words[1]
		else
			local label, rest = HelpLabel(words)
			if label then words = Skin.Colorize(label, "label") .. " " .. rest end
		end
		line.text:SetTextColor(r, g, b)
		line.text:SetWidth(0)
		line.text:SetText(words or "")
		width = math.max(width, U.Measure(line.text, "GetStringWidth", inner) + indent)
		line.dot:SetSize(dot, dot)
		line.dot:SetVertexColor(Skin.RGB("label", 0.85))
		line.dot:SetShown(bullets)
		line.text:Show()
	end
	for index = #paragraphs + 1, #card.lines do
		card.lines[index].text:Hide()
		card.lines[index].dot:Hide()
	end
	width = math.min(inner, math.max(math.floor(width + 1), 80))
	-- Then laid out, top to bottom.
	local y = HELP_PAD
	if title then
		card.title:ClearAllPoints()
		card.title:SetPoint("TOPLEFT", card, "TOPLEFT", HELP_PAD, -y)
		card.title:SetWidth(width)
		y = y + U.Measure(card.title, "GetStringHeight", Skin.LineHeight(titleFont))
		if paragraphs[1] then
			card.rule:ClearAllPoints()
			card.rule:SetPoint("TOPLEFT", card, "TOPLEFT", HELP_PAD, -(y + 5))
			card.rule:SetPoint("TOPRIGHT", card, "TOPLEFT", HELP_PAD + width, -(y + 5))
			y = y + 11
		end
	end
	local gap = math.floor(HELP_GAP * textScale + 0.5)
	for index = 1, #paragraphs do
		local line = card.lines[index]
		if index > 1 then y = y + gap end
		line.text:ClearAllPoints()
		line.text:SetPoint("TOPLEFT", card, "TOPLEFT", HELP_PAD + indent, -y)
		line.text:SetWidth(width - indent)
		line.dot:ClearAllPoints()
		line.dot:SetPoint("TOPLEFT", card, "TOPLEFT", HELP_PAD, -(y + math.max(0, math.floor((lineHeight - 3 - dot) / 2))))
		y = y + U.Measure(line.text, "GetStringHeight", lineHeight)
	end
	card:SetSize(width + HELP_PAD * 2, math.floor(y + HELP_PAD + 0.5))
	PlaceHelp(card, owner, anchor)
	card:Show()
	if card.Raise then card:Raise() end
	return true
end

-- The words the help card shows now (its title and lines, one per line), "" when hidden: for tests and debug.
function Skin.HelpWords()
	if not (helpCard and helpCard:IsShown()) then return "" end
	local words = {}
	if helpCard.title:IsShown() then words[#words + 1] = helpCard.title:GetText() or "" end
	for _, line in ipairs(helpCard.lines) do
		if line.text:IsShown() then words[#words + 1] = line.text:GetText() or "" end
	end
	return table.concat(words, "\n")
end

-- Whose help the card shows now (nil: none shown).
function Skin.HelpOwner()
	return helpCard and helpCard:IsShown() and helpCard.owner or nil
end

-- The help card put away: the one of owner only when given.
function Skin.HideHelp(owner)
	if helpCard and helpCard:IsShown() and (owner == nil or helpCard.owner == owner) then helpCard:Hide() end
end

-- A game thing's tooltip beside owner (anchor: "ANCHOR_RIGHT" unless said), the one way the family shows an item, a
-- spell or a slot: the game's own content (stats, costs, comparisons, and what Wanderer and its modules add to
-- it: sell price, upgrade, trainer, marks) on Wanderer's dressed tooltip, then extra (Skin.ShowTip's lines, none in
-- gold; or a function of the owner giving them). what: an item's link (a string), an item id (a number),
-- { spell = id }, { trait = a talent's entry, rank = its rank (the words of that rank, as the game's talent window says
-- them; spell = id as a fallback) }, or a function(tooltip) filling it with one of the game's setters (SetBagItem, SetInventoryItem,
-- SetLootItem...; false when it had nothing to show). The game showing nothing: extra alone (Skin.ShowTip).
-- True when shown.
function Skin.ShowGameTip(owner, what, anchor, extra)
	if what == nil or what == "" then return extra ~= nil and Skin.ShowTip(owner, extra, anchor) or false end
	Skin.HideHelp()
	local tip = GameTooltip
	tip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	local ok, filled
	if type(what) == "function" then ok, filled = pcall(what, tip)
	elseif type(what) == "number" then ok = pcall(tip.SetItemByID, tip, what)
	elseif type(what) == "string" then ok = pcall(tip.SetHyperlink, tip, what)
	elseif type(what) == "table" and what.trait and (tip.SetTraitEntry or tip.AppendInfo) then
		local rank = math.max(1, tonumber(what.rank) or 1)
		-- (the game's own way to a talent at a rank: its setter, else the getter its talent window appends)
		if tip.SetTraitEntry then ok = pcall(tip.SetTraitEntry, tip, what.trait, rank)
		else ok = pcall(tip.AppendInfo, tip, "GetTraitEntry", what.trait, rank) end
		-- (the game saying nothing of that entry: the talent's spell, its first rank)
		if (not ok or (tip:NumLines() or 0) == 0) and what.spell then ok = pcall(tip.SetSpellByID, tip, what.spell) end
	elseif type(what) == "table" and what.spell then ok = pcall(tip.SetSpellByID, tip, what.spell) end
	if not ok or filled == false or (tip:NumLines() or 0) == 0 then
		tip:Hide()
		return extra ~= nil and Skin.ShowTip(owner, extra, anchor) or false
	end
	local lines = extra
	if type(lines) == "function" then
		local fine, made = pcall(lines, owner)
		lines = fine and made or nil
	end
	if type(lines) == "table" then
		for _, line in ipairs(lines) do
			if type(line) == "table" then tip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true)
			else tip:AddLine(line, 1, 1, 1, true) end
		end
	elseif lines ~= nil and lines ~= "" then
		tip:AddLine(tostring(lines), 1, 1, 1, true)
	end
	tip:Show()
	return true
end

-- After a drawing under a still mouse (a wheel turned, a list filled again, a page changed): the piece of owner the
-- mouse is on told again, left then come over, so its tooltip and its tint are those of what it shows now, never of
-- what it showed before. The game's own (protected) pieces are left alone. True when one was told.
function Skin.RefreshHover(owner)
	local focus = U.MouseFocus()
	-- (a forbidden frame, the trade's gold field: nothing of it can be read)
	if not (owner and focus and focus ~= owner and U.Safe(focus.IsForbidden, focus) == false) then return false end
	if not (focus.IsVisible and U.Clean(U.Safe(focus.IsVisible, focus))) then return false end
	if focus.IsProtected and U.Clean(U.Safe(focus.IsProtected, focus)) then return false end
	if not U.Above(focus, owner) then return false end
	for _, script in ipairs({ "OnLeave", "OnEnter" }) do
		local run = _G.ExecuteFrameScript
		if not (run and pcall(run, focus, script, false)) then
			local handler = focus.GetScript and focus:GetScript(script)
			if handler then pcall(handler, focus, false) end
		end
	end
	return true
end

-- A tip put away when its owner is left: the game's tooltip if it is the owner's (or always: all), the help card.
function Skin.HideTip(owner, all)
	if all or GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
	Skin.HideHelp(owner)
end

-- A help under the mouse on frame (Skin.ShowHelp's words, anchor and title), gone when it leaves: for the hints
-- that are a help rather than a name (the modules' "?" of their own, a page's explanation).
function Skin.HelpTip(frame, text, anchor, title)
	frame:HookScript("OnEnter", function(self) Skin.ShowHelp(self, text, anchor, title) end)
	frame:HookScript("OnLeave", function(self) Skin.HideHelp(self) end)
end

-- A sheet beside a window (a quest's, a creature's): on the window's right when the screen has room, else on its
-- left; room on neither (a 1080p screen, the window in the middle): the window slides aside for this time only
-- (its kept place comes back next time), the sheet on its right. As tall as the window, unless height is given
-- (then that tall, from the window's top). Returns whether it went on the left.
-- opts: { still (the window never moves: no room on either side of it, the sheet goes to the left of
-- opts.holder when there is room there, else in the screen's middle), holder (the frame the window itself
-- stands beside) }. Given opts, it returns the side instead: "right", "left" or "center".
function Skin.Beside(sheet, owner, width, gap, height, opts)
	if not (sheet and owner) then return opts and "right" or false end
	gap = gap or 4
	sheet:ClearAllPoints()
	-- (on the screen's scale: the window's edges, the sheet's width, the screen's)
	local scale = owner:GetEffectiveScale()
	local left, right = (owner:GetLeft() or 0) * scale, (owner:GetRight() or 0) * scale
	local screen = (UIParent:GetRight() or 0) * UIParent:GetEffectiveScale()
	local need = (gap + width) * scale
	local side, anchor = "right", owner
	if right + need > screen then
		if left - need >= 0 then
			side = "left"
		elseif type(opts) == "table" and opts.still then
			-- (the window stays: left of what it stands beside when there is room, else in the middle)
			local holder = opts.holder
			local holderLeft = holder and holder.GetLeft and holder:GetLeft()
			if holderLeft and holderLeft * holder:GetEffectiveScale() - need >= 0 then
				side, anchor = "left", holder
			else
				side = "center"
			end
		elseif scale > 0 and owner:GetTop() then
			local top = owner:GetTop()
			owner:ClearAllPoints()
			owner:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", math.max(0, screen - need - (right - left)) / scale, top)
		end
	end
	if side == "center" then
		sheet:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		sheet:SetHeight(height or owner:GetHeight() or 0)
	elseif side == "left" then
		if anchor ~= owner then
			-- (beside the holder, level with the window's top: the gap between both tops, on the sheet's scale)
			local sheetScale = sheet:GetEffectiveScale()
			local drop = ((owner:GetTop() or 0) * scale - (anchor:GetTop() or 0) * anchor:GetEffectiveScale())
				/ (sheetScale > 0 and sheetScale or 1)
			sheet:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -gap, drop)
			sheet:SetHeight(height or owner:GetHeight() or 0)
		else
			sheet:SetPoint("TOPRIGHT", owner, "TOPLEFT", -gap, 0)
		end
		if anchor == owner and not height then
			sheet:SetPoint("BOTTOMRIGHT", owner, "BOTTOMLEFT", -gap, 0)
		end
	else
		sheet:SetPoint("TOPLEFT", owner, "TOPRIGHT", gap, 0)
		if not height then sheet:SetPoint("BOTTOMLEFT", owner, "BOTTOMRIGHT", gap, 0) end
	end
	if height then sheet:SetHeight(height) end
	if type(opts) == "table" then return side end
	return side == "left"
end

-- The game's window out of sight while Wanderer's is used in its place (still open under it), back in its
-- place otherwise; the game places its windows again and again (another one opened, its tabs): out of sight
-- each time. away() says when. opts as U.GameWindowAway: how it is kept (method "tuck" under a hidden parent,
-- "event" never opened, else off-screen), what closes the game's side (close), what opens it again (reopen).
-- Gives Place(), to call when that changes, and the object of U.GameWindowAway (Set(away), Away()).
function Skin.AsideGameWindow(frame, away, opts)
	local object = U.GameWindowAway(frame, opts)
	local function Place() object.Set(away() and true or false) end
	frame:HookScript("OnShow", Place)
	if UpdateUIPanelPositions then
		hooksecurefunc("UpdateUIPanelPositions", function() if away() then Place() end end)
	end
	return Place, object
end

-- A button in the game's own look, for a game window (the mailbox, a merchant): as wide as its words (button:Fit()
-- after they change).
function Skin.GameButton(parent, name, text, onClick, tip)
	local made = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
	made:SetHeight(24)
	made:SetText(text)
	function made:Fit() self:SetWidth(math.max(90, U.Measure(self:GetFontString() or self, "GetStringWidth", 80) + 28)) end
	made:Fit()
	made:SetScript("OnClick", onClick)
	if tip then Skin.Tooltip(made, tip, "ANCHOR_RIGHT") end
	return made
end

-- An item's tooltip under the mouse: item(frame) gives its link (a string) or its id (a number).
function Skin.ItemTooltip(frame, item, anchor)
	frame:HookScript("OnEnter", function(self) Skin.ShowGameTip(self, item(self), anchor or "ANCHOR_LEFT") end)
	frame:HookScript("OnLeave", function(self) Skin.HideTip(self) end)
end

-- Keys ------------------------------------------------------------------------------------------------------------
-- A key pressed to be set (the settings' Keys page, the welcome's reveal key): Skin.MODIFIER_KEYS only change
-- another (never a key of their own); Skin.FullKey(key) names it with the modifiers held, as the game does
-- ("ALT-CTRL-SHIFT-F"); Skin.KeyText(key) in the game's words; Skin.BindingName(command) an action's name.
Skin.MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true,
	RMETA = true, UNKNOWN = true }
function Skin.FullKey(key)
	local prefix = ""
	if IsAltKeyDown and IsAltKeyDown() then prefix = prefix .. "ALT-" end
	if IsControlKeyDown and IsControlKeyDown() then prefix = prefix .. "CTRL-" end
	if IsShiftKeyDown and IsShiftKeyDown() then prefix = prefix .. "SHIFT-" end
	return prefix .. key
end
-- A controller's button ("PAD1", "SHIFT-PADBACK"), never the keyboard's number pad.
function Skin.IsPadKey(key) return key:find("^PAD") ~= nil or key:find("-PAD", 1, true) ~= nil end
function Skin.KeyText(key)
	-- (a controller's: its own sign, Shift and Ctrl as the buttons the game lends for them)
	local pad = Skin.IsPadKey(key) and ns.Pad.KeyIcons and ns.Pad.KeyIcons(key)
	if pad then return pad end
	local words = GetBindingText and GetBindingText(key, "KEY_")
	return type(words) == "string" and words ~= "" and words or key
end
-- A button waiting for a key once asked (listener:Set(true), out of a fight): the next key pressed is given to
-- opts.onKey(full key, with its modifiers); Escape lets it go, a modifier alone waits for the rest. The key pressed
-- does nothing else meanwhile. One listener at a time; a fight beginning, or the button hidden, stops it.
-- opts.onChange(listening): to draw it again. listener:Listening().
local keyListener, keyGuard
function Skin.KeyListener(button, opts)
	opts = opts or {}
	local listener = { on = false }
	function listener:Set(on)
		on = on and true or false
		if on and keyListener and keyListener ~= self then keyListener:Set(false) end
		if on then keyListener = self elseif keyListener == self then keyListener = nil end
		self.on = on
		if button.EnableKeyboard then button:EnableKeyboard(on) end
		-- (a controller's button too: the game reads them apart, out of a fight only)
		if button.EnableGamePadButton and not InCombatLockdown() and (on == false or U.UsingPad()) then
			button:EnableGamePadButton(on)
		end
		if on and button.SetPropagateKeyboardInput then pcall(button.SetPropagateKeyboardInput, button, false) end
		if opts.onChange then opts.onChange(on) end
	end
	function listener:Listening() return self.on end
	button:SetScript("OnKeyDown", function(_, key)
		if not listener.on then return end
		if key == "ESCAPE" then
			Skin.Play("click")
			return listener:Set(false)
		end
		if Skin.MODIFIER_KEYS[key] then return end
		listener:Set(false)
		if opts.onKey then opts.onKey(Skin.FullKey(key)) end
	end)
	-- (the right button alone lets it go, as Escape; a stick pushed, the buttons lent as Shift, Ctrl or Alt: no key)
	pcall(button.SetScript, button, "OnGamePadButtonDown", function(_, key)
		if not listener.on or type(key) ~= "string" then return end
		local full = Skin.FullKey(key)
		if full == "PAD2" then
			Skin.Play("click")
			return listener:Set(false)
		end
		if key:find("^PAD[LR]STICK.") or ns.Pad.Lent(key) then return end
		listener:Set(false)
		if opts.onKey then opts.onKey(full) end
	end)
	button:HookScript("OnHide", function() if listener.on then listener:Set(false) end end)
	-- (a fight begins: no more listening, before the game locks the keys)
	if not keyGuard then
		keyGuard = CreateFrame("Frame")
		keyGuard:RegisterEvent("PLAYER_REGEN_DISABLED")
		keyGuard:SetScript("OnEvent", function() if keyListener then keyListener:Set(false) end end)
	end
	return listener
end

function Skin.BindingName(command)
	return _G["BINDING_NAME_" .. command] or command
end

-- Buttons and choices --------------------------------------------------------------------------------------------

-- A button: "main" (gold, the one of its window), else quiet (an outline). Dimmed while it cannot be used.
-- button:Fit() makes it as wide as its words (at least minimum).
function Skin.Button(parent, text, onClick, kind, minimum)
	if Skin.Game("UIPanelButtonTemplate") then
		-- The game's red button (its options' own): its three pieces, its pressed and greyed looks, its fonts.
		local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		button:SetHeight(22)
		button:SetText(text or "")
		button.caption = button:GetFontString()
		if not button.caption then
			-- (a game that gives the button no words yet: its own, in the game's button font)
			button.caption = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			button:SetFontString(button.caption)
			button:SetText(text or "")
		end
		-- (a ground nobody sees: some windows tint it)
		button.ground = button:CreateTexture(nil, "BACKGROUND", nil, -8)
		button.ground:Hide()
		function button:Fit()
			self:SetWidth(math.max(minimum or 0, U.Measure(self.caption, "GetStringWidth", 60) + 40))
		end
		button:Fit()
		button:SetScript("OnClick", function(self, ...)
			Skin.Play(kind == "main" and "confirm" or "click")
			onClick(self, ...)
		end)
		return button
	end
	local button = CreateFrame("Button", nil, parent)
	button:SetHeight(Skin.BUTTON[kind == "main" and "main" or "normal"])
	button.ground = button:CreateTexture(nil, "BACKGROUND")
	button.ground:SetAllPoints()
	button.caption = Skin.CreateText(button, kind == "main" and "GameFontNormal" or "GameFontHighlightSmall")
	button.caption:SetPoint("CENTER")
	button:SetFontString(button.caption)
	if kind == "main" then
		button.ground:SetColorTexture(COLORS.goldDeep[1], COLORS.goldDeep[2], COLORS.goldDeep[3], 1)
		Skin.Edges(button, Skin.RGB("edge", 1))
		button.caption:SetTextColor(COLORS.onGold[1], COLORS.onGold[2], COLORS.onGold[3])
	else
		button.ground:SetColorTexture(1, 1, 1, 0.04)
		Skin.Edges(button, Skin.RGB("gold", 0.3))
		button.caption:SetTextColor(COLORS.kicker[1], COLORS.kicker[2], COLORS.kicker[3])
	end
	local hover = button:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	button:SetText(text)
	function button:Fit()
		self:SetWidth(math.max(minimum or 0, U.Measure(self.caption, "GetStringWidth", 60) + 28))
	end
	button:Fit()
	button:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
	button:SetScript("OnDisable", function(self) self:SetAlpha(0.4) end)
	button:SetScript("OnMouseDown", function(self)
		if not self:IsEnabled() then return end
		self.caption:SetPoint("CENTER", 1, -1)
		self.ground:SetVertexColor(0.8, 0.8, 0.8)
	end)
	button:SetScript("OnMouseUp", function(self)
		self.caption:SetPoint("CENTER", 0, 0)
		self.ground:SetVertexColor(1, 1, 1)
	end)
	button:SetScript("OnClick", function(self, ...)
		Skin.Play(kind == "main" and "confirm" or "click")
		onClick(self, ...)
	end)
	return button
end

-- A choice on or off: a small box with its label beside it (a click on either). get() is read each time it is
-- drawn (check:Refresh()), set(value) called on a click; tip: its tooltip.
-- The game's checkbox (its options' own, MinimalCheckboxTemplate) in a box of the game look: a click on it does
-- what a click on the row does (the row holds the state; the box only shows it).
local GAME_CHECK = 26
local function GameCheckBox(owner, size)
	local ok, box = pcall(CreateFrame, "CheckButton", nil, owner, "MinimalCheckboxTemplate")
	if not (ok and box) then return nil end
	box:SetSize(size, size)
	-- (the controller stops on the row only: the box is the row's own picture, never a second stop)
	box.padPass = true
	box:SetScript("OnClick", function(self)
		-- (the row decides: the box drawn back as it was, then the row clicked)
		self:SetChecked(not self:GetChecked())
		owner:Click()
	end)
	-- (the row hovered lights the box, as the game's options do)
	owner:HookScript("OnEnter", function() if box.LockHighlight then box:LockHighlight() end end)
	owner:HookScript("OnLeave", function() if box.UnlockHighlight then box:UnlockHighlight() end end)
	owner:HookScript("OnEnable", function() box:Enable() end)
	owner:HookScript("OnDisable", function() box:Disable() end)
	return box
end

function Skin.Check(parent, label, get, set, tip)
	local function Click(self)
		set(not get())
		Skin.Play("mark")
		self:Refresh()
	end
	if Skin.Game("MinimalCheckboxTemplate") then
		local check = CreateFrame("Button", nil, parent)
		check:SetHeight(18)
		check.box = GameCheckBox(check, GAME_CHECK)
		if check.box then
			check.box:SetPoint("LEFT", check, "LEFT", -4, 0)
			-- (its words in the game's white, beside the box)
			check.text = Skin.CreateText(check, "GameFontHighlight")
			check.text:SetPoint("LEFT", check.box, "RIGHT", 2, 0)
			check.mark = check.box.GetCheckedTexture and check.box:GetCheckedTexture() or check.box
			function check:Refresh() self.box:SetChecked(get() and true or false) end
			function check:SetLabel(text)
				self.text:SetText(text)
				self:SetWidth(text == "" and GAME_CHECK - 8 or GAME_CHECK - 4 + U.Measure(self.text, "GetStringWidth", 160))
			end
			check:SetScript("OnClick", Click)
			if tip then Skin.Tooltip(check, tip) end
			check:SetLabel(label)
			check:Refresh()
			return check
		end
		check:Hide()
	end
	local check = CreateFrame("Button", nil, parent)
	check:SetHeight(18)
	check.box = CreateFrame("Frame", nil, check)
	check.box:SetSize(14, 14)
	check.box:SetPoint("LEFT")
	local ground = check.box:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(0, 0, 0, 0.45)
	Skin.Edges(check.box, Skin.RGB("edge", 0.9))
	check.mark = Skin.Glyph(check.box, "check", 12)
	check.mark:SetPoint("CENTER")
	check.mark:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
	check.text = Skin.Text(check, "GameTooltipText", "soft")
	check.text:SetPoint("LEFT", check.box, "RIGHT", 7, 0)
	function check:Refresh() self.mark:SetShown(get() and true or false) end
	function check:SetLabel(text)
		self.text:SetText(text)
		-- (no words: the box alone takes the click, not the row it sits on)
		self:SetWidth(text == "" and 16 or 21 + U.Measure(self.text, "GetStringWidth", 160))
	end
	check:SetScript("OnMouseDown", function(self) self.box:SetPoint("LEFT", 1, -1) end)
	check:SetScript("OnMouseUp", function(self) self.box:SetPoint("LEFT", 0, 0) end)
	check:SetScript("OnClick", Click)
	if tip then Skin.Tooltip(check, tip) end
	check:SetLabel(label)
	check:Refresh()
	return check
end

-- A switch: on (gold, its knob to the right) or off. switch:Set(on) draws it; onClick(switch) on a click.
-- size: "small" (28 x 14, a card's heading) or the settings' (36 x 18).
function Skin.Switch(parent, onClick, size)
	local small = size == "small"
	if Skin.Game("MinimalCheckboxTemplate") then
		-- The game has no switch: its answer is its checkbox. switch:Set(on) checks it.
		local switch = CreateFrame("Button", nil, parent)
		switch:SetSize(small and 22 or 26, small and 22 or 26)
		switch.box = GameCheckBox(switch, small and 22 or 26)
		if switch.box then
			switch.box:SetAllPoints()
			function switch:Set(on)
				self.on = on and true or false
				self.box:SetChecked(self.on)
			end
			switch:SetScript("OnClick", onClick)
			switch:Set(false)
			return switch
		end
		switch:Hide()
	end
	local switch = CreateFrame("Button", nil, parent)
	switch:SetSize(small and 28 or 36, small and 14 or 18)
	switch.track = switch:CreateTexture(nil, "BACKGROUND")
	switch.track:SetAllPoints()
	switch.edges = Skin.Edges(switch, Skin.RGB("gold", 0.3))
	switch.knob = switch:CreateTexture(nil, "ARTWORK")
	switch.knob:SetSize(small and 10 or 12, small and 10 or 12)
	local inset = small and 2 or 3
	function switch:Set(on)
		self.on = on and true or false
		self.knob:ClearAllPoints()
		if self.on then
			self.track:SetColorTexture(COLORS.goldDeep[1], COLORS.goldDeep[2], COLORS.goldDeep[3], 1)
			self.edges.Color(Skin.RGB("edge", 1))
			self.knob:SetColorTexture(1, 0.96, 0.84, 1)
			self.knob:SetPoint("RIGHT", self, "RIGHT", -inset, 0)
		else
			self.track:SetColorTexture(0, 0, 0, 0.45)
			self.edges.Color(Skin.RGB("kicker", 0.35))
			self.knob:SetColorTexture(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
			self.knob:SetPoint("LEFT", self, "LEFT", inset, 0)
		end
	end
	switch:SetScript("OnClick", onClick)
	switch:Set(false)
	return switch
end

-- A small button, for a window's bar or a row: framed, its words saying what it does, its tooltip; a link's
-- methods (SetLabel), so it takes a link's place. Every action is one of these (or Skin.Button), never a bare
-- word to guess. height: 22 unless said.
function Skin.SmallButton(parent, text, onClick, tooltip, height)
	local button = Skin.Button(parent, text or "", function(self, ...) if onClick then onClick(self, ...) end end)
	button:SetHeight(height or Skin.BUTTON.small)
	function button:SetLabel(label)
		self:SetText(label or "")
		self:Fit()
	end
	if tooltip then Skin.Tooltip(button, tooltip) end
	return button
end

-- The button that shows the way to a dungeon's or a raid's entrance. button:For(area): shown when its door is known (Util.Door).
function Skin.DoorButton(parent, height)
	local button = Skin.SmallButton(parent, ns.L.GO_THERE, function(self) if self.go then self.go() end end, ns.L.DOOR_GO_DESC, height)
	function button:For(area)
		self.go = U.DoorGo(area)
		self:SetShown(self.go ~= nil)
	end
	button:Hide()
	return button
end

-- A quiet button made of one glyph (a cog, an undo...): in the label's color, gold under the mouse, its
-- tooltip (a line, lines, or a function giving them). size: the glyph's (the button a little larger).
-- rightWord: only when its right click does something else than its left one (the pad's top button then, said
-- with that word); a caller may also set button.padRight (and padRightWord) itself.
function Skin.GlyphButton(parent, name, size, tooltip, onClick, rightWord)
	local button = CreateFrame("Button", nil, parent)
	size = size or 14
	button:SetSize(size + 6, size + 6)
	if rightWord then
		button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		button.padRight, button.padRightWord = true, rightWord ~= true and rightWord or nil
	end
	button.glyph = Skin.Glyph(button, name, size)
	button.glyph:SetPoint("CENTER")
	function button:Tint(role)
		local c = COLORS[role] or COLORS.label
		self.glyph:SetVertexColor(c[1], c[2], c[3])
	end
	button:SetScript("OnEnter", function(self) self:Tint("gold") end)
	button:SetScript("OnLeave", function(self) self:Tint(self.role or "label") end)
	button:SetScript("OnMouseDown", function(self) self.glyph:SetPoint("CENTER", 1, -1) end)
	button:SetScript("OnMouseUp", function(self) self.glyph:SetPoint("CENTER", 0, 0) end)
	button:SetScript("OnClick", function(self, mouse)
		Skin.Play("click")
		if onClick then onClick(self, mouse) end
	end)
	if tooltip then Skin.Tooltip(button, tooltip, "ANCHOR_BOTTOM") end
	return button
end

-- A list to choose from: a button showing the choice (placeholder before one), a menu of all of them.
-- choices() gives { { id, label } }, get() the id chosen, set(id) chooses. box:Refresh() after a change.
-- As wide as its words, between minimum and maximum (220 unless said): a longer choice is cut, whole under
-- the mouse. tip: its tooltip (Skin.ShowTip's lines), under the cut choice when there is one (one tooltip:
-- never Skin.Tooltip on top of it).
local DROPDOWN_MAX = 220
-- A choice cut short: whole under the mouse, its tooltip under it (both looks).
local function DropdownTip(box, caption, tip)
	box:HookScript("OnEnter", function(self) Skin.ShowTip(self, Skin.WholeTip(caption, tip, self, self.chosenLabel)) end)
	box:HookScript("OnLeave", function(self) Skin.HideTip(self) end)
end

-- What both looks share: the words of the choice made, and the box as wide as them, within its bounds.
local function DropdownLabel(choices, get, placeholder)
	local label, chosen = placeholder or "", get()
	for _, choice in ipairs(choices()) do
		if choice.id == chosen then label = choice.label end
	end
	return label
end
local function DropdownFit(box, caption, minimum, maximum)
	function box:Fit()
		local wanted = U.Measure(caption, "GetStringWidth", 60) + 34
		self:SetWidth(math.min(maximum or DROPDOWN_MAX, math.max(minimum or 0, wanted)))
	end
end

-- The game's list (WowStyle1DropdownTemplate, its menu of round choices): the same box's methods.
local function GameDropdown(parent, choices, get, set, placeholder, minimum, maximum, tip)
	local ok, box = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if not (ok and box and box.SetupMenu) then return nil end
	box.caption = type(box.Text) == "table" and box.Text or nil
	if not box.caption then
		box.caption = Skin.CreateText(box, "GameFontHighlight")
		box.caption:SetPoint("LEFT", box, "LEFT", 8, 0)
		box.caption:SetPoint("RIGHT", box, "RIGHT", -22, 0)
	end
	local function Build(_, root)
		for _, choice in ipairs(choices()) do
			root:CreateRadio(choice.label, function() return get() == choice.id end, function()
				set(choice.id)
				Skin.Play("click")
				-- (drawn again once the menu has answered)
				C_Timer.After(0, function() box:Refresh() end)
			end)
		end
	end
	box:SetupMenu(Build)
	-- (its window closed with the menu open: the menu goes with it)
	box:HookScript("OnHide", function(self)
		if self.IsMenuOpen and self.CloseMenu and self:IsMenuOpen() then pcall(self.CloseMenu, self) end
	end)
	DropdownFit(box, box.caption, minimum, maximum)
	function box:Refresh()
		local label = DropdownLabel(choices, get, placeholder)
		self.chosenLabel = label
		if self.OverrideText then self:OverrideText(label) else self.caption:SetText(label) end
		self:Fit()
	end
	-- (the pad's press opens the menu: the game's list opens on the mouse's press, not its click; with the controller,
	-- a card of ours, as every menu of the kit: the game's own menu opened by an addon blocks the game's actions, Pad.lua)
	function box:padClick()
		if ns.Pad and ns.Pad.Menu and ns.Pad.On() then
			ns.Pad.Menu(self, Build)
		elseif self.OpenMenu then
			self:OpenMenu()
		end
		return true
	end
	-- (its words: the game's OverrideText writes them through SetText, so SetText only writes them, never back to it)
	function box:SetText(text) self.caption:SetText(text or "") end
	DropdownTip(box, box.caption, tip)
	box:Refresh()
	return box
end

function Skin.Dropdown(parent, choices, get, set, placeholder, minimum, maximum, tip)
	if Skin.Game("WowStyle1DropdownTemplate") then
		local made = GameDropdown(parent, choices, get, set, placeholder, minimum, maximum, tip)
		if made then return made end
	end
	local box
	box = Skin.Button(parent, "", function(self)
		-- (its window closed with the menu open: the menu goes with it, as the game's list does)
		U.Menu(self, function(_, root)
			for _, choice in ipairs(choices()) do
				root:CreateRadio(choice.label, function() return get() == choice.id end, function()
					set(choice.id)
					box:Refresh()
				end)
			end
		end, true)
	end, nil, minimum)
	box.arrow = Skin.Glyph(box, "down", 9, "OVERLAY")
	box.arrow:SetPoint("RIGHT", box, "RIGHT", -8, 0)
	-- (its words from its left edge to the arrow, on one line)
	local caption = box.caption
	local function Place(dx, dy)
		caption:ClearAllPoints()
		caption:SetPoint("LEFT", box, "LEFT", 10 + dx, dy)
		caption:SetPoint("RIGHT", box.arrow, "LEFT", -6 + dx, dy)
	end
	Place(0, 0)
	caption:SetJustifyH("LEFT")
	if caption.SetWordWrap then caption:SetWordWrap(false) end
	box:SetScript("OnMouseDown", function(self)
		if not self:IsEnabled() then return end
		Place(1, -1)
		self.ground:SetVertexColor(0.8, 0.8, 0.8)
	end)
	box:SetScript("OnMouseUp", function(self)
		Place(0, 0)
		self.ground:SetVertexColor(1, 1, 1)
	end)
	DropdownFit(box, caption, minimum, maximum)
	function box:Refresh()
		local label = DropdownLabel(choices, get, placeholder)
		self.chosenLabel = label
		self:SetText(label)
		self:Fit()
	end
	DropdownTip(box, caption, tip)
	box:Refresh()
	return box
end

-- What the three looks of a row of choices share: a click, the words each begins with.
local function ChoiceClick(bar, key, onPick)
	return function()
		Skin.Play("click")
		bar:Select(key)
		onPick(key)
	end
end
local function ChoiceLabels(bar, list)
	local labels = {}
	for index, choice in ipairs(list) do labels[index] = choice[2] end
	bar:SetLabels(labels)
	return bar
end

-- A row of choices, one of them chosen (in gold): { { key, label }, ... }; onPick(key). bar:Select(key),
-- bar:SetLabels({ label, ... }).
-- One of the game's options' tabs (MinimalTabTemplate): its words in button.text, chosen with button:SetSelected.
local function GameTab(owner)
	local ok, tab = pcall(CreateFrame, "Button", nil, owner, "MinimalTabTemplate")
	if not (ok and tab) then return nil end
	tab.text = type(tab.Text) == "table" and tab.Text or nil
	if not tab.text then
		tab.text = Skin.CreateText(tab, "GameFontNormalSmall")
		tab.text:SetPoint("BOTTOM", tab, "BOTTOM", 0, 4)
	end
	tab.text:SetJustifyH("CENTER")
	-- (chosen or not, the game's own drawing: its pictures, its words lifted and whitened)
	function tab:Choose(on)
		if self.SetSelected then self:SetSelected(on and true or false) end
		if not self.SetSelected or not self.UpdateAtlas then
			local c = COLORS[on and "text" or "gold"]
			self.text:SetTextColor(c[1], c[2], c[3])
		end
	end
	return tab
end

-- The game look's row of choices: the game's round buttons (UIRadialButtonTemplate, the one of its menus), each with
-- its words beside it; the one chosen ticked. The same bar's methods as the other looks.
local function GameRadios(parent, list, onPick, height)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(height or 32)
	bar.buttons = {}
	local previous
	for _, choice in ipairs(list) do
		local key = choice[1]
		local button = CreateFrame("Button", nil, bar)
		button:SetHeight(height or 32)
		local ok, radio = pcall(CreateFrame, "CheckButton", nil, button, "UIRadialButtonTemplate")
		if not (ok and radio) then bar:Hide() return nil end
		radio:SetSize(18, 18)
		radio:SetPoint("LEFT", button, "LEFT", 0, 0)
		radio:EnableMouse(false)
		radio.padPass = true -- (the row is the controller's stop, as the mouse's)
		button.radio = radio
		button.text = Skin.CreateText(button, "GameFontHighlightSmall")
		button.text:SetPoint("LEFT", radio, "RIGHT", 4, 0)
		if previous then button:SetPoint("LEFT", previous, "RIGHT", 14, 0) else button:SetPoint("LEFT", bar, "LEFT", 0, 0) end
		button:SetScript("OnEnter", function(self) if self.radio.LockHighlight then self.radio:LockHighlight() end end)
		button:SetScript("OnLeave", function(self) if self.radio.UnlockHighlight then self.radio:UnlockHighlight() end end)
		button:SetScript("OnClick", ChoiceClick(bar, key, onPick))
		button.key = key
		bar.buttons[#bar.buttons + 1] = button
		previous = button
	end
	function bar:SetLabels(labels)
		local width = 0
		for index, button in ipairs(self.buttons) do
			button.text:SetText(labels[index] or "")
			local w = 22 + U.Measure(button.text, "GetStringWidth", 40)
			button:SetWidth(w)
			width = width + w + (index > 1 and 14 or 0)
		end
		self:SetWidth(math.max(1, width))
	end
	function bar:Select(key)
		self.chosen = key
		for _, button in ipairs(self.buttons) do button.radio:SetChecked(button.key == key) end
	end
	return ChoiceLabels(bar, list)
end

-- opts (optional): { tabs = true } for the game's tabs in the game look (a pair standing on a window's edge, as the
-- bags' arrangement), its round buttons otherwise.
function Skin.Choices(parent, list, onPick, height, opts)
	if not (opts and opts.tabs) and Skin.Game("UIRadialButtonTemplate") then
		local made = GameRadios(parent, list, onPick, height)
		if made then return made end
	end
	if Skin.Game("MinimalTabTemplate") then
		local bar = CreateFrame("Frame", nil, parent)
		bar:SetHeight(height or 32)
		bar.buttons = {}
		local previous
		for _, choice in ipairs(list) do
			local key = choice[1]
			local button = GameTab(bar)
			if not button then bar.buttons = nil break end
			button:SetPoint("BOTTOM", bar, "BOTTOM", 0, 0)
			if previous then button:SetPoint("LEFT", previous, "RIGHT", 4, 0) else button:SetPoint("LEFT", bar, "LEFT", 0, 0) end
			button:SetHeight(height or 32)
			button:SetScript("OnClick", ChoiceClick(bar, key, onPick))
			button.key = key
			bar.buttons[#bar.buttons + 1] = button
			previous = button
		end
		if bar.buttons then
			function bar:SetLabels(labels)
				local width = 0
				for index, button in ipairs(self.buttons) do
					button.text:SetText(labels[index] or "")
					local w = math.max(56, U.Measure(button.text, "GetStringWidth", 50) + 40)
					button:SetWidth(w)
					width = width + w + (index > 1 and 4 or 0)
				end
				self:SetWidth(math.max(1, width))
			end
			function bar:Select(key)
				self.chosen = key
				for _, button in ipairs(self.buttons) do button:Choose(button.key == key) end
			end
			return ChoiceLabels(bar, list)
		end
		bar:Hide()
	end
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(height or 32)
	bar.ground = bar:CreateTexture(nil, "BACKGROUND")
	bar.ground:SetAllPoints()
	bar.ground:SetColorTexture(1, 1, 1, 0.04)
	Skin.Edges(bar, 1, 1, 1, 0.08)
	bar.buttons = {}
	local previous
	for _, choice in ipairs(list) do
		local key = choice[1]
		local button = CreateFrame("Button", nil, bar)
		button:SetPoint("TOP", bar, "TOP", 0, -3)
		button:SetPoint("BOTTOM", bar, "BOTTOM", 0, 3)
		if previous then button:SetPoint("LEFT", previous, "RIGHT", 3, 0) else button:SetPoint("LEFT", bar, "LEFT", 3, 0) end
		button.ground = button:CreateTexture(nil, "BACKGROUND")
		button.ground:SetAllPoints()
		button.text = Skin.CreateText(button, "GameFontHighlightSmall")
		button.text:SetPoint("CENTER")
		button:SetScript("OnMouseDown", function(self) self.text:SetPoint("CENTER", 1, -1) end)
		button:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", 0, 0) end)
		button:SetScript("OnClick", ChoiceClick(bar, key, onPick))
		button.key = key
		bar.buttons[#bar.buttons + 1] = button
		previous = button
	end
	-- Each as wide as its words, the bar as wide as them all.
	function bar:SetLabels(labels)
		local width = 3
		for index, button in ipairs(self.buttons) do
			button.text:SetText(labels[index] or "")
			local w = math.max(56, U.Measure(button.text, "GetStringWidth", 50) + 24)
			button:SetWidth(w)
			width = width + w + 3
		end
		self:SetWidth(width)
	end
	function bar:Select(key)
		self.chosen = key
		for _, button in ipairs(self.buttons) do
			local on = button.key == key
			button.ground:SetColorTexture(on and 0.16 or 0, on and 0.14 or 0, on and 0.06 or 0, on and 1 or 0)
			button.text:SetTextColor(Skin.RGB(on and "gold" or "soft"))
		end
	end
	return ChoiceLabels(bar, list)
end

-- An item ---------------------------------------------------------------------------------------------------------

-- An item's square: its icon, an edge in its quality's color. square:Set(icon, quality).
function Skin.Icon(parent, size)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size, size)
	holder.ground = holder:CreateTexture(nil, "BACKGROUND")
	holder.ground:SetAllPoints()
	holder.ground:SetColorTexture(unpack(HOLDER_GROUND))
	holder.texture = holder:CreateTexture(nil, "ARTWORK")
	holder.texture:SetPoint("TOPLEFT", 1, -1)
	holder.texture:SetPoint("BOTTOMRIGHT", -1, 1)
	holder.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	if Skin.GameWindows() then
		-- The game's item square: the icon whole on a dark slot, the game's own frame around it in the quality's
		-- color (the bags' WhiteIconFrame, as SetItemButtonQuality draws it). edges.Color tints that frame.
		holder.ground:SetColorTexture(0, 0, 0, 0.6)
		holder.texture:SetAllPoints()
		local frame = holder:CreateTexture(nil, "OVERLAY")
		frame:SetAllPoints()
		frame:SetTexture("Interface\\Common\\WhiteIconFrame")
		holder.border = frame
		holder.edges = { Color = function(r, g, b, a)
			frame:SetVertexColor(r, g, b, a or 1)
			frame:SetShown((a or 1) > 0)
		end }
		holder.edges.Color(1, 1, 1, 0.2)
	else
		holder.edges = Skin.Edges(holder, 1, 1, 1, 0.2)
	end
	function holder:Set(icon, quality)
		self.texture:SetTexture(icon)
		if quality and self.border then
			-- (the game frames from the uncommon up; below, a faint plain frame)
			local r, g, b = U.QualityColor(quality)
			if quality >= 2 then self.edges.Color(r, g, b, 1) else self.edges.Color(1, 1, 1, 0.2) end
		elseif quality then
			local r, g, b = U.QualityColor(quality)
			self.edges.Color(r, g, b, 0.85)
		else
			self.edges.Color(1, 1, 1, 0.2)
		end
	end
	return holder
end

-- An amount of money: one box per coin, gold, silver, copper (digits only: no letters to type). Tab and Shift+Tab
-- go from one to the next, a box taken has its digits chosen, Enter keeps the amount, Escape gives back the one
-- before. onChange(copper, typed): every change (typed: by the player, not by Set). opts { width, height, big (the
-- large font), tip }. money:Set(copper), money:Get(), money:ShowCopper(false) hides the copper box;
-- money.input: HasFocus(), SetFocus(), ClearFocus() for the three boxes at once.
function Skin.Money(parent, onChange, opts)
	opts = opts or {}
	local box = CreateFrame("Frame", nil, parent)
	local height = opts.height or 28
	local width = opts.width or 190
	box:SetSize(width, height)
	local COIN, GAP = opts.big and 16 or 13, opts.big and 10 or 8
	-- (silver and copper always wide enough for "99", gold for several digits, in the font they use: the
	-- whole grows past the width asked rather than hiding a digit)
	local coins = 3 * (COIN + 3) + 2 * GAP
	local small = math.max(opts.big and 54 or 34, math.floor((width - coins) * 0.27))
	local wide = math.max(opts.big and 76 or 48, width - coins - 2 * small)
	box:SetWidth(coins + 2 * small + wide)
	local boxes, before, setting = {}, nil, false
	local function Taken()
		for _, input in ipairs(boxes) do if input:IsShown() and input:HasFocus() then return true end end
		return false
	end
	local function Box(boxWidth, icon, anchor, letters)
		local input = Skin.CreateInput(box, nil, letters)
		input:SetSize(boxWidth, height)
		input:SetNumeric(true)
		input:SetJustifyH("RIGHT")
		input:SetTextInsets(4, 8, 0, 0)
		if opts.big then input:SetFontObject(Skin.FONT.xl) end
		input.coin = box:CreateTexture(nil, "ARTWORK")
		input.coin:SetSize(COIN, COIN)
		input.coin:SetTexture(icon)
		input.coin:SetPoint("LEFT", input, "RIGHT", 3, 0)
		if anchor then input:SetPoint("LEFT", anchor, "RIGHT", GAP, 0) else input:SetPoint("LEFT") end
		input:SetScript("OnTextChanged", function(_, typed)
			if setting then return end
			if onChange then onChange(box:Get(), typed and true or false) end
		end)
		-- (added to the line's own: its frame lit while written in, Skin.CreateInput)
		input:HookScript("OnEditFocusGained", function(self)
			if not before then before = box:Get() end
			self:HighlightText()
		end)
		input:HookScript("OnEditFocusLost", function(self)
			self:HighlightText(0, 0)
			-- (an empty box reads as nothing of that coin)
			if (self:GetText() or "") == "" then
				setting = true
				self:SetText("0")
				setting = false
			end
			C_Timer.After(0, function() if not Taken() then before = nil end end)
		end)
		input:SetScript("OnEnterPressed", function() box.input:ClearFocus() end)
		input:SetScript("OnEscapePressed", function()
			local old = before
			box.input:ClearFocus()
			if old and old ~= box:Get() then
				box:Set(old)
				if onChange then onChange(old, true) end
			end
			before = nil
		end)
		input:SetScript("OnTabPressed", function(self)
			local shown = {}
			for _, other in ipairs(boxes) do if other:IsShown() then shown[#shown + 1] = other end end
			for index, other in ipairs(shown) do
				if other == self then
					local step = IsShiftKeyDown() and -1 or 1
					local nextOne = shown[(index - 1 + step) % #shown + 1]
					nextOne:SetFocus()
					return
				end
			end
		end)
		if opts.tip then Skin.Tooltip(input, opts.tip, "ANCHOR_TOP") end
		boxes[#boxes + 1] = input
		return input
	end
	box.gold = Box(wide, "Interface\\MoneyFrame\\UI-GoldIcon", nil, 7)
	box.silver = Box(small, "Interface\\MoneyFrame\\UI-SilverIcon", box.gold.coin, 2)
	box.copper = Box(small, "Interface\\MoneyFrame\\UI-CopperIcon", box.silver.coin, 2)
	box.input = {
		HasFocus = function() return Taken() end,
		SetFocus = function() box.gold:SetFocus() end,
		ClearFocus = function() for _, input in ipairs(boxes) do input:ClearFocus() end end,
	}
	function box:Set(copper)
		copper = math.max(0, math.floor(tonumber(copper) or 0))
		setting = true
		self.gold:SetText(tostring(math.floor(copper / 10000)))
		self.silver:SetText(tostring(math.floor(copper / 100) % 100))
		self.copper:SetText(tostring(copper % 100))
		setting = false
	end
	function box:Get()
		local copper = self.copper:IsShown() and (tonumber(self.copper:GetText()) or 0) or 0
		return (tonumber(self.gold:GetText()) or 0) * 10000 + (tonumber(self.silver:GetText()) or 0) * 100 + copper
	end
	function box:ShowCopper(shown)
		self.copper:SetShown(shown)
		self.copper.coin:SetShown(shown)
		if not shown and self.padCoin == "copper" then self.padCoin = "silver" end
	end
	-- With a controller nothing is typed: the amount is one stop of the cross (its boxes are not stops of their
	-- own), its left and right step one coin, faster the longer it is held, its button chooses which coin (a gold
	-- line under it). A window may give the amount steps of its own (box.padAdjust set after): no coin chosen then.
	local COIN_VALUE, COIN_ORDER = { gold = 10000, silver = 100, copper = 1 }, { "gold", "silver", "copper" }
	local COIN_WORDS = { gold = "MONEY_PAD_GOLD", silver = "MONEY_PAD_SILVER", copper = "MONEY_PAD_COPPER" }
	local MOST = 9999999 * 10000 + 9999
	box.padCoin, box.padTip = "gold", true
	box:EnableMouse(true)
	for _, input in ipairs(boxes) do
		input.padPass = true
		input.padLine = box:CreateTexture(nil, "OVERLAY")
		input.padLine:SetHeight(2)
		input.padLine:SetPoint("TOPLEFT", input, "BOTTOMLEFT", 2, -1)
		input.padLine:SetPoint("TOPRIGHT", input, "BOTTOMRIGHT", -2, -1)
		input.padLine:SetColorTexture(Skin.RGB("gold", 1))
		input.padLine:Hide()
	end
	local function Steps(self) return self.padAdjust == box.padStepCoin end
	local function Line()
		local chosen = U.UsingPad() and U.Hovered(box) and Steps(box)
		for _, coin in ipairs(COIN_ORDER) do box[coin].padLine:SetShown(chosen and box.padCoin == coin and box[coin]:IsShown() or false) end
	end
	function box:padStepCoin(delta, repeats)
		-- (held: ten at a time after a moment, a hundred after a longer one)
		repeats = repeats or 0
		local times = repeats >= 25 and 100 or repeats >= 10 and 10 or 1
		local copper = math.min(MOST, math.max(0, self:Get() + delta * COIN_VALUE[self.padCoin] * times))
		if copper == self:Get() then return end
		self:Set(copper)
		if onChange then onChange(copper, true) end
	end
	box.padAdjust = box.padStepCoin
	function box:padClick()
		if not Steps(self) then return false end
		local shown = {}
		for _, coin in ipairs(COIN_ORDER) do if self[coin]:IsShown() then shown[#shown + 1] = coin end end
		for index, coin in ipairs(shown) do
			if coin == self.padCoin then
				self.padCoin = shown[index % #shown + 1]
				break
			end
		end
		Skin.Play("click")
		Line()
		Skin.ShowTip(self, self.padWords, "ANCHOR_TOP")
		return true
	end
	function box:padWords()
		if not (U.UsingPad() and Steps(self)) then return nil end
		return { ns.L.MONEY_PAD_TITLE, ns.L[COIN_WORDS[self.padCoin]], ns.L.MONEY_PAD_COIN }
	end
	Skin.Tooltip(box, box.padWords, "ANCHOR_TOP")
	box:HookScript("OnEnter", Line)
	-- (left: once the controller's choice has moved on)
	box:HookScript("OnLeave", function() C_Timer.After(0, Line) end)
	box:Set(0)
	return box
end

-- A line of a summary: its words on the left, its value on the right (line.label, line.value).
function Skin.SummaryLine(parent, anchor, label, big)
	local line = CreateFrame("Frame", nil, parent)
	line:SetHeight(big and 22 or 16)
	if anchor then line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6) else line:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, -12) end
	line:SetPoint("RIGHT", parent, "RIGHT", -14, 0)
	-- (the game look: the character sheet's lines, the name in gold, the value in white)
	local game = Skin.GameWindows()
	line.label = Skin.Text(line, big and "GameTooltipText" or "GameTooltipTextSmall", game and "label" or (big and "soft" or "muted"))
	line.label:SetPoint("LEFT")
	line.label:SetText(label)
	line.value = Skin.Text(line, big and "GameTooltipHeaderText" or "GameTooltipTextSmall", big and "good" or (game and "text" or "soft"))
	line.value:SetPoint("RIGHT")
	return line
end

-- A window ------------------------------------------------------------------------------------------------------

-- A window's heading: the small kicker ("WANDERER"), its title under it in gold. Returns them and the
-- window's margin (the skin's, plus extra). extra: a number (that margin), or { margin, settings }: settings,
-- a page of Wanderer's settings ("tooltips", "module:training") or a function, puts a cog left of the window's
-- cross, opening that page (the window stays open; window.settingsCog). "module:maps#MAPS_HEARTH": at that setting. A list,
-- { "module:maps", "MAPS_HEARTH", "MAPS_CAREFUL" }: the cog opens a small menu, those switches ticked right there (what this
-- window shows), then all the settings.
function Skin.Header(window, kickerText, titleText, extra, titleTemplate)
	local options = type(extra) == "table" and extra or {}
	if type(extra) == "table" then extra = extra.margin end
	if options.settings then
		local settings = options.settings
		local cog = Skin.GlyphButton(window, "cog", 14, ns.L.SETTINGS_COG, function()
			if type(settings) == "function" then settings()
			elseif type(settings) == "table" then ns.QuickSettings(window.settingsCog, settings, titleText)
			elseif ns.OpenOptions then ns.OpenOptions(settings) end
		end)
		cog:SetPoint("TOPRIGHT", window, "TOPRIGHT", -30, -6)
		cog:SetFrameLevel(window:GetFrameLevel() + 5)
		window.settingsCog, window.cog = cog, cog
		cog.padHeading = true -- (in the heading: never where the controller starts, Pad.lua)
	end
	local margin = Skin.Margin() + (extra or 8)
	local kicker = Skin.CreateKicker(window, kickerText or "Wanderer")
	kicker:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -margin)
	local title = Skin.CreateText(window, titleTemplate or "GameTooltipHeaderText", Skin.RGB("gold"))
	window.wandererHeading = title -- (its words are the help card's title, Skin.Help)
	title:SetPoint("TOPLEFT", kicker, "BOTTOMLEFT", 0, -3)
	if Skin.GameLook() and (window.gameArt or Skin.HasTemplate("DefaultPanelTemplate")) then
		-- In the game's own frame: the title in its title bar, as the game's windows say theirs. The kicker and the
		-- title stay where they were, unseen and drawn up into the bar: what stands under them keeps its place.
		kicker:SetAlpha(0)
		title:SetAlpha(0)
		kicker:SetPoint("TOPLEFT", window, "TOPLEFT", margin, 8)
		local setText = title.SetText
		function title:SetText(text)
			setText(self, text)
			window.wandererTitle = text
			if window.gameArt and window.gameArt.SetTitle then window.gameArt:SetTitle(text or "") end
		end
		-- (the cross in the game's title bar: the cog in the window's own top corner)
		if options.settings and window.cog then
			window.cog:ClearAllPoints()
			window.cog:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -4)
			-- (over the game frame's edges, drawn at level 500)
			window.cog:SetFrameLevel(math.max(515, window:GetFrameLevel() + 5))
		end
	end
	if titleText then title:SetText(titleText) end
	return kicker, title, margin
end

-- The cross in a window's corner.
function Skin.CloseButton(window, onClose)
	local function Close()
		if not window.wandererSounds then Skin.Play("close") end
		if onClose then onClose() else window:Hide() end
	end
	if Skin.Game("UIPanelCloseButtonNoScripts") then
		-- (the game's red cross, where Forever puts it on its own windows: 28 by 28 at its top right)
		-- (a window of its own not dressed as one, a card beside another: the game's dialog frame, as its questions)
		if not window.gameArt and not window.hudPiece then Skin.GameFrame(window, "DialogBorderTemplate") end
		-- (on the game's frame: in its title bar over the window's top edge, or in a dialog frame's corner)
		local inBar = window.gameBar ~= nil
		local close = CreateFrame("Button", nil, window, "UIPanelCloseButtonNoScripts")
		close:SetSize(28, 28)
		close:SetPoint("TOPRIGHT", window.gameArt or window, "TOPRIGHT", inBar and 0 or -4, inBar and 3 or -4)
		-- (the game draws its frame's edges at level 500 and its title bar at 510: the cross over both)
		close:SetFrameLevel(math.max(515, (window:GetFrameLevel() or 1) + 10))
		close.gameCross = true
		close.wandererClose = true
		window.closeButton = close
		function close:SetPaper() end
		close:SetScript("OnClick", Close)
		return close
	end
	local close = CreateFrame("Button", nil, window)
	close:SetSize(24, 24)
	close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -4, -4)
	close.wandererClose = true -- (the cross of a Wanderer window, for those who look for it)
	window.closeButton = close
	close.glyph = Skin.Glyph(close, "close", 11)
	close.glyph:SetPoint("CENTER")
	close:SetScript("OnEnter", function(self) self.glyph:SetVertexColor(Skin.InkColor("gold", self.paper)) end)
	close:SetScript("OnLeave", function(self) self.glyph:SetVertexColor(Skin.InkColor("label", self.paper)) end)
	-- (on a parchment window: in ink)
	function close:SetPaper(on)
		self.paper = on and true or nil
		self.glyph:SetVertexColor(Skin.InkColor(self:IsMouseOver() and "gold" or "label", self.paper))
	end
	close:SetScript("OnMouseDown", function(self) self.glyph:SetPoint("CENTER", 1, -1) end)
	close:SetScript("OnMouseUp", function(self) self.glyph:SetPoint("CENTER", 0, 0) end)
	close:SetScript("OnClick", Close)
	return close
end

-- A window resized by its corner, within bounds: opts { minWidth, minHeight, maxWidth, maxHeight,
-- onStart(), onResized(width, height) (its size, to keep), onSizing() (while dragged) }. Its place is
-- kept as when it is moved (and it holds to its neighbors).
function Skin.Resizable(window, opts)
	window:SetResizable(true)
	if window.SetResizeBounds then
		window:SetResizeBounds(opts.minWidth, opts.minHeight, opts.maxWidth, opts.maxHeight)
	elseif window.SetMinResize then
		window:SetMinResize(opts.minWidth, opts.minHeight)
		if window.SetMaxResize then window:SetMaxResize(opts.maxWidth, opts.maxHeight) end
	end
	local grip = CreateFrame("Button", nil, window)
	grip:SetSize(16, 16)
	-- (opts.corner(): the corner dragged, bottom right unless said: a sheet on its window's left grows leftwards)
	function grip:Corner(corner)
		self.corner = corner
		self:ClearAllPoints()
		self:SetPoint(corner, window, corner, corner == "BOTTOMLEFT" and 3 or -3, 3)
		for _, get in ipairs({ "GetNormalTexture", "GetHighlightTexture", "GetPushedTexture" }) do
			local texture = self[get] and self[get](self)
			if texture and texture.SetTexCoord then
				if corner == "BOTTOMLEFT" then texture:SetTexCoord(1, 0, 0, 1) else texture:SetTexCoord(0, 1, 0, 1) end
			end
		end
	end
	grip:Corner(opts.corner and opts.corner() or "BOTTOMRIGHT")
	-- (the game look: over the game's frame edges, drawn at level 500, as the cross)
	grip:SetFrameLevel(math.max(window:GetFrameLevel() + 20, window.gameArt and 515 or 0))
	if ns.Pad then ns.Pad.Ignore(grip) end
	Skin.Tooltip(grip, function() return opts.home and ns.L.RESIZE_TIP_HOME or ns.L.RESIZE_TIP end, "ANCHOR_LEFT")
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	local sizing = false
	-- (two clicks on the grip: the size it had at first, opts.home { width, height })
	local function Home()
		if not opts.home then return end
		window:SetSize(Skin.Within(opts.home[1], opts.minWidth, opts.maxWidth), Skin.Within(opts.home[2], opts.minHeight, opts.maxHeight))
		sizing = true
		grip:GetScript("OnMouseUp")(grip)
	end
	local pressed = -math.huge
	grip:SetScript("OnMouseDown", function(_, button)
		if button ~= "LeftButton" then return end
		local now = GetTime()
		if opts.home and now - pressed < 0.35 then
			pressed = -math.huge
			return Home()
		end
		pressed = now
		sizing, grip.sizing = true, true
		if opts.onStart then opts.onStart() end
		window:StartSizing(grip.corner)
	end)
	grip:SetScript("OnMouseUp", function()
		if not sizing then return end
		sizing, grip.sizing = false, false
		window:StopMovingOrSizing()
		if opts.onResized then opts.onResized(math.floor(window:GetWidth() + 0.5), math.floor(window:GetHeight() + 0.5)) end
		-- Its place kept as when moved (sizing may anchor it again).
		local keep = window:GetScript("OnDragStop")
		if keep then keep(window) end
	end)
	if opts.onSizing then window:HookScript("OnSizeChanged", function() if sizing then opts.onSizing() end end) end
	-- A controller makes it larger or smaller the same way (PadHands.lua): begin(), size(width, height), finish().
	window.padResize = {
		begin = function()
			sizing = true
			if opts.onStart then opts.onStart() end
		end,
		size = function(width, height)
			window:SetSize(Skin.Within(width, opts.minWidth, opts.maxWidth or width), Skin.Within(height, opts.minHeight, opts.maxHeight or height))
		end,
		finish = function()
			local release = grip:GetScript("OnMouseUp")
			if release then release(grip) end
		end,
		home = opts.home and Home or nil,
		-- (least width and height, greatest, first: the layout checks, layout/run.lua)
		bounds = function()
			local first = opts.home or { window:GetWidth(), window:GetHeight() }
			return { opts.minWidth, opts.minHeight, opts.maxWidth, opts.maxHeight, first[1], first[2] }
		end,
	}
	window.grip = grip
	return grip
end

-- A window whose size is yours, its content following: Skin.Flexible(window, spec), called once its pieces are made.
-- spec: { key (its size kept for this character under this name), width, height (its size at first), minWidth, minHeight,
-- maxWidth, maxHeight (twice the first size unless said), layout(window, width, height) (puts every piece where it goes
-- for that size: called at once, at each change and as the window is shown), still ("height": its content decides the
-- height, only the width is dragged; "width" likewise), size { get(), set(width, height) } (a size kept elsewhere),
-- resized(window) (its grip let go) }. Skin.Window (Window.lua) calls it for every window. Returns window.Adapt, which lays it out again (its content
-- changed, a tab chosen).
function Skin.Flexible(window, spec)
	-- (larger words chosen: a larger window to hold them, at its first size and at its least)
	local room = 1 + math.max(0, Skin.TextScale() - 1) / 2
	local function Roomy(size) return size and math.floor(size * room + 0.5) end
	local home = { Roomy(spec.width), Roomy(spec.height) }
	local least = { Roomy(spec.minWidth) or home[1], Roomy(spec.minHeight) or home[2] }
	local most = { math.max(home[1], spec.maxWidth or home[1] * 2), math.max(home[2], spec.maxHeight or home[2] * 2) }
	if spec.still == "width" then least[1], most[1] = home[1], home[1] end
	-- (kept by this character; or where the window already kept it: spec.size { get(), set(width, height) })
	local function Sizes()
		if not ns.root then return nil end
		local mine = ns.Mine()
		mine.sizes = type(mine.sizes) == "table" and mine.sizes or {}
		return mine.sizes
	end
	local kept = Sizes()
	if spec.size then kept = spec.size.get() else kept = kept and kept[spec.key] end
	kept = type(kept) == "table" and kept or {}
	window:SetSize(Skin.Within(tonumber(kept[1]) or home[1], least[1], most[1]),
		Skin.Within(tonumber(kept[2]) or home[2], least[2], most[2]))
	local laying = false
	function window.Adapt()
		-- (a layout that sets the window's height itself comes back here: once is enough)
		if laying then return end
		laying = true
		local ok, problem = pcall(spec.layout, window, window:GetWidth(), window:GetHeight())
		laying = false
		local skin = Skin.Get(window)
		if skin then skin:Layout() end
		if not ok then error(problem, 0) end
	end
	-- (a window held by another one, a sheet, has that one's scale already: never twice)
	local function Scale()
		local parent = window:GetParent()
		window:SetScale((parent == nil or parent == UIParent) and Skin.FitScale(window) or 1)
	end
	Skin.Resizable(window, { minWidth = least[1], minHeight = spec.still == "height" and 1 or least[2],
		maxWidth = most[1], maxHeight = spec.still == "height" and 4000 or most[2],
		home = home, corner = spec.corner,
		onResized = function(width, height)
			local sizes = Sizes()
			if spec.size then
				spec.size.set(width, height)
			elseif sizes then
				-- (its first size again: nothing kept, it follows a later version's)
				local first = width == home[1] and (spec.still == "height" or height == home[2])
				sizes[spec.key] = not first and { width, height } or nil
			end
			Scale()
			if spec.resized then spec.resized(window) end
			window.Adapt()
		end })
	-- (while the corner is dragged: a few times a second, then once let go)
	local laid = -math.huge
	window:HookScript("OnSizeChanged", function()
		if window.grip and window.grip.sizing then
			if GetTime() - laid < 0.05 then return end
			laid = GetTime()
		end
		window.Adapt()
	end)
	window:HookScript("OnShow", function(self)
		Scale()
		self.Adapt()
	end)
	window.Adapt()
	return window.Adapt
end

-- Pieces side by side from the left, going to a new line when the width is full: Skin.Flow(parent, pieces, left, top,
-- width, gap, lineGap). Hidden ones are passed over. Returns the height taken.
function Skin.Flow(parent, pieces, left, top, width, gap, lineGap)
	gap, lineGap = gap or 8, lineGap or 6
	local x, y, line, row = 0, 0, 0, {}
	-- (a line full: its pieces placed, the lower ones in the middle of its height)
	local function Close()
		for _, one in ipairs(row) do
			one.piece:ClearAllPoints()
			one.piece:SetPoint("TOPLEFT", parent, "TOPLEFT", left + one.x, -(top + y + math.floor((line - one.tall) / 2)))
		end
		row = {}
	end
	for _, piece in ipairs(pieces) do
		if piece:IsShown() then
			local wide, tall = piece:GetWidth() or 0, piece:GetHeight() or 0
			if x > 0 and x + wide > width then
				Close()
				x, y, line = 0, y + line + lineGap, 0
			end
			row[#row + 1] = { piece = piece, x = x, tall = tall }
			x, line = x + wide + gap, math.max(line, tall)
		end
	end
	Close()
	return y + line
end

-- A size kept, within bounds (a saved one may be from other bounds).
function Skin.Within(value, low, high) return math.max(low, math.min(high, value)) end

-- The scale a window is shown at: Wanderer's (Skin.Scale), made smaller when the window would not fit the
-- screen (a tall window on a laptop, a large scale chosen). window:SetScale(Skin.FitScale(window)) in its OnShow.
local SCREEN_ROOM = 48
function Skin.FitScale(window)
	local scale = Skin.WindowScale()
	local width, height = window:GetWidth(), window:GetHeight()
	local screenWidth, screenHeight = UIParent:GetWidth(), UIParent:GetHeight()
	if type(height) == "number" and height > 0 and type(screenHeight) == "number" and screenHeight > SCREEN_ROOM then
		scale = math.min(scale, (screenHeight - SCREEN_ROOM) / height)
	end
	if type(width) == "number" and width > 0 and type(screenWidth) == "number" and screenWidth > SCREEN_ROOM then
		scale = math.min(scale, (screenWidth - SCREEN_ROOM) / width)
	end
	return math.max(0.5, scale)
end

local ask -- the one window of questions
local question -- the one open: { accept, refuse, text }
local function AskWindow()
	if ask then return ask end
	ask = Skin.CreateWindow("WandererAsk", "DIALOG")
	-- (a controller moves in it too: Pad.lua)
	Skin.PadWindow(ask, { close = function() if ask.no and ask.no:IsShown() then ask.no:Click() else ask:Hide() end end })
	ask:SetSize(380, 120)
	ask:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	-- (the game look: the game's own dialog frame, the one of its questions)
	Skin.GameFrame(ask, "DialogBorderTemplate")
	ask:EnableMouse(true)
	ask.words = Skin.Text(ask, "GameTooltipText", "text")
	ask.words:SetJustifyH("CENTER")
	ask.words:SetSpacing(2)
	ask.yes = Skin.Button(ask, YES or "Yes", function()
		local open = question
		if open and open.input then
			open.value = strtrim(ask.input:GetText() or "")
			if open.value == "" and not open.allowEmpty then return end
		end
		question = nil
		-- (inClick: the action runs first, the question still shown, as the game runs its own: some calls are only taken
		-- while the click that answers is on its stack. Then the window closes, unless that action asked again.)
		if open and open.inClick and open.accept then
			local ran, err = pcall(U.Try, open.accept, open.value)
			if question == nil then ask:Hide() end
			if not ran then U.Report(err) end
			return
		end
		ask:Hide()
		if open and open.accept then open.accept(open.value) end
	end, "main", 110)
	ask.no = Skin.Button(ask, NO or "No", function()
		local open = question
		question = nil
		ask:Hide()
		if open and open.refuse then open.refuse() end
	end, nil, 110)
	if not ask.gameArt then ask.no:SetHeight(36) end
	-- A line to write in, for the questions that ask for words.
	ask.input = Skin.CreateInput(ask, nil, 255, {
		onEnter = function() if ask.yes:IsEnabled() then ask.yes:Click() end end,
		onEscape = function() ask.no:Click() end,
	})
	ask.input:Hide()
	-- (with a controller: words are written with a keyboard)
	ask.padNote = Skin.Text(ask, "GameTooltipTextSmall", "muted")
	ask.padNote:SetJustifyH("CENTER")
	ask.padNote:Hide()
	-- A choice under the question (opts.check), read and written by the one asking.
	ask.check = Skin.Check(ask, "", function()
		local check = question and question.check
		return check and check.get and check.get() or false
	end, function(on)
		local check = question and question.check
		if check and check.set then check.set(on) end
	end)
	ask.check:Hide()
	-- Closed otherwise (Escape, the cross): as if refused, once. One asked in its place keeps the window
	-- shown, so the first is let go unanswered.
	if UISpecialFrames then table.insert(UISpecialFrames, "WandererAsk") end
	Skin.CloseButton(ask, function() ask.no:Click() end)
	ask:HookScript("OnHide", function(self)
		-- (hidden with the whole interface: still asked, shown again with it)
		if self:IsShown() then return end
		local open = question
		question = nil
		if open and open.refuse then open.refuse() end
	end)
	ask:HookScript("OnShow", function(self) self:SetScale(Skin.FitScale(self)) end)
	return ask
end

local function Layout(window)
	local margin = Skin.Margin() + 10
	local input = window.input:IsShown() and 34 or 0
	local note = window.padNote:IsShown() and 20 or 0
	local check = window.check:IsShown() and 28 or 0
	-- (as wide as the words' size asks; the words a little less than the line to write in: a wide one never runs under
	-- the cross)
	local wide = math.floor(340 * math.max(1, Skin.TextScale()) + 0.5)
	window.words:SetWidth(wide - 24)
	window.input:SetWidth(wide)
	window.padNote:SetWidth(wide)
	local height = U.Measure(window.words, "GetStringHeight", 14)
	-- (the buttons as tall as they are: the game's are lower than Wanderer's)
	local buttons = math.max(window.yes:GetHeight(), window.no:IsShown() and window.no:GetHeight() or 0)
	window:SetSize(wide + margin * 2, margin + height + 14 + input + note + check + buttons + margin)
	window.words:ClearAllPoints()
	window.words:SetPoint("TOP", window, "TOP", 0, -margin)
	window.input:ClearAllPoints()
	window.input:SetPoint("TOP", window.words, "BOTTOM", 0, -10)
	local anchor = window.input:IsShown() and window.input or window.words
	window.padNote:ClearAllPoints()
	if note > 0 then
		window.padNote:SetPoint("TOP", anchor, "BOTTOM", 0, -6)
		anchor = window.padNote
	end
	window.check:ClearAllPoints()
	if check > 0 then
		window.check:SetPoint("TOP", anchor, "BOTTOM", 0, -10)
		anchor = window.check
	end
	window.yes:ClearAllPoints()
	window.no:ClearAllPoints()
	if window.no:IsShown() then
		window.yes:SetPoint("TOPRIGHT", anchor, "BOTTOM", -6, -14)
		window.no:SetPoint("TOPLEFT", anchor, "BOTTOM", 6, -14)
	else
		window.yes:SetPoint("TOP", anchor, "BOTTOM", 0, -14)
	end
	Skin.Get(window):Layout()
end

local function Open(open)
	local window = AskWindow()
	question = open
	window.words:SetText(open.text or "")
	window.input:SetShown(open.input ~= nil)
	local note = open.input ~= nil and not open.copy and U.UsingPad() and InCombatLockdown() and ns.L.ASK_TYPE_PAD
	window.padNote:SetText(note or "")
	window.padNote:SetShown(note and true or false)
	local check = type(open.check) == "table" and open.check or nil
	window.check:SetShown(check ~= nil)
	if check then
		window.check:SetLabel(check.label or "")
		window.check:Refresh()
	end
	window.no:SetShown(not open.copy)
	window.yes:SetText(open.yesText or YES or "Yes")
	window.no:SetText(open.noText or NO or "No")
	window.yes:Fit()
	window.no:Fit()

	if open.input then
		window.input:SetMaxLetters(open.input.maxLetters or 0)
		window.input:SetText(open.input.default or "")
	end
	-- (over a window of a higher layer when asked: the placing mode's, for one; the dialogs' layer otherwise)
	window:SetFrameStrata(open.strata or "DIALOG")
	Layout(window)
	if window:IsShown() then if window.Raise then window:Raise() end else window:Show() end
	-- (with a controller: its keyboard under the question, words to write; the box itself never takes the keys, it
	-- would keep the game's. In a fight, when the keyboard cannot be, the note says to use a real one.)
	if open.input and not U.UsingPad() then
		window.input:SetFocus()
		window.input:HighlightText()
	elseif open.input and not open.copy and Skin.PadKeyboard and Skin.PadKeyboard(window.input) then
		window.padNote:SetShown(false)
		Layout(window)
	end
end

-- A question before acting: yes does it, no lets it go. Another one asked in its place does not answer
-- the first. Returns the question (to put away later: Skin.CancelAsk). opts: { strata (a layer over the
-- dialogs' one, for that question only), check = { label, get(), set(on) } (a box under the question),
-- inClick (yes runs the action first, the question still shown, then closes it: for a call the game takes only
-- inside the click that answers), yesText, noText (the buttons' words, Yes and No otherwise) };
-- given in refuse's place (Skin.Ask(text, yes, opts)) it is read as opts.
function Skin.Ask(text, accept, refuse, opts)
	if type(refuse) == "table" and opts == nil then refuse, opts = nil, refuse end
	opts = type(opts) == "table" and opts or {}
	local open = { text = text, accept = accept, refuse = refuse, strata = opts.strata,
		inClick = opts.inClick == true, yesText = opts.yesText, noText = opts.noText,
		check = type(opts.check) == "table" and opts.check or nil }
	Open(open)
	return open
end

-- A quest of your log abandoned, after the question (the items that go with it named, as the game's own question does);
-- done() once it is; the game refusing is said.
function Skin.AskAbandon(id, title, done)
	local L = ns.L
	local items = U.AbandonItems(id)
	Skin.Ask(L.ABANDON_ASK:format(title) .. (items and "\n" .. L.ABANDON_ITEMS:format(items) or ""), function()
		if not U.AbandonQuest(id) then return ns.Print(L.QUEST_REFUSED) end
		if done then done() end
	end)
end

-- The question open answered (tests).
function Skin.AnswerAsk(yes)
	if not (ask and ask:IsShown()) then return false end
	local button = yes and ask.yes or ask.no
	local run = button:GetScript("OnClick")
	if run then run(button) end
	return true
end

-- A name to give, or a text to paste: onAccept(text) with the words written (trimmed; nothing when empty).
-- default: the words it opens with; maxLetters: how many (0 or nil: no limit).
function Skin.AskText(prompt, default, onAccept, maxLetters, allowEmpty)
	local open = {
		text = prompt or "", input = { default = default, maxLetters = (maxLetters or 0) > 0 and maxLetters or 0 },
		accept = onAccept, yesText = OKAY or "OK", noText = CANCEL or "Cancel", allowEmpty = allowEmpty,
	}
	Open(open)
	return open
end

-- The game lets no addon send a message now (a boss fight, a match): true, and said.
function Skin.ChatLocked()
	local locked = C_ChatInfo and U.Clean(U.Safe(C_ChatInfo.InChatMessagingLockdown)) == true
	if locked then ns.Print(ns.L.CHAT_LOCKED) end
	return locked and true or false
end

-- A message written with a controller, which has no keyboard for the chat's line: its words asked for, then sent.
-- Refused by the game: asked again, the words kept. link: sent after the words, which may then be empty.
function Skin.AskMessage(prompt, words, kind, who, maxLetters, link)
	Skin.AskText(prompt, words or "", function(text)
		text = strtrim(text or "")
		if text == "" and not link then return end
		if Skin.ChatLocked() then
			return C_Timer.After(0, function()
				if not Skin.Asking() then Skin.AskMessage(prompt, text, kind, who, maxLetters, link) end
			end)
		end
		if link then text = text ~= "" and (text .. " " .. link) or link end
		local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
		if send then U.Safe(send, text, kind, nil, who) end
	end, maxLetters, link ~= nil)
end

-- The yes of the question open (a secure button laid over it: the reload's).
function Skin.AskYes() return ask and ask:IsShown() and ask.yes or nil end

-- A question open (a window waits before acting on its own).
function Skin.Asking() return ask ~= nil and ask:IsShown() end

-- This question (Skin.Ask's) still the one open: not answered, closed, nor replaced by another.
function Skin.IsAsking(handle) return handle ~= nil and question == handle and Skin.Asking() end

-- A question still open put away (its window closing): as if refused. Given one (Skin.Ask's), only that one,
-- if it is still the one open.
function Skin.CancelAsk(only)
	if ask and ask:IsShown() and (not only or question == only) then ask.no:Click() end
end

-- A text to copy (an address, a scale, a profile): shown selected under a few words, for Ctrl+C.
function Skin.ShowCopy(prompt, text)
	Open({ text = prompt or "", input = { default = text or "", maxLetters = 0 }, copy = true, allowEmpty = true, yesText = CLOSE or OKAY or "Close" })
end

-- A table ---------------------------------------------------------------------------------------------------------
-- Column titles (optional), then rows: an item's square (optional), a name (in its quality's color, or
-- entry.color), stepped right by entry.indent, a chip under it, values in columns, a button at the end;
-- or a section's title (entry.header). The wheel scrolls it, a thin bar beside shows where you are.
-- spec: { width, rows (the most shown), rowHeight, columns = { { key, title, width, justify, sort } },
--   titles (false: none), icon (false: none), nameTitle, nameSort, action (a button's width),
--   onClick(entry, mouse), onDraw(), onSort(sort), padRight (its right click is its own: the pad's top button),
--   padRightWord }.
-- table.offset, table.rows (those shown: table.count), table:Clamp(total), table:Fit(height),
-- table:SetSort(sort), table.empty (a text for an empty table);
-- row:Fill(entry, chosen, values, chip, tone, actionText, actionFn).
-- A window that changes size: table:Resize(width, height) (either nil: as it is) stretches the rows, shows as many
-- as fit, up to spec.most (made as they are needed; spec.rows alone when not said), and gives each column its room: a
-- column with drop = n leaves when the name would have less than spec.nameLeast (140), the greatest n first; one with
-- grow = n takes that share of what is left once the name has spec.nameMost (320). table:EachRow(fn): fn(row, index) on
-- every row, those made later too.
local BAR = 10
local THUMB_MIN = 18

function Skin.Table(parent, spec)
	local list = CreateFrame("Frame", nil, parent)
	local rowHeight = spec.rowHeight or Skin.ROW.normal
	local top = spec.titles == false and 0 or 18
	local iconSize = spec.icon ~= false and rowHeight - 8 or 0
	list:SetSize(spec.width, top + spec.rows * rowHeight)
	list.offset, list.rows, list.count, list.total = 0, {}, spec.rows, 0
	local bar = Skin.RowScroller(list, function(offset)
		list.offset = offset
		spec.onDraw()
	end, { from = function() return list.offset end })
	bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -top)
	bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)
	local function DrawBar() bar:Set(list.total, list.count, list.offset) end
	-- (larger words: larger columns)
	local more = RowGrowth()
	for _, column in ipairs(spec.columns) do
		column.base = column.base or column.width
		column.width = math.floor(column.base * more + 0.5)
	end
	-- (a title longer than its figures: it may go over the room before its column)
	local function TitleMore(column) return (column.justify or "RIGHT") == "RIGHT" and 12 or 0 end
	-- The column titles (left of the rows' buttons and the bar).
	-- (a little air between the last figures and the rows' edge, or their button)
	local edge = BAR + (spec.columns[1] and 6 or 0) + (spec.action and spec.action + 10 or 0)
	local right = -edge
	local titles, sortButtons = {}, {}
	for index = #spec.columns, 1, -1 do
		local column = spec.columns[index]
		if top > 0 then
			local title = Skin.Caps(list, column.title)
			title:SetWidth(column.width + TitleMore(column))
			title:SetJustifyH(column.justify or "RIGHT")
			if title.SetWordWrap then title:SetWordWrap(false) end -- (one line: the rows are just under it)
			title:SetPoint("TOPRIGHT", list, "TOPRIGHT", right, 0)
			titles[index] = title
		end
		column.right = right
		right = right - column.width - 10
	end
	local sorters = {}
	if top > 0 then
		local nameTitle = Skin.Caps(list, spec.nameTitle or "")
		nameTitle:SetPoint("TOPLEFT", list, "TOPLEFT", iconSize > 0 and iconSize + 14 or 6, 0)
		-- The titles that sort: a click on them.
		local function Sorter(title, sort)
			if not (sort and spec.onSort) then return end
			local button = CreateFrame("Button", nil, list)
			button:SetHitRectInsets(0, 0, -4, -4) -- (small words, easier to press)
			button:SetAllPoints(title)
			button:SetScript("OnClick", function()
				Skin.Play("click")
				spec.onSort(sort)
			end)
			sorters[sort] = title
			sortButtons[title] = button
		end
		list.nameTitle = nameTitle
		Sorter(nameTitle, spec.nameSort)
		for index, column in ipairs(spec.columns) do Sorter(titles[index], column.sort) end
	end
	list.titles = titles
	-- (nothing under them: the titles go, only the words of the empty list stay)
	local bare = false
	local function Heads()
		for index, title in pairs(titles) do
			local on = not (bare or spec.columns[index].gone)
			title:SetShown(on)
			if sortButtons[title] then sortButtons[title]:SetShown(on) end
		end
		if list.nameTitle then
			list.nameTitle:SetShown(not bare)
			if sortButtons[list.nameTitle] then sortButtons[list.nameTitle]:SetShown(not bare) end
		end
		list.sortArrow:SetShown(list.sortTitle ~= nil and list.sortTitle:IsShown())
	end
	-- The column sorted by, in gold with an arrow (down unless descending is false: up).
	list.sortArrow = Skin.Glyph(list, "down", 9, "OVERLAY")
	list.sortArrow:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
	list.sortArrow:Hide()
	function list:SetSort(sort, descending)
		self.sortArrow:Hide()
		self.sortTitle = sorters[sort]
		for key, title in pairs(sorters) do
			local on = key == sort
			local c = on and COLORS.gold or COLORS.muted
			title:SetTextColor(c[1], c[2], c[3])
			if on then
				self.sortArrow:ClearAllPoints()
				if title:GetJustifyH() == "LEFT" then
					self.sortArrow:SetPoint("LEFT", title, "LEFT", U.Measure(title, "GetStringWidth", 30) + 4, 0)
				else
					self.sortArrow:SetPoint("RIGHT", title, "RIGHT", -U.Measure(title, "GetStringWidth", 30) - 4, 0)
				end
				Skin.SetGlyph(self.sortArrow, descending == false and "up" or "down")
				-- (its column gone for want of room: its arrow too, back with it)
				self.sortArrow:SetShown(title:IsShown())
			end
		end
	end
	local leftmost = right + 10
	local lead = iconSize > 0 and iconSize + 14 or 6 -- what stands left of the name
	-- Each column's room for this width, then its title and its cells there.
	local function PlaceCell(cell, column)
		cell:ClearAllPoints()
		cell:SetWidth(column.wide or column.width)
		cell:SetPoint("RIGHT", cell:GetParent(), "RIGHT", column.right + BAR, 0)
	end
	local function Columns(width)
		local function NameRoom()
			local room = width - edge - lead
			for _, column in ipairs(spec.columns) do if not column.gone then room = room - column.width - 10 end end
			return room
		end
		-- (larger words: a longer name before a column leaves or grows)
		local words = math.max(1, Skin.TextScale())
		for _, column in ipairs(spec.columns) do column.gone, column.wide = nil, nil end
		while NameRoom() < (spec.nameLeast or 140) * words do
			local last
			for _, column in ipairs(spec.columns) do
				if column.drop and not column.gone and (not last or column.drop > last.drop) then last = column end
			end
			if not last then break end
			last.gone = true
		end
		local spare, shares = NameRoom() - (spec.nameMost or 320) * words, 0
		for _, column in ipairs(spec.columns) do if column.grow and not column.gone then shares = shares + column.grow end end
		if spare > 0 and shares > 0 then
			for _, column in ipairs(spec.columns) do
				-- (never more than as much again: a figure far from its title is hard to follow)
				if column.grow and not column.gone then
					column.wide = column.width + math.floor(math.min(column.width, spare * column.grow / shares))
				end
			end
		end
		local at = -edge
		for index = #spec.columns, 1, -1 do
			local column = spec.columns[index]
			column.right = at
			local title = titles[index]
			if title then
				title:ClearAllPoints()
				title:SetWidth((column.wide or column.width) + TitleMore(column))
				title:SetPoint("TOPRIGHT", list, "TOPRIGHT", at, 0)
			end
			if not column.gone then at = at - (column.wide or column.width) - 10 end
		end
		Heads()
		leftmost = at + 10
		for _, row in ipairs(list.rows) do
			for _, column in ipairs(spec.columns) do
				PlaceCell(row.cells[column.key], column)
				if column.gone then row.cells[column.key]:Hide() end
			end
		end
	end
	local decorators = {}
	local function MakeRow(index)
		local row = CreateFrame("Button", nil, list)
		row:SetHeight(rowHeight - 2)
		row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -top - (index - 1) * rowHeight)
		row:SetPoint("RIGHT", list, "RIGHT", -BAR, 0)
		row.chosen = row:CreateTexture(nil, "BACKGROUND")
		row.chosen:SetAllPoints()
		Skin.ChosenTint(row.chosen)
		row.chosenEdges = Skin.Edges(row, Skin.RGB("gold", 0))
		row.hover = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.hover:SetAllPoints()
		Skin.HoverTint(row.hover)
		row.hover:Hide()
		if iconSize > 0 then
			row.icon = Skin.Icon(row, iconSize)
			row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
		end
		row.cells = {}
		for _, column in ipairs(spec.columns) do
			local cell = Skin.Text(row, "GameTooltipText", "soft")
			cell:SetJustifyH(column.justify or "RIGHT")
			-- (a row made later, the window larger: its cells under the titles as they stand now)
			PlaceCell(cell, column)
			if column.gone then cell:Hide() end
			if cell.SetWordWrap then cell:SetWordWrap(false) end
			row.cells[column.key] = cell
		end
		row.name = Skin.CreateText(row, "GameTooltipText")
		row.name:SetJustifyH("LEFT")
		if row.name.SetWordWrap then row.name:SetWordWrap(false) end
		row.chip = Skin.Chip(row)
		row.chip:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
		if spec.action then
			row.action = Skin.Button(row, "", function(self) if self.run then self.run() end end, nil, spec.action)
			row.action:SetWidth(spec.action)
			row.action:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		end
		row.header = Skin.Text(row, "GameTooltipTextSmall", "label")
		row.header:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8, 4)

		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, mouse)
			-- An item's row: the game's own modified clicks first (Shift links it in the chat, Ctrl tries it on).
			local link = self.entry and not self.entry.header and self.entry.link
			if mouse == "LeftButton" and U.ItemClick(link) then return end
			if spec.onClick and self.entry and not self.entry.header then
				Skin.Play("click")
				spec.onClick(self.entry, mouse)
			end
		end)
		-- Hovered: its item's tooltip, else its own words (entry.tip: a line, or { lines }; its whole name
		-- when it was cut).
		row:SetScript("OnEnter", function(self)
			local entry = self.entry
			if not entry or entry.header then return end
			-- (a chosen row keeps its own tint alone: the two never stack)
			self.hover:SetShown(not self.chosen:IsShown())
			if entry.link then
				Skin.ShowGameTip(self, entry.link, "ANCHOR_LEFT", spec.linkTip and spec.linkTip(entry))
				return
			end
			local tip = entry.tip
			if not tip and self.name:IsTruncated() then tip = self.name:GetText() end
			if tip then Skin.ShowTip(self, tip, "ANCHOR_LEFT") end
		end)
		row:SetScript("OnLeave", function(self)
			self.hover:Hide()
			Skin.HideTip(self)
		end)
		function row:Fill(entry, chosen, values, chip, tone, actionText, actionFn)
			self.entry = entry
			self:SetShown(entry ~= nil and index <= list.count)
			-- (the pad's top button only where the table's right click does something of its own: spec.padRight;
			-- never on a heading or a spacer)
			local menu = entry ~= nil and not entry.header and spec.padRight
			if type(menu) == "function" then menu = menu(entry) end -- (spec.padRight(entry): only some of its lines)
			menu = menu and true or false
			self.padRight, self.padRightWord = menu or nil, menu and spec.padRightWord or nil
			if self.action then
				self.action:SetShown(entry ~= nil and not entry.header and actionText ~= nil)
				self.action:SetText(actionText or "")
				self.action.run = actionFn
			end
			if not entry then return end
			local header = entry.header ~= nil
			self.header:SetShown(header)
			if self.icon then self.icon:SetShown(not header) end
			self.name:SetShown(not header)
			self.chosen:SetShown(chosen and not header or false)
			if self.chosen:IsShown() then self.hover:Hide() end
			-- (the game's chosen picture has its own edge)
			self.chosenEdges.Color(Skin.RGB("gold", chosen and not header and not Skin.GameWindows() and 0.3 or 0))
			for _, column in ipairs(spec.columns) do
				local cell = self.cells[column.key]
				cell:SetShown(not header and not column.gone)
				cell:SetText(values and values[column.key] or "")
			end

			if header then
				self.header:SetText(U.Upper(entry.header))
				self.chip:Set(nil)
				return
			end
			if self.icon then self.icon:Set(entry.icon, entry.quality) end
			self.name:SetText(entry.name or "")
			if entry.color then
				self.name:SetTextColor(entry.color[1], entry.color[2], entry.color[3])
			else
				Skin.Quality(self.name, entry.quality)
			end
			self.chip:Set(chip, tone)
			-- (stepped right by its indent; with a chip, the name a little higher)
			local lift = chip and math.floor(7 * math.max(1, Skin.TextScale()) + 0.5) or 0
			self.name:ClearAllPoints()
			if self.icon then
				self.name:SetPoint("LEFT", self.icon, "RIGHT", 8 + (entry.indent or 0), lift)
			else
				self.name:SetPoint("LEFT", self, "LEFT", 6 + (entry.indent or 0), lift)
			end
			self.name:SetPoint("RIGHT", self, "RIGHT", leftmost + BAR - 10, lift)
		end
		list.rows[index] = row
		for _, decorate in ipairs(decorators) do decorate(row, index) end
		return row
	end
	for index = 1, spec.rows do MakeRow(index) end
	function list:EachRow(fn)
		decorators[#decorators + 1] = fn
		for index, row in ipairs(self.rows) do fn(row, index) end
	end
	-- The offset kept within what there is to show (and the bar drawn): call it before filling the rows.
	function list:Clamp(total)
		self.total = total
		self.offset = math.max(0, math.min(self.offset, total - self.count))
		-- (titles that sort stay: they are buttons, and a search under way would make them blink)
		if not spec.onSort and bare ~= (total == 0) then
			bare = total == 0
			Heads()
		end
		DrawBar()
		return self.offset
	end
	-- As many rows as a height holds (up to those made, or to spec.most: made then).
	function list:Fit(height)
		local count = math.max(1, math.min(math.max(#self.rows, spec.most or 0), math.floor((height - top) / rowHeight)))
		for index = #self.rows + 1, count do MakeRow(index) end
		if count == self.count then return end
		self.count = count
		self:SetHeight(top + count * rowHeight)
		self:PlaceEmpty()
		for index, row in ipairs(self.rows) do
			if index > count then row:Hide() end
		end
		spec.onDraw()
	end
	list.empty = Skin.Text(list, "GameTooltipText", "muted")
	-- (under its first rows, in the middle of a list of two or three)
	function list:PlaceEmpty()
		self.empty:SetPoint("TOP", self, "TOP", 0, -math.max(top, math.min(Skin.EMPTY_TOP, math.floor((top + self.count * rowHeight) / 2) - 7)))
	end
	list:PlaceEmpty()
	list.empty:SetWidth(spec.width - 40)
	list.empty:SetJustifyH("CENTER")
	list.empty:Hide()
	local laidAt = spec.width
	function list:Resize(width, height)
		width = width and math.floor(width + 0.5) or nil
		local changed = width ~= nil and width ~= laidAt
		if changed then
			laidAt = width
			self:SetWidth(width)
			self.empty:SetWidth(math.max(60, width - 40))
			Columns(width)
		end
		local before = self.count
		if height then self:Fit(height) end
		-- (Fit draws when the number of rows changes: else the rows told again for their new width)
		if changed and self.count == before then spec.onDraw() end
	end
	return list
end

-- A scroll bar ------------------------------------------------------------------------------------------------
-- The one of every list: a thin golden rail, a thumb as long as the part shown, dragged; the rail clicked, a
-- page. In whatever unit the list counts (rows, or pixels): bar:Set(total, shown, offset) draws it (hidden
-- when everything fits); onOffset(offset) is called while it is dragged or clicked. Placed by its owner
-- (TOPRIGHT and BOTTOMRIGHT); Skin.SCROLL_WIDTH is the room it takes.
Skin.SCROLL_WIDTH = BAR
-- The game's thin bar (MinimalScrollBar, its options' and lists' own: its rail, thumb, arrows at both ends), driven
-- the same way: bar:Set(total, shown, offset), onOffset(offset) when the player moves it.
local function GameScrollBar(parent, onOffset)
	local ok, bar = pcall(CreateFrame, "EventFrame", nil, parent, "MinimalScrollBar")
	if not (ok and bar and bar.SetScrollPercentage and bar.RegisterCallback) then return nil end
	-- (bar.part: how much is shown; never "shown", a frame's own word in the tests' game)
	bar.total, bar.part, bar.offset = 0, 0, 0
	local setting = false
	local function Range() return math.max(0, bar.total - bar.part) end
	local mixin = rawget(_G, "ScrollBarMixin")
	local event = mixin and mixin.Event and mixin.Event.OnScroll or "OnScroll"
	bar:RegisterCallback(event, function(_, percentage)
		if setting or Range() <= 0 then return end
		onOffset(math.max(0, math.min(1, tonumber(percentage) or 0)) * Range())
	end, bar)
	if ns.Pad then ns.Pad.Ignore(bar) end
	bar:Hide()
	function bar:Set(total, shown, offset)
		self.total, self.part, self.offset = total or 0, shown or 0, offset or 0
		local range = Range()
		self:SetShown(range > 0)
		if range <= 0 then return end
		setting = true
		-- (the thumb as long as the part shown; an arrow's step, one unit of the list)
		self:SetVisibleExtentPercentage(self.part / self.total)
		if self.SetPanExtentPercentage then self:SetPanExtentPercentage(1 / range) end
		self:SetScrollPercentage(math.min(1, self.offset / range), true)
		setting = false
	end
	function bar:SetPaper() end
	return bar
end

function Skin.ScrollBar(parent, onOffset)
	if Skin.Game("MinimalScrollBar") then
		local made = GameScrollBar(parent, onOffset)
		if made then return made end
	end
	local bar = CreateFrame("Button", nil, parent)
	bar:SetWidth(BAR - 2)
	local rail = bar:CreateTexture(nil, "BACKGROUND")
	rail:SetColorTexture(COLORS.kicker[1], COLORS.kicker[2], COLORS.kicker[3], 0.22)
	rail:SetWidth(2)
	rail:SetPoint("TOP")
	rail:SetPoint("BOTTOM")
	local thumb = CreateFrame("Button", nil, bar)
	thumb:SetWidth(BAR - 4)
	thumb.fill = thumb:CreateTexture(nil, "ARTWORK")
	thumb.fill:SetAllPoints()
	thumb.fill:SetColorTexture(COLORS.kicker[1], COLORS.kicker[2], COLORS.kicker[3], 0.5)
	-- (thin to the eye, easier to catch under the mouse)
	bar:SetHitRectInsets(-3, -4, 0, 0)
	thumb:SetHitRectInsets(-4, -5, 0, 0)
	bar.thumb = thumb
	bar.total, bar.part, bar.offset = 0, 0, 0
	-- (a mouse's bar: a controller scrolls with its right stick, Pad.lua)
	if ns.Pad then ns.Pad.Ignore(bar) end
	bar:Hide()
	local function Range() return math.max(0, bar.total - bar.part) end
	local function OffsetAt(position)
		local free = bar:GetHeight() - thumb:GetHeight()
		if free <= 0 or Range() <= 0 then return 0 end
		return math.max(0, math.min(1, position / free)) * Range()
	end
	local function CursorTop()
		local _, y = GetCursorPosition()
		return (bar:GetTop() or 0) - y / bar:GetEffectiveScale()
	end
	function bar:Set(total, shown, offset)
		self.total, self.part, self.offset = total or 0, shown or 0, offset or 0
		local more = Range() > 0
		self:SetShown(more)
		if not more then return end
		local height = self:GetHeight() or 0
		if height <= 0 then return end
		local size = math.max(THUMB_MIN, math.floor(height * self.part / self.total))
		local position = math.floor((height - size) * math.min(1, self.offset / Range()) + 0.5)
		thumb:SetHeight(size)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOP", self, "TOP", 0, -position)
	end
	thumb:SetScript("OnMouseDown", function(self)
		self.grab = CursorTop() - ((self:GetTop() and bar:GetTop()) and (bar:GetTop() - self:GetTop()) or 0)
		self:SetScript("OnUpdate", function(own)
			-- Let go anywhere: the drag ends.
			if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then return own:SetScript("OnUpdate", nil) end
			onOffset(OffsetAt(CursorTop() - own.grab))
		end)
	end)
	thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
	local function Rest() return Skin.InkColor("kicker", bar.paper) end
	thumb:SetScript("OnEnter", function(self)
		local r, g, b = Skin.InkColor("gold", bar.paper)
		self.fill:SetColorTexture(r, g, b, bar.paper and 0.9 or 0.75)
	end)
	thumb:SetScript("OnLeave", function(self)
		local r, g, b = Rest()
		self.fill:SetColorTexture(r, g, b, bar.paper and 0.8 or 0.5)
	end)
	-- (on a parchment window: rail and thumb in ink, strong enough to be seen on the paper)
	function bar:SetPaper(on)
		self.paper = on and true or nil
		local r, g, b = Rest()
		rail:SetColorTexture(r, g, b, self.paper and 0.5 or 0.22)
		thumb.fill:SetColorTexture(r, g, b, self.paper and 0.8 or 0.5)
	end
	bar:SetScript("OnClick", function(self)
		local below = CursorTop() > (self:GetTop() or 0) - (thumb:GetTop() or 0) + thumb:GetHeight()
		onOffset(math.max(0, math.min(Range(), self.offset + (below and self.part or -self.part))))
	end)
	return bar
end

-- Tabs ----------------------------------------------------------------------------------------------------------
-- A row of tabs (the pages of a window): words, the one shown underlined in gold, a count beside those where
-- something waits. list: { { key, label } }; onPick(key). tabs:Select(key), tabs:SetBadge(key, count, tone),
-- tabs:SetLabel(key, label); tabs.byKey[key] is each tab (its .text, .badge, .line). Placed by its owner
-- (its BOTTOMLEFT on a rule's TOPLEFT, as a rule).
function Skin.Tabs(parent, list, onPick)
	local tabs = CreateFrame("Frame", nil, parent)
	tabs:SetHeight(30)
	tabs.byKey, tabs.order, tabs.made = {}, {}, {}
	-- The game look: the game's options' tabs (MinimalTabTemplate), standing on the rule under them.
	local game = Skin.Game("MinimalTabTemplate")
	local function Pick(self)
		Skin.Play("click")
		tabs:Select(self.key)
		onPick(self.key)
	end
	local function MakeGameTab()
		local tab = GameTab(tabs)
		if not tab then return nil end
		tab:SetHeight(30)
		tab.badge = Skin.Chip(tab)
		tab.badge:SetPoint("LEFT", tab.text, "RIGHT", 6, 0)
		-- (the gold line of Wanderer's tabs, never shown: the game's chosen tab is its own picture)
		tab.line = tab:CreateTexture(nil, "ARTWORK")
		tab.line:Hide()
		tab.gameTab = true
		tab:SetScript("OnClick", Pick)
		return tab
	end
	local function MakeTab()
		local made = game and MakeGameTab()
		if made then return made end
		game = false
		local tab = CreateFrame("Button", nil, tabs)
		tab:SetHeight(30)
		tab.text = Skin.CreateText(tab, "GameFontNormal")
		tab.text:SetPoint("LEFT")
		tab.badge = Skin.Chip(tab)
		tab.badge:SetPoint("LEFT", tab.text, "RIGHT", 7, 0)
		tab.line = tab:CreateTexture(nil, "ARTWORK")
		tab.line:SetColorTexture(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3], 1)
		tab.line:SetHeight(2)
		tab.line:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, -1)
		tab.line:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, -1)
		tab.line:Hide()
		tab:SetScript("OnMouseDown", function(self) self.text:SetPoint("LEFT", 1, -1) end)
		tab:SetScript("OnMouseUp", function(self) self.text:SetPoint("LEFT", 0, 0) end)
		tab:SetScript("OnEnter", function(self) if self.key ~= tabs.chosen then self.text:SetTextColor(COLORS.kicker[1], COLORS.kicker[2], COLORS.kicker[3]) end end)
		tab:SetScript("OnLeave", function(self) if self.key ~= tabs.chosen then self.text:SetTextColor(COLORS.label[1], COLORS.label[2], COLORS.label[3]) end end)
		tab:SetScript("OnClick", Pick)
		return tab
	end
	-- (another list of tabs in the same bar: its buttons used again, those left over hidden)
	function tabs:SetList(choices)
		self.byKey, self.order = {}, {}
		for index, choice in ipairs(choices) do
			local tab = self.made[index] or MakeTab()
			self.made[index] = tab
			tab.key = choice[1]
			tab.text:SetText(choice[2] or "")
			tab.badge:Set(nil)
			tab:Show()
			self.byKey[tab.key] = tab
			self.order[index] = tab
		end
		for index = #choices + 1, #self.made do self.made[index]:Hide() end
		self:Layout()
		self:Select(self.chosen)
	end
	function tabs:Layout()
		local previous, width = nil, 0
		local words = 0
		local gameTabs = self.order[1] and self.order[1].gameTab
		for _, tab in ipairs(self.order) do
			-- (the game's tab: its words with room for its rounded sides)
			tab:SetWidth(U.Measure(tab.text, "GetStringWidth", 60) + (tab.badge:IsShown() and tab.badge:GetWidth() + 8 or 0) + (tab.gameTab and 40 or 0))
			words = words + tab:GetWidth()
		end
		-- (self.fit: the room there is; the tabs come closer rather than leave their window)
		local gap = 26
		if gameTabs then
			gap = 4
			-- (too many for the room: the game's tabs narrower, never out of their window)
			if self.fit and words + gap * (#self.order - 1) > self.fit and #self.order > 0 then
				local cut = math.ceil((words + gap * (#self.order - 1) - self.fit) / #self.order)
				for _, tab in ipairs(self.order) do tab:SetWidth(math.max(40, tab:GetWidth() - cut)) end
			end
		elseif self.fit and #self.order > 1 then gap = math.max(4, math.min(26, math.floor((self.fit - words) / (#self.order - 1)))) end
		for _, tab in ipairs(self.order) do
			tab:ClearAllPoints()
			if previous then tab:SetPoint("LEFT", previous, "RIGHT", gap, 0) else tab:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, 0) end
			width = width + tab:GetWidth() + (previous and gap or 0)
			previous = tab
		end
		self:SetWidth(math.max(1, width))
	end
	function tabs:Select(key)
		self.chosen = key
		for _, tab in ipairs(self.order) do
			local on = tab.key == key
			if tab.gameTab then
				tab:Choose(on)
				-- (a count beside the words: the words a little left, the pair centered; back in the middle without it)
				local shift = tab.badge:IsShown() and -math.floor((tab.badge:GetWidth() + 6) / 2) or 0
				tab.text:SetPoint("BOTTOM", tab, "BOTTOM", shift, on and 6 or 4)
			else
				local c = on and COLORS.gold or COLORS.label
				tab.text:SetTextColor(c[1], c[2], c[3])
				tab.line:SetShown(on)
			end
		end
	end
	function tabs:SetBadge(key, count, tone)
		local tab = self.byKey[key]
		if not tab then return end
		tab.badge:Set(count and count > 0 and tostring(count) or nil, tone or "red")
		self:Layout()
		if tab.gameTab then self:Select(self.chosen) end
	end
	function tabs:SetLabel(key, label)
		local tab = self.byKey[key]
		if not tab then return end
		tab.text:SetText(label or "")
		self:Layout()
	end
	tabs:SetList(list)
	return tabs
end

-- A list drawn row by row, made to scroll: the wheel over it (three rows a notch, a controller's stick one) and the kit's bar, returned
-- (placed by its owner). onOffset(offset): the first row to show from now on, a whole number, never under 0; it draws the list, which
-- keeps the offset within its rows and says it with bar:Set(total, shown, offset).
-- opts: { step (rows a notch: 1 for tall cards), parent (the bar's, else the list), from() (the offset now, when it changes without a drawing) }.
function Skin.RowScroller(list, onOffset, opts)
	opts = opts or {}
	local step = opts.step or 3
	local bar
	local function Now() return opts.from and opts.from() or bar.offset end
	bar = Skin.ScrollBar(opts.parent or list, function(offset)
		offset = math.max(0, math.floor(offset + 0.5))
		if offset ~= Now() then onOffset(offset) end
	end)
	list:EnableMouseWheel(true)
	list.padStep = 1 / step
	list:SetScript("OnMouseWheel", function(self, delta)
		onOffset(math.max(0, math.floor(Now() - delta * step + 0.5)))
		Skin.RefreshHover(self)
	end)
	return bar
end

-- An area that scrolls, in pixels: a page longer than its room (area.canvas, a frame to fill, or your own given by
-- area:Hold(frame), one at a time) moves under it, by the wheel and the kit's bar. Placed and sized by its owner.
--   area:SetTotal(height, shown)  the page's height (nil: as it was), and the room when it is not the area's own height
--   area:ScrollTo(offset)         kept within what there is to see; area.offset, area.total
--   area:Reveal(top, height)      moved just enough for this part of the page to be seen
-- opts: { step (a notch of the wheel, 40), inside (the bar in the area's right edge, the page narrower by it, as the
-- family's cards; else beside it, 4 further, outside), onScroll(offset) (each time it moves), name (the area's own), page (a frame of yours
-- that gives its own height, a box of words: made by page(area)), wheel (another frame the wheel scrolls it from, its window) }.
-- (nothing to choose in it: area:EnableMouse(true) and area.padTip = true, a controller's stick scrolls it then)
function Skin.Scroller(parent, opts)
	opts = opts or {}
	local area = CreateFrame("ScrollFrame", opts.name, parent)
	area.offset, area.total = 0, 0
	-- (the area's own child, as the game's: hidden with it, never left alone over another page; a scroll frame only cuts its page)
	area.bar = Skin.ScrollBar(area, function(offset) area:ScrollTo(offset) end)
	local at, gap = opts.inside and "RIGHT" or "LEFT", opts.inside and 0 or 4
	area.bar:SetPoint("TOP" .. at, area, "TOPRIGHT", gap, 0)
	area.bar:SetPoint("BOTTOM" .. at, area, "BOTTOMRIGHT", gap, 0)
	function area:Hold(canvas)
		if self.canvas and self.canvas ~= canvas then self.canvas:Hide() end
		self.canvas, self.offset = canvas, 0
		self:SetScrollChild(canvas)
		canvas:Show()
	end
	function area:SetTotal(total, room)
		self.total, self.room = total or self.total, room
		self.canvas:SetHeight(math.max(1, self.total))
		self:ScrollTo(self.offset)
	end
	function area:ScrollTo(offset)
		local shown, width = self.room or self:GetHeight() or 0, (self:GetWidth() or 0) - (opts.inside and Skin.SCROLL_WIDTH or 0)
		-- (its own height, or how far the game says its words go beyond the room)
		if self.page then self.total = math.max(self.page:GetHeight() or 0, shown + (U.Clean(self:GetVerticalScrollRange()) or 0)) end
		self.offset = math.max(0, math.min(math.max(0, self.total - shown), math.floor((offset or 0) + 0.5)))
		if width > 0 then self.canvas:SetWidth(width) end
		self:SetVerticalScroll(self.offset)
		self.bar:Set(self.total, shown, self.offset)
		if opts.onScroll then opts.onScroll(self.offset) end
	end
	function area:Reveal(top, height)
		local shown = self.room or self:GetHeight() or 0
		if top < self.offset then self:ScrollTo(top) elseif top + height > self.offset + shown then self:ScrollTo(top + height - shown) end
	end
	function area:Wheel(delta)
		self:ScrollTo(self.offset - delta * (opts.step or 40))
		Skin.RefreshHover(self)
	end
	for _, frame in ipairs({ area, opts.wheel }) do
		frame:EnableMouseWheel(true)
		frame:SetScript("OnMouseWheel", function(_, delta) area:Wheel(delta) end)
	end
	area.page = opts.page and opts.page(area)
	local canvas = area.page or CreateFrame("Frame", nil, area)
	if area.page then
		-- (its height known once its words are laid out: the bar drawn again)
		local function Follow() area:ScrollTo(area.offset) end
		canvas:HookScript("OnSizeChanged", Follow)
		area:HookScript("OnScrollRangeChanged", Follow)
	else
		canvas:SetSize(1, 1)
	end
	area:Hold(canvas)
	return area
end

-- Things worth doing, as cards in an area that scrolls: an item's square, its name, what it brings on the right, where it
-- is, what to know of it, and on the card chosen (the first one at first, else by a click) what to do of it.
--   area:Deal(offers, width)  the cards drawn for this width, the first ones only until the others are asked for (said how many)
--   area:Reset()              back to the top, the first card chosen
-- spec: { words(offer) -> { icon, quality, name, gain, role (the gain's colour, good), from, note, link (its tooltip, Shift for the
-- chat), tip (its own words without a link) }, more ("See the %d others"), first (8), onDraw() (called when it must be drawn again) }.
-- offer.actions(offer) -> { { text, tip, run } }.
local OFFER_ICON = 38
function Skin.Offers(parent, spec)
	local area = Skin.Scroller(parent, { inside = true })
	local first = spec.first or 8
	area.cards = {}
	local function Tip(button)
		local words = button.card.words
		if not words then return end
		if words.link then
			Skin.ShowGameTip(button, function(tip)
				tip:SetHyperlink(words.link)
				return true
			end, "ANCHOR_RIGHT")
		elseif words.tip then Skin.ShowTip(button, words.tip, "ANCHOR_RIGHT") end
	end
	local function Card(index)
		local card = area.cards[index]
		if card then return card end
		card = Skin.Panel(area.canvas)
		-- (the whole card is the item: its tooltip, Shift for the chat, a click for what to do of it)
		local button = CreateFrame("Button", nil, card)
		button.card = card
		button:SetAllPoints()
		button:RegisterForClicks("LeftButtonUp")
		local hover = button:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		Skin.HoverTint(hover)
		button:SetScript("OnEnter", Tip)
		button:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
		button:SetScript("OnClick", function()
			if card.words.link and U.ItemClick(card.words.link) then return end
			Skin.Play("click")
			area.opened = card.offer
			spec.onDraw()
		end)
		card.button = button
		card.icon = Skin.Icon(card, OFFER_ICON)
		card.icon:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
		card.gain = Skin.Text(card, "GameFontNormal", "good")
		card.gain:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -11)
		card.gain:SetJustifyH("RIGHT")
		card.name = Skin.Text(card, "GameFontNormal", "text")
		card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 10, -1)
		card.name:SetPoint("RIGHT", card.gain, "LEFT", -10, 0)
		card.name:SetJustifyH("LEFT")
		card.name:SetWordWrap(false)
		card.from = Skin.Text(card, "GameTooltipTextSmall", "muted")
		card.from:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
		card.from:SetJustifyH("LEFT")
		card.from:SetWordWrap(true)
		card.note = Skin.Text(card, "GameTooltipTextSmall", "soft")
		card.note:SetPoint("TOPLEFT", card.from, "BOTTOMLEFT", 0, -3)
		card.note:SetJustifyH("LEFT")
		card.note:SetWordWrap(true)
		card.acts = {}
		area.cards[index] = card
		return card
	end
	local function Fill(card, offer, width)
		local words = spec.words(offer)
		card.offer, card.words = offer, words
		card:SetWidth(width)
		card.icon:Set(words.icon, words.quality)
		card.name:SetText(words.name or "")
		Skin.Quality(card.name, words.quality)
		card.gain:SetText(words.gain or "")
		card.gain:SetTextColor(Skin.RGB(words.role or "good"))
		local room, note = width - OFFER_ICON - 32, words.note or ""
		card.from:SetWidth(room)
		card.note:SetWidth(room)
		card.from:SetText(words.from or "")
		card.note:SetText(note)
		local height = 11 + U.Measure(card.name, "GetStringHeight", 14) + 4 + U.Measure(card.from, "GetStringHeight", 12)
			+ (note ~= "" and 3 + U.Measure(card.note, "GetStringHeight", 12) or 0) + 11
		height = math.max(height, OFFER_ICON + 20)
		local acts = offer == area.opened and offer.actions and offer.actions(offer) or {}
		for index, act in ipairs(acts) do
			local button = card.acts[index]
			if not button then
				button = Skin.SmallButton(card, "", function(self) self.act.run() end, function(self) return self.act and self.act.tip and { self.act.text, self.act.tip } or nil end)
				button:SetFrameLevel(card.button:GetFrameLevel() + 2)
				card.acts[index] = button
			end
			button.act = act
			button:SetLabel(act.text)
			button:Show()
		end
		for index = #acts + 1, #card.acts do card.acts[index]:Hide() end
		if acts[1] then height = height + Skin.Flow(card, card.acts, OFFER_ICON + 20, height - 3, room, 8, 6) + 8 end
		if card.edges then card.edges.Color(Skin.RGB("gold", offer == area.opened and 0.45 or 0.07)) end
		card:SetHeight(math.ceil(height))
		card:Show()
		return math.ceil(height)
	end
	area.more = Skin.SmallButton(area.canvas, "", function()
		area.all = true
		spec.onDraw()
	end)
	function area:Reset()
		self.opened, self.all = nil, nil
		self:ScrollTo(0)
	end
	function area:Deal(offers, width)
		local there = false
		for _, offer in ipairs(offers) do there = there or offer == self.opened end
		if not there then self.opened = offers[1] end
		-- (one more than the first ones: shown, rather than a button for it alone)
		local shown = (self.all or #offers <= first + 1) and #offers or first
		local y = 0
		for index = 1, shown do
			local card = Card(index)
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
			y = y + Fill(card, offers[index], width - Skin.SCROLL_WIDTH - 6) + 8
		end
		for index = shown + 1, #self.cards do
			self.cards[index].offer = nil
			self.cards[index]:Hide()
		end
		self.more:SetShown(shown < #offers)
		if shown < #offers then
			self.more:SetLabel(spec.more:format(#offers - shown))
			self.more:ClearAllPoints()
			self.more:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
			y = y + 32
		end
		self:SetTotal(y)
	end
	return area
end

-- A window of things worth doing: a line of words, a tile for each kind (four at most: its figure; a click shows it), then the
-- chosen kind's title, what it is and its cards (Skin.Offers).
-- spec: { window = what Skin.Window takes (name, title, settings, help, helpPad, save, key), kinds = { ... }, titles, about (by kind),
--   cards = Skin.Offers' spec, loading = its words, choose(kind) (a tile clicked), onShow, onHide, tool(panel) (optional: a frame kept
--   at the right of the panel's title, a search),
--   read() -> { ready (false: still searching), sub (the line of words), tiles = { [kind] = { value, line, role } }, chosen = the kind,
--   offers = its cards, none = the words in their place when there is none } }.
-- page:Open(), page:Toggle(), page:Close(), page:Draw(), page:Reset() (back to the first card); page.window once opened, its pieces
-- page.tiles, page.sub, page.panel, page.area, page.loading.
local OFFERS_W, OFFERS_H, OFFERS_LEAST_W, OFFERS_LEAST_H = 820, 640, 680, 460
local OFFERS_GAP, OFFERS_PAD, OFFERS_TILE = 10, 14, 74
function Skin.OffersWindow(spec)
	local page = { tiles = {} }
	local tiles, inner, drawing = page.tiles, 400, false
	local function Place()
		local window, panel, area, sub = page.window, page.panel, page.area, page.sub
		local width, height, margin = window.laidW, window.laidH, Skin.Margin() + 8
		local room, y = width - 2 * margin, Skin.GameWindows() and 34 or math.max(60, window.bodyTop or 0)
		sub:ClearAllPoints()
		sub:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
		sub:SetWidth(room)
		if (sub:GetText() or "") ~= "" then y = y + math.ceil(U.Measure(sub, "GetStringHeight", 14)) + 10 end
		local count, row = #spec.kinds, {}
		local each = math.floor((room - (count - 1) * OFFERS_GAP) / count)
		for index, kind in ipairs(spec.kinds) do row[index] = tiles[kind] end
		local tall = Skin.StatRow(row, each, OFFERS_TILE)
		for index, tile in ipairs(row) do
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", window, "TOPLEFT", margin + (index - 1) * (each + OFFERS_GAP), -y)
		end
		y = y + tall + OFFERS_GAP + 2
		panel:ClearAllPoints()
		panel:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
		panel:SetSize(room, height - margin - y)
		inner = room - 2 * OFFERS_PAD
		local beside = panel.tool and (panel.tool:GetWidth() or 0) + 16 or 0
		panel.title:SetWidth(inner - beside)
		panel.about:SetWidth(inner - beside)
		local under = math.ceil(12 + U.Measure(panel.title, "GetStringHeight", 16) + 5 + U.Measure(panel.about, "GetStringHeight", 12) + 10)
		panel.rule:ClearAllPoints()
		panel.rule:SetPoint("TOPLEFT", panel, "TOPLEFT", OFFERS_PAD, -under)
		panel.rule:SetPoint("RIGHT", panel, "RIGHT", -OFFERS_PAD, 0)
		area:ClearAllPoints()
		area:SetPoint("TOPLEFT", panel, "TOPLEFT", OFFERS_PAD, -(under + 10))
		area:SetSize(inner, math.max(40, height - margin - y - under - 20))
		panel.none:SetWidth(math.max(80, inner - 60))
		page.loading:SetWidth(math.max(80, inner - 60))
	end
	function page:Draw()
		if drawing or not (self.window and self.window:IsShown() and self.window.laidW) then return end
		drawing = true
		local state = spec.read()
		local chosen, offers = state.chosen, state.offers or {}
		self.sub:SetText(state.sub or "")
		for _, kind in ipairs(spec.kinds) do
			local figure = state.tiles[kind] or {}
			tiles[kind]:Set(spec.titles[kind], figure.value or "-", figure.line or "", figure.role or "muted")
			tiles[kind]:SetChosen(kind == chosen)
		end
		self.panel.title:SetText(spec.titles[chosen])
		self.panel.about:SetText(spec.about[chosen])
		if state.ready == false then self.loading:Start(spec.loading) else self.loading:Stop() end
		local none = state.ready ~= false and not offers[1]
		self.panel.none:SetShown(none)
		if none then self.panel.none:SetText(state.none or "") end
		Place()
		self.area:Deal(offers, inner)
		drawing = false
	end
	local function Build(window)
		page.window = window
		page.sub = Skin.Text(window, "GameTooltipText", "soft")
		page.sub:SetJustifyH("LEFT")
		page.sub:SetWordWrap(true)
		for _, kind in ipairs(spec.kinds) do
			tiles[kind] = Skin.StatBox(window, function()
				spec.choose(kind)
				page:Reset()
				page:Draw()
			end)
		end
		local panel = Skin.Panel(window)
		page.panel = panel
		panel.title = Skin.Text(panel, "GameTooltipHeaderText", "gold")
		panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", OFFERS_PAD, -12)
		panel.title:SetJustifyH("LEFT")
		panel.about = Skin.Text(panel, "GameTooltipTextSmall", "muted")
		panel.about:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -5)
		panel.about:SetJustifyH("LEFT")
		panel.about:SetWordWrap(true)
		panel.rule = Skin.Rule(panel, false, 0.14)
		if spec.tool then
			panel.tool = spec.tool(panel)
			panel.tool:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -OFFERS_PAD, -12)
		end
		spec.cards.onDraw = function() page:Draw() end
		page.area = Skin.Offers(panel, spec.cards)
		panel.none = Skin.Text(page.area, "GameTooltipText", "muted")
		panel.none:SetPoint("TOP", page.area, "TOP", 0, -30)
		panel.none:SetJustifyH("CENTER")
		panel.none:SetWordWrap(true)
		page.loading = Skin.Loading(page.area)
		page.loading:SetPoint("TOP", page.area, "TOP", 0, -36)
	end
	function page:Reset() if self.area then self.area:Reset() end end
	function page:Open()
		if not self.window then
			local window = { point = { "CENTER", UIParent, "CENTER", 0, 20 }, width = OFFERS_W, height = OFFERS_H, minWidth = OFFERS_LEAST_W,
				minHeight = OFFERS_LEAST_H, maxWidth = 1300, maxHeight = 1100, Build = Build,
				Layout = function(frame, width, height)
					frame.laidW, frame.laidH = width, height
					page:Draw()
				end, Refresh = function() page:Draw() end }
			for key, value in pairs(spec.window) do window[key] = value end
			Skin.Window(window)
			self.window:HookScript("OnShow", function()
				-- (a drawing cut short by an error never freezes the page: opened again, it draws again)
				drawing = false
				if spec.onShow then spec.onShow() end
				page:Draw()
			end)
			if spec.onHide then self.window:HookScript("OnHide", spec.onHide) end
		end
		self.window:Open()
	end
	function page:Close() if self.window then self.window:Hide() end end
	function page:Toggle() if self.window and self.window:IsShown() then self:Close() else self:Open() end end
	return page
end

-- A slider: spec { min, max, step (1), get() (the value kept), text(value) (its words, written beside it in gold; none:
-- the slider alone), width (190 with its words, 126 alone) }; onValue(value) when the player moves it. slider:Set(value) draws it, slider:SetUsable(on); slider.slider: the game's own piece in it.
function Skin.Slider(parent, spec, onValue)
	local width = spec.width or (spec.text and 190 or 126)
	local step = spec.step or 1
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(width, 20)
	local slider = CreateFrame("Slider", nil, holder)
	slider:SetSize(spec.text and width - 64 or width, 16)
	slider:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	slider:SetOrientation("HORIZONTAL")
	slider:SetMinMaxValues(spec.min, spec.max)
	slider:SetValueStep(step)
	if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
	local track = slider:CreateTexture(nil, "BACKGROUND")
	track:SetHeight(4)
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	track:SetColorTexture(1, 1, 1, 0.12)
	local thumb = slider:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(8, 16)
	thumb:SetColorTexture(Skin.RGB("gold", 1))
	slider:SetThumbTexture(thumb)
	local fill = slider:CreateTexture(nil, "ARTWORK")
	fill:SetHeight(4)
	fill:SetPoint("LEFT", track, "LEFT")
	fill:SetPoint("RIGHT", thumb, "CENTER")
	fill:SetColorTexture(Skin.RGB("gold", 0.9))
	-- (the game look: the game's thin slider, its bar and its knob, no fill)
	if Skin.GameWindows() and Skin.GameAtlas(track, "_Minimal_SliderBar_Middle", true) then
		Skin.GameAtlas(thumb, "Minimal_SliderBar_Button", true)
		fill:Hide()
	end
	if spec.text then
		holder.value = Skin.Text(holder, "GameTooltipText", "gold")
		holder.value:SetJustifyH("RIGHT")
		holder.value:SetWidth(54)
		holder.value:SetPoint("RIGHT", slider, "LEFT", -10, 0)
	end
	-- (on its steps, and no 1.2999999)
	local function Snap(value)
		value = spec.min + math.floor((value - spec.min) / step + 0.5) * step
		return tonumber(("%.4f"):format(math.max(spec.min, math.min(spec.max, value))))
	end
	local function Say(value) if holder.value then holder.value:SetText(spec.text(value)) end end
	slider:SetScript("OnValueChanged", function(_, value)
		value = Snap(value)
		Say(value)
		if holder.filling then return end
		local kept = tonumber(spec.get and spec.get())
		if not kept or math.abs(value - kept) > 0.0001 then onValue(value) end
	end)

	function holder:Set(value)
		self.filling = true
		slider:SetValue(value)
		Say(value)
		self.filling = false
	end
	function holder:SetUsable(on)
		if on then slider:Enable() else slider:Disable() end
		slider:EnableMouse(on)
	end
	holder.slider = slider
	return holder
end

-- A text that waits: dots come and go after its words (Skin.Waiting(text, words)); Skin.Waiting(text) stops
-- it and leaves the words. One driver for all of them.
local waiting, waitDriver, waitClock = {}, nil, 0
local DOTS = { "", ".", "..", "..." }
local function DriveWaiting(_, elapsed)
	waitClock = waitClock + elapsed
	if waitClock < 0.45 then return end
	waitClock = 0
	local any = false
	for text, state in pairs(waiting) do
		-- (its window closed: left as it is until it is seen again)
		if text:IsVisible() then
			state.step = state.step % #DOTS + 1
			text:SetText(state.words .. DOTS[state.step])
		end
		any = true
	end
	if not any then waitDriver:SetScript("OnUpdate", nil) end
end
function Skin.Waiting(text, words)
	if not words then
		local state = waiting[text]
		if state then text:SetText(state.words) end
		waiting[text] = nil
		return
	end
	if not waitDriver then waitDriver = CreateFrame("Frame") end
	waiting[text] = { words = words, step = 1 }
	text:SetText(words)
	waitDriver:SetScript("OnUpdate", DriveWaiting)
end

-- A thin line of progress (a queue, a wait): a faint rail, a gold fill. line:Set(share) fills it (0 to 1);
-- line:Wander(on) shows instead a short gold piece (40 px) going to and fro at 120 px a second (how long is
-- unknown). Placed and sized by its owner (the fill follows its width); height: 2 unless said. One driver for
-- every line wandering, asleep when none is (or none is seen).
local wandering, wanderDriver = {}, nil
local WANDER_PIECE, WANDER_SPEED = 40, 120
local function DriveWander(_, elapsed)
	local any = false
	for line, travelled in pairs(wandering) do
		local width = line:GetWidth() or 0
		local size = math.min(WANDER_PIECE, math.max(1, width))
		local room = math.max(1, width - size)
		travelled = (travelled + elapsed * WANDER_SPEED) % (room * 2)
		wandering[line] = travelled
		local x = travelled > room and room * 2 - travelled or travelled
		line.piece:SetWidth(size)
		line.piece:ClearAllPoints()
		line.piece:SetPoint("LEFT", line, "LEFT", x, 0)
		any = true
	end
	if not any then wanderDriver:SetScript("OnUpdate", nil) end
end
function Skin.ProgressLine(parent, height)
	local gold = COLORS.gold
	local line = CreateFrame("Frame", nil, parent)
	line:SetHeight(height or 2)
	line.rail = line:CreateTexture(nil, "BACKGROUND")
	line.rail:SetAllPoints()
	line.rail:SetColorTexture(1, 1, 1, 0.07)
	line.fill = line:CreateTexture(nil, "ARTWORK")
	line.fill:SetPoint("TOPLEFT")
	line.fill:SetPoint("BOTTOMLEFT")
	line.fill:SetColorTexture(gold[1], gold[2], gold[3], 0.9)
	line.piece = line:CreateTexture(nil, "ARTWORK")
	line.piece:SetHeight(height or 2)
	line.piece:SetColorTexture(gold[1], gold[2], gold[3], 0.9)
	line.piece:Hide()
	line.share, line.wanders = 0, false
	local function Draw(self)
		local width = self:GetWidth() or 0
		self.fill:SetWidth(math.max(0.001, width * self.share))
		self.fill:SetShown(self.share > 0 and not self.wanders)
	end
	local function Drive(self)
		if self.wanders and self:IsVisible() then
			wandering[self] = wandering[self] or 0
			if not wanderDriver then wanderDriver = CreateFrame("Frame") end
			wanderDriver:SetScript("OnUpdate", DriveWander)
		else
			wandering[self] = nil
		end
	end
	function line:Set(share)
		self.share = math.max(0, math.min(1, tonumber(share) or 0))
		Draw(self)
	end
	function line:Wander(on)
		self.wanders = on and true or false
		self.piece:SetShown(self.wanders)
		Drive(self)
		Draw(self)
	end
	line:SetScript("OnSizeChanged", Draw)
	line:SetScript("OnShow", Drive)
	line:SetScript("OnHide", Drive)
	return line
end

-- A figure in a small box: its title in capitals, a value (in a role's colour), a line under it (up to three lines).
-- box:Set(caps, value, line, role); box:Need() its height once laid at its width (its words may wrap); placed and sized
-- by its owner. onClick: a click on it (a filter, a page): a real button over it (a controller reaches it), its tint on
-- hover; box:SetChosen(on) marks it chosen (gold edge).
function Skin.StatBox(parent, onClick)
	local box = Skin.Panel(parent)
	box.caps = Skin.Caps(box, "")
	box.caps:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -8)
	box.caps:SetPoint("RIGHT", box, "RIGHT", -8, 0)
	box.caps:SetJustifyH("LEFT")
	box.caps:SetWordWrap(true)
	box.value = Skin.Text(box, "GameFontHighlightLarge", "text")
	box.value:SetJustifyH("LEFT")
	box.value:SetPoint("TOPLEFT", box.caps, "BOTTOMLEFT", 0, -4)
	box.value:SetPoint("RIGHT", box, "RIGHT", -8, 0) -- (words for a number, "First outing here": on two lines rather than out)
	box.line = Skin.Text(box, "GameTooltipTextSmall", "muted")
	box.line:SetJustifyH("LEFT")
	box.line:SetPoint("TOPLEFT", box.value, "BOTTOMLEFT", 0, -3)
	box.line:SetPoint("RIGHT", box, "RIGHT", -8, 0)
	box.line:SetWordWrap(true)
	if box.line.SetMaxLines then box.line:SetMaxLines(3) end
	function box:Set(caps, value, line, role)
		self.caps:SetText(Skin.GameWindows() and caps or U.Upper(caps or ""))
		self.value:SetText(value or "")
		self.value:SetTextColor(Skin.RGB(role or "text"))
		self.line:SetText(line or "")
	end
	function box:Need()
		return 8 + U.Measure(self.caps, "GetStringHeight", 12) + 4 + U.Measure(self.value, "GetStringHeight", 18) + 3
			+ (self.line:GetText() ~= "" and U.Measure(self.line, "GetStringHeight", 12) or 0) + 10
	end
	function box:SetChosen(on)
		self.chosen = on and true or false
		if self.edges then self.edges.Color(Skin.RGB("gold", self.chosen and 0.6 or 0.07)) end
	end
	if onClick then
		box.button = CreateFrame("Button", nil, box)
		box.button:SetAllPoints()
		local hover = box.button:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
		box.button:SetScript("OnClick", function() Skin.Play("click") onClick(box) end)
	end
	return box
end

-- Boxes side by side made even: as wide as said (nil: as they are), their titles as tall as the tallest (else a title
-- on two lines lowers its value alone), all as tall as the one that needs most (least at least). That height.
function Skin.StatRow(boxes, width, least)
	local caps, height = 0, least or 0
	for _, box in ipairs(boxes) do
		box.caps:SetHeight(0)
		if width then box:SetWidth(width) end
		caps = math.max(caps, math.ceil(U.Measure(box.caps, "GetStringHeight", 12)))
	end
	for _, box in ipairs(boxes) do
		height = math.max(height, math.ceil(box:Need() + caps - U.Measure(box.caps, "GetStringHeight", 12)))
		box.caps:SetHeight(caps)
		box.caps:SetJustifyV("TOP")
	end
	for _, box in ipairs(boxes) do box:SetHeight(height) end
	return height
end

-- A small loading screen, the family's one rule: what waits for its data says so, never an empty page that looks
-- final. Its words with dots that come and go (Skin.Waiting), a short gold line going to and fro under them (a
-- ProgressLine wandering). loading:Start(words) shows it (words: what is on its way), loading:Stop() puts it away;
-- placed and sized by its owner (its width: the words' room), hidden at first.
function Skin.Loading(parent)
	local box = CreateFrame("Frame", nil, parent)
	box:SetSize(280, 44)
	box.text = Skin.Text(box, "GameTooltipText", "soft")
	box.text:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
	box.text:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
	box.text:SetJustifyH("CENTER")
	box.line = Skin.ProgressLine(box, 2)
	box.line:SetPoint("TOP", box.text, "BOTTOM", 0, -10)
	box.line:SetWidth(140)
	box:Hide()
	function box:Start(words)
		if self.words ~= words then Skin.Waiting(self.text, words) end
		self.words = words
		self.line:Wander(true)
		self:Show()
	end
	function box:Stop()
		if self.words then Skin.Waiting(self.text) end
		self.words = nil
		self.line:Wander(false)
		self:Hide()
	end
	return box
end

-- Cards ---------------------------------------------------------------------------------------------------------
-- A line of a card (Wanderer's card, a notice's choices): a glyph, its words, a key or a count at its right,
-- gold under the mouse. row:Set({ text, glyph, right, role, onClick, hint }) (nil: hidden).
Skin.CARD_ROW = 22
function Skin.CardRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(Skin.CARD_ROW)
	row:RegisterForClicks("LeftButtonUp")
	row.hover = row:CreateTexture(nil, "BACKGROUND")
	row.hover:SetAllPoints()
	-- (the family's one hover tint: white at Skin.HOVER, the game's own in its look; gold stays for what is chosen)
	Skin.HoverTint(row.hover)
	row.hover:Hide()
	row.glyph = Skin.Glyph(row, "chevron", 14)
	row.glyph:SetPoint("LEFT", row, "LEFT", 6, 0)
	-- (its right-hand mark: muted words, or a glyph when spec.rightGlyph names one: chevron, up, down)
	row.mark = Skin.Glyph(row, "chevron", 11)
	row.mark:SetPoint("RIGHT", row, "RIGHT", -8, 0)
	row.mark:Hide()
	row.right = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.right:SetPoint("RIGHT", row, "RIGHT", -8, 0)
	row.text = Skin.Text(row, "GameTooltipText", "soft")
	row.text:SetPoint("LEFT", row.glyph, "RIGHT", 8, 0)
	row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
	if row.text.SetWordWrap then row.text:SetWordWrap(false) end
	local function Paint(self, on)
		local c = COLORS[on and "gold" or (self.role or "soft")] or COLORS.soft
		self.text:SetTextColor(c[1], c[2], c[3])
		local g = COLORS[on and "gold" or (self.role == "warn" and "warn" or "label")]
		self.glyph:SetVertexColor(g[1], g[2], g[3])
		self.mark:SetVertexColor(g[1], g[2], g[3])
		self.hover:SetShown(on)
	end
	function row:Set(spec)
		self.spec = spec
		self:SetShown(spec ~= nil)
		if not spec then return end
		self.role = spec.heading and "muted" or spec.role
		-- (spec.heading: names the lines under it, never chosen)
		self:SetEnabled(not spec.heading)
		self.text:SetText(spec.text or "")
		self.right:SetText(spec.right or "")
		self.right:SetPoint("RIGHT", self, "RIGHT", spec.rightGlyph and -24 or -8, 0)
		self.mark:SetShown(spec.rightGlyph ~= nil)
		if spec.rightGlyph then Skin.SetGlyph(self.mark, spec.rightGlyph) end
		self.glyph:SetShown(spec.glyph ~= false)
		if spec.glyph then Skin.SetGlyph(self.glyph, spec.glyph) end
		Paint(self, false)
	end
	-- How wide it must be for its words to be whole.
	function row:Need()
		local spec = self.spec or {}
		local right = (spec.right or "") ~= "" and U.Measure(self.right, "GetStringWidth", 20) or 0
		return 28 + U.Measure(self.text, "GetStringWidth", 80) + 6 + right + (spec.rightGlyph and 24 or 8)
	end
	row:SetScript("OnEnter", function(self)
		Paint(self, true)
		Skin.ShowTip(self, Skin.WholeTip(self.text, self.spec and self.spec.hint, self))
	end)
	row:SetScript("OnLeave", function(self)
		Paint(self, false)
		Skin.HideTip(self)
	end)
	row:SetScript("OnClick", function(self)
		if not (self.spec and self.spec.onClick) then return end
		Skin.Play("click")
		self.spec.onClick(self)
	end)
	return row
end

-- A card made to close: in front of everything, closed by Escape (its name in the game's list), a click
-- anywhere else (not on its owner) or, card.followOwner set, its owner hidden (a list's window closed under it; a
-- toast's or a pin's card stays when they go). card.owner: what opened it.
function Skin.Closable(card, name)
	card:EnableMouse(true)
	card:SetClampedToScreen(true)
	card:SetScript("OnEvent", function(self)
		if self:IsMouseOver() or (self.owner and self.owner.IsMouseOver and self.owner:IsMouseOver()) then return end
		self:Hide()
	end)
	-- (its owner looked at ten times a second, only while it follows one)
	card:HookScript("OnUpdate", function(self, elapsed)
		if not (self.followOwner and self.owner) then return end
		self.ownerWait = (self.ownerWait or 0) - elapsed
		if self.ownerWait > 0 then return end
		self.ownerWait = 0.1
		if self.owner.IsVisible and not self.owner:IsVisible() then self:Hide() end
	end)
	card:HookScript("OnShow", function(self) pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN") end)
	card:HookScript("OnHide", function(self)
		self:UnregisterAllEvents()
		Skin.HideTip(self)
	end)
	if name and UISpecialFrames then table.insert(UISpecialFrames, name) end
	return card
end

-- A small card of choices beside what asked for it (owner; at the cursor when spec.atCursor): a title, its
-- rows ({ text, glyph, hint, onClick, role, right }: a click chooses and closes; run: onClick's other name, as
-- Skin.Card's rows had it), a muted line at its foot; followOwner: gone as soon as its owner is (a controller's menu).
-- One at a time; Skin.ActionCard(nil) closes it. spec.width (240): at least that wide, wider when its lines ask, up to
-- ACTION_MOST; longer still, the title takes a second line and a row is cut (whole under the mouse).
local actionCard
local ACTION_MOST = 360
function Skin.ActionCard(owner, spec)
	if not spec then
		if actionCard then actionCard:Hide() end
		return nil
	end
	if not actionCard then
		actionCard = Skin.CreateWindow("WandererActionCard", "DIALOG")
		Skin.PadWindow(actionCard)
		Skin.Closable(actionCard, "WandererActionCard")
		actionCard.title = Skin.Caps(actionCard, "", "kicker")
		actionCard.title:SetWordWrap(true)
		if actionCard.title.SetMaxLines then actionCard.title:SetMaxLines(2) end
		actionCard.foot = Skin.Text(actionCard, "GameTooltipTextSmall", "muted")
		actionCard.rows = {}
		-- (spec.followOwner: its owner gone, a list's window closed under a controller's menu, the card goes with it:
		-- Skin.Closable)
	end
	local card, m = actionCard, Skin.Margin() + 6
	-- (asked from elsewhere while it is open: opened anew, for the controller to come to it)
	if card:IsShown() and card.owner ~= owner then card:Hide() end
	card.owner, card.followOwner, card.ownerWait = owner, spec.followOwner and owner ~= nil or nil, 0.1
	-- (the game look writes its titles as they are, Skin.Caps)
	card.title:SetText(spec.title and (Skin.GameWindows() and spec.title or U.Upper(spec.title)) or "")
	card.title:SetWidth(0)
	card.title:ClearAllPoints()
	card.title:SetPoint("TOPLEFT", card, "TOPLEFT", m, -m)
	card.title:SetShown(spec.title ~= nil)
	local need = spec.title and math.ceil(U.Measure(card.title, "GetStringWidth", 100)) + m * 2 or 0
	for index, entry in ipairs(spec.rows or {}) do
		local row = card.rows[index] or Skin.CardRow(card)
		card.rows[index] = row
		local run = entry.onClick or entry.run
		row:Set({ text = entry.text, glyph = entry.glyph or entry.sign or false, hint = entry.hint, role = entry.role, right = entry.right, heading = entry.heading,
			onClick = function(self)
				card:Hide()
				if run then run(self) end
			end })
		need = math.max(need, math.ceil(row:Need()) + (m - 6) * 2)
	end
	local width = spec.width or 240
	width = math.max(width, math.min(need, math.floor(ACTION_MOST * math.max(1, Skin.TextScale()))))
	card:SetSize(width, 10)
	card.title:SetWidth(width - m * 2)
	local y = m + (spec.title and math.max(18, math.ceil(U.Measure(card.title, "GetStringHeight", 12)) + 6) or 0)
	for index = 1, #(spec.rows or {}) do
		local row = card.rows[index]
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", card, "TOPLEFT", m - 6, -y)
		row:SetPoint("RIGHT", card, "RIGHT", -(m - 6), 0)
		y = y + Skin.CARD_ROW
	end
	for index = #(spec.rows or {}) + 1, #card.rows do card.rows[index]:Set(nil) end
	card.foot:SetShown(spec.foot ~= nil)
	if spec.foot then
		card.foot:SetText(spec.foot)
		card.foot:SetWidth(width - m * 2)
		card.foot:ClearAllPoints()
		card.foot:SetPoint("TOPLEFT", card, "TOPLEFT", m, -(y + 6))
		y = y + 6 + U.Measure(card.foot, "GetStringHeight", 12)
	end
	card:SetSize(width, y + m)
	card:SetScale(Skin.FitScale(card))
	card:ClearAllPoints()
	local x, cy
	-- (opened from a controller: beside the button chosen)
	x, cy = Skin.CursorPoint()
	local scale = card:GetEffectiveScale() or 1
	if (spec.atCursor or not owner) and x and cy and scale > 0 then
		card:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 4, cy / scale - 4)
	elseif owner then
		card:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -8)
	end
	Skin.Get(card):Layout()
	card:Show()
	return card
end

-- A card of choices -------------------------------------------------------------------------------------------
-- A small window of choices beside what it is about (an item, a section, a set): its heading (a square when it
-- has one, a name, a line saying what it is now), big tiles (a sign, a word, a key 1 to 9; the one now in gold,
-- those that cannot be used dimmed), a quiet list (a gold button among them when there is a main thing to do), a
-- line of keys. Closed by a choice, Escape, a click elsewhere, or what it is about going away. Only words kept:
-- fine in a fight. (The Bags mark picker's card, made one piece of the kit.)
do
	local TILE_HEIGHT, TILE_GAP, TILE_ICON = 60, 6, 28
	-- (as wide as the words' size asks)
	local function TileWidth() return math.ceil(62 * math.max(1, Skin.TextScale())) end
	local ICON_SIZE, HEAD_HEIGHT, ROW_HEIGHT = 36, 32, 20

	-- A tile's look: chosen (what is now) in gold, else quiet; under the mouse, its edge warms; dimmed when it
	-- cannot be used.
	local function PaintTile(tile)
		local on, over, off = tile.on, U.Hovered(tile), tile.disabled
		local gold, soft = Skin.COLORS.gold, Skin.COLORS.soft
		if on then
			tile.ground:SetColorTexture(gold[1], gold[2], gold[3], Skin.CHOSEN)
			tile.edges.Color(gold[1], gold[2], gold[3], 0.85)
			tile.word:SetTextColor(gold[1], gold[2], gold[3])
		else
			tile.ground:SetColorTexture(1, 1, 1, 0.035)
			tile.edges.Color(gold[1], gold[2], gold[3], over and not off and 0.45 or 0.12)
			tile.word:SetTextColor(soft[1], soft[2], soft[3])
		end
		tile:SetAlpha(off and 0.35 or 1)
		if tile.shownSign then tile.shownSign:SetAlpha((on or (over and not off)) and 1 or 0.8) end
	end

	-- A tile's sign: { file, atlas, coords, size (a smaller picture, sitting on the glyphs' line), glyph (Wanderer's), bar
	-- (a line above the glyph: "to the top"), text (a number, drawn large like a count) }.
	local function SetSign(tile, sign)
		tile.sign:Hide()
		tile.glyph:Hide()
		tile.bar:Hide()
		tile.number:Hide()
		sign = sign or {}
		if sign.text then
			-- (a number, drawn as a count)
			tile.number:SetText(tostring(sign.text))
			tile.shownSign, tile.signY = tile.number, -12
		elseif sign.glyph then
			Skin.SetGlyph(tile.glyph, sign.glyph)
			tile.shownSign, tile.signY = tile.glyph, sign.bar and -17 or -15
			tile.bar:SetShown(sign.bar and true or false)
		else
			local texture = tile.sign
			texture:SetSize(sign.size or TILE_ICON, sign.size or TILE_ICON)
			texture:SetTexCoord(0, 1, 0, 1)
			if not (sign.atlas and texture.SetAtlas and pcall(texture.SetAtlas, texture, sign.atlas)) then
				texture:SetTexture(sign.file)
				if sign.coords then texture:SetTexCoord(unpack(sign.coords)) end
			end
			tile.shownSign, tile.signY = texture, sign.size and sign.size - 31 or -9
		end
		tile.shownSign:ClearAllPoints()
		tile.shownSign:SetPoint("TOP", tile, "TOP", 0, tile.signY)
		tile.shownSign:Show()
	end

	local function MakeTile(card, index)
		local tile = CreateFrame("Button", nil, card)
		tile:SetSize(TileWidth(), TILE_HEIGHT)
		tile.ground = tile:CreateTexture(nil, "BACKGROUND")
		tile.ground:SetAllPoints()
		tile.edges = Skin.Edges(tile, 1, 1, 1, 0.1)
		tile.sign = tile:CreateTexture(nil, "ARTWORK")
		tile.sign:SetSize(TILE_ICON, TILE_ICON)
		tile.glyph = Skin.Glyph(tile, "close", 16)
		tile.bar = tile:CreateTexture(nil, "ARTWORK")
		tile.bar:SetSize(12, 2)
		tile.bar:SetPoint("BOTTOM", tile.glyph, "TOP", 0, 1)
		local label = Skin.COLORS.label
		tile.bar:SetColorTexture(label[1], label[2], label[3], 1)
		tile.number = Skin.Text(tile, "GameFontNormalLarge", "gold")
		tile.number:Hide()
		tile.word = Skin.CreateText(tile, "GameTooltipTextSmall")
		tile.word:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 2, 8)
		tile.word:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -2, 8)
		tile.word:SetJustifyH("CENTER")
		if tile.word.SetWordWrap then tile.word:SetWordWrap(false) end
		-- (its key, small in a corner)
		tile.key = Skin.Text(tile, "GameTooltipTextSmall", "muted")
		tile.key:SetPoint("TOPLEFT", tile, "TOPLEFT", 4, -3)
		-- (only 1 to 9 are keys)
		tile.key:SetText(index <= 9 and tostring(index) or "")
		tile:SetScript("OnEnter", PaintTile)
		tile:SetScript("OnLeave", PaintTile)
		tile:SetScript("OnMouseDown", function(self)
			if self.shownSign and not self.disabled then self.shownSign:SetPoint("TOP", self, "TOP", 1, self.signY - 1) end
		end)
		tile:SetScript("OnMouseUp", function(self)
			if self.shownSign then self.shownSign:SetPoint("TOP", self, "TOP", 0, self.signY) end
		end)
		tile:SetScript("OnClick", function() card.Choose(index) end)
		Skin.Tooltip(tile, function(self)
			local spec = self.spec
			if not spec then return nil end
			local lines = { spec.label }
			if spec.tip then lines[2] = { spec.tip, Skin.RGB("text") } end
			return lines
		end, "ANCHOR_BOTTOM")
		return tile
	end

	-- A quiet line of the list: its words, a sign at its end (a chevron: more inside; a check: the one now), or a
	-- back arrow before them (the way out of a list inside the card); role: its words' color.
	local function MakeRow(card)
		local row = CreateFrame("Button", nil, card)
		row:SetHeight(ROW_HEIGHT)
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
		row.text = Skin.Text(row, "GameTooltipTextSmall", "label")
		row.text:SetWordWrap(false)
		row.lead = Skin.Glyph(row, "back", 10)
		row.lead:SetPoint("LEFT", row, "LEFT", 6, 0)
		row.sign = Skin.Glyph(row, "chevron", 10)
		row.sign:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		local function Color(self, over)
			local c = Skin.COLORS[(over or self.checked) and "gold" or (self.role or "label")]
			self.text:SetTextColor(c[1], c[2], c[3])
		end
		row:SetScript("OnEnter", function(self)
			Color(self, true)
			Skin.ShowTip(self, Skin.WholeTip(self.text, self.hint, self))
		end)
		row:SetScript("OnLeave", function(self)
			Color(self, false)
			Skin.HideTip(self)
		end)
		row:SetScript("OnClick", function(self)
			Skin.Play("click")
			if self.run then self.run(self) end
		end)
		function row:Fill(entry)
			self.run, self.checked, self.role, self.hint = entry.onClick or entry.run, entry.checked, entry.role, entry.hint
			self.text:ClearAllPoints()
			self.text:SetPoint("LEFT", self, "LEFT", entry.back and 22 or 8, 0)
			self.text:SetPoint("RIGHT", self, "RIGHT", -22, 0)
			self.text:SetText(entry.text)
			self.lead:SetShown(entry.back and true or false)
			local sign = entry.checked and "check" or entry.sign
			self.sign:SetShown(sign ~= nil)
			if sign then
				Skin.SetGlyph(self.sign, sign)
				local c = Skin.COLORS[entry.checked and "gold" or "label"]
				self.sign:SetVertexColor(c[1], c[2], c[3])
			end
			Color(self, false)
			self:Show()
		end
		return row
	end

	-- Keys while it is open: 1 to 9 choose a tile, Escape closes, every other key goes on to the game. Never in a
	-- fight (the game keeps the keys then): the mouse, and Escape through the game's own list of windows. (Also
	-- Wanderer's own card, Card.lua.)
	function Skin.CardKeys(card, on)
		on = on and not InCombatLockdown()
		if card.EnableKeyboard then pcall(card.EnableKeyboard, card, on and true or false) end
		if on and card.SetPropagateKeyboardInput then pcall(card.SetPropagateKeyboardInput, card, true) end
	end
	local Keys = Skin.CardKeys

	local function OnKey(card, key)
		-- (a key that could not be kept from the game does nothing here: never a spell and a choice at once)
		if InCombatLockdown() then return end
		-- (the card's own keys first: spec.onKey(key) true when it took it)
		if card.onKey and key ~= "ESCAPE" then
			local ok, took = pcall(card.onKey, key, card)
			if ok and took then
				if card.SetPropagateKeyboardInput then pcall(card.SetPropagateKeyboardInput, card, false) end
				return
			end
		end
		local index = tonumber(type(key) == "string" and (key:match("^NUMPAD(%d)$") or key) or "")
		local spec = index and card.specs[index]
		local take = key == "ESCAPE" or (spec ~= nil and not spec.disabled)
		if card.SetPropagateKeyboardInput then pcall(card.SetPropagateKeyboardInput, card, not take) end
		if key == "ESCAPE" then
			Skin.Play("close")
			card:Hide()
		elseif take then
			card.Choose(index)
		end
	end

	-- Beside its owner: on its right, or its left when the owner is on the right of the screen.
	local function Anchor(card, owner)
		card:ClearAllPoints()
		local x = owner.GetCenter and owner:GetCenter()
		local width = UIParent:GetWidth()
		local onRight = type(x) == "number" and type(width) == "number" and width > 0
			and x * owner:GetEffectiveScale() > width * UIParent:GetEffectiveScale() / 2
		if onRight then
			card:SetPoint("TOPRIGHT", owner, "TOPLEFT", -6, 4)
		else
			card:SetPoint("TOPLEFT", owner, "TOPRIGHT", 6, 4)
		end
	end

	-- Skin.Card(name, withIcon): a card (name: its frame's; withIcon: a square in its heading). Filled by card:Fill({ title, now, icon,
	-- quality, titleColor, body (a frame under the heading; under the tiles with bodyBelow) and bodyHeight, tiles = { { sign, label, tip, on,
	-- disabled, stay, run } }, perRow, minWidth, rows = { { text, onClick (run: its old name), hint, sign, checked, back,
	-- role, main } } (the names of Skin.ActionCard's rows), keys (a line, wrapped inside the card),
	-- note (words said under the rows whatever you play with, the controller's keys after them),
	-- onKey(key, card): its own keys (arrows, + and -...), true when taken, before 1 to 9 and Escape }),
	-- shown beside its owner (nil: at the mouse) by card:Present(owner). card.valid(): false when what it is about
	-- is gone (it closes); card.onHide(card) when it closes.
	function Skin.Card(name, withIcon)
		local card = Skin.CreateWindow(name, "DIALOG")
		Skin.PadWindow(card)
		card:EnableMouse(true)
		card:SetClampedToScreen(true)
		card.margin = Skin.Margin() + 8
		local m = card.margin
		card.withIcon = withIcon
		if withIcon then
			card.icon = Skin.Icon(card, ICON_SIZE)
			card.icon:SetPoint("TOPLEFT", card, "TOPLEFT", m, -m)
		end
		card.name = Skin.CreateText(card, "GameFontNormal")
		if withIcon then
			card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 10, -1)
		else
			card.name:SetPoint("TOPLEFT", card, "TOPLEFT", m, -m)
		end
		-- (two lines each at most, as wide as the card leaves them: card:Fill)
		card.now = Skin.Text(card, "GameTooltipTextSmall", "muted")
		card.now:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
		for _, text in ipairs({ card.name, card.now }) do
			text:SetWordWrap(true)
			if text.SetMaxLines then text:SetMaxLines(2) end
		end
		Skin.CloseButton(card)
		card.tiles, card.rows, card.specs = {}, {}, {}
		card.rule = Skin.Rule(card, false, 0.14)
		card.main = Skin.Button(card, "", function(self) if self.run then self.run() end end, "main")
		card.main:Hide()
		card.keys = Skin.Text(card, "GameTooltipTextSmall", "muted")
		card.keys:SetJustifyH("LEFT")
		if card.keys.SetWordWrap then card.keys:SetWordWrap(true) end
		function card.Choose(index)
			local spec = card.specs[index]
			if not spec or spec.disabled then return end
			Skin.Play("mark")
			if not spec.stay then card:Hide() end
			if spec.run then spec.run() end
		end
		card:SetScript("OnKeyDown", OnKey)
		-- Closed by a click anywhere else (its owner's own click opens or closes it), Escape, or its owner gone;
		-- a fight begins: its keys go back to the game.
		Skin.Closable(card, name)
		local elsewhere = card:GetScript("OnEvent")
		card:SetScript("OnEvent", function(self, event, ...)
			if event == "PLAYER_REGEN_DISABLED" then return Keys(self, false) end
			elsewhere(self, event, ...)
		end)
		card:SetScript("OnUpdate", function(self)
			if self.owner and (not self.owner:IsVisible() or (self.valid and not self.valid())) then self:Hide() end
		end)
		card:HookScript("OnShow", function(self)
			self:RegisterEvent("PLAYER_REGEN_DISABLED")
			Keys(self, true)
		end)
		card:HookScript("OnHide", function(self)
			Keys(self, false)
			self.owner, self.valid = nil, nil
			if self.onHide then self.onHide(self) end
		end)

		-- Its words, tiles and list drawn, and its size.
		function card:Fill(spec)
			local c = Skin.COLORS
			if self.icon then self.icon:Set(spec.icon, spec.quality) end
			self.name:SetText(spec.title or "")
			if spec.quality then
				Skin.Quality(self.name, spec.quality)
			else
				local color = c[spec.titleColor or "gold"] or c.gold
				self.name:SetTextColor(color[1], color[2], color[3])
			end
			self.now:SetText(spec.now or "")
			local perRow = spec.perRow or 5
			local columns = math.max(1, math.min(#(spec.tiles or {}), perRow))
			local width = math.max(columns * TileWidth() + (columns - 1) * TILE_GAP, spec.minWidth or 0)
			-- (the heading as tall as its words: a long name, a long line under it)
			local beside = self.icon and ICON_SIZE + 10 or 0
			self.name:SetWidth(width - beside - 18)
			self.now:SetWidth(width - beside)
			local heading = (self.icon and 1 or 0) + U.Measure(self.name, "GetStringHeight", 14)
				+ ((spec.now or "") ~= "" and 4 + U.Measure(self.now, "GetStringHeight", 12) or 0)
			local y = m + math.max(self.icon and ICON_SIZE or HEAD_HEIGHT, math.ceil(heading)) + 12
			-- (a block of its own under the heading, when it has one: placed by the card, drawn by its maker; under
			-- the tiles with spec.bodyBelow)
			if self.body and self.body ~= spec.body then self.body:Hide() end
			self.body = spec.body
			local function PlaceBody()
				spec.body:ClearAllPoints()
				spec.body:SetPoint("TOPLEFT", self, "TOPLEFT", m, -y)
				spec.body:Show()
				y = y + (spec.bodyHeight or spec.body:GetHeight() or 0) + 12
			end
			if spec.body and not spec.bodyBelow then PlaceBody() end
			-- The tiles, in rows of five.
			self.specs = spec.tiles or {}
			self.onKey = spec.onKey
			local count = #self.specs
			for index, tileSpec in ipairs(self.specs) do
				local tile = self.tiles[index] or MakeTile(self, index)
				self.tiles[index] = tile
				tile.spec, tile.on, tile.disabled = tileSpec, tileSpec.on and true or false, tileSpec.disabled and true or false
				SetSign(tile, tileSpec.sign)
				tile.word:SetText(tileSpec.label or "")
				-- (the number keys mean nothing on a controller)
				tile.key:SetShown(not U.UsingPad())
				tile:ClearAllPoints()
				local column, line = (index - 1) % perRow, math.floor((index - 1) / perRow)
				tile:SetWidth(TileWidth())
				tile:SetPoint("TOPLEFT", self, "TOPLEFT", m + column * (TileWidth() + TILE_GAP), -(y + line * (TILE_HEIGHT + TILE_GAP)))
				PaintTile(tile)
				tile:Show()
			end
			for index = count + 1, #self.tiles do self.tiles[index]:Hide() end
			local lines = math.ceil(count / perRow)
			y = y + lines * TILE_HEIGHT + math.max(0, lines - 1) * TILE_GAP
			if spec.body and spec.bodyBelow then
				y = y + (lines > 0 and 12 or 0)
				PlaceBody()
				y = y - 12
			end
			-- The list, under a rule.
			local entries = spec.rows or {}
			self.rule:SetShown(entries[1] ~= nil)
			self.main:Hide()
			local used = 0
			if entries[1] then
				self.rule:ClearAllPoints()
				self.rule:SetPoint("TOPLEFT", self, "TOPLEFT", m, -(y + 10))
				self.rule:SetWidth(width)
				y = y + 10 + 1 + 6
				for _, entry in ipairs(entries) do
					if entry.main then
						self.main:SetText(entry.text)
						self.main:Fit()
						local run = entry.onClick or entry.run
						self.main.run = function() self:Hide() if run then run() end end
						self.main:ClearAllPoints()
						self.main:SetPoint("TOPLEFT", self, "TOPLEFT", m, -(y + 8))
						self.main:Show()
						y = y + self.main:GetHeight() + 12
					else
						used = used + 1
						local row = self.rows[used] or MakeRow(self)
						self.rows[used] = row
						row:ClearAllPoints()
						row:SetPoint("TOPLEFT", self, "TOPLEFT", m, -y)
						row:SetWidth(width)
						row:Fill(entry)
						y = y + ROW_HEIGHT
					end
				end
			end
			for index = used + 1, #self.rows do self.rows[index]:Hide() end
			-- (the keys' line as wide as the card, as tall as its words: long in some languages, it wraps inside)
			-- (under the controller, its own keys instead of the keyboard's: choose and back)
			local keys = spec.keys
			if (keys or "") ~= "" and U.UsingPad() then keys = Skin.PadKeys({ { "PAD1", "CHOOSE" }, { "PAD2", "BACK" } }) or "" end
			if spec.note then
				keys = U.UsingPad() and (keys or Skin.PadKeys({ { "PAD1", "CHOOSE" }, { "PAD2", "BACK" } })) or ""
				keys = keys ~= "" and (spec.note .. "\n" .. keys) or spec.note
			end
			self.keys:SetText(keys or "")
			self.keys:SetWidth(width)
			self.keys:ClearAllPoints()
			self.keys:SetPoint("TOPLEFT", self, "TOPLEFT", m, -(y + 8))
			local keysHeight = (keys or "") ~= "" and U.Measure(self.keys, "GetStringHeight", 12) or 12
			self:SetSize(width + m * 2, y + 8 + keysHeight + m)
			Skin.Get(self):Layout()
		end

		-- Shown beside its owner (none: at the mouse; already shown: its keys taken again, in front).
		function card:Present(owner)
			self.owner = owner
			self:SetScale(Skin.FitScale(self))
			if owner then
				Anchor(self, owner)
			else
				local x, y
				x, y = Skin.CursorPoint()
				local scale = self:GetEffectiveScale()
				scale = type(scale) == "number" and scale > 0 and scale or 1
				self:ClearAllPoints()
				self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / scale - 24, (y or 0) / scale + 24)
			end
			if self:IsShown() then
				Keys(self, true)
				if self.Raise then self:Raise() end
			else
				Skin.Play("click")
				self:Show()
			end
		end
		return card
	end
end

-- Help --------------------------------------------------------------------------------------------------------
-- A small "Help" word in a window's corner (bottom left unless said): what can be done there, under the mouse.
-- corner "HEADING": a "?" at the heading's right, left of the window's cog (else its cross), for a window whose
-- foot is full (window.help).
-- Its words on the help card (Skin.ShowHelp), titled with the window's name (its heading's words); a hint
-- given later as words on the same link (a module's controller help) keeps that title.
local function HelpTitle(window)
	local frame = window
	for _ = 1, 4 do
		if not frame then break end
		local heading = frame.wandererHeading
		local words = heading and U.Clean(U.Safe(heading.GetText, heading))
		if type(words) == "string" and words ~= "" then return words end
		if type(frame.wandererTitle) == "string" and frame.wandererTitle ~= "" then return frame.wandererTitle end
		frame = frame.GetParent and frame:GetParent()
	end
	return nil
end
local function HelpLink(window, label, text, anchor)
	local help = Skin.CreateLink(window, label, nil, nil)
	help.wandererHelpTitle = function() return HelpTitle(window) end
	Skin.HelpTip(help, text, anchor, help.wandererHelpTitle)
	return help
end
function Skin.Help(window, text, corner)
	if corner == "HEADING" then
		local help = HelpLink(window, "?", text, "ANCHOR_BOTTOMLEFT")
		help.text:SetFontObject(Skin.FontFor("GameTooltipText"))
		help:SetSize(18, 18)
		-- (beside the cog, else beside the cross; the game's cross stands in its title bar: in the top corner then)
		local beside = window.cog or (window.closeButton and not window.closeButton.gameCross and window.closeButton)
		if not beside and window.closeButton then
			help:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -4)
		elseif beside then
			help:SetPoint("RIGHT", beside, "LEFT", -2, 0)
		else
			help:SetPoint("TOPRIGHT", window, "TOPRIGHT", -30, -6)
		end
		-- (over the game frame's edges in its look, drawn at level 500)
		help:SetFrameLevel(window.gameArt and math.max(515, window:GetFrameLevel() + 5) or window:GetFrameLevel() + 5)
		-- (in the heading: reachable, never where the controller starts; its words only when chosen on purpose)
		help.padHeading = true
		window.help = help
		return help
	end
	corner = corner or "BOTTOMLEFT"
	-- (above the link, over the window: toward its middle)
	local help = HelpLink(window, ns.L.HELP, text, corner == "BOTTOMLEFT" and "ANCHOR_TOPLEFT" or "ANCHOR_TOPRIGHT")
	help:SetPoint(corner, window, corner, corner == "BOTTOMLEFT" and Skin.Margin() + 2 or -(Skin.Margin() + 2), Skin.Margin() - 2)
	return help
end
-- (the "HEADING" corner is there: modules ask before using it)
Skin.HELP_HEADING = true

-- A row's quiet "⋯" button (three dots, gold under the mouse), seen while the mouse is on the row: what its
-- right click does, for those who do not know it. It stands in its own column at the row's right end, or left
-- of a piece there (before): Skin.ROW_MORE wide, which the row keeps free for it. (The fourth argument is not used.)
-- opts: { manual (its owner shows and hides it: a row chosen keeps it), below (its tooltip under it), tip (other
-- words for its tooltip), tipPad (its words under a controller; else tip) }: a "⋯" that is not on a row says its own.
Skin.ROW_MORE = 26
local MORE_SIZE, MORE_DOTS = 20, { -6, 0, 6 }
function Skin.RowMore(row, onClick, before, _, opts)
	opts = opts or {}
	local more = CreateFrame("Button", nil, row)
	more:SetSize(MORE_SIZE, MORE_SIZE)
	more:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	more.dots = {}
	for index, x in ipairs(MORE_DOTS) do
		local dot = Skin.Glyph(more, "dot", 10)
		dot:SetPoint("CENTER", more, "CENTER", x, 0)
		more.dots[index] = dot
	end
	local function Tint(role)
		for _, dot in ipairs(more.dots) do dot:SetVertexColor(Skin.RGB(role)) end
	end
	Tint("label")
	if before then more:SetPoint("RIGHT", before, "LEFT", -4, 0) else more:SetPoint("RIGHT", row, "RIGHT", -3, 0) end
	more:SetFrameLevel(row:GetFrameLevel() + 2)
	more:Hide()
	local function Hover()
		if not opts.manual then more:SetShown(U.Hovered(row) or U.Hovered(more)) end
	end
	more:SetScript("OnEnter", function(self)
		Tint("gold")
		local pad = U.UsingPad()
		local words = pad and (opts.tipPad or opts.tip or ns.L.ROW_MORE_PAD) or opts.tip or ns.L.ROW_MORE
		Skin.ShowTip(self, words, opts.below and "ANCHOR_BOTTOM" or "ANCHOR_RIGHT")
	end)
	more:SetScript("OnLeave", function()
		Tint("label")
		Skin.HideTip(more, true)
		Hover()
	end)
	more:SetScript("OnClick", function()
		Skin.Play("click")
		onClick(row)
	end)
	row:HookScript("OnEnter", Hover)
	row:HookScript("OnLeave", Hover)
	return more
end

-- Parchment -----------------------------------------------------------------------------------------------------
-- An optional look for the conversation scene and the reading window only (every other window keeps the dark
-- look): Wanderer's own warm paper grain (Media/Parchment), softened so it is never a bright sheet, darker
-- toward its sides, a thin ink border. plain: a button on that paper (a light tint and an ink edge, no grain).
-- Skin.Parchment(window, on, plain) shows or hides it; Skin.INK are the ink colors to write on it, by the roles
-- of Skin.COLORS, and Skin.Ink(text, role, paper) colors a text for either ground.
local PARCHMENT_FILE = "Interface/AddOns/Wanderer/Media/Parchment"
local PARCHMENT_TILE = 384 -- pixels one copy of the grain covers
local PARCHMENT_TINT = { 0.92, 0.88, 0.82 }
local SHADE = { 0.24, 0.15, 0.06 } -- the darker sides
local INK_EDGE = { 0.28, 0.18, 0.08 }

Skin.INK = {
	gold = { 0.36, 0.17, 0.02 }, kicker = { 0.32, 0.22, 0.08 }, label = { 0.33, 0.24, 0.12 }, text = { 0.2, 0.13, 0.07 },
	soft = { 0.28, 0.2, 0.11 }, muted = { 0.36, 0.29, 0.2 }, good = { 0.05, 0.3, 0.07 }, bad = { 0.5, 0.1, 0.06 },
	warn = { 0.4, 0.2, 0.02 }, blue = { 0.1, 0.24, 0.46 },
	title = { 0.22, 0.14, 0.07 }, objective = { 0.3, 0.22, 0.12 }, done = { 0.38, 0.31, 0.22 },
}

-- A role's color on either ground: r, g, b.
function Skin.InkColor(role, paper)
	local c = (paper and Skin.INK or COLORS)[role] or (paper and Skin.INK.text or COLORS.text)
	return c[1], c[2], c[3]
end

-- A text in a role's color; on paper without the dark shadow (ink has none).
function Skin.Ink(text, role, paper)
	text:SetTextColor(Skin.InkColor(role, paper))
	if paper then text:SetShadowColor(0, 0, 0, 0) else text:SetShadowColor(0, 0, 0, 0.9) end
end

-- A band darkening one side, fading inward.
local function Shade(window, side, size, alpha)
	local band = window:CreateTexture(nil, "BACKGROUND", nil, -7)
	local across = side == "TOP" or side == "BOTTOM"
	if across then
		band:SetPoint(side .. "LEFT")
		band:SetPoint(side .. "RIGHT")
		band:SetHeight(size)
	else
		band:SetPoint("TOP" .. side)
		band:SetPoint("BOTTOM" .. side)
		band:SetWidth(size)
	end
	local dark, clear = CreateColor(SHADE[1], SHADE[2], SHADE[3], alpha), CreateColor(SHADE[1], SHADE[2], SHADE[3], 0)
	band:SetColorTexture(1, 1, 1, 1)
	-- (a gradient goes from its minimum, left or bottom, to its maximum)
	local darkFirst = side == "BOTTOM" or side == "LEFT"
	band:SetGradient(across and "VERTICAL" or "HORIZONTAL", darkFirst and dark or clear, darkFirst and clear or dark)
	return band
end

local function ParchmentLayers(window, plain)
	local layers = window.wandererParchment
	if layers then return layers end
	layers = { pieces = {} }
	local function Add(piece) layers.pieces[#layers.pieces + 1] = piece return piece end
	if plain then
		local fill = Add(window:CreateTexture(nil, "BACKGROUND", nil, -8))
		fill:SetAllPoints()
		fill:SetColorTexture(0.32, 0.2, 0.08, 0.1)
		layers.edges = Skin.Edges(window, INK_EDGE[1], INK_EDGE[2], INK_EDGE[3], 0.45)
	else
		local paper = Add(window:CreateTexture(nil, "BACKGROUND", nil, -8))
		paper:SetAllPoints()
		paper:SetTexture(PARCHMENT_FILE, "REPEAT", "REPEAT")
		paper:SetVertexColor(PARCHMENT_TINT[1], PARCHMENT_TINT[2], PARCHMENT_TINT[3])
		layers.paper = paper
		for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
			-- (a wide faint band and a narrow one: a soft curve, never a bevel)
			Add(Shade(window, side, 44, 0.16))
			Add(Shade(window, side, 12, 0.2))
		end
		layers.edges = Skin.Edges(window, INK_EDGE[1], INK_EDGE[2], INK_EDGE[3], 0.7)
		-- The grain repeats at its own size, whatever the window's.
		local function Tile()
			local width, height = window:GetWidth() or 0, window:GetHeight() or 0
			if width > 0 and height > 0 then paper:SetTexCoord(0, width / PARCHMENT_TILE, 0, height / PARCHMENT_TILE) end
		end
		window:HookScript("OnSizeChanged", Tile)
		layers.Tile = Tile
	end
	for _, edge in ipairs(layers.edges) do layers.pieces[#layers.pieces + 1] = edge end
	window.wandererParchment = layers
	return layers
end

function Skin.Parchment(window, on, plain)
	local layers = on and ParchmentLayers(window, plain) or window.wandererParchment
	if layers then
		for _, piece in ipairs(layers.pieces) do piece:SetShown(on and true or false) end
		if on and layers.Tile then layers.Tile() end
	end
	local skin = Skin.Get(window)
	if skin then skin:SetParchment(on) end
	return layers
end
