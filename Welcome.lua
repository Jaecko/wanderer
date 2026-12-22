local _, ns = ...
local L = ns.L

-- Welcome screen: shown once for each character, on its first arrival in the world with Wanderer. One way, step
-- by step, every step named on the rail at the left (the one shown in gold, the ones seen ticked, a click on any
-- goes there): welcome (what Wanderer is about, the key that shows every name, and at once a choice: be guided,
-- or keep the advised settings and go straight to the end), the way you play, the look, your screen (lighter, and
-- its look), the game's picture (yours as it is, or a preset of Image.lua), this character's own (how you play it, the profiles by place, its bars), the extensions when some
-- are missing, then what it sets out with: each line of it a click away from the step that sets it.
-- A character met after others opens on one choice: like your main character (a copy of its settings, its own
-- from then on) or set up apart.
-- Reopened with /wanderer welcome or from the options.

local U = ns.Util

local WIDTH, HEIGHT = 820, 690
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 640, 480, 1300, 1100
local CREST_SIZE = 44
local CARD_GAP = 10
local ROW_HEIGHT = 46
local RAIL_WIDTH, RAIL_ROW = 190, 34 -- the steps' rail at the left, one row each
local ICON = "Interface\\Icons\\INV_Misc_Map_01"
local SHOW_DELAY = 2 -- seconds after arriving, once the screen has settled
local SHOW_DELAY_BESIDE = 7 -- with Naowh Forever, after its own first window (it comes at 5)
local AFTER_OTHER = 1 -- seconds after another addon's first window closed
local LIKE_HEIGHT, APART_HEIGHT = 92, 64
-- The way, in order: welcome, the way you play, the look, your screen, the picture, this character, the extensions (when some
-- are missing), then what this character sets out with (always last).
local STEPS = {} -- every page in order (made with the window)
local function BuildSteps()
	for index = #STEPS, 1, -1 do STEPS[index] = nil end
	for _, key in ipairs({ "intro", "play", "look", "screen", "image", "character" }) do STEPS[#STEPS + 1] = key end
	if ns.OffersWanted() and ns.MissingExtensions()[1] then STEPS[#STEPS + 1] = "extensions" end
	STEPS[#STEPS + 1] = "ready"
end
local IMAGE_HEIGHT, IMAGE_GAP = 54, 4
local IMAGE_SHOWN = { "farclip", "groundEffectDist", "cameraDistanceMaxZoomFactor" } -- the settings seen the most
local LAYOUT_KEYS = { "stacked", "clean", "blizzard" }
local SMALL_CARD = 56
local LAYOUT_CARD_LEAST = 170 -- a bars' layout card, times the size of the words: narrower, the cards go in a column
local REVEAL = "WANDERER_REVEAL" -- the key that shows every name while held
local REVEAL_HEIGHT = 66
local PROGRESS_WIDTH = 150 -- the bar of how far along the way, under the counter
local HERO_SIZE = 56 -- your portrait, on the first step
local REVEAL_ICON = "Interface\\Icons\\INV_Misc_Spyglass_02"
local HIGHLIGHTS = {
	{ "Interface\\Icons\\Ability_Tracking", "WELCOME_HIGHLIGHT_NAMES" },
	{ "Interface\\Icons\\INV_Misc_Note_06", "WELCOME_HIGHLIGHT_SCENES" },
	{ "Interface\\Icons\\INV_Misc_Spyglass_03", "WELCOME_HIGHLIGHT_ITEMS" },
}
-- The quieter interface: options from several pages, gathered for the start.
local INTERFACE = {
	{ "world.gatherIcons", "GATHER_ICONS" },
	{ "travel.enabled", "TRAVEL_ENABLE" },
	{ "scene.enabled", "SCENE_ENABLE" },
}
-- The look of your interface: a quiet bar, the game's windows where you put them (each with a short line here,
-- the whole of it in its tooltip); then the minimap's and the quest tracker's look, one choice of three each, as
-- in the settings (Clean.lua's).
local APPEARANCE = {
	{ "world.bar", "BAR_SHOW", "WELCOME_BAR_DESC" },
	{ "world.moveFrames", "MOVE_FRAMES", "WELCOME_MOVE_FRAMES_DESC" },
}
-- (a choice among a few: its words, its getter by profile, its setter; keys and their words prefix, the looks'
-- by default; yield: its job, greyed as in the settings while another addon does it)
local LOOKS = {
	{ "MINIMAP_LOOK", function(profile) return ns.MinimapLook(profile) end, function(value) ns.SetMinimapLook(value) end,
	},
	{ "TRACKER_LOOK", function(profile) return ns.TrackerLook(profile) end, function(value) ns.SetTrackerLook(value) end,
		yield = "trackerLook" },
}
-- The fade, one choice of three as in the settings (Cinema.lua's), on the quieter interface's page.
local FADE = { "CINEMA_MODE", function(profile) return ns.FadeMode(profile) end, function(value) ns.SetFadeMode(value) end,
	keys = ns.FADE_CHOICES, words = "CINEMA_MODE_" }
local function LookWords(look, key) return L[(look.words or "LOOK_") .. tostring(key):upper()] end
-- What another character's settings bring, shown before the copy: the switches told, the looks named.
local LIKE_PREVIEW = {
	{ "world.bar", "BAR_SHOW" }, { "world.moveFrames", "MOVE_FRAMES" }, { "scene.enabled", "SCENE_ENABLE" },
}
-- A character's own settings outside its profile, copied with it: where its windows stand, the minimap
-- button, the reminders' size and their opening at login, its picture (not its weights or its trade: those are its own).
local MINE_COPIED = { "framePoints", "spots", "minimap", "todoSize", "todoAtLogin", "image" }
local TIPS = {
	{ "Interface\\CURSOR\\Point", "WELCOME_TIP_HOVER", "WELCOME_TIP_HOVER_PAD" },
	{ "Interface\\Icons\\INV_Misc_Spyglass_02", "WELCOME_TIP_REVEAL" },
	{ "Interface\\Icons\\INV_Misc_Book_09", "WELCOME_TIP_MINIMAP", "WELCOME_TIP_MINIMAP_PAD" },
	{ "Interface\\Icons\\INV_Misc_Note_01", "WELCOME_TIP_COMMAND" },
}

-- Seen once by each character (part of what it sets is the character's own). Before 0.45 one mark said it
-- for the whole account: every character known then (by anything Wanderer kept for it) had seen it, and gets
-- the news of the release, never the welcome again.
function ns.Welcomed()
	local root = ns.root
	if not root then return true end
	if root.welcomed then
		local by = type(root.welcomedBy) == "table" and root.welcomedBy or {}
		root.welcomedBy = by
		by[ns.CharacterKey()] = true
		for _, name in ipairs(ns.BY_CHARACTER) do
			if name ~= "welcomedBy" and type(root[name]) == "table" then
				for key in pairs(root[name]) do
					if type(key) == "string" then by[key] = true end
				end
			end
		end
		root.welcomed = nil
	end
	return type(root.welcomedBy) == "table" and root.welcomedBy[ns.CharacterKey()] and true or false
end

function ns.SetWelcomed()
	local root = ns.root
	if not root then return end
	root.welcomedBy = type(root.welcomedBy) == "table" and root.welcomedBy or {}
	root.welcomedBy[ns.CharacterKey()] = true
end

-- Like another character ------------------------------------------------------------------

-- The places with a profile of their own, named as Core names them (ns.PlaceProfileName).
local PLACE_KINDS = { world = true, city = true, dungeon = true }

local undo -- what this character had before a copy, while the welcome is open
local copiedFrom -- the name of the character copied
local imageBefore -- this character's picture choices when the welcome first told them

-- The preset taken here, else the one in place (chosen before, the welcome opened again); nil while the picture is
-- the game's as you set it, "" once set by hand.
local function ImageTaken()
	imageBefore = imageBefore or ns.ImageChoices()
	local taken = ns.ImagePresetSince(imageBefore)
	if taken == nil then taken = ns.ImagePresetNow() end
	return taken
end

-- Another character's settings copied into this one's own: its profile, its profiles by place (named for this
-- one), where its windows stand. A copy, never a link: changed here, it stays here. Never in a fight.
function ns.CopyCharacterSettings(from)
	local root = ns.root
	local source = ns.CharacterProfile(from)
	local me = ns.CharacterKey()
	if not source or from == me or InCombatLockdown() then return false end
	-- (copied again from another one: from what this character had first)
	if undo then ns.UndoCharacterCopy() end
	local own = ns.OwnProfile()
	local map = ns.PlaceProfiles()
	local mine = ns.Mine()
	-- (kept to be put back while the welcome is open)
	undo = { chosen = root.profileKeys[me], own = own, profiles = { [own] = U.Copy(root.profiles[own]) }, places = U.Copy(map), mine = {} }
	for _, name in ipairs(MINE_COPIED) do undo.mine[name] = U.Copy(mine[name]) end
	local function Keep(name)
		if undo.profiles[name] == nil then undo.profiles[name] = root.profiles[name] and U.Copy(root.profiles[name]) or false end
	end
	root.profiles[own] = U.Copy(root.profiles[source])
	-- The places: each of its profiles copied once (raids and battlegrounds follow the dungeons' copy).
	local theirs = type(root.placeProfiles) == "table" and type(root.placeProfiles[from]) == "table" and root.placeProfiles[from] or {}
	local made = {}
	for zone in pairs(map) do map[zone] = nil end
	local zones = { "world", "city", "dungeon" }
	for zone in pairs(theirs) do
		if not PLACE_KINDS[zone] then zones[#zones + 1] = zone end
	end
	for _, zone in ipairs(zones) do
		local name = theirs[zone]
		if name and root.profiles[name] then
			if not made[name] then
				made[name] = PLACE_KINDS[zone] and ns.PlaceProfileName(zone) or (name .. " (" .. own .. ")")
				Keep(made[name])
				root.profiles[made[name]] = U.Copy(root.profiles[name])
			end
			map[zone] = made[name]
		end
	end
	local theirMine = type(root.mine) == "table" and type(root.mine[from]) == "table" and root.mine[from] or {}
	for _, name in ipairs(MINE_COPIED) do mine[name] = U.Copy(theirMine[name]) end
	ns.RetakeImage()
	local who = root.characters and root.characters[from]
	copiedFrom = type(who) == "table" and who.name or from
	ns.SetProfile(own)
	ns.UpdatePlaceProfile()
	-- Its Edit Mode layout, when it was one of Wanderer's the game keeps for each character: made here too.
	local layout = type(root.profiles[own].world) == "table" and root.profiles[own].world.editLayout
	if layout and layout ~= "" and not tContains(ns.EditModeLayouts(), layout) then
		for _, key in ipairs(LAYOUT_KEYS) do
			if ns.LayoutName(key) == layout then ns.MakeLayout(key) end
		end
	end
	ns.RefreshAll()
	ns.RefreshThemeGrids()
	return true
end

-- The copy taken back: this character as it was before (while the welcome is open).
function ns.UndoCharacterCopy()
	if not undo or InCombatLockdown() then return false end
	local root = ns.root
	for name, profile in pairs(undo.profiles) do root.profiles[name] = profile or nil end
	local map = ns.PlaceProfiles()
	for zone in pairs(map) do map[zone] = nil end
	for zone, name in pairs(undo.places) do map[zone] = name end
	local mine = ns.Mine()
	for _, name in ipairs(MINE_COPIED) do mine[name] = undo.mine[name] end
	ns.RetakeImage()
	local chosen = undo.chosen and root.profiles[undo.chosen] and undo.chosen or undo.own
	undo, copiedFrom = nil, nil
	ns.SetProfile(chosen)
	ns.UpdatePlaceProfile()
	ns.RefreshAll()
	ns.RefreshThemeGrids()
	return true
end

local window
local pages, rail = {}, {} -- a page and its row on the rail, by step
local current = 1
local refreshers = {} -- one per page, run when it shows


-- Pieces --------------------------------------------------------------------------------

local FitWrapRows, FitCards, ScrollView, Extra
local WHEEL = 48 -- pixels a turn of the wheel scrolls a page
local wrapRows, wrapCards = {}, {}

-- A list refreshed (as wide as its choice) kept within its row, from left.
local function Within(list, row, left)
	list:SetWidth(math.min(list:GetWidth(), math.max(80, (row:GetWidth() or 0) - left)))
end

-- A choice card: background, golden when chosen, title and up to two lines.
local function Card(parent, title, text, height)
	local card = CreateFrame("Button", nil, parent)
	card:SetHeight(height)
	card.background = card:CreateTexture(nil, "BACKGROUND")
	card.background:SetAllPoints()
	card.hover = card:CreateTexture(nil, "BACKGROUND", nil, 1)
	card.hover:SetAllPoints()
	ns.Skin.HoverTint(card.hover)
	card.hover:Hide()
	card.check = card:CreateTexture(nil, "OVERLAY")
	card.check:SetSize(18, 18)
	card.check:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -6)
	ns.Skin.GlyphOn(card.check, "check")
	card.title = ns.Skin.CreateText(card, "GameTooltipText")
	card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -9)
	card.title:SetPoint("RIGHT", card.check, "LEFT", -4, 0)
	card.title:SetJustifyH("LEFT")
	card.title:SetText(title)
	card.text = ns.Skin.Text(card, "GameTooltipTextSmall", "soft")
	card.text:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
	card.text:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 6)
	card.text:SetJustifyV("TOP")
	card.text:SetText(text)
	card.base = height
	wrapCards[#wrapCards + 1] = card
	-- (card.Preview(): what the choice brings, its tooltip's lines, told before it is made)
	card:SetScript("OnEnter", function(self)
		self.hover:Show()
		if self.Preview then ns.Skin.ShowTip(self, self.Preview, "ANCHOR_RIGHT") end
	end)
	card:SetScript("OnLeave", function(self)
		self.hover:Hide()
		if self.Preview then ns.Skin.HideTip(self) end
	end)
	function card:SetChosen(chosen)
		if chosen then
			ns.Skin.ChosenTint(self.background)
			self.title:SetTextColor(ns.Skin.COLORS.gold[1], ns.Skin.COLORS.gold[2], ns.Skin.COLORS.gold[3])
		else
			local c = ns.Skin.COLORS.text
			self.background:SetColorTexture(1, 1, 1, 0.04)
			self.title:SetTextColor(c[1], c[2], c[3])
		end
		self.check:SetShown(chosen)
	end
	return card
end

-- The rows of a name and a line under it: the line takes a second one when the width is short of it, the row grows for it.
local function WrapRow(row)
	if row.title then
		row.title:SetJustifyH("LEFT")
		row.title:SetWordWrap(true)
	end
	row.text:SetMaxLines(6)
	if row.text.SetWordWrap then row.text:SetWordWrap(true) end
	row.text:SetJustifyV("TOP")
	wrapRows[#wrapRows + 1] = row
end
function FitWrapRows()
	for _, row in ipairs(wrapRows) do
		local full = row.text:GetUnboundedStringWidth() or 0
		-- (a name too long for its room takes a second line, its words move down for it)
		local titleExtra = row.title and math.max(0, math.ceil(((row.title:GetStringHeight() or 0) - ns.Skin.LineHeight(row.title)) / 2) * 2) or 0
		-- (a row of choices at its right: when its words would need more than two lines beside them, the choices go under)
		if row.choices then
			local beside = (row:GetWidth() or 0) - 12 - 6 - (row.choices:GetWidth() or 0)
			local stack = beside > 0 and full * 1.05 / beside > 2
			local right = stack and row or row.choices
			row.text:ClearAllPoints()
			row.text:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
			row.text:SetPoint("RIGHT", right, stack and "RIGHT" or "LEFT", stack and -8 or -12, 0)
			row.title:SetPoint("RIGHT", right, stack and "RIGHT" or "LEFT", stack and -8 or -12, 0)
			row.choices:ClearAllPoints()
			local lines = math.min(6, math.max(1, math.ceil(full * 1.05 / math.max(60, stack and (row:GetWidth() or 0) - 8 or beside))))
			if stack then
				row.choices:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(7 + 17 + 3 + lines * ns.Skin.LineHeight(row.text) + 6 + Extra() + titleExtra))
				row:SetHeight(7 + 17 + 3 + lines * ns.Skin.LineHeight(row.text) + 6 + 26 + 6 + Extra() + titleExtra)
			else
				row.choices:SetPoint("RIGHT", row, "RIGHT", -6, 0)
				row:SetHeight((row.base or ROW_HEIGHT) + Extra() + titleExtra + (lines - 1) * ns.Skin.LineHeight(row.text))
			end
			row.lines = lines
		else
			-- (no goto: the game's Lua 5.1 does not know it, the whole file would not load)
			local room = row.text:GetWidth() or 0
			row.lines = room > 0 and math.min(6, math.max(1, math.ceil(full * 1.05 / room))) or 1
			row:SetHeight((row.base or ROW_HEIGHT) + titleExtra + (row.lines - 1) * ns.Skin.LineHeight(row.text))
		end
	end
end

-- (the larger the words chosen, the more every row and card is given)
function Extra() return math.ceil(13 * (math.max(1, ns.Skin.TextScale()) - 1)) end

-- A choice card as tall as its words need: its name, then its description on as many lines as it takes; the cards
-- side by side (card.peers: all of them) as tall as the tallest.
function FitCards()
	for _, card in ipairs(wrapCards) do
		local room = card.text:GetWidth() or 0
		local full = card.text:GetUnboundedStringWidth() or 0
		-- (a card with no words, or none shown: as tall as it was made)
		if card.text:IsShown() and full > 0 then
			local lines = room > 0 and math.max(1, math.ceil(full * 1.2 / room)) or 1
			local need = 9 + math.max(ns.Skin.LineHeight(card.title), math.ceil(card.title:GetStringHeight() or 0)) + 4 + lines * ns.Skin.LineHeight(card.text) + (card.bottomPad or 6) + 4
			card:SetHeight(math.max(card.base, need) + Extra())
		end
	end
	for _, card in ipairs(wrapCards) do
		for _, peer in ipairs(card.peers or {}) do
			if peer:GetHeight() > card:GetHeight() then card:SetHeight(peer:GetHeight()) end
		end
	end
end

local iconLines = {} -- every line of icon and text, to keep as wide as its parent
local function FitIconLines()
	for _, line in ipairs(iconLines) do
		local parent = line:GetParent()
		line:SetWidth(math.max(60, (parent and parent:GetWidth() or 0) - 28))
		-- (the line takes as many rows as its words need; the next one stands under it)
		line.row:SetWidth(math.max(60, (parent and parent:GetWidth() or 0)))
		-- (a line left without words takes no room, its icon hidden)
		local said = (line:GetText() or "") ~= ""
		line.icon:SetShown(said)
		line.row:SetHeight(said and math.max(18, math.ceil(line:GetStringHeight() or 14)) or 1)
	end
end

-- A line of icon and text.
local function IconLine(parent, icon, text, anchor, offset)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(1, 18)
	row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -offset)
	local texture = parent:CreateTexture(nil, "ARTWORK")
	texture:SetSize(18, 18)
	texture:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	texture:SetTexture(icon)
	if texture.SetTexCoord and icon:find("Icons") then texture:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	local line = ns.Skin.Text(parent, "GameTooltipText", "text")
	line:SetPoint("TOPLEFT", row, "TOPLEFT", 28, -1)
	line:SetJustifyH("LEFT")
	line:SetJustifyV("TOP")
	line:SetText(text)
	-- (as wide as its parent, less its icon: set again as the window changes, see FitIconLines)
	line.row, line.icon = row, texture
	iconLines[#iconLines + 1] = line
	line:SetWidth(math.max(60, (parent:GetWidth() or 0) - 28))
	return row, line
end

-- Tiles ----------------------------------------------------------------------------------------------------------
-- A row made a tile: a soft card, its icon at the left of its name; laid on a grid of two columns (one when the
-- page is narrow) by PlaceTiles, each line of tiles as tall as its tallest.

local TILE_ICON, TILE_GAP, TILE_PAD = 24, 8, 10
local TILE_COLUMNS_FROM = 430 -- a page this wide (times the size of the words) holds two columns

local function TileLook(tile, icon)
	tile.tile = true
	tile.ground = tile:CreateTexture(nil, "BACKGROUND", nil, -2)
	tile.ground:SetAllPoints()
	tile.ground:SetColorTexture(1, 1, 1, 0.035)
	tile.edges = ns.Skin.Edges(tile, 1, 1, 1, 0.08)
	tile.icon = tile:CreateTexture(nil, "ARTWORK")
	tile.icon:SetSize(TILE_ICON, TILE_ICON)
	tile.icon:SetPoint("TOPLEFT", tile, "TOPLEFT", TILE_PAD, -TILE_PAD)
	tile.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	tile.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

-- A tile's height for its width: its name beside its icon, then its words or its choices.
local function TileHeight(tile, width)
	local head = TILE_ICON
	-- (the name stands centred on the icon: what of it goes under the icon counts)
	if tile.title then
		local tall = math.max(ns.Skin.LineHeight(tile.title), math.ceil(tile.title:GetStringHeight() or 0))
		head = math.max(head, math.ceil(TILE_ICON / 2 + tall / 2))
	end
	if tile.value then
		-- (a summary's tile: its two lines beside the icon, as wide as the tile leaves them)
		for _, text in ipairs({ tile.label, tile.value }) do text:SetWidth(math.max(40, width - TILE_PAD - TILE_ICON - 10 - 24)) end
		head = math.max(head, math.ceil((tile.label:GetStringHeight() or 0) + 1 + (tile.value:GetStringHeight() or 0)) - 2)
	end
	local below = 0
	if tile.choices then
		tile.choices:ClearAllPoints()
		tile.choices:SetPoint("TOPLEFT", tile, "TOPLEFT", TILE_PAD, -(TILE_PAD + head + 8))
		below = 8 + (tile.choices:GetHeight() or 26)
	elseif tile.text and tile.text:IsShown() and (tile.text:GetText() or "") ~= "" then
		tile.text:SetWidth(width - TILE_PAD * 2)
		tile.text:ClearAllPoints()
		tile.text:SetPoint("TOPLEFT", tile, "TOPLEFT", TILE_PAD, -(TILE_PAD + head + 6))
		below = 6 + math.ceil(tile.text:GetStringHeight() or 0)
	end
	return TILE_PAD + head + below + TILE_PAD + Extra()
end

-- The tiles shown, on a grid under holder's top-left, as wide as holder: holder made as tall as them all. A tile
-- whose choices need more than a column takes the whole line. most: the columns at most (2 by default); least: the
-- width a column needs (half of TILE_COLUMNS_FROM by default), times the size of the words.
local function PlaceTiles(holder, tiles, most, least)
	local width = holder:GetWidth() or 0
	local columns = math.max(1, math.min(most or 2, math.floor(width / ((least or TILE_COLUMNS_FROM / 2) * math.max(1, ns.Skin.TextScale())))))
	local column = math.floor((width - (columns - 1) * TILE_GAP) / columns)
	local y, line, at = 0, {}, 0
	local function Close()
		local tall = 0
		for _, entry in ipairs(line) do tall = math.max(tall, entry.height) end
		for _, entry in ipairs(line) do entry.tile:SetHeight(tall) end
		if line[1] then y = y + tall + TILE_GAP end
		line, at = {}, 0
	end
	for _, tile in ipairs(tiles) do
		if tile:IsShown() then
			local wide = columns > 1 and tile.choices and (tile.choices:GetWidth() or 0) + TILE_PAD * 2 > column
			local span = wide and columns or 1
			if at + span > columns then Close() end
			local w = span == columns and width or column
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", holder, "TOPLEFT", at * (column + TILE_GAP), -y)
			tile:SetWidth(w)
			line[#line + 1] = { tile = tile, height = TileHeight(tile, w) }
			at = at + span
			if at >= columns then Close() end
		end
	end
	Close()
	holder:SetHeight(math.max(1, y - TILE_GAP))
end

-- Each page: a title, a line saying what it is for, its content below. A page is as tall as its words make it and
-- scrolls in the room the window gives it (window.view).
local function Page(step, titleKey, textKey)
	local page = CreateFrame("Frame", nil, window.content)
	page:SetPoint("TOPLEFT", window.content, "TOPLEFT", 0, 0)
	page:SetPoint("TOPRIGHT", window.content, "TOPRIGHT", 0, 0)
	page:SetHeight(100)
	page:Hide()
	page.title = ns.Skin.CreateText(page, "GameTooltipHeaderText", ns.Skin.RGB("gold"))
	page.title:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.title:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	if page.title.SetWordWrap then page.title:SetWordWrap(false) end
	page.title:SetText(L[titleKey])
	page.text = ns.Skin.Text(page, "GameTooltipTextSmall", "soft")
	page.text:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -4)
	page.text:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	page.text:SetText(textKey and L[textKey] or "")
	page.rule = ns.Skin.Rule(page, false, 0.2)
	-- (the game look: the game's settings divider)
	if ns.Skin.GameWindows() then ns.Skin.GameAtlas(page.rule, "Options_HorizontalDivider", true) end
	page.rule:SetPoint("TOPLEFT", page.text, "BOTTOMLEFT", 0, -8)
	page.rule:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	pages[step] = page
	return page
end

-- Steps ---------------------------------------------------------------------------------

-- Previews --------------------------------------------------------------------------------

local function OnOff(on) return on and L.WELCOME_ON or L.WELCOME_OFF end

-- A tooltip line in two halves (what, then how, in gold).
local function Pair(left, right)
	local text = ns.Skin.COLORS.text
	return { left .. ": " .. ns.Skin.Colorize(right, "gold"), text[1], text[2], text[3] }
end

-- The character a new one would copy: the one picked, else the main one.
local likeFrom
local function LikeCandidates() return ns.CopyableCharacters() end
local function LikeWho()
	local list = LikeCandidates()
	for _, who in ipairs(list) do
		if who.key == likeFrom then return who, list end
	end
	local main = ns.MainCharacter(list)
	likeFrom = main and main.key
	return main, list
end

-- On a character not welcomed yet, while others have their settings: the choice comes first.
local function OffersLike()
	return not ns.Welcomed() and LikeCandidates()[1] ~= nil
end

local ShowStep, StepOf
local toSettings -- closing for the settings: they ask for the reload in their turn, once closed

-- The reveal key ------------------------------------------------------------------------------------------
-- Names stay quiet over heads: a key held shows them all. Told on the first page, and set right there (the
-- game's own key binding, saved as the game saves it).

local function RevealKey()
	local key = GetBindingKey and GetBindingKey(REVEAL)
	return type(key) == "string" and key ~= "" and key or nil
end

local function KeyWords(key) return ns.Skin.KeyText(key) end

-- The reveal on this key (as the Keys page sets one: SettingsWindow.lua's ns.SetKey): true, or false and the
-- action the key does already (asked first, as on the Keys page).
function ns.SetRevealKey(key)
	if type(key) ~= "string" or key == "" or InCombatLockdown() then return false end
	-- (a controller's button the game needs, or its bars: the Keys page asks, not here)
	if ns.Skin.IsPadKey(key) then
		local free, shared = ns.PadKeyFree(key)
		if free ~= true or shared then
			ns.Tell(L.KEYS_PAD_KEPT)
			return false
		end
	end
	local action = GetBindingAction and GetBindingAction(key)
	if type(action) == "string" and action ~= "" and action ~= REVEAL then return false, action end
	return ns.SetKey(REVEAL, key)
end

-- A card: the key told (or none yet), a button to choose it; the next key pressed is the one (Escape: no change).
local function RevealCard(parent, anchor)
	local card = ns.Skin.Panel(parent)
	card:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -18)
	card:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
	card:SetHeight(REVEAL_HEIGHT)
	local icon = ns.Skin.Icon(card, 34)
	-- (held to the top as its words are: their height is counted from there)
	icon:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -(REVEAL_HEIGHT - 34) / 2)
	icon:Set(REVEAL_ICON)
	local button, listener
	local title = ns.Skin.Text(card, "GameTooltipText", "gold")
	local text = ns.Skin.Text(card, "GameTooltipTextSmall", "soft")
	local function Refresh()
		local key = RevealKey()
		title:SetText(key and L.WELCOME_REVEAL_BOUND:format(KeyWords(key)) or L.WELCOME_REVEAL_TITLE)
		local listening = listener and listener:Listening()
		-- (a controller in use: one of its buttons, said so)
		text:SetText((listening and (U.UsingPad() and L.KEYS_PAD_PRESS or L.WELCOME_REVEAL_PRESS_DESC)) or (key and (U.UsingPad() and L.WELCOME_REVEAL_BOUND_DESC_PAD or L.WELCOME_REVEAL_BOUND_DESC))
			or L.WELCOME_REVEAL_DESC)
		button:SetText(listening and L.WELCOME_REVEAL_PRESS or (key and L.WELCOME_REVEAL_CHANGE or L.WELCOME_REVEAL_PICK))
		button:Fit()
	end
	button = ns.Skin.Button(card, L.WELCOME_REVEAL_PICK, function()
		-- (keys are never set in a fight)
		if not listener:Listening() and InCombatLockdown() then return ns.Skin.Play("refuse") end
		listener:Set(not listener:Listening())
	end, nil, 120)
	button:SetHeight(26)
	button:SetPoint("RIGHT", card, "RIGHT", -12, 0)
	-- (the kit's listening: Escape, the modifiers, a fight, one at a time; your keys are never taken in a fight)
	listener = ns.Skin.KeyListener(button, { onChange = Refresh, onKey = function(full)
		local done, other = ns.SetRevealKey(full)
		if done then
			ns.Skin.Play("confirm")
		elseif other then
			-- (another action's key: asked first, as on the Keys page)
			ns.Skin.Ask(L.SETTINGS_KEY_TAKEN:format(KeyWords(full), ns.Skin.BindingName(other), ns.Skin.BindingName(REVEAL)), function()
				if ns.SetKey(REVEAL, full) then ns.Skin.Play("confirm") end
				Refresh()
			end)
		else
			ns.Skin.Play("refuse")
		end
		Refresh()
	end })
	title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 0)
	title:SetPoint("RIGHT", button, "LEFT", -12, 0)
	title:SetJustifyH("LEFT")
	text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	text:SetPoint("RIGHT", button, "LEFT", -12, 0)
	text:SetJustifyH("LEFT")
	text:SetJustifyV("TOP")
	card.title, card.text, card.base, card.bottomPad = title, text, REVEAL_HEIGHT, 19
	wrapCards[#wrapCards + 1] = card
	card.Refresh, card.button = Refresh, button
	Refresh()
	return card
end

local function IntroPage()
	local page = Page("intro", "WELCOME_TITLE")
	page.title:SetFontObject(ns.Skin.FontFor("GameFontNormalHuge"))
	page.title:SetTextColor(ns.Skin.COLORS.gold[1], ns.Skin.COLORS.gold[2], ns.Skin.COLORS.gold[3])
	page.text:SetFontObject(ns.Skin.FontFor("GameTooltipText"))
	page.text:SetTextColor(unpack(ns.Skin.COLORS.text))
	page.text:SetText(L.WELCOME_INTRO)
	-- The first character: who you are (your portrait, your class and level), then what Wanderer is about, a card each.
	local first = CreateFrame("Frame", nil, page)
	first:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 0, 0)
	first:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	local hero = CreateFrame("Frame", nil, first)
	hero:SetPoint("TOPLEFT", first, "TOPLEFT", 0, -16)
	hero:SetPoint("RIGHT", first, "RIGHT", 0, 0)
	hero:SetHeight(HERO_SIZE)
	hero.portrait = ns.Skin.RoundPortrait(hero, HERO_SIZE - 4)
	hero.portrait:SetPoint("LEFT", hero, "LEFT", 2, 0)
	hero.portrait.ring:SetShown(hero.portrait.ringShown)
	hero.name = ns.Skin.CreateText(hero, "GameTooltipHeaderText", ns.Skin.RGB("gold"))
	hero.name:SetPoint("BOTTOMLEFT", hero.portrait, "RIGHT", 16, 2)
	hero.name:SetPoint("RIGHT", hero, "RIGHT", 0, 0)
	hero.who = ns.Skin.Text(hero, "GameTooltipText", "soft")
	hero.who:SetPoint("TOPLEFT", hero.portrait, "RIGHT", 16, -2)
	hero.who:SetPoint("RIGHT", hero, "RIGHT", 0, 0)
	for _, text in ipairs({ hero.name, hero.who }) do
		text:SetJustifyH("LEFT")
		if text.SetWordWrap then text:SetWordWrap(false) end
	end
	local ahead = ns.Skin.Caps(first, L.WELCOME_CAPTION_AHEAD, "kicker")
	ahead:SetPoint("TOPLEFT", hero, "BOTTOMLEFT", 0, -18)
	local features = CreateFrame("Frame", nil, first)
	features:SetPoint("TOPLEFT", ahead, "BOTTOMLEFT", 0, -8)
	features:SetPoint("RIGHT", first, "RIGHT", 0, 0)
	local featureTiles = {}
	for _, line in ipairs(HIGHLIGHTS) do
		local tile = CreateFrame("Frame", nil, first)
		TileLook(tile, line[1])
		tile.text = ns.Skin.Text(tile, "GameTooltipText", "text")
		tile.text:SetPoint("TOPLEFT", tile.icon, "BOTTOMLEFT", 0, -8)
		tile.text:SetJustifyH("LEFT")
		if tile.text.SetWordWrap then tile.text:SetWordWrap(true) end
		tile.text:SetText(L[line[2]])
		featureTiles[#featureTiles + 1] = tile
	end
	local reveal = RevealCard(first, features)
	-- Then the choice: be guided through the steps, or keep what Wanderer advises and see it at the end.
	local start = ns.Skin.Caps(first, L.WELCOME_CAPTION_START, "kicker")
	start:SetPoint("TOPLEFT", reveal, "BOTTOMLEFT", 0, -18)
	local guide = Card(first, L.WELCOME_GUIDE, L.WELCOME_GUIDE_DESC, APART_HEIGHT)
	guide:SetPoint("TOPLEFT", start, "BOTTOMLEFT", 0, -8)
	guide:SetPoint("RIGHT", first, "CENTER", -CARD_GAP / 2, 0)
	guide:SetScript("OnClick", function()
		ns.Skin.Play("click")
		ShowStep(2)
	end)
	local quick = Card(first, L.WELCOME_QUICK, L.WELCOME_QUICK_DESC, APART_HEIGHT)
	-- (beside the first, top to top: a corner on the window's middle would set its height too)
	quick:SetPoint("TOPLEFT", guide, "TOPRIGHT", CARD_GAP, 0)
	quick:SetPoint("RIGHT", first, "RIGHT", 0, 0)
	quick:SetScript("OnClick", function()
		ns.Skin.Play("confirm")
		ShowStep(#STEPS)
	end)
	guide.peers = { guide, quick }
	quick.peers = guide.peers
	-- Another one: like your main character, or set up apart.
	local alt = CreateFrame("Frame", nil, page)
	alt:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 0, 0)
	alt:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	local like = Card(alt, "", L.WELCOME_LIKE_DESC, LIKE_HEIGHT)
	like:SetPoint("TOPLEFT", alt, "TOPLEFT", 0, -14)
	like:SetPoint("RIGHT", alt, "RIGHT", 0, 0)
	like.facts = ns.Skin.Text(like, "GameTooltipTextSmall", "muted")
	like.facts:SetPoint("BOTTOMLEFT", like, "BOTTOMLEFT", 10, 8)
	like.facts:SetPoint("RIGHT", like, "RIGHT", -10, 0)
	like.facts:SetJustifyH("LEFT")
	if like.facts.SetWordWrap then like.facts:SetWordWrap(false) end
	like.text:SetPoint("BOTTOMRIGHT", like, "BOTTOMRIGHT", -10, 24)
	like.bottomPad = 26
	like.Preview = function()
		local who = LikeWho()
		local profile = who and ns.root.profiles[ns.CharacterProfile(who.key) or ""]
		if type(profile) ~= "table" then return end
		local lines = { L.WELCOME_LIKE_TIP:format(who.name) }
		for _, entry in ipairs(LIKE_PREVIEW) do lines[#lines + 1] = Pair(L[entry[2]], OnOff(ns.PlaystyleValueOf(profile, entry[1]))) end
		for _, look in ipairs({ FADE, LOOKS[1], LOOKS[2] }) do lines[#lines + 1] = Pair(L[look[1]], LookWords(look, look[2](profile))) end
		local places = type(ns.root.placeProfiles) == "table" and ns.root.placeProfiles[who.key]
		lines[#lines + 1] = Pair(L.WELCOME_PLACES, OnOff(type(places) == "table" and next(places) ~= nil))
		lines[#lines + 1] = { L.WELCOME_LIKE_COPY, ns.Skin.RGB("muted") }
		return lines
	end
	like:SetScript("OnClick", function()
		if not likeFrom or not ns.CopyCharacterSettings(likeFrom) then
			ns.Skin.Play("refuse")
			return
		end
		ns.Skin.Play("confirm")
		ShowStep(#STEPS)
	end)
	-- Another one to copy, picked from the list (remembered as your main).
	local pickRow = CreateFrame("Frame", nil, alt)
	pickRow:SetPoint("TOPLEFT", like, "BOTTOMLEFT", 0, -8)
	pickRow:SetPoint("RIGHT", alt, "RIGHT", 0, 0)
	local pickLabel = ns.Skin.Text(pickRow, "GameTooltipTextSmall", "muted")
	pickLabel:SetPoint("TOPLEFT", pickRow, "TOPLEFT", 4, -6)
	if pickLabel.SetWordWrap then pickLabel:SetWordWrap(false) end
	pickLabel:SetText(L.WELCOME_LIKE_PICK)
	local pick = ns.Skin.Dropdown(pickRow, function()
		local choices = {}
		for _, who in ipairs(LikeCandidates()) do
			choices[#choices + 1] = { id = who.key, label = who.level and L.WELCOME_LIKE_ENTRY:format(who.name, who.level) or who.name }
		end
		return choices
	end, function() return likeFrom end, function(key)
		likeFrom = key
		ns.SetMainCharacter(key, true)
		ns.RefreshWelcome()
	end, nil, 160, 380, L.WELCOME_LIKE_PICK_DESC)
	pick:SetHeight(24)
	local apart = Card(alt, L.WELCOME_APART, L.WELCOME_APART_DESC, APART_HEIGHT)
	apart:SetScript("OnClick", function()
		ns.Skin.Play("click")
		ShowStep(2)
	end)
	page.like, page.apart, page.pick = like, apart, pick
	refreshers.intro = function()
		local who = OffersLike() and LikeWho()
		first:SetShown(not who)
		alt:SetShown(who and true or false)
		page.text:SetText(who and L.WELCOME_ALT_INTRO or L.WELCOME_INTRO)
		if not who then
			guide:SetChosen(false)
			quick:SetChosen(false)
			-- (you: your portrait, your name, your class and level)
			if SetPortraitTexture then pcall(SetPortraitTexture, hero.portrait, "player") end
			hero.name:SetText(U.Safe(UnitName, "player") or "")
			local class = U.Safe(UnitClass, "player")
			local level = U.Safe(UnitLevel, "player")
			hero.who:SetText(class and level and L.WELCOME_HERO:format(class, level) or "")
			PlaceTiles(features, featureTiles, 3, 160)
			return reveal.Refresh()
		end
		like.title:SetText(L.WELCOME_LIKE:format(who.name))
		local facts = {}
		if who.level then facts[#facts + 1] = L.WELCOME_LIKE_LEVEL:format(who.level) end
		if who.seen then facts[#facts + 1] = U.AgoWords(time() - who.seen) end
		like.facts:SetText(table.concat(facts, U.SEPARATOR))
		like:SetChosen(false)
		apart:SetChosen(false)
		pick:Refresh()
		-- (beside its words, or under them when a long name asks for the whole row)
		local left = 4 + math.ceil(U.Measure(pickLabel, "GetStringWidth", 40)) + 10
		local under = pick:GetWidth() > (pickRow:GetWidth() or 0) - left
		local top = under and 6 + ns.Skin.LineHeight(pickLabel) + 4 or 1
		pick:ClearAllPoints()
		pick:SetPoint("TOPLEFT", pickRow, "TOPLEFT", under and 4 or left, -top)
		pickRow:SetHeight(top + 25)
		Within(pick, pickRow, under and 4 or left)
		-- (the list only when there is another one to pick)
		local several = #LikeCandidates() > 1
		pickRow:SetShown(several)
		apart:ClearAllPoints()
		apart:SetPoint("TOPLEFT", several and pickRow or like, "BOTTOMLEFT", 0, several and -14 or -CARD_GAP)
		apart:SetPoint("RIGHT", alt, "RIGHT", 0, 0)
	end
end

-- The look: the label's style, then the unit frames' (UnitFrames.lua): offered as cards, nothing chosen for you
-- (the game's own frames until one is picked).
local LookRow -- (made further down, with the screen's rows)
local function LookPage()
	local page = Page("look", "WELCOME_STEP_LOOK", "WELCOME_LOOK_DESC")
	-- First, how Wanderer's windows are drawn: its own look or the game's (seen after a reload, asked then).
	local windows = LookRow(page, { "WINDOW_LOOK", ns.WindowLook, ns.SetWindowLook, keys = { "wanderer", "game" }, words = "WINDOW_LOOK_" }, page.rule)
	local grid = ns.CreateThemeGrid(page, { columns = 3, cardHeight = 96, quiet = true })
	local caption = ns.Skin.Caps(page, L.WELCOME_UNIT_FRAMES, "kicker")
	caption:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 0, -12)
	caption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	local frames = ns.UnitFramesCards(page, { withGame = true, cardHeight = 74 })
	refreshers.look = function()
		local width = page:GetWidth() > 0 and page:GetWidth() or WIDTH - 2 * (ns.Skin.Margin() + 8)
		windows:Refresh()
		grid:Layout(windows, width, 8)
		grid:Refresh()
		caption:ClearAllPoints()
		caption:SetPoint("TOPLEFT", windows, "BOTTOMLEFT", 0, -(8 + grid:Height() + 14))
		caption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
		frames:Layout(caption, width, 8)
		frames:Refresh()
	end
end

-- The way you play: six cards (Playstyles.lua), a click applies one at once (the character is new: nothing
-- asked), another click switches cleanly; keys 1 to 6 too. The panel under them tells the one under the mouse.
local function PlayPage()
	local page = Page("play", "WELCOME_STEP_PLAY", "WELCOME_PLAY_DESC")
	local function Pick(key)
		if ns.ApplyPlaystyle(key) then ns.Skin.Play("click") else ns.Skin.Play("refuse") end
	end
	local grid = ns.CreatePlaystyleGrid(page, {
		keys = true, recommend = true, onPick = Pick,
		-- (the extensions' page, when it is one of the steps)
		onGet = function()
			for index, key in ipairs(STEPS) do
				if key == "extensions" then
					ns.Skin.Play("click")
					return ShowStep(index)
				end
			end
		end,
	})
	page.grid = grid
	-- Keys 1 to 6 pick a card while the page shows; every other key goes on to the game. Out of a fight only.
	local function Listen(on)
		if page.EnableKeyboard then page:EnableKeyboard(on and true or false) end
		if on and page.SetPropagateKeyboardInput then pcall(page.SetPropagateKeyboardInput, page, true) end
	end
	page:SetScript("OnKeyDown", function(self, key)
		if InCombatLockdown() then return end
		local index = not (IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown()) and tonumber(key)
		local way = index and ns.PLAYSTYLE_ORDER[index]
		if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, not way) end
		if way then Pick(way) end
	end)
	page:SetScript("OnKeyUp", function(self)
		if not InCombatLockdown() and self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
	end)
	page:SetScript("OnShow", function() Listen(not InCombatLockdown()) end)
	page:SetScript("OnHide", function() Listen(false) end)
	page:RegisterEvent("PLAYER_REGEN_DISABLED")
	page:RegisterEvent("PLAYER_REGEN_ENABLED")
	page:SetScript("OnEvent", function(self, event) Listen(event == "PLAYER_REGEN_ENABLED" and self:IsShown()) end)
	refreshers.play = function()
		local width = page:GetWidth() > 0 and page:GetWidth() or WIDTH - 2 * (ns.Skin.Margin() + 8)
		grid:Layout(page.rule, width, 10)
	end
end

-- A switch: a quiet row, checked when on; get() and set(on). icon: made a tile with this icon (placed by PlaceTiles,
-- its short words under its name, the whole in its tooltip).
local function RowSwitch(page, key, get, set, previous, descKey, icon)
	local row = CreateFrame("Button", nil, page)
	row:SetHeight(ROW_HEIGHT)
	if not icon then
		row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, previous == page.rule and -10 or -4)
		row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	end
	row.hover = row:CreateTexture(nil, "BACKGROUND")
	row.hover:SetAllPoints()
	ns.Skin.HoverTint(row.hover)
	row.hover:Hide()
	-- The kit's check box (the whole row answers the clicks).
	row.check = ns.Skin.Check(row, "", get, set)
	row.check:EnableMouse(false)
	row.check:SetWidth(row.check.box:GetWidth())
	row.check:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -6)
	row.title = ns.Skin.CreateText(row, "GameTooltipText")
	row.title:SetPoint("TOPLEFT", row.check.box, "TOPRIGHT", 10, 1)
	row.title:SetPoint("RIGHT", row, "RIGHT", -8, 0)
	row.text = ns.Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.text:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
	row.text:SetPoint("RIGHT", row, "RIGHT", -8, 0)
	if row.title.SetWordWrap then row.title:SetWordWrap(false) end
	if icon then
		-- (a tile: the icon, the name, the box at the right; the short words under them)
		TileLook(row, icon)
		row.check:ClearAllPoints()
		row.check:SetPoint("TOPRIGHT", row, "TOPRIGHT", -TILE_PAD, -TILE_PAD)
		row.title:ClearAllPoints()
		row.title:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
		row.title:SetPoint("RIGHT", row.check, "LEFT", -8, 0)
		row.title:SetJustifyH("LEFT")
		row.text:ClearAllPoints()
		row.text:SetPoint("TOPLEFT", row.icon, "BOTTOMLEFT", 0, -6)
		row.text:SetJustifyH("LEFT")
		if row.text.SetWordWrap then row.text:SetWordWrap(true) end
	else
		WrapRow(row)
	end
	row.title:SetText(L[key])
	row.text:SetText(U.PadWords(L, descKey or (key .. "_DESC")))
	function row:Refresh()
		local on = get() and true or false
		self.text:SetText(U.PadWords(L, descKey or (key .. "_DESC")))
		self.check:Refresh()
		local c = ns.Skin.COLORS[on and "text" or "soft"]
		self.title:SetTextColor(c[1], c[2], c[3])
		-- (a tile on: its edge in gold)
		if self.edges then self.edges.Color(ns.Skin.RGB("gold", on and 0.35 or 0.08)) end
		if self.icon then self.icon:SetDesaturated(not on) end
	end
	row:SetScript("OnClick", function(self)
		set(not get())
		self:Refresh()
		ns.Skin.Play("click")
	end)
	row:SetScript("OnEnter", function(self)
		self.hover:Show()
		ns.Skin.ShowTip(self, { L[key], U.PadWords(L, key .. "_DESC") }, "ANCHOR_RIGHT")
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:Hide()
		ns.Skin.HideTip(self)
	end)
	return row
end

-- A switch bound to a setting of the profile ("world.cleanMinimap").
local function SwitchRow(page, path, key, previous, descKey, icon)
	local section, field = U.SplitPath(path)
	return RowSwitch(page, key, function() return ns.db[section][field] end, function(on)
		ns.ChangeEverywhere(function() ns.db[section][field] = on end)
		ns.RefreshAll()
	end, previous, descKey, icon)
end

-- A look chosen among three (the game's, discreet, Wanderer's style): its name and line at the left, the choices
-- at the right, the one now in gold. icon: made a tile (its choices under its name, its words in its tooltip).
function LookRow(page, look, previous, icon)
	local row = CreateFrame("Frame", nil, page)
	row:SetHeight(ROW_HEIGHT)
	if not icon then
		row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -4)
		row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	end
	local list = {}
	for _, key in ipairs(look.keys or ns.LOOK_CHOICES) do list[#list + 1] = { key, LookWords(look, key) } end
	row.choices = ns.Skin.Choices(row, list, function(value)
		ns.ChangeEverywhere(function() look[3](value) end)
		ns.RefreshAll()
	end, 26)
	row.choices:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	row.title = ns.Skin.Text(row, "GameTooltipText", "text")
	row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -7)
	row.title:SetPoint("RIGHT", row.choices, "LEFT", -12, 0)
	row.text = ns.Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.text:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
	row.text:SetPoint("RIGHT", row.choices, "LEFT", -12, 0)
	for _, text in ipairs({ row.title, row.text }) do text:SetJustifyH("LEFT") end
	if row.title.SetWordWrap then row.title:SetWordWrap(false) end
	if icon then
		-- (a tile: the icon and the name, the choices under them; the words in the tooltip only)
		TileLook(row, icon)
		row.title:ClearAllPoints()
		row.title:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
		-- (its right end on the icon's line too: never on the tile's middle)
		row.title:SetPoint("RIGHT", row, "TOPRIGHT", -TILE_PAD, -(TILE_PAD + TILE_ICON / 2))
		row.text:Hide()
		row.choices:ClearAllPoints()
		row.choices:SetPoint("TOPLEFT", row.icon, "BOTTOMLEFT", 0, -8)
	else
		WrapRow(row)
	end
	row.title:SetText(L[look[1]])
	row.text:SetText(L[look[1] .. "_DESC"])
	-- (taken by an extension of the family: its "Done by" line, in place of the description)
	local function Taken() return look.yield and ns.YieldText(look.yield) or nil end
	local function Tip() return { L[look[1]], Taken() or L[look[1] .. "_DESC"] } end
	row:EnableMouse(true)
	ns.Skin.Tooltip(row, Tip)
	-- (a controller stops on the choices, never on the line: told there too, greyed or not)
	for _, button in ipairs(row.choices.buttons) do
		if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
		ns.Skin.Tooltip(button, Tip)
	end
	function row:Refresh()
		self.choices:Select(look[2]())
		local taken = Taken()
		self:SetAlpha(taken and 0.45 or 1)
		for _, button in ipairs(self.choices.buttons) do
			button:SetEnabled(not taken)
			button.padTip = taken and true or nil
		end
		self.text:SetText(taken or L[look[1] .. "_DESC"])
	end
	return row
end

-- Your screen: lighter (its switches, then the fade's choice of three), then its look (the bar, the movable
-- windows, the minimap's and the quest tracker's looks), each group under its name.
-- A small picture of the screen over the tiles: where each piece stands, the ones the tile under the mouse
-- changes lit in gold. { key, left, top, width, height (shares of the picture), round }.
local SCREEN_ZONES = {
	{ "bar", 0.01, 0.04, 0.22, 0.08 }, { "portraits", 0.01, 0.16, 0.2, 0.2 }, { "icons", 0.77, 0.04, 0.1, 0.13 },
	{ "minimap", 0.885, 0.04, 0.105, 0.32, true }, { "tracker", 0.84, 0.41, 0.15, 0.32 }, { "window", 0.36, 0.06, 0.28, 0.4 },
	{ "scene", 0.3, 0.52, 0.4, 0.27 }, { "chat", 0.01, 0.6, 0.26, 0.36 }, { "bars", 0.33, 0.84, 0.34, 0.13 },
}
local SCREEN_HEIGHT = 118
-- What each tile's setting changes on the screen.
local SCREEN_LIT = {
	GATHER_ICONS = { "icons" }, TRAVEL_ENABLE = { "bar", "portraits", "bars", "chat", "minimap", "tracker" },
	SCENE_ENABLE = { "scene" }, CINEMA_MODE = { "portraits", "bars" }, BAR_SHOW = { "bar" }, MOVE_FRAMES = { "window" },
	MINIMAP_LOOK = { "minimap" }, TRACKER_LOOK = { "tracker" },
}
-- The tiles' icons and short words (the whole in their tooltips).
local SCREEN_ICONS = {
	GATHER_ICONS = "INV_Misc_Bag_10", TRAVEL_ENABLE = "Ability_Mount_Gryphon_01", SCENE_ENABLE = "INV_Misc_Note_06",
	CINEMA_MODE = "Spell_Nature_Sleep", BAR_SHOW = "INV_Banner_02", MOVE_FRAMES = "INV_Crate_01",
	MINIMAP_LOOK = "INV_Misc_Map_01", TRACKER_LOOK = "INV_Misc_Book_09",
}
local SCREEN_SHORT = { GATHER_ICONS = "WELCOME_SHORT_ICONS", TRAVEL_ENABLE = "WELCOME_SHORT_TRAVEL", SCENE_ENABLE = "WELCOME_SHORT_SCENE" }

local function ScreenPicture(page)
	local picture = CreateFrame("Frame", nil, page)
	picture:SetHeight(SCREEN_HEIGHT)
	local ground = picture:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(0, 0, 0, 0.35)
	ns.Skin.Edges(picture, 1, 1, 1, 0.08)
	picture.zones = {}
	for _, spec in ipairs(SCREEN_ZONES) do
		local zone = CreateFrame("Frame", nil, picture)
		zone.ground = zone:CreateTexture(nil, "ARTWORK")
		zone.ground:SetAllPoints()
		zone.edges = ns.Skin.Edges(zone, 1, 1, 1, 0.1)
		if spec[6] then
			zone.ground:SetTexture("Interface\\Buttons\\WHITE8X8")
			ns.Skin.RoundMask(zone, zone.ground)
			for _, edge in ipairs(zone.edges) do edge:Hide() end
		end
		zone.label = ns.Skin.Text(zone, "GameFontHighlightSmall", "muted")
		zone.label:SetPoint(spec[6] and "CENTER" or "TOPLEFT", zone, spec[6] and "CENTER" or "TOPLEFT", spec[6] and 0 or 4, spec[6] and 0 or -3)
		if zone.label.SetWordWrap then zone.label:SetWordWrap(false) end
		zone.label:SetText(L["WELCOME_ZONE_" .. spec[1]:upper()])
		zone.spec = spec
		picture.zones[spec[1]] = zone
	end
	-- Each zone at its share of the picture's size.
	function picture:Arrange()
		local w, h = self:GetWidth() or 0, self:GetHeight() or 0
		for _, zone in pairs(self.zones) do
			local spec = zone.spec
			zone:ClearAllPoints()
			zone:SetPoint("TOPLEFT", self, "TOPLEFT", math.floor(spec[2] * w), -math.floor(spec[3] * h))
			zone:SetSize(math.floor(spec[4] * w), math.floor(spec[5] * h))
			zone.label:SetWidth(math.max(10, zone:GetWidth() - 6))
			-- (a name too long for its zone: none, the zone alone)
			zone.label:SetShown(U.Measure(zone.label, "GetUnboundedStringWidth", 40) <= zone:GetWidth() - 6)
		end
	end
	-- The zones a tile changes lit (nil: none).
	function picture:Light(key)
		local lit = {}
		for _, name in ipairs(key and SCREEN_LIT[key] or {}) do lit[name] = true end
		for name, zone in pairs(self.zones) do
			local on = lit[name]
			local c = ns.Skin.COLORS[on and "gold" or "text"]
			-- (the round one: its white picture tinted, so its mask keeps it round)
			if zone.spec[6] then zone.ground:SetVertexColor(c[1], c[2], c[3], on and 0.22 or 0.06)
			else zone.ground:SetColorTexture(c[1], c[2], c[3], on and 0.16 or 0.04) end
			zone.edges.Color(c[1], c[2], c[3], on and 0.8 or 0.1)
			local words = ns.Skin.COLORS[on and "gold" or "muted"]
			zone.label:SetTextColor(words[1], words[2], words[3])
		end
	end
	picture:Light(nil)
	return picture
end

local function ScreenPage()
	local page = Page("screen", "WELCOME_STEP_SCREEN", "WELCOME_SCREEN_DESC")
	local function Caption(text, anchor, gap)
		local caption = ns.Skin.Caps(page, text, "kicker")
		caption:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -gap)
		caption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
		caption:SetJustifyH("LEFT")
		if caption.SetWordWrap then caption:SetWordWrap(false) end
		return caption
	end
	local picture = ScreenPicture(page)
	picture:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 0, -12)
	picture:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	-- (a tile under the mouse, or one of its choices: its place lit on the picture)
	local function Watch(tile, key)
		local function Enter() picture:Light(key) end
		local function Leave() picture:Light(nil) end
		tile:HookScript("OnEnter", Enter)
		tile:HookScript("OnLeave", Leave)
		for _, button in ipairs(tile.choices and tile.choices.buttons or {}) do
			button:HookScript("OnEnter", Enter)
			button:HookScript("OnLeave", Leave)
		end
	end
	local function Icon(key) return "Interface\\Icons\\" .. (SCREEN_ICONS[key] or "INV_Misc_QuestionMark") end
	local rows, lighter, look = {}, {}, {}
	local function Group(caption)
		local holder = CreateFrame("Frame", nil, page)
		holder:SetPoint("TOPLEFT", caption, "BOTTOMLEFT", 0, -8)
		holder:SetPoint("RIGHT", page, "RIGHT", 0, 0)
		return holder
	end
	local first = Caption(L.WELCOME_STEP_INTERFACE, picture, 14)
	for _, entry in ipairs(INTERFACE) do
		local tile = SwitchRow(page, entry[1], entry[2], nil, SCREEN_SHORT[entry[2]], Icon(entry[2]))
		Watch(tile, entry[2])
		lighter[#lighter + 1], rows[#rows + 1] = tile, tile
	end
	local fade = LookRow(page, FADE, nil, Icon(FADE[1]))
	Watch(fade, FADE[1])
	lighter[#lighter + 1], rows[#rows + 1] = fade, fade
	local lighterHolder = Group(first)
	local second = Caption(L.WELCOME_STEP_APPEARANCE, lighterHolder, 14)
	for _, entry in ipairs(APPEARANCE) do
		local tile = SwitchRow(page, entry[1], entry[2], nil, entry[3], Icon(entry[2]))
		Watch(tile, entry[2])
		look[#look + 1], rows[#rows + 1] = tile, tile
	end
	for _, entry in ipairs(LOOKS) do
		local tile = LookRow(page, entry, nil, Icon(entry[1]))
		Watch(tile, entry[1])
		look[#look + 1], rows[#rows + 1] = tile, tile
	end
	local lookHolder = Group(second)
	refreshers.screen = function()
		for _, row in ipairs(rows) do row:Refresh() end
		picture:Arrange()
		PlaceTiles(lighterHolder, lighter)
		PlaceTiles(lookHolder, look)
	end
end

-- The game's picture (Image.lua): yours as it is (chosen, nothing written), or one of the four presets, seen at
-- once behind the window; then the settings seen the most, and the way to all of them.
local function ImagePage()
	local page = Page("image", "WELCOME_STEP_IMAGE", "WELCOME_IMAGE_DESC")
	local cards, previous = {}, page.rule
	local function Choice(title, text, value, onClick)
		local card = Card(page, title, text, IMAGE_HEIGHT)
		card:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, previous == page.rule and -8 or -IMAGE_GAP)
		card:SetPoint("RIGHT", page, "RIGHT", 0, 0)
		card.value = value
		card:SetScript("OnClick", function()
			-- (Wanderer off: nothing written, nothing remembered)
			if ns.SettingsRowNeeds({ needs = ns.IMAGE_NEEDS }) then return end
			ns.Skin.Play("click")
			onClick()
			ns.RefreshWelcome()
		end)
		cards[#cards + 1] = card
		previous = card
	end
	Choice(L.WELCOME_IMAGE_KEEP, L.WELCOME_IMAGE_KEEP_DESC, nil, function()
		ImageTaken()
		ns.ImageBack(imageBefore)
		-- (a preset still in place from before: "yours" means the game as you had set it)
		if ns.ImagePresetNow() then
			ns.RestoreImage()
			imageBefore = ns.ImageChoices()
		end
	end)
	for index, key in ipairs(ns.IMAGE_PRESETS) do
		Choice(L[key], L["WELCOME_" .. key .. "_DESC"], tostring(index), function()
			ImageTaken()
			ns.SetImagePreset(index)
		end)
	end
	local caption = ns.Skin.Caps(page, L.WELCOME_IMAGE_MOST, "kicker")
	caption:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -12)
	caption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	caption:SetJustifyH("LEFT")
	previous = caption
	local rows = {}
	for _, cvar in ipairs(IMAGE_SHOWN) do
		local setting = ns.ImageRow(cvar)
		if setting then
			local row = CreateFrame("Frame", nil, page)
			row:SetHeight(24)
			row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
			row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
			row.control = ns.Skin.Slider(row, setting, function(value)
				setting.set(value)
				ns.RefreshWelcome()
			end)
			row.control:SetPoint("RIGHT", row, "RIGHT", -6, 0)
			row.title = ns.Skin.Text(row, "GameTooltipText", "text")
			row.title:SetPoint("LEFT", row, "LEFT", 6, 0)
			row.title:SetPoint("RIGHT", row.control, "LEFT", -12, 0)
			row.title:SetJustifyH("LEFT")
			if row.title.SetWordWrap then row.title:SetWordWrap(false) end
			row.title:SetText(setting.label)
			row:EnableMouse(true)
			ns.Skin.Tooltip(row, { setting.label, setting.desc })
			if row.control.slider then ns.Skin.Tooltip(row.control.slider, { setting.label, setting.desc }) end
			row.setting = setting
			rows[#rows + 1] = row
			previous = row
		end
	end
	local all = ns.Skin.Button(page, L.WELCOME_IMAGE_ALL, function()
		toSettings = true
		window:Hide()
		ns.OpenOptions("image")
	end, nil, 160)
	all:SetHeight(24)
	all:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -10)
	ns.Skin.Tooltip(all, L.WELCOME_IMAGE_ALL_DESC)
	page.cards, page.rows, page.all = cards, rows, all
	refreshers.image = function()
		local taken = ImageTaken()
		local lacks = ns.SettingsRowNeeds({ needs = ns.IMAGE_NEEDS })
		page.text:SetText(lacks or L.WELCOME_IMAGE_DESC)
		for _, card in ipairs(cards) do
			card:SetChosen(card.value == taken)
			card:SetEnabled(not lacks)
			card:SetAlpha(lacks and 0.45 or 1)
		end
		for _, row in ipairs(rows) do
			row.control:Set(row.setting.get())
			row.control:SetUsable(not lacks)
			row:SetAlpha(lacks and 0.45 or 1)
		end
	end
end

-- What is this character's own: how you play it, the profiles by place, the layout of the bars and the
-- bars shown (the game keeps an active layout for each character).
local function CharacterPage()
	local page = Page("character", "WELCOME_STEP_CHARACTER", "WELCOME_CHARACTER_DESC")
	local playRow = CreateFrame("Frame", nil, page)
	playRow:SetHeight(26)
	playRow:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 0, -6)
	playRow:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	local playLabel = ns.Skin.CreateText(playRow, "GameTooltipText")
	playLabel:SetPoint("LEFT", playRow, "LEFT", 6, 0)
	playLabel:SetText(L.PLAY_CHOICE)
	if playLabel.SetWordWrap then playLabel:SetWordWrap(false) end
	local play = ns.Skin.Dropdown(playRow, ns.PlayChoices, function() return ns.PlayChoice() end, function(id) ns.PlayChoice(id) end,
		L.PLAY_CHOICE_PICK, 160, nil, L.PLAY_CHOICE_DESC)
	play:SetHeight(24)
	-- (the profile on its own line under it: two lists side by side would leave the window in some languages)
	local profileRow = CreateFrame("Frame", nil, page)
	profileRow:SetHeight(26)
	profileRow:SetPoint("TOPLEFT", playRow, "BOTTOMLEFT", 0, -4)
	profileRow:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	local profileLabel = ns.Skin.CreateText(profileRow, "GameTooltipText")
	profileLabel:SetPoint("LEFT", profileRow, "LEFT", 6, 0)
	profileLabel:SetText(L.PROFILE)
	if profileLabel.SetWordWrap then profileLabel:SetWordWrap(false) end
	local profile = ns.Skin.Dropdown(profileRow, function()
		local choices = {}
		for _, name in ipairs(ns.ListProfiles()) do choices[#choices + 1] = { id = name, label = name } end
		return choices
	end, function() return ns.profileName end, function(name)
		ns.SetProfile(name)
		ns.RefreshWelcome()
	end, nil, 160, 220, L.PROFILE_DESC)
	profile:SetHeight(24)
	local places = RowSwitch(page, "WELCOME_PLACES", function() return next(ns.PlaceProfiles()) ~= nil end, function(on)
		if on then ns.MakePlaceProfiles() else ns.ClearPlaceProfiles() end
	end, profileRow)
	local layoutCaption = ns.Skin.Text(page, "GameTooltipTextSmall", "label")
	layoutCaption:SetPoint("TOPLEFT", places, "BOTTOMLEFT", 6, -8)
	layoutCaption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	layoutCaption:SetJustifyH("LEFT")
	layoutCaption:SetText(L.SECTION_LAYOUT_BARS)
	if layoutCaption.SetWordWrap then layoutCaption:SetWordWrap(false) end
	local cards = {}
	for index, key in ipairs(LAYOUT_KEYS) do
		local card = Card(page, ns.LayoutName(key), L["LAYOUT_" .. key:upper() .. "_DESC"], SMALL_CARD)
		card.key = key
		card:SetScript("OnClick", function()
			if ns.MakeLayout(key) then ns.Skin.Play("click") end
			for _, other in ipairs(cards) do other:SetChosen(ns.db.world.editLayout == ns.LayoutName(other.key)) end
		end)
		cards[index] = card
	end
	-- Which bars show (2 to 8): the game's own setting, each a box here (BarSlots.lua), never the game's options.
	local barsCaption = ns.Skin.Text(page, "GameTooltipTextSmall", "label")
	barsCaption:SetPoint("TOPLEFT", cards[1], "BOTTOMLEFT", 6, -14)
	barsCaption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	barsCaption:SetJustifyH("LEFT")
	if barsCaption.SetWordWrap then barsCaption:SetWordWrap(false) end
	barsCaption:SetText(L.WELCOME_BARS_SHOWN)
	local bars = {}
	-- (the game look: the game's own boxes, a number beside each, as its options show its bars)
	local boxes = ns.Skin.GameWindows()
	for bar = 2, 8 do
		if boxes then
			local label = rawget(_G, "OPTION_SHOW_ACTION_BAR")
			local check = ns.Skin.Check(page, tostring(bar), function() return ns.ActionBarShown(bar - 1) end, function(on)
				if not ns.SetActionBarShown(bar - 1, on) then ns.Skin.Play("refuse") end
			end, label and label:format(bar) or nil)
			check.isBox = true
			bars[#bars + 1] = check
		end
	end
	for bar = 2, boxes and 1 or 8 do
		local card = Card(page, tostring(bar), "", 30)
		card.title:ClearAllPoints()
		card.title:SetPoint("LEFT", card, "LEFT", 10, 0)
		card.text:Hide()
		card.check:SetSize(14, 14)
		card.check:ClearAllPoints()
		card.check:SetPoint("RIGHT", card, "RIGHT", -6, 0)
		card:SetScript("OnClick", function(self)
			if ns.SetActionBarShown(bar - 1, not ns.ActionBarShown(bar - 1)) then ns.Skin.Play("click") else ns.Skin.Play("refuse") end
			self:SetChosen(ns.ActionBarShown(bar - 1))
		end)
		local label = rawget(_G, "OPTION_SHOW_ACTION_BAR")
		if label then ns.Skin.Tooltip(card, label:format(bar)) end
		bars[#bars + 1] = card
	end
	refreshers.character = function()
		local width = page:GetWidth() > 0 and page:GetWidth() or WIDTH - 2 * (ns.Skin.Margin() + 8)
		play:Refresh()
		profile:Refresh()
		places:Refresh()
		-- (the two lists one under the other: after the longer of their names)
		local left = 6 + math.max(U.Measure(playLabel, "GetStringWidth", 60), U.Measure(profileLabel, "GetStringWidth", 60)) + 12
		for list, row in pairs({ [play] = playRow, [profile] = profileRow }) do
			list:ClearAllPoints()
			list:SetPoint("LEFT", row, "LEFT", left, 0)
			Within(list, row, left)
		end
		-- (side by side when each has the room its words need, else one under the other)
		local beside = width >= 3 * LAYOUT_CARD_LEAST * math.max(1, ns.Skin.TextScale())
		local cardWidth = beside and math.floor((width - 2 * CARD_GAP) / 3) or width
		for index, card in ipairs(cards) do
			card:SetWidth(cardWidth)
			card:ClearAllPoints()
			if beside or index == 1 then
				card:SetPoint("TOPLEFT", layoutCaption, "BOTTOMLEFT", -6 + (index - 1) * (cardWidth + CARD_GAP), -6)
			else
				card:SetPoint("TOPLEFT", cards[index - 1], "BOTTOMLEFT", 0, -CARD_GAP)
			end
			card.peers = beside and cards or nil
			card:SetChosen(ns.db.world.editLayout == ns.LayoutName(card.key))
		end
		barsCaption:ClearAllPoints()
		barsCaption:SetPoint("TOPLEFT", beside and cards[1] or cards[#cards], "BOTTOMLEFT", 6, -14)
		barsCaption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
		-- (the game choosing the bars itself: nothing offered)
		local forced = ns.ActionBarsForced()
		barsCaption:SetShown(not forced)
		local barWidth = math.floor((width - 6 * 6) / 7)
		for index, card in ipairs(bars) do
			card:SetShown(not forced)
			card:ClearAllPoints()
			if card.isBox then
				card:SetPoint("TOPLEFT", barsCaption, "BOTTOMLEFT", (index - 1) * (barWidth + 6), -8)
				card:Refresh()
			else
				card:SetWidth(barWidth)
				card:SetPoint("TOPLEFT", barsCaption, "BOTTOMLEFT", -6 + (index - 1) * (barWidth + 6), -6)
				card:SetChosen(ns.ActionBarShown(index))
			end
		end
	end
end

-- Many missing: one quiet line each (its icon, its name, what it does in a few words, the whole of it in its
-- tooltip), so that all of them fit on the page.
local EXT_COMPACT, EXT_ROW, EXT_ROW_GAP = 4, 30, 4
local function ExtensionRow(page, offer, previous, first)
	local row = ns.Skin.Panel(page)
	row:SetHeight(EXT_ROW)
	row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, first and -12 or -EXT_ROW_GAP)
	row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	local icon = ns.Skin.Icon(row, 22)
	icon:SetPoint("LEFT", row, "LEFT", 8, 0)
	icon:Set(offer.icon, 1)
	local get = ns.Skin.SmallButton(row, L.EXT_GET_BUTTON, function() ns.OfferExtension(offer) end)
	get:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	local text = ns.Skin.Text(row, "GameTooltipTextSmall", "soft")
	text:SetPoint("LEFT", icon, "RIGHT", 10, 0)
	text:SetPoint("RIGHT", get, "LEFT", -10, 0)
	text:SetJustifyH("LEFT")
	text:SetText(ns.Skin.Colorize(offer.name, "gold") .. "  " .. L[offer.text .. "_SHORT"])
	-- (the words on as many lines as they need; the row grows with them)
	row.text, row.base = text, EXT_ROW
	WrapRow(row)
	row:EnableMouse(true)
	ns.Skin.Tooltip(row, { offer.name, L[offer.text] })
	ns.Skin.Tooltip(get, { offer.name, L[offer.text] }) -- (a controller stops on its button)
	return row
end

-- The extensions not installed yet: each with its icon, what it does, its address a click away.
local function ExtensionsPage()
	local page = Page("extensions", "WELCOME_STEP_EXTENSIONS", "WELCOME_EXTENSIONS_DESC")
	local previous = page.rule
	local missing = ns.MissingExtensions()
	for index, offer in ipairs(missing) do
		if #missing > EXT_COMPACT then
			previous = ExtensionRow(page, offer, previous, index == 1)
		else
			local card = ns.Skin.Panel(page)
			card:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, index == 1 and -14 or -10)
			card:SetPoint("RIGHT", page, "RIGHT", 0, 0)
			local icon = ns.Skin.Icon(card, 36)
			icon:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
			icon:Set(offer.icon, 1)
			local name = ns.Skin.Text(card, "GameTooltipText", "gold")
			name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 0)
			name:SetText(offer.name)
			local get = ns.Skin.Button(card, L.EXT_GET_BUTTON, function() ns.OfferExtension(offer) end)
			get:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
			local text = ns.Skin.Text(card, "GameTooltipTextSmall", "soft")
			text:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
			text:SetPoint("RIGHT", get, "LEFT", -10, 0)
			text:SetJustifyH("LEFT")
			text:SetJustifyV("TOP")
			text:SetText(L[offer.text])
			-- (as tall as its words at the width it has: FitCards)
			card:SetHeight(56)
			card.title, card.text, card.base, card.bottomPad = name, text, 56, 12
			wrapCards[#wrapCards + 1] = card
			previous = card
		end
	end
end

-- A setting of the active profile ("world.bar").
local function Setting(path) return ns.PlaystyleValueOf(ns.db, path) end

-- The last step: what this character sets out with (two columns on a soft card), a few words of advice, the
-- options, and while a copy is fresh, a way to take it back.
local function ReadyPage()
	local page = Page("ready", "WELCOME_STEP_READY", "WELCOME_READY_DESC")
	-- What this character sets out with: a tile each (its icon, what it is in small, its value), a click goes back to
	-- the step that sets it.
	local summary = CreateFrame("Frame", nil, page)
	summary:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 0, -12)
	summary:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	summary:SetHeight(1)
	local lines = {}
	local function Tiles(list)
		for _, entry in ipairs(list) do
			local line = CreateFrame("Frame", nil, page)
			TileLook(line, "Interface\\Icons\\" .. (entry[4] or "INV_Misc_QuestionMark"))
			line.label = ns.Skin.Text(line, "GameTooltipTextSmall", "muted")
			line.label:SetPoint("TOPLEFT", line, "TOPLEFT", TILE_PAD + TILE_ICON + 10, -TILE_PAD + 2)
			line.label:SetText(L[entry[1]])
			line.value = ns.Skin.Text(line, "GameTooltipText", "text")
			line.value:SetPoint("TOPLEFT", line.label, "BOTTOMLEFT", 0, -1)
			for _, text in ipairs({ line.label, line.value }) do text:SetJustifyH("LEFT") end
			line.label:SetWordWrap(false)
			-- (a long value, a character's name in it: on two lines, whole in the tooltip)
			line.value:SetWordWrap(true)
			line.value:SetMaxLines(2)
			line.chevron = ns.Skin.Glyph(line, "chevron", 10)
			line.chevron:SetPoint("RIGHT", line, "RIGHT", -10, 0)
			line.Value = entry[2]
			-- (a click on the tile: back to the step that sets it)
			local go = CreateFrame("Button", nil, line)
			go:SetAllPoints()
			go.hover = go:CreateTexture(nil, "HIGHLIGHT")
			go.hover:SetAllPoints()
			ns.Skin.HoverTint(go.hover)
			go:SetScript("OnClick", function()
				local step = StepOf(entry[3])
				if step then
					ns.Skin.Play("click")
					ShowStep(step)
				end
			end)
			go:HookScript("OnEnter", function() line.edges.Color(ns.Skin.RGB("gold", 0.5)) end)
			go:HookScript("OnLeave", function() line.edges.Color(1, 1, 1, 0.08) end)
			ns.Skin.Tooltip(go, function() return { L[entry[1]], line.value:GetText(), L.WELCOME_SUM_EDIT } end)
			lines[#lines + 1] = line
		end
	end
	Tiles({
		{ "WELCOME_SUM_LOOK", function()
			local theme = ns.CurrentTheme()
			return theme and L["STYLE_" .. theme:upper()] or L.WELCOME_SUM_CUSTOM
		end, "look", "INV_Misc_Gem_Pearl_04" },
		{ "WELCOME_SUM_WAY", function()
			if copiedFrom then return L.WELCOME_LIKE:format(copiedFrom) end
			local way = ns.CurrentPlaystyle()
			return way == "" and L.WELCOME_SUM_NONE or ns.PlaystyleWords(way)
		end, "play", "Ability_Rogue_Sprint" },
		{ "WELCOME_SUM_LIGHTER", function()
			local on = 0
			for _, entry in ipairs(INTERFACE) do
				if Setting(entry[1]) then on = on + 1 end
			end
			if ns.FadeMode() ~= "none" then on = on + 1 end
			return L.WELCOME_SUM_COUNT:format(on, #INTERFACE + 1)
		end, "screen", "INV_Misc_Bag_10" },
		{ "WELCOME_NAV_IMAGE", function()
			local taken = ImageTaken()
			if not taken then return L.WELCOME_IMAGE_KEEP end
			local key = ns.IMAGE_PRESETS[tonumber(taken)]
			return key and L[key] or L.WELCOME_SUM_CUSTOM
		end, "image", "Spell_Holy_SurgeOfLight" },
	})
	Tiles({
		{ "BAR_SHOW", function() return OnOff(Setting("world.bar")) end, "screen", "INV_Banner_02" },
		{ "MOVE_FRAMES", function() return OnOff(Setting("world.moveFrames")) end, "screen", "INV_Crate_01" },
		{ "WELCOME_PLACES", function() return OnOff(next(ns.PlaceProfiles()) ~= nil) end, "character", "INV_Misc_Map02" },
	})
	local tipsCaption = ns.Skin.Caps(page, L.WELCOME_TIPS)
	tipsCaption:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", 0, -16)
	tipsCaption:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	tipsCaption:SetJustifyH("LEFT")
	if tipsCaption.SetWordWrap then tipsCaption:SetWordWrap(false) end
	local previous = tipsCaption
	local revealTip
	local padTips = {} -- line -> its tip (said otherwise under a controller)
	for index, tip in ipairs(TIPS) do
		local line
		previous, line = IconLine(page, tip[1], L[tip[2]], previous, index == 1 and 10 or 12)
		if tip[2] == "WELCOME_TIP_REVEAL" then revealTip = line end
		if tip[3] then padTips[line] = tip end
	end
	local options = ns.Skin.Button(page, L.WELCOME_OPTIONS, function()
		toSettings = true
		window:Hide()
		ns.OpenOptions()
	end, nil, 140)
	options:SetHeight(24)
	options:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -20)
	local takeBack = ns.Skin.Button(page, L.WELCOME_UNDO, function()
		if ns.UndoCharacterCopy() then ShowStep(1) end
	end, nil, 120)
	takeBack:SetHeight(24)
	takeBack:SetPoint("LEFT", options, "RIGHT", 8, 0)
	ns.Skin.Tooltip(takeBack, L.WELCOME_UNDO_DESC)
	local later = ns.Skin.Text(page, "GameTooltipTextSmall", "muted")
	later:SetPoint("TOPLEFT", options, "BOTTOMLEFT", 0, -8)
	later:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	later:SetJustifyH("LEFT")
	later:SetText(L.WELCOME_LATER)
	page.summary, page.takeBack = lines, takeBack
	refreshers.ready = function()
		page.text:SetText(copiedFrom and L.WELCOME_READY_COPIED:format(copiedFrom) or L.WELCOME_READY_DESC)
		for _, line in ipairs(lines) do line.value:SetText(line.Value()) end
		PlaceTiles(summary, lines)
		-- (the reveal's key, once chosen: named)
		local key = RevealKey()
		revealTip:SetText(key and L.WELCOME_TIP_REVEAL_BOUND:format(KeyWords(key)) or L.WELCOME_TIP_REVEAL)
		-- (a controller has no mouse to hover with, and its touchpad opens the bar)
		local pad = U.UsingPad()
		-- (a controller without a way into the bar to name: no mouse tip in its place)
		for line, tip in pairs(padTips) do
			local words = L[pad and tip[3] or tip[2]]
			if pad and words:find("%s", 1, true) then words = ns.Skin.PadHome(words) or "" end
			line:SetText(words)
		end
		takeBack:SetShown(undo ~= nil)
	end
end

-- Navigation ----------------------------------------------------------------------------

-- The page scrolled to a height (pixels), its bar following.
function ScrollView(offset)
	local view = window.view
	local room = math.max(0, view.total - (view:GetHeight() or 0))
	view.offset = math.floor(math.max(0, math.min(room, offset or 0)) + 0.5)
	window.content:ClearAllPoints()
	window.content:SetPoint("TOPLEFT", view, "TOPLEFT", 0, view.offset)
	window.bar:Set(view.total, view:GetHeight() or 0, view.offset)
end

-- The lowest thing a page shows (what stretches down to the page's own foot is passed over, its pieces counted).
local function ContentBottom(frame, floor, lowest)
	for _, child in ipairs({ frame:GetChildren() }) do
		if child:IsShown() then
			local bottom = child:GetBottom()
			if bottom and bottom > floor + 1 then lowest = math.min(lowest, bottom) end
			lowest = ContentBottom(child, floor, lowest)
		end
	end
	for _, region in ipairs({ frame:GetRegions() }) do
		if region:IsShown() and not (region.GetText and (region:GetText() or "") == "") then
			local bottom = region:GetBottom()
			if bottom and bottom > floor + 1 then lowest = math.min(lowest, bottom) end
		end
	end
	return lowest
end

-- The shown step laid out for the size of the window: its words measured (rows, cards and lines take the height they
-- need), the page as tall as that, scrolling in the room it has (the bar takes a little of the width then).
local function Settle()
	if not (window and window:IsShown() and window.view and pages[STEPS[current]]) then return end
	local margin = window.margin
	local viewHeight = math.max(60, window:GetHeight() - (margin + CREST_SIZE + 18) - 56)
	local left = margin - 6 + RAIL_WIDTH + 18
	local page, refresh = pages[STEPS[current]], refreshers[STEPS[current]]
	local barRoom, total = 0, viewHeight
	for _ = 1, 2 do
		local width = math.max(200, window:GetWidth() - left - margin - barRoom)
		window.view:SetSize(width, viewHeight)
		window.content:SetWidth(width)
		FitIconLines()
		FitWrapRows()
		FitCards()
		if refresh then refresh() end
		FitIconLines()
		FitWrapRows()
		FitCards()
		page:SetHeight(4000)
		local low = ContentBottom(page, page:GetBottom() or 0, math.huge)
		total = low < math.huge and math.ceil((page:GetTop() or 0) - low + 12) or viewHeight
		page:SetHeight(total)
		if total <= viewHeight or barRoom > 0 then break end
		barRoom = ns.Skin.SCROLL_WIDTH + 8
	end
	window.content:SetHeight(total)
	window.view.total = total
	ScrollView(window.view.offset)
end
function ns.RefreshWelcome() Settle() end

-- The rail tells the whole way: the step shown in gold with its edge, the ones seen ticked, the ones to come
-- numbered and soft. Each one goes straight to its step.
local seen = {} -- step key -> true once shown
local function PaintRail()
	local gold, text, muted = ns.Skin.COLORS.gold, ns.Skin.COLORS.text, ns.Skin.COLORS.muted
	for index, key in ipairs(STEPS) do
		local row = rail[key]
		local here = index == current
		local c = here and gold or (seen[key] and text or muted)
		-- (the game look: as the game's settings sidebar, the step shown white on its chosen picture, the seen ones gold)
		if ns.Skin.GameWindows() then c = here and text or (seen[key] and gold or muted) end
		row.name:SetTextColor(c[1], c[2], c[3])
		row.ground:SetShown(here)
		row.edge:SetShown(here and not ns.Skin.GameWindows())
		local ticked = seen[key] and not here
		row.number:SetShown(not ticked)
		row.tick:SetShown(ticked)
		row.number:SetTextColor(c[1], c[2], c[3])
		-- (a step done: its ring in green, as the other ticks of Wanderer)
		local ring = ticked and ns.Skin.COLORS.good or c
		row.ring:SetVertexColor(ring[1], ring[2], ring[3], here and 0.28 or (ticked and 0.3 or 0.12))
	end
end

function ShowStep(step)
	current = math.max(1, math.min(#STEPS, step))
	for index, key in ipairs(STEPS) do pages[key]:SetShown(index == current) end
	seen[STEPS[current]] = true
	PaintRail()
	window.view.offset = 0
	Settle()
	local last = current == #STEPS
	window.back:SetShown(current > 1)
	window.next:SetText(last and L.WELCOME_START or L.WELCOME_NEXT)
	window.skip:SetShown(not last)
	window.counter:SetText(L.WELCOME_STEP_COUNT:format(current, #STEPS))
	window.progress:Set(current / #STEPS)
end
-- (the step of a page, by its key: nil when that page is not on the way)
function StepOf(key)
	for index, step in ipairs(STEPS) do
		if step == key then return index end
	end
end

-- (seen: marked once it hides, whatever closed it; set out from the last step: the reload offered, as an
-- installer's end)
local setOut
local function Close()
	window:Hide()
end

function ns.WelcomeShown() return window ~= nil and window:IsShown() end

local function FooterButton(text, onClick, main)
	local button = ns.Skin.Button(window, text, onClick, main and "main" or nil, 120)
	button:SetHeight(26)
	return button
end

-- One step of the rail: its number (a tick once seen) in a ring, its short name (placed and numbered by SetSteps).
local function RailRow(key)
	local row = CreateFrame("Button", nil, window)
	row:SetHeight(RAIL_ROW)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	ns.Skin.ChosenTint(row.ground)
	row.edge = row:CreateTexture(nil, "ARTWORK")
	row.edge:SetWidth(2)
	row.edge:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	row.edge:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
	row.edge:SetColorTexture(ns.Skin.RGB("gold", 0.9))
	row.hover = row:CreateTexture(nil, "HIGHLIGHT")
	row.hover:SetAllPoints()
	ns.Skin.HoverTint(row.hover)
	row.ring = row:CreateTexture(nil, "ARTWORK")
	row.ring:SetSize(20, 20)
	row.ring:SetPoint("LEFT", row, "LEFT", 10, 0)
	row.ring:SetTexture("Interface\\Buttons\\WHITE8X8")
	ns.Skin.RoundMask(row, row.ring)
	row.number = ns.Skin.Text(row, "GameFontHighlightSmall", "text")
	row.number:SetPoint("CENTER", row.ring, "CENTER", 0, 0)
	row.number:SetWidth(20)
	row.number:SetJustifyH("CENTER")
	if row.number.SetJustifyV then row.number:SetJustifyV("MIDDLE") end
	if row.number.SetWordWrap then row.number:SetWordWrap(false) end
	row.tick = row:CreateTexture(nil, "OVERLAY")
	row.tick:SetSize(14, 14)
	row.tick:SetPoint("CENTER", row.ring, "CENTER", 0, 0)
	ns.Skin.GlyphOn(row.tick, "check")
	row.name = ns.Skin.Text(row, "GameTooltipText", "text")
	row.name:SetPoint("LEFT", row.ring, "RIGHT", 10, 0)
	row.name:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	row.name:SetJustifyH("LEFT")
	if row.name.SetWordWrap then row.name:SetWordWrap(false) end
	row.name:SetText(L["WELCOME_NAV_" .. key:upper()])
	row:SetScript("OnClick", function()
		if STEPS[current] ~= key then
			ns.Skin.Play("click")
			ShowStep(StepOf(key))
		end
	end)
	ns.Skin.Tooltip(row, function() return pages[key].title:GetText() end, "ANCHOR_RIGHT")
	return row
end

-- The steps of this opening, each at its place on the rail (the extensions' one while some are suggested: its page
-- made the first time it is needed).
local function SetSteps()
	BuildSteps()
	if StepOf("extensions") and not pages.extensions then ExtensionsPage() end
	for key, row in pairs(rail) do
		if not StepOf(key) then
			row:Hide()
			pages[key]:Hide()
		end
	end
	for index, key in ipairs(STEPS) do
		local row = rail[key] or RailRow(key)
		rail[key] = row
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", window.railTop, "TOPLEFT", 0, -(index - 1) * (RAIL_ROW + 2))
		row:SetPoint("RIGHT", window.railTop, "LEFT", RAIL_WIDTH - 12, 0)
		row.number:SetText(tostring(index))
		row:Show()
	end
end

local function Build(made)
	window = made
	local margin = window.margin

	-- The crest and the name, on every step, with where you are on the way.
	local crest = ns.Skin.RoundPortrait(window, CREST_SIZE)
	crest:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -margin)
	crest:SetTexture(ICON)
	crest.ring:SetShown(crest.ringShown)
	local name = ns.Skin.CreateText(window, "GameTooltipHeaderText", ns.Skin.RGB("gold"))
	name:SetPoint("LEFT", crest, "RIGHT", 12, 6)
	-- (the crest's line: its right end on that line too, never on the window's middle)
	name:SetPoint("RIGHT", window, "TOPRIGHT", -40, -(margin + CREST_SIZE / 2 - 6))
	if name.SetWordWrap then name:SetWordWrap(false) end
	name:SetText(L.ADDON_TITLE)
	window.counter = ns.Skin.Text(window, "GameTooltipTextSmall", "muted")
	window.counter:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
	window.counter:SetPoint("RIGHT", window, "RIGHT", -40, 0)
	-- (how far along the way: a thin gold bar under the counter)
	window.progress = ns.Skin.ProgressLine(window, 3)
	window.progress:SetWidth(PROGRESS_WIDTH)
	window.progress:SetPoint("TOPLEFT", window.counter, "BOTTOMLEFT", 0, -5)
	-- The rail at the left, the pages at its right, a thin rule between them.
	window.railTop = CreateFrame("Frame", nil, window)
	window.railTop:SetSize(1, 1)
	window.railTop:SetPoint("TOPLEFT", crest, "BOTTOMLEFT", -6, -18)
	local divider = ns.Skin.Rule(window, true, 0.15)
	-- (the game look: no gold line between the rail and the pages, as in the game's settings)
	if ns.Skin.GameWindows() then divider:SetAlpha(0) end
	divider:SetPoint("TOPLEFT", window.railTop, "TOPLEFT", RAIL_WIDTH, 0)
	divider:SetPoint("BOTTOM", window, "BOTTOM", 0, 56)
	window.top = CreateFrame("Frame", nil, window)
	window.top:SetSize(1, 1)
	window.top:SetPoint("TOPLEFT", window.railTop, "TOPLEFT", RAIL_WIDTH + 18, 0)
	-- The pages' room: they scroll in it (the wheel, the bar, a controller's stick); the footer stays under it.
	window.view = CreateFrame("Frame", nil, window)
	window.view:SetPoint("TOPLEFT", window.top, "TOPLEFT", 0, 0)
	if window.view.SetClipsChildren then window.view:SetClipsChildren(true) end
	window.view:EnableMouseWheel(true)
	window.view.offset, window.view.total = 0, 0
	window.view.padHolds = true -- (a controller: the whole page before the footer)
	window.content = CreateFrame("Frame", nil, window.view)
	window.content:SetPoint("TOPLEFT", window.view, "TOPLEFT", 0, 0)
	window.bar = ns.Skin.ScrollBar(window, function(offset) ScrollView(offset) end)
	window.bar:SetPoint("TOPLEFT", window.view, "TOPRIGHT", 4, 0)
	window.bar:SetPoint("BOTTOMLEFT", window.view, "BOTTOMRIGHT", 4, 0)
	window.view:SetScript("OnMouseWheel", function(view, delta) ScrollView(view.offset - delta * WHEEL) end)

	IntroPage()
	PlayPage()
	LookPage()
	ScreenPage()
	ImagePage()
	CharacterPage()
	ReadyPage()
	SetSteps()

	-- The way forward: Continue (Set out on the last step), Back, and a quiet Not now that closes.
	window.next = FooterButton(L.WELCOME_NEXT, function()
		if current == #STEPS then setOut = true; Close() else ShowStep(current + 1) end
	end, true)
	window.next:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin, margin)
	window.back = FooterButton(L.WELCOME_BACK, function() ShowStep(current - 1) end)
	window.back:SetPoint("RIGHT", window.next, "LEFT", -8, 0)
	window.skip = ns.Skin.SmallButton(window, L.WELCOME_SKIP, Close, nil, 26)
	window.skip:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", margin, margin)
	ns.Skin.Tooltip(window.skip, L.WELCOME_SKIP_DESC, "ANCHOR_TOP")

	-- Seen once closed by you; hidden with the whole interface (a new character's opening film, the screen
	-- hidden by the game), it is still to come: it shows again with the interface.
	window:HookScript("OnHide", function(self)
		if self:IsShown() then return end
		ns.SetWelcomed()
		-- (the reload: always after Set out; else for a change waiting for it, unless the settings opened in its place)
		local always, settings = setOut, toSettings
		setOut, toSettings = nil, nil
		if always or not (settings or ns.SettingsWindowShown()) then ns.OfferReload(always) end
		-- (a copy kept: no taking it back once closed)
		undo, copiedFrom, imageBefore = nil, nil, nil
	end)
	window:HookScript("OnShow", function()
		-- (the extensions suggested again, no more, or all installed since the last time: their step comes or goes)
		SetSteps()
		wipe(seen)
		ShowStep(1)
	end)
end

-- The shown step drawn again for the size the window has (its cards and grids take the width they are given).
local function Layout() Settle() end

local function CreateWindow()
	-- (a dialog you may resize; its heading is its own: the crest and the name)
	ns.Skin.Window({ name = "WandererWelcome", kind = "dialog", head = false, key = "welcome", onClose = Close,
		width = WIDTH, height = HEIGHT, minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		Build = Build, Layout = Layout })
end

function ns.ShowWelcome()
	if not ns.root then return end
	if InCombatLockdown() then
		ns.Tell(L.WELCOME_AFTER_FIGHT)
		ns.Util.AfterFight("welcome", ns.ShowWelcome)
		return
	end
	if not window then CreateWindow() end
	if window:IsShown() then ShowStep(1) else window:Show() end
end

-- Another addon's first window (Naowh Forever's, Spoken's), open now: ours waits until it closes.
local NAOWH_WINDOW_KEY = "setupWindow"
local naowhWindow
function ns.OtherWelcome()
	local spoken = _G.SpokenWelcomeFrame
	if type(spoken) == "table" and spoken.IsShown and spoken:IsShown() then return spoken end
	if not _G.NaowhForever then return nil end
	if not naowhWindow then
		-- (its window has no name: known by the place it keeps, among the screen's windows)
		local ok, found = pcall(function()
			for _, child in ipairs({ UIParent:GetChildren() }) do
				if child.positionKey == NAOWH_WINDOW_KEY then return child end
			end
		end)
		naowhWindow = ok and found or nil
	end
	if naowhWindow and naowhWindow:IsShown() then return naowhWindow end
end

-- fn run now, or a moment after the other addon's first window has closed.
local waiting = {}
function ns.AfterOtherWelcome(fn)
	local other = ns.OtherWelcome()
	if not other then return fn() end
	if not waiting[other] then
		waiting[other] = {}
		other:HookScript("OnHide", function(self)
			local list = waiting[self]
			waiting[self] = {}
			C_Timer.After(AFTER_OTHER, function()
				for _, later in ipairs(list) do ns.AfterOtherWelcome(later) end
			end)
		end)
	end
	table.insert(waiting[other], fn)
end

function ns.InitWelcome()
	if ns.Welcomed() then return end
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	-- Never over a fight, nor over another addon's first window: it waits for the next quiet moment.
	local function Due()
		return not ns.Welcomed() and not (window and window:IsShown())
	end
	frame:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		if ns.Welcomed() then return end
		C_Timer.After(_G.NaowhForever and SHOW_DELAY_BESIDE or SHOW_DELAY, function()
			if not Due() then return end
			if InCombatLockdown() then
				self:RegisterEvent("PLAYER_REGEN_ENABLED")
				return
			end
			ns.AfterOtherWelcome(function()
				if not Due() then return end
				if InCombatLockdown() then
					self:RegisterEvent("PLAYER_REGEN_ENABLED")
				else
					ns.ShowWelcome()
				end
			end)
		end)
	end)
end
