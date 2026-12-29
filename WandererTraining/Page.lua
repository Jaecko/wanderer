local _, ns = ...
local L = ns.L

-- The page of Training's window. On the left, a field to look for a spell, then the road (the core's Skin.Story): what your
-- trainer has for you today on one card (how many spells, their sum, what your gold allows, the way to the closest one),
-- what you know in one line, then the spells by what you can do of them: in your reach, an earlier rank first, the next
-- levels, the farther ones in one line; with a talent, outside what you play and set aside, quiet, a line each. A click on a
-- spell opens what can be done with it. On the right, what you play (the icons of your talent trees: lit when chosen), the
-- three sums as a ledger (now, the next level that brings something, everything left), your gold against them, the weapon
-- skills as tiles (a click pins their master; a sum of their own) and the demon tomes.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
-- (the game's modified clicks on a link: Shift links it in the chat, Ctrl tries an item on; true when done. )
local ItemClick = U and U.ItemClick
ns.ItemClick = ItemClick -- (the trainers' window too)

local PAGE_HEIGHT = 620 -- (the page's height at first)
local RIGHT_LEAST, RIGHT_MOST, RIGHT_SHARE = 300, 460, 0.377 -- the right column: a share of the page, between two bounds (332 of 880)
local GAP = 36 -- between the road and the right column
local BAR_ROOM = 12 -- the right column's scroll bar, at the page's edge
local LEAST_LIST = 260 -- the road, at the least
local rightWidth = 332 -- (its width now)
-- (the kit's row, for the trainers' and the pets' lists)
local ROW = Skin.ROW.normal
-- (a row as tall as its two lines of words need, larger words included)
function ns.RowHeight()
	-- (what larger words add to a line of the name; the chip keeps its own height)
	local more = Skin.LineHeight(Skin.FontFor("GameTooltipText")) - Skin.LineHeight("GameTooltipText")
	return ROW + 4 + math.max(0, more)
end
local TILE, TILE_GAP, TILE_ROOM = 32, 8, 50 -- a weapon's tile, the room between two, a row with its price
-- (a row of tiles: larger words make their price taller)
local function TileRow()
	return TILE_ROOM + math.max(0, Skin.LineHeight(Skin.FontFor("GameFontNormalSmall")) - Skin.LineHeight("GameFontNormalSmall"))
end
local WAY = 30 -- a way's icon
local RANKS_ROOM = 44 -- the line of the old ranks, under the road
local SEARCH_ROOM = 34 -- the field to look for a spell, over the road

local LEVELS_AHEAD = 3 -- the coming levels written in full; the farther ones wait in one line
local LEAST_SOUGHT = 2 -- letters typed before what is folded is looked into too

local page, area, story, view = nil, nil, nil, {}
local open = {} -- the lines unfolded, until the page is closed
local model
local query = "" -- what is looked for (folded), "" for nothing

-- The inks, on the night of a Wanderer window.
local ink = {
	text = Skin.COLORS.text, soft = Skin.COLORS.soft, muted = Skin.COLORS.muted, title = Skin.COLORS.gold,
	rule = Skin.TintOf("gold", 0.2), hover = { 1, 1, 1, Skin.HOVER },
	track = { 1, 1, 1, 0.08 }, good = Skin.COLORS.good,
}

local function Ink(text, color)
	color = color or ink.text
	return U.Colorize(text, color[1], color[2], color[3])
end
local function Paint(region, color) region:SetTextColor(color[1], color[2], color[3]) end
-- Money in the ink of the page, with the coins' own icons.
local function Coins(copper, color) return U.Coins(math.max(0, copper or 0), color or ink.text) end

-- A thin rule, fading toward its end.
local function Rule(parent)
	local rule = parent:CreateTexture(nil, "ARTWORK")
	rule:SetHeight(1)
	rule:SetColorTexture(1, 1, 1, 1)
	return rule
end
local function Tint(rule)
	-- (the game look: the game's own divider, from its options' list)
	if Skin.GameWindows() and Skin.GameAtlas(rule, "Options_HorizontalDivider") then return end
	local c = ink.rule
	Skin.FadingRule(rule, c[4], false, c)
end

-- The heading of Training's two windows of lists (this one, the pets'), once their size is known: the words beside the
-- name (window.sub), then window.content under it. In the game look the name is in the game's bar, the words on the
-- line of the cog, the page right under it. Gives where the page starts.
ns.GAME_TOP = 30
function ns.PlaceHeading(window)
	local game = Skin.GameWindows()
	local top = game and ns.GAME_TOP or window.bodyTop
	window.sub:ClearAllPoints()
	if game then window.sub:SetPoint("LEFT", window, "TOPLEFT", window.margin, -14)
	else window.sub:SetPoint("BOTTOMLEFT", window.title, "BOTTOMRIGHT", 10, 1) end
	window.content:ClearAllPoints()
	window.content:SetPoint("TOPLEFT", window, "TOPLEFT", window.margin, -top)
	window.content:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -window.margin, window.margin)
	return top
end

-- Looking for a spell --------------------------------------------------------------------------------------------
-- A field over the list (here and in the trainers' window): the sections holding what is typed stay, whole, each
-- row found marked by a fixed gold bar (never a pulse); the others go. Enter: the first one found in sight;
-- Escape: the field emptied.

-- onChange(folded) at each letter, onEnter() on Enter.
function ns.SearchField(parent, onChange, onEnter)
	local field = Skin.CreateInput(parent, nil, 40, {
		hint = L.SEARCH_HINT,
		onChange = function(self) onChange((U.Fold(self:GetText()):gsub("^%s+", ""):gsub("%s+$", ""))) end,
		onEnter = function(self)
			self:ClearFocus()
			if onEnter then onEnter() end
		end,
		onEscape = function(self)
			self:SetText("")
			self:ClearFocus()
		end,
	})
	-- (as wide as its hint: some languages say it in more words)
	field:SetSize(math.max(200, math.min(LEAST_LIST - 8, math.ceil(U.Measure(field.hint, "GetStringWidth", 0)) + 16)), 24)
	Skin.Tooltip(field, { L.SEARCH_HINT, L.SEARCH_DESC })
	return field
end

-- A row found: its gold bar on the left, a faint gold ground.
function ns.MarkFound(line, found)
	if not line.found then
		line.found = line:CreateTexture(nil, "ARTWORK", nil, 2)
		line.found:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -3)
		line.found:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, 3)
		line.found:SetWidth(3)
		line.foundGround = line:CreateTexture(nil, "BACKGROUND", nil, 2)
		line.foundGround:SetAllPoints()
	end
	local gold = Skin.COLORS.gold
	line.found:SetColorTexture(gold[1], gold[2], gold[3], 1)
	line.foundGround:SetColorTexture(gold[1], gold[2], gold[3], 0.08)
	line.found:SetShown(found and true or false)
	line.foundGround:SetShown(found and true or false)
end

-- The first row found, brought into sight (two rows above it kept for its section's title).
function ns.ShowFound(shown, scrolled, folded, nameOf)
	for index, row in ipairs(shown) do
		if not row.header and U.Matches(nameOf(row), folded, true) then
			scrolled.offset = math.max(0, index - 3)
			return true
		end
	end
	return false
end

-- What can be done with a row --------------------------------------------------------------------------------
-- One card beside the row, the same on the page and at the trainer, opened by the row's "..." or its right
-- click: set aside (or counted again), counted anyway (or no more), the way to whom teaches it; at the trainer,
-- Learn first.

-- The card's rows for an entry ({ text, glyph, hint, onClick, role }); opts.learn: the trainer's own Learn,
-- first; opts.noPin: at the trainer already, no way to one.
function ns.EntryActions(entry, opts)
	opts = opts or {}
	local actions = {}
	if opts.learn then actions[#actions + 1] = { text = L.LEARN_ONE, glyph = "chevron", hint = L.LEARN_DESC, onClick = opts.learn } end
	if entry and entry.status ~= "known" then
		if entry.ignored then
			actions[#actions + 1] = { text = L.COUNT_AGAIN, glyph = "undo", hint = L.COUNT_AGAIN_DESC, onClick = function() ns.Ignore(entry.key, false) end }
		else
			actions[#actions + 1] = { text = L.IGNORE, glyph = "close", hint = L.IGNORE_DESC, onClick = function() ns.Ignore(entry.key, true) end }
		end
		if entry.kind == "spell" and not entry.mine and not entry.ignored then
			if entry.forced then
				actions[#actions + 1] = { text = L.UNCOUNT, glyph = "check", hint = L.UNCOUNT_DESC, onClick = function() ns.Count(entry.key, false) end }
			else
				actions[#actions + 1] = { text = L.COUNT, glyph = "plus", hint = L.COUNT_DESC, onClick = function() ns.Count(entry.key, true) end }
			end
		end
	end
	-- (a rank you know, lower than your best: in your hand, to put on a bar; it is kept at that rank there)
	if entry and entry.kind == "spell" and entry.status == "known" and ns.BestRank(entry.id) then
		actions[#actions + 1] = { text = L.RANKS_TAKE, glyph = "up", hint = L.RANKS_TAKE_DESC, onClick = function() ns.TakeRank(entry.id) end }
	end
	if entry and not opts.noPin then
		if entry.kind == "weapon" then
			actions[#actions + 1] = { text = L.PIN_MASTER, glyph = "home", hint = L.PIN_MASTER_HINT,
				onClick = function() ns.PinMaster(entry.masters) end }
		else
			actions[#actions + 1] = { text = L.PIN_TRAINER, glyph = "home", hint = L.PIN_TRAINER_DESC,
				onClick = function() ns.PinClassTrainer() end }
		end
	end
	return actions
end

-- The card itself, beside what opened it (at the mouse for a right click on the row).
function ns.EntryMenu(entry, owner, opts)
	local actions = ns.EntryActions(entry, opts)
	if not actions[1] then return end
	return Skin.ActionCard(owner, { title = (opts and opts.title) or (entry and entry.name) or "", rows = actions, atCursor = owner == nil })
end

-- The road ----------------------------------------------------------------------------------------------------

local function SortByLevel(a, b)
	if a.level ~= b.level then return a.level < b.level end
	return (a.name or "") < (b.name or "")
end

-- A section of a list (the trainers' window's): nothing when empty, or when looking for a spell it does not
-- hold; else its title row ({ header, title, count, price, note }) then a row for each (rowOf). nameOf and priceOf
-- read an item (priceOf: nil when it does not count in the sum).
function ns.ListSection(into, items, title, rowOf, nameOf, priceOf, note, folded)
	if not items[1] then return end
	if folded and folded ~= "" then
		local any = false
		for _, item in ipairs(items) do any = any or U.Matches(nameOf(item), folded, true) end
		if not any then return end
	end
	local price = 0
	for _, item in ipairs(items) do price = price + (priceOf(item) or 0) end
	into[#into + 1] = { header = title, title = title, count = #items, price = price, note = note }
	for _, item in ipairs(items) do into[#into + 1] = rowOf(item) end
end

-- What the page tells, by what you can do of it: { now, missing, levels = { { level, entries } }, talent, offSpec, ignored, known }.
local function Gather()
	local groups = { now = {}, missing = {}, later = {}, levels = {}, talent = {}, offSpec = {}, ignored = {}, known = {} }
	for _, entry in ipairs(model.entries) do
		-- (the weapons and the tomes: on the right)
		if entry.kind == "spell" then
			local into = entry.status == "known" and "known" or entry.ignored and "ignored" or entry.status == "talent" and "talent"
				or entry.offSpec and "offSpec" or entry.status
			table.insert(groups[into], entry)
		end
	end
	for _, entries in pairs(groups) do table.sort(entries, SortByLevel) end
	for _, entry in ipairs(groups.later) do
		local last = groups.levels[#groups.levels]
		if not last or last.level ~= entry.level then
			last = { level = entry.level, entries = {} }
			table.insert(groups.levels, last)
		end
		table.insert(last.entries, entry)
	end
	return groups
end

-- The skill a row asks: its name and rank when the name is known ("Poisons 120"), else the rank alone.
function ns.SkillChip(rank, name)
	if type(name) == "string" and name ~= "" then return L.CHIP_SKILL_NAMED:format(name, rank) end
	return L.CHIP_SKILL:format(rank)
end

-- A row's chip (what is particular about it), the same on the page and at the trainer (service: the trainer's
-- line, for its own states: learned, a later level, something else first).
function ns.EntryChip(entry, service)
	if service then
		if service.state == "used" then return nil end
		if service.later then return L.SECTION_LEVEL:format(service.later), "grey" end
		if service.state == "unavailable" then
			if service.skill then return ns.SkillChip(service.skill, service.skillName), "grey" end
			if service.earlier then return L.CHIP_MISSING, "gold" end
			-- (something else the game asks: its tooltip says what)
			return L.CHIP_NEEDS, "grey"
		end
		if not entry then return nil end
	end
	if entry.quest then return L.CHIP_QUEST, "blue" end
	if entry.ignored then return L.CHIP_IGNORED, "grey" end
	if entry.offSpec then return L.CHIP_OFFSPEC, "grey" end
	if entry.forced and entry.status ~= "known" then return L.CHIP_COUNTED, "gold" end
	if entry.status == "talent" then return L.CHIP_TALENT, "blue" end
	if entry.status == "missing" and entry.skill then return ns.SkillChip(entry.skill, entry.skillName), "gold" end
	if entry.status == "missing" then return L.CHIP_MISSING, "gold" end
	return nil
end

-- A row under the mouse (the trainers' and the pets' windows): its main action only (line.act, Learn at the trainer: over its price), and its "..."
-- (line.menu, the kit's: shown by the row itself, left of the price or of the action).
local function Hover(line)
	local over = U.Hovered(line) or (line.act ~= nil and line.act:IsMouseOver()) or (line.menu ~= nil and line.menu:IsMouseOver())
	local acting = line.act ~= nil and line.act.run ~= nil and over
	if line.act then line.act:SetShown(acting) end
	line.cells.price:SetAlpha(acting and 0 or 1)
end
ns.HoverRow = Hover

-- The row's "..." (opens(line) its card), quiet on a title.
function ns.DressMore(line, opens)
	line.menu = Skin.RowMore(line, opens, line.cells and line.cells.price)
	line.menu:HookScript("OnLeave", function() Hover(line) end)
	line:HookScript("OnEnter", function() Hover(line) end)
	line:HookScript("OnLeave", function() Hover(line) end)
end
function ns.ShowMore(line, usable)
	line.menu:SetAlpha(usable and 1 or 0)
	line.menu:EnableMouse(usable and true or false)
end

-- A spell's seal: its own icon.
local function Face(entry)
	return function(texture)
		texture:SetTexture(entry.icon)
		texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
end

-- Its words: the name, its rank, what the rank brings, then under them what is particular about it (what its stage does not say).
local function SpellWords(entry, kind, apart)
	local quiet = kind ~= "open"
	local words = entry.name or ""
	if entry.sub then words = words .. "  " .. Ink(entry.sub, ink.muted) end
	local gain = ns.GainText(ns.RankGain(entry.id), ink.muted, quiet and ink.muted or ink.good)
	if gain then words = words .. "   " .. gain end
	local notes = {}
	if apart and entry.level > (UnitLevel("player") or 1) then notes[1] = L.JOURNEY_LEVEL:format(entry.level) end
	if entry.status ~= "known" then
		if entry.quest then notes[#notes + 1] = L.CHIP_QUEST end
		if entry.forced then notes[#notes + 1] = L.CHIP_COUNTED end
		if entry.skill then notes[#notes + 1] = ns.SkillChip(entry.skill, entry.skillName) end
	end
	if notes[1] then words = words .. "\n" .. Ink(table.concat(notes, " · "), quiet and ink.muted or ink.soft) end
	return words
end

local function Price(entry, kind)
	if entry.status == "known" or entry.price <= 0 then return nil end
	local price = Coins(entry.price, kind == "open" and ink.text or ink.muted)
	-- (a price seen at your trainer: a small tick before it; its tooltip says so)
	return entry.seen and Skin.GlyphText("check", ink.muted, 10) .. " " .. price or price
end

-- A click: what can be done with it (Shift links it in the chat, as in the game's spellbook; Ctrl as everywhere).
local function ClickSpell(row, mouse)
	if mouse ~= "RightButton" and ItemClick(row.entry.link) then return end
	ns.EntryMenu(row.entry)
end

local function Found(entry) return query ~= "" and U.Matches(entry.name, query, true) end

local found -- the first spell found, as drawn
local function Spell(entry, kind, apart)
	local row = story:Step({ name = SpellWords(entry, kind, apart), face = Face(entry), kind = kind, state = Price(entry, kind),
		link = entry.link or { spell = entry.id }, run = ClickSpell, padRight = true })
	row.entry = entry
	local hit = Found(entry)
	ns.MarkFound(row, hit)
	if hit then found = found or row end
end

-- How many and their sum, quiet, after a stage's or a line's own words.
local function Tally(entries)
	local price = 0
	for _, entry in ipairs(entries) do price = price + (entry.counts and entry.price or 0) end
	return Ink("(" .. #entries .. ")", ink.muted) .. (price > 0 and "   " .. Coins(price) or "")
end

local function Any(entries)
	if query == "" then return entries[1] ~= nil end
	for _, entry in ipairs(entries) do if Found(entry) then return true end end
	return false
end

-- A stage, whole when it holds what is looked for.
local function Stage(words, role, entries, kind)
	if not Any(entries) then return end
	story:Stage(words .. " " .. Tally(entries), role)
	for _, entry in ipairs(entries) do Spell(entry, kind) end
end

-- What waits in one line, opened by a click (looking for a spell: only those found in it are written). write: how it is written open.
local SIGNS = { known = Skin.GlyphSign("check", "good"), far = Skin.GlyphSign("chevron", "gold"), talent = Skin.GlyphSign("plus", "muted"),
	offSpec = Skin.GlyphSign("dot", "muted"), ignored = Skin.GlyphSign("close", "muted") }
local function Folded(key, words, entries, kind, write)
	local seeking = query ~= ""
	if not entries[1] or seeking and (#query < LEAST_SOUGHT or not Any(entries)) then return end
	local row = story:Step({ name = words, sign = SIGNS[key], kind = key == "known" and "done" or "far", role = key == "far" and "text" or "soft",
		state = open[key] and L.JOURNEY_HIDE or L.JOURNEY_SHOW, run = function()
			open[key] = not open[key] or nil
			ns.Draw(true)
		end })
	row.entry, row.fold = nil, key
	ns.MarkFound(row, false)
	if open[key] then
		if write then return write() end
		for _, entry in ipairs(entries) do Spell(entry, kind, true) end
	elseif seeking then
		for _, entry in ipairs(entries) do if Found(entry) then Spell(entry, kind, true) end end
	end
end

-- What your trainer has for you today: how many spells, their sum, what your gold allows, where the closest one is.
local function Today()
	local sum, money, place = model.sums.trainer, U.Money(), ns.NearestClassTrainer()
	local lines = {}
	local name, nextLevel
	-- (the next level bringing a spell: the sums' own may bring a demon tome only, never the trainer's)
	for _, entry in ipairs(model.entries) do
		if entry.kind == "spell" and entry.status == "later" and entry.counts and not entry.quest then nextLevel = math.min(nextLevel or entry.level, entry.level) end
	end
	if sum.count > 0 then
		name = U.Plural(sum.count, L.TODAY_SPELLS_ONE, L.TODAY_SPELLS) .. "   " .. Coins(sum.price)
		if money >= sum.price then lines[1] = L.TODAY_ENOUGH:format(Coins(money - sum.price, ink.soft))
		else
			-- (the cheapest first, as at the trainer)
			local prices, enough, left = {}, 0, money
			for _, entry in ipairs(model.entries) do
				if entry.kind == "spell" and entry.status == "now" and entry.counts and not entry.quest then prices[#prices + 1] = entry.price end
			end
			table.sort(prices)
			for _, price in ipairs(prices) do
				if price > left then break end
				enough, left = enough + 1, left - price
			end
			lines[1] = L.TODAY_SHORT:format(Coins(sum.price - money, ink.soft))
			if enough > 0 then lines[2] = U.Plural(enough, L.TODAY_PART_ONE, L.TODAY_PART) end
		end
	elseif nextLevel then
		name = L.JOURNEY_BACK_AT:format(nextLevel)
		lines[1] = L.SUMMARY_NOTHING
	else
		name = L.TODAY_DONE
	end
	local buttons
	if place and (sum.count > 0 or nextLevel) then
		local where = ns.PlaceName(place[3], place[4], place[5])
		if where and sum.count > 0 then lines[#lines + 1] = L.TODAY_NEAREST:format(where) end
		buttons = { { L.PIN_TRAINER, function() ns.PinClassTrainer() end, L.PIN_TRAINER_DESC, quiet = sum.count == 0 } }
	end
	view.today = story:Now({ caption = L.TODAY, name = name, where = lines[1] and table.concat(lines, " ") or nil, bright = sum.count > 0,
		sign = function(texture) Skin.ClassIcon(texture, ns.class) end, buttons = buttons })
end

local function DrawRoad()
	local groups, level = Gather(), UnitLevel("player") or 1
	found = nil
	story:Begin()
	if query == "" then Today() end
	local top = story.y
	story:Road()
	-- (what you know first, one line; looking for a spell, last: what is still to learn answers first)
	local function Known() Folded("known", U.Plural(#groups.known, L.KNOWN_FOLD_ONE, L.KNOWN_FOLD), groups.known, "done") end
	if query == "" then Known() end
	Stage(L.JOURNEY_NOW, "good", groups.now, "open")
	Stage(L.SECTION_MISSING, "kicker", groups.missing, "far")
	local function Level(one)
		local left = one.level - level
		Stage(left == 1 and L.JOURNEY_STAGE_NEXT:format(one.level) or L.JOURNEY_STAGE:format(one.level, left), "kicker", one.entries, "far")
	end
	local levels, far = groups.levels, {}
	-- (one level left alone is written, never folded)
	local ahead = #levels == LEVELS_AHEAD + 1 and #levels or LEVELS_AHEAD
	for index, one in ipairs(levels) do
		if index <= ahead then Level(one) else for _, entry in ipairs(one.entries) do far[#far + 1] = entry end end
	end
	if far[1] then
		Folded("far", L.FAR_FOLD:format(far[1].level, far[#far].level) .. " " .. Tally(far), far, "far", function()
			for index = ahead + 1, #levels do Level(levels[index]) end
		end)
	end
	-- Beside the road: what does not count.
	if groups.talent[1] or groups.offSpec[1] or groups.ignored[1] then
		story:Road()
		for _, one in ipairs({ { "talent", L.SECTION_TALENT }, { "offSpec", L.SECTION_OFFSPEC }, { "ignored", L.SECTION_IGNORED } }) do
			Folded(one[1], one[2] .. " " .. Ink("(" .. #groups[one[1]] .. ")", ink.muted), groups[one[1]], "far")
		end
	end
	if query ~= "" then
		story:Road()
		Known()
	end
	if query ~= "" and (story.used.step or 0) == 0 then
		story.y = top
		story:Words(L.NOTHING_FOUND, "GameTooltipText", "soft", 14)
	end
	story:End()
end

-- The right column ---------------------------------------------------------------------------------------------

-- What you play, as a grid of two columns: each way's icon (lit when chosen), its name beside it (the room of half
-- the column: long names in every language whole). grid.height; grid:Draw(on, off) colors the names.
local GRID_ROW = 8
function ns.WaysGrid(parent, width, size)
	local grid = CreateFrame("Frame", nil, parent)
	local ways = ns.Ways()
	local rowsCount = math.ceil(#ways / 2)
	grid.height = rowsCount > 0 and rowsCount * (size + GRID_ROW) - GRID_ROW or 0
	grid.buttons = {}
	for _, way in ipairs(ways) do
		local button = CreateFrame("Button", nil, grid)
		button.way = way
		button.icon = Skin.Icon(button, size)
		button.icon:SetPoint("LEFT")
		button.icon:Set("Interface\\Icons\\" .. way.icon)
		button.glow = button:CreateTexture(nil, "BACKGROUND")
		button.glow:SetPoint("CENTER", button.icon, "CENTER")
		button.glow:SetSize(size + 20, size + 20)
		button.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		button.glow:SetBlendMode("ADD")
		button.glow:SetVertexColor(Skin.COLORS.warn[1], Skin.COLORS.warn[2], Skin.COLORS.warn[3], 0.7)
		button.label = Skin.Text(button, "GameFontNormal", "text")
		button.label:SetPoint("LEFT", button.icon, "RIGHT", 9, 0)
		button.label:SetPoint("RIGHT", button, "RIGHT", 0, 0)
		button.label:SetJustifyH("LEFT")
		local label = way.scale and L["UPGRADE_SCALE_" .. way.scale] or L["BRANCH_" .. way.branch]
		button.label:SetText((label:gsub("^[%z\1-\127\194-\244][\128-\191]*", U.Upper)))
		button:SetScript("OnClick", function()
			Skin.Play("click")
			ns.ToggleWay(way.key)
		end)
		Skin.Tooltip(button, function() return ns.WayName(way) .. "\n\n" .. L.WAYS_DESC end)
		grid.buttons[#grid.buttons + 1] = button
	end
	-- Its width given (again): two columns sharing it, a name too long for its room a size smaller, rather than cut.
	function grid:Resize(wide)
		local cell = math.floor(wide / 2)
		self:SetSize(wide, math.max(1, self.height))
		for index, button in ipairs(self.buttons) do
			button:SetSize(cell - 6, size)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", self, "TOPLEFT", ((index - 1) % 2) * cell, -math.floor((index - 1) / 2) * (size + GRID_ROW))
			button.label:SetFontObject(Skin.FontFor("GameFontNormal"))
			if U.Measure(button.label, "GetStringWidth", 0) > cell - size - 15 then button.label:SetFontObject(Skin.FontFor("GameFontNormalSmall")) end
		end
	end
	grid:Resize(width)
	function grid:Draw(onColor, offColor)
		local chosen = ns.Chosen()
		for _, button in ipairs(self.buttons) do
			local on = chosen and chosen[button.way.key] or false
			button.icon.texture:SetDesaturated(not on)
			button.icon:SetAlpha(on and 1 or 0.55)
			button.icon.edges.Color(Skin.RGB("gold", on and 1 or 0.15))
			button.glow:SetShown(on)
			local color = on and onColor or offColor
			button.label:SetTextColor(color[1], color[2], color[3])
		end
		return chosen
	end
	return grid
end

local function DrawWays()
	view.plan.text:SetText(L.CALC_TITLE)
	view.plan:SetWidth(U.Measure(view.plan.text, "GetStringWidth", 80) + 2)
	local chosen = view.ways:Draw(ink.text, ink.muted)
	view.waysHint:SetShown(chosen == nil)
	view.sumsTitle:ClearAllPoints()
	view.sumsTitle:SetPoint("TOPLEFT", chosen == nil and view.waysHint or view.ways, "BOTTOMLEFT", 0, chosen == nil and -14 or -22)
end

local function DrawSums()
	local sums = model.sums
	local function Fill(line, caption, sum)
		line.caption:SetText(caption)
		line.amount:SetText(sum and sum.price > 0 and Coins(sum.price) or Ink("-", ink.muted))
		line.count:SetText(sum and L.SUM_COUNT:format(sum.count) or "")
	end
	Fill(view.sumNow, L.SUM_NOW, sums.now)
	Fill(view.sumNext, model.next and L.SUM_NEXT:format(model.next) or L.SUM_NEXT_NONE, model.next and sums.next or nil)
	Fill(view.sumAll, L.SUM_ALL, sums.all)
	-- (and what you left out would cost: what it saves)
	if sums.leftOut.price > 0 then
		view.sumAll.count:SetText(L.SUM_COUNT_LEFT_OUT:format(sums.all.count, Coins(sums.leftOut.price, ink.muted)))
	end
	-- Your gold against them: what is missing, for now, then for the next level.
	local money = U.Money()
	local now, nextPrice = sums.now.price, sums.now.price + sums.next.price
	local text
	if money < now then
		text = L.MONEY_NOW_SHORT:format(Coins(now - money))
	elseif model.next and money < nextPrice then
		text = L.MONEY_NEXT_SHORT:format(Coins(nextPrice - money), model.next)
	elseif model.next then
		text = L.MONEY_ENOUGH_SHORT:format(model.next)
	elseif money < sums.all.price then
		text = L.MONEY_ALL_SHORT:format(Coins(sums.all.price - money))
	else
		text = L.MONEY_ENOUGH_ALL_SHORT
	end
	view.gold:SetText(Coins(money))
	view.money:SetText(text)
	-- Your goal against your gold.
	local caption, amount, count = ns.GoalText(money)
	view.goal.caption:SetText(caption)
	Paint(view.goal.caption, ns.DB().goal and ink.text or ink.muted)
	view.goal.amount:SetText(amount)
	view.goal.count:SetText(count)
	local goal = model.next and nextPrice or sums.all.price
	local share = goal > 0 and math.min(1, money / goal) or 1
	view.moneyBar:SetWidth(math.max(1, (rightWidth - 2) * share))
	local tone = share >= 1 and Skin.COLORS.good or Skin.COLORS.warn
	view.moneyBar:SetColorTexture(tone[1], tone[2], tone[3], 0.9)
	-- (a line as tall as its two lines of words need: larger words and long languages never run into the next one)
	for _, line in ipairs({ view.sumNow, view.sumNext, view.sumAll, view.goal }) do
		local room = math.max(60, rightWidth - math.ceil(U.Measure(line.amount, "GetStringWidth", 0)) - 10)
		line.caption:SetWidth(room)
		line.count:SetWidth(room)
		local need = 5 + U.Measure(line.caption, "GetStringHeight", 14) + 4 + U.Measure(line.count, "GetStringHeight", 12) + 1
		line.wideHeight = math.max(40, math.ceil(need))
		line:SetHeight(line.wideHeight)
	end
end

-- A weapon's tile: its icon edged by where it stands (green: to learn now; gold: a later level; faded: learned
-- or set aside), its price under it; hovered, who teaches it; a click pins the closest master.
local TONES = { now = Skin.COLORS.good, later = Skin.COLORS.warn, known = Skin.COLORS.muted }
local function Tile(index)
	view.tiles = view.tiles or {}
	if view.tiles[index] then return view.tiles[index] end
	local tile = CreateFrame("Button", nil, view.weapons)
	tile:SetSize(TILE, TileRow() - TILE_GAP)
	tile.icon = Skin.Icon(tile, TILE)
	tile.icon:SetPoint("TOP")
	tile.price = Skin.Text(tile, "GameFontNormalSmall", "text")
	tile.price:SetPoint("TOP", tile.icon, "BOTTOM", 0, -3)
	local hover = tile:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints(tile.icon)
	-- (the game look: the game's own light over an icon, as on its buttons)
	if Skin.GameWindows() then
		hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
		hover:SetBlendMode("ADD")
	else
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	end
	tile:RegisterForClicks("LeftButtonUp", "RightButtonUp") tile.padRight = true
	tile:SetScript("OnClick", function(self, mouse)
		local entry = self.entry
		if not entry then return end
		if mouse == "RightButton" then return ns.EntryMenu(entry, self) end
		ns.PinMaster(entry.masters)
	end)
	tile:SetScript("OnEnter", function(self)
		local entry = self.entry
		if not entry then return end
		local state = entry.status == "known" and L.CHIP_KNOWN or entry.ignored and L.CHIP_IGNORED
			or entry.status == "now" and L.CHIP_NOW or L.SECTION_LEVEL:format(entry.level)
		local lines = { { entry.name, ink.title[1], ink.title[2], ink.title[3] }, { state, Skin.RGB("text") } }
		if entry.status ~= "known" then
			for _, npc in ipairs(entry.masters or {}) do lines[#lines + 1] = { L.TAUGHT_BY:format(ns.MasterText(npc)), ink.soft[1], ink.soft[2], ink.soft[3] } end
			lines[#lines + 1] = { L.PIN_MASTER_HINT, ink.muted[1], ink.muted[2], ink.muted[3] }
		end
		Skin.ShowTip(self, lines, "ANCHOR_LEFT")
	end)
	tile:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	view.tiles[index] = tile
	return tile
end

-- Your other characters, in a line that opens Wanderer's window of them; the weapons follow it, or your gold.
local function DrawOthers()
	local others = W.Characters(true) or {}
	local total = 0
	for _, who in ipairs(others) do total = total + (who.money or 0) end
	view.others:SetShown(#others > 0)
	view.others.text:SetText(L.OTHERS_LINE:format(#others, Coins(total)))
	view.weaponsTitle:ClearAllPoints()
	view.weaponsTitle:SetPoint("TOPLEFT", #others > 0 and view.others or view.money, "BOTTOMLEFT", 0, -20)
end

local function DrawWeapons()
	local weapons = {}
	for _, entry in ipairs(model.entries) do if entry.kind == "weapon" then weapons[#weapons + 1] = entry end end
	table.sort(weapons, function(a, b) return (a.order or 0) < (b.order or 0) end)
	local perRow = math.floor((rightWidth + TILE_GAP) / (TILE + TILE_GAP))
	for index, entry in ipairs(weapons) do
		local tile = Tile(index)
		tile.entry = entry
		local faded = entry.status == "known" or entry.ignored
		tile.icon:Set(entry.icon)
		tile.icon.texture:SetDesaturated(faded)
		tile.icon:SetAlpha(faded and 0.6 or 1)
		local tone = faded and TONES.known or TONES[entry.status] or TONES.later
		tile.icon.edges.Color(tone[1], tone[2], tone[3], 1)
		tile.price:SetText(entry.status == "known" and "" or Coins(entry.price))
		tile:ClearAllPoints()
		local column, line = (index - 1) % perRow, math.floor((index - 1) / perRow)
		tile:SetPoint("TOPLEFT", view.weapons, "TOPLEFT", column * (TILE + TILE_GAP), -line * TileRow())
		tile:Show()
	end
	for index = #weapons + 1, #(view.tiles or {}) do view.tiles[index]:Hide() end
	view.weapons:SetHeight(math.max(1, math.ceil(#weapons / perRow) * TileRow() - TILE_GAP))
	view.weaponsTitle:SetShown(weapons[1] ~= nil)
	-- (their own sum beside their title)
	local sum = model.sums.weapons
	view.weaponsSum:SetText(sum.price > 0 and Coins(sum.price) or "")
	-- The demon tomes, under the weapons: how many are left and what they cost.
	local tomes, price, left = 0, 0, 0
	for _, entry in ipairs(model.entries) do
		if entry.kind == "tome" and entry.status ~= "known" then
			left = left + 1
			if not entry.ignored then tomes, price = tomes + 1, price + entry.price end
		end
	end
	view.tomes:SetShown(left > 0)
	view.tomes.text:SetText(left > 0 and (Ink(L.SECTION_TOMES .. "   " .. tomes, ink.title) .. "   " .. Coins(price)) or "")
	view.tomes:SetSize(math.min(rightWidth, U.Measure(view.tomes.text, "GetStringWidth", 0) + 4), 16)
	-- (a hunter's pets: their button at the column's bottom, or under its last line when the column is long: it scrolls then)
	local last = view.tomes:IsShown() and view.tomes or view.weapons
	local top, bottom = view.right:GetTop(), last:GetBottom()
	local hunter = ns.class == "HUNTER"
	local foot = hunter and 16 + (view.pets:GetHeight() or Skin.BUTTON.normal) + 4 or 8
	local room = view.pageHeight or PAGE_HEIGHT
	local need = (top and bottom) and math.ceil(top - bottom + foot) or 0
	view.pets:SetShown(hunter)
	view.pets:ClearAllPoints()
	if need > room then view.pets:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -16)
	else view.pets:SetPoint("BOTTOMLEFT", view.right, "BOTTOMLEFT", 0, 4) end
	view.scroll:SetTotal(math.max(room, need), room)
end

-- The old ranks on your bars: a line under the road (the road a little shorter while it shows), its button.
local function FitRoad()
	area:SetHeight(math.max(1, (view.pageHeight or PAGE_HEIGHT) - SEARCH_ROOM - (view.ranks:IsShown() and RANKS_ROOM or 0)))
	view.ranks:SetWidth(area:GetWidth())
end

local function DrawRanks()
	local text = ns.RanksText()
	local was = view.ranks:IsShown()
	view.ranks:SetShown(text ~= nil)
	if text then
		view.ranks.text:SetText(text)
		view.ranks.update:SetText(ns.RanksButtonText())
		view.ranks.update:SetEnabled(ns.CanUpdateRanks())
	end
	if was ~= (text ~= nil) then FitRoad() end
end

-- (keep: the model as last read, only drawn again: your gold changed)
function ns.Draw(keep)
	if not (page and page:IsVisible() and ns.class) then return end
	if not (keep and model) then model = ns.Build() end
	DrawWays()
	DrawSums()
	DrawOthers()
	DrawRanks()
	DrawRoad()
	DrawWeapons()
end

-- Built once ----------------------------------------------------------------------------------------------------

-- What is as wide as the right column (given its width again when the page changes size).
local wide = {}
local function Wide(frame, height)
	wide[#wide + 1] = frame
	frame.wideHeight = height
	if height then frame:SetSize(rightWidth, height) else frame:SetWidth(rightWidth) end
	return frame
end

-- A small title of the right column, a rule under it.
local function Title(parent, text)
	local title = Skin.Caps(parent, text, "kicker")
	local rule = Rule(parent)
	rule:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	Wide(rule)
	Tint(rule)
	return title, rule
end

-- A line of the ledger: its caption and count on the left, its sum on the right, a rule under it.
local function Ledger(parent, anchor, gap)
	local line = CreateFrame("Frame", nil, parent)
	Wide(line, 40)
	line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 0))
	line:EnableMouse(true)
	line.caption = Skin.Text(line, "GameFontNormal", "text")
	line.caption:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -5)
	line.count = Skin.Text(line, "GameFontNormalSmall", "muted")
	line.count:SetPoint("TOPLEFT", line.caption, "BOTTOMLEFT", 0, -4)
	line.amount = Skin.Text(line, "GameFontNormalLarge", "text")
	line.amount:SetPoint("RIGHT", line, "RIGHT", 0, 0)
	-- (both stop short of the sum, a long one on two lines: DrawSums gives them their width, the line its height)
	for _, words in ipairs({ line.caption, line.count }) do
		words:SetJustifyH("LEFT")
		words:SetWordWrap(true)
	end
	local rule = Rule(line)
	rule:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, 0)
	rule:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", 0, 0)
	Tint(rule)
	return line
end

-- A button of the page (a right click too, for one that has a menu: RightClicks()).
local function PageButton(parent, text, width, height, onClick, tip)
	local button = Skin.Button(parent, text, onClick, nil, width)
	button:SetSize(width, height)
	if tip then Skin.Tooltip(button, tip) end
	function button:RightClicks() self:RegisterForClicks("LeftButtonUp", "RightButtonUp") self.padRight = true end
	return button
end

function ns.BuildPage()
	if page then return page end
	page = CreateFrame("Frame", "WandererTrainingPage", UIParent)
	page:SetSize(880, PAGE_HEIGHT)
	page:Hide()
	-- On the left: the road, down a scroller.
	area = Skin.Scroller(page, { inside = true })
	area:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -SEARCH_ROOM)
	area:SetSize(500, PAGE_HEIGHT - SEARCH_ROOM)
	story = Skin.Story(area)
	-- Over it, the field to look for a spell.
	view.search = ns.SearchField(page, function(folded)
		if folded == query then return end
		query = folded
		if model then
			DrawRoad()
			area:ScrollTo(0)
		end
	end, function()
		-- (two rows above it kept for its stage)
		if found then area:ScrollTo(found.top - 60) end
	end)
	view.search:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -2)
	-- On the right (held to the page's right side and its whole height: the page takes the room its host gives; the
	-- window's heading says what the page is). Short of height, it scrolls (the wheel, a bar beside it).
	view.scroll = Skin.Scroller(page)
	view.scroll:SetPoint("TOPRIGHT", page, "TOPRIGHT", -BAR_ROOM, 0)
	view.scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -BAR_ROOM, 0)
	wide[#wide + 1] = view.scroll
	view.scroll:SetWidth(rightWidth)
	local right = view.scroll.canvas
	wide[#wide + 1] = right
	right:SetSize(rightWidth, PAGE_HEIGHT)
	view.right = right
	-- What you play: the icons of your talent trees.
	local waysTitle, waysRule = Title(right, L.WAYS)
	waysTitle:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -6)
	view.ways = ns.WaysGrid(right, rightWidth, WAY)
	view.ways:SetPoint("TOPLEFT", waysRule, "BOTTOMLEFT", 0, -14)
	view.waysHint = Skin.Text(right, "GameFontNormalSmall", "soft")
	view.waysHint:SetPoint("TOPLEFT", view.ways, "BOTTOMLEFT", 0, -10)
	Wide(view.waysHint)
	view.waysHint:SetJustifyH("LEFT")
	view.waysHint:SetText(L.WAYS_NONE)
	-- Beside the title: your talents planned (their window), the next one when there is a plan.
	view.plan = CreateFrame("Button", nil, right)
	view.plan:SetHeight(16)
	view.plan:SetPoint("BOTTOMRIGHT", waysRule, "TOPRIGHT", 0, 4)
	view.plan.text = Skin.Text(view.plan, "GameFontNormalSmall", "gold")
	view.plan.text:SetPoint("RIGHT")
	view.plan:SetScript("OnClick", function() ns.ToggleTalents() end)
	Skin.Tooltip(view.plan, L.PLAN_OPEN_DESC)
	-- The three sums, as a ledger.
	local sumsTitle, sumsRule = Title(right, L.SUMS)
	view.sumsTitle = sumsTitle
	sumsTitle:SetPoint("TOPLEFT", view.ways, "BOTTOMLEFT", 0, -22)
	view.sumNow = Ledger(right, sumsRule, 2)
	view.sumNext = Ledger(right, view.sumNow)
	view.sumAll = Ledger(right, view.sumNext)
	-- (a controller stops on each for its tooltip)
	view.sumNow.padTip, view.sumNext.padTip, view.sumAll.padTip = true, true, true
	Skin.Tooltip(view.sumNow, L.SUM_NOW_DESC)
	Skin.Tooltip(view.sumNext, L.SUM_NEXT_DESC)
	Skin.Tooltip(view.sumAll, L.SUM_ALL_DESC)
	-- A goal of your own under them: a click sets it, changes it or clears it.
	view.goal = Ledger(right, view.sumAll)
	view.goal:SetScript("OnMouseUp", function(self) ns.GoalMenu(self) end)
	Skin.Tooltip(view.goal, function() return ns.GoalTooltip() end)
	-- Your gold against them.
	local goldTitle, goldRule = Title(right, L.YOUR_GOLD)
	goldTitle:SetPoint("TOPLEFT", view.goal, "BOTTOMLEFT", 0, -18)
	view.gold = Skin.Text(right, "GameFontNormal", "text")
	view.gold:SetPoint("BOTTOMRIGHT", goldRule, "TOPRIGHT", 0, 4)
	view.track = right:CreateTexture(nil, "BORDER")
	view.track:SetPoint("TOPLEFT", goldTitle, "BOTTOMLEFT", 0, -10)
	Wide(view.track, 5)
	view.track:SetColorTexture(ink.track[1], ink.track[2], ink.track[3], ink.track[4])
	view.moneyBar = right:CreateTexture(nil, "ARTWORK")
	view.moneyBar:SetPoint("LEFT", view.track, "LEFT")
	view.moneyBar:SetHeight(5)
	view.money = Skin.Text(right, "GameFontNormalSmall", "soft")
	view.money:SetPoint("TOPLEFT", view.track, "BOTTOMLEFT", 0, -8)
	Wide(view.money)
	view.money:SetJustifyH("LEFT")
	-- Your other characters, in one line: a click opens Wanderer's window of them.
	view.others = CreateFrame("Button", nil, right)
	view.others:SetPoint("TOPLEFT", view.money, "BOTTOMLEFT", 0, -8)
	Wide(view.others, 16)
	view.others.text = Skin.Text(view.others, "GameFontNormalSmall", "soft")
	view.others.text:SetPoint("LEFT")
	Wide(view.others.text)
	view.others.text:SetJustifyH("LEFT")
	if view.others.text.SetWordWrap then view.others.text:SetWordWrap(false) end
	view.others:SetScript("OnClick", function() W.ToggleCharacters() end)
	Skin.Tooltip(view.others, L.OTHERS_DESC)
	-- The weapon skills, as tiles, their sum beside their title.
	local weaponsRule
	view.weaponsTitle, weaponsRule = Title(right, L.SECTION_WEAPONS)
	view.weaponsTitle:SetPoint("TOPLEFT", view.money, "BOTTOMLEFT", 0, -20)
	view.weaponsSum = Skin.Text(right, "GameFontNormal", "text")
	view.weaponsSum:SetPoint("BOTTOMRIGHT", weaponsRule, "TOPRIGHT", 0, 4)
	view.weapons = CreateFrame("Frame", nil, right)
	view.weapons:SetPoint("TOPLEFT", weaponsRule, "BOTTOMLEFT", 0, -10)
	Wide(view.weapons, 1)
	view.tomes = CreateFrame("Button", nil, right)
	view.tomes:SetPoint("TOPLEFT", view.weapons, "BOTTOMLEFT", 0, -16)
	view.tomes.text = Skin.Text(view.tomes, "GameFontNormalSmall", "text")
	view.tomes.text:SetPoint("LEFT")
	view.tomes:SetScript("OnClick", function(self) ns.TomesMenu(self) end)
	Skin.Tooltip(view.tomes, L.TOMES_HINT)
	-- For a hunter: the abilities of its pets (Pets.lua).
	view.pets = PageButton(right, L.PETS_OPEN, 140, Skin.BUTTON.normal, function() ns.TogglePets() end, L.PETS_OPEN_DESC)
	view.pets:Hide()
	-- Under the road: the old ranks on your bars, when there are some (a right click: a rank kept on purpose).
	view.ranks = CreateFrame("Button", nil, page)
	view.ranks:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
	view.ranks:SetSize(500, RANKS_ROOM - 8)
	view.ranks:RegisterForClicks("RightButtonUp") -- (the controller's bottom button opens it too)
	view.ranks:SetScript("OnClick", function(self) ns.RanksMenu(self) end)
	Skin.Tooltip(view.ranks, function() return ns.RanksTooltip() end)
	view.ranks:Hide()
	local ranksRule = Rule(view.ranks)
	ranksRule:SetPoint("TOPLEFT", view.ranks, "TOPLEFT", 4, 0)
	ranksRule:SetPoint("TOPRIGHT", view.ranks, "TOPRIGHT", -14, 0)
	Tint(ranksRule)
	view.ranks.update = PageButton(view.ranks, L.RANKS_UPDATE, 110, Skin.BUTTON.small, function(self, mouse) ns.RanksClick(self, mouse) end,
		function() return ns.RanksTooltip() end)
	view.ranks.update:RightClicks()
	view.ranks.update:SetWidth(math.max(110, (view.ranks.update:GetFontString() and U.Measure(view.ranks.update:GetFontString(), "GetStringWidth", 0) or 0) + 30))
	view.ranks.update:SetPoint("BOTTOMRIGHT", view.ranks, "BOTTOMRIGHT", -14, 2)
	view.ranks.text = Skin.Text(view.ranks, "GameFontNormal", "soft")
	view.ranks.text:SetPoint("LEFT", view.ranks, "LEFT", 4, -2)
	view.ranks.text:SetPoint("RIGHT", view.ranks.update, "LEFT", -10, 0)
	view.ranks.text:SetJustifyH("LEFT")
	ns.OnRanksChanged(function() if page:IsVisible() then DrawRanks() end end)
	page:SetScript("OnShow", function() ns.Draw() end)
	page:SetScript("OnHide", function()
		wipe(open)
		story:Rest()
		area:ScrollTo(0)
	end)
	return page
end

-- The demon tomes still to buy, in a card beside their line, the lowest level first, a page of them at a time (a
-- warlock lacks up to sixty: the card would pass the screen): each counted (a tick) or set aside, a click changes it
-- (the card stays, drawn again). from: the first one shown.
local TOMES_SHOWN = 16
function ns.TomesMenu(owner, from)
	if not model then return end
	local tomes, actions = {}, {}
	for _, entry in ipairs(model.entries) do
		if entry.kind == "tome" and entry.status ~= "known" then tomes[#tomes + 1] = entry end
	end
	if not tomes[1] then return end
	table.sort(tomes, SortByLevel)
	from = tomes[from or 1] and from or 1
	for index = from, math.min(#tomes, from + TOMES_SHOWN - 1) do
		local entry = tomes[index]
		actions[#actions + 1] = { text = entry.name, glyph = entry.ignored and "dot" or "check", role = entry.ignored and "muted" or nil,
			right = U.CoinsWords(entry.price), hint = entry.ignored and L.COUNT_AGAIN_DESC or L.IGNORE_DESC,
			onClick = function()
				ns.Ignore(entry.key, not entry.ignored)
				model = ns.Build()
				ns.TomesMenu(owner, from)
			end }
	end
	local left = #tomes - (from + TOMES_SHOWN - 1)
	if left > 0 then
		actions[#actions + 1] = { text = L.TOMES_NEXT:format(left), glyph = "chevron", onClick = function() ns.TomesMenu(owner, from + TOMES_SHOWN) end }
	elseif from > 1 then
		actions[#actions + 1] = { text = L.TOMES_FIRST, glyph = "undo", onClick = function() ns.TomesMenu(owner) end }
	end
	return Skin.ActionCard(owner, { title = L.SECTION_TOMES, rows = actions, foot = L.TOMES_HINT,
		width = math.floor(310 * Skin.TextScale()) }) -- (a tome's rank is the end of its name)
end

-- The page in its window's room (laid at once, at each change of size): the road takes what the right column leaves;
-- the right column is a share of the width, between two bounds.
function ns.PlacePage(host, hostWidth, hostHeight)
	ns.BuildPage()
	if page:GetParent() ~= host then
		page:SetParent(host)
		page:ClearAllPoints()
		page:SetPoint("CENTER", host, "CENTER", 0, 0)
		page:SetFrameLevel(host:GetFrameLevel() + 5)
		page:SetScale(1)
	end
	local width, height = (hostWidth or host:GetWidth() or 0) - 20, (hostHeight or host:GetHeight() or 0) - 12
	local pageWidth, pageHeight = width > 0 and width or 880, math.max(1, height > 0 and height or PAGE_HEIGHT)
	page:SetSize(pageWidth, pageHeight)
	local before = rightWidth
	rightWidth = math.max(RIGHT_LEAST, math.min(RIGHT_MOST, math.floor(pageWidth * RIGHT_SHARE + 0.5)))
	if rightWidth ~= before then
		for _, frame in ipairs(wide) do
			if frame.wideHeight then frame:SetSize(rightWidth, frame.wideHeight) else frame:SetWidth(rightWidth) end
		end
		view.ways:Resize(rightWidth)
	end
	-- (the button as wide as its words, never past the column)
	local font = view.pets:GetFontString()
	view.pets:SetWidth(math.min(rightWidth, math.max(140, (font and U.Measure(font, "GetStringWidth", 0) or 0) + 30)))
	area:SetWidth(math.max(LEAST_LIST, pageWidth - GAP - BAR_ROOM - rightWidth))
	view.pageHeight = pageHeight
	FitRoad()
	-- (shown for the first time, it draws itself)
	if page:IsShown() then ns.Draw(true) else page:Show() end
end

-- A goal of your own ------------------------------------------------------------------------------------------------
-- A sum you save for (a name and an amount, this character's), in the ledger under the three sums: what you have
-- against it. Riding is offered in one click, its price an estimate (Forever's not confirmed), changed as you wish.

local RIDING = 900000 -- 90 gold: riding and a mount at level 40, an estimate

-- The goal set (nil: none), and a new one (nil: none any more).
function ns.Goal() return ns.DB().goal end
function ns.SetGoal(name, amount, preset)
	local db = ns.DB()
	amount = tonumber(amount)
	if name and amount and amount > 0 then
		db.goal = { name = name, amount = math.floor(amount), preset = preset }
	else
		db.goal = nil
	end
	ns.Changed()
end
ns.RIDING_ESTIMATE = RIDING

-- Its line: caption, amount, the words under it (what is left, or reached).
function ns.GoalText(money)
	local goal = ns.Goal()
	if not goal then return L.GOAL_NONE, "", L.GOAL_NONE_HINT end
	money = math.max(0, money or 0)
	local count
	if money >= goal.amount then
		count = L.GOAL_REACHED
	else
		count = L.GOAL_LEFT:format(math.floor(money * 100 / goal.amount), Coins(goal.amount - money, ink.muted))
	end
	return goal.name, Coins(goal.amount), count
end

-- (the riding goal still at its estimate: said so)
local function Estimate(goal) return goal ~= nil and goal.preset == "riding" and goal.amount == RIDING end

function ns.GoalTooltip()
	local goal = ns.Goal()
	local lines = { goal and goal.name or L.GOAL, L.GOAL_DESC }
	if Estimate(goal) then lines[#lines + 1] = { L.GOAL_RIDING_DESC, ink.muted[1], ink.muted[2], ink.muted[3] } end
	return lines
end

-- Its amount asked, in gold (the one there to start with).
local function AskAmount(name, preset, amount)
	Skin.AskText(L.GOAL_AMOUNT_ASK, ("%.14g"):format((amount or 0) / 10000), function(text)
		local gold = tonumber((tostring(text or ""):gsub(",", ".")))
		if gold and gold > 0 then ns.SetGoal(name, gold * 10000, preset) end
	end, 7)
end

-- A click on its line: a card beside it (riding or a goal of your own; once set, changed or cleared).
function ns.GoalMenu(owner)
	local goal = ns.Goal()
	local choices = {}
	if goal then
		choices[1] = { text = L.GOAL_AMOUNT, glyph = "chevron", right = U.CoinsWords(goal.amount),
			onClick = function() AskAmount(goal.name, goal.preset, goal.amount) end }
		choices[2] = { text = L.RENAME, glyph = "pencil", onClick = function()
			Skin.AskText(L.GOAL_NAME_ASK, goal.name, function(text) ns.SetGoal(text, goal.amount, goal.preset) end, 40)
		end }
		choices[3] = { text = L.GOAL_CLEAR, glyph = "close", role = "muted", onClick = function() ns.SetGoal(nil) end }
	else
		choices[1] = { text = L.GOAL_RIDING, glyph = "plus", right = U.CoinsWords(RIDING), hint = L.GOAL_RIDING_DESC,
			onClick = function() ns.SetGoal(L.GOAL_RIDING, RIDING, "riding") end }
		choices[2] = { text = L.GOAL_OWN, glyph = "plus", onClick = function()
			Skin.AskText(L.GOAL_NAME_ASK, "", function(text) AskAmount(text, nil, 0) end, 40)
		end }
	end
	return Skin.ActionCard(owner, { title = L.GOAL, rows = choices, foot = L.GOAL_DESC, width = 280 })
end
