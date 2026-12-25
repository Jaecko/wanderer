local _, ns = ...

-- The one rendering engine of every Wanderer window: the mouseover label and the
-- game tooltips. It draws the background and border of the chosen style, puts
-- a badge on the top edge (icon or marker), colors and animates the highlights. Windows only say what to show.
--
-- A style is drawn in one of three ways ("kind"):
--   game     the game's own tooltip frame (its NineSlice)
--   texture  a frame made of the game's classic textures (backdrop)
--   lines    Wanderer's thin lines, cut around the badges

local Skin = {}
ns.Skin = Skin

local BORDER, HIGHLIGHT_BORDER, ALERT_BORDER = 1, 2, 3
local BADGE_SIZE = 26
local BADGE_GAP = 6 -- transparent space between a badge and the cut border

local U = ns.Util

-- The windows' look ---------------------------------------------------------------
-- "game" (a choice): Wanderer's windows made of the game's own parts (its frames, title bar, cross, buttons...), each
-- inherited from the game's own template so that it is the game's to the pixel (Forever's own variants
-- included); "wanderer" (the default): Wanderer's drawing. Read once: the windows are built once, a change shows after a
-- /reload. A part whose template the game no longer has is drawn Wanderer's way, never an error.
local lookRead
function Skin.GameLook()
	if lookRead ~= nil then return lookRead end
	local label = ns.db and ns.db.label
	if not label then return false end -- (before the settings are read: the default, not kept)
	lookRead = label.windowLook == "game"
	-- (the game's colors for the words, once its windows are there: Kit.lua)
	if Skin.UsePalette then Skin.UsePalette(lookRead and Skin.HasTemplate("DefaultPanelTemplate"), label.style ~= "wanderer") end
	return lookRead
end
local templates, atlases = {}, {}
function Skin.ForgetLook() -- (tests)
	lookRead = nil
	wipe(templates)
	wipe(atlases)
	if Skin.UsePalette then Skin.UsePalette(false) end
end

function Skin.HasTemplate(name)
	if templates[name] == nil then
		local util = rawget(_G, "C_XMLUtil")
		local info = util and util.GetTemplateInfo and U.Safe(util.GetTemplateInfo, name)
		templates[name] = info ~= nil and info ~= false
	end
	return templates[name]
end

-- A part of the game's, when the game look is chosen and the game has its template.
function Skin.Game(template)
	return Skin.GameLook() and Skin.HasTemplate(template)
end

-- One of the game's pictures (an atlas) on a texture, when the game look is chosen and the game has it (true then);
-- false and nothing done otherwise, the caller drawing Wanderer's way. useSize: the picture's own size.
function Skin.GameAtlas(texture, atlas, useSize)
	if not (texture and Skin.GameLook()) then return false end
	if atlases[atlas] == nil then
		local lib = rawget(_G, "C_Texture")
		local info = lib and lib.GetAtlasInfo and U.Safe(lib.GetAtlasInfo, atlas)
		atlases[atlas] = info ~= nil and info ~= false
	end
	if not atlases[atlas] then return false end
	texture:SetAtlas(atlas, useSize and true or false)
	return true
end

-- Styles ------------------------------------------------------------------------

ns.STYLES = { "wanderer", "blizzard", "classic", "royal", "minimal", "frame", "parchment" }
local STYLES = {
	-- Wanderer's own (2.0): deep blue-green, a thin line. The words take its colors too (Skin.UsePalette).
	wanderer = { kind = "lines", bg = { 0.027, 0.098, 0.106 }, border = { 0.25, 0.44, 0.43, 1 } },
	-- The game's own tooltip frame (silver border, night-blue background).
	-- (flat, flatEdge: its ground and edge when drawn flat, on the game's own windows, GameSkins.lua)
	blizzard = { kind = "game", flatEdge = { 0.55, 0.56, 0.62, 1 } },
	-- The tooltip of the original game (vanilla).
	classic = {
		kind = "texture", bg = { 0.06, 0.06, 0.14 }, border = { 1, 1, 1, 1 }, flatEdge = { 0.55, 0.56, 0.62, 1 },
		backdrop = {
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		},
	},
	-- The golden border of the game's dialog windows, on a dark background.
	royal = {
		kind = "texture", bg = { 1, 1, 1 }, border = { 1, 1, 1, 1 }, flat = { 0.05, 0.045, 0.04 }, flatEdge = { 0.79, 0.64, 0.15, 1 },
		backdrop = {
			bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
			tile = true, tileSize = 32, edgeSize = 20,
			insets = { left = 5, right = 5, top = 5, bottom = 5 },
		},
	},
	minimal = { kind = "lines", bg = { 0, 0, 0 }, border = { 1, 1, 1, 0.85 } },
	frame = { kind = "lines", bg = { 0.05, 0.05, 0.07 }, border = { 0.45, 0.45, 0.5, 1 } },
	-- (windows on it take a darker ground, windowBg: their hints, rows and chosen lines keep their contrast)
	parchment = { kind = "lines", bg = { 0.2, 0.14, 0.07 }, windowBg = { 0.13, 0.09, 0.045 }, border = { 0.7, 0.55, 0.28, 1 } },
}

-- Highlights, each enabled by a setting { section, key }. "quality" takes the
-- color given by the caller (item rarity).
local HIGHLIGHTS = {
	threat = { color = { 1, 0.12, 0.12 }, pulse = 12, option = { "label", "threatAlert" }, border = ALERT_BORDER, alert = true },
	turnin = { color = { 1, 0.82, 0.1 }, pulse = 3, option = { "label", "highlightQuest" }, border = HIGHLIGHT_BORDER },
	giver = { color = { 1, 0.82, 0.1 }, option = { "label", "highlightQuest" }, border = HIGHLIGHT_BORDER },
	action = { color = { 1, 0.78, 0.2 }, pulse = 4, option = { "label", "highlight" }, border = HIGHLIGHT_BORDER },
	objective = { color = { 1, 0.95, 0.35 }, option = { "label", "highlightQuest" }, border = HIGHLIGHT_BORDER },
	interact = { color = { 0.55, 0.82, 1 }, pulse = 3, option = { "label", "highlight" }, border = HIGHLIGHT_BORDER },
	party = { color = { 0.3, 1, 0.4 }, option = { "label", "highlightRelations" }, border = HIGHLIGHT_BORDER },
	guild = { color = { 0.25, 0.65, 1 }, option = { "label", "highlightRelations" }, border = HIGHLIGHT_BORDER },
	friend = { color = { 0.8, 0.5, 1 }, option = { "label", "highlightRelations" }, border = HIGHLIGHT_BORDER },
	boss = { color = { 1, 0.3, 0.9 }, pulse = 2, option = { "label", "highlightRank" }, border = ALERT_BORDER },
	rare = { color = { 0.85, 0.9, 1 }, option = { "label", "highlightRank" }, border = HIGHLIGHT_BORDER },
	elite = { color = { 1, 0.72, 0.15 }, option = { "label", "highlightRank" }, border = HIGHLIGHT_BORDER },
	quality = { option = { "tooltips", "quality" }, border = HIGHLIGHT_BORDER },
}
Skin.HIGHLIGHTS = HIGHLIGHTS

local function CurrentStyle()
	return STYLES[ns.db.label.style] or STYLES.wanderer
end

-- Default colors of the game's tooltips.
local function GameColors()
	local bg, border = TOOLTIP_DEFAULT_BACKGROUND_COLOR, TOOLTIP_DEFAULT_COLOR
	local br, bgc, bb = 0.03, 0.03, 0.08
	if bg and bg.GetRGB then br, bgc, bb = bg:GetRGB() end
	local r, g, b = 1, 1, 1
	if border and border.GetRGB then r, g, b = border:GetRGB() end
	return { br, bgc, bb }, { r, g, b, 1 }
end

-- Background color, opacity and resting border of a style (the chosen one by
-- default). opacity: 0-100, the chosen one by default.
function Skin.GetColors(style, opacity)
	style = style or CurrentStyle()
	opacity = (opacity or ns.db.label.bgOpacity) / 100
	if style.kind == "game" then
		local bg, border = GameColors()
		return bg, opacity, border
	end
	return style.bg, opacity, style.border
end

-- The least opacity of a tooltip, whatever the one chosen: it shows over windows, their words under its own.
Skin.TOOLTIP_MIN_OPACITY = 0.92
-- The least opacity of every window of Wanderer and its modules (bags, reminders, quests, the auction
-- house, the scenes, the cards...): their lines stay clear over the world, whatever the opacity chosen,
-- which the label alone follows (and its previews, and the marks over the world).
Skin.WINDOW_MIN_OPACITY = 0.9

-- A window's ground and edge drawn flat (the game's own windows in Wanderer's colors, GameSkins.lua): the chosen
-- style's window ground at a window's opacity, and its edge. Gives r, g, b, alpha, then the edge's r, g, b, a.
function Skin.WindowColors()
	local style = CurrentStyle()
	local bg, opacity, border = Skin.GetColors(style)
	bg = style.windowBg or style.flat or bg
	local edge = style.flatEdge or border
	opacity = math.max(opacity, Skin.WINDOW_MIN_OPACITY)
	return bg[1], bg[2], bg[3], opacity, edge[1], edge[2], edge[3], edge[4] or 1
end

-- Shared metrics: every window uses the same margins, scale and fonts.
local GAME_MARGIN = 10 -- inner margin of the game's tooltips

-- Extra inner spacing added by Wanderer to the game's own margin.
function Skin.Padding()
	return math.floor((ns.db.label.padding or 8) / 2)
end

-- Total inner margin of a Wanderer window (the game's margin + Wanderer's spacing),
-- and the room always kept at the top for the badge.
-- (padding: another one than the chosen one, a theme's own)
function Skin.Margin(padding)
	return GAME_MARGIN + (padding and math.floor(padding / 2) or Skin.Padding())
end
Skin.TOP_ROOM = BADGE_SIZE / 2

function Skin.Scale()
	return ns.db.label.scale or 1
end

-- The scale of a WINDOW (never of a piece laid on the screen): Wanderer's, times the size chosen for the windows
-- (label.windowScale). Windows get it through Skin.FitScale, which keeps them inside the screen.
function Skin.WindowScale()
	local chosen = tonumber(ns.db.label.windowScale) or 1
	return Skin.Scale() * math.max(1, math.min(1.6, chosen))
end

-- Fonts of the game's tooltips, also used by the label: changing them changes
-- every window at once.
Skin.FONT_OBJECTS = { "GameTooltipHeaderText", "GameTooltipText", "GameTooltipTextSmall" }
-- Wanderer's own font objects, one per step of the ladder (xs 10, s 12, m 14, l 16, xl 20 at the game's
-- sizes), made from the game's and set again with the font chosen: every window's words go through them.
Skin.FONT = { xs = "WandererFontXS", s = "WandererFontS", m = "WandererFontM", l = "WandererFontL", xl = "WandererFontXL" }
local FONT_SOURCES = { xs = "GameTooltipTextSmall", s = "GameTooltipText", m = "GameTooltipHeaderText", l = "GameFontNormalLarge", xl = "GameFontNormalHuge" }
-- The game's font objects the windows used to name, each to its step.
local FONT_STEPS = {
	GameTooltipTextSmall = "xs", GameFontNormalSmall = "xs", GameFontHighlightSmall = "xs", GameFontDisableSmall = "xs",
	GameTooltipText = "s", GameFontNormal = "s", GameFontHighlight = "s", ChatFontNormal = "s", GameFontDisable = "s",
	GameTooltipHeaderText = "m", GameFontNormalMed2 = "m",
	GameFontNormalLarge = "l", GameFontHighlightLarge = "l",
	GameFontNormalHuge = "xl", GameFontHighlightHuge = "xl",
}
local fontsMade = false
local function MakeFonts()
	if fontsMade or not CreateFont then return end
	fontsMade = true
	for key, name in pairs(Skin.FONT) do
		if not _G[name] then
			local object = CreateFont(name)
			local source = _G[FONT_SOURCES[key]]
			if source and object.CopyFontObject then object:CopyFontObject(source) end
		end
	end
end
-- The font object to draw a text with: Wanderer's own for a game name it knows, else the one named.
function Skin.FontFor(template)
	MakeFonts()
	local step = FONT_STEPS[template]
	return step and _G[Skin.FONT[step]] or template
end
-- The height of a line of words (a text, or a font object): its size and a little air, for rows that must hold
-- a line at any size of words.
function Skin.LineHeight(text)
	local object = type(text) == "string" and _G[text] or text
	local size
	if type(object) == "table" and object.GetFont then
		local ok, _, got = pcall(object.GetFont, object)
		size = ok and tonumber(got) or nil
	end
	return math.ceil((size or 11) + 3)
end
ns.FONTS = {
	{ key = "default" },
	{ key = "friz", path = "Fonts\\FRIZQT__.TTF" },
	{ key = "morpheus", path = "Fonts\\MORPHEUS.TTF" },
	{ key = "skurri", path = "Fonts\\SKURRI.TTF" },
	{ key = "arialn", path = "Fonts\\ARIALN.TTF" },
}
local originalFonts = {}

local function Original(name)
	local object = _G[name]
	if not (object and object.GetFont) then return end
	originalFonts[name] = originalFonts[name] or { object:GetFont() }
	return object, originalFonts[name]
end

-- File of a font of ns.FONTS, nil for "default" (each object keeps its own).
local function ChosenPath(key)
	for _, font in ipairs(ns.FONTS) do
		if font.key == key then return font.path end
	end
end
Skin.ChosenPath = ChosenPath

-- File of a font of ns.FONTS ("default": the game's own tooltip font).
function Skin.FontPath(key)
	local path = ChosenPath(key)
	if path then return path end
	local _, original = Original("GameTooltipText")
	return original and original[1]
end

-- The size chosen for the words of the windows (0.9 to 1.6).
function Skin.TextScale() return ns.db and ns.db.label and tonumber(ns.db.label.textScale) or 1 end

function Skin.ApplyFont()
	local path = ChosenPath(ns.db.label.font)
	for _, name in ipairs(Skin.FONT_OBJECTS) do
		local object, original = Original(name)
		if original and original[1] then object:SetFont(path or original[1], original[2], original[3]) end
	end
	-- Wanderer's own objects: the font chosen, at the game's sizes times the size chosen for the windows.
	MakeFonts()
	local scale = Skin.TextScale()
	if Skin.SizeRows then Skin.SizeRows() end
	for key, name in pairs(Skin.FONT) do
		local object = _G[name]
		local _, original = Original(FONT_SOURCES[key])
		if object and original and original[1] then object:SetFont(path or original[1], original[2] * scale, original[3]) end
	end
end

-- Skin of one window ----------------------------------------------------------------

local SkinMixin = {}
SkinMixin.__index = SkinMixin
local byOwner = setmetatable({}, { __mode = "k" })

-- The skin drawing a given window.
function Skin.Get(owner)
	return byOwner[owner]
end

function Skin.Attach(owner)
	-- A window never gets two skins drawing over each other.
	if byOwner[owner] then return byOwner[owner] end
	-- nineSlice: the game's own frame of the window (tooltips, label template).
	local s = setmetatable({ owner = owner, nineSlice = owner.NineSlice, active = true }, SkinMixin)
	s.background = owner:CreateTexture(nil, "BACKGROUND", nil, -7)
	s.background:SetAllPoints()
	s.lines = {}
	for _, key in ipairs({ "topLeft", "topRight", "left", "right", "bottomLeft" }) do
		s.lines[key] = owner:CreateTexture(nil, "BORDER")
	end
	s.lines.left:SetPoint("TOPLEFT")
	s.lines.left:SetPoint("BOTTOMLEFT")
	s.lines.right:SetPoint("TOPRIGHT")
	s.lines.right:SetPoint("BOTTOMRIGHT")
	s.lines.bottomLeft:SetPoint("BOTTOMLEFT")
	s.lines.bottomLeft:SetPoint("BOTTOMRIGHT")
	-- Frame of game textures, drawn under the window's content.
	local ok, art = pcall(CreateFrame, "Frame", nil, owner, "BackdropTemplate")
	if ok and art and art.SetBackdrop then
		s.art = art
		art:SetAllPoints()
		art:SetFrameLevel(math.max((owner:GetFrameLevel() or 1) - 1, 0))
		art:Hide()
	end
	-- Top badge: an icon (framed, cropped like the game's buttons) or a marker.
	s.badgeFrame = owner:CreateTexture(nil, "OVERLAY", nil, 6)
	s.badgeFrame:SetSize(BADGE_SIZE + 2, BADGE_SIZE + 2)
	s.badgeFrame:SetPoint("CENTER", owner, "TOP", 0, 0)
	s.badgeFrame:Hide()
	s.badge = owner:CreateTexture(nil, "OVERLAY", nil, 7)
	s.badge:SetSize(BADGE_SIZE, BADGE_SIZE)
	s.badge:SetPoint("CENTER", owner, "TOP", 0, 0)
	s.badge:Hide()
	s:SetBorderSize(BORDER)
	s:Layout()
	-- Every time the window shows, the style is applied again.
	owner:HookScript("OnShow", function() s:ApplyStyle() end)
	byOwner[owner] = s
	return s
end

-- A window that opens and closes with the game's own sounds (SOUNDKIT names),
-- like the game's windows. window.quiet: this time, silently (it opened by
-- itself: a message, a notice).
function Skin.Sounds(window, open, close)
	window.wandererSounds = true -- (its cross then plays no second sound)
	window:HookScript("OnShow", function(self) if not self.quiet then U.PlaySound(open) end end)
	window:HookScript("OnHide", function(self)
		if not self.quiet then U.PlaySound(close) end
		self.quiet = nil
	end)
end

-- The lines of a sample label (the live preview and the style cards):
-- locale key, size, color (new: with Wanderer's own style).
Skin.SAMPLE_LINES = {
	{ "THEME_SAMPLE_NAME", 14, 1, 0.82, 0, new = { 0.98, 0.62, 0.3 } },
	{ "THEME_SAMPLE_ROLE", 12, 0.82, 0.75, 0.56, new = { 0.62, 0.78, 0.73 } },
	{ "THEME_SAMPLE_DETAIL", 11, 0.8, 0.8, 0.8 },
}

-- The game's color picker: onPick(r, g, b) while choosing, the color before on Cancel.
function Skin.PickColor(r, g, b, onPick)
	local picker = rawget(_G, "ColorPickerFrame") -- (the game's, filled in below for older games)
	if not picker then return end
	local function Current() return picker:GetColorRGB() end
	if picker.SetupColorPickerAndShow then
		picker:SetupColorPickerAndShow({ r = r, g = g, b = b, hasOpacity = false,
			swatchFunc = function() onPick(Current()) end,
			cancelFunc = function() onPick(r, g, b) end })
		return
	end
	picker.func = function() onPick(Current()) end
	picker.cancelFunc = function() onPick(r, g, b) end
	picker.hasOpacity, picker.previousValues = false, { r, g, b }
	picker:SetColorRGB(r, g, b)
	picker:Hide()
	picker:Show()
end

-- The small golden heading over a window ("REMINDERS"), placed by its owner.
function Skin.CreateKicker(parent, text)
	local kicker = Skin.CreateText(parent, "GameTooltipTextSmall", Skin.RGB("kicker"))
	if text then kicker:SetText(U.Upper(text)) end
	return kicker
end

-- The windows that keep their place (the bags, the reminders, the quests, the auction house...) never
-- cover each other: they hold to each other like magnets. Let go near another one (or over it), a window
-- comes against its nearest side, lined up with it when they almost are. Opened (or grown) over another,
-- the smaller one steps beside the larger, for this time only. Let go with Shift: placed freely, where
-- it is, over another if you wish (never moved then). The one clicked comes on top of the others.
local placed = {}
local STEP = 4 -- between two windows held together

-- What moved the windows, kept in the saved data (WandererDB.windowTrace, the last 80 lines) to be read outside the
-- game when a window goes astray: each drag, each push, with the window's anchors.
local function Anchors(window)
	local parts = {}
	for index = 1, (window.GetNumPoints and window:GetNumPoints() or 0) do
		local point, to, toPoint, x, y = window:GetPoint(index)
		local name = to and (to.GetName and to:GetName() or tostring(to)) or "nil"
		parts[#parts + 1] = ("%s>%s.%s %.0f,%.0f"):format(tostring(point), tostring(name), tostring(toPoint), x or 0, y or 0)
	end
	local left, bottom = window:GetLeft(), window:GetBottom()
	return table.concat(parts, " ; ") .. (" @%.0f,%.0f s%.2f"):format(left or -1, bottom or -1, window:GetEffectiveScale() or 0)
end
local function WindowTrace(window, what)
	if type(WandererDB) ~= "table" then return end
	local trace = type(WandererDB.windowTrace) == "table" and WandererDB.windowTrace or {}
	WandererDB.windowTrace = trace
	local ok, line = pcall(Anchors, window)
	trace[#trace + 1] = (date and date("%H:%M:%S ") or "") .. tostring(window.GetName and window:GetName() or window.wandererSave or "?") .. " " .. what .. " " .. (ok and line or "?")
	while #trace > 80 do table.remove(trace, 1) end
end
ns.WindowTrace = WindowTrace
local PULL = 24 -- how near a side pulls

-- A window on the screen (its scale applied): left, bottom, right, top; nil when not placed yet.
local function Box(window)
	local left, bottom, width, height = window:GetRect()
	if not (left and width and width > 1 and height > 1) then return nil end
	local scale = window:GetEffectiveScale()
	return { left * scale, bottom * scale, (left + width) * scale, (bottom + height) * scale }
end

local function Covers(a, b, margin)
	margin = margin or 0
	return a[1] - margin < b[3] and b[1] < a[3] + margin and a[2] - margin < b[4] and b[2] < a[4] + margin
end

local function Screen()
	local scale = UIParent:GetEffectiveScale()
	return UIParent:GetWidth() * scale, UIParent:GetHeight() * scale
end

-- Placed freely by you (Shift): never moved.
local function Free(window)
	local saved = window.wandererSave and ns.root and ns.Spots()[window.wandererSave]
	return type(saved) == "table" and saved[4] == true
end

-- A spot (left, bottom, right, top) on the screen and over no other window shown.
local function Fits(window, spot)
	local width, height = Screen()
	if spot[1] < 0 or spot[2] < 0 or spot[3] > width or spot[4] > height then return false end
	for _, another in ipairs(placed) do
		if another ~= window and another:IsShown() then
			local seen = Box(another)
			if seen and Covers(spot, seen) then return false end
		end
	end
	return true
end

-- Its top left corner put there (on the screen's scale), as the game keeps it (from the screen's top left).
local function MoveTo(window, left, top)
	local scale = window:GetEffectiveScale()
	local _, height = Screen()
	WindowTrace(window, "pushed from")
	window:ClearAllPoints()
	window:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left / scale, (top - height) / scale)
	WindowTrace(window, "pushed to")
end

-- The places against another window (its box), the nearest first: { left, top, how far }. Lined up with
-- it (top with top, left with left) when they almost are.
local function Sides(box, other)
	local width, height = box[3] - box[1], box[4] - box[2]
	local top, left = box[4], box[1]
	if math.abs(top - other[4]) <= PULL then top = other[4] end
	if math.abs(box[2] - other[2]) <= PULL and math.abs(top - other[4]) > PULL then top = other[2] + height end
	if math.abs(left - other[1]) <= PULL then left = other[1] end
	if math.abs(box[3] - other[3]) <= PULL and math.abs(left - other[1]) > PULL then left = other[3] - width end
	local sides = {
		{ other[1] - STEP - width, top }, -- on its left
		{ other[3] + STEP, top }, -- on its right
		{ left, other[4] + STEP + height }, -- above
		{ left, other[2] - STEP }, -- below
	}
	for _, side in ipairs(sides) do side[3] = math.abs(side[1] - box[1]) + math.abs(side[2] - box[4]) end
	table.sort(sides, function(a, b) return a[3] < b[3] end)
	return sides
end

-- Against the other, at the nearest place that fits; false when none does.
local function Against(window, box, other)
	local width, height = box[3] - box[1], box[4] - box[2]
	for _, side in ipairs(Sides(box, other)) do
		if Fits(window, { side[1], side[2] - height, side[1] + width, side[2] }) then
			MoveTo(window, side[1], side[2])
			return true
		end
	end
	return false
end

-- Let go: held against the nearest window it is over or near.
local function Hold(window)
	local box = Box(window)
	if not box then return end
	local nearest, distance
	for _, other in ipairs(placed) do
		local theirs = other ~= window and other:IsShown() and Box(other)
		if theirs and Covers(box, theirs, PULL) then
			local far = math.abs((box[1] + box[3]) - (theirs[1] + theirs[3])) + math.abs((box[2] + box[4]) - (theirs[2] + theirs[4]))
			if not distance or far < distance then nearest, distance = theirs, far end
		end
	end
	if nearest then Against(window, box, nearest) end
end

-- Opened or grown over another: the smaller beside the larger (never one placed freely).
local function StepAside(window)
	if not window:IsShown() then return end
	for _, other in ipairs(placed) do
		local mine, theirs = Box(window), other ~= window and other:IsShown() and Box(other)
		if mine and theirs and Covers(mine, theirs) and not (Free(window) or Free(other)) then
			if (mine[3] - mine[1]) * (mine[4] - mine[2]) > (theirs[3] - theirs[1]) * (theirs[4] - theirs[2]) then
				Against(other, theirs, mine)
			else
				Against(window, mine, theirs)
			end
		end
	end
end

local function Keep(window, save)
	placed[#placed + 1] = window
	window.wandererSave = save
	if window.SetToplevel then window:SetToplevel(true) end
	-- Shown, or grown (a moment after: its content laid out first).
	local soon = false
	local function Soon()
		if soon then return end
		soon = true
		C_Timer.After(0.1, function()
			soon = false
			if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then return Soon() end -- (still dragged)
			StepAside(window)
		end)
	end
	window:HookScript("OnShow", Soon)
	window:HookScript("OnSizeChanged", function(self) if self:IsShown() then Soon() end end)
end
Skin.StepAside, Skin.Hold = StepAside, Hold -- (tests)
Skin.WindowBox, Skin.MoveWindow = Box, MoveTo -- (PadHands.lua: a window moved with the controller)

-- What every Wanderer window does: moved by dragging it (its place kept in
-- this character's spot "save" when given, else at point), closed by its cross and by
-- Escape. The cross closes directly (or calls onClose), never through the
-- game's panel manager, locked during a fight. Returns the cross.
-- The game's own window frame under a window (its metal edges, its rock ground, its title bar), Wanderer's
-- drawing put away. Its title is the heading's (Skin.Header). Nothing of the window moves: the game's title bar
-- stands over the window's top edge (Skin.GAME_BAR high), never over what the window draws in its top, and drags
-- the window as its own does.
-- template: another of the game's frames (a question's DialogBorderTemplate), DefaultPanelTemplate unless said.
Skin.GAME_BAR = 22
local function GameFrame(window, template)
	template = template or "DefaultPanelTemplate"
	-- (a piece of the screen, a bar of emotes: no window frame around it, its own look stays)
	if window.gameArt or window.hudPiece or not Skin.Game(template) then return window.gameArt end
	local ok, art = pcall(CreateFrame, "Frame", nil, window, template)
	if not (ok and art) then return nil end
	local bar = template == "DefaultPanelTemplate" and Skin.GAME_BAR or 0
	art:SetPoint("TOPLEFT", window, "TOPLEFT", 0, bar)
	art:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", 0, 0)
	art:SetFrameLevel(math.max((window:GetFrameLevel() or 1) - 1, 0))
	art:EnableMouse(false)
	window.gameArt = art
	if bar > 0 then
		-- (kept on the screen title bar and all; the bar drags the window, as the window's own ground does)
		if window.SetClampRectInsets then window:SetClampRectInsets(0, 0, bar, 0) end
		local handle = CreateFrame("Frame", nil, window)
		handle:SetPoint("BOTTOMLEFT", window, "TOPLEFT", 0, 0)
		handle:SetPoint("TOPRIGHT", window, "TOPRIGHT", -30, bar)
		handle:EnableMouse(true)
		handle:RegisterForDrag("LeftButton")
		handle.padSkip = true
		for _, script in ipairs({ "OnDragStart", "OnDragStop" }) do
			handle:SetScript(script, function()
				local run = window:GetScript(script)
				if run then run(window) end
			end)
		end
		window.gameBar = handle
	end
	if window.wandererTitle and art.SetTitle then art:SetTitle(window.wandererTitle) end
	local skin = Skin.Get(window)
	if skin then
		skin.gamePanel = true
		skin:ApplyStyle()
	end
	return art
end
Skin.GameFrame = GameFrame

function Skin.Dress(window, point, save, onClose)
	GameFrame(window)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:SetClampedToScreen(true)
	-- (only the windows that keep their place: not a passing dialog)
	if save then Keep(window, save) end
	window:RegisterForDrag("LeftButton")
	-- (a controller: its right stick pressed, PadHands.lua)
	window.padMoves = { point = point or { "CENTER" }, save = save }
	-- (while dragged: marked, so nothing that places windows moves it from under the mouse)
	window.wandererDragging = false
	window:SetScript("OnDragStart", function(self)
		self.wandererDragging = true
		WindowTrace(self, "drag start")
		self:StartMoving()
	end)
	window:SetScript("OnDragStop", function(self)
		self.wandererDragging = false
		self:StopMovingOrSizing()
		WindowTrace(self, "drag stop")
		-- Held against the nearest window, unless let go with Shift (placed freely, kept so).
		local free = save and IsShiftKeyDown and IsShiftKeyDown() or false
		if save and not free then Hold(self) end
		if save and ns.root then
			local anchor, _, _, x, y = self:GetPoint(1)
			ns.Spots()[save] = { anchor, x, y, free or nil }
		end
	end)
	local saved = save and ns.root and ns.Spots()[save]
	window:ClearAllPoints()
	if saved then
		window:SetPoint(saved[1], UIParent, saved[1], saved[2], saved[3])
	else
		window:SetPoint(unpack(point or { "CENTER" }))
	end
	local close = Skin.CloseButton(window, onClose) -- (Kit.lua)
	local name = window:GetName()
	if name and UISpecialFrames then table.insert(UISpecialFrames, name) end
	-- (a controller moves in it as in the game's windows: Pad.lua)
	if Skin.PadWindow and not window.padSkip then Skin.PadWindow(window) end
	return close
end

-- A line to write in, on a dark band, as in the chat. opts (optional): { hint (grey words while it is
-- empty and not written in), onChange(input, typed), onEnter(input), onEscape(input) } (Enter and Escape
-- let go of it by default).
function Skin.CreateInput(parent, name, maxLetters, opts)
	-- (the game look: the game's own line to write in, InputBoxTemplate, its three pieces of frame)
	local game = Skin.Game("InputBoxTemplate")
	local input
	if game then
		local ok, made = pcall(CreateFrame, "EditBox", name, parent, "InputBoxTemplate")
		input = ok and made or nil
		game = input ~= nil
	end
	input = input or CreateFrame("EditBox", name, parent)
	input:SetHeight(game and 22 or 24)
	input:SetFontObject(Skin.FontFor("ChatFontNormal"))
	input:SetAutoFocus(false)
	input:SetMaxLetters(maxLetters or 255)
	input:SetTextInsets(game and 2 or 8, game and 2 or 8, 0, 0)
	input.background = input:CreateTexture(nil, "BACKGROUND")
	input.background:SetAllPoints()
	input.background:SetColorTexture(0, 0, 0, 0.35)
	if game then
		-- (the game's frame is its own: Wanderer's ground and edges kept, unseen, for the windows that tint them)
		input.background:Hide()
		input.edges = { Color = function() end }
	else
		input.edges = Skin.Edges(input, Skin.RGB("gold", 0.12))
	end
	if not game then
		input:HookScript("OnEditFocusGained", function(self)
			self.edges.Color(Skin.RGB("gold", 0.55))
			self.background:SetColorTexture(0, 0, 0, 0.45)
		end)
		input:HookScript("OnEditFocusLost", function(self)
			self.edges.Color(Skin.RGB("gold", 0.12))
			self.background:SetColorTexture(0, 0, 0, 0.35)
		end)
	end
	if not opts then return input end
	if opts.hint then
		local muted = Skin.COLORS.muted
		-- (the game's grey hint, GameFontDisableSmall, in the game look)
		input.hint = Skin.CreateText(input, game and "GameFontDisableSmall" or "GameTooltipTextSmall", muted[1], muted[2], muted[3])
		input.hint:SetPoint("LEFT", input, "LEFT", game and 2 or 8, 0)
		input.hint:SetText(opts.hint)
		input:HookScript("OnEditFocusGained", function(self) self.hint:Hide() end)
		input:HookScript("OnEditFocusLost", function(self) self.hint:SetShown((self:GetText() or "") == "") end)
	end
	input:SetScript("OnTextChanged", function(self, typed)
		if self.hint then self.hint:SetShown((self:GetText() or "") == "" and not self:HasFocus()) end
		if opts.onChange then opts.onChange(self, typed) end
	end)
	input:SetScript("OnEnterPressed", opts.onEnter or function(self) self:ClearFocus() end)
	input:SetScript("OnEscapePressed", opts.onEscape or function(self) self:ClearFocus() end)
	return input
end

-- The window in front: like on a desktop, the one opened or clicked last, the map as much as the others.
-- It stands one layer above the windows' own (the map's pieces, its canvas and pins, are drawn so high in
-- that layer that no window passes them by a plain raise); the one before goes back to its layer. A window
-- drawn higher by the game (a dialog) is left where it is. Wanderer off: each one back on its own layer.
-- Never a protected window during a fight.
local ORDER = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local originalStrata = setmetatable({}, { __mode = "k" })
local front -- the window in front

local function Touchable(window)
	return not (InCombatLockdown() and window.IsProtected and window:IsProtected())
end

local function Back(window)
	if window and originalStrata[window] and Touchable(window) then
		pcall(window.SetFrameStrata, window, originalStrata[window])
	end
end

function Skin.Front(window)
	if not (window and window.SetFrameStrata) or not Touchable(window) or U.IsOffScreen(window) then return end
	if not (ns.db and ns.db.enabled) then
		Back(front)
		front = nil
		Back(window)
		return
	end
	if not originalStrata[window] then originalStrata[window] = window:GetFrameStrata() end
	local own = ORDER[originalStrata[window]] or 3
	if own > ORDER.MEDIUM then return end -- (a dialog, drawn higher: left alone)
	if front ~= window then
		Back(front)
		front = window
	end
	-- A game window stays on the layer the game gave it, raised within it: moved to another layer, the game
	-- numbers its parts again and some fall under the rest (the professions' rank bar went behind its page).
	-- Wanderer's own windows go one layer up, over the game's.
	if (U.Clean(U.Safe(window.GetName, window)) or ""):find("^Wanderer") then
		pcall(window.SetFrameStrata, window, STRATA[ORDER.MEDIUM + 1])
	end
	-- (toplevel only on ours and the game's own: never left stuck on a window of another addon, only raised)
	if not ns.KnownWindow or ns.KnownWindow(window) then pcall(window.SetToplevel, window, true) end
	pcall(window.Raise, window)
	if ns.UncoverModels then ns.UncoverModels() end
end

-- A window known here (brought in front once); the one in front now.
function Skin.Managed(window) return originalStrata[window] ~= nil end
function Skin.InFront() return front end

-- Characters on a 3D model (a sheet, the auction house's gear): the game draws a model over everything around
-- it, whatever the window above (it wiped a part of the window in front, and the character in it). While the
-- window in front covers a model's window, that model is put away; back as soon as it is uncovered or in front.
local models = {} -- { model, window }
local function Rect(frame)
	-- (a value the game keeps secret is no number here: nowhere)
	if not frame.GetRect then return nil end
	local left, bottom, width, height = U.Safe(frame.GetRect, frame)
	left, bottom, width, height = U.Clean(left), U.Clean(bottom), U.Clean(width), U.Clean(height)
	if type(left) ~= "number" or type(bottom) ~= "number" or type(width) ~= "number" or type(height) ~= "number" then return nil end
	local scale = U.Clean(U.Safe(frame.GetEffectiveScale, frame))
	if type(scale) ~= "number" then scale = 1 end
	return left * scale, bottom * scale, (left + width) * scale, (bottom + height) * scale
end
local function Overlap(a, b)
	local al, ab, ar, at = Rect(a)
	local bl, bb, br, bt = Rect(b)
	if not (al and bl) then return false end
	return al < br and bl < ar and ab < bt and bb < at
end
local function Uncover()
	for _, entry in ipairs(models) do
		local window = entry.window
		local covered = front ~= nil and front ~= window and front:IsShown() and window:IsShown() and Overlap(window, front)
		if entry.model:IsShown() == covered then pcall(entry.model.SetShown, entry.model, not covered) end
	end
end
ns.UncoverModels = Uncover -- (tests)
function Skin.ShareModel(model, window)
	if not (model and window) then return end
	-- (put away and back: the same character, not loaded again)
	if model.SetKeepModelOnHide then pcall(model.SetKeepModelOnHide, model, true) end
	models[#models + 1] = { model = model, window = window }
	-- (a window moved, closed, another brought in front: looked at again, a few times a second, only while one
	-- of these windows is shown)
	if not Skin.modelTicker and C_Timer and C_Timer.NewTicker then
		Skin.modelTicker = C_Timer.NewTicker(0.25, function()
			for _, entry in ipairs(models) do
				if entry.window:IsShown() then return Uncover() end
			end
		end)
	end
	Uncover()
end

-- A Wanderer window: the game's tooltip frame (for the "Game interface" style)
-- dressed by the engine. Returns the frame and its skin.
-- Every window of Wanderer and of its modules, now and to come, is made here: strata "MEDIUM" (or "HIGH")
-- makes it a window like the game's, in front when opened or clicked (Skin.Front), never hidden by the map;
-- "DIALOG" and above stay over everything. A window beside another (parent: that window) follows it, layer
-- and all, in front with it.
-- hud: a piece of the screen, not a window (the target's line): never brought in front.
-- kind: "Button" for a dressed button of a window (clicked only when pressed and released on it); "Frame" else.
function Skin.CreateWindow(name, strata, parent, hud, kind)
	local own = (parent == nil or parent == UIParent) and not hud
	parent = parent or UIParent
	kind = kind or "Frame"
	local ok, created = pcall(CreateFrame, kind, name, parent, "TooltipBackdropTemplate")
	local window = ok and created or CreateFrame(kind, name, parent)
	-- (a piece of the screen, always there: never given the controller's attention)
	if hud then window.padSkip, window.hudPiece = true, true end
	local plain = strata == "MEDIUM" or strata == "HIGH"
	if strata and not (plain and not own) then window:SetFrameStrata(plain and "MEDIUM" or strata) end
	if own and plain then
		window:HookScript("OnShow", Skin.Front)
		window:HookScript("OnShow", Skin.FadeIn)
	end
	window:SetSize(1, 1)
	window:Hide()
	-- Stays readable when the cinematic mode fades the interface.
	if window.SetIgnoreParentAlpha then window:SetIgnoreParentAlpha(true) end
	local skin = Skin.Attach(window)
	skin.minOpacity = Skin.WINDOW_MIN_OPACITY
	skin.isWindow = true
	return window, skin
end

-- Cuts a texture round; returns false when the game cannot (then a ring
-- drawn around it should not be shown at all, rather than as a square).
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
function Skin.RoundMask(owner, texture)
	if not (owner.CreateMaskTexture and texture.AddMaskTexture) then return false end
	local mask = owner:CreateMaskTexture()
	if not mask then return false end
	mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(texture)
	texture:AddMaskTexture(mask)
	return true
end

-- A round portrait in a thin golden ring (texture.ring; texture.ringShown:
-- false when the game cannot cut it round, then the ring stays hidden).
function Skin.RoundPortrait(owner, size)
	local texture = owner:CreateTexture(nil, "ARTWORK")
	texture:SetSize(size, size)
	local ring = owner:CreateTexture(nil, "BORDER")
	ring:SetSize(size + 3, size + 3)
	ring:SetPoint("CENTER", texture, "CENTER")
	ring:SetTexture("Interface\\Buttons\\WHITE8X8")
	ring:SetVertexColor(Skin.RGB("gold", 0.5))
	Skin.RoundMask(owner, texture)
	texture.ring = ring
	texture.ringShown = Skin.RoundMask(owner, ring)
	return texture
end

-- A line of text in the tooltips' fonts, left aligned, with their shadow.
function Skin.CreateText(owner, template, r, g, b)
	template = template or "GameTooltipText"
	-- (made from the game's own template, then given Wanderer's font object: the game wants a name there)
	local text = owner:CreateFontString(nil, "OVERLAY", template)
	local font = Skin.FontFor(template)
	if font ~= template and text.SetFontObject then text:SetFontObject(font) end
	text:SetShadowOffset(1, -1)
	text:SetShadowColor(0, 0, 0, 0.9)
	if r then
		text:SetTextColor(r, g, b)
	elseif FONT_STEPS[template] and _G[template] and _G[template].GetTextColor then
		text:SetTextColor(_G[template]:GetTextColor())
	end
	text:SetJustifyH("LEFT")
	return text
end

-- A small text link, gold when hovered (its tooltip under it, if any);
-- link:SetLabel(text) changes its words and its width. screen: on a piece of the screen (the chat, the bar), whose
-- colors stay Wanderer's in either look.
function Skin.CreateLink(parent, text, onClick, tooltip, screen)
	local link = CreateFrame("Button", nil, parent)
	-- (the game look writes its labels in gold already: its links whiten instead)
	local function Color(over)
		if screen then return Skin.ScreenRGB(over and "gold" or "label") end
		return Skin.RGB(over and (Skin.gamePalette and "text" or "gold") or "label")
	end
	link.text = Skin.CreateText(link, "GameTooltipTextSmall", Color(false))
	link.text:SetPoint("CENTER")
	link:SetHeight(18)
	function link:SetLabel(label)
		self.text:SetText(label)
		self:SetWidth(U.Measure(self.text, "GetStringWidth", 60) + 10)
	end
	link:SetLabel(text)
	link:SetScript("OnClick", onClick)
	link:SetScript("OnMouseDown", function(self) self.text:SetPoint("CENTER", 1, -1) end)
	link:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", 0, 0) end)
	link:SetScript("OnEnter", function(self)
		self.text:SetTextColor(Color(true))
		if tooltip then Skin.ShowTip(self, tooltip, "ANCHOR_BOTTOM") end
	end)
	link:SetScript("OnLeave", function(self)
		self.text:SetTextColor(Color(false))
		if tooltip then Skin.HideTip(self, true) end
	end)
	return link
end

-- A window shown: it comes in a breath (0.15 s), unless it says otherwise (window.noFadeIn). One driver
-- for all of them, asleep when none is coming.
local FADE_IN_TIME = 0.15
local coming, driver = {}, nil
local function DriveFades(_, elapsed)
	local any = false
	for window, t in pairs(coming) do
		t = t + elapsed
		local share = math.min(1, t / FADE_IN_TIME)
		window:SetAlpha(1 - (1 - share) * (1 - share))
		if share >= 1 then coming[window] = nil else coming[window] = t any = true end
	end
	if not any then driver:SetScript("OnUpdate", nil) end
end
function Skin.FadeIn(window)
	if window.noFadeIn then return end
	if not driver then driver = CreateFrame("Frame") end
	window:SetAlpha(0)
	coming[window] = 0
	driver:SetScript("OnUpdate", DriveFades)
end

-- Moves a window's opacity toward target: fadeIn and fadeOut are the seconds
-- of a full fade. Returns the new opacity.
local fades = setmetatable({}, { __mode = "k" }) -- window -> its tween

function Skin.Fade(window, target, elapsed, fadeIn, fadeOut)
	local alpha = window:GetAlpha()
	local tween = fades[window]
	if not tween then
		tween = ns.Util.Tween(alpha)
		fades[window] = tween
	elseif math.abs(tween.value - alpha) > 0.01 then
		tween:Set(alpha) -- set from outside (shown at 0, for instance): from there
	end
	if alpha == target and tween.value == target then return alpha end
	alpha = tween:Step(target, elapsed, fadeIn, fadeOut)
	window:SetAlpha(alpha)
	return alpha
end

-- The style this window draws: the chosen one, or a fixed one (previews).
function SkinMixin:Style()
	return STYLES[self.fixedStyle] or CurrentStyle()
end

-- Draws this window in a given style and opacity whatever the settings
-- (previews of the predefined styles).
function SkinMixin:SetFixedStyle(style, opacity)
	self.fixedStyle, self.fixedOpacity = style, opacity
	self:ApplyStyle()
end

-- How this window draws the current style. A window without the game frame
-- or the backdrop support falls back to Wanderer's lines.
function SkinMixin:Kind()
	if not self.active then return "off" end
	-- (a window in the game's own frame: the frame draws it all, Skin.Dress)
	if self.gamePanel then return "panel" end
	local kind = self:Style().kind
	if kind == "game" and not self.nineSlice then return "lines" end
	if kind == "texture" and not self.art then return "lines" end
	return kind
end

-- inactive: the window keeps the game's look (tooltips with Wanderer style off).
function SkinMixin:SetActive(active)
	self.active = active and true or false
	self:ApplyStyle()
end

function SkinMixin:SetBackground(r, g, b, a)
	local kind = self:Kind()
	if kind == "game" then
		pcall(self.nineSlice.SetCenterColor, self.nineSlice, r, g, b, a)
	elseif kind == "texture" then
		self.art:SetBackdropColor(r, g, b, a)
	elseif kind == "lines" then
		self.background:SetColorTexture(r, g, b, a)
	end
end

function SkinMixin:SetBorderColor(r, g, b, a)
	local kind = self:Kind()
	if kind == "off" then return end
	if kind == "game" then
		pcall(self.nineSlice.SetBorderColor, self.nineSlice, r, g, b, a)
	elseif kind == "texture" then
		self.art:SetBackdropBorderColor(r, g, b, a)
	else
		for _, line in pairs(self.lines) do line:SetColorTexture(r, g, b, a) end
	end
	self.badgeFrame:SetColorTexture(r, g, b, 1)
end

function SkinMixin:SetBorderSize(size)
	for key, line in pairs(self.lines) do
		if key == "left" or key == "right" then line:SetWidth(size) else line:SetHeight(size) end
	end
end

-- Exactly one drawing at a time: Wanderer's lines, the game textures or the game
-- frame. The game may give its frame back its opacity: it is hidden, not
-- only faded.
function SkinMixin:ShowDecoration()
	local kind = self:Kind()
	-- On parchment (the scene, the reader): the paper alone, none of the style's drawing. In the game's own frame:
	-- that frame alone.
	if self.parchment then kind = "paper" end
	local lines = kind == "lines"
	self.background:SetShown(lines)
	self.lines.topLeft:SetShown(lines)
	self.lines.left:SetShown(lines)
	self.lines.right:SetShown(lines)
	self.lines.bottomLeft:SetShown(lines)
	self.lines.topRight:SetShown(lines and self.badge:IsShown())
	if self.art then
		local style = self:Style()
		if kind == "texture" and self.artStyle ~= style then
			self.art:SetBackdrop(style.backdrop)
			self.artStyle = style
		end
		self.art:SetShown(kind == "texture")
	end
	if self.nineSlice then
		local game = kind == "game" or kind == "off"
		self.nineSlice:SetAlpha(game and 1 or 0)
		self.nineSlice:SetShown(game)
	end
end

-- Drawn on parchment instead of the style (Skin.Parchment, Kit.lua): the style's own drawing hidden.
function SkinMixin:SetParchment(on)
	on = on and true or false
	if self.parchment == on then return end
	self.parchment = on
	self:ApplyStyle()
end

-- What is really drawn, for /wanderer debug.
function SkinMixin:Report()
	local nineSlice = self.nineSlice
	return {
		kind = self:Kind(),
		wanderer = self.background:IsShown() or (self.art ~= nil and self.art:IsShown()),
		game = nineSlice ~= nil and nineSlice:IsShown() and nineSlice:GetAlpha() > 0,
		active = self.active,
	}
end

-- Border lines anchored on the center of the edges: no width to measure (it
-- can be secret in combat), and they leave a gap around the badges.
function SkinMixin:Layout()
	local owner, left, right = self.owner, self.lines.topLeft, self.lines.topRight
	left:ClearAllPoints()
	right:ClearAllPoints()
	left:SetPoint("TOPLEFT")
	if self.badge:IsShown() then
		local gap = BADGE_SIZE / 2 + BADGE_GAP
		left:SetPoint("TOPRIGHT", owner, "TOP", -gap, 0)
		right:SetPoint("TOPLEFT", owner, "TOP", gap, 0)
		right:SetPoint("TOPRIGHT")
	else
		left:SetPoint("TOPRIGHT")
	end
	self:ShowDecoration()
end

-- Room taken inside the window by the badge (top, bottom).
function SkinMixin:Insets()
	return self.badge:IsShown() and BADGE_SIZE / 2 or 0, 0
end

-- Smallest inner width that keeps the badge and its gaps.
function SkinMixin:MinWidth()
	return self.badge:IsShown() and (BADGE_SIZE + BADGE_GAP * 2) or 0
end

-- icon: texture; atlas: game marker used when available; framed: icon frame.
function SkinMixin:SetTopBadge(icon, atlas, framed)
	if self.badge:IsShown() and self.badgeKey == (atlas or icon) and self.badgeFramed == framed then return end
	self.badgeKey, self.badgeFramed = atlas or icon, framed
	if atlas and U.HasAtlas(atlas) then
		self.badge:SetAtlas(atlas)
		self.badge:SetTexCoord(0, 1, 0, 1)
	elseif icon then
		self.badge:SetTexture(icon)
		if framed then self.badge:SetTexCoord(0.08, 0.92, 0.08, 0.92) else self.badge:SetTexCoord(0, 1, 0, 1) end
	else
		return self:ClearTopBadge()
	end
	self.badge:Show()
	self.badgeFrame:SetShown(framed and true or false)
	self:Layout()
end

function SkinMixin:ClearTopBadge()
	if not self.badge:IsShown() then return end
	self.badgeKey = nil
	self.badge:Hide()
	self.badgeFrame:Hide()
	self:Layout()
end

-- Resting look of the style, with the current highlight on top.
function SkinMixin:ApplyStyle()
	local style = self:Style()
	local bg, opacity, border = Skin.GetColors(style, self.fixedOpacity)
	if self.minOpacity then
		opacity = math.max(opacity, self.minOpacity)
		-- (a window, not the label nor a tooltip: its style's window ground when it has one)
		if self.isWindow and type(style) == "table" and style.windowBg then bg = style.windowBg end
	end
	self:ShowDecoration()
	self:SetBackground(bg[1], bg[2], bg[3], opacity)
	local c = self.color or border
	self:SetBorderColor(c[1], c[2], c[3], self.color and 0.95 or c[4])
end

-- mode: key of HIGHLIGHTS, or nil for the resting border. r, g, b: color of
-- the "quality" highlight.
function SkinMixin:SetHighlight(mode, r, g, b)
	local def = mode and HIGHLIGHTS[mode]
	if def then
		local section = ns.db[def.option[1]]
		if not (section and section[def.option[2]]) then mode, def = nil, nil end
	end
	self.mode, self.def = mode, def
	self.color = def and (r and { r, g, b } or def.color) or nil
	self:SetBorderSize(def and def.border or BORDER)
	self:ApplyStyle()
end

function SkinMixin:GetHighlight()
	return self.mode
end

-- Called on every frame by the window: pulsing highlights and the alert.
function SkinMixin:Animate()
	local def = self.def
	if not (def and def.pulse and self.color) then return end
	local pulse = 0.5 + 0.5 * math.sin(GetTime() * def.pulse)
	local c = self.color
	if def.alert then
		-- Fast red flashing border and background.
		self:SetBorderColor(c[1], c[2], c[3], 0.4 + 0.6 * pulse)
		self:SetBackground(0.45 * pulse, 0, 0, math.max(ns.db.label.bgOpacity / 100, 0.6))
	else
		self:SetBorderColor(c[1], c[2], c[3], 0.6 + 0.4 * pulse)
	end
end
