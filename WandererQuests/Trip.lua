local _, ns = ...
local L = ns.L

-- The first page of the book of adventures: where to go today. One place in large (what you follow, else what your log and your
-- level say), what you have begun already, your keys and your doors, and what lies near you that nobody would tell you.

local W = Wanderer
local U = W.Util
local Skin = W.Skin

local Trip = {}
ns.Trip = Trip

local MAP_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local CLASS_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local ROADS = 4 -- (the keys of the page; the others behind their button)

-- The place in large --------------------------------------------------------------------------------------------------------

-- The road followed when its place is within reach; else the dungeon of your level whose quests fill your log; else the zone you
-- are in, or the best one for you; else the first dungeon of your level: its entry and its kind.
local function Hero(dungeons, zones)
	local doors = ns.Doors()
	local road = doors and doors.Road()
	local best, first
	for _, entry in ipairs(dungeons) do
		if entry.rank == "now" or entry.rank == "doors" then
			if road and entry.info and entry.info.map == road and entry.rank == "now" then return entry, "dungeons" end
			if entry.rank == "now" then
				first = first or entry
				if entry.levels.log > 0 and (not best or entry.levels.log > best.levels.log) then best = entry end
			end
		end
	end
	if best then return best, "dungeons" end
	for _, entry in ipairs(zones) do if entry.rank == "now" then return entry, "zones" end end
	if first then return first, "dungeons" end
	return zones[1], "zones"
end

local function DrawHero(view, entry, kind)
	local story, doors = view.story, ns.Doors()
	local facts, levels = {}, entry.levels
	if levels.log > 0 then facts[1] = U.Plural(levels.log, L.TRIP_LOG_ONE, L.TRIP_LOG) end
	if levels.take > 0 then facts[#facts + 1] = U.Plural(levels.take, L.TRIP_TAKE_ONE, L.TRIP_TAKE) end
	local better = entry.info and doors and doors.Better(entry.info.map) or 0
	if better > 0 then facts[#facts + 1] = U.Plural(better, L.PLACE_BETTER_ONE, L.PLACE_BETTER) end
	local buttons = { { L.TRIP_OPEN, function() view.place(kind, entry.dungeon.id) end, L.TRIP_OPEN_DESC } }
	local door = kind == "dungeons" and ns.Entrance(entry.dungeon)
	if door then buttons[2] = { L.GO_THERE, function() ns.GoOrSay(door.map, door.x, door.y, entry.dungeon.name) end, L.PIN_DESC, quiet = true } end
	story:Banner({ over = L.TRIP_NEXT, name = entry.dungeon.name, art = ns.PlacePage.Art(entry), story = Skin.PlaceStory(entry.dungeon.id), buttons = buttons,
		note = facts[1] and table.concat(facts, " · ") or nil, noteRole = "good" })
end

-- What you have begun ---------------------------------------------------------------------------------------------------------

local function QuestLine(quest, view, rule)
	local ready = ns.Ready(quest)
	local words, who, info, tip = ns.MainAction(quest, "active", ns.Asks(quest))
	local zone = who and who.zone and ns.AreaName(who.zone) or ns.AreaName(quest.zone)
	local where = ready and L.TRIP_READY or L.JOURNEY_ACTIVE
	if not ready then
		local done, all = 0, 0
		for _, objective in ipairs(ns.Objectives(quest.id)) do
			all = all + 1
			if objective.done then done = done + 1 end
		end
		if all > 0 then where = L.NEXT_DOING:format(done, all) end
	end
	return { sign = function(texture) ns.SetSign(texture, quest, "active") end, role = ready and "good" or "gold", name = ns.QuestName(quest), where = zone and where .. ", " .. zone or where,
		button = words and { ready and L.TRIP_HAND_IN or L.TRIP_CONTINUE, function() ns.Follow(who, info) end, tip } or nil, rule = rule, run = function() view.quest(quest) end,
		tip = { ns.QuestName(quest), L.OPEN_SHEET_TIP } }
end

-- The first quest to hand in (the nearest), the one in front of your list, else the first of your log.
local function Begun()
	local ready, far, going
	local front = ns.InFront()
	U.EachLogQuest(function(id)
		local quest = ns.Quest(id)
		if not (quest and ns.Status(quest) == "active") then return end
		if ns.Ready(quest) then
			local who = ns.Ender(quest)
			local away = who and who.x and ns.FarFrom(who.zone and ns.MapOf(who.zone), who.x, who.y) or math.huge
			if not ready or away < far then ready, far = quest, away end
		elseif not going or id == front then going = quest end
	end)
	return ready, going
end

local function DrawBegun(view, zones, hero)
	local story, count = view.story, 0
	local function Line(spec)
		count = count + 1
		spec.rule = count > 1
		story:Line(spec)
	end
	local ready, going = Begun()
	if ready then Line(QuestLine(ready, view)) end
	if going then Line(QuestLine(going, view)) end
	for _, entry in ipairs(zones) do
		if entry.rank == "now" and entry ~= hero and entry.levels.near + entry.levels.log > 0 then
			Line({ icon = MAP_ICON, name = entry.dungeon.name, where = U.Plural(entry.levels.near + entry.levels.log, L.TRIP_ZONE_ONE, L.TRIP_ZONE),
				button = { L.TRIP_SEE_ZONE, function() view.place("zones", entry.dungeon.id) end }, run = function() view.place("zones", entry.dungeon.id) end })
			break
		end
	end
	local class = ns.Tales.Class()
	if class.node then
		Line({ icon = CLASS_ICON, name = L.CLASS_STORY, where = ns.Tales.ClassWords(class), button = { L.TRIP_READ, function() view.place("class", class.band) end },
			run = function() view.place("class", class.band) end })
	end
	if count == 0 then story:Words(L.TRIP_NOTHING, "GameTooltipText", "soft", 4) end
end

-- Your keys and your doors ------------------------------------------------------------------------------------------------------

local function RoadLine(one, view, rule)
	return { icon = one.icon, item = one.item, name = one.name, pending = one.pending, nameRole = one.done and "soft" or "text", where = one.where, state = one.state, stateRole = one.stateRole,
		share = one.share, rule = rule, run = one.area and function() view.place("dungeons", one.area) end or nil }
end

local function RoadsColumn(view, roads)
	local done = 0
	for _, one in ipairs(roads) do if one.done then done = done + 1 end end
	return { title = L.TRIP_KEYS, count = L.TRIP_KEYS_COUNT:format(done, #roads), draw = function(story)
		for index = 1, math.min(ROADS, #roads) do story:Line(RoadLine(roads[index], view, index > 1)) end
		if #roads > ROADS then story:Buttons({ { L.TRIP_KEYS_ALL, function() view.place("keys") end, nil, quiet = true } }) end
	end }
end

-- The page ------------------------------------------------------------------------------------------------------------------------

-- view: { story, dungeons, zones (the places as their lists have them), place(kind, id) (one opened), quest(quest) (its sheet), redraw() }
function Trip.Draw(view)
	local story = view.story
	story:Begin()
	local hero, kind = Hero(view.dungeons, view.zones)
	if hero then DrawHero(view, hero, kind) end
	local columns = { { title = L.TRIP_BEGUN, draw = function() DrawBegun(view, view.zones, hero) end } }
	local doors = ns.Doors()
	local roads = doors and doors.Accesses() or {}
	if roads[1] then columns[2] = RoadsColumn(view, roads) end
	story:Columns(columns, 300)
	-- What lies near you that nobody would tell you.
	local secret, book = ns.Tales.Nearest(), ns.Library.Nearest()
	local near = {}
	if secret then
		near[1] = { role = "violet", title = L.TRIP_SECRET, titleRole = "violet", draw = function()
			local zone, button = secret.area and ns.AreaName(secret.area), ns.Tales.Button(secret)
			if button then button[1] = L.GO_THERE end
			story:Line({ icon = ns.Tales.ICON, name = zone and L.SECRET_SLEEPS:format(zone) or L.SECRET_START, where = L.SECRET_NOBODY, button = button,
				run = function() view.place("secrets", secret.place.id) end, tip = { L.SECRET_START, L.SECRET_OPEN } })
		end }
	end
	if book then
		near[#near + 1] = { role = "blue", title = L.TRIP_BOOK, titleRole = "blue", draw = function()
			local _, _, _, next = ns.Library.Counts(ns.Library.Books())
			local spec = ns.Library.Line(book, false, true)
			local words = ns.Library.RewardWords(next)
			if words then spec.where = spec.where .. "\n" .. words end
			story:Line(spec)
		end }
	end
	if near[1] then
		story:Head(L.TRIP_NEAR, 18)
		story:Gap(-10)
		story:Columns(near, 300)
	end
	story:End()
end

-- Every key and every door, on a page of its own.
function Trip.DrawKeys(view, back)
	local story, doors = view.story, ns.Doors()
	local roads, done = doors and doors.Accesses() or {}, 0
	for _, one in ipairs(roads) do if one.done then done = done + 1 end end
	story:Begin()
	story:Buttons({ { L.BACK_TRIP, back, nil, quiet = true } }, 0)
	story:Head(L.TRIP_KEYS_COUNT:format(done, #roads))
	for index, one in ipairs(roads) do story:Line(RoadLine(one, view, index > 1)) end
	story:End()
end
