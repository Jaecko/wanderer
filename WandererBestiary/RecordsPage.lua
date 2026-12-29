local _, ns = ...

-- Your records: the creatures that made your hunt first, by their portraits (your nemesis, the most hunted, the highest, the first),
-- then your figures (a zero is not shown), each kind, the region the most complete, and your counts brought from another addon.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local L = ns.L

local Page = {}
ns.RecordsPage = Page

local FACE = 52
local TROPHY, FIGURE, KIND = 230, 150, 250 -- (the least room of each)

local window, page, area, story
local pools = { trophy = {}, figure = {}, kind = {}, place = {}, import = {} }

local function Grown(size) return math.floor(size * math.max(1, Skin.TextScale()) + 0.5) end
local function Tall(text, least) return math.ceil(U.Measure(text, "GetStringHeight", least or 14)) end

-- The pieces ----------------------------------------------------------------------------------------------------------

local function Line(owner, template, role, wrap)
	local text = Skin.Text(owner, template, role)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(wrap and true or false)
	return text
end

local make = {}
function make.trophy()
	local card = CreateFrame("Button", nil, area.canvas)
	card.ground = card:CreateTexture(nil, "BACKGROUND")
	card.ground:SetAllPoints()
	Skin.Edges(card, 1, 1, 1, 0.1)
	local hover = card:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	card.face = Skin.RoundPortrait(card, FACE)
	card.face:SetPoint("LEFT", 12, 0)
	card.chip = Line(card, "GameTooltipTextSmall", "kicker", true)
	card.name = Line(card, "GameFontNormal", "text", true)
	card.value = Line(card, "GameTooltipTextSmall", "gold")
	card.chip:SetPoint("TOPLEFT", FACE + 26, -10)
	card.name:SetPoint("TOPLEFT", card.chip, "BOTTOMLEFT", 0, -3)
	card.value:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
	card:SetScript("OnClick", function(self)
		Skin.Play("click")
		ns.ToggleCard(self.entry.id, window)
	end)
	Skin.Tooltip(card, function(self) return { self.entry.name, L.OPEN_CARD } end)
	return card
end
function make.figure()
	local figure = CreateFrame("Frame", nil, area.canvas)
	figure.value = Line(figure, "GameFontNormalLarge", "gold")
	figure.value:SetPoint("TOPLEFT")
	figure.name = Line(figure, "GameTooltipTextSmall", "soft", true)
	figure.name:SetPoint("TOPLEFT", figure.value, "BOTTOMLEFT", 0, -2)
	return figure
end
function make.kind()
	local row = CreateFrame("Frame", nil, area.canvas)
	row.name = Line(row, "GameTooltipText", "text")
	row.name:SetPoint("TOPLEFT")
	row.value = Skin.Text(row, "GameTooltipTextSmall", "soft")
	row.value:SetPoint("TOPRIGHT", 0, -1)
	row.line = Skin.ProgressLine(row, 3)
	row.line:SetPoint("BOTTOMLEFT")
	row.line:SetPoint("BOTTOMRIGHT")
	return row
end
function make.place()
	local tile = CreateFrame("Button", nil, area.canvas)
	Skin.Picture(tile)
	Skin.Edges(tile, Skin.RGB("gold", 0.45))
	tile.name = Line(tile, "GameFontNormal", "gold")
	tile.name:SetPoint("BOTTOMLEFT", tile, "LEFT", 14, 1)
	tile.value = Line(tile, "GameTooltipTextSmall", "text")
	tile.value:SetPoint("TOPLEFT", tile, "LEFT", 14, -3)
	tile:SetScript("OnClick", function(self)
		Skin.Play("click")
		ns.ShowRegion(self.region)
	end)
	Skin.Tooltip(tile, function(self) return { self.name:GetText() or "", L.TAB_HERE } end)
	return tile
end
function make.import()
	local button = Skin.SmallButton(area.canvas, "", function(self) self.entry.run() end)
	Skin.Tooltip(button, function(self) return self.entry.tip end)
	return button
end

-- A grid of one kind of piece, as many across as fit; fill(piece, entry, width) gives a piece's height: a row is as tall as its tallest.
local function Grid(kind, entries, least, gap, fill)
	local pool = pools[kind]
	local across = math.max(1, math.min(math.floor((story.wide + gap) / (Grown(least) + gap)), kind == "trophy" and #entries or 99))
	-- (four portraits: two and two rather than three and one)
	if kind == "trophy" and #entries == 4 and across == 3 then across = 2 end
	local width = math.floor((story.wide - gap * (across - 1)) / across)
	for first = 1, #entries, across do
		local tall = 0
		for index = first, math.min(first + across - 1, #entries) do
			local piece = pool[index] or make[kind]()
			pool[index] = piece
			piece.entry = entries[index]
			piece:SetWidth(width)
			piece:ClearAllPoints()
			piece:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", (index - first) * (width + gap), -story.y)
			piece:Show()
			tall = math.max(tall, fill(piece, entries[index], width))
		end
		for index = first, math.min(first + across - 1, #entries) do pool[index]:SetHeight(tall) end
		story:Gap(tall + gap)
	end
end

-- What they say -----------------------------------------------------------------------------------------------------------

local function Trophies(records)
	local out = {}
	local function Add(chip, id, value)
		local creature = ns.Creature(id)
		if creature then out[#out + 1] = { chip = chip, id = id, name = creature.name, value = value, creature = creature } end
	end
	if records.nemesis then Add(L.REC_NEMESIS, records.nemesis.id, L.STRIP_DEATHS:format(U.Thousands(records.nemesis.count))) end
	if records.most then Add(L.REC_MOST, records.most.id, ns.Times(records.most.count)) end
	if records.highest then Add(L.REC_HIGHEST, records.highest.id, L.LEVEL_SOME:format(records.highest.level)) end
	if records.firstKill then Add(L.REC_FIRST, records.firstKill.id) end
	return out
end

local function Figures(records)
	local out = {}
	local function Add(name, count, words) if count > 0 then out[#out + 1] = { name = name, value = words or U.Thousands(count) } end end
	local total = U.Thousands(ns.Total())
	Add(L.REC_TOTAL, records.total)
	Add(L.REC_BEST, records.best)
	Add(L.REC_STREAK, records.streak)
	Add(L.REC_DIED, records.died)
	Add(L.REC_DISCOVERED, records.discovered, L.REC_OF:format(U.Thousands(records.discovered), total))
	Add(L.REC_KILLED_KINDS, records.killed, L.REC_OF:format(U.Thousands(records.killed), total))
	Add(L.REC_RARES, records.rares)
	Add(L.REC_ELITES, records.elites)
	Add(L.REC_BOSSES, records.bosses)
	if records.kindMost then out[#out + 1] = { name = L.REC_KIND_MOST, value = records.kindMost } end
	return out
end

local function Kinds()
	local counts, out, db = {}, {}, ns.Journal()
	for _, creature in ipairs(ns.All()) do
		local count = counts[creature.kind] or { of = 0, killed = 0 }
		counts[creature.kind] = count
		count.of = count.of + 1
		if db.kills[creature.id] then count.killed = count.killed + 1 end
	end
	for kind = 1, 10 do
		local count = counts[kind]
		if count and count.killed > 0 and rawget(ns.LOCALES.enUS, "KIND_" .. kind) then
			out[#out + 1] = { name = L["KIND_" .. kind], share = count.killed / count.of,
				value = L.REC_KIND_VALUE:format(U.Thousands(count.killed), U.Thousands(count.of), math.floor(count.killed / count.of * 100 + 0.5)) }
		end
	end
	return out
end

-- Bringing your counts from another addon (KillTrack, while it is loaded too), or taking the last import back.
local function Imports()
	local preview, undo, out = ns.ImportPreview(), ns.Journal().importUndo, {}
	if preview then
		out[#out + 1] = { name = L.IMPORT_FROM:format(preview.source), words = L.IMPORT_FROM:format(preview.source) .. U.SEPARATOR .. L.IMPORT_COUNT:format(U.Thousands(#preview.changes)),
			run = function() ns.AskImport() end, tip = L.IMPORT_TIP }
	end
	if type(undo) == "table" then
		out[#out + 1] = { name = L.IMPORT_UNDO:format(undo.source or "?"), words = L.IMPORT_UNDO:format(undo.source or "?"), run = function()
			Skin.Ask(L.IMPORT_UNDO_ASK, function() ns.ImportUndo() end)
		end }
	end
	return out
end

-- The page ------------------------------------------------------------------------------------------------------------------

function Page.Draw()
	if not (page and page:IsShown() and area:GetWidth() > 1) then return end
	local records, open = ns.Records(), ns.CardShown()
	for _, pool in pairs(pools) do for _, piece in ipairs(pool) do piece:Hide() end end
	story:Begin()
	local trophies, figures = Trophies(records), Figures(records)
	if not (trophies[1] or figures[1]) then story:Words(L.RECORDS_NONE, "GameTooltipText", "soft", 6) end
	Grid("trophy", trophies, TROPHY, 10, function(card, one, width)
		card.ground:SetColorTexture(Skin.RGB(one.id == open and "gold" or "text", one.id == open and 0.14 or 0.04))
		ns.DrawFace(card.face, one.creature, true)
		card.chip:SetText(one.chip)
		card.name:SetText(one.name)
		card.value:SetText(one.value or "")
		for _, text in ipairs({ card.chip, card.name, card.value }) do text:SetWidth(width - FACE - 36) end
		return math.max(FACE + 20, 10 + Tall(card.chip, 12) + 3 + Tall(card.name) + 3 + Tall(card.value, 12) + 10)
	end)
	if figures[1] then
		story:Head(L.REC_HUNT, 10)
		story:Gap(4)
		Grid("figure", figures, FIGURE, 14, function(figure, one, width)
			figure.value:SetText(one.value)
			figure.name:SetText(one.name)
			figure.value:SetWidth(width)
			figure.name:SetWidth(width)
			return Tall(figure.value, 16) + 2 + Tall(figure.name, 12)
		end)
	end
	local kinds = Kinds()
	if kinds[1] then
		story:Head(L.REC_KINDS, 6)
		story:Gap(4)
		Grid("kind", kinds, KIND, 18, function(row, one, width)
			row.value:SetText(one.value)
			row.name:SetText(one.name)
			row.name:SetWidth(math.max(60, width - U.Measure(row.value, "GetStringWidth", 90) - 10))
			row.line:Set(one.share)
			return Tall(row.name) + 7
		end)
	end
	local region = records.zone and ns.RegionOf(records.zone.area)
	if region then
		story:Head(L.REC_ZONE, 2)
		Grid("place", { region }, 9999, 0, function(tile, _, width)
			local tall = Grown(54)
			tile.region = region
			tile:Paint({ area = region.area }, width * 0.62, tall - 2)
			tile.name:SetText(region.name)
			tile.value:SetText(L.REC_KIND_VALUE:format(U.Thousands(records.zone.done), U.Thousands(records.zone.of), math.floor(records.zone.done / records.zone.of * 100 + 0.5)))
			for _, text in ipairs({ tile.name, tile.value }) do text:SetWidth(math.floor(width * 0.7)) end
			return tall
		end)
	end
	local imports = Imports()
	if imports[1] then
		story:Head(L.IMPORT_HEADER, 14)
		for index, one in ipairs(imports) do
			local button = pools.import[index] or make.import()
			pools.import[index] = button
			button.entry = one
			button:SetText(one.words)
			button:Fit()
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -story.y)
			button:Show()
			story:Gap(button:GetHeight() + 6)
		end
	end
	story:End()
end

function Page.Build(owner, anchor)
	window = owner
	page = CreateFrame("Frame", nil, owner)
	page:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12)
	page:Hide()
	area = Skin.Scroller(page, { inside = true })
	area:SetPoint("TOPLEFT")
	area:EnableMouse(true)
	area.padTip = true
	story = Skin.Story(area)
end
function Page.Layout(width, height)
	width, height = math.floor(width), math.floor(height) - 2
	page:SetSize(width, height)
	area:SetSize(width, height)
	Page.Draw()
end
function Page.SetShown(on) page:SetShown(on) end
function Page.Reset() area:ScrollTo(0) end

-- (tests)
function Page.Frames() return { area = area, pools = pools, story = story } end
