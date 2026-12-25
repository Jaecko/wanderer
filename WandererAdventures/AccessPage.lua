local _, ns = ...

-- The page of the ways in: on the left the places whose entrance or doors ask something (AccessData.lua), the raids
-- first, each with where you stand in a word; on the right the chosen one: what it asks, then its steps in order when a
-- quest leads there (the Quests module keeps them), or the boss who has its key. States are Access.lua's. It listens only
-- while shown; no alert.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local L = ns.L
local Access = ns.Access

local Page = {}
ns.AccessPage = Page

local GAP, PAD = 12, 14
local LIST_LEAST, LIST_MOST = 250, 340
local MOST = 24 -- (rows made at most: as many as the greatest window shows)
local SIGN = 16
-- (the quests' changes: the rest, Access.lua hears)
local EVENTS = { "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT" }

local window, page, list, panel, area
local places, picked, shownMap = {}, nil, nil -- (the list's lines; the map clicked; the map drawn on the right)
local pools, used = { text = {}, step = {}, button = {} }, { text = 0, step = 0, button = 0 }
local waiting = {} -- (the words whose dots move)
local asked = {} -- quest -> its title asked of the game (false: the game has none)
local y, wide, laid = 0, 100, false

local function Quests()
	local quests = rawget(_G, "WandererQuests")
	if type(quests) == "table" and quests.Steps and quests.IsOn and quests.IsOn() then return quests end
	return nil
end

local function HideSheet()
	local quests = rawget(_G, "WandererQuests")
	if window and type(quests) == "table" and quests.HideSheet then quests.HideSheet(window) end
end

-- The places -------------------------------------------------------------------------------------------------------

-- A place of the group finder by its instance (dungeons, then raids): { id, ... } and its page's key; nil: none.
local function Activity(map)
	for _, key in ipairs({ "dungeons", "raids" }) do
		for _, activity in ipairs(ns.Activities(ns.CATEGORIES[key])) do
			if activity.map == map then return activity, key end
		end
	end
	return nil
end

local function PlaceName(map)
	local zone = ns.Loot.Area(map)
	local name = zone and U.AreaName(zone)
	if name then return name, true end
	local activity = Activity(map)
	if activity then return activity.name, true end
	return "...", false
end

-- The steps to a quest, nil without the Quests module (or a quest it does not know), and how many are done.
local function Steps(quest)
	local quests = Quests()
	local steps = quests and quest and quests.Steps(quest)
	if not (steps and steps[1]) then return nil end
	local done = 0
	for _, step in ipairs(steps) do
		if step.state == "done" then done = done + 1 end
	end
	return steps, done
end

-- Where you stand with a place, in a word and its chip's tone.
local function State(said)
	if said.level then return said.text, "grey" end
	local quest
	if said.quest then
		if said.done then return L.ACCESS_OPEN, "green" end
		quest = said.quest
	else
		local missing = said.missing
		if not missing then return said.items[1] and said.items[1].held and said.text or L.ACCESS_OPEN, "green" end
		if missing.held == "bank" then return L.ACCESS_ROW_BANK, "warn" end
		if #said.items > 1 then return said.text, said.tone end
		quest = Access.Source(missing.id).quest
	end
	local steps, done = Steps(quest)
	-- (a road of one step says nothing as a count)
	if steps and #steps > 1 and done < #steps then return L.ACCESS_STEPS:format(done, #steps), "gold" end
	if said.quest then return said.text, said.tone end
	return L.ACCESS_ROW_MISSING, said.tone
end

-- The raids (an item or a quest asked at the entrance), then the dungeons with locked doors, the lowest first.
local function Gather()
	local raids, keys = {}, {}
	for map, place in pairs(ns.ACCESS) do
		if place.quest or place.item or place.keys then
			local said = Access.Entrance({ map = map })
			if said then
				local word, tone = State(said)
				local into = place.keys and keys or raids
				into[#into + 1] = { map = map, name = PlaceName(map), level = place.level or 0, word = word, tone = tone }
			end
		end
	end
	local function ByLevel(a, b)
		if a.level ~= b.level then return a.level < b.level end
		return a.map < b.map
	end
	table.sort(raids, ByLevel)
	table.sort(keys, ByLevel)
	wipe(places)
	for _, group in ipairs({ { L.RAIDS, raids }, { L.ACCESS_DOORS_HEAD, keys } }) do
		if group[2][1] then
			places[#places + 1] = { header = group[1] }
			for _, entry in ipairs(group[2]) do places[#places + 1] = entry end
		end
	end
end

local function Chosen()
	local first
	for _, entry in ipairs(places) do
		if not entry.header then
			if entry.map == picked then return entry end
			first = first or entry
		end
	end
	return first
end

-- The pieces of the right side, one under the other ------------------------------------------------------------------

local function Piece(kind, make)
	used[kind] = used[kind] + 1
	local piece = pools[kind][used[kind]]
	if not piece then
		piece = make()
		pools[kind][used[kind]] = piece
	end
	piece:Show()
	return piece
end

-- Words as wide as the page, wrapped; pending: the game has not given a name in them yet, their dots move.
local function Words(words, template, role, gap, pending)
	local text = Piece("text", function() return Skin.Text(area.canvas, "GameTooltipText", "text") end)
	text:SetFontObject(Skin.FontFor(template))
	text:SetTextColor(Skin.RGB(role))
	text:SetJustifyH("LEFT")
	text:SetWordWrap(true)
	text:ClearAllPoints()
	y = y + gap
	text:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -y)
	text:SetWidth(wide)
	text:SetText(words)
	y = y + math.ceil(U.Measure(text, "GetStringHeight", 14))
	if pending then
		Skin.Waiting(text, words)
		waiting[#waiting + 1] = text
	end
end

local function MakeStep()
	local row = CreateFrame("Button", nil, area.canvas)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	row.sign = row:CreateTexture(nil, "ARTWORK")
	row.sign:SetSize(SIGN, SIGN)
	row.sign:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -6)
	row.name = Skin.Text(row, "GameTooltipText", "text")
	row.name:SetPoint("TOPLEFT", row, "TOPLEFT", SIGN + 14, -6)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(true)
	row.state = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.state:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
	row.state:SetJustifyH("LEFT")
	row.state:SetWordWrap(true)
	row:SetScript("OnClick", function(self)
		Skin.Play("click")
		if self.run then self.run() end
	end)
	Skin.Tooltip(row, function(self) return self.tip end)
	return row
end

-- A line to click: a step's quest, the boss with a key. spec: { name, state, sign(texture), current, done, run, tip }.
local function Step(spec)
	local row = Piece("step", MakeStep)
	local inner = wide - SIGN - 20
	row.run, row.tip = spec.run, spec.tip
	row.name:SetWidth(inner)
	row.name:SetText(spec.name)
	row.name:SetTextColor(Skin.RGB(spec.current and "gold" or spec.done and "muted" or "text"))
	row.state:SetWidth(inner)
	row.state:SetText(spec.state)
	row.state:SetTextColor(Skin.RGB(spec.current and "text" or "muted"))
	row.sign:SetShown(spec.sign ~= nil)
	if spec.sign then spec.sign(row.sign) end
	row.current = spec.current and true or false
	row.ground:SetColorTexture(Skin.RGB("gold", spec.current and 0.14 or 0))
	row.padFirst = spec.current or nil
	local height = math.ceil(U.Measure(row.name, "GetStringHeight", 14) + U.Measure(row.state, "GetStringHeight", 12)) + 14
	y = y + 2
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -y)
	row:SetSize(wide, height)
	y = y + height
end

local function ActionButton(words, run, tip)
	local button = Piece("button", function()
		local made = Skin.Button(area.canvas, "", function(self) if self.run then self.run() end end, "main")
		made:SetHeight(Skin.BUTTON.main)
		Skin.Tooltip(made, function(self) return self.tip end)
		return made
	end)
	button.run, button.tip = run, tip
	button:SetText(words)
	y = y + 4
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -y)
	button:SetWidth(wide)
	y = y + Skin.BUTTON.main + 4
end

local function StateWords(step)
	if step.state == "done" then return L.DONE end
	if step.state == "active" then return L.ACCESS_STEP_ACTIVE end
	if step.state == "available" then return L.ACCESS_STEP_TAKE end
	if step.state == "level" then return L.ACCESS_STEP_LEVEL:format(step.level) end
	return L.ACCESS_STEP_LATER
end

-- The step to do now: the first in your log, else the first to take, else the first left.
local function Current(steps)
	for _, state in ipairs({ "active", "available" }) do
		for _, step in ipairs(steps) do
			if step.state == state then return step end
		end
	end
	for _, step in ipairs(steps) do
		if step.state ~= "done" then return step end
	end
	return nil
end

local function ToggleSheet(id)
	local quests = rawget(_G, "WandererQuests")
	if quests.SheetQuest and quests.SheetQuest(window) == id then return quests.HideSheet(window) end
	if not quests.Sheet(id, window) then Skin.Play("refuse") end
end

-- A quest the game names (the Quests module not there): its title, asked for when the game does not have it yet.
local function QuestTitle(quest)
	local title = Clean(Safe(C_QuestLog and C_QuestLog.GetTitleForQuestID, quest))
	if title and title ~= "" then return Words(L.QUEST_NAMED:format(title), "GameTooltipText", "text", 6) end
	if asked[quest] == nil then
		asked[quest] = true
		Safe(C_QuestLog and C_QuestLog.RequestLoadQuestByID, quest)
	end
	if asked[quest] then Words(L.ACCESS_LOADING, "GameTooltipText", "soft", 6, true) end
end

-- The steps to a quest, the main action under the one to do now.
local function Road(quest)
	local steps = Steps(quest)
	if not steps then
		QuestTitle(quest)
		if not Quests() then Words(L.ACCESS_WITH_QUESTS, "GameTooltipTextSmall", "muted", 6) end
		return
	end
	local quests = Quests()
	local current = Current(steps)
	y = y + 6
	for index, step in ipairs(steps) do
		local now = current == step
		Step({ name = index .. ". " .. step.name, state = StateWords(step), sign = step.Sign, current = now, done = step.state == "done",
			run = function() ToggleSheet(step.id) end, tip = { step.name, L.ACCESS_CLICK_QUEST } })
		if now and quests.StepAction then
			local words, run, tip = quests.StepAction(step.id)
			if words then ActionButton(words, run, tip) end
		end
	end
end

local function Boss(source, map)
	local name = ns.BOSS_NAMES and ns.BOSS_NAMES[source.boss]
	if not name then return end
	local activity, key = Activity(source.at)
	y = y + 6
	-- (its place only when it is another one)
	if source.at ~= map then name = name .. ", " .. PlaceName(source.at) end
	Step({ name = L.ACCESS_BY_BOSS:format(name), state = activity and L.ACCESS_CLICK_BOSS or "",
		run = activity and function() ns.OpenPlace(key, activity.id, "bosses", source.boss) end })
end

local function DrawDetails(entry)
	used.text, used.step, used.button = 0, 0, 0
	for _, text in ipairs(waiting) do Skin.Waiting(text) end
	wipe(waiting)
	y = 0
	wide = math.max(120, area:GetWidth() - Skin.SCROLL_WIDTH - 6)
	local said = entry and Access.Entrance({ map = entry.map })
	if said then
		local name, known = PlaceName(entry.map)
		Words(name, "GameFontNormalLarge", "gold", 0, not known)
		if said.level then Words(L.ACCESS_LEVEL_DESC:format(said.level, ns.Level()), "GameTooltipText", "warn", 8) end
		if said.quest then
			Words(said.done and L.ACCESS_QUEST_DONE or L.ACCESS_QUEST_DESC, "GameTooltipText", said.done and "good" or "text", 8)
			Road(said.quest)
		elseif ns.ACCESS[entry.map].keys then
			Words(L.ACCESS_DOORS, "GameTooltipText", "text", 8)
		end
		for _, one in ipairs(said.items) do
			local item, ready = U.ItemLabel(one.id, ns.Changed)
			local source = Access.Source(one.id)
			local head = ns.ACCESS[entry.map].item and L.ACCESS_NEED:format(item) or item
			Words(head, "GameFontNormal", one.held == "bag" and "good" or "label", 14, not ready)
			if L["KEY_" .. one.id] ~= "KEY_" .. one.id then Words(L["KEY_" .. one.id], "GameTooltipText", "soft", 4) end
			if one.held then
				Words(one.held == "bag" and L.ACCESS_HELD or L.ACCESS_IN_BANK, "GameTooltipText", one.held == "bag" and "good" or "warn", 4)
			else
				if source.quest then Road(source.quest) end
				if source.boss then Boss(source, entry.map) end
				if source.pick then Words(L.ACCESS_PICK:format(source.pick), "GameTooltipTextSmall", "muted", 6) end
			end
		end
	end
	for kind, pool in pairs(pools) do
		for index = used[kind] + 1, #pool do pool[index]:Hide() end
	end
	area:SetTotal(y + 4)
end

-- The page --------------------------------------------------------------------------------------------------------

local function Paint()
	if not laid then return end
	local chosen = Chosen()
	local offset = list:Clamp(#places)
	for index, row in ipairs(list.rows) do
		local entry = places[offset + index]
		if not entry or entry.header then
			row:Fill(entry)
		else
			row:Fill({ map = entry.map, name = entry.name, tip = entry.name, color = { Skin.RGB(entry == chosen and "gold" or "text") } },
				chosen == entry, nil, entry.word, entry.tone)
		end
	end
	local map = chosen and chosen.map
	if map ~= shownMap then
		HideSheet()
		area:ScrollTo(0)
		shownMap = map
	end
	DrawDetails(chosen)
end

function Page.Draw()
	if not page then return end
	Gather()
	Paint()
end

local function Listen(on)
	U.Hear(page, EVENTS, on)
end

function Page.Build(owner, anchor, width, height)
	window = owner
	page = CreateFrame("Frame", nil, owner)
	page:SetSize(width, height)
	page:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	page:Hide()
	page:SetScript("OnEvent", function(_, event, quest, success)
		if event == "QUEST_DATA_LOAD_RESULT" then
			quest = Clean(quest)
			if not (quest and asked[quest]) then return end
			if not Clean(success) then asked[quest] = false end
		end
		ns.Changed()
	end)
	list = Skin.Table(page, { width = 300, rows = 8, most = MOST, rowHeight = Skin.ROW.rich, titles = false, icon = false, columns = {},
		onClick = function(entry)
			if not entry.map then return end
			picked = entry.map
			Paint()
		end,
		onDraw = function() Paint() end })
	panel = Skin.Panel(page)
	area = Skin.Scroller(panel, { inside = true })
	area:EnableMouse(true)
	area.padTip = true
	owner:HookScript("OnHide", function()
		Listen(false)
		HideSheet()
	end)
	owner:HookScript("OnShow", function() if page:IsShown() then Listen(true) end end)
end

function Page.Layout(width, height)
	if not page then return end
	width, height = math.floor(width), math.floor(height)
	page:SetSize(width, height)
	local left = math.max(LIST_LEAST, math.min(LIST_MOST, math.floor(width * 0.3)))
	laid = false
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	list:Resize(left, height)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", page, "TOPLEFT", left + GAP, 0)
	panel:SetSize(width - left - GAP, height)
	area:ClearAllPoints()
	area:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
	area:SetSize(width - left - GAP - 2 * PAD, height - 2 * PAD)
	laid = true
	if page:IsShown() then Paint() end
end

function Page.SetShown(shown)
	if not page then return end
	local was = page:IsShown()
	page:SetShown(shown)
	if was == shown then return end
	Listen(shown)
	if not shown then
		HideSheet()
		shownMap = nil
		for _, text in ipairs(waiting) do Skin.Waiting(text) end
		wipe(waiting)
	end
end

-- (tests)
function Page.Frames() return { page = page, list = list, panel = panel, area = area, pools = pools, used = used } end
function Page.Places() return places end
function Page.Pick(map) picked = map Page.Draw() end
