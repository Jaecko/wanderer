local _, ns = ...
local L = ns.L

-- The carnet (2026-12-12): the run book's page in the book of adventures, in two views: the play sessions (SessionsPage.lua),
-- which open by themselves, and the places, here. On top, the two views, what it is, how it counts (sure: the
-- merchants' prices; probable: the auction's, an item already sold at the price it really fetched), how many dungeons
-- this hour and the tour's button. Then three great tiles (your best place, all your runs, all they brought in), left out of
-- a window too low for them. Then the places on their pictures, the best per hour first, and the one chosen told beside them
-- (its picture, its story, its figures); under them your
-- runs of that place, one removable each, and where its money comes from, on average. The book's window (WandererQuests/Window.lua) lays
-- it in its own area when its tab is chosen; nothing here asks the game for a group.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Money = U and U.Coins

local HEAD_H = 44
local MAIN_ROWS, MAIN_ROW_LEAST, MAIN_MOST = 5, 38, 12 -- (the places' rows at first, a row's height, the most it grows to)
local RUN_ROWS, RUN_ROW, RUN_MOST = 6, 24, 20
local GAP, VIEWS_H = 12, 26
local LEAST_ROWS = 3 -- (the places' rows a low window keeps)
local MAIN_FIRST, PANEL_LEAST, CARNET_WORDS = 530, 290, 330 -- (the height left under the heading at first; a panel's least height; the room the heading's words need beside the controls)
local KINDS = { "skin", "herb", "ore", "fish" }
-- (the roles of the bars of the money's origin: gold for what is picked up, silver for the merchant's, blue for the auction's)
local ROLE = { coins = "gold", quest = "gold", merchant = "soft", plus = "blue", gather = "good", repair = "bad" }

local Carnet = {}
ns.Carnet = Carnet

local tiles = {} -- (the three great ones)
local views, view -- (the two views; the one looked at: "sessions" or "places")
local carnet, main, hero, runsTable, runsPanel, partsPanel, empty, choices, tourButton, hourPanel
local selected -- the place chosen ("kind|place")
local list = {} -- the places, as drawn
local parts = {} -- the bars of the money's origin
local drawn, drawnMost = {}, 1 -- (what they show, and the longest one)
local headH = HEAD_H
local mainRow = MAIN_ROW_LEAST -- (a place's row: its name and, under it, its group and levels: as tall as two lines of words)
local barsRoom = 200 -- (the height the money's bars share)
local rowRoom = 300 -- (the width of a bar's row in the money panel)
local shownRow, shownMode -- (the place chosen and the way of counting, as last gathered: what the rows are drawn from)
local laid = {} -- (the room last given, and the height the notes took then)

-- Words -------------------------------------------------------------------------------------------------------------

local function When(run)
	local now = ns.Now()
	local at = tonumber(run.start) or now
	return U.DayWord(at, now) or U.ShortDate(at)
end
ns.When = When

local function PlaceName(row)
	if row.kind == "tour" then return L.TOUR_NAME:format(tostring(row.place)) end
	return tostring(row.place)
end
ns.PlaceName = PlaceName

-- The hour's entries, in the color of how near the limit is.
function ns.HourText()
	local count = ns.EntriesThisHour()
	return Skin.Colorize(L.HOUR_ENTRIES:format(count), count >= 5 and "bad" or count == 4 and "warn" or "good")
end

-- The levels of a dungeon, as the game's list gives them ("44 to 54"), else nothing.
local bands -- map -> its levels, read once for each drawing
local function Band(row)
	if row.kind ~= "dungeon" or not row.mapID then return nil end
	if not bands then
		bands = {}
		for _, activity in ipairs(ns.Activities(ns.CATEGORIES.dungeons)) do
			if activity.map and activity.low > 0 and activity.high > activity.low and not bands[activity.map] then
				bands[activity.map] = L.LEVELS_TO:format(activity.low, activity.high)
			end
		end
	end
	return bands[row.mapID]
end

local function GroupWord(row) return row.size > 1 and L.GROUP_OF:format(row.size) or L.ALONE end

-- Under a place's name: its usual group, its levels (a tour: what it gathers).
local function Detail(row)
	local bits = {}
	if row.kind == "tour" then
		local kinds = {}
		for _, kind in ipairs(KINDS) do
			if (row.kinds[kind] or 0) > 0 then kinds[#kinds + 1] = L["KIND_" .. kind] end
		end
		if kinds[1] then bits[#bits + 1] = table.concat(kinds, " / ") end
	end
	bits[#bits + 1] = GroupWord(row)
	bits[#bits + 1] = Band(row)
	return table.concat(bits, " · ")
end

local function Art(row)
	if row.kind == "tour" then return { zone = tonumber(row.mapID) } end
	return { map = tonumber(row.mapID), category = 2 }
end

-- Names of what was gathered, joined with the language's "and" ("Skins and herbs"; many: "Gathering").
local function GatherName(kinds)
	local names = {}
	for _, kind in ipairs(KINDS) do
		if (kinds[kind] or 0) > 0 then names[#names + 1] = L["GATHER_" .. kind] end
	end
	if #names == 0 then return nil end
	if #names == 1 then return names[1] end
	if #names == 2 then return names[1] .. L.LIST_AND .. names[2] end
	return L.PART_GATHER_ALL
end

local function Chosen()
	for _, row in ipairs(list) do
		if row.key == selected then return row end
	end
	return list[1]
end

-- Pieces ------------------------------------------------------------------------------------------------------------

-- A bar of the money's origin: its words, its length, its amount.
local function ModuleRow(parent, index)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(22)
	row.label = Skin.Text(row, "GameTooltipText", "soft")
	row.label:SetPoint("LEFT", row, "LEFT", 0, 0)
	row.label:SetWidth(150)
	row.label:SetJustifyH("LEFT")
	if row.label.SetWordWrap then row.label:SetWordWrap(false) end
	row.amount = Skin.Text(row, "GameTooltipText", "soft")
	row.amount:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	row.amount:SetWidth(130)
	row.amount:SetJustifyH("RIGHT")
	row.track = row:CreateTexture(nil, "BACKGROUND")
	row.track:SetColorTexture(1, 1, 1, 0.07)
	row.track:SetHeight(8)
	row.track:SetPoint("LEFT", row.label, "RIGHT", 8, 0)
	row.track:SetPoint("RIGHT", row.amount, "LEFT", -8, 0)
	row.fill = row:CreateTexture(nil, "ARTWORK")
	row.fill:SetHeight(8)
	row.fill:SetPoint("LEFT", row.track, "LEFT", 0, 0)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, -(44 + (index - 1) * 26))
	row:SetPoint("RIGHT", parent, "RIGHT", -14, 0)
	return row
end

-- The place chosen, on its picture: its name, its group and levels, a word of its story when there is the room, its figures.
local function Hero(parent)
	local card = CreateFrame("Frame", nil, parent)
	Skin.Picture(card)
	Skin.Edges(card, Skin.RGB("gold", 0.45))
	card.name = Skin.Text(card, "GameFontNormalLarge", "gold")
	card.name:SetPoint("TOPLEFT", 16, -12)
	card.detail = Skin.Text(card, "GameTooltipTextSmall", "soft")
	card.detail:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
	card.story = Skin.Text(card, "GameTooltipText", "text")
	card.story:SetPoint("TOPLEFT", card.detail, "BOTTOMLEFT", 0, -8)
	for _, text in ipairs({ card.name, card.detail, card.story }) do text:SetJustifyH("LEFT") end
	card.name:SetWordWrap(false)
	card.story:SetWordWrap(true)
	card.figures = {}
	for index = 1, 5 do
		local one = { caption = Skin.Caps(card, "", "kicker"), value = Skin.Text(card, "GameFontNormal", index == 1 and "gold" or "text") }
		one.value:SetPoint("BOTTOMLEFT", one.caption, "TOPLEFT", 0, 3)
		card.figures[index] = one
	end
	function card:Tell(row, mode)
		self.row = row
		self.name:SetText(PlaceName(row))
		self.detail:SetText((row.runs == 1 and Skin.Colorize(L.ONE_RUN, "warn") .. " · " or "") .. Detail(row))
		self.words = row.kind == "dungeon" and Skin.PlaceStory(nil, tonumber(row.mapID)) or nil
		self.story:SetText(self.words or "")
		local gather = row.parts[mode].gather
		local said = { { L.COL_PER_HOUR, Money(row.perHour[mode]) }, { L.COL_PER_RUN, Money(row.perRun[mode]) }, { L.COL_AVG, U.Duration(row.avg) },
			{ L.COL_RUNS, tostring(row.runs) }, gather > 0 and { L.COL_GATHER, Money(gather) } or nil }
		for index, one in ipairs(self.figures) do
			one.on = said[index] ~= nil
			one.caption:SetText(one.on and U.Upper(said[index][1]) or "")
			one.value:SetText(one.on and said[index][2] or "")
		end
	end
	-- (the height its words need, its story aside)
	function card:Least()
		return math.ceil(12 + U.Measure(self.name, "GetStringHeight", 16) + 4 + U.Measure(self.detail, "GetStringHeight", 12) + 12
			+ U.Measure(self.figures[1].value, "GetStringHeight", 14) + 3 + U.Measure(self.figures[1].caption, "GetStringHeight", 12) + 12)
	end
	function card:Lay(width, height)
		self:SetSize(width, height)
		self.name:SetWidth(width - 32)
		self.story:SetWidth(math.floor(width * 0.7))
		self.story:SetShown(self.words ~= nil and self:Least() + 8 + U.Measure(self.story, "GetStringHeight", 14) <= height)
		-- (each as wide as its words, as many as fit)
		local x = 16
		for _, one in ipairs(self.figures) do
			local wide = math.max(U.Measure(one.caption, "GetStringWidth", 40), U.Measure(one.value, "GetStringWidth", 40))
			local fits = one.on and x + wide <= width - 10
			one.caption:SetShown(fits)
			one.value:SetShown(fits)
			if fits then
				one.caption:ClearAllPoints()
				one.caption:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, 12)
				x = x + math.ceil(wide) + 22
			end
		end
		if self.row then self:Paint(Art(self.row), width * 0.7, height - 2) end
	end
	return card
end

local function Heading(parent, text)
	local title = Skin.Caps(parent, text, "kicker")
	title:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, -12)
	title:SetPoint("RIGHT", parent, "RIGHT", -14, 0)
	title:SetJustifyH("LEFT")
	if title.SetWordWrap then title:SetWordWrap(false) end
	return title
end

local function Remove(run, row)
	Skin.Ask(L.REMOVE_ASK:format(When(run), PlaceName(row)), function()
		ns.BookRemove(run)
	end)
end

-- The page ----------------------------------------------------------------------------------------------------------

-- Made once, in the window's own area (under its rule): width and height are that area's at first; Carnet.Layout lays it
-- for any other.
function Carnet.Build(window, anchor, width, height)
	carnet = CreateFrame("Frame", nil, window)
	carnet:SetSize(width, height)
	carnet:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	carnet:Hide()
	-- The heading: what it is, on the left; the way of counting, the hour and the tour, on the right.
	views = Skin.Tabs(carnet, { { "sessions", L.VIEW_SESSIONS }, { "places", L.VIEW_PLACES } }, function(key) Carnet.View(key) end)
	views:SetPoint("TOPLEFT", carnet, "TOPLEFT", 0, 0)
	carnet.sub = Skin.Text(carnet, "GameTooltipText", "muted")
	carnet.sub:SetPoint("TOPLEFT", views, "BOTTOMLEFT", 0, -4)
	carnet.sub:SetJustifyH("LEFT")
	ns.SessionsPage.Build(carnet)
	tourButton = Skin.SmallButton(carnet, L.TOUR_START, function() ns.BookTour() end, L.TOUR_DESC)
	hourPanel = Skin.Panel(carnet)
	hourPanel:SetHeight(Skin.BUTTON.small)
	hourPanel.text = Skin.Text(hourPanel, "GameTooltipText", "good")
	hourPanel.text:SetPoint("CENTER")
	choices = Skin.Choices(carnet, { { "sure", L.BOOK_SURE }, { "probable", L.BOOK_PROBABLE } }, function(key)
		ns.BookMode(key)
		Carnet.Draw()
	end, Skin.BUTTON.small)
	-- The three great tiles.
	for index = 1, 3 do tiles[index] = Skin.StatBox(carnet) end
	-- The places.
	mainRow = math.max(MAIN_ROW_LEAST, 2 * Skin.LineHeight(Skin.FontFor("GameTooltipText")) + 8)
	main = Skin.PictureList(carnet, { tile = function(row)
		local once = row.runs == 1 and Skin.Colorize(L.ONE_RUN, "warn") .. " · " or ""
		return { name = PlaceName(row), word = once .. L.TILE_PER_HOUR:format(Money(row.perHour[shownMode])), role = row == list[1] and "gold" or "soft",
			art = Art(row), sign = row == list[1] and "star" or nil, right = true }
	end, onClick = function(row)
		selected = row.key
		Carnet.Draw()
	end })
	hero = Hero(carnet)
	-- Under them: the runs of the place chosen, and where its money comes from.
	runsPanel = Skin.Panel(carnet)
	runsPanel.title = Heading(runsPanel)
	runsTable = Skin.Table(runsPanel, {
		width = 100, rows = RUN_ROWS, most = RUN_MOST, rowHeight = RUN_ROW, icon = false, nameTitle = L.COL_WHEN, action = 28, nameLeast = 80,
		columns = {
			{ key = "group", title = L.GROUP, width = 84, justify = "LEFT", drop = 2 }, { key = "time", title = L.COL_TIME, width = 70, drop = 1 },
			{ key = "gain", title = L.COL_GAIN, width = 120 },
		},
		onClick = function() end,
		onDraw = function() Carnet.Paint() end,
	})
	runsTable:SetPoint("TOPLEFT", runsPanel, "TOPLEFT", 14, -36)
	runsTable:EachRow(function(row)
		if row.action then
			row.action:SetHeight(RUN_ROW - 6)
			Skin.Glyph(row.action, "close", 10):SetPoint("CENTER")
			Skin.Tooltip(row.action, L.REMOVE_RUN)
		end
	end)
	runsPanel.note = Skin.Text(runsPanel, "GameTooltipTextSmall", "warn")
	runsPanel.note:SetPoint("BOTTOMLEFT", runsPanel, "BOTTOMLEFT", 14, 12)
	runsPanel.note:SetPoint("RIGHT", runsPanel, "RIGHT", -14, 0)
	runsPanel.note:SetJustifyH("LEFT")
	partsPanel = Skin.Panel(carnet)
	partsPanel.title = Heading(partsPanel, L.MONEY_WHERE)
	for index = 1, 6 do parts[index] = ModuleRow(partsPanel, index) end
	partsPanel.rule = Skin.Rule(partsPanel, false, 0.2)
	partsPanel.rule:SetPoint("BOTTOMLEFT", partsPanel, "BOTTOMLEFT", 14, 96)
	partsPanel.rule:SetPoint("RIGHT", partsPanel, "RIGHT", -14, 0)
	partsPanel.total = Skin.Caps(partsPanel, L.COL_PER_RUN)
	partsPanel.total:SetPoint("TOPLEFT", partsPanel.rule, "BOTTOMLEFT", 0, -8)
	partsPanel.totalValue = Skin.Text(partsPanel, "GameTooltipText", "gold")
	partsPanel.totalValue:SetPoint("TOPRIGHT", partsPanel.rule, "BOTTOMRIGHT", 0, -8)
	partsPanel.note = Skin.Text(partsPanel, "GameTooltipTextSmall", "muted")
	partsPanel.note:SetPoint("BOTTOMLEFT", partsPanel, "BOTTOMLEFT", 14, 12)
	partsPanel.note:SetPoint("RIGHT", partsPanel, "RIGHT", -14, 0)
	partsPanel.note:SetJustifyH("LEFT")
	partsPanel.note:SetJustifyV("BOTTOM")
	-- A book still empty (or off): what to do.
	empty = Skin.Empty(carnet)
	Carnet.Layout(width, height)
	return carnet
end

-- The places' bars of money, as long as the money is (from what was drawn last): drawn again when the room changed.
local function FillBars()
	-- (the words and the amounts as wide as the longest of them, at least the share of the room each had)
	local widest, amounts = 0, 0
	for index, row in ipairs(parts) do
		if drawn[index] and row:IsShown() then
			widest = math.max(widest, U.Measure(row.label, "GetStringWidth", 0))
			amounts = math.max(amounts, U.Measure(row.amount, "GetStringWidth", 0))
		end
	end
	-- (the bars as far apart as the height allows: the panel is not left empty under them, the last clear of the total's line)
	local count = 0
	for index = 1, #parts do if drawn[index] then count = count + 1 end end
	local pitch = math.max(20, math.min(26 + math.max(0, math.floor((barsRoom - 150) / math.max(count, 4))), 60, math.floor((barsRoom - 10) / math.max(1, count - 1))))
	for index, row in ipairs(parts) do row:SetPoint("TOPLEFT", partsPanel, "TOPLEFT", 14, -(44 + (index - 1) * pitch)) end
	local labelW = math.min(math.floor(rowRoom * 0.5), math.max(132, math.min(200, math.floor(rowRoom * 0.37)), math.ceil(widest) + 4))
	local amountW = math.min(math.floor(rowRoom * 0.4), math.max(90, math.min(150, math.floor(rowRoom * 0.32)), math.ceil(amounts) + 4))
	for index, row in ipairs(parts) do
		row.label:SetWidth(labelW)
		row.amount:SetWidth(amountW)
		local part = drawn[index]
		if part and row:IsShown() then
			local room = row.track:GetWidth()
			row.fill:SetWidth(math.max(1, (room and room > 0 and room or 100) * math.min(1, part[3] / drawnMost)))
		end
	end
end

-- The heading's pieces: one line when the words and the three controls have the room, else the controls under the words.
-- Returns the height it takes.
local function LayoutHead(width)
	local places = view == "places"
	local controls = (places and choices:GetWidth() + 10 or 0) + hourPanel:GetWidth() + 10 + tourButton:GetWidth()
	local room = width - controls - 16
	local wide = room >= math.max(CARNET_WORDS, views:GetWidth())
	carnet.sub:SetWidth(wide and room or width)
	tourButton:ClearAllPoints()
	hourPanel:ClearAllPoints()
	choices:ClearAllPoints()
	if wide then
		tourButton:SetPoint("TOPRIGHT", carnet, "TOPRIGHT", 0, 0)
		hourPanel:SetPoint("RIGHT", tourButton, "LEFT", -10, 0)
		choices:SetPoint("RIGHT", hourPanel, "LEFT", -10, 0)
		local words = VIEWS_H + 4 + (carnet.sub:GetHeight() or 14)
		return math.max(HEAD_H, math.floor(words + GAP))
	end
	local words = math.floor(VIEWS_H + 4 + (carnet.sub:GetHeight() or 14) + 8)
	choices:SetPoint("TOPLEFT", carnet, "TOPLEFT", 0, -words)
	if places then hourPanel:SetPoint("LEFT", choices, "RIGHT", 10, 0) else hourPanel:SetPoint("TOPLEFT", carnet, "TOPLEFT", 0, -words) end
	tourButton:SetPoint("LEFT", hourPanel, "RIGHT", 10, 0)
	return words + Skin.BUTTON.small + GAP
end

-- Every piece for this room: the places as many rows as fit, the two panels under them (the runs' list taller, the
-- money's bars further apart), the bars drawn again.
function Carnet.Layout(width, height)
	if not carnet then return end
	width, height = math.floor(width), math.floor(height)
	laid.width, laid.height, laid.busy = width, height, true
	carnet:SetSize(width, height)
	headH = LayoutHead(width)
	-- (under the heading)
	empty:ClearAllPoints()
	empty:SetPoint("TOPLEFT", carnet, "TOPLEFT", 20, -(headH + Skin.EMPTY_TOP))
	empty:SetPoint("TOPRIGHT", carnet, "TOPRIGHT", -20, -(headH + Skin.EMPTY_TOP))
	ns.SessionsPage.Place(headH)
	ns.SessionsPage.Layout(width, height - headH)
	-- (the tiles only when the places and the panels keep their room)
	local tileW = math.floor((width - 2 * GAP) / 3)
	local tileH = Skin.StatRow(tiles, tileW)
	laid.tiles = height - headH - tileH - 2 * GAP >= 18 + LEAST_ROWS * mainRow + PANEL_LEAST
	for index, tile in ipairs(tiles) do
		tile:ClearAllPoints()
		tile:SetPoint("TOPLEFT", carnet, "TOPLEFT", (index - 1) * (tileW + GAP), -headH)
		tile:SetShown(laid.tiles and shownRow ~= nil and view == "places")
	end
	if laid.tiles then headH = headH + tileH + GAP end
	-- (the extra height shared: most to the places' rows, the rest to the panels)
	local avail = height - headH - GAP
	local rows = math.max(LEAST_ROWS, math.min(MAIN_MOST, MAIN_ROWS + math.floor((avail - MAIN_FIRST) * 0.7 / mainRow + 0.5)))
	-- (very large words: a row less rather than the panels under the window)
	if Skin.TextScale() > 1.3 then rows = math.max(2, math.min(rows, math.floor((avail - 18 - GAP - PANEL_LEAST) / mainRow))) end
	main:ClearAllPoints()
	main:SetPoint("TOPLEFT", carnet, "TOPLEFT", 0, -headH)
	local listW = math.floor((width - GAP) * 0.36)
	local mainH = math.max(18 + rows * mainRow, hero:Least())
	main:SetSize(listW, mainH)
	hero:ClearAllPoints()
	hero:SetPoint("TOPRIGHT", carnet, "TOPRIGHT", 0, -headH)
	hero:Lay(width - listW - GAP, mainH)
	local top = headH + mainH + GAP
	local panelH = math.max(PANEL_LEAST, height - top)
	local leftW = math.floor((width - GAP) * 0.53)
	runsPanel:SetSize(leftW, panelH)
	runsPanel:ClearAllPoints()
	runsPanel:SetPoint("TOPLEFT", carnet, "TOPLEFT", 0, -top)
	runsPanel.note:SetWidth(leftW - 28)
	local runNote = runsPanel.note:GetStringHeight() or 0
	local reserve = runNote > 0 and runNote + 24 or 14
	runsTable:Resize(leftW - 28, panelH - 36 - reserve)
	partsPanel:SetSize(width - leftW - GAP, panelH)
	partsPanel:ClearAllPoints()
	partsPanel:SetPoint("TOPRIGHT", carnet, "TOPRIGHT", 0, -top)
	rowRoom = width - leftW - GAP - 28
	-- (the bars further apart as the panel is tall; never into the line of the total)
	local noteH = (partsPanel.note:GetStringHeight() or 0)
	local ruleOff = math.max(96, 12 + noteH + 8 + (partsPanel.total:GetHeight() or 16) + 14)
	partsPanel.rule:SetPoint("BOTTOMLEFT", partsPanel, "BOTTOMLEFT", 14, ruleOff)
	barsRoom = panelH - ruleOff - 44 - 20
	FillBars()
	laid.runNote, laid.partNote, laid.busy = math.floor(runNote), math.floor(noteH), false
end

local function DrawHeader(on)
	local mode = ns.BookMode()
	choices:Select(mode)
	tourButton:SetLabel(ns.BookTourOpen() and L.TOUR_STOP or L.TOUR_START)
	tourButton:SetEnabled(on)
	hourPanel.text:SetText(ns.HourText())
	hourPanel:SetWidth(U.Measure(hourPanel.text, "GetStringWidth", 60) + 24)
end

-- The great tiles: the place that pays best by the hour, how many runs in how long, all they brought in.
local function DrawTiles(mode)
	local best, runs, secs, money = list[1], 0, 0, 0
	for _, row in ipairs(list) do
		runs, secs = runs + row.runs, secs + row.all.secs
		money = money + row.all.perRun[mode] * row.runs
	end
	tiles[1]:Set(L.TILE_BEST, PlaceName(best), L.TILE_PER_HOUR:format(Money(best.perHour[mode])), "gold")
	tiles[2]:Set(L.TILE_RUNS, tostring(runs), L.TILE_TIME:format(U.Duration(secs)))
	tiles[3]:Set(L.TILE_MONEY, Money(money), L.TILE_PER_HOUR:format(Money(secs > 0 and money / secs * 3600 or 0)))
end

local function DrawRuns(mode, current)
	local heading = (current.kind == "tour" and L.RUNS_OF_TOUR or L.RUNS_OF):format(tostring(current.place))
	runsPanel.title:SetText(Skin.GameWindows() and heading or U.Upper(heading))
	local runs = ns.BookRuns(ns.BookMe(), current.key)
	local out = {}
	for _, one in ipairs(current.outs or {}) do out[one.run] = true end
	runsTable:Clamp(#runs)
	for index, frame in ipairs(runsTable.rows) do
		local run = runs[runsTable.offset + index]
		if not run then
			frame:Fill(nil)
		else
			local special = out[run]
			local gain = Money(ns.RunValues(run)[mode])
			frame:Fill({ key = tostring(run.start), name = When(run), color = special and { Skin.RGB("warn") } or { Skin.RGB("text") } }, false, {
				group = L.RUN_GROUP:format(tonumber(run.size) or 1, tonumber(run.level) or 0), time = U.Duration(ns.RunSecs(run)),
				gain = special and Skin.Colorize(gain, "warn") or gain,
			}, nil, nil, "", function() Remove(run, current) end)
		end
	end
	-- The exceptional runs, left out of the means: said, with what they would make.
	local notes = {}
	for _, one in ipairs(current.outs or {}) do
		local key = one.value.topKey
		local name = key and U.ItemName(tonumber(tostring(key):match("^%d+")) or key)
		notes[#notes + 1] = L.OUTLIER_NOTE:format(U.ShortDate(tonumber(one.run.start) or 0),
			type(name) == "string" and name or L.ITEM_UNKNOWN, Money(one.value.top), Money(current.all.perHour[mode]))
	end
	runsPanel.note:SetText(table.concat(notes, "\n"))
end

local function DrawParts(mode, current)
	local means = current.parts[mode]
	-- (no the Auction module, or turned off: no price of the auction to count, but in the runs of when it was there)
	local auction = WandererAuction
	local priced = type(auction) == "table" and auction.IsOn ~= nil and auction.IsOn() or false
	local shown = {
		{ "coins", L.PART_COINS, means.coins }, { "quest", L.PART_QUEST, means.quest }, { "merchant", L.PART_MERCHANT, means.merchant },
	}
	if mode == "probable" and (priced or means.plus > 0) then shown[#shown + 1] = { "plus", L.PART_PLUS, means.plus } end
	local gatherName = GatherName(current.kinds)
	if gatherName or means.gather > 0 then shown[#shown + 1] = { "gather", gatherName or L.PART_GATHER_ALL, means.gather } end
	if means.repair > 0 then shown[#shown + 1] = { "repair", L.PART_REPAIR, means.repair } end
	local most = 1
	for _, part in ipairs(shown) do most = math.max(most, part[3]) end
	drawn, drawnMost = shown, most
	for index, row in ipairs(parts) do
		local part = shown[index]
		row:SetShown(part ~= nil)
		if part then
			local bad = part[1] == "repair"
			row.label:SetText(bad and Skin.Colorize(part[2], "bad") or part[2])
			row.amount:SetText(bad and Skin.Colorize("-" .. Money(part[3]), "bad") or Money(part[3]))
			row.fill:SetColorTexture(Skin.RGB(ROLE[part[1]], 1))
			row.fill:SetShown(part[3] > 0)
		end
	end
	FillBars()
	partsPanel.totalValue:SetText(Money(current.perRun[mode]))
	partsPanel.note:SetText(mode ~= "probable" and L.NOTE_SURE or priced and L.NOTE_PROBABLE or L.NOTE_PROBABLE_ALONE)
end

-- The rows, from what Carnet.Draw last gathered (also as the room changes: nothing asked of the book again).
function Carnet.Paint()
	if carnet and view == "sessions" then return ns.SessionsPage.Paint() end
	if not (carnet and shownRow and view == "places") then return end
	DrawTiles(shownMode)
	main:Draw(list, shownRow)
	DrawRuns(shownMode, shownRow)
	DrawParts(shownMode, shownRow)
	-- (the notes' height decides the room left to the runs and to the bars: laid again when it changed)
	local runNote, partNote = math.floor(runsPanel.note:GetStringHeight() or 0), math.floor(partsPanel.note:GetStringHeight() or 0)
	if (runNote ~= laid.runNote or partNote ~= laid.partNote) and laid.width and not laid.busy then
		Carnet.Layout(laid.width, laid.height)
	end
end

function Carnet.Draw()
	if not carnet then return end
	bands = nil
	local on = ns.BookOn()
	-- (the sessions first, as long as they are followed)
	view = view or (ns.Sessions.On() and "sessions" or "places")
	views:Select(view)
	local places = view == "places"
	carnet.sub:SetText(places and L.CARNET_SUB or L.SESSIONS_SUB)
	choices:SetShown(places)
	DrawHeader(on)
	ns.SessionsPage.SetShown(not places)
	if not places then
		shownRow = nil
		for _, piece in ipairs({ main, hero, runsPanel, partsPanel }) do piece:Hide() end
		if laid.width then Carnet.Layout(laid.width, laid.height) end
		local any = on and ns.SessionsPage.Draw()
		ns.SessionsPage.SetShown(any)
		empty:SetShown(not any)
		if not any then empty:SetText(not on and L.BOOK_OFF or ns.Sessions.On() and L.SESSIONS_EMPTY or L.SESSIONS_OFF) end
		return
	end
	list = on and ns.BookSummary(ns.BookMe()) or {}
	local mode = ns.BookMode()
	table.sort(list, function(a, b)
		if a.perHour[mode] ~= b.perHour[mode] then return a.perHour[mode] > b.perHour[mode] end
		return tostring(a.place) < tostring(b.place)
	end)
	local row = Chosen()
	selected = row and row.key or nil
	shownRow, shownMode = row, mode
	-- (the controls' words changed: the heading laid again, the tiles with it)
	if row then
		DrawTiles(mode)
		hero:Tell(row, mode)
	end
	if laid.width then Carnet.Layout(laid.width, laid.height) end
	main:SetShown(row ~= nil)
	hero:SetShown(row ~= nil)
	runsPanel:SetShown(row ~= nil)
	partsPanel:SetShown(row ~= nil)
	empty:SetShown(row == nil)
	if not row then
		empty:SetText(on and L.CARNET_EMPTY or L.BOOK_OFF)
		return
	end
	Carnet.Paint()
end

-- Something counted changed while the page is looked at.
function Carnet.Refresh()
	if carnet and carnet:IsVisible() then Carnet.Draw() end
end

-- The view looked at ("sessions", "places").
function Carnet.View(key)
	view = key
	Carnet.Draw()
end

-- Every second (RunLine.lua): the session going on told again each minute while it is looked at.
local minute = 0
function Carnet.Tick()
	minute = (minute + 1) % 60
	if minute == 0 and view == "sessions" then Carnet.Refresh() end
end

function Carnet.SetShown(shown)
	if carnet then carnet:SetShown(shown) end
end

-- A place chosen from outside (the end card's "See the book").
function Carnet.Choose(kind, place)
	selected = ns.RunKey(kind, place)
	Carnet.View("places")
	-- (its line brought into view)
	for _, row in ipairs(carnet and list or {}) do if row.key == selected then return main:Seek(row) end end
end

-- (tests)
function Carnet.Frames() return { carnet = carnet, main = main, hero = hero, runs = runsTable, parts = parts, hour = hourPanel, tour = tourButton, empty = empty,
	choices = choices, views = views, tiles = tiles, runsPanel = runsPanel, partsPanel = partsPanel } end
function Carnet.Selected() return selected end
function Carnet.List() return list end
