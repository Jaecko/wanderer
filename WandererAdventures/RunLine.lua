local _, ns = ...
local L = ns.L

-- The run book, seen while it happens (2026-12-12). During a dungeon run or a tour: a small quiet line under the
-- quests' tracker (the place, the time, what you earned so far, your average here at the same time, the dungeons of
-- the hour), placed like Wanderer's other pieces of the screen. When a run closes (10 minutes after you left, a reset,
-- the end of a tour): a card with what it made against your average, held back until the fight is over. Each one has its
-- option. Drawn at each gain and once a second at most: nothing else is done in a fight.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local LINE_W = 270 -- the line's width, for words of the usual size
local TICK = 1 -- seconds between two drawings of the line
local LATE = 720 -- a run closed longer ago than this (the 10 minutes and a little) is not announced
local AVERAGE_AGE = 60 -- seconds a place's average is kept

local line, card, driver
local lastDraw, clock = -100, 0
local queue = {} -- runs closed, waiting for the end of a fight
local average = { key = nil, at = -100, row = nil }
local placed = false

local Now, Money = ns.Now, U and U.Coins

local function Setting(name)
	local settings = ns.Settings()
	return ns.BookOn() and settings ~= nil and settings[name] and true or false
end

-- A place's row of the book, without the run counting now (its average, as it was before this run).
local function AverageOf(run)
	local key = ns.RunKey(run.kind, run.place)
	if average.key ~= key or average.run ~= run or GetTime() - average.at > AVERAGE_AGE then
		average = { key = key, run = run, at = GetTime() }
		for _, row in ipairs(ns.BookSummary(ns.BookMe(), run)) do
			if row.key == key then average.row = row end
		end
	end
	return average.row
end

-- The line ---------------------------------------------------------------------------------------------------------

local function DefaultPlace()
	-- (under the quests' tracker when it is there, else near the top right)
	local tracker = rawget(_G, "ObjectiveTrackerFrame")
	local top = Clean(Safe(UIParent.GetTop, UIParent))
	local bottom = tracker and tracker:IsShown() and Clean(Safe(tracker.GetBottom, tracker))
	if type(bottom) == "number" and top then
		local scale = (Clean(Safe(tracker.GetEffectiveScale, tracker)) or 1)
			/ math.max(0.01, Clean(Safe(UIParent.GetEffectiveScale, UIParent)) or 1)
		return { "TOPRIGHT", "TOPRIGHT", -40, -(top - bottom * scale) - 14 }
	end
	return { "TOPRIGHT", "TOPRIGHT", -40, -360 }
end

local function MakeLine()
	line = Skin.CreateWindow("WandererAdventuresRunLine", "MEDIUM", nil, true)
	line:EnableMouse(false)
	line:SetSize(LINE_W, 96)
	line:SetClampedToScreen(true)
	line:SetAlpha(0.92)
	line.name = Skin.Text(line, "GameTooltipHeaderText", "gold")
	line.name:SetPoint("TOPLEFT", line, "TOPLEFT", 12, -10)
	line.name:SetJustifyH("LEFT")
	line.name:SetWordWrap(true)
	line.name:SetMaxLines(2)
	line.time = Skin.Text(line, "GameTooltipText", "muted")
	line.time:SetPoint("TOPRIGHT", line, "TOPRIGHT", -12, -10)
	line.name:SetPoint("RIGHT", line.time, "LEFT", -8, 0)
	local function Row(role)
		local label = Skin.Text(line, "GameTooltipTextSmall", role)
		label:SetJustifyH("LEFT")
		local value = Skin.Text(line, "GameTooltipTextSmall", role)
		value:SetJustifyH("RIGHT")
		label:SetPoint("RIGHT", value, "LEFT", -6, 0)
		label:SetWordWrap(true)
		label:SetMaxLines(2)
		return label, value
	end
	line.gainLabel, line.gain = Row("text")
	line.avgLabel, line.avg = Row("muted")
	line.hourLabel = Skin.Text(line, "GameTooltipTextSmall", "good")
	line.gainLabel:SetText(L.LINE_GAINED)
	if not (W.PlaceApply("adventuresRunLine", line)) then
		local spot = DefaultPlace()
		line:SetPoint(spot[1], UIParent, spot[2], spot[3], spot[4])
	end
end

-- Its rows one under the other, each as high as its words (a long name or average goes on two lines).
local function LayoutLine()
	line:SetWidth(math.floor(LINE_W * math.max(1, Skin.TextScale()) + 0.5))
	local y = 14 + math.max(Skin.LineHeight(line.time), U.Measure(line.name, "GetStringHeight", 16))
	local function Place(label, value)
		label:SetPoint("TOPLEFT", line, "TOPLEFT", 12, -y)
		if value then value:SetPoint("TOPRIGHT", line, "TOPRIGHT", -12, -y) end
		y = y + 4 + math.max(Skin.LineHeight(label), U.Measure(label, "GetStringHeight", 13))
	end
	Place(line.gainLabel, line.gain)
	if line.avgLabel:IsShown() then Place(line.avgLabel, line.avg) end
	Place(line.hourLabel)
	line:SetHeight(y + 12)
end

local function Update()
	lastDraw = GetTime()
	local run = ns.BookActive()
	if not (run and Setting("runLine")) then
		if line then line:Hide() end
		return
	end
	if not line then MakeLine() end
	local mode = ns.BookMode()
	local secs = ns.RunSecs(run)
	line.name:SetText(ns.PlaceName(run))
	line.time:SetText(ns.Clock(secs))
	line.gain:SetText(Money(ns.RunValues(run)[mode]))
	-- (your average of this place brought to the same time: nothing said without a history)
	local row = AverageOf(run)
	line.avgLabel:SetShown(row ~= nil)
	line.avg:SetShown(row ~= nil)
	if row then
		line.avgLabel:SetText(L.LINE_AVERAGE:format(U.Duration(secs)))
		line.avg:SetText(Money(row.perHour[mode] * secs / 3600))
	end
	line.hourLabel:SetText(ns.HourText())
	LayoutLine()
	line:Show()
end

-- Something counted changed: drawn now, or at the next second when it was drawn just before.
function ns.BookChanged()
	ns.Carnet.Refresh()
	if not driver then return end
	if GetTime() - lastDraw >= TICK then Update() end
end

-- The card --------------------------------------------------------------------------------------------------------

local CARD_W = 580

-- The card's pieces, made once (it comes alone: a passing dialog of the family's one maker).
local function BuildCard(self)
	-- (it comes alone: the touchpad, or Shift and View, goes to it first)
	Skin.PadNotice(self)
	self.sub = Skin.Text(self, "GameTooltipText", "muted")
	self.sub:SetJustifyH("LEFT")
	self.boxes = { Skin.StatBox(self), Skin.StatBox(self), Skin.StatBox(self) }
	self.parts = Skin.Text(self, "GameTooltipText", "soft")
	self.parts:SetJustifyH("LEFT")
	self.parts:SetJustifyV("TOP")
	self.open = Skin.Button(self, L.CARD_OPEN, function()
		local run = self.run
		self:Hide()
		if not run then return end
		ns.OpenBook("carnet")
		ns.Carnet.Choose(run.kind, run.place)
	end, "main", 140)
	self.open:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -self.margin, self.margin)
	self.skip = Skin.Button(self, L.CARD_SKIP, function()
		if self.run then ns.BookRemove(self.run) end
		self:Hide()
	end, nil, 140)
	self.skip:SetHeight(self.open:GetHeight())
	self.skip:SetPoint("RIGHT", self.open, "LEFT", -10, 0)
	Skin.Tooltip(self.skip, L.CARD_SKIP_DESC)
end

-- Every piece for its words: the three boxes sharing the width, the sentence under them wrapped, the height what they make.
local function LayoutCard(self, width)
	local margin, top = self.margin, self.bodyTop
	local inner = width - 2 * margin
	local boxW = math.floor((inner - 20) / 3)
	self.sub:ClearAllPoints()
	self.sub:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -top)
	self.sub:SetWidth(inner)
	local boxH = 54
	for _, box in ipairs(self.boxes) do
		box:SetWidth(boxW)
		boxH = math.max(boxH, math.ceil(box:Need()))
	end
	for index, box in ipairs(self.boxes) do
		box:SetHeight(boxH)
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", self, "TOPLEFT", margin + (index - 1) * (boxW + 10), -(top + 28))
	end
	self.parts:ClearAllPoints()
	self.parts:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -(top + 28 + boxH + 12))
	self.parts:SetWidth(inner)
	local partsH = math.max(40, math.ceil(self.parts:GetStringHeight() or 0))
	self:SetHeight(top + 28 + boxH + 12 + partsH + 16 + self.open:GetHeight() + margin)
end

local function MakeCard()
	card = Skin.Window({ name = "WandererAdventuresRunCard", kind = "dialog", title = "", point = { "TOP", UIParent, "TOP", 0, -150 },
		width = CARD_W, height = 300, Build = BuildCard, Layout = function(self, width) LayoutCard(self, width) end })
end

-- "Of which X in skins (8 skinnings) and Y of items for a merchant."
local function Parts(run, values, mode)
	local bits, means, kinds = {}, values.parts[mode], mode == "probable" and values.kindProbable or values.kindSure
	for _, kind in ipairs({ "skin", "herb", "ore", "fish" }) do
		local count = tonumber(run.gather and run.gather[kind]) or 0
		if count > 0 and (kinds[kind] or 0) > 0 then bits[#bits + 1] = L["CARD_" .. kind]:format(Money(kinds[kind]), count) end
	end
	if means.merchant > 0 then bits[#bits + 1] = L.CARD_MERCHANT:format(Money(means.merchant)) end
	if means.plus > 0 then bits[#bits + 1] = L.CARD_PLUS:format(Money(means.plus)) end
	if #bits == 0 then return "" end
	local text = bits[1]
	for index = 2, #bits do text = text .. (index == #bits and L.LIST_AND or ", ") .. bits[index] end
	return L.CARD_DONT:format(text)
end

local function ShowCard(run)
	if not card then MakeCard() end
	local mode = ns.BookMode()
	local values = ns.RunValues(run)
	local secs = values.secs
	local hour = secs > 0 and values[mode] / secs * 3600 or 0
	local key = ns.RunKey(run.kind, run.place)
	local before
	for _, row in ipairs(ns.BookSummary(ns.BookMe(), run)) do
		if row.key == key then before = row end
	end
	card.run = run
	card.padWaits = true -- (it comes alone: it never takes the controller)
	card.title:SetText((run.kind == "tour" and L.CARD_TITLE_TOUR or L.CARD_TITLE):format(tostring(run.place)))
	card.sub:SetText(U.Duration(secs) .. " · " .. ((tonumber(run.size) or 1) > 1 and L.GROUP_OF:format(run.size) or L.ALONE))
	local good = before and hour > before.perHour[mode]
	card.boxes[1]:Set(L.CARD_THIS, Money(values[mode]))
	card.boxes[2]:Set(L.COL_PER_HOUR, good and Skin.Colorize(Money(hour), "good") or Money(hour))
	card.boxes[3]:Set(L.CARD_AVERAGE, before and Money(before.perHour[mode]) or Skin.Colorize(L.CARD_NONE, "muted"))
	card.parts:SetText(Parts(run, values, mode))
	-- (its words changed: laid again, high enough for them)
	card.Adapt()
	card:Show()
end

-- Shown when no fight is on; the latest run closed wins over older ones waiting.
local function Offer()
	if not queue[1] or InCombatLockdown() then return end
	local run = queue[#queue]
	for index = #queue, 1, -1 do queue[index] = nil end
	if run.removed or not Setting("runCard") then return end
	ShowCard(run)
end

-- A run was closed (Book.lua): its card, when it is wanted.
function ns.BookClosed(run)
	average.key = nil
	if not driver or run.removed or not Setting("runCard") then return end
	if (tonumber(run.secs) or 0) <= 0 or Now() - (tonumber(run.stop) or 0) > LATE then return end
	queue[#queue + 1] = run
	Offer()
end

-- The beat ---------------------------------------------------------------------------------------------------------

-- Every second: a run left for 10 minutes is closed, the line drawn, a card held back by a fight shown.
local function Tick()
	ns.BookTick()
	ns.Carnet.Tick()
	Update()
	Offer()
end
ns.RunLineTick = Tick -- (tests)

-- The options of the line and of the card changed.
function ns.RunLineRefresh()
	if not driver then return end
	Update()
	if not Setting("runCard") then
		for index = #queue, 1, -1 do queue[index] = nil end
		if card then card:Hide() end
	end
end

-- On or off with the book: off, no beat, nothing shown.
function ns.RunLineListen(on)
	if on then
		if not driver then
			driver = CreateFrame("Frame")
			driver:SetScript("OnUpdate", function(_, elapsed)
				clock = clock + elapsed
				if clock < TICK then return end
				clock = 0
				Tick()
			end)
			driver:SetScript("OnEvent", function() Offer() end)
		end
		driver:RegisterEvent("PLAYER_REGEN_ENABLED")
		driver:Show()
		-- (moved with Wanderer's other pieces of the screen, its place kept for this character)
		if not placed then
			placed = true
			W.Placeable({ key = "adventuresRunLine", label = function() return L.RUN_LINE_PLACE end,
				frame = function() return line end, size = { LINE_W, 96 }, default = DefaultPlace,
				scale = function() return Skin.Scale() end, enabled = function() return Setting("runLine") end })
		end
		Update()
	elseif driver then
		driver:UnregisterAllEvents()
		driver:Hide()
		for index = #queue, 1, -1 do queue[index] = nil end
		if line then line:Hide() end
		if card then card:Hide() end
	end
end

function ns.RunLineFrames() return line, card end -- (tests)
