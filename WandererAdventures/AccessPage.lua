local _, ns = ...

-- The page of the ways in, told as a journey. On the left the closed places over their loading screens, by what you can do
-- today: within your reach, soon, later, open. On the right the chosen one: its banner (a word of its story, what waits at the
-- end), the one thing to do now with its button, then the road: a seal for each quest, joined by a line gilded as far as you
-- are, in stages by the level they ask. The roads themselves are AccessRoads.lua's, the pieces the core's (Journey.lua). It listens only while shown; no alert.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local L = ns.L
local Roads = ns.Roads

local Page = {}
ns.AccessPage = Page

local GAP, PAD = 12, 14
local LIST_LEAST, LIST_MOST = 250, 340
local FINISH = "Interface\\Icons\\INV_Misc_Key_13" -- (the end of a road that gives no item: the door opened)
-- (the quests' changes: the rest, Access.lua hears)
local EVENTS = { "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT" }

local window, page, list, panel, area, story
local places, picked, shownMap = {}, nil, nil -- (the list's lines; the map clicked; the map drawn on the right)
local passedOpen = {} -- map -> the quests behind you unfolded
local asked = {} -- quest -> its title asked of the game (false: the game has none)
local laid = false

local function HideSheet()
	local quests = rawget(_G, "WandererQuests")
	if window and type(quests) == "table" and quests.HideSheet then quests.HideSheet(window) end
end

local function ToggleSheet(id)
	local quests = Roads.Quests()
	if not quests then return end
	if quests.SheetQuest and quests.SheetQuest(window) == id then return quests.HideSheet(window) end
	if not quests.Sheet(id, window) then Skin.Play("refuse") end
end

-- The list --------------------------------------------------------------------------------------------------------

local HEADS = { now = "JOURNEY_NOW", soon = "SOON", later = "JOURNEY_LATER", unknown = "ACCESS_GROUP_TODO", done = "ACCESS_GROUP_DONE" }

local function Art(entry) return { map = entry.map, category = ns.CATEGORIES.dungeons } end
local function Far(entry) return entry.rank == "soon" or entry.rank == "later" end

-- (followed: a star; open: a check)
local function Tile(entry)
	local word, role = Roads.Word(entry)
	local done, followed = entry.rank == "done", entry.map == ns.DB().road
	return { name = entry.name, pending = not entry.known, word = word, role = role, art = Art(entry), far = Far(entry),
		sign = done and "check" or followed and "star" or nil, signRole = done and "good" or "gold",
		share = not done and Roads.Share(entry.way) or 0, tip = followed and L.ACCESS_FOLLOWED or nil }
end

-- The banner ------------------------------------------------------------------------------------------------------

local function DrawBanner(entry)
	-- (in the order the place gives them, whatever is nearest)
	local rewards = {}
	for index, way in ipairs(entry.ways) do
		local name, ready = L.ACCESS_REWARD_DOOR, true
		if way.item then name, ready = U.ItemLabel(way.item, ns.Changed) end
		local words, role = way.item and L["KEY_" .. way.item] or nil, "soft"
		if way.held then words, role = way.held == "bag" and L.ACCESS_HELD or L.ACCESS_IN_BANK, way.held == "bag" and "good" or "warn"
		elseif way.rank == "done" then words, role = L.ACCESS_QUEST_DONE, "good" end
		rewards[way.index or index] = { item = way.item, icon = way.item and U.ItemIcon(way.item) or FINISH, name = name, pending = not ready,
			words = words, role = role, done = way.rank == "done" }
	end
	story:Banner({ art = Art(entry), far = Far(entry), name = entry.name, pending = not entry.known, story = L["STORY_" .. (ns.Loot.Area(entry.map) or "")],
		caption = L.JOURNEY_REWARD, rewards = rewards })
end

-- What to do now --------------------------------------------------------------------------------------------------------

local Glyph = Skin.GlyphSign
-- (one road followed for the place, asked on its first card; its list on the screen is the Quests module's)
local function Now(entry, spec)
	local quests = Roads.Quests()
	spec.buttons = { spec.go }
	if story.used.now == 0 and quests and quests.RefreshTracker then
		spec.buttons[#spec.buttons + 1] = { ns.DB().road == entry.map and L.ACCESS_UNFOLLOW or L.ACCESS_FOLLOW, function()
			Roads.Follow(entry.map)
			Page.Draw()
		end, L.ACCESS_FOLLOW_DESC, quiet = true }
	end
	story:Now(spec)
end

-- The card of a way not done: the quest to do now, the boss who has the key, or the level to come back at.
local function DrawNow(entry, way)
	local current = way.current
	if current then
		local words, run, tip, who, where = Roads.Quests().StepAction(current.id)
		local from = who and (where and who .. ", " .. where or who) or nil
		return Now(entry, { caption = current.state == "active" and L.JOURNEY_ACTIVE or L.JOURNEY_NEXT, name = current.name, where = from, bright = true,
			sign = current.Sign, go = words and { words, run, tip } or nil, run = function() ToggleSheet(current.id) end, tip = { current.name, L.ACCESS_CLICK_QUEST } })
	end
	if way.boss then
		local name = ns.BOSS_NAMES and ns.BOSS_NAMES[way.boss]
		if not name then return end
		local activity, key = Roads.Activity(way.at)
		local function Open() ns.OpenPlace(key, activity.id, "bosses", way.boss) end
		local near = way.rank == "now"
		local where = Roads.Name(way.at)
		if not near then where = where .. "\n" .. L.JOURNEY_BACK_AT:format(way.start) end
		if way.pick then where = where .. "\n" .. L.ACCESS_PICK:format(way.pick) end
		return Now(entry, { caption = L.ACCESS_ROW_BOSS, name = name, where = where, bright = near, sign = Glyph("star", near and "gold" or "muted"),
			go = activity and { L.NEXT_BOSS, Open, L.ACCESS_CLICK_BOSS } or nil, run = activity and Open, tip = activity and { name, L.ACCESS_CLICK_BOSS } or nil })
	end
	local first = way.stages and way.stages[1]
	local step = first and first.steps[1]
	if not step then return end
	local spec = { caption = L.JOURNEY_NEXT, name = step.name, where = L.JOURNEY_LATER, sign = Glyph("dot", "muted"),
		run = function() ToggleSheet(step.id) end, tip = { step.name, L.ACCESS_CLICK_QUEST } }
	if not first.open then spec.name, spec.where = L.JOURNEY_BACK_AT:format(first.level), L.JOURNEY_WAITS:format(step.name) end
	Now(entry, spec)
end

-- The road ----------------------------------------------------------------------------------------------------------

local function DrawRoad(entry, way)
	local number = {}
	for index, step in ipairs(way.steps) do number[step.id] = index end
	local function Level(step) return step.level > 0 and L.JOURNEY_LEVEL:format(step.level) or nil end
	local function Tip(step) return Level(step) and { step.name, Level(step), L.ACCESS_CLICK_QUEST } or { step.name, L.ACCESS_CLICK_QUEST } end
	story:Road()
	-- What is behind you: one line, opened by a click.
	local behind, open = #way.behind, passedOpen[entry.map]
	if behind > 0 and #way.stages > 0 then
		story:Fold(U.Plural(behind, L.JOURNEY_PASSED_ONE, L.JOURNEY_PASSED), open and L.JOURNEY_HIDE or L.JOURNEY_SHOW, function()
			passedOpen[entry.map] = not open or nil
			Page.Draw()
		end)
	end
	if open or #way.stages == 0 then
		for _, step in ipairs(way.behind) do
			story:Step({ name = step.name, sign = Glyph("check", "good"), kind = "done", run = function() ToggleSheet(step.id) end, tip = Tip(step) })
		end
	end
	for _, stage in ipairs(way.stages) do
		local left = stage.level - ns.Level()
		story:Stage(stage.open and L.JOURNEY_NOW or left == 1 and L.JOURNEY_STAGE_NEXT:format(stage.level) or L.JOURNEY_STAGE:format(stage.level, left),
			stage.open and "good" or "kicker")
		local index = 1
		while index <= #stage.steps do
			local step, last = stage.steps[index], index
			local now = step == way.current
			-- (quests of one name in a row, one long quest for the player: one seal)
			while not now and stage.steps[last + 1] and stage.steps[last + 1].name == step.name and stage.steps[last + 1] ~= way.current do last = last + 1 end
			local count, words = last - index + 1, Level(step)
			if count > 1 then words = L.ACCESS_RUN:format(count) .. (words and " · " .. words or "") end
			if now then words = (step.state == "active" and L.JOURNEY_ACTIVE or L.JOURNEY_TAKE) .. (words and " · " .. words or "") end
			story:Step({ name = step.name, number = count > 1 and number[step.id] .. "+" or number[step.id], sign = now and step.Sign or nil,
				kind = now and "now" or stage.open and "open" or "far",
				state = words, run = function() ToggleSheet(step.id) end, tip = Tip(step) })
			index = last + 1
		end
	end
end

-- A quest the game names (the Quests module not there): its title, asked for when the game does not have it yet.
local function QuestTitle(quest)
	local title = Clean(Safe(C_QuestLog and C_QuestLog.GetTitleForQuestID, quest))
	if title and title ~= "" then story:Words(L.QUEST_NAMED:format(title), "GameTooltipText", "text", 12)
	else
		if asked[quest] == nil then
			asked[quest] = true
			Safe(C_QuestLog and C_QuestLog.RequestLoadQuestByID, quest)
		end
		if asked[quest] then story:Words(L.ACCESS_LOADING, "GameTooltipText", "soft", 12, true) end
	end
	if not Roads.Quests() then story:Words(L.ACCESS_WITH_QUESTS, "GameTooltipTextSmall", "muted", 6) end
end

local function DrawDetails(entry)
	story:Begin()
	if entry then
		DrawBanner(entry)
		if entry.said.level then story:Words(L.ACCESS_LEVEL_DESC:format(entry.said.level, ns.Level()), "GameTooltipText", "warn", 10) end
		for _, way in ipairs(entry.ways) do
			-- (two keys: each under its own name)
			if #entry.ways > 1 and way.rank ~= "done" then
				local name, ready = U.ItemLabel(way.item, ns.Changed)
				story:Words(name, "GameFontNormalLarge", "label", 16, not ready)
			end
			if way.lost then story:Words(L.ACCESS_LOST, "GameTooltipText", "warn", 10)
			elseif way.rank ~= "done" then DrawNow(entry, way) end
			if way.steps and (way.rank ~= "done" or not way.item) then DrawRoad(entry, way)
			elseif way.quest and way.rank ~= "done" then QuestTitle(way.quest) end
		end
	end
	story:End()
end

-- The page --------------------------------------------------------------------------------------------------------

local function Gather()
	wipe(places)
	for _, group in ipairs(Roads.All()) do
		places[#places + 1] = { header = L[HEADS[group.key]], key = group.key }
		for _, entry in ipairs(group.places) do places[#places + 1] = entry end
	end
end

-- The place clicked, else the road you follow, else the first of the list.
local function Chosen()
	local first, followed
	for _, entry in ipairs(places) do
		if not entry.header then
			if entry.map == picked then return entry end
			if entry.map == ns.DB().road then followed = entry end
			first = first or entry
		end
	end
	return followed or first
end

local function Paint()
	if not laid then return end
	local chosen = Chosen()
	local map = chosen and chosen.map
	list:Draw(places, chosen)
	if map ~= shownMap then
		HideSheet()
		area:ScrollTo(0)
		shownMap = map
		if chosen then list:Seek(chosen) end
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
	list = Skin.PictureList(page, { tile = Tile, onClick = function(entry)
		picked = entry.map
		Page.Draw()
	end })
	panel = Skin.Panel(page)
	area = Skin.Scroller(panel, { inside = true })
	area:EnableMouse(true)
	area.padTip = true
	story = Skin.Story(area)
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
	list:SetSize(left, height)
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
		list:Rest()
		story:Rest()
	end
end

-- (tests)
function Page.Frames() return { page = page, list = list, panel = panel, area = area, pools = story.pools, used = story.used, banner = story.banner } end
function Page.Places() return places end
function Page.Pick(map) picked = map Page.Draw() end
