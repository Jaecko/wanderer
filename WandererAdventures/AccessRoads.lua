local _, ns = ...

-- The roads to the closed places (AccessData.lua): what each asks, the quests that lead there by the levels they ask, the one to do
-- now, and where all this stands for you: open, within your reach now, soon, later. Read by the page of the ways in
-- (Chapters.lua) and, for the road you follow, by the Quests module's list on the screen. Nothing is drawn here.

local W = Wanderer
local U = W and W.Util
local L = ns.L
local Access = ns.Access

local Roads = {}
ns.Roads = Roads

-- (in the order the page shows them; "unknown": without the Quests module, nothing says what a quest asks)
Roads.GROUPS = { "now", "soon", "later", "unknown", "done" }
local ORDER = {}
for index, key in ipairs(Roads.GROUPS) do ORDER[key] = index end

function Roads.Quests()
	local quests = rawget(_G, "WandererQuests")
	if type(quests) == "table" and quests.Steps and quests.IsOn and quests.IsOn() then return quests end
	return nil
end

-- A place of the group finder by its instance (dungeons, then raids): { id, ... } and its page's key; nil: none.
function Roads.Activity(map)
	for _, key in ipairs({ "dungeons", "raids" }) do
		for _, activity in ipairs(ns.Activities(ns.CATEGORIES[key])) do
			if activity.map == map then return activity, key end
		end
	end
	return nil
end

-- A place's name, and whether the game gave it.
function Roads.Name(map)
	local zone = ns.Loot.Area(map)
	local name = zone and U.AreaName(zone)
	if name then return name, true end
	local activity = Roads.Activity(map)
	if activity then return activity.name, true end
	return "...", false
end

-- Where a level stands from yours.
local function Reach(level)
	local mine = ns.Level()
	return level <= mine and "now" or level <= mine + ns.SOON and "soon" or "later"
end

-- The step to do now: the first in your log, else the first to take; none: nothing can be done today.
local function Current(steps)
	for _, state in ipairs({ "active", "available" }) do
		for _, step in ipairs(steps) do
			if step.state == state then return step end
		end
	end
	return nil
end

-- The quests of a road put on it: way.steps, way.behind (those done), way.stages (the others by the level they open at:
-- { level, open, steps }, yours first), way.current, way.open (how many are within your level), way.start.
local function Walk(way, steps)
	local mine, running, byLevel = ns.Level(), 0, {}
	way.steps, way.behind, way.stages, way.current, way.open = steps, {}, {}, Current(steps), 0
	for _, step in ipairs(steps) do
		if step.state == "done" then
			way.behind[#way.behind + 1] = step
		else
			local level = step.level or 0
			-- (a quest after another asks at least what that one asked; one you can take or have asks nothing more)
			if step.state ~= "active" and step.state ~= "available" then
				running = math.max(running, level)
				level = running
			end
			if level <= mine then level = 0 end
			local stage = byLevel[level]
			if not stage then
				stage = { level = level, open = level == 0, steps = {} }
				byLevel[level] = stage
				way.stages[#way.stages + 1] = stage
			end
			stage.steps[#stage.steps + 1] = step
			if stage.open then way.open = way.open + 1 end
		end
	end
	table.sort(way.stages, function(a, b) return a.level < b.level end)
	local first = way.stages[1]
	way.start = first and first.level or 0
	if not first then way.rank = "done"
	elseif first.open then way.rank = way.current and "now" or "later"
	else way.rank = Reach(way.start) end
end

-- One way: to an item (a key) or to the quest a place asks for.
local function Way(map, item, quest, done)
	local way = { map = map, item = item and item.id, held = item and item.held, quest = quest, start = 0, open = 0, rank = "unknown" }
	if item then
		local source = Access.Source(item.id)
		way.quest, way.boss, way.at, way.pick = source.quest, source.boss, source.at, source.pick
	end
	local quests = Roads.Quests()
	local steps = way.quest and quests and quests.Steps(way.quest)
	if steps and steps[1] then
		Walk(way, steps)
	elseif way.boss then
		local levels = W.ZoneLevels(ns.Loot.Area(way.at) or 0)
		way.start = math.max(levels and levels.low or 0, ns.ACCESS[map].level or 0)
		way.rank = Reach(way.start)
	end
	-- (a key you have, a quest that opened the place: done, whatever the quests before it say; a key asked by an item of your
	-- hands, lost since: its road is done and the item missing, the page says it)
	if way.held or done then way.rank = "done"
	elseif item and way.rank == "done" then way.rank, way.lost = "later", true end
	return way
end

-- A place's roads: { map, name, known, said (Access.Entrance's), ways (the nearest first), way (the one that counts), rank, start }.
function Roads.Place(map)
	local place = ns.ACCESS[map]
	if not (place and (place.quest or place.item or place.keys)) then return nil end
	local said = Access.Entrance({ map = map })
	if not said then return nil end
	local ways = {}
	if said.quest then ways[1] = Way(map, nil, said.quest, said.done) end
	for index, item in ipairs(said.items) do
		local way = Way(map, item)
		way.index = index
		ways[#ways + 1] = way
	end
	table.sort(ways, function(a, b)
		if a.rank ~= b.rank then return ORDER[a.rank] < ORDER[b.rank] end
		if a.start ~= b.start then return a.start < b.start end
		return (a.index or 0) < (b.index or 0)
	end)
	local name, known = Roads.Name(map)
	return { map = map, name = name, known = known, said = said, ways = ways, way = ways[1], rank = ways[1].rank, start = ways[1].start }
end

-- A road in a few words: the words and their role.
function Roads.WayWord(way)
	if way.rank == "done" then
		if way.held == "bank" then return L.ACCESS_ROW_BANK, "warn" end
		return way.item and L.ACCESS_KEY or L.ACCESS_OPEN, "good"
	end
	if way.lost then return L.ACCESS_ROW_MISSING, "warn" end
	if way.rank == "unknown" then return L.ACCESS_QUEST, "soft" end
	if way.rank == "now" then
		if way.boss then return L.ACCESS_ROW_BOSS, "text" end
		return U.Plural(way.open, L.ACCESS_ROW_OPEN_ONE, L.ACCESS_ROW_OPEN), "text"
	end
	if way.start > ns.Level() then return L.ACCESS_ROW_FROM:format(way.start), "muted" end
	return L.JOURNEY_LATER, "muted"
end

-- A place in a few words for its line: its nearest road (one that waits in the bank said first).
function Roads.Word(entry)
	if entry.rank == "done" then
		for _, one in ipairs(entry.ways) do if one.held == "bank" then return Roads.WayWord(one) end end
		if #entry.ways > 1 then return L.ACCESS_KEYS, "good" end
	end
	return Roads.WayWord(entry.way)
end

-- How far along a road is, 0 to 1 (nil: it has no steps).
function Roads.Share(way) return way.steps and #way.behind / #way.steps or nil end

-- Every closed place, by group: { { key, places } }, the road you follow first in its own, then the most advanced, then the lowest.
function Roads.All()
	local by, out = {}, {}
	for map in pairs(ns.ACCESS) do
		local entry = Roads.Place(map)
		if entry then
			by[entry.rank] = by[entry.rank] or {}
			table.insert(by[entry.rank], entry)
		end
	end
	local followed = ns.DB().road
	for _, key in ipairs(Roads.GROUPS) do
		if by[key] then
			table.sort(by[key], function(a, b)
				if (a.map == followed) ~= (b.map == followed) then return a.map == followed end
				local one, other = Roads.Share(a.way) or 0, Roads.Share(b.way) or 0
				if one ~= other then return one > other end
				if a.start ~= b.start then return a.start < b.start end
				return a.map < b.map
			end)
			out[#out + 1] = { key = key, places = by[key] }
		end
	end
	return out
end

-- The road you follow (one, this character's) -------------------------------------------------------------------------------------------

function Roads.Follow(map)
	local db, quests = ns.DB(), Roads.Quests()
	db.road = db.road ~= map and map or nil
	if quests and quests.RefreshTracker then quests.RefreshTracker() end
	ns.Changed()
end

-- For the list on the screen: { title, count, words, run (what a click does), tip }; nil: none followed, or its place is open.
function Roads.Followed()
	local map = ns.ready and ns.On() and ns.DB().road
	local entry = map and Roads.Place(map)
	if not entry or entry.rank == "done" then return nil end
	local way, quests = entry.way, Roads.Quests()
	local words, run
	if way.current then
		words = (way.current.state == "active" and L.ACCESS_NEXT_ACTIVE or L.ACCESS_NEXT_TAKE):format(way.current.name)
		local _, go = quests.StepAction(way.current.id)
		run = go
	elseif way.boss and way.rank == "now" then
		words = ns.BOSS_NAMES[way.boss] or L.ACCESS_ROW_BOSS
	else
		words = Roads.Word(entry)
	end
	return { title = entry.name, count = way.steps and L.JOURNEY_COUNT:format(#way.behind, #way.steps) or "", words = words, run = run,
		open = function() ns.OpenBook("dungeons", ns.Loot.Area(map)) end, unfollow = function() Roads.Follow(map) end }
end
_G.WandererAdventures.FollowedRoad = Roads.Followed
