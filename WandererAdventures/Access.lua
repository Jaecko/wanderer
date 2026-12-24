local _, ns = ...

-- What stands between you and a place, in two small marks on its banner (the kit's chips), each shown only when it has something to
-- say: its entrance (the level it opens at, what a raid asks, the keys of its doors, AccessData.lua) and your run under way there (the
-- game's own saved instances: the bosses down, when it starts anew). The rest is told under the mouse; a click opens what helps: the boss
-- who has the key, or the quest. Yours alone, nothing kept: no list of your characters' runs, no alert.

local W = Wanderer
local L = ns.L
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local Access = {}
ns.Access = Access
local EVENTS = { "UPDATE_INSTANCE_INFO", "ENCOUNTER_END", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP" }
local HORDE = 2
local NONE = {}

local saved = {} -- instance's map -> your run under way: { ends (GetTime), down, total, bosses = { { name, down } } }

-- The entrance ------------------------------------------------------------------------------------------------------------

-- (also the page of the ways in, AccessPage.lua)
-- Who has an item: { quest, boss (its encounter), at (the place's map), pick (the lockpicking that does without it) }.
local function Source(item)
	local key = ns.KEYS[item] or NONE
	return { quest = key.horde and U.Stand().side == HORDE and key.horde or key.quest, boss = key.boss, at = key.at, pick = key.pick }
end

Access.Source = Source

local function QuestDone(quest) return Clean(Safe(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, quest)) and true or false end

-- (a name the game does not have yet: drawn again when it comes)
local function ItemWord(item) return (U.ItemLabel(item, ns.Changed)) end

-- An item needed: where it is ("bag", "bank", nil) and who has it.
local function Held(item) return U.ItemCount(item) > 0 and "bag" or U.ItemCount(item, true) > 0 and "bank" or nil end

-- What a place's entrance says, nil when nothing: { text, tone, items = { { id, held } }, quest (the raid's), done, level }.
function Access.Entrance(activity)
	local place = activity and ns.ACCESS[activity.map]
	if not place then return nil end
	local said = { items = {}, quest = place.quest, done = place.quest and QuestDone(place.quest) }
	for _, item in ipairs(place.item and { place.item } or place.keys or NONE) do said.items[#said.items + 1] = { id = item, held = Held(item) } end
	local items, mine, missing = said.items, 0, nil
	for _, one in ipairs(items) do
		if one.held == "bag" then mine = mine + 1 elseif not missing then missing = one end
	end
	said.missing = missing
	if place.level and ns.Level() < place.level then
		said.level, said.text, said.tone = place.level, L.ACCESS_LEVEL:format(place.level), "grey"
	elseif place.quest then
		said.text, said.tone = said.done and L.ACCESS_OPEN or L.ACCESS_QUEST, said.done and "green" or "red"
	elseif missing and missing.held == "bank" then
		said.text, said.tone = L.ACCESS_BANK:format(ItemWord(missing.id)), "warn"
	elseif place.item then
		said.text, said.tone = missing and L.ACCESS_NEED:format(ItemWord(place.item)) or L.ACCESS_OPEN, missing and "red" or "green"
	elseif #items == 0 then return nil
	elseif not missing then said.text, said.tone = #items > 1 and L.ACCESS_KEYS or L.ACCESS_KEY, "green"
	elseif #items > 1 then said.text, said.tone = L.ACCESS_KEYS_SOME:format(mine, #items), "gold"
	else said.text, said.tone = L.ACCESS_KEY_NONE:format(ItemWord(missing.id)), "gold" end
	return said
end

-- What a click opens: a function, and the words of the hint; nil when nothing helps.
local function Way(said, activity)
	local source = said.quest and not said.done and { quest = said.quest } or said.missing and not said.missing.held and Source(said.missing.id)
	if not source then return nil end
	local quests = rawget(_G, "WandererQuests")
	if source.quest then
		if not (type(quests) == "table" and quests.Sheet and quests.IsOn and quests.IsOn()) then return nil end
		return function()
			local window = ns.Window()
			if quests.SheetQuest and quests.SheetQuest(window) == source.quest then return quests.HideSheet(window) end
			if not quests.Sheet(source.quest, window) then Skin.Play("refuse") end
		end, L.ACCESS_CLICK_QUEST
	elseif source.boss and source.at == activity.map then
		return function() ns.ShowBoss(activity, source.boss) end, L.ACCESS_CLICK_BOSS
	end
end

local function Line(lines, words, role) lines[#lines + 1] = { words, Skin.RGB(role) } end
local function QuestLine(lines, quest)
	local title = Clean(Safe(C_QuestLog and C_QuestLog.GetTitleForQuestID, quest))
	if title and title ~= "" then Line(lines, L.QUEST_NAMED:format(title), "text") end
end

local function EntranceTip(said, activity)
	local lines = { L.ACCESS_TITLE }
	if said.level then Line(lines, L.ACCESS_LEVEL_DESC:format(said.level, ns.Level()), "text") end
	if said.quest then
		Line(lines, said.done and L.ACCESS_QUEST_DONE or L.ACCESS_QUEST_DESC, said.done and "good" or "text")
		if not said.done then QuestLine(lines, said.quest) end
	end
	for _, one in ipairs(said.items) do
		Line(lines, ItemWord(one.id), one.held == "bag" and "good" or "gold")
		if activity and L["KEY_" .. one.id] then Line(lines, L["KEY_" .. one.id], "text") end
		if one.held then Line(lines, one.held == "bag" and L.ACCESS_HELD or L.ACCESS_IN_BANK, "muted")
		else
			local source = Source(one.id)
			if source.quest then QuestLine(lines, source.quest) end
			local boss = source.boss and ns.BOSS_NAMES and ns.BOSS_NAMES[source.boss]
			if boss then
				local place = source.at ~= activity.map and U.AreaName(ns.Loot.Area(source.at))
				Line(lines, L.ACCESS_BY_BOSS:format(place and boss .. ", " .. place or boss), "text")
			end
			if source.pick then Line(lines, L.ACCESS_PICK:format(source.pick), "muted") end
		end
	end
	local _, hint = Way(said, activity)
	if hint then Line(lines, hint, "muted") end
	return lines
end

-- Your run under way --------------------------------------------------------------------------------------------------------

local function Read()
	saved = {}
	for index = 1, Clean(Safe(GetNumSavedInstances)) or 0 do
		local _, _, reset, _, locked, extended, _, _, _, _, total, down, _, map = Safe(GetSavedInstanceInfo, index)
		reset, map, total, down = tonumber(Clean(reset)), tonumber(Clean(map)), tonumber(Clean(total)) or 0, tonumber(Clean(down)) or 0
		if map and reset and reset > 0 and (Clean(locked) or Clean(extended)) then
			local run = { ends = GetTime() + reset, down = down, total = total, bosses = {} }
			for at = 1, total do
				local name, _, dead = Safe(GetSavedInstanceEncounterInfo, index, at)
				name = Clean(name)
				if name then run.bosses[#run.bosses + 1] = { name = name, down = Clean(dead) and true or false } end
			end
			-- (a place of two sizes: the run that holds you the longest)
			if not saved[map] or saved[map].ends < run.ends then saved[map] = run end
		end
	end
end

-- Your run of a place under way: { text, tone, run, left (seconds) }, nil when it is free.
function Access.Run(activity)
	local run = activity and activity.map and saved[activity.map]
	local left = run and run.ends - GetTime() or 0
	if left <= 0 then return nil end
	local over = run.total > 0 and run.down >= run.total
	return { run = run, left = left, tone = over and "grey" or "warn",
		text = over and L.RUN_OVER:format(U.Ago(left)) or run.total > 0 and L.RUN_STARTED:format(run.down, run.total) or L.RUN_HELD:format(U.Ago(left)) }
end

local function RunTip(said)
	local lines = { L.RUN_TITLE }
	for _, boss in ipairs(said.run.bosses) do Line(lines, (boss.down and L.RUN_DOWN or L.RUN_UP):format(boss.name), boss.down and "muted" or "text") end
	Line(lines, L.RUN_RESET:format(U.Ago(said.left, 2)), "gold")
	return lines
end

-- The two marks, on the right of the banner under "Soon" ------------------------------------------------------------------------

function Access.Build(front)
	local marks = {}
	local function Mark(key, tip, onClick)
		-- (a dark ground under its words, read whatever the picture behind)
		local under = front:CreateTexture(nil, "BORDER")
		under:SetColorTexture(0, 0, 0, 0.7)
		local chip = Skin.Chip(front, function(self) return self.said and tip(self.said, marks.activity) end, onClick)
		under:SetAllPoints(chip)
		chip.under = under
		marks[key] = chip
		return chip
	end
	Mark("entrance", EntranceTip, function(self)
		local go = self.said and Way(self.said, marks.activity)
		if go then go() end
	end)
	marks.entrance:SetMotionScriptsWhileDisabled(true)
	Mark("run", RunTip)
	function marks:Draw(activity)
		self.activity = activity
		local last
		for _, key in ipairs({ "run", "entrance" }) do
			local chip, said = self[key], nil
			if activity then said = (key == "run" and Access.Run or Access.Entrance)(activity) end
			chip.said = said
			chip:Set(said and said.text or nil, said and said.tone)
			chip.under:SetShown(said ~= nil)
			-- (no click when there is nothing to open; its words stay under the mouse)
			if key == "entrance" then chip:SetEnabled(said ~= nil and Way(said, activity) ~= nil) end
			if said then
				chip:SetHeight(math.max(17, Skin.LineHeight(chip.text) + 5))
				chip:ClearAllPoints()
				if last then chip:SetPoint("TOPRIGHT", last, "BOTTOMRIGHT", 0, -5) else chip:SetPoint("TOPRIGHT", front, "TOPRIGHT", -12, -44) end
				last = chip
			end
		end
	end
	return marks
end

-- Events ------------------------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event)
	if event == "ENCOUNTER_END" or event == "PLAYER_ENTERING_WORLD" then return Safe(RequestRaidInfo) end
	if event == "UPDATE_INSTANCE_INFO" then Read() end
	ns.Changed()
end)

function Access.Listen(on)
	U.Hear(frame, EVENTS, on and true or false)
	if on then
		Read()
		Safe(RequestRaidInfo)
	end
end
