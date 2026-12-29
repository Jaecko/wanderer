local _, ns = ...

-- What stands between you and a place: its entrance (the level it opens at, what a raid asks, the keys of its doors, AccessData.lua)
-- and your run under way there (the game's own saved instances: the bosses down, when it starts anew). Read by the roads
-- (AccessRoads.lua) and the book (Chapters.lua). Yours alone, nothing kept: no list of your characters' runs, no alert.

local W = Wanderer
local L = ns.L
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local Access = {}
ns.Access = Access
local EVENTS = { "UPDATE_INSTANCE_INFO", "ENCOUNTER_END", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP" }
local HORDE = 2
local NONE = {}

local saved = {} -- instance's map -> your run under way: { ends (GetTime), down, total, bosses = { { name, down } } }

-- The entrance ------------------------------------------------------------------------------------------------------------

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

-- The same as a sentence: how far it went, when it is empty no more.
function Access.RunWords(said)
	if said.tone == "grey" or said.run.total == 0 then return said.text end
	return said.text .. " · " .. L.RUN_RESET:format(U.Ago(said.left, 2))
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
