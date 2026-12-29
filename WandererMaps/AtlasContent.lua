local _, ns = ...
local L = ns.L

-- What the atlas shows: your quests and their objectives first, your route, your notes, the world's places; the
-- detail follows the zoom. The panel at its side reads one place at a time; on the left, one search and what is
-- shown; below, the route. Canvas and window: Atlas.lua.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
-- (the family's gold: its accents)
local GOLD = Skin and Skin.COLORS.gold
local Safe, Clean = U and U.Safe, U and U.Clean
-- (the maps the game ships but never shows, dungeon floors and caves, answered as its own: Underground.lua)
local C_Map = ns.MapAPI or C_Map
-- (an item's modified click, the game's way: Shift links it, Ctrl tries it on; true when handled)
local ItemClick = U and U.ItemClick

local PIN = 22
local NEAR, CLOSE = 1.6, 2.5 -- the zooms where the small places, then their names, come
local MAX_RESULTS, MAX_STEPS = 7, 12
local MAX_NOTE_RESULTS = 3 -- (your notes found: a few, the places keep their room)
local SEARCH_WIDTH, LEGEND_HEIGHT, LEGEND_GAP = 250, 26, 14
local SEARCH_LEAST = 250 -- (the least width of the search box; it grows with the words of its hint, whatever the language)
local TABS_HEIGHT = 34
local MAX_REWARDS, REWARD_SIZE = 12, 28
local REWARD_ROOM = 7 * (REWARD_SIZE + 4) -- (more than seven: smaller, all on the line)
local HEADER_LEFT = 118 -- (the trail of maps, after the window's title)
local DOT_GAP = 12
local DANGER_GAP = 4 -- dots of the route's line
local GRID_WIDE = 200 -- the zones' grid: cells across a map
local ZONE_REACH, ZONE_LEVEL = 10, 0.31 -- a creature's habitat: how far a pack counts (cells), the height where a zone stops
-- The zones of a quest (the game's way: each place of what is left to do has its own area, close places make one, far
-- ones stay apart): how far a zone reaches around a place (cells of the grid above; a place alone gets a readable one),
-- how close two places must be to be one zone, how steep the edge is (height per cell, for the outline's interpolation),
-- how long a group may be (a thing found everywhere is no ribbon), how many groups of a thing are kept (the densest),
-- and how much work a frame may do while they are made (cells). On a continent the cells are many times wider than on a
-- zone's map: a quest's disc takes its zone's size there (region: the zone's smallest side under which the quest's mark
-- alone is left; share: of that side; least: the radius still read around the mark), never past the zone.
local ZONE_SHAPE = { margin = 3, alone = 4.5, link = 7, slope = 0.2, span = 22, clusters = 4, budget = 6000,
	region = 14, share = 0.12, least = 3,
	frame = 1024, coarse = 4, near = 7, cost = 8, chunk = 100, kept = 60, bands = 3, merge = 2500, frameMost = 400, stored = 120, format = 3, again = 2 }
-- The game's own shape of a quest is the source of its zone (a QuestPOIFrame of ours, of a fixed size, unseen, asked cell by cell where
-- the area lies; ours is only how it is drawn): the frame's size, one cell in `coarse` first and then every cell round the edges, every
-- cell within `near` of the quest's point (a small area), how many looks before "the game has none" (a frame may be ready a frame
-- late), the work one cell asked costs, and how many a step may ask (the same table: `frame` to `kept`, then `bands`: the fill's
-- bands, a third of a cell tall each, as wide as the outline at the band's top and at its bottom).
local ZONE_COLOR = { 0.25, 0.55, 1 } -- the blue of the game's own quest areas
local ZONE_FILL, ZONE_FILL_CHOSEN = 0.3, 0.46 -- the blue inside the zones (seen on snow too)
local SHADOW_ALPHA, SHADOW_EXTRA = 0.6, 2.4 -- the dark line under each light one (and how much wider, in pixels)
-- A creature's habitat (the Bestiary module): the same soft zones, in the red of enemies, a clear red edge.
local HABITAT_COLOR, HABITAT_EDGE = { 0.86, 0.24, 0.2 }, { 1, 0.5, 0.42 }
local HABITAT_FILL = 0.24
local ROUND_COLOR = { 1, 0.78, 0.7 } -- (the round it walks, over its zones)
local LINE_STEP = 2 -- the outlines: cells between two points
local LINE_WIDTH, LINE_WIDTH_CHOSEN = 1.2, 2.2 -- pixels on the screen
local LINE_ALPHA, LINE_ALPHA_OTHER = 0.85, 0.35 -- (one quest chosen: the outlines of the others step back)
-- A square's corners inside a zone (1 top left, 2 top right, 4 bottom right, 8 bottom left) -> the sides its outline joins.
local CONTOURS = { { "LT" }, { "TR" }, { "LR" }, { "RB" }, { "LT", "RB" }, { "TB" }, { "LB" }, { "LB" }, { "TB" }, { "TR", "LB" }, { "RB" }, { "LR" }, { "TR" }, { "LT" } }
local COMPLETE_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
local OBJECTIVE_ICON = "Interface\\GossipFrame\\IncompleteQuestIcon"
local GIVER_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local DOOR_ICON, RAID_ICON = "Interface\\Icons\\INV_Misc_Key_13", "Interface\\Icons\\INV_Misc_Head_Dragon_01"
local BOAT_ICON = "Interface\\Icons\\INV_Misc_Anchor"
local POI_ICON = "Interface\\Minimap\\POIIcons"
local POI_PLACE = "Interface\\Icons\\INV_Misc_Map02" -- (a map and its compass rose)
-- The places' icons sheet: 14 a row, 18 pixels each on 256 (the game's own cut when it gives none).
local POI_COLUMNS, POI_STEP = 14, 18 / 256

-- Where a place's icon (its index on the sheet) is cut from: left, right, top, bottom; nil without an index.
-- The game's own cut first (C_Minimap on this client, the old global on others), else the sheet's grid.
function ns.PoiCoords(index)
	index = tonumber(index)
	if not index or index < 0 then return nil end
	local minimap = rawget(_G, "C_Minimap")
	for _, fn in ipairs({ minimap and minimap.GetPOITextureCoords or false, rawget(_G, "GetPOITextureCoords") or false }) do
		if fn then
			local ok, left, right, top, bottom = pcall(fn, index)
			left, right, top, bottom = Clean(left), Clean(right), Clean(top), Clean(bottom)
			if ok and type(left) == "number" and type(bottom) == "number" and right > left and bottom > top then
				return left, right, top, bottom
			end
		end
	end
	local column, row = index % POI_COLUMNS, math.floor(index / POI_COLUMNS)
	local left, top = column * POI_STEP, row * POI_STEP
	return left, left + POI_STEP, top, top + POI_STEP
end
local ARROW_ICON = "Interface\\Minimap\\MinimapArrow"
local YOU_SIZE, YOU_RING = 30, 19

-- What can be shown, in the panel's order: { key, word, icon, on by itself }.
local LAYERS = {
	{ "quests", "ATLAS_QUESTS", OBJECTIVE_ICON, true },
	{ "givers", "ATLAS_GIVERS", GIVER_ICON, true },
	{ "route", "ATLAS_ROUTE", "Interface\\Icons\\INV_Misc_Map_01", true },
	{ "notes", "ATLAS_NOTES", "Interface\\Icons\\INV_Misc_Note_01", true },
	{ "travel", "ATLAS_TRAVEL", "Interface\\Minimap\\Tracking\\FlightMaster", true },
	{ "doors", "ATLAS_DOORS", DOOR_ICON, true },
	{ "services", "ATLAS_SERVICES", "Interface\\Minimap\\Tracking\\Innkeeper", true },
	{ "poi", "ATLAS_POI", POI_PLACE, true },
	-- (the marks of other addons, GatherMate2 and HandyNotes: its button shows only while one is loaded and the option is on)
	{ "others", "ATLAS_OTHERS", "Interface\\Icons\\INV_Misc_Spyglass_02", true },
	-- (the herbs and veins of your trades, the Professions module's data: its button shows only with a gathering trade; the same switch as the option)
	{ "gather", "ATLAS_GATHER", "Interface\\Icons\\Trade_Herbalism", true },
	-- (the rares of the zone, the Bestiary module's: its button shows only with it; off to begin with)
	{ "rares", "ATLAS_RARES", "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", false },
}

local ui
local DrawJournal, QuestText, DrawRewards
local DrawOverview, BuildList -- (the lists of quests: made in one block, they keep the file's locals few)
local pins, chosen, query = {}, nil, ""
local resultsPage = 0 -- (the search's page shown, from 0)
local index -- the search's places
local arc = {} -- the line shown while a dock is under the mouse
local zones -- where your quests' objectives lie: { wide, tall, cells = { cell -> { quest = true } }, quests = { quest -> { title, words } } }
local hoveredZone -- the quests of the zone under the mouse
local panelView = "map" -- what the panel shows when nothing is chosen: "map" (this map), "journal" (all your quests) or "places" (the dungeons and raids)
local lists = {} -- the lists of the panel (the journal's, this map's, the dungeons'): { frame, rows, offset, search, cross, scroll, empty }
local listQuery = "" -- what the quests' search says (both lists, one search)

local function Shown(key)
	if key == "gather" then
		local settings = ns.Settings()
		return not (settings and settings.gather == false)
	end
	local db = ns.AtlasDb()
	db.layers = type(db.layers) == "table" and db.layers or {}
	if db.layers[key] ~= nil then return db.layers[key] end
	for _, layer in ipairs(LAYERS) do
		if layer[1] == key then return layer[4] end
	end
	return false
end

local function InBounds(x, y) return x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 end

local function OnThisMap(place, map)
	local x, y = ns.OnMap(place, map)
	if InBounds(x, y) then return x, y end
end

local function Far(map) return ns.FarMap(map) end

local function QuestTitle(id)
	local api = C_QuestLog and C_QuestLog.GetTitleForQuestID
	return api and Clean(Safe(api, id)) or nil
end

-- (the game names a quest long after it left your log: your log says)
local function QuestInLog(id)
	local api = C_QuestLog and C_QuestLog.GetLogIndexForQuestID
	if not api then return QuestTitle(id) ~= nil end
	return Clean(Safe(api, id)) ~= nil
end

local function QuestDone(id)
	local api = C_QuestLog and C_QuestLog.IsComplete
	return api and Clean(Safe(api, id)) and true or false
end

-- Failed (its time ran out, the one to escort fell...).
local function QuestFailed(id, info)
	local api = C_QuestLog and C_QuestLog.IsFailed
	if api and Clean(Safe(api, id)) then return true end
	return type(info) == "table" and Clean(info.isFailed) and true or false
end

-- The quest's kind as the game's log tells it, short after its level, as Classic writes it: "+" elite or for a
-- group ("[30+]"), "d" a dungeon ("[30d]"), "r" a raid ("[60r]"); "" for none. group: the players advised.
local TagMark = U and U.TagMark

local function Objectives(id)
	local api = C_QuestLog and C_QuestLog.GetQuestObjectives
	local list = api and Safe(api, id)
	local out = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		local text = Clean(item.text)
		if text and text ~= "" then out[#out + 1] = { text = text, done = Clean(item.finished) and true or false } end
	end
	return out
end

-- Where a quest's progress stands (the objectives done: the game's area shrinks as they are).
function ns.AtlasProgress(id)
	local flags = {}
	for _, item in ipairs(Objectives(id)) do flags[#flags + 1] = item.done and "1" or "0" end
	return table.concat(flags)
end

-- Quests put in your journal's order, the same whatever is chosen or followed (the game gives a map's quests in an
-- order of its own, another one each time you choose a quest). idOf: the field holding the quest's id.
local function InLogOrder(list, idOf)
	local log, place = C_QuestLog, {}
	for _, item in ipairs(list) do
		local id = item[idOf]
		place[id] = log and log.GetLogIndexForQuestID and Clean(Safe(log.GetLogIndexForQuestID, id)) or math.huge
	end
	table.sort(list, function(a, b)
		local x, y = a[idOf], b[idOf]
		if place[x] ~= place[y] then return place[x] < place[y] end
		return x < y
	end)
	return list
end

-- Your quests on a map: { id, title, x, y, done }, in your journal's order.
local function QuestsOn(map)
	local api = C_QuestLog and C_QuestLog.GetQuestsOnMap
	local list = api and Safe(api, map)
	local out = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		local id, x, y = Clean(item.questID), Clean(item.x), Clean(item.y)
		local title = id and QuestTitle(id)
		if title and InBounds(x, y) then out[#out + 1] = { id = id, title = title, x = x, y = y, done = QuestDone(id) } end
	end
	return InLogOrder(out, "id")
end

-- What goes on this map --------------------------------------------------------------------------------------

local function Add(list, data) list[#list + 1] = data end

-- A creature's habitat (the Bestiary module): { id, title, list = { { map, points, rounds } } }, drawn as soft dots on its
-- maps until the atlas closes or another one is asked for.
local habitat

function ns.AtlasHabitat(id, title, list)
	habitat = id and { id = id, title = title, list = list or {} } or nil
	if ui then
		ns.AtlasRefresh()
	end
end

-- Its points on this map, as the marks the zones are made of (nil: none here, the map as usual).
local function HabitatMarks(map)
	if not habitat then return nil end
	local marks
	for _, part in ipairs(habitat.list) do
		if part.map == map then
			for _, point in ipairs(part.points) do
				marks = marks or {}
				marks[#marks + 1] = { kind = "habitat", quest = "habitat", title = habitat.title, x = point[1], y = point[2] }
			end
		end
	end
	return marks
end

-- Its habitat on the map shown: then the map is given to it alone (your choice of layers comes back with it gone).
local function HabitatHere()
	local map = ns.AtlasMap()
	return map ~= nil and HabitatMarks(map) ~= nil
end
ns.AtlasHabitatHere = HabitatHere

-- The creatures your quests ask for on this map (their ids): their cards in the Bestiary module.
local hunted = {}
local function Bestiary()
	local found = _G.WandererBestiary
	return type(found) == "table" and found.Show and found or nil
end

-- Your quests: where the creatures and objects they ask for stand, who takes them back; a quest the data does not
-- know, or where the data has nothing on this map, keeps the one mark the game gives it. Never an empty map.
-- The zone under a place of a continent's map, as { left, right, top, bottom } on that map (nil: none, the world's map).
local function Region(map, x, y)
	local info = C_Map.GetMapInfoAtPosition and Safe(C_Map.GetMapInfoAtPosition, map, x, y)
	local zone = info and Clean(info.mapID)
	if not zone or zone == map or Far(zone) then return nil end
	local x0, x1, y0, y1 = Safe(C_Map.GetMapRectOnMap, zone, map)
	x0, x1, y0, y1 = Clean(x0), Clean(x1), Clean(y0), Clean(y1)
	return x0 and x1 and y0 and y1 and { x0, x1, y0, y1, map = map, zone = zone } or nil
end

local function AddQuests(list, map)
	if not Shown("quests") then return end
	local quests = _G.WandererQuests
	local marks = type(quests) == "table" and quests.Objectives and quests.Objectives(map) or {}
	local marked, seen, turned = {}, {}, {}
	local huntedSeen = {}
	for _, mark in ipairs(marks) do
		if mark.unit and not huntedSeen[mark.unit] then
			huntedSeen[mark.unit] = true
			hunted[#hunted + 1] = mark.unit
		end
	end
	for _, mark in ipairs(marks) do
		marked[mark.quest] = marked[mark.quest] or mark
		-- (who takes it back is one person: a mark; what it asks for is a zone)
		if mark.kind == "turnin" then
			turned[mark.quest] = true
			Add(list, { kind = "objective", quest = mark.quest, x = mark.x, y = mark.y, title = mark.title, file = COMPLETE_ICON, level = 35, turnIn = true,
				tip = { mark.name or mark.title, { mark.title, GOLD[1], GOLD[2], GOLD[3] }, ns.TipLine(L.ATLAS_QUEST_DONE, "blue") } })
		end
	end
	-- (a quest the data has nothing of, one of Forever's own: a zone around the one place the game gives it)
	local zoneMarks = {}
	for _, mark in ipairs(marks) do zoneMarks[#zoneMarks + 1] = mark end
	local onMap = QuestsOn(map)
	local far = Far(map)
	-- (the quests the game has an area of here: its shape is asked for them all, ours only when it has none)
	-- (and where each one's progress stands: the objectives done, the game's area shrinks as they are)
	local game = {}
	local Progress = ns.AtlasProgress
	for _, quest in ipairs(onMap) do
		if not quest.done then
			-- (a continent: within the zone it lies in, else its mark alone)
			local region = far and Region(map, quest.x, quest.y) or nil
			if region or not far then
				game[quest.id] = { x = quest.x, y = quest.y, region = region, progress = Progress(quest.id), far = far or nil }
				if not marked[quest.id] then
					zoneMarks[#zoneMarks + 1] = { kind = "area", quest = quest.id, title = quest.title, unit = "game", x = quest.x, y = quest.y, region = region }
				end
			end
		end
	end
	ns.AtlasReadZones(zoneMarks, game)
	for _, quest in ipairs(onMap) do
		seen[quest.id] = true
		-- (a quest with marks: its line in the panel only)
		-- (on a continent a smaller mark: the zone around it stays seen)
		Add(list, { kind = "quest", quest = quest.id, x = quest.x, y = quest.y, title = quest.title, done = quest.done, onGame = true, size = far and 16 or nil,
			-- (the game's mark, always, where the game puts it; only one to take back whose person our data names already has its own)
			hidden = quest.done and turned[quest.id] or nil,
			file = quest.done and COMPLETE_ICON or OBJECTIVE_ICON, level = 40, tip = { quest.title, ns.TipLine(quest.done and L.ATLAS_QUEST_DONE or L.ATLAS_QUEST_OPEN, "blue") } })
	end
	-- (one the game does not place here but the data does: its line in the panel too)
	for id, mark in pairs(marked) do
		if not seen[id] then
			Add(list, { kind = "quest", quest = id, x = mark.x, y = mark.y, title = mark.title, done = QuestDone(id), hidden = true, file = QuestDone(id) and COMPLETE_ICON or OBJECTIVE_ICON, level = 40 })
		end
	end
end

-- The quests to take: the Quests module's givers, and what the game itself shows on its map; one mark for a place, a quest told once.
local SAME_PLACE = 0.006 -- (of the map: the game's place for a giver and the data's)
local function AddGivers(list, map)
	if not Shown("givers") or Far(map) then return end
	local quests = _G.WandererQuests
	if type(quests) ~= "table" then quests = {} end
	local marks, told = {}, {}
	for _, giver in ipairs(quests.Givers and quests.Givers(map) or {}) do
		local mark = { x = giver.x, y = giver.y, name = giver.name, quest = giver.quest, titles = {} }
		for _, title in ipairs(giver.titles or {}) do mark.titles[#mark.titles + 1], told[title] = title, true end
		for _, id in ipairs(giver.ids or { giver.quest }) do told[id] = true end
		marks[#marks + 1] = mark
	end
	for _, offer in ipairs(ns.GameOffers(map)) do
		if not told[offer.id] and not told[offer.title] then
			local at
			for _, mark in ipairs(marks) do
				if math.abs(mark.x - offer.x) <= SAME_PLACE and math.abs(mark.y - offer.y) <= SAME_PLACE then at = mark break end
			end
			if not at then
				at = { x = offer.x, y = offer.y, name = offer.title, titles = {} }
				marks[#marks + 1] = at
			end
			at.titles[#at.titles + 1] = offer.title
			-- (opened in the Quests module when it knows the quest)
			if not at.quest and quests.QuestMap and quests.QuestMap(offer.id) then at.quest = offer.id end
		end
	end
	for _, mark in ipairs(marks) do
		Add(list, { kind = "giver", x = mark.x, y = mark.y, title = mark.name, file = GIVER_ICON, level = 30, quest = mark.quest, lines = mark.titles,
			tip = { mark.name, ns.TipLine(L.ATLAS_GIVER_TIP:format(#mark.titles), "blue") } })
	end
end

local function AddRoute(list, map)
	if not Shown("route") then return end
	local route = ns.Route()
	for number, step in ipairs(route.steps) do
		local x, y = OnThisMap(step, map)
		if x then
			Add(list, { kind = "step", index = number, place = step, x = x, y = y, title = step.title, step = true, current = number == route.current,
				faded = step.done, level = 60, tip = { step.title, ns.TipLine(U.UsingPad() and L.ATLAS_STEP_PIN_TIP_PAD or L.ATLAS_STEP_TIP, "blue") } })
		end
	end
end

local function AddNotes(list, map)
	if not Shown("notes") then return end
	for _, note in ipairs(ns.NotePins(map)) do
		if note.kind == "group" then
			Add(list, { kind = "group", zone = note.zone, x = note.x, y = note.y, title = L.ATLAS_NOTES_HERE:format(note.count), count = note.count, level = 25,
				file = "Interface\\Icons\\INV_Misc_Note_01", tip = { L.ATLAS_NOTES_HERE:format(note.count), ns.TipLine(L.ATLAS_OPEN_ZONE, "blue") } })
		else
			Add(list, { kind = "note", place = note.place, x = note.x, y = note.y, title = note.place.title, note = note.place, level = 50, tip = { note.place.title } })
		end
	end
end

local function AddTravel(list, map)
	if not Shown("travel") then return end
	local known = {}
	for _, node in ipairs(ns.KnownTaxi()) do known[node.id] = true end
	for _, master in ipairs(ns.Services("flight")) do
		local x, y = OnThisMap(master, map)
		if x then
			local learned = known[master.id] and true or false
			Add(list, { kind = "flight", place = master, x = x, y = y, title = master.title, service = "flight", faded = not learned, known = learned, level = 20,
				tip = { master.title, ns.TipLine(learned and L.ATLAS_FLIGHT_KNOWN or L.ATLAS_FLIGHT_UNKNOWN, learned and "good" or "muted") } })
		end
	end
	if Far(map) then return end
	for _, crossing in ipairs(ns.Crossings()) do
		local x, y = OnThisMap(crossing.from, map)
		if x then
			local dx, dy = ns.OnMap(crossing.to, map)
			Add(list, { kind = "dock", place = crossing.from, x = x, y = y, toX = dx, toY = dy, title = crossing.from.name, file = BOAT_ICON, to = crossing.to, level = 15,
				tip = { crossing.from.name, ns.TipLine(L.ATLAS_DOCK_TO:format(crossing.to.name or "?"), "blue") } })
		end
	end
end

-- The dungeons' and raids' doors the Quests module knows, as places of ours (it counts a map in hundredths, we from 0 to 1).
function ns.Doors()
	local quests, doors = _G.WandererQuests, {}
	for _, door in ipairs(type(quests) == "table" and quests.Entrances and quests.Entrances() or {}) do
		if door.map and door.x and door.y then
			doors[#doors + 1] = { map = door.map, x = door.x / 100, y = door.y / 100, name = door.name, title = door.name, raid = door.raid, area = door.area }
		end
	end
	return doors
end

local function AddDoors(list, map)
	if not Shown("doors") then return end
	for _, door in ipairs(ns.Doors()) do
		local x, y = OnThisMap(door, map)
		if x then
			Add(list, { kind = "door", place = door, x = x, y = y, title = door.name, file = door.raid and RAID_ICON or DOOR_ICON, raid = door.raid, level = 20, round = true,
				tip = { door.name, ns.TipLine(door.raid and L.ATLAS_RAID or L.ATLAS_DUNGEON, "muted") } })
		end
	end
end

local function AddServices(list, map)
	if not Shown("services") or Far(map) then return end
	for _, kind in ipairs(ns.SERVICE_ORDER) do
		if kind ~= "flight" then
			for _, place in ipairs(ns.Services(kind)) do
				local x, y = OnThisMap(place, map)
				if x then Add(list, { kind = "service", place = place, x = x, y = y, title = place.title, service = kind, least = NEAR, level = 10, tip = { place.title } }) end
			end
		end
	end
end

local function AddPoi(list, map)
	local api = C_AreaPoiInfo
	if not (Shown("poi") and api and api.GetAreaPOIForMap and api.GetAreaPOIInfo) then return end
	local ids = Safe(api.GetAreaPOIForMap, map)
	for _, id in ipairs(type(ids) == "table" and ids or {}) do
		local info = Safe(api.GetAreaPOIInfo, map, Clean(id))
		local position = type(info) == "table" and info.position
		local name = position and Clean(info.name)
		local x, y = position and Clean(position.x), position and Clean(position.y)
		if name and InBounds(x, y) then
			Add(list, { kind = "poi", place = { map = map, x = x, y = y, title = name }, x = x, y = y, title = name, atlas = Clean(info.atlasName), textureIndex = Clean(info.textureIndex), level = 12,
				about = Clean(info.description), tip = { name, Clean(info.description) } })
		end
	end
end

-- The marks of other addons here (Others.lua), within the layer and the option; the last look's cap is said in the panel.
local othersCapped = false
local function OthersOn()
	local settings = ns.Settings()
	return ns.OtherPins ~= nil and ns.OthersAvailable() and not (settings and settings.atlasOthers == false)
end
local function AddOthers(list, map)
	othersCapped = false
	if not (Shown("others") and OthersOn()) then return end
	local marks, capped = ns.OtherPins(map)
	for _, data in ipairs(marks) do Add(list, data) end
	othersCapped = capped and true or false
end

-- Another addon changed its marks: drawn again when the layer is on and the atlas open.
function ns.AtlasOthersChanged()
	local window = ns.AtlasFrame()
	if window and window:IsShown() and Shown("others") and OthersOn() then ns.AtlasRefresh() end
end

-- The herbs and veins of your trades (Gather.lua), within the layer.
local function AddGather(list, map)
	ns.GatherNoCap()
	if not (Shown("gather") and ns.GatherAvailable()) or Far(map) then return end
	for _, data in ipairs(ns.GatherAtlasPins(map)) do Add(list, data) end
end

-- The rares of the zone shown (the Bestiary module): a mark at the middle of its points, and, when it ranges wide, a
-- small dot on each. Nothing without the Bestiary module; no alert, nothing on the minimap.
-- (spread: a share of the map, wider than this is a roamer; dots: how many a rare may have)
local Rares = { icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", spread = 0.04, dots = 12 }
local function RaresApi()
	local found = U.Sister("WandererBestiary")
	return found and found.Rares and found or nil
end
local function AddRares(list, map)
	local api = Shown("rares") and not Far(map) and RaresApi()
	if not api then return end
	local ok, rares = pcall(api.Rares, map)
	for _, rare in ipairs(ok and type(rares) == "table" and rares or {}) do
		local points, sx, sy = {}, 0, 0
		for _, point in ipairs(type(rare.points) == "table" and rare.points or {}) do
			local x, y = tonumber(point[1]), tonumber(point[2])
			if InBounds(x, y) then
				points[#points + 1] = { x, y }
				sx, sy = sx + x, sy + y
			end
		end
		if points[1] and rare.name then
			local x, y = sx / #points, sy / #points
			local wide = false
			for _, point in ipairs(points) do
				if math.sqrt((point[1] - x) ^ 2 + (point[2] - y) ^ 2) > Rares.spread then wide = true end
			end
			local tip = { rare.name, rare.level and ns.TipLine(L.LEVEL_SOME:format(rare.level), "muted") or nil,
				ns.TipLine(U.UsingPad() and L.ATLAS_RARE_TIP_PAD or L.ATLAS_RARE_TIP, "blue") }
			local place = { map = map, x = x, y = y, title = rare.name }
			Add(list, { kind = "rare", rare = rare.id, place = place, x = x, y = y, title = rare.name, file = Rares.icon, level = 45, tip = tip })
			if wide then
				for at = 1, math.min(#points, Rares.dots) do
					Add(list, { kind = "rare", rare = rare.id, place = place, x = points[at][1], y = points[at][2], title = "", file = Rares.icon, size = 9,
						alpha = 0.55, level = 44, tip = tip })
				end
			end
		end
	end
end

local function Collect(map)
	local list = {}
	wipe(hunted)
	zones = nil
	-- (a creature's habitat here: its zones alone, in red)
	local marks = HabitatMarks(map)
	if marks then
		ns.AtlasReadZones(marks)
		if zones then zones.habitat = true end
		return list
	end
	AddPoi(list, map)
	AddServices(list, map)
	AddDoors(list, map)
	AddTravel(list, map)
	AddGivers(list, map)
	AddNotes(list, map)
	AddOthers(list, map)
	AddGather(list, map)
	AddRares(list, map)
	AddQuests(list, map)
	AddRoute(list, map)
	return list
end

-- The pins ---------------------------------------------------------------------------------------------------------

-- The quest you follow now: the one pinned in front of the Quests module's list, else the game's own focus.
-- (given to the game's own focus too, as Questie does: by the Quests module, or here without it, out of a fight and with
-- the game's map closed; its map's marks rebuilt under our name may be refused quietly in a later fight, accepted by
-- the player; in a fight the quest followed here is ours, until the game's own focus changes)
-- (ns.follow: { id, game: the game's focus when it was chosen })
function ns.GameFocus()
	return C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and Clean(Safe(C_SuperTrack.GetSuperTrackedQuestID)) or nil
end
local function PinnedQuest()
	local quests = _G.WandererQuests
	local id = type(quests) == "table" and quests.InFront and quests.InFront()
	if not id and ns.follow and ns.follow.game == ns.GameFocus() then id = ns.follow.id end
	if not id then id = ns.GameFocus() end
	return type(id) == "number" and id > 0 and id or nil
end

-- The quest you follow stays chosen on its map whenever nothing else is: it stands out among the rest, and follows
-- when you pin another one. Your own choice on the map comes first; let go by you (the panel's cross, a tab, a
-- click beside), nothing comes back until the atlas opens again or shows another map.
local letGo = false -- you let the choice go
local autoChosen = false -- the choice made here is the quest you follow, not yours
function ns.AtlasOfferPinned() letGo = false end

-- The quest you follow chosen (or followed when you pin another one): true when the choice changed.
local function KeepPinned()
	if letGo or (chosen and not autoChosen) then return false end
	local id = PinnedQuest()
	if chosen and chosen.quest == id then return false end
	local found
	if id then
		for _, data in ipairs(pins) do
			if data.kind == "quest" and data.quest == id then found = data end
		end
	end
	if found == chosen then return false end
	chosen, autoChosen = found, found ~= nil
	return true
end

-- A quest chosen on the map is the one you follow: in front of the Quests module's list, else (without it, or its list
-- off) kept here.
local function FollowQuest(id)
	local quests = _G.WandererQuests
	if type(quests) == "table" and quests.Front then
		quests.Front(id)
		if not quests.InFront or quests.InFront() ~= nil then return end
	end
	local super = _G.C_SuperTrack
	if super and super.SetSuperTrackedQuestID and not InCombatLockdown() and not U.MapShown() then
		Safe(super.SetSuperTrackedQuestID, id)
	end
	ns.follow = { id = id, game = ns.GameFocus() }
end

-- A quest chosen by you (not the one kept chosen for you): its sheet, the Quests module's, opens beside the atlas.
local sheetAsked, onSheet = false, nil
local function Quests() local quests = _G.WandererQuests return type(quests) == "table" and quests or nil end
local function HideSheet()
	if not onSheet then return end
	onSheet = nil
	local quests = Quests()
	if quests and quests.HideSheet then quests.HideSheet(ns.AtlasFrame()) end
end
ns.AtlasHideSheet = HideSheet

local function ChoosePlace(data)
	chosen, autoChosen = data, false
	sheetAsked = data.kind == "quest"
	Skin.Play("click")
	if data.kind == "quest" then FollowQuest(data.quest) end
	ns.AtlasDrawPanel()
	ns.AtlasDrawZones()
	ns.AtlasDrawPins()
end

-- A mark of a quest chooses the quest.
local function QuestOf(data)
	for _, other in ipairs(pins) do
		if other.kind == "quest" and other.quest == data.quest then return other end
	end
end

-- Shift and a click on a quest: its link in the chat's box, as in the game's log (never sent: yours to send).
local function LinkQuest(id, title)
	if not id then return false end
	return U.ChatInsert(U.QuestLink(id, title or QuestTitle(id)))
end

local function PinClick(self, button)
	local data = self.data
	if not data then return end
	-- (a mark of another addon: its own click, Shift and Ctrl as for every place; a right click it does not use goes back)
	if data.kind == "other" then
		if IsShiftKeyDown() and data.place then return ns.ChatLink(data.place.map, data.place.x, data.place.y, data.title) end
		if IsControlKeyDown() and data.place then return ns.AddStep(data.place.map, data.place.x, data.place.y, data.title) end
		if data.click then return data.click(self, button) end
		if button == "RightButton" then return ns.AtlasUp() end
		return
	end
	-- (a rare: its sheet in the Bestiary module, Ctrl+click a step of the route, Shift+click a map link)
	if data.kind == "rare" then
		if button == "RightButton" then return ns.AtlasUp() end
		if IsShiftKeyDown() then return ns.ChatLink(data.place.map, data.place.x, data.place.y, data.title) end
		if IsControlKeyDown() then return ns.AddStep(data.place.map, data.place.x, data.place.y, data.place.title) end
		local bestiary = Bestiary()
		if bestiary and data.rare then bestiary.Show(data.rare, ns.AtlasFrame()) end
		return
	end
	-- (a right click goes back to the map around, as on the game's map; your own steps and notes keep their card)
	if button == "RightButton" and data.kind ~= "step" and data.kind ~= "note" then return ns.AtlasUp() end
	if IsShiftKeyDown() and (data.kind == "objective" or data.kind == "quest") and data.quest then
		return LinkQuest(data.quest, data.title)
	end
	if data.kind == "objective" then
		local quest = QuestOf(data)
		if quest then ChoosePlace(quest) end
		return
	end
	if data.kind == "group" then return ns.AtlasSetMap(data.zone, true) end
	if button == "RightButton" then return ns.AtlasPlaceCard(data, self) end
	if IsShiftKeyDown() and data.place then return ns.ChatLink(data.place.map, data.place.x, data.place.y, data.title) end
	if IsControlKeyDown() and data.place then return ns.AddStep(data.place.map, data.place.x, data.place.y, data.title) end
	ChoosePlace(data)
end

local function DrawArc(data)
	for _, dot in ipairs(arc) do dot:Hide() end
	if not (data and data.toX and InBounds(data.toX, data.toY)) then return end
	local ax, ay = ns.AtlasProject(data.x, data.y)
	local bx, by = ns.AtlasProject(data.toX, data.toY)
	local length = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
	local count = math.min(60, math.floor(length / DOT_GAP))
	for at = 1, count do
		local share = at / (count + 1)
		local dot = arc[at]
		if not dot then
			dot = ui.overlay:CreateTexture(nil, "ARTWORK")
			dot:SetColorTexture(Skin.COLORS.blue[1], Skin.COLORS.blue[2], Skin.COLORS.blue[3], 0.9)
			dot:SetSize(3, 3)
			arc[at] = dot
		end
		-- (a bow, not a straight stroke: it goes over the water)
		local bow = math.sin(share * math.pi) * length * 0.14
		dot:ClearAllPoints()
		dot:SetPoint("CENTER", ui.overlay, "TOPLEFT", ax + (bx - ax) * share, -(ay + (by - ay) * share - bow))
		dot:Show()
	end
end

-- A ring drawn stroke by stroke on a frame, around the middle of anchor; strokes: { thickness, r, g, b, alpha, layer }.
local function Ring(frame, anchor, radius, strokes)
	local steps = 28
	for _, stroke in ipairs(strokes) do
		for at = 1, steps do
			local from, to = (at - 1) / steps * 2 * math.pi, at / steps * 2 * math.pi
			local line = frame:CreateLine(nil, "ARTWORK", nil, stroke[6])
			line:SetThickness(stroke[1])
			line:SetColorTexture(stroke[2], stroke[3], stroke[4], stroke[5])
			line:SetStartPoint("CENTER", anchor, math.cos(from) * radius, math.sin(from) * radius)
			line:SetEndPoint("CENTER", anchor, math.cos(to) * radius, math.sin(to) * radius)
		end
	end
end

-- The place chosen: a thin gold ring over a dark hairline, as the ring around you (read on light and dark parts of
-- a map alike, quiet as the rest of the atlas). One for the map, set on the chosen pin.
local ringOn -- the pin it circles, found while the pins are drawn
local function ChosenRing()
	if not ui.chosenRing then
		local ring = CreateFrame("Frame", nil, ui.overlay)
		ring:SetSize(1, 1)
		Ring(ring, ring, PIN / 2 + 6, { { 2.6, 0, 0, 0, 0.5, 1 }, { 1.2, GOLD[1], GOLD[2], GOLD[3], 1, 2 } })
		ui.chosenRing = ring
	end
	local ring = ui.chosenRing
	if ringOn then
		ring:ClearAllPoints()
		ring:SetPoint("CENTER", ringOn, "CENTER")
		ring:SetFrameLevel(ringOn:GetFrameLevel() + 1)
		ring:Show()
	else
		ring:Hide()
	end
end

local function NewPin()
	local pin = CreateFrame("Button", nil, ui.overlay)
	pin:SetSize(PIN, PIN)
	pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	pin.icon = pin:CreateTexture(nil, "ARTWORK")
	pin.icon:SetAllPoints()
	pin.number = Skin.Text(pin, "GameFontNormalSmall", "text")
	pin.number:SetPoint("CENTER", 0, 3)
	pin.label = Skin.Text(pin, "GameTooltipTextSmall", "text")
	pin.label:SetPoint("LEFT", pin, "RIGHT", 2, 0)
	-- (a soft glow behind the place chosen; its thin gold ring is drawn once for the whole map: ChosenRing)
	pin.halo = pin:CreateTexture(nil, "BORDER")
	pin.halo:SetPoint("CENTER")
	pin.halo:SetSize(PIN + 12, PIN + 12)
	pin.halo:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.22)
	Skin.RoundMask(pin, pin.halo)
	pin:SetScript("OnClick", PinClick)
	pin:SetScript("OnEnter", function(self)
		local data = self.data
		if data and data.enter then data.enter(self)
		elseif data and data.tip then Skin.ShowTip(self, data.tip, "ANCHOR_RIGHT") end
		DrawArc(data)
	end)
	pin:SetScript("OnLeave", function(self)
		local data = self.data
		if data and data.leave then data.leave(self) end
		Skin.HideTip(self)
		DrawArc(nil)
	end)
	return pin
end

-- Whether two readings of the map speak of the same place: a pin is made again at each reading, the quest, the step or
-- the note behind it stays; two steps may bear the same name.
local function SamePlace(a, b)
	if not (a and b) then return false end
	if a == b then return true end
	if a.kind ~= b.kind then return false end
	if a.kind == "quest" then return a.quest == b.quest end
	if a.kind == "step" or a.kind == "note" then return a.place == b.place end
	return a.title == b.title and a.x == b.x and a.y == b.y
end

-- The place chosen found again after a reading: its step's number, its quest's progress now; let go once it is gone (a
-- step or a note taken away, a quest out of your log). Its mark hidden with its layer, it stays chosen.
function ns.AtlasKeepChosen()
	if not chosen then return end
	for _, data in ipairs(pins) do
		if SamePlace(chosen, data) then
			chosen = data
			return
		end
	end
	local gone = false
	if chosen.kind == "quest" then
		gone = not QuestInLog(chosen.quest)
		chosen.done = QuestDone(chosen.quest)
	elseif chosen.kind == "step" or chosen.kind == "note" then
		gone = true
		for at, place in ipairs(chosen.kind == "step" and ns.Route().steps or ns.Notes()) do
			if place == chosen.place then
				gone = false
				if chosen.kind == "step" then chosen.index, chosen.faded = at, place.done end
			end
		end
	end
	if gone then chosen, autoChosen = nil, false end
end

local function Dress(pin, data)
	local icon = pin.icon
	icon:SetTexCoord(0, 1, 0, 1)
	icon:SetDesaturated(false)
	icon:SetVertexColor(1, 1, 1, 1)
	local size = data.size or PIN
	pin:SetSize(size, size)
	if data.kind == "other" then
		-- (another addon's mark: its picture, its cut and tint; the fields its handlers read on the pin they are given)
		icon:SetTexture(data.file or POI_PLACE)
		if data.coords then
			icon:SetTexCoord(unpack(data.coords))
		elseif type(data.file) == "string" and data.file:lower():find("icons\\") then
			icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		end
		if data.tint then icon:SetVertexColor(data.tint[1] or 1, data.tint[2] or 1, data.tint[3] or 1, data.tint[4] or 1) end
		pin.pluginName, pin.coord, pin.uiMapID, pin.mapFile = data.plugin, data.coord, data.uiMapID, nil
	elseif data.step then
		icon.wandererGold = nil
		ns.StepIcon(icon, data.current)
	elseif data.note then
		ns.NoteIcon(icon, data.note.icon)
	elseif data.service then
		ns.ServiceIcon(icon, data.service)
	elseif data.atlas and U.HasAtlas(data.atlas) then
		icon:SetAtlas(data.atlas)
	elseif data.kind == "poi" and ns.PoiCoords(data.textureIndex) then
		icon:SetTexture(POI_ICON)
		icon:SetTexCoord(ns.PoiCoords(data.textureIndex))
	elseif data.kind == "poi" then
		-- (no icon of its own known: a map, never the whole sheet of the places' icons)
		icon:SetTexture(POI_PLACE)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	else
		icon:SetTexture(data.file or POI_PLACE)
		if (data.file or POI_PLACE):find("Icons\\") then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	end
	if data.faded then icon:SetDesaturated(true) end
	-- (a gathering spot: a thin dark ring behind it, so it reads on snow as well as on dark ground)
	if data.gatherKind and not pin.ring then
		pin.ring = pin:CreateTexture(nil, "BACKGROUND")
		pin.ring:SetPoint("CENTER")
		pin.ring:SetColorTexture(0, 0, 0, ns.GATHER_RING_ALPHA or 0.55)
		if not Skin.RoundMask(pin, pin.ring) then pin.ring:Hide() pin.ring.noMask = true end
	end
	if pin.ring then
		local on = data.gatherKind and not pin.ring.noMask
		pin.ring:SetShown(on and true or false)
		if on then pin.ring:SetSize(size + 4, size + 4) end
	end
	-- (one quest chosen: its marks stand out, the others step back; a quest to hand in stays plain to see)
	local other = data.kind == "objective" and not data.turnIn and chosen ~= nil and chosen.quest ~= nil and chosen.quest ~= data.quest
	pin:SetAlpha(data.alpha or (data.faded and 0.65 or other and 0.35 or 1))
	pin.number:SetText(data.step and data.index or data.count or "")
	local isChosen = SamePlace(chosen, data)
	pin.halo:SetShown(isChosen)
	if isChosen then ringOn = pin end
end

local function Wanted(data, zoom)
	if data.hidden then return false end
	if data.least and zoom < data.least then return false end
	return true
end

-- Where you stand on the map shown (kept by ns.AtlasFollow), the route's line starts there.
local youAt

-- The part of a line (map coordinates) inside this map's square, or nil when it never crosses it.
local function Clip(x1, y1, x2, y2)
	local low, high = 0, 1
	local dx, dy = x2 - x1, y2 - y1
	for _, side in ipairs({ { -dx, x1 }, { dx, 1 - x1 }, { -dy, y1 }, { dy, 1 - y1 } }) do
		local p, q = side[1], side[2]
		if p == 0 then
			if q < 0 then return nil end
		else
			local r = q / p
			if p < 0 then
				if r > high then return nil end
				if r > low then low = r end
			else
				if r < low then return nil end
				if r < high then high = r end
			end
		end
	end
	return x1 + dx * low, y1 + dy * low, x1 + dx * high, y1 + dy * high
end

-- A creature's rounds on the map shown: a clear stroke over a dark one, under the pins.
local function DrawRounds()
	ui.rounds = ui.rounds or {}
	local used, map = 0, ns.AtlasMap()
	local function Stroke(ax, ay, bx, by, width, layer, r, g, b, alpha)
		used = used + 1
		local line = ui.rounds[used]
		if not line then
			line = ui.overlay:CreateLine(nil, "BORDER")
			ui.rounds[used] = line
		end
		line:SetDrawLayer("BORDER", layer)
		line:SetThickness(width)
		line:SetColorTexture(r, g, b, alpha)
		line:SetStartPoint("TOPLEFT", ui.overlay, ax, -ay)
		line:SetEndPoint("TOPLEFT", ui.overlay, bx, -by)
		line:Show()
	end
	for _, part in ipairs(habitat and habitat.list or {}) do
		for _, path in ipairs(part.map == map and part.rounds or {}) do
			for at = 2, #path do
				local x1, y1, x2, y2 = Clip(path[at - 1][1], path[at - 1][2], path[at][1], path[at][2])
				if x1 then
					local ax, ay = ns.AtlasProject(x1, y1)
					local bx, by = ns.AtlasProject(x2, y2)
					Stroke(ax, ay, bx, by, 4, 1, 0, 0, 0, 0.55)
					Stroke(ax, ay, bx, by, 2, 2, ROUND_COLOR[1], ROUND_COLOR[2], ROUND_COLOR[3], 1)
				end
			end
		end
	end
	for at = used + 1, #ui.rounds do ui.rounds[at]:Hide() end
end

-- A place on the map shown even past its edges (the line toward a step in another zone): nil on another continent.
local function Toward(place, map)
	if place.map == map and place.x then return place.x, place.y end
	-- (by its place on its own map first, as the pins and the minimap place it; the world point a leg carries only when
	-- the map gives none)
	local wx, wy, instance
	if place.map and place.x then wx, wy, instance = U.MapToWorld(place.map, place.x, place.y) end
	if not wx then wx, wy, instance = place.wx, place.wy, place.instance end
	if not (wx and C_Map.GetMapPosFromWorldPos and CreateVector2D) or (ns.Underground and ns.Underground.Ours(map)) then return nil end
	local _, point = Safe(C_Map.GetMapPosFromWorldPos, instance, CreateVector2D(wx, wy), map)
	if type(point) ~= "table" then return nil end
	return Clean(point.x), Clean(point.y)
end

-- The route's dots: from you through the waypoints of the way to your next step (the same as the minimap's:
-- crossings, flight masters, docks), then from step to step, wherever they are: the part of each leg
-- that crosses the map shown (a step in another zone: the line goes to this map's edge, toward it). A step on
-- another continent cuts the line there.
local function DrawRouteDots()
	ui.dots = ui.dots or {}
	local used = 0
	local map = ns.AtlasMap()
	local route = ns.Route()
	-- (a creature's habitat shown: the map is its alone)
	if HabitatHere() then map = nil end
	-- (what is too strong for you on a walk: its dots red, its level told where each stretch begins)
	local bad, words = Skin.COLORS.bad, 0
	ui.dangers = ui.dangers or {}
	local function Dots(x1, y1, x2, y2, walked)
		local ax, ay, bx, by = Clip(x1, y1, x2, y2)
		if not ax then return end
		local wax, way, continent, wbx, wby, danger
		local calm = DANGER_GAP
		if walked then
			wax, way, continent = ns.WorldOf(map, ax, ay)
			wbx, wby = ns.WorldOf(map, bx, by)
			danger = wax and wbx and ns.DangerLook(continent)
		end
		local p1x, p1y = ns.AtlasProject(ax, ay)
		local p2x, p2y = ns.AtlasProject(bx, by)
		local length = math.sqrt((p2x - p1x) ^ 2 + (p2y - p1y) ^ 2)
		local count = math.min(90, math.floor(length / DOT_GAP))
		for at = 1, count do
			used = used + 1
			local dot = ui.dots[used]
			if not dot then
				dot = ui.overlay:CreateTexture(nil, "ARTWORK")
				dot:SetSize(4, 4)
				ui.dots[used] = dot
			end
			local share = at / (count + 1)
			dot:ClearAllPoints()
			dot:SetPoint("CENTER", ui.overlay, "TOPLEFT", p1x + (p2x - p1x) * share, -(p1y + (p2y - p1y) * share))
			local level = danger and danger(wax + (wbx - wax) * share, way + (wby - way) * share)
			local color = level and bad or GOLD
			dot:SetColorTexture(color[1], color[2], color[3], 0.9)
			dot:Show()
			-- (a stretch begins after a few calm dots: its level not told again at each small gap)
			if level and calm >= DANGER_GAP then
				words = words + 1
				local word = ui.dangers[words]
				if not word then
					-- (a dark ground: read whatever the map behind)
					local under = ui.overlay:CreateTexture(nil, "BORDER")
					word = Skin.ScreenText(ui.overlay, "GameTooltipTextSmall", "bad")
					word.under = under
					word.under:SetColorTexture(0, 0, 0, 0.7)
					word.under:SetPoint("TOPLEFT", word, "TOPLEFT", -4, 2)
					word.under:SetPoint("BOTTOMRIGHT", word, "BOTTOMRIGHT", 4, -2)
					ui.dangers[words] = word
				end
				word:SetText(L.DANGER_LEVEL:format(level))
				word:ClearAllPoints()
				-- (beside the line, on its lower side, never on its dots)
				word:SetPoint((p2y - p1y) * (p2x - p1x) < 0 and "TOPLEFT" or "TOPRIGHT", dot, "BOTTOM", 0, -8)
				word:Show()
				word.under:Show()
			end
			calm = level and 0 or calm + 1
		end
	end
	ns.atlasLine = nil -- (the points the line went through, for the atlas dump)
	if map and Shown("route") then
		local last = youAt and { youAt[1], youAt[2] } or nil
		ns.atlasLine = {}
		local function Through(place, jump, walked)
			local x, y = Toward(place, map)
			ns.atlasLine[#ns.atlasLine + 1] = (place.name or place.title or "?") .. " " .. tostring(x) .. "," .. tostring(y)
			if x and y then
				if last and not jump then Dots(last[1], last[2], x, y, walked) end
				last = { x, y }
			else
				last = nil
			end
		end
		-- (the way to the step followed: its legs left, planned as the arrow follows them; the stone jumps)
		local current = ns.CurrentStep()
		if current and not current.done and ns.CurrentLeg() and route.legs then
			for at = route.leg or 1, #route.legs do
				local leg = route.legs[at]
				if leg.target ~= "goal" then Through(leg, leg.kind == "hearth", leg.kind == "walk") elseif leg.kind == "hearth" then last = nil end
			end
		end
		for number, step in ipairs(route.steps) do
			if number >= route.current and not step.done then
				local x, y = Toward(step, map)
				ns.atlasLine[#ns.atlasLine + 1] = "step " .. number .. " " .. tostring(x) .. "," .. tostring(y)
				if x and y then
					if last then Dots(last[1], last[2], x, y, true) end
					last = { x, y }
				else
					last = nil
				end
			end
		end
	end
	for at = used + 1, #ui.dots do ui.dots[at]:Hide() end
	for at = words + 1, #ui.dangers do
		ui.dangers[at]:Hide()
		ui.dangers[at].under:Hide()
	end
end
ns.AtlasClipLine = Clip -- (tests)

-- Every pin where the canvas says (a pan or a zoom: nothing is read again).
function ns.AtlasPlacePins()
	if not ui then return end
	local zoom = ns.AtlasZoom()
	local titled = {}
	for at, pin in ipairs(ui.pins) do
		if pin.data and pin:IsShown() then
			local x, y = ns.AtlasProject(pin.data.x, pin.data.y)
			pin:ClearAllPoints()
			pin:SetPoint("CENTER", ui.overlay, "TOPLEFT", x, -y)
			local label = zoom >= CLOSE and not pin.data.step and pin.data.kind ~= "group" and pin.data.kind ~= "objective" and (pin.data.title or "") ~= ""
			pin.label:SetShown(label and true or false)
			if label then titled[#titled + 1] = { pin = pin, x = x, y = y, index = at } end
		end
	end
	if titled[2] then ns.AtlasPruneLabels(titled) end
	DrawRouteDots()
	DrawRounds()
	ns.AtlasPlaceZones()
	ns.AtlasMoveMarks()
	-- (the zones sit on the canvas and follow it; their thickness is set for the scale)
	ns.AtlasRescaleZones()
end

-- How wide the search box must be for its hint: its words measured, in the size chosen; not measured yet, about 6.5
-- pixels a letter, 7.5 for an accented or Cyrillic one, 12 for a wide letter of the east, and the box's margins.
function ns.AtlasSearchWidth(hint, measured)
	local width = 32
	if measured then return math.min(420, math.max(SEARCH_LEAST, math.ceil(measured + width))) end
	for letter in (hint or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do width = width + (#letter >= 3 and 12 or #letter == 2 and 7.5 or 6.5) end
	return math.min(420, math.max(SEARCH_LEAST, math.ceil(width)))
end

-- The card's buttons: on one line when they fit side by side (the words are longer in some languages), else the share button
-- goes at the right end of the line above (after "Add to route" and "Note"), else on a line of its own, the lines above
-- moved up: never over another. The block stands on the panel's foot: no line kept for buttons that are not there, and
-- the one that takes a note or a step away goes there when the line above has no room for it.
function ns.AtlasCardButtons()
	local card, open, share, abandon = ui and ui.card, ui and ui.openButton, ui and ui.shareButton, ui and ui.abandonButton
	if not (card and open and share and abandon) then return end
	local add, note, remove, go = ui.addButton, ui.noteButton, ui.removeButton, ui.goButton
	local room = card:GetWidth() or 0
	local function Wide(button) return button and button:IsShown() and (button:GetWidth() or 0) + 6 or 0 end
	local need = Wide(open) + (share:GetWidth() or 0) + 6 + (abandon:GetWidth() or 0)
	local above = Wide(add) + Wide(note) + Wide(remove) + (share:GetWidth() or 0)
	local lift = 0
	share:ClearAllPoints()
	abandon:ClearAllPoints()
	abandon:SetPoint("BOTTOMRIGHT", 0, 6)
	if room <= 0 or need <= room then
		share:SetPoint("LEFT", open:IsShown() and open or card, open:IsShown() and "RIGHT" or "LEFT", open:IsShown() and 6 or 0, 0)
		if not open:IsShown() then share:SetPoint("BOTTOMLEFT", 0, 6) end
	elseif above <= room then
		share:SetPoint("BOTTOMRIGHT", 0, 34)
	else
		share:SetPoint("BOTTOMLEFT", 0, 34)
		lift = 28
	end
	local foot = open:IsShown() or share:IsShown() or abandon:IsShown() or ui.planButton:IsShown()
	local alone = not foot and remove:IsShown() and room > 0 and Wide(add) + Wide(note) + (remove:GetWidth() or 0) > room
	local base = ((foot or alone) and 28 or 0) + lift
	remove:ClearAllPoints()
	if alone then remove:SetPoint("BOTTOMLEFT", 0, 6) else remove:SetPoint("LEFT", note, "RIGHT", 6, 0) end
	add:ClearAllPoints()
	add:SetPoint("BOTTOMLEFT", 0, 6 + base)
	go:ClearAllPoints()
	go:SetPoint("BOTTOMLEFT", 0, 34 + base)
	-- (what a quest gives stays over them)
	ui.rewards:SetPoint("BOTTOMLEFT", 0, 76 + base)
	ui.rewards:SetPoint("BOTTOMRIGHT", 0, 76 + base)
end

-- The search box as wide as its hint, in the size of words chosen now.
function ns.AtlasFitSearch()
	SEARCH_WIDTH = ns.AtlasSearchWidth(L.ATLAS_SEARCH, ui.search.hint and U.Measure(ui.search.hint, "GetStringWidth", nil))
	ui.search:SetWidth(SEARCH_WIDTH)
end

-- The labels of the pins that would lie over each other: the chosen quest's, the one under the mouse, then the most important
-- that fit; the others keep their icon (the title comes with the mouse).
function ns.AtlasPruneLabels(list)
	for _, item in ipairs(list) do
		local data = item.pin.data
		local hovered = item.pin.IsMouseOver and item.pin:IsMouseOver()
		item.score = (item.pin.halo and item.pin.halo:IsShown() and 1000 or 0) + (hovered and 900 or 0) + (data.level or 0)
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.index < b.index
	end)
	local kept = {}
	for _, item in ipairs(list) do
		local size = item.pin:GetWidth() or PIN
		local width = (item.pin.label.GetStringWidth and item.pin.label:GetStringWidth() or 0) + 2
		local left, right, top, bottom = item.x - size / 2, item.x + size / 2 + width, item.y - 8, item.y + 8
		local clear = true
		for _, box in ipairs(kept) do
			if left < box[2] and box[1] < right and top < box[4] and box[3] < bottom then
				clear = false
				break
			end
		end
		if clear then kept[#kept + 1] = { left, right, top, bottom } else item.pin.label:Hide() end
	end
end

-- The pins of this map, drawn again.
function ns.AtlasDrawPins()
	if not ui then return end
	if KeepPinned() then
		ns.AtlasDrawPanel()
		ns.AtlasDrawZones()
	end
	ringOn = nil
	local map = ns.AtlasMap()
	local zoom = ns.AtlasZoom()
	local list = pins
	table.sort(list, function(a, b) return a.level < b.level end)
	local used = 0
	for _, data in ipairs(list) do
		if Wanted(data, zoom) then
			used = used + 1
			local pin = ui.pins[used]
			if not pin then
				pin = NewPin()
				ui.pins[used] = pin
			end
			pin.data = data
			pin:SetFrameLevel(ui.overlay:GetFrameLevel() + 2 + data.level)
			Dress(pin, data)
			pin.label:SetText(data.title or "")
			pin:Show()
		end
	end
	ChosenRing()
	for at = used + 1, #ui.pins do
		ui.pins[at]:Hide()
		ui.pins[at].data = nil
	end
	if map then ns.AtlasPlacePins() end
	-- (a pin under a still mouse may now carry another place: its tooltip read again)
	Skin.RefreshHover(ui.overlay)
end

local function ReadPins()
	local map = ns.AtlasMap()
	pins = map and Collect(map) or {}
end

-- The zones' names on a continent --------------------------------------------------------------------------------

local function ZoneLabels(map)
	ui.zones = ui.zones or {}
	local used = 0
	local info = Enum and Enum.UIMapType and Safe(C_Map.GetMapChildrenInfo, map, Enum.UIMapType.Zone)
	for _, child in ipairs(type(info) == "table" and info or {}) do
		local id, name = Clean(child.mapID), Clean(child.name)
		local x0, x1, y0, y1 = Safe(C_Map.GetMapRectOnMap, id, map)
		x0, x1, y0, y1 = Clean(x0), Clean(x1), Clean(y0), Clean(y1)
		if id and name and x0 and x1 and y0 and y1 then
			used = used + 1
			local label = ui.zones[used]
			if not label then
				label = Skin.Text(ui.overlay, "GameFontHighlight", "text")
				ui.zones[used] = label
			end
			label.x, label.y = (x0 + x1) / 2, (y0 + y1) / 2
			label:SetText(name)
			label:Show()
		end
	end
	for at = used + 1, #ui.zones do
		ui.zones[at]:Hide()
		ui.zones[at].x = nil
	end
end

function ns.AtlasPlaceZones()
	for _, label in ipairs(ui.zones or {}) do
		if label.x then
			local x, y = ns.AtlasProject(label.x, label.y)
			label:ClearAllPoints()
			label:SetPoint("CENTER", ui.overlay, "TOPLEFT", x, -y)
		end
	end
end

-- Where your quests' objectives lie: zones around the packs of what they ask for ---------------------------------
-- The game's way: for each thing a quest still asks, a tight zone around each group of its places (close places make
-- one, far ones stay apart, a group is never longer than a few cells, a widespread thing keeps its densest groups
-- only). All the zones of the map are drawn as one surface: one even fill, one outline around the whole; the quest
-- under the mouse, or the one chosen or followed, stands out alone over it, with its own fill and outline.
-- A quest nothing of ours knows has a disc around the one place the game gives it.
-- Nothing is worked out twice: each quest's zones are kept by its places (a quest whose progress changes alone is
-- worked out again), the whole surface by the map's, and the work of a first opening is spread over the frames
-- (a few things a frame, the quest chosen first).
local Z = { entries = {}, entryCount = 0, unions = {}, unionCount = 0, queue = {}, rowSet = nil, mapSet = nil, litKey = "",
	rows = 20, ground = {}, shapes = {}, shapeCount = 0, tick = 0, framed = 0, last = {}, lastCount = 0,
	stats = { frames = 0, maxUnits = 0, maxMs = 0, computed = 0, reused = 0, drawn = 0, sampled = 0, samples = 0, sampleMs = 0, advanced = 0, advanceFound = 0 } }

-- The area around one thing asked: its places (grid coordinates) linked while they are close and the group stays small,
-- a disc around each place and a band along each link (rounded, nothing else enclosed); the densest groups only.
-- The field's height falls from 1 inside to 0 outside, ZONE_LEVEL where the edge is. Returns the work done (cells).
function ns.AtlasStampZones(field, wide, tall, list)
	local shape, cost = ZONE_SHAPE, 0
	local x0, x1, y0, y1, alone = 0, wide - 1, 0, tall - 1, shape.alone
	local region = list.region
	if region then
		local side = math.min((region[2] - region[1]) * wide, (region[4] - region[3]) * tall)
		if side < shape.region then return cost end
		alone = math.max(shape.least, math.min(shape.alone, side * shape.share))
		x0, x1 = math.max(x0, math.ceil(region[1] * wide)), math.min(x1, math.floor(region[2] * wide) - 1)
		y0, y1 = math.max(y0, math.ceil(region[3] * tall)), math.min(y1, math.floor(region[4] * tall) - 1)
	end
	-- (the rectangle holds the neighbours' land too: each cell asked of the game, once)
	local cells
	if region and region.zone then
		local grid = region.map .. ":" .. wide .. "x" .. tall
		cells = Z.ground[grid] or {}
		Z.ground[grid] = cells
	end
	local function Own(x, y, key)
		if not cells then return true end
		local found = cells[key]
		if found == nil then
			local info = Safe(C_Map.GetMapInfoAtPosition, region.map, (x + 0.5) / wide, (y + 0.5) / tall)
			found = info and Clean(info.mapID) or false
			cells[key] = found
		end
		-- (a city or a cave of the zone counts as the zone)
		while found and found ~= region.zone do
			local info = Safe(C_Map.GetMapInfo, found)
			found = info and Clean(info.parentMapID)
		end
		return found == region.zone
	end
	local function Stamp(ax, ay, bx, by, margin)
		local pad = margin + ZONE_LEVEL / shape.slope + 1
		local dx, dy = bx - ax, by - ay
		local squared = dx * dx + dy * dy
		for y = math.max(y0, math.floor(math.min(ay, by) - pad)), math.min(y1, math.ceil(math.max(ay, by) + pad)) do
			for x = math.max(x0, math.floor(math.min(ax, bx) - pad)), math.min(x1, math.ceil(math.max(ax, bx) + pad)) do
				cost = cost + 1
				local along = squared > 0 and math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / squared)) or 0
				local distance = math.sqrt((x - ax - along * dx) ^ 2 + (y - ay - along * dy) ^ 2)
				local height = ZONE_LEVEL + (margin - distance) * shape.slope
				if height > 0 then
					local key = y * wide + x
					height = math.min(1, height)
					if height > (field[key] or 0) and Own(x, y, key) then field[key] = height end
				end
			end
		end
	end
	local count = #list
	local root, box = {}, {}
	for at = 1, count do
		root[at] = at
		box[at] = { list[at][1], list[at][1], list[at][2], list[at][2], 1 } -- (its box on the grid, and how many places)
	end
	local function Find(at)
		while root[at] ~= at do
			root[at] = root[root[at]]
			at = root[at]
		end
		return at
	end
	local links = {}
	for a = 1, count - 1 do
		for b = a + 1, count do
			local squared = (list[a][1] - list[b][1]) ^ 2 + (list[a][2] - list[b][2]) ^ 2
			if squared <= shape.link * shape.link then links[#links + 1] = { squared, a, b } end
		end
	end
	cost = cost + count * count / 8
	table.sort(links, function(x, y) return x[1] < y[1] end)
	local joined = {}
	for _, link in ipairs(links) do
		local a, b = Find(link[2]), Find(link[3])
		if a ~= b then
			local A, B = box[a], box[b]
			local left, right, top, bottom = math.min(A[1], B[1]), math.max(A[2], B[2]), math.min(A[3], B[3]), math.max(A[4], B[4])
			-- (a chain from place to place never grows past the span: a thing found everywhere is no ribbon)
			if right - left <= shape.span and bottom - top <= shape.span then
				root[b] = a
				box[a] = { left, right, top, bottom, A[5] + B[5] }
				joined[#joined + 1] = link
			end
		end
	end
	local roots = {}
	for at = 1, count do
		if Find(at) == at then roots[#roots + 1] = at end
	end
	table.sort(roots, function(x, y)
		if box[x][5] ~= box[y][5] then return box[x][5] > box[y][5] end
		return x < y
	end)
	-- (the densest groups, never two side by side: a thing found everywhere gives islands, not a ribbon)
	local kept, keptCount, gap = {}, 0, 2 * shape.margin + 2
	for _, group in ipairs(roots) do
		if keptCount >= shape.clusters then break end
		local mine, free = box[group], true
		for other in pairs(kept) do
			local theirs = box[other]
			if mine[1] - gap < theirs[2] and theirs[1] - gap < mine[2] and mine[3] - gap < theirs[4] and theirs[3] - gap < mine[4] then
				free = false
				break
			end
		end
		if free then
			kept[group] = true
			keptCount = keptCount + 1
		end
	end
	for at = 1, count do
		local group = Find(at)
		if kept[group] then Stamp(list[at][1], list[at][2], list[at][1], list[at][2], box[group][5] == 1 and alone or shape.margin) end
	end
	for _, link in ipairs(joined) do
		if kept[Find(link[2])] then Stamp(list[link[2]][1], list[link[2]][2], list[link[3]][1], list[link[3]][2], shape.margin) end
	end
	return cost
end

-- A creature's habitat: soft hills around each place (as ever), summed.
function Z.Hills(field, wide, tall, list)
	local reachSquared, cost = ZONE_REACH * ZONE_REACH, 0
	for _, place in ipairs(list) do
		local px, py = place[1], place[2]
		for y = math.max(0, math.floor(py - ZONE_REACH)), math.min(tall - 1, math.ceil(py + ZONE_REACH)) do
			for x = math.max(0, math.floor(px - ZONE_REACH)), math.min(wide - 1, math.ceil(px + ZONE_REACH)) do
				cost = cost + 1
				local squared = (x - px) ^ 2 + (y - py) ^ 2
				if squared < reachSquared then
					local key = y * wide + x
					local rise = 1 - squared / reachSquared
					field[key] = (field[key] or 0) + rise * rise
				end
			end
		end
	end
	return cost
end

-- One quest's zones joined to the map's (its fields kept for the owners of a cell, the words under the mouse, the union).
-- A big shape is joined a few thousand cells a step: `state` is where the last step stopped.
function Z.Merge(z, quest, entry, state)
	local cost = 0
	if not state then
		z.quests[quest] = entry.info
		if entry.shape then z.step = 1 end
		state = { things = {}, at = 1 }
		for thing in pairs(entry.fields) do state.things[#state.things + 1] = thing end
	end
	while state.things[state.at] do
		local thing = state.things[state.at]
		local field = entry.fields[thing]
		z.fields[thing], z.fieldQuest[thing], z.fieldWord[thing] = field, quest, entry.word[thing]
		local key, height = next(field, state.last)
		while key ~= nil do
			cost = cost + 1
			if height >= ZONE_LEVEL then
				local owners = z.cells[key] or {}
				z.cells[key] = owners
				owners[quest] = true
				if height > (z.union[key] or 0) then z.union[key] = height end
			end
			state.last = key
			if cost >= ZONE_SHAPE.merge then
				table.insert(Z.queue, 1, function() return Z.Merge(z, quest, entry, state) end)
				return cost
			end
			key, height = next(field, key)
		end
		state.at, state.last = state.at + 1, nil
	end
	z.merged[quest] = true
	Z.litDirty = true
	return cost
end

-- The game's shape of a quest -------------------------------------------------------------------------------------
-- The key of a quest's shape: the map, the quest, how far its objectives are, the grid and the region.
function Z.GameKey(map, quest, progress, wide, tall, region)
	return table.concat({ tostring(map), quest, progress or "", wide, tall, region and table.concat(region, ",") or "" }, ":")
end

-- The shape taken by hand (QuestShapes.lua: polygons in percents of the map), filled on the grid: { field, cells }.
function Z.HandField(polys, wide, tall)
	local inside, count = {}, 0
	for _, poly in ipairs(polys) do
		local points, top, bottom = {}, math.huge, -math.huge
		for at = 1, #poly - 1, 2 do
			local x, y = poly[at] / 100 * wide, poly[at + 1] / 100 * tall
			points[#points + 1] = { x, y }
			top, bottom = math.min(top, y), math.max(bottom, y)
		end
		for y = math.max(0, math.floor(top)), math.min(tall - 1, math.ceil(bottom)) do
			local crossings, centre = {}, y + 0.5
			for at = 1, #points do
				local a, b = points[at], points[at % #points + 1]
				if (a[2] <= centre) ~= (b[2] <= centre) then crossings[#crossings + 1] = a[1] + (centre - a[2]) / (b[2] - a[2]) * (b[1] - a[1]) end
			end
			table.sort(crossings)
			for at = 1, #crossings - 1, 2 do
				for x = math.max(0, math.ceil(crossings[at] - 0.5)), math.min(wide - 1, math.floor(crossings[at + 1] - 0.5)) do
					local key = y * wide + x
					if not inside[key] then
						inside[key] = true
						count = count + 1
					end
				end
			end
		end
	end
	return Z.ShapeField({ inside = inside, wide = wide, tall = tall }), count, inside
end

function Z.Hand(game, quest)
	local list = ns.QuestShapes and ns.QuestShapes[game.map]
	return list and list[quest] or nil
end

-- A quest whose shape is known at once: kept in this session, taken by hand, or kept from an earlier one.
function Z.Sure(game, quest)
	if game.far or Z.shapes[game.key] or Z.Hand(game, quest) then return true end
	local store = Z.Kept(false)
	return store and store.list[game.key] ~= nil or false
end

-- The game keeps the quest areas of one map at a time, the one it is told of (its own map does so each time it shows another):
-- told of ours before a quest is drawn, and given back the one it had once the work is done.
function Z.TellMap(map)
	local log = C_QuestLog
	if not (log and log.SetMapForQuestPOIs and log.GetMapForQuestPOIs) then return end
	local now = Clean((Safe(log.GetMapForQuestPOIs)))
	if now == map then return end
	if Z.mapBefore == nil then Z.mapBefore = now or false end
	Safe(log.SetMapForQuestPOIs, map)
end
function Z.GiveMapBack()
	local before = Z.mapBefore
	Z.mapBefore = nil
	if before and before ~= 0 then Safe(C_QuestLog.SetMapForQuestPOIs, before) end
end

-- The game is only asked, never shown: one QuestPOIFrame of ours, dressed as the game's own (its textures) and drawn by it, unseen
-- only by its opacity (a hundredth); a quest at a time is drawn on it, then the grid's cells are asked (the game's answer for a
-- point is the quest's id when the point is in its area). The zone is drawn by us from what the game said.
function Z.MakeBlob(parent, fill, edge, scalar)
	local ok, made = pcall(CreateFrame, "QuestPOIFrame", nil, parent)
	if not (ok and made and made.DrawBlob) then return false end
	made:EnableMouse(false)
	Safe(made.SetFillTexture, made, "Interface\\WorldMap\\UI-QuestBlob-Inside")
	Safe(made.SetBorderTexture, made, "Interface\\WorldMap\\UI-QuestBlob-Outside")
	Safe(made.SetFillAlpha, made, fill)
	Safe(made.SetBorderAlpha, made, edge)
	Safe(made.SetBorderScalar, made, scalar)
	return made
end

-- (on the atlas' window, of a fixed size whatever the zoom)
function Z.ShapeFrame()
	-- (the atlas' window while it is open; UIParent when it is closed and the game is asked ahead of time)
	local window = ns.AtlasFrame and ns.AtlasFrame()
	local parent = window and window:IsShown() and window or UIParent
	if Z.frame == nil then
		local made = Z.MakeBlob(parent, 85, 215, 1.5)
		if made and made.UpdateMouseOverTooltip then
			made:SetSize(ZONE_SHAPE.frame, ZONE_SHAPE.frame)
			made:SetPoint("CENTER", parent, "CENTER")
			made:SetAlpha(0.01)
			made:Show()
			Z.frame, Z.frameParent = made, parent
		else
			Z.frame = false
		end
	elseif Z.frame and Z.frameParent ~= parent then
		Z.frameParent = parent
		Z.frame:SetParent(parent)
		Z.frame:ClearAllPoints()
		Z.frame:SetPoint("CENTER", parent, "CENTER")
	end
	return Z.frame or nil
end

-- What the frame is (the dump): its size, scale, opacity, whether it is seen by the game.
function Z.FrameInfo()
	local frame = Z.frame
	if not frame then return "none" end
	local function Say(fn) return tostring(Clean((Safe(fn, frame)))) end
	return ("%sx%s@%s a=%s vis=%s"):format(Say(frame.GetWidth), Say(frame.GetHeight), Say(frame.GetEffectiveScale), Say(frame.GetAlpha), Say(frame.IsVisible))
end

-- What the game answers at one point (raw: its type and value, cleaned), the quest drawn first.
function Z.Probe(map, quest, x, y)
	local frame = Z.ShapeFrame()
	if not frame then return "noframe" end
	Z.frameOwner = nil
	Safe(frame.SetMapID, frame, map)
	Safe(frame.DrawNone, frame)
	Safe(frame.DrawBlob, frame, quest, true)
	local out = {}
	for at = 1, 2 do
		local value = Clean((Safe(frame.UpdateMouseOverTooltip, frame, x, y)))
		out[at] = type(value) .. ":" .. tostring(value)
	end
	return table.concat(out, ",")
end

-- The shapes found are kept from a session to the next (account-wide, by map, quest and progress): the cells of a shape as runs
-- (start, length, start, length...) along the grid's rows; a bounded number; all forgotten when the client's version changes.
function Z.Build()
	local info = _G.GetBuildInfo
	return info and table.concat({ tostring((select(1, info()))), tostring((select(2, info()))) }, ".") or "0"
end

function Z.Kept(create)
	if type(WandererMapsAccountDB) ~= "table" then
		if not create then return nil end
		WandererMapsAccountDB = {}
	end
	local store = WandererMapsAccountDB.shapes
	-- (the format number: what an earlier version kept, shapes taken for a map that were of another, is all forgotten)
	if type(store) ~= "table" or store.format ~= ZONE_SHAPE.format or store.build ~= Z.Build() or type(store.list) ~= "table" or type(store.order) ~= "table" then
		if not create then return nil end
		store = { format = ZONE_SHAPE.format, build = Z.Build(), list = {}, order = {} }
		WandererMapsAccountDB.shapes = store
	end
	return store
end

function Z.Store(key, inside)
	local store = Z.Kept(true)
	local keys = {}
	for cell in pairs(inside) do keys[#keys + 1] = cell end
	table.sort(keys)
	local runs, from, length = {}, nil, 0
	for _, cell in ipairs(keys) do
		if from and cell == from + length then
			length = length + 1
		else
			if from then runs[#runs + 1], runs[#runs + 2] = from, length end
			from, length = cell, 1
		end
	end
	if from then runs[#runs + 1], runs[#runs + 2] = from, length end
	if store.list[key] then
		for at, old in ipairs(store.order) do
			if old == key then table.remove(store.order, at) break end
		end
	end
	store.list[key] = runs
	store.order[#store.order + 1] = key
	while #store.order > ZONE_SHAPE.stored do store.list[table.remove(store.order, 1)] = nil end
end

-- The cells kept for a shape, or nil.
function Z.Stored(key)
	local store = Z.Kept(false)
	local runs = store and store.list[key]
	if type(runs) ~= "table" then return nil end
	local inside, count = {}, 0
	for at = 1, #runs - 1, 2 do
		local from, length = tonumber(runs[at]), tonumber(runs[at + 1])
		if not (from and length) then return nil end
		for cell = from, from + length - 1 do inside[cell] = true end
		count = count + length
	end
	return count > 0 and inside or nil, count
end

function Z.KeepShape(key, verdict)
	-- (no shape found is never kept: the game may only not have been ready; it is asked again at the next opening)
	if not verdict.field then verdict.none, Z.unsure = true, true end
	if verdict.advance then
		Z.stats.advanced = Z.stats.advanced + 1
		if verdict.field then Z.stats.advanceFound = Z.stats.advanceFound + 1 end
	end
	if Z.shapeCount >= ZONE_SHAPE.kept then Z.shapes, Z.shapeCount = {}, 0 end
	Z.shapes[key], Z.shapeCount = verdict, Z.shapeCount + 1
	Z.stats.sampled = Z.stats.sampled + 1
end

-- The work of one quest: { quest, map, wide, tall, key, ... } (nothing is asked until its first step). `waits`: for each look,
-- the frames the game is given after the quest is drawn (the shape may be there only a frame later, or many).
function Z.ShapeJob(quest, game, wide, tall, waits, round)
	local frame = Z.ShapeFrame()
	local prior = game.prior
	local job = { quest = quest, key = game.key, map = game.map or ns.AtlasMap(), advance = game.advance, cap = game.advance and 1 or nil,
		wide = wide, tall = tall, frame = frame, phase = "draw", attempt = 1, waits = waits,
		round = round or 0, x0 = 0, x1 = wide - 1, y0 = 0, y1 = tall - 1, px = game.x * wide, py = game.y * tall, spent = 0, samples = 0, ms = 0, draws = 0,
		passes = prior and prior.passes or 0, asked = prior and prior.samples or 0, seen = {}, inside = {}, count = 0, gx = game.x, gy = game.y, raw = {} }
	local region = game.region
	if region then
		job.x0, job.x1 = math.max(0, math.ceil(region[1] * wide)), math.min(wide - 1, math.floor(region[2] * wide) - 1)
		job.y0, job.y1 = math.max(0, math.ceil(region[3] * tall)), math.min(tall - 1, math.floor(region[4] * tall) - 1)
	end
	job.nw, job.nh = math.ceil(wide / ZONE_SHAPE.coarse) + 1, math.ceil(tall / ZONE_SHAPE.coarse) + 1
	if not frame or job.x1 < job.x0 or job.y1 < job.y0 then
		Z.KeepShape(job.key, { cells = 0, tries = 0, samples = 0, passes = 0, ms = 0, why = not frame and "frame" or "region", frame = Z.FrameInfo() })
		job.finished = true
	end
	return job
end

function Z.ShapeCell(job, x, y)
	local key = y * job.wide + x
	local seen = job.seen[key]
	if seen == nil then
		local frame = job.frame
		seen = Clean((Safe(frame.UpdateMouseOverTooltip, frame, (x + 0.5) / job.wide, (y + 0.5) / job.tall))) == job.quest
		job.seen[key] = seen
		job.samples, job.asked, job.spent = job.samples + 1, job.asked + 1, job.spent + ZONE_SHAPE.cost
		if seen then
			job.inside[key] = true
			job.count = job.count + 1
		end
	end
	return seen
end

function Z.ShapeAllowed(job, x, y) return x >= job.x0 and x <= job.x1 and y >= job.y0 and y <= job.y1 end

-- Where a coarse node lies (the lattice is moved a little at each look, so that a thin area is not missed twice).
function Z.NodeAt(job, i, j)
	return i * ZONE_SHAPE.coarse + job.ox - ZONE_SHAPE.coarse, j * ZONE_SHAPE.coarse + job.oy - ZONE_SHAPE.coarse
end

function Z.ShapeNode(job, i, j)
	local x, y = Z.NodeAt(job, i, j)
	return x >= 0 and y >= 0 and x < job.wide and y < job.tall and job.seen[y * job.wide + x] == true
end

-- The answer kept: the cells, smoothed (a 1-2-1 kernel each way) so that the outline is a curve and not a stair; the field's
-- height is scaled so that ZONE_LEVEL is where the smoothed value is a half: the outline lies on the cells' edge, not outside.
function Z.ShapeField(job)
	local field, sums, wide, tall = {}, {}, job.wide, job.tall
	for key in pairs(job.inside) do
		local x, y = key % wide, math.floor(key / wide)
		for dy = -1, 1 do
			for dx = -1, 1 do
				local nx, ny = x + dx, y + dy
				if nx >= 0 and nx < wide and ny >= 0 and ny < tall then
					local at = ny * wide + nx
					sums[at] = (sums[at] or 0) + (dx == 0 and 2 or 1) * (dy == 0 and 2 or 1) / 16
				end
			end
		end
	end
	for at, sum in pairs(sums) do field[at] = math.min(1, sum * 2 * ZONE_LEVEL) end
	return field
end

-- One step of a quest's work. A look: the quest is drawn, the game is given its frames, then the cells near the quest's point,
-- then the whole map on a coarse lattice, then every cell round the edges found (a chunk of cells a step). Nothing found: the
-- next look, the lattice moved; the last look without anything: the game has no shape for it (now).
function Z.ShapeRun(job)
	local clock = _G.debugprofilestop
	local started = clock and clock()
	local step = ZONE_SHAPE.coarse
	local before = job.spent
	local limit = before + (job.advance and 50 or ZONE_SHAPE.chunk) * ZONE_SHAPE.cost
	local hold
	local function Over() return job.cap and clock and clock() - started > job.cap end
	-- (the frame drawn for another since: drawn again for this one)
	if Z.frameOwner ~= job and job.phase ~= "draw" and not job.finished then job.phase = "draw" end
	while not job.finished and job.spent < limit and not hold and not Over() do
		local phase, frame = job.phase, job.frame
		if phase == "draw" then
			job.ox, job.oy = (job.attempt + job.round) % step, ((job.attempt + job.round) * 3) % step
			-- (the map first, nothing drawn, a frame given for it to take: then the check that it did, before the quest is drawn)
			Z.TellMap(job.map)
			Safe(frame.SetMapID, frame, job.map)
			Safe(frame.DrawNone, frame)
			Z.frameOwner = job
			job.seen, job.inside, job.count, job.at = {}, {}, 0, 0
			job.phase = "clear"
			job.waitUntil = Z.tick + 1
			hold = true
		elseif phase == "clear" then
			local mapped = Clean(Safe(frame.GetMapID, frame))
			local value = Clean((Safe(frame.UpdateMouseOverTooltip, frame, job.gx, job.gy)))
			if (type(mapped) == "number" and mapped ~= job.map) or value == job.quest then
				job.phase = "retry" -- (the map not taken yet, or the frame still holds a quest of before: this look is thrown away)
			else
				-- (the game's own log may have told it of another map meanwhile)
				Z.TellMap(job.map)
				Safe(frame.DrawBlob, frame, job.quest, true)
				job.draws = job.draws + 1
				job.phase = "near"
				-- (never asked in the frame it was drawn in: at least one, then more at each look)
				job.waitUntil = Z.tick + (job.waits[job.attempt] or 1)
				hold = true
			end
		elseif phase == "near" then
			local mapped = Clean(Safe(frame.GetMapID, frame))
			if type(mapped) == "number" and mapped ~= job.map then
				job.phase = "retry"
				break
			end
			-- (what the game answers right at the quest's point, raw: for the dump)
			local value = Clean((Safe(frame.UpdateMouseOverTooltip, frame, job.gx, job.gy)))
			job.raw[#job.raw + 1] = type(value) .. ":" .. tostring(value)
			local reach = job.advance and 4 or ZONE_SHAPE.near
			for y = math.max(job.y0, math.floor(job.py - reach)), math.min(job.y1, math.ceil(job.py + reach)) do
				for x = math.max(job.x0, math.floor(job.px - reach)), math.min(job.x1, math.ceil(job.px + reach)) do
					if (x - job.px) ^ 2 + (y - job.py) ^ 2 <= reach * reach then Z.ShapeCell(job, x, y) end
				end
			end
			job.phase = "coarse"
		elseif phase == "coarse" then
			-- (the whole map at each look: the area may lie far from the quest's point)
			local total = job.nw * job.nh
			while job.at < total and job.spent < limit and not Over() do
				local i, j = job.at % job.nw, math.floor(job.at / job.nw)
				job.at = job.at + 1
				local x, y = Z.NodeAt(job, i, j)
				if Z.ShapeAllowed(job, x, y) then Z.ShapeCell(job, x, y) end
			end
			if job.at >= total then
				-- (a pass is kept only if the frame was still on this map at its end)
				local mapped = Clean(Safe(frame.GetMapID, frame))
				if type(mapped) == "number" and mapped ~= job.map then
					job.inside, job.count = {}, 0
					job.phase = "retry"
				else
					job.passes = job.passes + 1
					job.phase, job.at = job.count == 0 and "retry" or "refine", 0
				end
			end
		elseif phase == "refine" then
			-- (a block of cells between four nodes: the same answer at its four corners, the same for all its cells; else each is asked)
			local total = job.nw * job.nh
			while job.at < total and job.spent < limit and not Over() do
				local i, j = job.at % job.nw, math.floor(job.at / job.nw)
				job.at = job.at + 1
				local a, b, c, d = Z.ShapeNode(job, i, j), Z.ShapeNode(job, i + 1, j), Z.ShapeNode(job, i, j + 1), Z.ShapeNode(job, i + 1, j + 1)
				local sure = a == b and b == c and c == d
				if not sure or a then
					local bx, by = Z.NodeAt(job, i, j)
					for y = math.max(job.y0, by), math.min(job.y1, job.tall - 1, by + step - 1) do
						for x = math.max(job.x0, bx), math.min(job.x1, job.wide - 1, bx + step - 1) do
							if not sure then
								Z.ShapeCell(job, x, y)
							elseif not job.inside[y * job.wide + x] then
								job.inside[y * job.wide + x] = true
								job.count = job.count + 1
								job.spent = job.spent + 1
							end
						end
					end
				end
			end
			if job.at >= total then job.phase = "smooth" end
		elseif phase == "smooth" then
			job.spent = job.spent + job.count * 2
			job.field = Z.ShapeField(job)
			job.finished = true
		else -- retry
			if job.attempt >= #job.waits then
				job.finished = true
			else
				job.attempt, job.phase = job.attempt + 1, "draw"
			end
		end
	end
	if clock then job.ms = job.ms + clock() - started end
	if job.finished then
		Z.stats.samples, Z.stats.sampleMs = Z.stats.samples + job.samples, Z.stats.sampleMs + job.ms
		Z.KeepShape(job.key, { field = job.field, cells = job.field and job.count or 0, tries = job.attempt, draws = job.draws, samples = job.asked,
			passes = job.passes, ms = job.ms, raw = table.concat(job.raw, ",", 1, math.min(#job.raw, 4)), frame = Z.FrameInfo(),
			advance = job.advance })
		if job.field then Z.Store(job.key, job.inside) end
	end
	-- (a wait: the work goes on in a later frame, the others of this one are not held)
	if hold then Z.hold = true end
	return job.spent - before
end

-- The grid a zone's map is drawn on (the same as the atlas' own for it).
function Z.GridOf(map)
	local layers = C_Map and Safe(C_Map.GetMapArtLayers, map)
	local layer = type(layers) == "table" and layers[1]
	local wide, tall = layer and Clean(layer.layerWidth), layer and Clean(layer.layerHeight)
	if wide and tall and wide > 0 then return GRID_WIDE, math.max(1, math.floor(GRID_WIDE * tall / wide + 0.5)) end
end

-- A continent is never asked (the game draws no quest areas on it and the frame would keep the map it had before: the shape of a
-- zone would come back as the continent's). The shape of the zone's map, if it is known, is carried over the zone's rectangle on
-- the continent, so it can never lie outside the region: { field, cells } or nil.
function Z.Project(quest, game, wide, tall)
	local region = game.region
	local zone = region and region.zone
	local zoneWide, zoneTall
	if zone then zoneWide, zoneTall = Z.GridOf(zone) end
	if not zoneWide then return nil end
	local zoneGame = { map = zone }
	local field = Z.Hand(zoneGame, quest) and Z.HandField(Z.Hand(zoneGame, quest), zoneWide, zoneTall)
	if not field then
		local verdict = Z.shapes[Z.GameKey(zone, quest, game.progress, zoneWide, zoneTall, nil)]
		field = verdict and verdict.field
		if not field then
			local inside = Z.Stored(Z.GameKey(zone, quest, game.progress, zoneWide, zoneTall, nil))
			field = inside and Z.ShapeField({ inside = inside, wide = zoneWide, tall = zoneTall })
		end
	end
	if not field then return nil end
	local inside, count = {}, 0
	local x0, x1, y0, y1 = region[1], region[2], region[3], region[4]
	for y = math.max(0, math.ceil(y0 * tall)), math.min(tall - 1, math.floor(y1 * tall) - 1) do
		local zy = math.floor(((y + 0.5) / tall - y0) / (y1 - y0) * zoneTall)
		for x = math.max(0, math.ceil(x0 * wide)), math.min(wide - 1, math.floor(x1 * wide) - 1) do
			local zx = math.floor(((x + 0.5) / wide - x0) / (x1 - x0) * zoneWide)
			if zx >= 0 and zx < zoneWide and zy >= 0 and zy < zoneTall and (field[zy * zoneWide + zx] or 0) >= ZONE_LEVEL then
				inside[y * wide + x] = true
				count = count + 1
			end
		end
	end
	if count == 0 then return nil end
	return Z.ShapeField({ inside = inside, wide = wide, tall = tall }), count
end

-- The queue's step of a quest: its work goes on, a step at a time, until done (nothing when its answer is known: kept in this
-- session, or from an earlier one).
function Z.ShapeWork(quest, game, wide, tall, waits, round)
	local job
	local function Step()
		if Z.shapes[game.key] then return 0 end
		if not job and game.far then
			local field, cells = Z.Project(quest, game, wide, tall)
			Z.KeepShape(game.key, { field = field, cells = cells or 0, tries = 0, samples = 0, passes = 0, ms = 0, projected = true, why = "continent" })
			return cells or 1
		end
		if not job then
			local polys = Z.Hand(game, quest)
			if polys then
				local field, cells = Z.HandField(polys, wide, tall)
				Z.KeepShape(game.key, { field = field, cells = cells, tries = 0, samples = 0, passes = 0, ms = 0, hand = true })
				return cells
			end
			local inside, count = Z.Stored(game.key)
			if inside then
				local field = Z.ShapeField({ inside = inside, wide = wide, tall = tall })
				Z.KeepShape(game.key, { field = field, cells = count, tries = 0, samples = 0, passes = 0, ms = 0, kept = true })
				return count
			end
			job = Z.ShapeJob(quest, game, wide, tall, waits, round)
		end
		if job.finished then return 0 end
		-- (a look waits a few frames of the atlas: the others of this frame are not held)
		if job.waitUntil and Z.tick < job.waitUntil and not Z.flushing then
			Z.hold = true
			table.insert(Z.queue, 1, Step)
			return 0
		end
		-- (a frame asks a few hundred cells at most: the game's answer costs a few microseconds each)
		if Z.framed >= (Z.cap or ZONE_SHAPE.frameMost) and not Z.flushing then
			Z.hold = true
			table.insert(Z.queue, 1, Step)
			return 0
		end
		local asked = job.samples
		local cost = Z.ShapeRun(job)
		Z.framed = Z.framed + job.samples - asked
		if not job.finished then table.insert(Z.queue, 1, Step) end
		return cost
	end
	return Step
end

-- No shape found is asked again: at each opening.
function Z.Forget()
	if not Z.unsure then return false end
	Z.unsure = nil
	for key, verdict in pairs(Z.shapes) do
		if verdict.none then Z.shapes[key] = nil end
	end
	Z.unions, Z.unionCount, Z.current = {}, 0, nil
	return true
end

function ns.AtlasZonesOpened()
	Z.openedAt, Z.firstDraw, Z.lastDraw = _G.GetTime and _G.GetTime() or 0, nil, nil
	Z.Forget()
	Z.againMap, Z.again = nil, 0
end

-- The game says its quest areas are in (they come from the server, after a map is told): what stayed without a zone is asked
-- again, a bounded number of times for a map (our own telling may bring this word too).
function Z.AreasIn()
	local map = ns.AtlasMap()
	if Z.againMap ~= map then Z.againMap, Z.again = map, 0 end
	if Z.again >= ZONE_SHAPE.again or not Z.Forget() then return false end
	Z.again = Z.again + 1
	return true
end

-- What the game's shapes came to on this map, kept as small lines of text (the last five maps), written by itself: where each
-- quest's zone comes from, the cells, the looks and the whole-map passes, the points asked, the milliseconds, the game's raw answer
-- at the quest's point, the frame.
function Z.Log(z)
	local lines = {}
	for id, info in pairs(z.quests) do
		local from = info.source
		if from then
			lines[#lines + 1] = ("%s %s cells=%d tries=%d passes=%d asked=%d ms=%.1f raw=%s frame=%s%s"):format(tostring(id), from.from, from.cells or 0, from.tries or 0,
				from.passes or 0, from.asked or 0, from.ms or 0, tostring(from.raw), tostring(from.frame), from.why and (" why=" .. from.why) or "")
		end
	end
	if not lines[1] then return end
	table.sort(lines)
	local db = ns.DB()
	db.atlasShapes = type(db.atlasShapes) == "table" and db.atlasShapes or {}
	local kept = db.atlasShapes
	local sig = tostring(z.signature):sub(1, 60) .. "#" .. #lines .. "#" .. (table.concat(lines, ";"):gsub("ms=[%d%.]+", ""))
	for at = #kept, 1, -1 do
		if kept[at].sig == sig then
			kept[at].first, kept[at].last = Z.firstDraw, Z.lastDraw
			return
		end
		if kept[at].map == ns.AtlasMap() then table.remove(kept, at) end
	end
	kept[#kept + 1] = { map = ns.AtlasMap(), time = time and time() or 0, sig = sig, lines = lines, first = Z.firstDraw, last = Z.lastDraw }
	while #kept > 5 do table.remove(kept, 1) end
end

-- The quests' places by quest, then the work. What is known at once (kept shapes, shapes taken by hand, our data, a kept "no zone")
-- is joined and drawn first, in the first frames; a quest the game must still be asked for joins the surface when its answer is
-- in (the surface is drawn again beside the one shown, and swapped in whole: nothing blinks or goes). `game`: { quest -> { x, y,
-- region, progress } } the quests of this map the game may have a shape of.
function ns.AtlasReadZones(marks, game)
	local mapWide, mapTall = ns.AtlasMapSize()
	if not mapWide then return end
	local wide, tall = GRID_WIDE, math.max(1, math.floor(GRID_WIDE * mapTall / mapWide + 0.5))
	local map = ns.AtlasMap()
	local order, group = {}, {}
	for _, mark in ipairs(marks) do
		if mark.kind ~= "turnin" then
			local made = group[mark.quest]
			if not made then
				made = { marks = {}, words = {} }
				group[mark.quest] = made
				order[#order + 1] = mark.quest
				local own = game and game[mark.quest]
				if own then
					made.game = { x = own.x, y = own.y, region = own.region, map = map, far = own.far, progress = own.progress, key = Z.GameKey(map, mark.quest, own.progress, wide, tall, own.region) }
				end
			end
			made.marks[#made.marks + 1] = mark
			made.words[#made.words + 1] = mark.quest .. "," .. mark.x .. "," .. mark.y .. "," .. tostring(mark.words) .. "," .. tostring(mark.partial)
				.. (mark.region and "," .. table.concat(mark.region, ",") or "")
		end
	end
	if not order[1] then return end
	local first = PinnedQuest()
	if chosen and chosen.kind == "quest" then first = chosen.quest end
	table.sort(order, function(a, b)
		if (a == first) ~= (b == first) then return a == first end
		return tostring(a) < tostring(b)
	end)
	local words = { mapWide, mapTall }
	for _, quest in ipairs(order) do
		local made = group[quest]
		made.sig = mapWide .. "x" .. mapTall .. ":" .. table.concat(made.words, ";") .. (made.game and ("#" .. made.game.key) or "")
		words[#words + 1] = made.sig
	end
	local signature = table.concat(words, "#")
	local current = Z.current
	if current and current.signature == signature then
		zones = current
		if current.ready and Z.drawn ~= current and not Z.queue[1] then Z.DrawSteps(current) end
		return
	end
	local isHabitat = marks[1] and marks[1].quest == "habitat"
	-- (another map, or a habitat in place of quests: what is shown is not this one's, it goes; the same map again: it stays until the new one is there)
	if Z.drawn and (Z.drawn.map ~= map or Z.drawn.habitat ~= (isHabitat or nil)) then Z.ClearActive() end
	local kept = Z.unions[signature]
	if kept then
		local fresh = Z.drawn == nil
		zones, Z.current, Z.queue = kept, kept, {}
		if Z.drawn ~= kept then Z.DrawSteps(kept) end
		if fresh then Z.DrawNow(kept) end
		return
	end
	local z = { wide = wide, tall = tall, cells = {}, union = {}, quests = {}, fields = {}, fieldQuest = {}, fieldWord = {}, merged = {},
		signature = signature, habitat = isHabitat or nil, map = map, old = {} }
	Z.queue = {}
	local function Keep(entry, key)
		entry.places = nil
		Z.stats.computed = Z.stats.computed + 1
		if Z.entryCount >= 150 then Z.entries, Z.entryCount = {}, 0 end
		Z.entries[key], Z.entryCount = entry, Z.entryCount + 1
	end
	local known, pending = {}, {}
	for _, quest in ipairs(order) do
		local made = group[quest]
		local key = made.sig
		local entry = Z.entries[key]
		if entry then
			Z.stats.reused = Z.stats.reused + 1
			known[#known + 1] = function() return Z.Merge(z, quest, entry) end
		else
			entry = { info = { title = made.marks[1].title, words = {}, said = {} }, fields = {}, word = {}, places = {} }
			for _, mark in ipairs(made.marks) do
				if mark.partial then entry.info.partial = true end
				local word = mark.words or mark.name
				if word and not entry.info.said[word] and #entry.info.words < 3 then
					entry.info.said[word] = true
					entry.info.words[#entry.info.words + 1] = word
				end
				-- (one field for each thing asked: its own zone)
				local thing = tostring(quest) .. "|" .. tostring(mark.unit or mark.name or word or "")
				entry.word[thing] = entry.word[thing] or word
				entry.places[thing] = entry.places[thing] or {}
				table.insert(entry.places[thing], { mark.x * wide, mark.y * tall })
				entry.places[thing].region = mark.region
			end
			-- (the data's way: a zone around the packs of each thing asked)
			local steps = {}
			for thing, places in pairs(entry.places) do
				steps[#steps + 1] = function()
					local field = {}
					entry.fields[thing] = field
					return isHabitat and Z.Hills(field, wide, tall, places) or ns.AtlasStampZones(field, wide, tall, places)
				end
			end
			steps[#steps + 1] = function()
				Keep(entry, key)
				return Z.Merge(z, quest, entry)
			end
			local gamed = made.game
			if gamed then
				local sure = Z.Sure(gamed, quest)
				local list = sure and known or pending
				local thing = tostring(quest) .. "|game"
				-- (the shape of this quest before its progress changed stays shown until the new one is there)
				local last = not sure and Z.last[map .. ":" .. quest]
				if last then
					known[#known + 1] = function()
						z.old[quest] = true
						return Z.Merge(z, quest, { info = entry.info, fields = { [thing] = last }, word = {}, shape = true })
					end
				end
				list[#list + 1] = Z.ShapeWork(quest, gamed, wide, tall, { 1, 3 }, 0)
				list[#list + 1] = function()
					local verdict = Z.shapes[gamed.key]
					-- (the surface is drawn again when this one is in, once what it joins is: this step goes first in the queue, the joining before it)
					if z.ready then table.insert(Z.queue, 1, function() Z.DrawSteps(z) return 0 end) end
					local redone = 0
					if z.old[quest] then
						z.old[quest], z.fields[thing], z.fieldQuest[thing] = nil, nil, nil
						redone = Z.Rebuild(z)
					end
					if verdict and verdict.field then
						entry.fields, entry.word, entry.shape = { [thing] = verdict.field }, { [thing] = entry.info.words[1] }, true
						entry.info.source = { from = verdict.projected and "projeté" or verdict.hand and "relevé" or verdict.kept and "jeu (gardé)" or verdict.advance and "jeu (avance)" or "jeu", cells = verdict.cells,
							ms = verdict.ms, tries = verdict.tries, passes = verdict.passes, asked = verdict.samples, raw = verdict.raw, frame = verdict.frame }
						Keep(entry, key)
						if Z.lastCount >= 100 then Z.last, Z.lastCount = {}, 0 end
						Z.last[map .. ":" .. quest], Z.lastCount = verdict.field, Z.lastCount + 1
						return redone + Z.Merge(z, quest, entry)
					end
					-- (no shape from the game, which places the quest here: it has no area, its mark alone; our data would draw one the
					-- game's map does not have, elsewhere at times. They only stand in when the game cannot be asked at all; a silence is
					-- asked again at the next opening)
					local data = false
					if verdict and verdict.why == "frame" then
						for _, mark in ipairs(made.marks) do data = data or mark.kind ~= "area" end
					end
					entry.info.source = { from = (data and "donnees" or "muette"), cells = 0, ms = verdict and verdict.ms or 0,
						tries = verdict and verdict.tries or 0, passes = verdict and verdict.passes, asked = verdict and verdict.samples, raw = verdict and verdict.raw,
						frame = verdict and verdict.frame, why = verdict and verdict.why }
					if not data then
						z.quests[quest] = entry.info
						return 1 + redone
					end
					for at = #steps, 1, -1 do table.insert(Z.queue, 1, steps[at]) end
					return 1 + redone
				end
			else
				for _, step in ipairs(steps) do known[#known + 1] = step end
			end
		end
	end
	for _, step in ipairs(known) do table.insert(Z.queue, step) end
	table.insert(Z.queue, function()
		z.ready = true
		Z.DrawSteps(z)
		return 1
	end)
	for _, step in ipairs(pending) do table.insert(Z.queue, step) end
	table.insert(Z.queue, function()
		if Z.unionCount >= 6 then Z.unions, Z.unionCount = {}, 0 end
		Z.unions[signature], Z.unionCount = z, Z.unionCount + 1
		return 1
	end)
	local fresh = Z.drawn == nil
	zones, Z.current = z, z
	if fresh then Z.DrawNow(z) end
end

-- The owners of a cell (the quests whose zone it is in).
local function ZoneOwners(x, y)
	return zones and zones.cells[math.floor(y * zones.tall) * zones.wide + math.floor(x * zones.wide)] or nil
end

-- The surface inside an outline, from the outline's own segments (so the fill is exactly what the line encloses): bands
-- a third of a cell tall, each as wide as the outline is at the band's top and at its bottom (never past the line), and
-- the neighbours of the same width one texture. The scan lines first: where each crosses the segments.
function Z.Cross(segs)
	local cross, low, high, cost = {}, math.huge, -math.huge, 0
	for _, seg in ipairs(segs) do
		local xa, ya, xb, yb = seg[1], seg[2], seg[3], seg[4]
		if ya ~= yb then
			if ya > yb then xa, ya, xb, yb = xb, yb, xa, ya end
			local first, last = math.ceil(ya * ZONE_SHAPE.bands), math.ceil(yb * ZONE_SHAPE.bands) - 1
			for line = first, last do
				local list = cross[line]
				if not list then
					list = {}
					cross[line] = list
				end
				list[#list + 1] = xa + (xb - xa) * (line / ZONE_SHAPE.bands - ya) / (yb - ya)
				cost = cost + 1
			end
			if last >= first then low, high = math.min(low, first), math.max(high, last) end
		end
	end
	for _, list in pairs(cross) do table.sort(list) end
	return cross, low, high, cost
end

-- Where two lists of spans (from, to, from, to...) overlap.
function Z.Meet(a, b)
	local out, i, j = {}, 1, 1
	while a[i + 1] and b[j + 1] do
		local from, to = math.max(a[i], b[j]), math.min(a[i + 1], b[j + 1])
		if to > from then
			out[#out + 1] = from
			out[#out + 1] = to
		end
		if a[i + 1] < b[j + 1] then i = i + 2 else j = j + 2 end
	end
	return out
end

-- The bands between the scan lines first and last + 1.
function Z.Bands(pool, z, cross, first, last, r, g, b, alpha)
	local mapWide, mapTall = ns.AtlasMapSize()
	local cellWide, cellTall = mapWide / z.wide, mapTall / z.tall
	local open, cost = {}, 0
	local function Emit(run)
		local strip = pool:Acquire()
		strip:SetColorTexture(r, g, b, alpha)
		if strip.SetSnapToPixelGrid then
			strip:SetSnapToPixelGrid(false)
			strip:SetTexelSnappingBias(0)
		end
		strip:ClearAllPoints()
		strip:SetSize((run.to - run.from) * cellWide, (run.bottom - run.top) / ZONE_SHAPE.bands * cellTall)
		strip:SetPoint("TOPLEFT", ui.world, "TOPLEFT", run.from * cellWide, -run.top / ZONE_SHAPE.bands * cellTall)
		strip:Show()
	end
	for band = first, last do
		local spans = Z.Meet(cross[band] or {}, cross[band + 1] or {})
		local now = {}
		for at = 1, #spans - 1, 2 do
			local key = ("%.4f:%.4f"):format(spans[at], spans[at + 1])
			local run = open[key]
			if run then
				run.bottom = band + 1
			else
				run = { from = spans[at], to = spans[at + 1], top = band, bottom = band + 1 }
			end
			now[key] = run
		end
		for key, run in pairs(open) do
			if not now[key] then Emit(run) end
		end
		open = now
		cost = cost + z.wide / 12 + #spans
	end
	for _, run in pairs(open) do Emit(run) end
	return cost
end

-- The outline where a height crosses the level, between the grid's points (rows y0 to y1, `size` cells between two
-- points): a light line over a dark one, kept thin on the screen by AtlasRescaleZones. Returns how many lines are used
-- now, and the work; the segments go to `segs` (the fill's).
function Z.Outline(z, Height, layer, lines, used, y0, y1, color, alpha, width, size, segs)
	local mapWide, mapTall = ns.AtlasMapSize()
	local cellWide, cellTall = mapWide / z.wide, mapTall / z.tall
	local step = size or LINE_STEP
	local scale = ns.AtlasScale()
	local function Cross(from, to) return (ZONE_LEVEL - from) / (to - from) end
	local cost = 0
	for y = y0, y1, step do
		for x = -step, z.wide, step do
			cost = cost + 1
			local a, b, c, d = Height(x, y), Height(x + step, y), Height(x + step, y + step), Height(x, y + step)
			local case = (a >= ZONE_LEVEL and 1 or 0) + (b >= ZONE_LEVEL and 2 or 0) + (c >= ZONE_LEVEL and 4 or 0) + (d >= ZONE_LEVEL and 8 or 0)
			local pairsHere = CONTOURS[case]
			if pairsHere then
				local sides = {
					L = { x, y + step * Cross(a, d) }, T = { x + step * Cross(a, b), y },
					R = { x + step, y + step * Cross(b, c) }, B = { x + step * Cross(d, c), y + step },
				}
				for _, pair in ipairs(pairsHere) do
					used = used + 1
					local line = lines[used]
					if not line then
						line = layer:CreateLine(nil, "ARTWORK", nil, 3)
						lines[used] = line
						-- (a dark line under the light one, so the outline reads on a pale ground as well as a dark one)
						line.shadow = layer:CreateLine(nil, "ARTWORK", nil, 2)
					end
					local from, to = sides[pair:sub(1, 1)], sides[pair:sub(2, 2)]
					if segs then segs[#segs + 1] = { from[1] + 0.5, from[2] + 0.5, to[1] + 0.5, to[2] + 0.5 } end
					line:SetColorTexture(color[1], color[2], color[3], alpha)
					line.base = width
					line:SetThickness(width / scale)
					line:SetStartPoint("TOPLEFT", ui.world, (from[1] + 0.5) * cellWide, -(from[2] + 0.5) * cellTall)
					line:SetEndPoint("TOPLEFT", ui.world, (to[1] + 0.5) * cellWide, -(to[2] + 0.5) * cellTall)
					line:Show()
					local shadow = line.shadow
					if shadow then
						shadow:SetColorTexture(0, 0, 0, SHADOW_ALPHA * alpha)
						shadow:SetThickness((width + SHADOW_EXTRA) / scale)
						shadow:SetStartPoint("TOPLEFT", ui.world, (from[1] + 0.5) * cellWide, -(from[2] + 0.5) * cellTall)
						shadow:SetEndPoint("TOPLEFT", ui.world, (to[1] + 0.5) * cellWide, -(to[2] + 0.5) * cellTall)
						shadow:Show()
					end
				end
			end
		end
	end
	return used, cost * 2
end

function Z.HideFrom(lines, from)
	for at = from, #lines do
		lines[at]:Hide()
		if lines[at].shadow then lines[at].shadow:Hide() end
	end
end

-- The whole map's surface, drawn in slices of rows into the spare one of two sets of layers (the outline, its segments kept, then
-- the fill from them), then swapped in whole: what is shown stays as it is until the new one is complete, nothing blinks.
function Z.DrawSteps(z)
	Z.queue = Z.queue or {}
	local queue = Z.queue
	local at = 1
	local function Put(fn)
		table.insert(queue, at, fn)
		at = at + 1
	end
	local build = {}
	Z.build = build
	local function Live() return zones == z and Z.build == build end
	local isHabitat = z.habitat
	local union = z.union
	local size = z.step or LINE_STEP
	local function Height(x, y)
		if x < 0 or y < 0 or x >= z.wide or y >= z.tall then return 0 end
		return union[y * z.wide + x] or 0
	end
	local fill = isHabitat and HABITAT_COLOR or ZONE_COLOR
	local edge = isHabitat and HABITAT_EDGE or { ZONE_COLOR[1] + 0.25, ZONE_COLOR[2] + 0.25, 1 }
	local segs, set = {}, nil
	Put(function()
		if not Live() then return 0 end
		set = Z.Spare()
		set.pool:ReleaseAll()
		Z.HideFrom(set.lines, 1)
		set.layer:SetAlpha(0)
		return 1
	end)
	local used = 0
	-- (a finer outline has more points to a row and more rows: fewer rows in a slice, the same work)
	local rows = math.floor(Z.rows * (size / LINE_STEP) ^ 2)
	for y0 = -size, z.tall, rows do
		Put(function()
			if not Live() then return 0 end
			local cost
			used, cost = Z.Outline(z, Height, set.lineLayer, set.lines, used, y0, math.min(z.tall, y0 + rows - size), edge,
				isHabitat and 0.9 or LINE_ALPHA, LINE_WIDTH, size, segs)
			return cost
		end)
	end
	Put(function()
		if not Live() then return 0 end
		local cross, low, high, cost = Z.Cross(segs)
		segs = nil
		-- (the bands, in slices, right after this step)
		local pos = 1
		for first = low, high - 1, Z.rows * ZONE_SHAPE.bands do
			table.insert(Z.queue, pos, function()
				if not Live() then return 0 end
				return Z.Bands(set.pool, z, cross, first, math.min(high - 1, first + Z.rows * ZONE_SHAPE.bands - 1), fill[1], fill[2], fill[3],
					isHabitat and HABITAT_FILL or ZONE_FILL)
			end)
			pos = pos + 1
		end
		return cost
	end)
	Put(function()
		if not Live() then return 0 end
		Z.HideFrom(set.lines, used + 1)
		local old = ui.zoneActive
		Z.Activate(set)
		set.layer:SetAlpha(1)
		if old and old ~= set then
			old.pool:ReleaseAll()
			Z.HideFrom(old.lines, 1)
			old.layer:SetAlpha(0)
		end
		ui.zoneLinesUsed = used
		ns.AtlasRescaleZones(true)
		Z.drawn, Z.build = z, nil
		Z.stats.drawn = Z.stats.drawn + 1
		Z.litKey, Z.litDirty = "", true
		Z.Stamp()
		Z.Log(z)
		return 1
	end)
end

-- The two sets of layers of the surface (the one shown, the one drawn in the background).
function Z.NewSet()
	local layer = CreateFrame("Frame", nil, ui.world)
	layer:SetAllPoints(ui.world)
	local lineLayer = CreateFrame("Frame", nil, layer)
	lineLayer:SetAllPoints(layer)
	return { layer = layer, lineLayer = lineLayer, pool = CreateTexturePool(layer, "ARTWORK", 1), lines = {} }
end

function Z.Activate(set)
	ui.zoneActive = set
	ui.zoneLayer, ui.zoneLineLayer, ui.zonePool, ui.zoneLines = set.layer, set.lineLayer, set.pool, set.lines
end

function Z.Spare()
	local sets = ui.zoneSets
	return ui.zoneActive == sets[1] and sets[2] or sets[1]
end

-- What is shown goes (another map): nothing of it stays under the next.
function Z.ClearActive()
	Z.build, Z.drawn, Z.litKey = nil, nil, ""
	if not (ui and ui.zonePool) then return end
	ui.zonePool:ReleaseAll()
	Z.HideFrom(ui.zoneLines, 1)
	ui.zoneLinesUsed = 0
	if ui.litPool then
		ui.litPool:ReleaseAll()
		Z.HideFrom(ui.litLines, 1)
		ui.litLinesUsed = 0
	end
end

-- Run the queue until this surface is the one shown (what is known is drawn in the very frame of a map's change or of an opening, the
-- game's answers still to come left to the frames after).
function Z.DrawNow(z)
	local units = 0
	while Z.queue[1] and Z.drawn ~= z and units < 12 * ZONE_SHAPE.budget do
		units = units + (table.remove(Z.queue, 1)() or 0)
	end
	Z.hold = nil
end

-- When the first surface, then the last, was drawn after the atlas opened (the dump).
function Z.Stamp()
	local now = _G.GetTime and _G.GetTime() or 0
	if Z.openedAt then
		Z.firstDraw = Z.firstDraw or (now - Z.openedAt)
		Z.lastDraw = now - Z.openedAt
	end
end

-- The union of the fields again (one of them gone or changed).
function Z.Rebuild(z)
	z.cells, z.union = {}, {}
	local cost = 0
	for thing, field in pairs(z.fields) do
		local quest = z.fieldQuest[thing]
		for key, height in pairs(field) do
			cost = cost + 1
			if height >= ZONE_LEVEL then
				local owners = z.cells[key] or {}
				z.cells[key] = owners
				owners[quest] = true
				if height > (z.union[key] or 0) then z.union[key] = height end
			end
		end
	end
	return cost
end

-- The quests that stand out: the ones under the mouse (the map's zone, or a row of the list), else the one chosen or followed.
function Z.Lit()
	local set = Z.rowSet or Z.mapSet
	if set then return set end
	if chosen and chosen.kind == "quest" and chosen.quest then return { [chosen.quest] = true } end
	return {}
end

-- Their own fill (on top of the surface's, so the two make the chosen strength) and outline; the surface's outline steps back.
Z.litExtra = (ZONE_FILL_CHOSEN - ZONE_FILL) / (1 - ZONE_FILL)
function Z.DrawLit()
	Z.litDirty = false
	if not ui.litPool then return end
	local z = zones
	local set = Z.Lit()
	local ids = {}
	for id in pairs(set) do
		if z and z.merged[id] then ids[#ids + 1] = id end
	end
	table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
	local key = table.concat(ids, ",") .. "@" .. tostring(z) .. (z and z.ready and "!" or "")
	if key == Z.litKey then return end
	Z.litKey = key
	ui.litPool:ReleaseAll()
	Z.HideFrom(ui.litLines, 1)
	if not (z and ids[1]) or z.habitat then
		ui.zoneLineLayer:SetAlpha(1)
		return
	end
	local fields = {}
	local top, bottom = z.tall, 0
	for thing, quest in pairs(z.fieldQuest) do
		if set[quest] then
			fields[#fields + 1] = z.fields[thing]
			for cell, height in pairs(z.fields[thing]) do
				if height >= ZONE_LEVEL then
					local y = math.floor(cell / z.wide)
					top, bottom = math.min(top, y), math.max(bottom, y)
				end
			end
		end
	end
	if not fields[1] then return end
	local function Height(x, y)
		local best = 0
		if x < 0 or y < 0 or x >= z.wide or y >= z.tall then return 0 end
		for _, field in ipairs(fields) do
			local height = field[y * z.wide + x]
			if height and height > best then best = height end
		end
		return best
	end
	local size, segs = z.step or LINE_STEP, {}
	local used = Z.Outline(z, Height, ui.litLayer, ui.litLines, 0, top - 2 * size, bottom + size, { ZONE_COLOR[1] + 0.25, ZONE_COLOR[2] + 0.25, 1 }, 1,
		LINE_WIDTH_CHOSEN, size, segs)
	local cross, low, high = Z.Cross(segs)
	Z.Bands(ui.litPool, z, cross, low, high - 1, ZONE_COLOR[1], ZONE_COLOR[2], ZONE_COLOR[3], Z.litExtra)
	Z.HideFrom(ui.litLines, used + 1)
	ui.litLinesUsed = used
	ui.zoneLineLayer:SetAlpha(LINE_ALPHA_OTHER / LINE_ALPHA)
end

-- The mouse on a zone of the map, or on a row of a list (a quest, or nil): the quest stands out.
function Z.Hover(kind, set)
	local key = ""
	if set then
		local ids = {}
		for id in pairs(set) do if id ~= "habitat" then ids[#ids + 1] = tostring(id) end end
		table.sort(ids)
		key = table.concat(ids, ",")
		if key == "" then set = nil end
	end
	if kind == "row" then
		if Z.rowKey == key then return end
		Z.rowSet, Z.rowKey = set, key
	else
		if Z.mapKey == key then return end
		Z.mapSet, Z.mapKey = set, key
	end
	Z.DrawLit()
end

function ns.AtlasLitQuest(id)
	if ui then Z.Hover("row", id and { [id] = true } or nil) end
end

-- Each frame of the atlas: a slice of the work (a few things a frame).
function ns.AtlasZonesUpdate()
	if not ui then return end
	Z.tick, Z.framed = Z.tick + 1, 0
	if Z.queue[1] then
		local clock = _G.debugprofilestop
		local started = clock and clock()
		local units, stats = 0, Z.stats
		while Z.queue[1] and units < ZONE_SHAPE.budget and not Z.hold do
			units = units + (table.remove(Z.queue, 1)() or 0)
		end
		Z.hold = nil
		stats.frames = stats.frames + 1
		if units > stats.maxUnits then stats.maxUnits = units end
		if started then
			local took = clock() - started
			if took > stats.maxMs then stats.maxMs = took end
		end
		if Z.litDirty then Z.DrawLit() end
	end
end

function ns.AtlasDrawZones()
	if not ui then return end
	if ns.GatherAtlasDraw then ns.GatherAtlasDraw() end
	if not zones then
		if Z.drawn or Z.queue[1] or Z.shown then
			Z.queue, Z.drawn, Z.current, Z.litKey, Z.build = {}, nil, nil, "", nil
			ui.zonePool:ReleaseAll()
			Z.HideFrom(ui.zoneLines, 1)
			ui.litPool:ReleaseAll()
			Z.HideFrom(ui.litLines, 1)
		end
		Z.shown = nil
		return
	end
	Z.shown = true
	-- (the first slice now: a small map is done at once, a big one goes on in the next frames)
	ns.AtlasZonesUpdate()
	Z.DrawLit()
end

-- Everything still to do at once (the end of an opening in a hurry, the tests).
function ns.AtlasZonesFlush()
	Z.flushing = true
	while Z.queue[1] do table.remove(Z.queue, 1)() end
	Z.flushing = nil
	Z.hold = nil
	if Z.litDirty then Z.DrawLit() end
end

-- The outlines keep their thickness on the screen whatever the zoom (the zones themselves sit on the canvas that
-- scales: they follow it by themselves, at every step). Only the thickness is set again, and only when the scale moved.
function ns.AtlasRescaleZones(force)
	local scale = ns.AtlasScale()
	if not force and scale == ui.zoneScale then return end
	ui.zoneScale = scale
	if not (ui and ui.zoneLines) then return end
	for _, set in ipairs({ { ui.zoneLines, ui.zoneLinesUsed }, { ui.litLines, ui.litLinesUsed } }) do
		local lines = set[1]
		for at = 1, set[2] or #lines do
			local line = lines[at]
			if line.base and line:IsShown() then
				line:SetThickness(line.base / scale)
				if line.shadow then line.shadow:SetThickness((line.base + SHADOW_EXTRA) / scale) end
			end
		end
	end
end

-- A zone under the mouse says whose it is.
local function SortedOwners(owners)
	local ids = {}
	for id in pairs(owners) do ids[#ids + 1] = id end
	table.sort(ids)
	return ids
end

function ns.AtlasHoverZone(x, y)
	local owners = x and ZoneOwners(x, y)
	-- (the quests under the mouse stand out)
	Z.Hover("map", owners)
	if not owners then
		if hoveredZone then
			hoveredZone = nil
			Skin.HideTip(ui.clip)
		end
		return
	end
	if owners.habitat then
		if hoveredZone == "habitat" then return end
		hoveredZone = "habitat"
		local info = zones.quests.habitat
		Skin.ShowTip(ui.clip, { { info.title, Skin.COLORS.bad[1], Skin.COLORS.bad[2], Skin.COLORS.bad[3] }, type(habitat.id) == "number" and Bestiary() and ns.TipLine(L.ATLAS_HABITAT_TIP, "muted") or nil },
			ns.AtlasPadCursor() and "ANCHOR_RIGHT" or "ANCHOR_CURSOR")
		return
	end
	local ids = SortedOwners(owners)
	-- (each quest with the very things asked whose zone this is: where to go for what)
	local here = {}
	if zones then
		local cell = math.floor(y * zones.tall) * zones.wide + math.floor(x * zones.wide)
		for fieldKey, quest in pairs(zones.fieldQuest or {}) do
			local word = zones.fieldWord[fieldKey]
			if word and (zones.fields[fieldKey][cell] or 0) >= ZONE_LEVEL then
				here[quest] = here[quest] or {}
				table.insert(here[quest], word)
			end
		end
	end
	local parts = {}
	for _, id in ipairs(ids) do
		if here[id] then table.sort(here[id]) end
		parts[#parts + 1] = tostring(id) .. ":" .. table.concat(here[id] or {}, "/")
	end
	local key = table.concat(parts, ",")
	if key == hoveredZone then return end
	hoveredZone = key
	local lines = {}
	for _, id in ipairs(ids) do
		local info = zones and zones.quests[id]
		local pin = QuestOf({ quest = id })
		lines[#lines + 1] = { info and info.title or pin and pin.title or QuestTitle(id) or "", GOLD[1], GOLD[2], GOLD[3] }
		if here[id] or (info and info.words[1]) then
			for _, word in ipairs(here[id] or info.words) do lines[#lines + 1] = word end
		else
			-- (a quest the data does not know: what is left to do)
			local shown = 0
			for _, item in ipairs(Objectives(id)) do
				if not item.done and shown < 3 then
					shown = shown + 1
					lines[#lines + 1] = item.text
				end
			end
		end
	end
	lines[#lines + 1] = ns.TipLine(L.ATLAS_QUEST_OPEN, "blue")
	-- (the controller's cursor is not the mouse's: beside the map)
	Skin.ShowTip(ui.clip, lines, ns.AtlasPadCursor() and "ANCHOR_RIGHT" or "ANCHOR_CURSOR")
end


-- The zone under the mouse, lit (the game's own picture for it).
function ns.AtlasHighlight(map, x, y)
	local glow = ui.glow
	if not map or not C_Map.GetMapHighlightInfoAtPosition or (ns.Underground and ns.Underground.Ours(map)) then return glow:Hide() end
	local file, _, percentX, percentY, wide, tall, left, top = Safe(C_Map.GetMapHighlightInfoAtPosition, map, x, y)
	file, percentX, percentY, wide, tall, left, top = Clean(file), Clean(percentX), Clean(percentY), Clean(wide), Clean(tall), Clean(left), Clean(top)
	if not (file and file ~= 0 and percentX and wide and left and wide > 0) then return glow:Hide() end
	local mapWide, mapTall = ui.world:GetWidth(), ui.world:GetHeight()
	glow:SetTexture(file)
	glow:SetTexCoord(0, percentX, 0, percentY)
	glow:SetSize(wide * mapWide, tall * mapTall)
	glow:ClearAllPoints()
	glow:SetPoint("TOPLEFT", ui.world, "TOPLEFT", left * mapWide, -top * mapTall)
	glow:Show()
end

-- You, your group, your corpse --------------------------------------------------------------------------------------

local function PlaceMark(mark, x, y)
	mark.mapX, mark.mapY = x, y
	local cx, cy = ns.AtlasProject(x, y)
	mark:ClearAllPoints()
	mark:SetPoint("CENTER", ui.overlay, "TOPLEFT", cx, -cy)
	mark:Show()
end

-- The marks where the canvas says (a pan or a zoom: where everyone stands is not read again).
function ns.AtlasMoveMarks()
	for _, mark in ipairs(ui.marks or {}) do
		if mark.mapX and mark:IsShown() then PlaceMark(mark, mark.mapX, mark.mapY) end
	end
end

local function Position(unit, map)
	local position = Safe(C_Map.GetPlayerMapPosition, map, unit)
	if not position or U.IsSecret(position) then return nil end
	local x, y = Safe(position.GetXY, position)
	x, y = Clean(x), Clean(y)
	if InBounds(x, y) and (x ~= 0 or y ~= 0) then return x, y end
end

-- One of your group on the atlas (the at-th shown), made the first time it is needed.
local MEMBER_SIZE, MEMBER_FILL = 18, 13
local function Disc(member, size, layer)
	local texture = member:CreateTexture(nil, "OVERLAY", nil, layer)
	texture:SetSize(size, size)
	texture:SetPoint("CENTER")
	texture:SetColorTexture(1, 1, 1, 1)
	Skin.RoundMask(member, texture)
	return texture
end
function ns.AtlasMember(at)
	local member = ui.party[at]
	if member then return member end
	member = CreateFrame("Frame", nil, ui.memberHolder)
	member:SetSize(MEMBER_SIZE, MEMBER_SIZE)
	member.edge = Disc(member, MEMBER_SIZE, 1)
	member.edge:SetVertexColor(0.05, 0.04, 0.03, 0.9)
	member.fill = Disc(member, MEMBER_FILL, 2)
	-- (his name under the mouse, a click on him: the card that follows him; a controller reaches it from the arrow's card)
	member:EnableMouse(true)
	member.padIgnored = true
	member:SetScript("OnMouseUp", function(self) if self.unit and ns.FollowCard then ns.FollowCard(self, self.unit) end end)
	member:SetScript("OnEnter", function(self)
		local name = self.unit and Clean(Safe(UnitName, self.unit))
		if not name then return end
		Skin.ShowTip(self, { { name, self.fill:GetVertexColor() }, ns.TipLine(L.FOLLOW_TIP, "blue") }, "ANCHOR_RIGHT")
	end)
	member:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	member:Hide()
	ui.party[at] = member
	ui.marks[#ui.marks + 1] = member
	return member
end

function ns.AtlasFollow()
	if not (ui and ui.you) then return end
	local map = ns.AtlasMap()
	if not map then return end
	local x, y = Position("player", map)
	-- (the route's line follows you: drawn again once you have moved a little)
	local moved = (x and not youAt) or (not x and youAt) or (x and (math.abs(x - youAt[1]) + math.abs(y - youAt[2]) > 0.002))
	if moved then
		youAt = x and { x, y } or nil
		DrawRouteDots()
	end
	if x then
		PlaceMark(ui.you, x, y)
		local facing = Clean(Safe(GetPlayerFacing))
		if facing then ui.you:SetRotation(facing) end
	else
		ui.you:Hide()
	end
	ui.youRing:SetShown(x ~= nil)
	-- Your group: each one a disc in the colour of their class (a raid: everyone in it).
	local shown = 0
	for _, unit in ipairs(ns.GroupUnits()) do
		local px, py = Position(unit, map)
		if px then
			shown = shown + 1
			local member = ns.AtlasMember(shown)
			member.unit = unit
			local r, g, b = U.ClassColor(select(2, Safe(UnitClass, unit)))
			member.fill:SetVertexColor(r or 1, g or 1, b or 1)
			PlaceMark(member, px, py)
		end
	end
	for at = shown + 1, #ui.party do
		ui.party[at].unit = nil
		ui.party[at]:Hide()
	end
	local corpse = C_DeathInfo and C_DeathInfo.GetCorpseMapPosition and Safe(C_DeathInfo.GetCorpseMapPosition, map)
	local cx, cy
	if corpse and not U.IsSecret(corpse) then
		cx, cy = Safe(corpse.GetXY, corpse)
		cx, cy = Clean(cx), Clean(cy)
	end
	if InBounds(cx, cy) and (cx ~= 0 or cy ~= 0) then PlaceMark(ui.corpse, cx, cy) else ui.corpse:Hide() end
	-- Under the mouse: the zone, lit as the game lights it, and where. Elsewhere: where you stand on this map.
	local overMap = false
	if ui.overCanvas and ui.coords then
		local _, _, mx, my = ns.AtlasCursor()
		if mx then
			overMap = true
			local _, name = ns.AtlasChildAt(mx, my)
			ui.coords:SetText((name and name .. "   " or "") .. ("%.1f  %.1f"):format(mx * 100, my * 100))
			ns.AtlasHighlight(map, mx, my)
			ns.AtlasHoverZone(mx, my)
		else
			ns.AtlasHighlight()
			ns.AtlasHoverZone()
		end
	else
		ns.AtlasHighlight()
		ns.AtlasHoverZone()
	end
	if ui.coords and not overMap then
		local you = _G.YOU and (Skin.Colorize(_G.YOU, "muted") .. "   ") or ""
		ui.coords:SetText(x and (you .. ("%.1f  %.1f"):format(x * 100, y * 100)) or "")
	end
end

-- Clicks on the map -------------------------------------------------------------------------------------------------

-- A step of your route or a note of yours taken away (its card, or the panel's button).
function ns.AtlasRemove(data)
	if not data then return end
	if data.kind == "step" and data.index then
		ns.RemoveStep(data.index)
	elseif data.kind == "note" and data.note then
		ns.RemoveNote(data.note)
	else
		return
	end
	Skin.Play("click")
	if SamePlace(chosen, data) then chosen, autoChosen = nil, false end
	ns.AtlasRefresh()
end

-- pin: the place clicked; with a controller the card opens beside it (the mouse is not where the cursor is).
function ns.AtlasPlaceCard(data, pin)
	-- (a pin with no place of its own, a quest's or a giver's reached by the controller: where it stands on this map,
	-- as the panel takes it; else its card's rows would do nothing)
	local place = data.place or (data.x and data.y and { map = ns.AtlasMap(), x = data.x, y = data.y, title = data.title }) or nil
	local title = data.title
	local rows = {
		{ text = L.GO_THERE, glyph = "chevron", onClick = function() if place then ns.GoTo(place) end end },
		{ text = L.ATLAS_ADD_STEP, glyph = "plus", onClick = function() if place then ns.AddStep(place.map, place.x, place.y, title) end end },
		{ text = L.ATLAS_NOTE, glyph = "star", onClick = function() if place then ns.NoteCard(place.map, place.x, place.y, data.note) end end },
	}
	-- (a controller: what Shift + click says with a mouse)
	if place and U.UsingPad() then
		rows[#rows + 1] = { text = L.SAY_IN_CHAT, glyph = "pencil", onClick = function() ns.ChatLink(place.map, place.x, place.y, title) end }
	end
	-- (your own step or note: a way to take it away; added at the end, a list with a hole in it would stop there)
	if data.kind == "step" then rows[#rows + 1] = { text = L.ATLAS_REMOVE_STEP, glyph = "close", onClick = function() ns.AtlasRemove(data) end } end
	if data.kind == "note" then rows[#rows + 1] = { text = L.ATLAS_REMOVE_NOTE, glyph = "close", onClick = function() ns.AtlasRemove(data) end } end
	local beside = pin ~= nil and U.UsingPad()
	Skin.ActionCard(beside and pin or nil, { atCursor = not beside, title = title, rows = rows })
end

-- As on the game's own map: a left click opens the map under the mouse, a right click goes back to the one around.
-- Alt+click: a note (or a way there, from its card), as the Maps module does on the game's map.
function ns.AtlasClick(button, x, y)
	local map = ns.AtlasMap()
	if button == "RightButton" then return ns.AtlasUp() end
	if IsAltKeyDown() then return ns.NoteCard(map, x, y) end
	-- (Ctrl+click, as on the game's map: a pin there, here a step more of the route)
	if IsControlKeyDown() then
		local added = ns.AddStep(map, x, y)
		if added then W.Print(L.STEP_ADDED:format(added.title)) end
		return
	end
	local child = ns.AtlasChildAt(x, y)
	-- (a cave: the wheel goes down into it; a click there stays for the quests around its mouth)
	if child and not (ns.Underground and ns.Underground.IsCave(child)) then return ns.AtlasSetMap(child, true) end
	-- (a zone of a quest: that quest; several there: the next one, click after click)
	local owners = ZoneOwners(x, y)
	-- (a creature's habitat: its card beside the atlas)
	if owners and owners.habitat then
		local bestiary = _G.WandererBestiary
		if habitat and type(bestiary) == "table" and bestiary.Show then bestiary.Show(habitat.id, ns.AtlasFrame()) end
		return
	end
	if owners then
		local ids = SortedOwners(owners)
		local pick = ids[1]
		for at, id in ipairs(ids) do
			if chosen and chosen.quest == id then pick = ids[at + 1] or ids[1] end
		end
		local quest = QuestOf({ quest = pick })
		if quest then return ChoosePlace(quest) end
	end
	if chosen then
		chosen, letGo = nil, true
		ns.AtlasDrawPanel()
		ns.AtlasDrawZones()
		ns.AtlasDrawPins()
	end
end

-- The panel: one place at a time ----------------------------------------------------------------------------------

local function ClearPanel()
	for _, row in ipairs(ui.rows) do row:Hide() end
	ui.objectives:SetText("")
	ui.about:SetText("")
	if ui.factsHover then ui.factsHover:Hide() end
	ui.textHover:Hide()
	ui.chip:Set(nil)
	ui.chip2:Set(nil)
	for _, button in ipairs({ ui.goButton, ui.addButton, ui.noteButton, ui.removeButton, ui.openButton, ui.planButton, ui.backButton, ui.shareButton, ui.abandonButton, ui.rewards }) do button:Hide() end
	-- (the lists of quests are put away after the drawing, only when not drawn again: hidden meanwhile, the search
	-- you type in would lose its keyboard at each key)
	for _, list in pairs(lists) do list.drawn = false end
	ui.voice:Hide()
end

-- Followed in your objectives list (the game's own watch list, the Quests module's list too): a box to tick, as in the
-- game's quest log.
-- (the game's map open, the change waits for its closing: the box shows what was asked meanwhile)
ns.watchAsked = {}
local function Watched(id)
	local log = C_QuestLog
	if id ~= nil and ns.watchAsked[id] ~= nil then return ns.watchAsked[id] end
	return id ~= nil and log ~= nil and log.GetQuestWatchType ~= nil and Clean(Safe(log.GetQuestWatchType, id)) ~= nil
end

local function SetWatched(id, on)
	local log = C_QuestLog
	if not (id and log) then return end
	if on and not log.AddQuestWatch or not on and not log.RemoveQuestWatch then return end
	ns.watchAsked[id] = on and true or false
	U.WhenMapClosed("watch" .. id, function()
		ns.watchAsked[id] = nil
		if on then
			Safe(log.AddQuestWatch, id)
			-- (refused: the game follows as many as it allows; said, unless it was refused for another reason)
			if not Watched(id) then
				local consts = _G.Constants and _G.Constants.QuestWatchConsts
				local most = tonumber(consts and consts.MAX_QUEST_WATCHES) or tonumber(_G.MAX_WATCHABLE_QUESTS)
				local count = log.GetNumQuestWatches and Clean(Safe(log.GetNumQuestWatches))
				if not (most and type(count) == "number" and count < most) then
					local words = _G.QUEST_WATCH_TOO_MANY
					W.Print((most and type(words) == "string" and words:find("%d", 1, true)) and words:format(most) or L.WATCH_FULL)
				end
			end
		else
			Safe(log.RemoveQuestWatch, id)
		end
	end)
end

local function WatchBox(row, idOf)
	local box = Skin.Check(row, "", function() return Watched(idOf()) end, function(on) SetWatched(idOf(), on) end, L.ATLAS_WATCH_TIP)
	box:SetPoint("LEFT", 4, 0)
	-- (the game look: the game's own box, as tall as the line leaves it)
	if Skin.GameWindows() and box.box.SetChecked then box.box:SetSize(Skin.ROW.compact - 4, Skin.ROW.compact - 4) end
	return box
end

-- A quest row's look: the quest chosen (its sheet beside) in a gold tint with a thin gold line on its left.
-- (the game look: the game's own chosen and hover pictures, its own edge with them; no ground at rest, as its lists)
local function GameLook() return Skin.GameWindows() end
-- (the panel's small title: in capitals, or written as it is in the game look, as the game's small gold titles)
local function Kick(words) return GameLook() and words or U.Upper(words) end
local function Paint(row, hover)
	if GameLook() then
		if row.selected then
			Skin.ChosenTint(row.ground)
		elseif hover then
			Skin.HoverTint(row.ground)
		end
		row.ground:SetShown((row.selected or hover) and true or false)
		if row.line then row.line:Hide() end
		return
	end
	row.ground:Show()
	if row.selected then
		row.ground:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], Skin.CHOSEN + (hover and Skin.HOVER or 0))
	else
		row.ground:SetColorTexture(1, 1, 1, 0.035 + (hover and Skin.HOVER or 0))
	end
	if row.line then row.line:SetShown(row.selected and true or false) end
end

local function SelectLine(row)
	row.line = row:CreateTexture(nil, "ARTWORK")
	row.line:SetWidth(2)
	row.line:SetPoint("TOPLEFT")
	row.line:SetPoint("BOTTOMLEFT")
	row.line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)
	row.line:Hide()
end

-- Quests shown on the Quests module's sheet (it is there, and knows them): the panel keeps its list.
local noSheet = {}
local function OnSheets(id)
	local quests = Quests()
	return quests ~= nil and quests.Sheet ~= nil and not noSheet[id]
end

local function ChosenQuest() return chosen and chosen.kind == "quest" and chosen.quest or nil end

-- The journal: every quest of yours, by zone, as the game's list has them -----------------------------------------------

local function QuestMapOf(id)
	local map = GetQuestUiMapID and Clean(Safe(GetQuestUiMapID, id))
	if map and map ~= 0 then return map end
	local quests = _G.WandererQuests
	return type(quests) == "table" and quests.QuestMap and quests.QuestMap(id) or nil
end

local function OpenJournalQuest(entry)
	local map = not entry.here and QuestMapOf(entry.id) or nil
	if map and map ~= ns.AtlasMap() then ns.AtlasSetMap(map) end
	local data = QuestOf({ quest = entry.id }) or { kind = "quest", quest = entry.id, title = entry.title, done = QuestDone(entry.id), noPlace = true }
	ChoosePlace(data)
	if not data.noPlace then ns.AtlasFocus(data.x, data.y) end
end

-- A quest of your log shown from another addon (the Quests module's list): its map, the quest chosen there, without
-- changing which quest you follow.
function ns.AtlasOpenQuest(id, title)
	if not (ui and id) then return end
	local map = QuestMapOf(id)
	if map and map ~= ns.AtlasMap() then ns.AtlasSetMap(map) end
	-- (yours: not to be replaced by the quest you follow)
	chosen, autoChosen = QuestOf({ quest = id }) or { kind = "quest", quest = id, title = title or QuestTitle(id) or "", done = QuestDone(id),
		noPlace = true }, false
	sheetAsked = true
	Skin.Play("click")
	ns.AtlasDrawPanel()
	ns.AtlasDrawZones()
	ns.AtlasDrawPins()
	if not chosen.noPlace then ns.AtlasFocus(chosen.x, chosen.y) end
end

do
local SEARCH_ROOM, MAP_LIST_ABOVE = 28, 90 -- (the quests' search above a list; what this map's list leaves above it, from the tabs)

-- A quest line of a list (the journal's, this map's): its level and kind as the game's log tells them, failed or not.
-- info: the log's own line for it, when the caller has it.
local function QuestEntry(id, title, info)
	local log = C_QuestLog
	if info == nil and log and log.GetLogIndexForQuestID and log.GetInfo then
		local at = Clean(Safe(log.GetLogIndexForQuestID, id))
		info = at and Safe(log.GetInfo, at) or nil
	end
	info = type(info) == "table" and info or nil
	return { id = id, title = title, level = info and Clean(info.level) or nil, tag = TagMark(id, info and Clean(info.suggestedGroup)),
		failed = QuestFailed(id, info) }
end

local function JournalEntries()
	local out, log = {}, C_QuestLog
	if not (log and log.GetNumQuestLogEntries and log.GetInfo) then return out end
	for at = 1, Clean(Safe(log.GetNumQuestLogEntries)) or 0 do
		local info = Safe(log.GetInfo, at)
		if type(info) == "table" and not Clean(info.isHidden) then
			local title = Clean(info.title)
			if Clean(info.isHeader) then
				out[#out + 1] = { header = title }
			elseif title and Clean(info.questID) then
				out[#out + 1] = QuestEntry(Clean(info.questID), title, info)
			end
		end
	end
	return out
end

-- The lines of this map's list: its quests, then (with the Bestiary module) the creatures they ask for, under a small
-- title of their own.
local function MapEntries()
	local out = {}
	for _, data in ipairs(pins) do
		if data.kind == "quest" and data.quest then
			local entry = QuestEntry(data.quest, data.title)
			entry.here = true -- (on this map already: no other one asked for)
			out[#out + 1] = entry
		end
	end
	-- (those only our data places here among the others: a line never moves under the mouse)
	InLogOrder(out, "id")
	local bestiary = Bestiary()
	local open = bestiary and bestiary.Shown(ns.AtlasFrame())
	local first = true
	for _, unit in ipairs(bestiary and hunted or {}) do
		-- (one never met has no name to give yet: no line of question marks)
		local name = bestiary.Known(unit) and bestiary.Name(unit)
		if name and name ~= "???" then
			if first then
				first = false
				out[#out + 1] = { header = L.ATLAS_HUNTED, section = true }
			end
			out[#out + 1] = { unit = unit, title = name, open = open == unit }
		end
	end
	return out
end

-- The dungeons and raids: those of your level, then the other dungeons, then the raids. The one whose floors are on the map is lit.
local function PlaceEntries()
	local under, level = ns.Underground, Clean(Safe(UnitLevel, "player")) or 1
	local groups = { { L.AT_LEVEL }, { L.DUNGEONS }, { L.RAIDS } }
	local shown = under.Floors(ns.AtlasMap())
	for _, place in ipairs(under.Places()) do
		local group = place.raid and 3 or place.low <= level and level <= place.high and 1 or 2
		table.insert(groups[group], { place = place, title = place.name, open = place.floor ~= nil and shown ~= nil and shown[1] == place.floor })
	end
	local out = {}
	for _, group in ipairs(groups) do
		if group[2] then
			out[#out + 1] = { header = group[1], section = true }
			for at = 2, #group do out[#out + 1] = group[at] end
		end
	end
	return out
end

-- A dungeon clicked: its floors (the one last looked at there); without a map of its own, or with the right button, its entrance.
local function OpenDungeon(place, button)
	local db = ns.AtlasDb()
	if place.floor and not (button == "RightButton" and place.door) then
		local floors, last = ns.Underground.Floors(place.floor), nil
		for _, floor in ipairs(floors) do
			if floor == db.floor then last = floor end
		end
		Skin.Play("click")
		return ns.AtlasSetMap(last or place.floor)
	end
	if not place.door then return end
	Skin.Play("click")
	ns.AtlasShow(place.door.map, place.door.x, place.door.y)
end

local function PlaceTip(place)
	local lines = { place.name, ns.TipLine(place.raid and L.ATLAS_RAID or L.ATLAS_DUNGEON, "muted") }
	if place.floor then lines[#lines + 1] = L.ATLAS_PLACE_PLAN else lines[#lines + 1] = L.ATLAS_PLACE_NO_PLAN end
	if place.floor and place.door then lines[#lines + 1] = L.ATLAS_PLACE_DOOR end
	return lines
end

-- What the search keeps, whatever the case and the accents: a quest whose title, objectives or zone (the title above
-- it) say it; a title only above a quest kept.
local function Filtered(entries)
	local folded = U.Fold((listQuery:match("^%s*(.-)%s*$")))
	if folded == "" then return entries end
	local out, head, headed, zoneHit = {}, nil, false, false
	for _, entry in ipairs(entries) do
		if entry.header then
			head, headed, zoneHit = entry, false, not entry.section and U.Matches(entry.header, folded, true)
		else
			local keep = zoneHit or U.Matches(entry.title, folded, true)
			if not keep and entry.id then
				for _, item in ipairs(Objectives(entry.id)) do
					if U.Matches(item.text, folded, true) then keep = true break end
				end
			end
			if keep then
				if head and not headed then
					headed = true
					out[#out + 1] = head
				end
				out[#out + 1] = entry
			end
		end
	end
	return out
end

-- A creature your quests ask for: its card in the Bestiary module, beside the atlas (again: closed).
local function OpenCreature(unit, title)
	local bestiary = Bestiary()
	if not bestiary then return end
	Skin.Play("click")
	if bestiary.Shown(ns.AtlasFrame()) == unit then
		bestiary.Hide(ns.AtlasFrame())
		ns.AtlasHabitat(nil)
	else
		bestiary.Show(unit, ns.AtlasFrame())
		if bestiary.Habitat then ns.AtlasHabitat(unit, title, bestiary.Habitat(unit)) end
	end
	return ns.AtlasDrawPanel()
end

-- One line of either list: the same box to follow, icon, level and name, count; one function for both.
local function ListRow(list, at)
	local row = list.rows[at]
	if row then return row end
	row = CreateFrame("Button", nil, list.frame)
	row:SetHeight(list.row - 1)
	row:SetPoint("TOPLEFT", 0, -SEARCH_ROOM - (at - 1) * list.row)
	row:SetPoint("TOPRIGHT", -Skin.SCROLL_WIDTH - 2, -SEARCH_ROOM - (at - 1) * list.row)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	row.watch = WatchBox(row, function() return row.entry and row.entry.id end)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(16, 16)
	row.icon:SetPoint("LEFT", row.watch.box, "RIGHT", 5, 0)
	row.count = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.count:SetPoint("RIGHT", -4, 0)
	row.text = Skin.Text(row, "GameTooltipTextSmall", "text")
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	SelectLine(row)
	row:SetScript("OnEnter", function(self)
		local entry = self.entry
		if not (entry and (entry.id or entry.unit or entry.place)) then return end
		Paint(self, true)
		if entry.place then Skin.ShowTip(self, PlaceTip(entry.place)) end
		if entry.id then
			ns.AtlasLitQuest(entry.id)
			-- (a title cut for the room: whole under the mouse)
			Skin.ShowTip(self, Skin.WholeTip(self.text, nil, self))
		end
		if entry.unit then Skin.ShowTip(self, { entry.title, L.ATLAS_BESTIARY_TIP }) end
	end)
	row:SetScript("OnLeave", function(self)
		local entry = self.entry
		if not (entry and (entry.id or entry.unit or entry.place)) then return end
		Paint(self, false)
		if entry.id then ns.AtlasLitQuest(nil) end
		Skin.HideTip(self)
	end)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.padRight, row.padRightWord = true, "PLACE" -- (the top button: its right click, the quest's card)
	row:SetScript("OnClick", function(self, button)
		local entry = self.entry
		if not entry then return end
		if entry.unit then return OpenCreature(entry.unit, entry.title) end
		if entry.place then return OpenDungeon(entry.place, button) end
		if not entry.id then return end
		if button == "RightButton" then return ns.AtlasQuestCard(entry.id, entry.title, QuestOf({ quest = entry.id }), self) end
		if IsShiftKeyDown() then return LinkQuest(entry.id, entry.title) end
		OpenJournalQuest(entry)
	end)
	list.rows[at] = row
	return row
end

local function FillRow(row, entry)
	row.entry = entry
	row:SetShown(entry ~= nil)
	if not entry then return end
	local quest = entry.id ~= nil
	-- (a zone's title, a creature: no box to follow)
	row.watch:SetShown(quest)
	row.padRight = quest or (entry.place ~= nil and entry.place.floor ~= nil and entry.place.door ~= nil) -- (a title or a creature: no quest's card)
	if quest then row.watch:Refresh() end
	row.selected = (quest and entry.id == ChosenQuest()) or entry.open == true
	row.line:SetShown(row.selected)
	-- (a title from the line's edge, past the game look's sign on its band; a quest or a creature after its picture)
	row.text:ClearAllPoints()
	if entry.header then
		row.text:SetPoint("LEFT", row, "LEFT", GameLook() and 22 or 8, 0)
		row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	else
		row.text:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
		row.text:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
	end
	if entry.header and GameLook() then
		-- (the game look: a zone's title as the game's own quest log heads its zones, its band and gold words)
		row.icon:Hide()
		row.line:Hide()
		row.ground:SetShown(Skin.GameAtlas(row.ground, "common-button-list-collapseExpand"))
		row.text:SetFontObject(Skin.FontFor("GameFontNormal"))
		row.text:SetText(entry.header or "")
		row.text:SetTextColor(Skin.RGB("gold"))
		row.count:SetText("")
	elseif entry.header then
		row.icon:Hide()
		row.ground:SetColorTexture(1, 1, 1, 0)
		row.text:SetText(Skin.Colorize(U.Upper(entry.header or ""), "kicker"))
		row.text:SetTextColor(1, 1, 1)
		row.count:SetText("")
	else
		if GameLook() then row.text:SetFontObject(Skin.FontFor("GameTooltipTextSmall")) end
		row.icon:Show()
		Paint(row, false)
		row.count:SetText("")
		if entry.unit then
			-- (a creature: its portrait, its name)
			row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			local bestiary = Bestiary()
			if not (bestiary and bestiary.Portrait(row.icon, entry.unit)) then row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
			row.text:SetText(entry.title or "")
			row.text:SetTextColor(Skin.COLORS.text[1], Skin.COLORS.text[2], Skin.COLORS.text[3])
			return
		end
		row.icon:SetTexCoord(0, 1, 0, 1)
		if entry.place then
			-- (a dungeon: its door, its name, its levels in the color of their distance to yours)
			local place = entry.place
			row.icon:SetTexture(place.raid and RAID_ICON or DOOR_ICON)
			row.text:SetText(place.name)
			row.text:SetTextColor(Skin.RGB(entry.open and "gold" or "text"))
			row.count:SetText(place.low == place.high and tostring(place.low) or place.low .. "-" .. place.high)
			return
		end
		row.icon:SetTexture(QuestDone(entry.id) and COMPLETE_ICON or OBJECTIVE_ICON)
		row.text:SetText(entry.level and ("[" .. entry.level .. (entry.tag or "") .. "] " .. entry.title) or entry.title)
		if entry.failed then
			-- (failed: in red, said in place of its count, as the game's log says it)
			local bad = Skin.COLORS.bad
			row.text:SetTextColor(bad[1], bad[2], bad[3])
		elseif entry.level then
			row.text:SetTextColor(W.QuestLevelColor(entry.level))
		else
			row.text:SetTextColor(Skin.COLORS.text[1], Skin.COLORS.text[2], Skin.COLORS.text[3])
		end
		local total, finished = 0, 0
		for _, item in ipairs(Objectives(entry.id)) do
			total = total + 1
			if item.done then finished = finished + 1 end
		end
		if entry.failed then
			row.count:SetText(Skin.Colorize(_G.FAILED or "", "bad"))
		else
			row.count:SetText(total > 0 and (finished .. "/" .. total) or "")
		end
	end
end

-- The search of the quests: one for both lists, the text and the cross of each kept as it says.
local function SetFilter(text)
	text = text or ""
	if text == listQuery then return end
	listQuery = text
	for _, list in pairs(lists) do list.offset = 0 end
	ns.AtlasDrawPanel()
end

-- What fits in a list: its own height when the game has laid it out, else what the card leaves.
local function ListRoom(list, above)
	local height = U.Measure(list.frame, "GetHeight", nil)
	if not height or height < list.row * 2 then height = ui.card:GetHeight() - TABS_HEIGHT - above end
	return height
end

-- One list drawn: the search above, the lines kept, the scroll, a word when there is nothing (nothing found, or nothing at all).
local function DrawList(list, entries, above, none)
	list.frame:Show()
	list.drawn = true
	if list.search:GetText() ~= listQuery then list.search:SetText(listQuery) end
	list.cross:SetShown(listQuery ~= "")
	local kept = Filtered(entries)
	local fits = math.max(1, math.floor((ListRoom(list, above) - SEARCH_ROOM) / list.row))
	list.offset = math.max(0, math.min(list.offset, #kept - fits))
	for at = 1, math.max(fits, #list.rows) do
		local entry = at <= fits and kept[list.offset + at] or nil
		local row = (entry or list.rows[at]) and ListRow(list, at)
		if row then FillRow(row, entry) end
	end
	list.scroll:Set(#kept, fits, list.offset)
	list.empty:SetText(listQuery:find("%S") and entries[1] and L.NOTHING_FOUND or none)
	list.empty:SetShown(kept[1] == nil)
end

function DrawOverview()
	local map = ns.AtlasMap()
	if HabitatHere() then
		ui.kicker:SetText(Kick(L.ATLAS_HABITAT))
		ui.placeTitle:SetText(habitat.title or "")
		ui.placeTitle:SetTextColor(Skin.COLORS.bad[1], Skin.COLORS.bad[2], Skin.COLORS.bad[3])
		local walked = false
		for _, part in ipairs(habitat.list) do walked = walked or part.map == map and part.rounds ~= nil end
		ui.about:SetText(walked and L.ATLAS_HABITAT_ABOUT .. " " .. L.ATLAS_HABITAT_ROUND or L.ATLAS_HABITAT_ABOUT)
		ui.backButton:Show()
		return
	end
	local info = map and Safe(C_Map.GetMapInfo, map)
	ui.kicker:SetText(Kick(L.ATLAS_ON_THIS_MAP))
	ui.placeTitle:SetText(type(info) == "table" and Clean(info.name) or "")
	ui.placeTitle:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
	local facts = map and not Far(map) and ns.ZoneFacts(map) or ""
	-- (marks of other addons left out past the most kept: said here, never silently)
	if othersCapped then facts = facts ~= "" and (facts .. "\n" .. L.ATLAS_OTHERS_CAPPED) or L.ATLAS_OTHERS_CAPPED end
	if ns.GatherCapped() and Shown("gather") then facts = facts ~= "" and (facts .. "\n" .. L.ATLAS_GATHER_CAPPED) or L.ATLAS_GATHER_CAPPED end
	ui.about:SetText(facts)
	if ns.FactsHover then
		ui.factsHover = ui.factsHover or ns.FactsHover(ui.card, ui.about)
		ns.ShowFactsHover(ui.factsHover, map and not Far(map) and map or nil)
	end
	DrawList(lists.map, MapEntries(), MAP_LIST_ABOVE, L.ATLAS_NO_QUEST)
end

function DrawJournal()
	ui.kicker:SetText("")
	ui.placeTitle:SetText("")
	DrawList(lists.journal, JournalEntries(), 0, L.ATLAS_JOURNAL_EMPTY)
end

function ns.AtlasDrawPlaces()
	ui.kicker:SetText("")
	ui.placeTitle:SetText("")
	DrawList(lists.places, PlaceEntries(), 0, L.NOTHING_FOUND)
end

-- A list: its search (a cross to clear it; Escape clears, then closes), its scroll, its word for nothing.
function BuildList(frame, rows, hint)
	-- (row: a line's height, read once the kit has fitted it to the size of words chosen)
	local list = { frame = frame, rows = rows, offset = 0, row = Skin.ROW.compact }
	list.cross = Skin.GlyphButton(frame, "close", 10, L.ATLAS_CLEAR, function()
		list.search:SetText("")
		list.search:ClearFocus()
		SetFilter("")
	end)
	list.cross:SetPoint("TOPRIGHT", -Skin.SCROLL_WIDTH + 2, -3)
	list.cross:Hide()
	list.search = Skin.CreateInput(frame, nil, 40, { hint = hint or L.ATLAS_QUEST_SEARCH,
		onChange = function(input, typed)
			if typed then SetFilter(input:GetText() or "") end
		end,
		-- (Escape: the words go first, the window next time)
		onEscape = function(input)
			if (input:GetText() or "") ~= "" then
				input:SetText("")
				SetFilter("")
			end
			input:ClearFocus()
		end })
	list.search:SetPoint("TOPLEFT", 0, 0)
	list.search:SetPoint("RIGHT", list.cross, "LEFT", -2, 0)
	list.scroll = Skin.RowScroller(frame, function(value)
		list.offset = value
		ns.AtlasDrawPanel()
	end, { from = function() return list.offset end })
	list.scroll:SetPoint("TOPRIGHT", 0, -SEARCH_ROOM)
	list.scroll:SetPoint("BOTTOMRIGHT")
	list.empty = Skin.Empty(frame)
	-- (under the search, clear of the scroll bar)
	list.empty:ClearAllPoints()
	list.empty:SetPoint("TOPLEFT", 0, -SEARCH_ROOM - 30)
	list.empty:SetPoint("TOPRIGHT", -Skin.SCROLL_WIDTH, -SEARCH_ROOM - 30)
	return list
end
end


-- What a quest says and gives (the game answers for the quest selected in its log: put back after) ----------------------

local WithSelected = U and U.WithSelectedQuest

function QuestText(id)
	local log = C_QuestLog
	local logIndex = log and log.GetLogIndexForQuestID and Clean(Safe(log.GetLogIndexForQuestID, id))
	if not (logIndex and logIndex > 0 and GetQuestLogQuestText) then return "" end
	return Clean(WithSelected(id, function() return (Safe(GetQuestLogQuestText, logIndex)) end)) or ""
end

local function RewardIcon(at)
	local icon = ui.rewardIcons[at]
	if icon then return icon end
	icon = Skin.Icon(ui.rewards, REWARD_SIZE)
	icon:SetPoint("LEFT", (at - 1) * (REWARD_SIZE + 4), 0)
	icon:EnableMouse(true)
	icon.padTip = true -- (a controller stops on it to read it)
	Skin.ItemTooltip(icon, function(self) return self.item end)
	-- (a modified click, the game's way: Shift links it, Ctrl tries it on)
	icon:SetScript("OnMouseUp", function(self, button)
		if button == "LeftButton" and self:IsMouseOver() then ItemClick((select(2, U.ItemInfo(self.item)))) end
	end)
	ui.rewardIcons[at] = icon
	return icon
end

function DrawRewards(id)
	local list = {}
	local money = WithSelected(id, function()
		local function Read(name, texture, _, quality, _, item)
			if Clean(item) then list[#list + 1] = { item = Clean(item), texture = Clean(texture) or name, quality = Clean(quality) } end
		end
		for at = 1, Clean(Safe(GetNumQuestLogRewards, id)) or 0 do Read(Safe(GetQuestLogRewardInfo, at, id)) end
		for at = 1, Clean(Safe(GetNumQuestLogChoices, id, false)) or 0 do Read(Safe(GetQuestLogChoiceInfo, at)) end
		return Clean(Safe(GetQuestLogRewardMoney, id)) or 0
	end) or 0
	local size = math.min(REWARD_SIZE, math.floor(REWARD_ROOM / math.max(1, #list)) - 4)
	for at = 1, MAX_REWARDS do
		local reward = list[at]
		local icon = (reward or ui.rewardIcons[at]) and RewardIcon(at)
		if icon then
			icon:SetShown(reward ~= nil)
			if reward then
				icon:SetSize(size, size)
				icon:ClearAllPoints()
				icon:SetPoint("LEFT", (at - 1) * (size + 4), 0)
				icon.item = reward.item
				icon:Set(reward.texture, reward.quality)
			end
		end
	end
	ui.rewardMoney:SetText(money > 0 and U.Coins(money) or "")
	ui.rewards:SetShown(list[1] ~= nil or money > 0)
end

local function ShareQuest(id)
	if not U.ShareQuest(id) then W.Print(L.QUEST_REFUSED) end
end

local function AbandonQuest(id, title)
	Skin.AskAbandon(id, title, function()
		chosen, autoChosen = nil, false
		ns.AtlasDrawPanel()
	end)
end

-- A quest of the list, right click (the top button with a controller): where it is, then the quest's own actions,
-- the same as on the Quests module's list and window (its sheet, the way to who takes it, the chat, share, follow or
-- not, abandon); without the Quests module, the chat, share and abandon here.
function ns.AtlasQuestCard(id, title, data, row)
	if not id then return end
	local rows = {}
	if data and not data.noPlace and data.x then
		local place = { map = ns.AtlasMap(), x = data.x, y = data.y, title = title }
		rows[#rows + 1] = { text = L.GO_THERE, glyph = "chevron", onClick = function() ns.GoTo(place) end }
	end
	local quests = Quests()
	local shared = quests and quests.Actions and quests.Actions(id, title, "atlas")
	if type(shared) == "table" and shared[1] then
		for _, entry in ipairs(shared) do rows[#rows + 1] = entry end
	else
		if ns.CanOpenQuest() then
			rows[#rows + 1] = { text = L.ATLAS_OPEN_QUEST, glyph = "chevron", onClick = function() ns.OpenQuest(id) end }
		end
		rows[#rows + 1] = { text = L.SAY_IN_CHAT, glyph = "pencil", onClick = function() LinkQuest(id, title) end }
		if U.CanShareQuest(id) then rows[#rows + 1] = { text = L.ATLAS_SHARE, glyph = "plus", onClick = function() ShareQuest(id) end } end
		rows[#rows + 1] = { text = L.ABANDON, glyph = "close", onClick = function() AbandonQuest(id, title or "") end }
	end
	local beside = row ~= nil and U.UsingPad()
	Skin.ActionCard(beside and row or nil, { atCursor = not beside, title = title, rows = rows })
end

-- The words of a quest take the room left between its objectives and what it gives, cut there by the game; the whole of
-- them under the mouse. No room left for a line: over the objectives.
function ns.AtlasFitText()
	local words = ui.objectives:GetText() or ""
	ui.textHover:SetShown(words ~= "")
	if words == "" then return end
	local low, high = ui.rewards:GetTop(), ui.about:GetBottom()
	local tall = low and high and high - low - 14 or nil -- (the air above and under them)
	local _, size = ui.objectives:GetFont()
	local room = not tall or not size or tall >= size * 1.2
	if tall and size and ui.objectives.SetMaxLines then ui.objectives:SetMaxLines(math.max(1, math.floor(tall / (size * 1.15)))) end
	ui.objectives:SetShown(room)
	ui.textHover:ClearAllPoints()
	ui.textHover:SetAllPoints(room and ui.objectives or ui.about)
end

local function DrawChosen()
	local data = chosen
	ui.backButton:Show()
	ui.kicker:SetText(Kick(L["ATLAS_KIND_" .. data.kind:upper()] or ""))
	ui.placeTitle:SetText(data.title or "")
	ui.placeTitle:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
	local place = data.place
	if data.kind == "quest" then
		ui.chip:Set(data.done and L.ATLAS_QUEST_READY or L.ATLAS_QUEST_RUNNING, data.done and "green" or "gold")
		local lines = {}
		for _, item in ipairs(Objectives(data.quest)) do
			lines[#lines + 1] = Skin.Colorize(item.text, item.done and "good" or "text")
		end
		ui.about:SetText(table.concat(lines, "\n"))
		ui.objectives:SetText(QuestText(data.quest))
		ui.voice:Refresh()
		DrawRewards(data.quest)
		if not data.noPlace then place = { map = ns.AtlasMap(), x = data.x, y = data.y, title = data.title } end
		ui.openButton:SetShown(ns.CanOpenQuest())
		ui.shareButton:Show()
		ui.shareButton:SetEnabled(U.CanShareQuest(data.quest))
		ui.abandonButton:Show()
	elseif data.kind == "giver" then
		ui.objectives:SetText(table.concat(data.lines or {}, "\n"))
		place = { map = ns.AtlasMap(), x = data.x, y = data.y, title = data.title }
		ui.openButton:SetShown(data.quest ~= nil and ns.CanOpenQuest())
	elseif data.kind == "flight" then
		ui.chip:Set(data.known and L.ATLAS_FLIGHT_KNOWN or L.ATLAS_FLIGHT_UNKNOWN, data.known and "green" or "grey")
	elseif data.kind == "dock" then
		ui.about:SetText(L.ATLAS_DOCK_TO:format(data.to.name or "?"))
	elseif data.kind == "door" then
		ui.chip:Set(data.raid and L.ATLAS_RAID or L.ATLAS_DUNGEON, "blue")
		-- (its own map, floor by floor, when the game ships one: Underground.lua)
		local under = ns.Underground
		local plan = under and under.DungeonForDoor(data.title, data.place and data.place.map, ns.AtlasDb().floor)
		ui.planButton.map = plan
		ui.planButton:SetShown(plan ~= nil)
	elseif data.kind == "poi" then
		ui.about:SetText(data.about or "")
	elseif data.kind == "step" then
		ui.chip:Set(L.ATLAS_STEP_NUMBER:format(data.index), "gold")
		if data.faded then ui.chip2:Set(L.ATLAS_STEP_DONE, "grey") end
	elseif data.kind == "note" then
		ui.chip:Set(L.ATLAS_KEPT, "green")
	end
	ui.current = place
	if place then
		ui.goButton:Show()
		ui.addButton:Show()
		ui.noteButton:Show()
	end
	-- (your own step or note: it can be taken away from here too)
	if data.kind == "step" or data.kind == "note" then
		ui.removeButton:SetLabel(data.kind == "step" and L.ATLAS_REMOVE_STEP or L.ATLAS_REMOVE_NOTE)
		ui.removeButton:Show()
	end
	-- (the buttons placed once all of them are shown or hidden)
	ns.AtlasCardButtons()
	ns.AtlasFitText()
end

local DrawPanel
function ns.AtlasDrawPanel()
	if not ui then return end
	DrawPanel()
	for _, list in pairs(lists) do
		if not list.drawn then list.frame:Hide() end
	end
end

function DrawPanel()
	ClearPanel()
	ui.tabs:Select(panelView)
	-- (a creature's habitat shown: the panel is about it)
	if HabitatHere() then return DrawOverview() end
	-- (the sheet closed by its own cross, or taken by Quests' window: its words come back here)
	local quests = onSheet and Quests()
	if quests and quests.SheetQuest and quests.SheetQuest(ns.AtlasFrame()) ~= onSheet then onSheet = nil end
	-- (another quest chosen, or none: the sheet beside goes; it opens again on a quest you choose)
	if not (chosen and chosen.kind == "quest" and (sheetAsked or chosen.quest == onSheet)) then HideSheet() end
	-- (a quest you choose: all it says and gives on the Quests module's sheet beside, the list kept here with the quest
	-- lit in it; without that sheet, all of it here)
	if sheetAsked then
		sheetAsked = false
		local wanted = ChosenQuest()
		local open = wanted and OnSheets(wanted) and Quests().Sheet(wanted, ns.AtlasFrame())
		-- (a quest the Quests module does not know: all of it here)
		if wanted and not open then noSheet[wanted] = true end
		onSheet = open and wanted or nil
	end
	if chosen and not (chosen.kind == "quest" and OnSheets(chosen.quest)) then
		DrawChosen()
	elseif panelView == "journal" then
		DrawJournal()
	elseif panelView == "places" then
		ns.AtlasDrawPlaces()
	else
		DrawOverview()
	end
end

function ns.AtlasPanelView() return panelView end
-- byYou: a tab clicked (the choice let go); else the atlas opening on a view (the quest you follow kept chosen).
function ns.AtlasSetPanel(view, byYou)
	-- (words typed for your quests say nothing of the dungeons, and the other way round)
	if (view == "places") ~= (panelView == "places") then listQuery = "" end
	panelView, chosen, autoChosen = view, nil, false
	for _, list in pairs(lists) do list.offset = 0 end
	-- (the journal asked for, by its key or its tab: the journal shows, nothing chosen over it)
	if byYou or view ~= "map" then letGo = true else KeepPinned() end
	ns.AtlasDrawPanel()
	ns.AtlasDrawZones()
	ns.AtlasDrawPins()
end

-- The search --------------------------------------------------------------------------------------------------------

-- The two continents and their zones: { name, map } (the search's places; /way's zone names).
function ns.WorldZones()
	if ns.worldZones then return ns.worldZones end
	local worldZones = {}
	local types = Enum and Enum.UIMapType
	for _, continent in ipairs({ 1414, 1415 }) do
		local info = Safe(C_Map.GetMapInfo, continent)
		if type(info) == "table" and Clean(info.name) then worldZones[#worldZones + 1] = { name = Clean(info.name), map = continent } end
		local children = types and Safe(C_Map.GetMapChildrenInfo, continent, types.Zone, true)
		for _, child in ipairs(type(children) == "table" and children or {}) do
			if Clean(child.name) then worldZones[#worldZones + 1] = { name = Clean(child.name), map = Clean(child.mapID) } end
		end
	end
	-- (kept once the game has answered: an empty answer is asked again)
	if worldZones[1] then ns.worldZones = worldZones end
	return worldZones
end

local function Index()
	if index then return index end
	index = {}
	for _, zone in ipairs(ns.WorldZones()) do index[#index + 1] = zone end
	for _, master in ipairs(ns.Services("flight")) do index[#index + 1] = { name = master.title, map = master.map, x = master.x, y = master.y } end
	for _, door in ipairs(ns.Doors()) do index[#index + 1] = door end
	return index
end

-- What the search finds, one page of MAX_RESULTS (your notes first, a few only: the places always have room; the
-- notes beyond come after the places), and how many more are found after that page.
local function Results()
	local out, more, notes = {}, 0, 0
	if query == "" then resultsPage = 0 return out, more end
	local folded = U.Fold(query)
	local all, late = {}, {}
	-- (two numbers typed, "45 62": that point of the map shown comes first)
	local px, py
	if ns.ParseCoords then px, py = ns.ParseCoords(query) end
	if px and ns.AtlasMap() then all[1] = { name = ("%.1f, %.1f"):format(px * 100, py * 100), map = ns.AtlasMap(), x = px, y = py, point = true } end
	for _, note in ipairs(ns.Notes()) do
		if U.Matches(note.title or "", folded, true) then
			local found = { name = note.title, map = note.map, x = note.x, y = note.y }
			if notes < MAX_NOTE_RESULTS then
				notes = notes + 1
				all[#all + 1] = found
			else
				late[#late + 1] = found
			end
		end
	end
	for _, place in ipairs(Index()) do
		if U.Matches(place.name, folded, true) then all[#all + 1] = place end
	end
	for _, found in ipairs(late) do all[#all + 1] = found end
	-- (the page asked past the end, the list having got shorter: the first page)
	if resultsPage * MAX_RESULTS >= #all then resultsPage = 0 end
	for at = resultsPage * MAX_RESULTS + 1, math.min(#all, (resultsPage + 1) * MAX_RESULTS) do out[#out + 1] = all[at] end
	return out, math.max(0, #all - (resultsPage + 1) * MAX_RESULTS)
end

local function DrawResults()
	local list, more = Results()
	-- (more found than shown: their number on a last line, a button that shows the next page, the last one's coming
	-- back to the first; nothing found: said there, nothing to click)
	local none = query ~= "" and not list[1]
	local paged = more > 0 or resultsPage > 0
	local ground = ui.resultsGround
	ground:SetShown(query ~= "")
	ground:SetSize(SEARCH_WIDTH, (#list + ((paged or none) and 1 or 0)) * 23 + 1)
	if (paged or none) and not ui.resultsMore then
		ui.resultsMore = Skin.SmallButton(ground, "", function()
			resultsPage = resultsPage + 1
			DrawResults()
		end, function() return L.SEARCH_MORE_TIP end, 22)
	end
	if ui.resultsMore then
		ui.resultsMore:SetShown(paged or none)
		if paged or none then
			-- (nothing to click: out of the mouse's and the pad's reach)
			ui.resultsMore:EnableMouse(paged)
			ui.resultsMore.padIgnored = not paged
			ui.resultsMore:ClearAllPoints()
			ui.resultsMore:SetPoint("TOPLEFT", ground, "TOPLEFT", 0, -1 - #list * 23)
			ui.resultsMore:SetLabel(Skin.Colorize(none and L.NOTHING_FOUND or (more > 0 and "+" .. more or "<"), paged and "label" or "muted"))
			ui.resultsMore:SetWidth(SEARCH_WIDTH)
		end
	end
	ui.results = ui.results or {}
	for at = 1, MAX_RESULTS do
		local place = list[at]
		local row = ui.results[at]
		if place and not row then
			row = Skin.CardRow(ground)
			row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
			row:SetPoint("TOPLEFT", ground, "TOPLEFT", 0, -1 - (at - 1) * 23)
			row:SetPoint("RIGHT", ground, "RIGHT", 0, 0)
			ui.results[at] = row
		end
		if row then
			row.place = place
			row:Set(place and { text = place.name, glyph = false, onClick = function()
				ns.AtlasShow(place.map, place.x, place.y)
				-- (a point typed: followed, or one more step with Ctrl, a link with Shift, as every place)
				if place.point then ns.PlaceClick({ map = place.map, x = place.x, y = place.y }, nil, true) end
			end } or nil)
		end
	end
end

-- What is shown --------------------------------------------------------------------------------------------------------

local function DrawLayers()
	local moved = false
	for _, button in ipairs(ui.layers) do
		if button.key == "others" then
			-- (no other addon loaded, or the option off: no button, no room kept for it)
			local here = OthersOn()
			if (button.unavailable or false) == here then
				button.unavailable = not here
				button:SetShown(here)
				moved = true
			end
		end
		if button.key == "gather" then
			-- (no gathering trade, or no the Professions module: no button, no room kept for it)
			local here = ns.GatherAvailable()
			if (button.unavailable or false) == here then
				button.unavailable = not here
				button:SetShown(here)
				moved = true
			end
		end
		if button.key == "rares" then
			-- (no the Bestiary module with its rares: no button, no room kept for it)
			local here = RaresApi() ~= nil
			if (button.unavailable or false) == here then
				button.unavailable = not here
				button:SetShown(here)
				moved = true
			end
		end
		local on = Shown(button.key)
		button.icon:SetDesaturated(not on)
		button.icon:SetAlpha(on and 1 or 0.5)
		local c = Skin.COLORS[on and "text" or "muted"]
		button.word:SetTextColor(c[1], c[2], c[3])
	end
	-- (a button come or gone: the legend laid out again)
	if moved then ns.AtlasFitLegend() end
end

-- The legend, one small line along the bottom of the map: an icon and a word, a click to show or hide. Too narrow
-- for the words: the icons alone (the word under the mouse).
local function BuildLayers(side)
	local band = CreateFrame("Frame", nil, side)
	band:SetPoint("BOTTOMLEFT")
	band:SetPoint("BOTTOMRIGHT")
	band:SetHeight(LEGEND_HEIGHT)
	band:EnableMouse(true)
	local ground = band:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	-- (the game look: a plain dark band, without Wanderer's blue ink)
	if GameLook() then ground:SetColorTexture(0, 0, 0, 0.75) else ground:SetColorTexture(unpack(ns.VEIL)) end
	ui.legend = band
	ui.layers = {}
	for at, layer in ipairs(LAYERS) do
		local button = CreateFrame("Button", nil, band)
		button.key = layer[1]
		button:SetHeight(LEGEND_HEIGHT)
		button.icon = button:CreateTexture(nil, "ARTWORK")
		button.icon:SetSize(16, 16)
		button.icon:SetPoint("LEFT")
		button.icon:SetTexture(layer[3])
		if layer[3]:find("Icons\\") then button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
		button.word = Skin.Text(button, "GameTooltipTextSmall", "text")
		button.word:SetPoint("LEFT", button.icon, "RIGHT", 4, 0)
		button.word:SetText(L[layer[2]])
		button:SetScript("OnClick", function(self)
			local db = ns.AtlasDb()
			Skin.Play("click")
			if self.key == "gather" then return ns.GatherToggle() end
			Shown(self.key)
			db.layers[self.key] = not Shown(self.key)
			ns.AtlasRefresh()
		end)
		Skin.Tooltip(button, L[layer[2]], "ANCHOR_TOP")
		ui.layers[at] = button
	end
end

function ns.AtlasFitLegend()
	if not (ui and ui.layers) then return end
	local room = ui.legend:GetWidth()
	if not room or room <= 0 then room = ui.clip:GetWidth() end
	local widths, total = {}, 0
	for at, button in ipairs(ui.layers) do
		widths[at] = 16 + 4 + U.Measure(button.word, "GetStringWidth", 60)
		if not button.unavailable then total = total + widths[at] + LEGEND_GAP end
	end
	local words = total + LEGEND_GAP <= room
	local previous
	for at, button in ipairs(ui.layers) do
		button.word:SetShown(words)
		button:SetWidth(words and widths[at] or 16)
		button:ClearAllPoints()
		if not button.unavailable then
			if previous then button:SetPoint("LEFT", previous, "RIGHT", LEGEND_GAP, 0) else button:SetPoint("LEFT", ui.legend, "LEFT", LEGEND_GAP, 0) end
			previous = button
		end
	end
end

-- The route, along the bottom -------------------------------------------------------------------------------------------

-- A step dragged along the route: taken with the left button held, it follows the mouse (a copy of its chip), a
-- gold mark shows where it would go between two steps, it is put there when let go. The step itself fades in its
-- place meanwhile; dropped where it was, or the mouse let go off the route, nothing moves.
local dragging -- { row, from, target, ghost }
local DRAG_MARK_GAP = 2.5 -- (half the room between two chips: the mark stands in it)

-- The steps shown, in order (those the strip holds now).
local function ShownRows()
	local rows = {}
	for _, row in ipairs(ui.stepRows or {}) do
		if row:IsShown() and row.index then rows[#rows + 1] = row end
	end
	return rows
end

-- Where the dragged step would go: its new index, and the mark's place (x in the strip, from its left), nil off
-- the route.
local function DropPlace()
	if not dragging then return nil end
	local rows = ShownRows()
	if not rows[1] then return nil end
	local scale = ui.strip:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	cx, cy = cx / scale, cy / scale
	local bottom, top = ui.strip:GetBottom(), ui.strip:GetTop()
	-- (well above or below the route: let go there, nothing moves)
	if not (bottom and top) or cy < bottom - 30 or cy > top + 30 then return nil end
	local before = #rows + 1
	for at, row in ipairs(rows) do
		local left, right = row:GetLeft(), row:GetRight()
		if left and right and cx < (left + right) / 2 then
			before = at
			break
		end
	end
	local beforeIndex = rows[before] and rows[before].index or rows[#rows].index + 1
	local target = beforeIndex > dragging.from and beforeIndex - 1 or beforeIndex
	local stripLeft = ui.strip:GetLeft() or 0
	local x
	if rows[before] then x = (rows[before]:GetLeft() or 0) - DRAG_MARK_GAP else x = (rows[#rows]:GetRight() or 0) + DRAG_MARK_GAP end
	return target, x - stripLeft
end

local function DragUpdate()
	if not dragging then return end
	local scale = UIParent:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	dragging.ghost:ClearAllPoints()
	dragging.ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / scale, cy / scale + 4)
	local target, x = DropPlace()
	dragging.target = target
	-- (no mark where the step would stay where it is)
	local moves = target ~= nil and target ~= dragging.from
	ui.dropMark:SetShown(moves)
	if moves then
		ui.dropMark:ClearAllPoints()
		ui.dropMark:SetPoint("CENTER", ui.strip, "LEFT", x, 0)
	end
end

local function DragStart(row)
	if dragging or not row.index then return end
	if not ui.dropMark then
		ui.dropMark = ui.strip:CreateTexture(nil, "OVERLAY")
		local c = Skin.COLORS.gold
		ui.dropMark:SetColorTexture(c[1], c[2], c[3], 1)
		ui.dropMark:SetSize(2, 30)
	end
	if not ui.dragGhost then
		ui.dragGhost = Skin.SmallButton(UIParent, "")
		ui.dragGhost:SetFrameStrata("TOOLTIP")
		ui.dragGhost:EnableMouse(false)
		ui.dragGhost:SetAlpha(0.85)
	end
	ui.dragGhost:SetLabel(row.label or "")
	ui.dragGhost:Show()
	dragging = { row = row, from = row.index, ghost = ui.dragGhost }
	row:SetAlpha(0.3)
	if row.LockHighlight then row:LockHighlight() end
	Skin.HideTip(row, true)
	Skin.Play("click")
	ui.strip:SetScript("OnUpdate", DragUpdate)
	DragUpdate()
end

local function DragStop()
	if not dragging then return end
	local drag = dragging
	dragging = nil
	ui.strip:SetScript("OnUpdate", nil)
	drag.ghost:Hide()
	ui.dropMark:Hide()
	if drag.row.UnlockHighlight then drag.row:UnlockHighlight() end
	-- (the click the button would send as the mouse comes up: not a click, the end of a drag)
	drag.row.draggedAt = GetTime()
	if drag.target and drag.target ~= drag.from and ns.MoveStepTo(drag.from, drag.target) then
		Skin.Play("confirm")
	end
	ns.AtlasDrawStrip()
end

local function DrawStrip()
	local route = ns.Route()
	ui.stepRows = ui.stepRows or {}
	-- (a long route: as many steps as the width holds, MAX_STEPS at most, the one followed always among them, two done
	-- ones before it; the others by the two arrows, each saying how many steps it hides, a page at a time)
	local count = #route.steps
	if ui.stripCurrent ~= route.current then ui.stripFirst, ui.stripCurrent = nil, route.current end
	local first = ui.stripFirst and math.max(1, math.min(ui.stripFirst, count))
		or math.max(1, math.min((route.current or 1) - 2, count - MAX_STEPS + 1))
	-- (a narrow atlas: the steps that would run past the Clear button or the window's edge left out, from the last)
	local wide = ui.strip:GetWidth() or 0
	local room = wide > 0 and (wide - U.Measure(ui.stripTitle, "GetStringWidth", 60) - 10 - (ui.stripClear:GetWidth() or 0) - 10) or math.huge
	for slot = 1, MAX_STEPS do
		local at = first + slot - 1
		local step = route.steps[at]
		local row = ui.stepRows[slot]
		if step and not row then
			row = Skin.SmallButton(ui.strip, "", function(self, button)
				-- (the mouse let go at the end of a drag: no click)
				if self.draggedAt and GetTime() - self.draggedAt < 0.3 then return end
				if button == "RightButton" then return ns.RemoveStep(self.index) end
				ns.AtlasShow(self.step.map, self.step.x, self.step.y)
			end, function(self)
				return { self.step and self.step.title or "", ns.TipLine(U.UsingPad() and L.ATLAS_STEP_TIP_PAD or L.ATLAS_STEP_TIP, "blue") }
			end, 26)
			row:RegisterForDrag("LeftButton")
			row:SetScript("OnDragStart", DragStart)
			row:SetScript("OnDragStop", DragStop)
			row:HookScript("OnHide", function() if dragging and dragging.row == row then DragStop() end end)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row.padRight, row.padRightWord = true, L.PAD_REMOVE -- (the top button: its right click, the step taken off)
			ui.stepRows[slot] = row
		end
		if row and step then
			row.step, row.index = step, at
			row.label = (at == route.current and Skin.Colorize(at, "gold") or at) .. "  " .. U.Short(step.title, 22)
			row:SetLabel(row.label)
		end
	end
	-- (the steps that fit in the room: laid out from the title, the others hidden)
	local function Lay(space)
		local previous, shown, used = nil, 0, 0
		for slot = 1, MAX_STEPS do
			local step, row = route.steps[first + slot - 1], ui.stepRows[slot]
			if row then
				local fits = false
				if step then
					used = used + (row:GetWidth() or 0) + (shown > 0 and 5 or 0)
					fits = used <= space
				end
				row:SetShown(fits)
				if fits then
					row:SetAlpha(step.done and 0.55 or 1)
					row:ClearAllPoints()
					if previous then row:SetPoint("LEFT", previous, "RIGHT", 5, 0) else row:SetPoint("LEFT", ui.stripTitle, "RIGHT", 10, 0) end
					previous = row
					shown = shown + 1
				end
			end
		end
		return shown
	end
	ui.stripPrev:SetLabel("< " .. math.max(0, first - 1))
	ui.stripNext:SetLabel(math.max(0, count - first + 1) .. " >")
	local shown = Lay(room)
	if first > 1 or first + shown - 1 < count then
		-- (steps hidden: the arrows' room kept, the steps laid out again in what is left; none before the first page)
		local prev = first > 1 and (ui.stripPrev:GetWidth() or 0) + 10 or 0
		shown = Lay(room - prev - (ui.stripNext:GetWidth() or 0) - 10)
	end
	local before, after = first - 1, math.max(0, count - (first + shown - 1))
	ui.stripFirstNow, ui.stripShown = first, math.max(1, shown)
	ui.stripPrev:SetShown(before > 0)
	ui.stripNext:SetShown(after > 0)
	ui.stripNext:ClearAllPoints()
	ui.stripNext:SetPoint("RIGHT", ui.stripClear, "LEFT", -5, 0)
	ui.stripPrev:ClearAllPoints()
	ui.stripPrev:SetPoint("RIGHT", after > 0 and ui.stripNext or ui.stripClear, "LEFT", -5, 0)
	if before > 0 then ui.stripPrev:SetLabel("< " .. before) end
	if after > 0 then ui.stripNext:SetLabel(after .. " >") end
	local any = route.steps[1] ~= nil
	ui.stripEmpty:SetText(U.UsingPad() and L.ATLAS_ROUTE_EMPTY_PAD or L.ATLAS_ROUTE_EMPTY)
	ui.stripEmpty:SetShown(not any)
	ui.stripClear:SetShown(any)
end
ns.AtlasDrawStrip = DrawStrip

-- Building, refreshing --------------------------------------------------------------------------------------------------

-- The trail: the maps around the one shown, from the widest (the world) down to it, each a click away, the one
-- shown last, in its own color; a small chevron between two.
local TRAIL_MOST = 6
local TRAIL_GAP = 22 -- (between two crumbs: the chevron and its spaces)
local TRAIL_CUT = "..."
local function Crumb(n)
	local crumb = ui.crumbs[n]
	if crumb then return crumb end
	crumb = CreateFrame("Button", nil, ui.trail)
	crumb:SetHeight(20)
	crumb.text = Skin.Text(crumb, "GameTooltipHeaderText", "gold")
	crumb.text:SetPoint("LEFT")
	if crumb.text.SetWordWrap then crumb.text:SetWordWrap(false) end
	crumb:SetScript("OnEnter", function(self)
		if self.map then self.text:SetTextColor(Skin.RGB(self.hover)) end
		-- (a name cut short for the room: the whole of it under the mouse)
		local cut = self.full and (not self.text.IsTruncated or self.text:IsTruncated())
		if cut then
			local r, g, b = Skin.RGB(self.role)
			Skin.ShowTip(self, { { self.full, r, g, b } }, "ANCHOR_BOTTOM")
		end
	end)
	crumb:SetScript("OnLeave", function(self)
		self.text:SetTextColor(Skin.RGB(self.role))
		Skin.HideTip(self)
	end)
	crumb:SetScript("OnClick", function(self)
		if not self.map then return end
		Skin.Play("click")
		ns.AtlasSetMap(self.map, true)
	end)
	ui.crumbs[n] = crumb
	return crumb
end

local function DrawTrail(map, info)
	local chain = {}
	local id, at = map, type(info) == "table" and info or nil
	while id and at and #chain < TRAIL_MOST do
		table.insert(chain, 1, { id = id, name = Clean(at.name) or "?" })
		local parent = Clean(at.parentMapID)
		-- (up to the world: not the cosmos above it)
		local up = parent and parent ~= 0 and Safe(C_Map.GetMapInfo, parent)
		if not (type(up) == "table" and (Clean(up.mapType) or 0) >= 1) then break end
		id, at = parent, up
	end
	-- (the room up to the header's buttons: the widest maps give way from the left, the one shown and its nearest
	-- kept; the cut start an ellipsis, still a click to the widest map)
	local room = ui.TrailRoom and ui.TrailRoom()
	if room and #chain > 1 then
		local function Wide(name)
			local probe = Crumb(1).text
			probe:SetWidth(0)
			probe:SetText(name)
			return U.Measure(probe, "GetStringWidth", 60)
		end
		local widths, total = {}, -TRAIL_GAP
		for n, step in ipairs(chain) do
			widths[n] = Wide(step.name)
			total = total + widths[n] + TRAIL_GAP
		end
		if total > room then
			local widest = chain[1].id
			local ellipsis = Wide(TRAIL_CUT) + TRAIL_GAP
			local first = 1
			while first < #chain and total + ellipsis > room do
				total = total - widths[first] - TRAIL_GAP
				first = first + 1
			end
			local kept = { { id = widest, name = TRAIL_CUT } }
			for n = first, #chain do kept[#kept + 1] = chain[n] end
			chain = kept
		end
	end
	-- (the game look: the maps around in gold, the one shown in white; Wanderer's: around in the label's color, shown
	-- in gold)
	local game = GameLook()
	local around, shown = game and "gold" or "label", game and "text" or "gold"
	local previous
	local before = 0 -- (the width taken by the crumbs and chevrons before this one)
	for n, step in ipairs(chain) do
		local last = n == #chain
		local crumb = Crumb(n)
		crumb.map = not last and step.id or nil
		crumb.role, crumb.hover = last and shown or around, shown
		crumb.text:SetWidth(0)
		crumb.text:SetText(step.name)
		crumb.text:SetTextColor(Skin.RGB(crumb.role))
		local width = U.Measure(crumb.text, "GetStringWidth", 60)
		-- (the map shown, too long even alone: the room left, its name cut by the game with "...", whole on hover;
		-- never a stop on a controller's way, as before)
		crumb.full, crumb.padIgnored = nil, nil
		if last and room and before + width > room then
			width = math.max(20, room - before)
			crumb.text:SetWidth(width)
			crumb.full, crumb.padIgnored = step.name, true
		end
		crumb:SetWidth(width)
		before = before + width + TRAIL_GAP
		crumb:EnableMouse(not last or crumb.full ~= nil)
		crumb:ClearAllPoints()
		local mark = ui.crumbMarks[n]
		if previous then
			if not mark then
				mark = Skin.Glyph(ui.trail, "chevron", 10)
				ui.crumbMarks[n] = mark
			end
			mark:SetVertexColor(Skin.RGB("muted"))
			mark:ClearAllPoints()
			mark:SetPoint("LEFT", previous, "RIGHT", 6, 0)
			mark:Show()
			crumb:SetPoint("LEFT", mark, "RIGHT", 6, 0)
		else
			if mark then mark:Hide() end
			crumb:SetPoint("LEFT", ui.trail, "LEFT", 0, 0)
		end
		crumb:Show()
		previous = crumb
	end
	for n = #chain + 1, #ui.crumbs do
		ui.crumbs[n]:Hide()
		if ui.crumbMarks[n] then ui.crumbMarks[n]:Hide() end
	end
	ui.mapName = ui.crumbs[#chain] and ui.crumbs[#chain].text or ui.mapName
end

function ns.AtlasDrawHeader()
	local map = ns.AtlasMap()
	local info = map and Safe(C_Map.GetMapInfo, map)
	DrawTrail(map, info)
	ui.walkButton:SetLabel(Skin.Colorize(L.ATLAS_WALK, ns.AtlasDb().walk and "gold" or "text"))
end

function ns.AtlasRefresh()
	if not ui then return end
	ReadPins()
	ns.AtlasKeepChosen()
	ns.AtlasDrawPins()
	ns.AtlasDrawPanel()
	ns.AtlasDrawZones()
	DrawLayers()
	DrawStrip()
	DrawResults()
	ns.AtlasDrawHeader()
end

function ns.AtlasMapChanged()
	chosen, autoChosen, letGo = nil, false, false
	local map = ns.AtlasMap()
	if not ui then return end
	if Far(map) then ZoneLabels(map) else
		for _, label in ipairs(ui.zones or {}) do
			label:Hide()
			label.x = nil
		end
	end
	ns.AtlasRefresh()
	ns.AtlasFollow()
end

local listening
local refreshSoon, landStale
function ns.AtlasListen(on)
	-- (closed: a quest its sheet could not show is asked again next time)
	if not on then
		wipe(noSheet)
		ns.ForgetGameOffers()
		Z.GiveMapBack()
	end
	if not listening then
		listening = CreateFrame("Frame")
		refreshSoon = U.Debounce(0.15, function()
			local window = ns.AtlasFrame()
			if window and window:IsShown() then
				if landStale then ns.AtlasDrawLand() end
				ns.AtlasRefresh()
			end
			landStale = nil
		end)
		listening:SetScript("OnEvent", function(_, event, again)
			if event == "MAP_EXPLORATION_UPDATED" then landStale = true end
			if event == "QUEST_POI_UPDATE" and not Z.AreasIn() then return end
			if event == "QUESTLINE_UPDATE" and Clean(again) then ns.ForgetGameOffers() end
			refreshSoon()
		end)
	end
	U.Hear(listening, { "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "SUPER_TRACKING_CHANGED", "MAP_EXPLORATION_UPDATED", "QUESTLINE_UPDATE", "QUEST_POI_UPDATE", "MINIMAP_UPDATE_TRACKING" }, on and true or false)
end

local function Button(parent, word, tip, run)
	return Skin.SmallButton(parent, word, run, tip)
end

function ns.AtlasBuildContent(window, margin, top, rightWidth, strip)
	ui = ns.AtlasUI()
	-- (the zones' layers on the canvas: the surface of all of them (it fades in), its outline, the quests that stand out)
	ui.zoneSets = { Z.NewSet(), Z.NewSet() }
	Z.Activate(ui.zoneSets[1])
	ui.zoneSets[2].layer:SetAlpha(0)
	ui.litLayer = CreateFrame("Frame", nil, ui.world)
	ui.litLayer:SetAllPoints(ui.world)
	ui.litLayer:SetFrameLevel(ui.zoneLayer:GetFrameLevel() + 2)
	ui.litPool = CreateTexturePool(ui.litLayer, "ARTWORK", 1)
	ui.litLines = {}
	-- The heading: where you are looking, as a trail of the maps around it (each a click away), the quiet actions.
	-- (the game look: the trail and the actions on one line under the game's bar, level with the cog; its title in
	-- the bar, the trail from the window's edge)
	local gameLine = GameLook()
	ui.trail = CreateFrame("Frame", nil, window)
	ui.trail:SetSize(1, 20)
	ui.trail:SetPoint("TOPLEFT", window, "TOPLEFT", margin + (gameLine and 0 or HEADER_LEFT), gameLine and -4 or (-margin - 8))
	ui.crumbs, ui.crumbMarks = {}, {}
	local gameMap = Button(window, L.ATLAS_GAME_MAP, L.ATLAS_GAME_MAP_DESC, function() ns.AtlasToGameMap() end)
	gameMap:SetPoint("TOPRIGHT", window, "TOPRIGHT", -80, gameLine and -3 or -8)
	gameMap.padBinding = function()
		local map = _G.WorldMapFrame
		return not (map and map:IsShown()) and "TOGGLEWORLDMAP" or nil
	end
	ui.walkButton = Button(window, L.ATLAS_WALK, L.ATLAS_WALK_DESC, function() ns.AtlasWalk() end)
	ui.walkButton:SetPoint("RIGHT", gameMap, "LEFT", -6, 0)
	local routes = Button(window, L.ATLAS_ROUTE_WINDOW, L.ATLAS_ROUTE_WINDOW_DESC, function() ns.Toggle() end)
	routes:SetPoint("RIGHT", ui.walkButton, "LEFT", -6, 0)
	-- (the trail's room: from its start to the buttons, a little air kept; the window resized, drawn again)
	local trailLeft = margin + (gameLine and 0 or HEADER_LEFT)
	function ui.TrailRoom()
		local wide = U.Measure(window, "GetWidth", nil)
		if not wide then return nil end
		local buttons = 80 + 6 + 6
		for _, button in ipairs({ gameMap, ui.walkButton, routes }) do buttons = buttons + (U.Measure(button, "GetWidth", 0) or 0) end
		return wide - trailLeft - buttons - 12
	end
	window:HookScript("OnSizeChanged", function() if ns.AtlasMap and ns.AtlasMap() then ns.AtlasDrawHeader() end end)

	-- Over the map: one search at the top, the legend along the bottom (what lets the clicks through to the map).
	-- (the window's, over the map: what the controller's cross reaches, the map itself left out of it)
	local side = CreateFrame("Frame", nil, window)
	side:SetAllPoints(ui.clip)
	side:SetFrameLevel(ui.overlay:GetFrameLevel() + 90)
	ui.side = side
	ui.search = Skin.CreateInput(side, nil, 40, { hint = L.ATLAS_SEARCH, onChange = function(input, typed)
		if not typed then return end
		query = input:GetText() or ""
		resultsPage = 0
		DrawResults()
	end })
	ui.search:SetPoint("TOPLEFT", 8, -8)
	ns.AtlasFitSearch()
	-- (what it finds: over the map, on a ground of its own)
	ui.resultsGround = CreateFrame("Frame", nil, side)
	ui.resultsGround:SetPoint("TOPLEFT", ui.search, "BOTTOMLEFT", 0, -2)
	ui.resultsGround:EnableMouse(true)
	local resultsTint = ui.resultsGround:CreateTexture(nil, "BACKGROUND")
	resultsTint:SetAllPoints()
	if gameLine then resultsTint:SetColorTexture(0, 0, 0, 0.85) else resultsTint:SetColorTexture(ns.VEIL[1], ns.VEIL[2], ns.VEIL[3], 0.95) end
	Skin.Edges(ui.resultsGround, Skin.RGB("gold", 0.3))
	ui.resultsGround:Hide()
	BuildLayers(side)

	-- On the right: one place at a time.
	local card = CreateFrame("Frame", nil, window)
	card:SetPoint("TOPRIGHT", window, "TOPRIGHT", -margin, -top)
	card:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin, margin + strip)
	card:SetWidth(rightWidth)
	ui.card = card
	ui.kicker = Skin.Text(card, "GameTooltipTextSmall", "kicker")
	ui.tabs = Skin.Tabs(card, { { "map", L.ATLAS_TAB_MAP }, { "journal", L.ATLAS_TAB_JOURNAL }, { "places", L.DUNGEONS } }, function(view) ns.AtlasSetPanel(view, true) end)
	ui.tabs:SetPoint("TOPLEFT", 0, 0)
	-- (the game look: the game's tabs stand on its divider, the panel's page under it)
	if gameLine then
		local base = Skin.Rule(card)
		base:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -30)
		base:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, -30)
	end
	ui.kicker:SetPoint("TOPLEFT", 0, -TABS_HEIGHT - 2)
	ui.kicker:SetWidth(rightWidth - 30)
	ui.kicker:SetJustifyH("LEFT")
	ui.backButton = Skin.GlyphButton(card, "back", 12, L.ATLAS_BACK, function()
		-- (a creature's habitat: gone, the map back as you had it)
		if HabitatHere() then return ns.AtlasHabitat(nil) end
		chosen, letGo = nil, true
		ns.AtlasDrawPanel()
		ns.AtlasDrawZones()
		ns.AtlasDrawPins()
	end)
	ui.backButton:SetPoint("TOPRIGHT", 0, -TABS_HEIGHT)
	ui.placeTitle = Skin.Text(card, "GameTooltipHeaderText", "gold")
	ui.placeTitle:SetPoint("TOPLEFT", ui.kicker, "BOTTOMLEFT", 0, -4)
	ui.placeTitle:SetWidth(rightWidth)
	ui.placeTitle:SetJustifyH("LEFT")
	ui.chip, ui.chip2 = Skin.Chip(card), Skin.Chip(card)
	ui.chip:SetPoint("TOPLEFT", ui.placeTitle, "BOTTOMLEFT", 0, -6)
	ui.chip2:SetPoint("LEFT", ui.chip, "RIGHT", 5, 0)
	-- Spoken reads the quest aloud
	ui.voice = Skin.SpokenButton(card, function() return ChosenQuest() end, 16)
	ui.voice:SetPoint("TOPRIGHT", ui.placeTitle, "BOTTOMRIGHT", 0, -3)
	ui.about = Skin.Text(card, "GameTooltipTextSmall", "soft")
	ui.about:SetPoint("TOPLEFT", ui.placeTitle, "BOTTOMLEFT", 0, -27)
	ui.about:SetWidth(rightWidth)
	ui.about:SetJustifyH("LEFT")
	ui.objectives = Skin.Text(card, "GameTooltipTextSmall", "text")
	ui.objectives:SetPoint("TOPLEFT", ui.about, "BOTTOMLEFT", 0, -6)
	ui.objectives:SetWidth(rightWidth)
	ui.objectives:SetJustifyH("LEFT")
	ui.objectives:SetJustifyV("TOP")
	ui.rewards = CreateFrame("Frame", nil, card)
	ui.rewards:SetPoint("BOTTOMLEFT", 0, 104)
	ui.rewards:SetPoint("BOTTOMRIGHT", 0, 104)
	ui.rewards:SetHeight(REWARD_SIZE)
	ui.objectives:SetPoint("BOTTOMLEFT", ui.rewards, "TOPLEFT", 0, 8)
	ui.textHover = CreateFrame("Frame", nil, card)
	ui.textHover:EnableMouse(true)
	ui.textHover.padTip = true -- (a controller stops on it to read it)
	Skin.Tooltip(ui.textHover, function()
		if ui.objectives:IsShown() and not (ui.objectives.IsTruncated and ui.objectives:IsTruncated()) then return nil end
		return { chosen and chosen.title or "", { ui.objectives:GetText() or "", Skin.RGB("text") } }
	end, "ANCHOR_LEFT")
	ui.textHover:Hide()
	ui.rewardIcons = {}
	ui.rewardMoney = Skin.Text(ui.rewards, "GameTooltipTextSmall", "text")
	ui.rewardMoney:SetPoint("RIGHT")
	-- The journal, and this map's list of quests: two lists of one same kind (a search above, the lines, a scroll).
	ui.journal = CreateFrame("Frame", nil, card)
	ui.journal:SetPoint("TOPLEFT", 0, -TABS_HEIGHT)
	ui.journal:SetPoint("BOTTOMRIGHT")
	ui.journalRows = {}
	lists.journal = BuildList(ui.journal, ui.journalRows)
	ui.journalEmpty = lists.journal.empty
	ui.listTop = CreateFrame("Frame", nil, card)
	ui.listTop:SetHeight(1)
	ui.listTop:SetPoint("TOPLEFT", ui.placeTitle, "BOTTOMLEFT", 0, -52)
	ui.listTop:SetPoint("TOPRIGHT", ui.placeTitle, "BOTTOMRIGHT", 0, -52)
	ui.mapList = CreateFrame("Frame", nil, card)
	ui.mapList:SetPoint("TOPLEFT", ui.listTop, "BOTTOMLEFT")
	ui.mapList:SetPoint("BOTTOMRIGHT")
	lists.map = BuildList(ui.mapList, ui.rows)
	-- (the dungeons and raids, each to its own map)
	ui.places = CreateFrame("Frame", nil, card)
	ui.places:SetPoint("TOPLEFT", 0, -TABS_HEIGHT)
	ui.places:SetPoint("BOTTOMRIGHT")
	lists.places = BuildList(ui.places, {}, L.ATLAS_PLACE_SEARCH)
	ui.lists = lists
	ui.goButton = Skin.Button(card, L.GO_THERE, function() if ui.current then ns.GoTo(ui.current) end end, "main")
	ui.goButton:SetPoint("BOTTOMLEFT", 0, 62)
	ui.goButton:SetWidth(rightWidth)
	ui.addButton = Skin.SmallButton(card, L.ATLAS_ADD_STEP, function()
		if ui.current then ns.AddStep(ui.current.map, ui.current.x, ui.current.y, ui.current.title) end
	end, L.ATLAS_ADD_STEP_DESC)
	ui.addButton:SetPoint("BOTTOMLEFT", 0, 34)
	ui.noteButton = Skin.SmallButton(card, L.ATLAS_NOTE, function()
		if ui.current then ns.NoteCard(ui.current.map, ui.current.x, ui.current.y, chosen and chosen.note) end
	end, L.ATLAS_NOTE_DESC)
	ui.noteButton:SetPoint("LEFT", ui.addButton, "RIGHT", 6, 0)
	ui.removeButton = Skin.SmallButton(card, L.ATLAS_REMOVE_STEP, function() ns.AtlasRemove(chosen) end)
	ui.removeButton:SetPoint("LEFT", ui.noteButton, "RIGHT", 6, 0)
	ui.removeButton:Hide()
	ui.openButton = Skin.SmallButton(card, L.ATLAS_OPEN_QUEST, function()
		if chosen then ns.OpenQuest(chosen.quest) end
	end, L.ATLAS_OPEN_QUEST_DESC)
	ui.openButton:SetPoint("BOTTOMLEFT", 0, 6)
	ui.planButton = Skin.SmallButton(card, L.ATLAS_DUNGEON_PLAN, function(self)
		if self.map then ns.AtlasSetMap(self.map, true) end
	end, L.ATLAS_DUNGEON_PLAN_DESC)
	ui.planButton:SetPoint("BOTTOMLEFT", 0, 6)
	ui.shareButton = Skin.SmallButton(card, L.ATLAS_SHARE, function()
		if chosen and chosen.quest then ShareQuest(chosen.quest) end
	end, L.ATLAS_SHARE_DESC)
	ui.shareButton:SetPoint("LEFT", ui.openButton, "RIGHT", 6, 0)
	ui.abandonButton = Skin.SmallButton(card, L.ABANDON, function()
		if chosen and chosen.quest then AbandonQuest(chosen.quest, chosen.title) end
	end, L.ATLAS_ABANDON_DESC)
	ui.abandonButton:SetPoint("BOTTOMRIGHT", 0, 6)

	-- Below: the route.
	ui.strip = CreateFrame("Frame", nil, window)
	ui.strip:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", margin, margin)
	ui.strip:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin - 14, margin)
	ui.strip:SetHeight(strip - 8)
	ui.stripTitle = Skin.Caps(ui.strip, L.ATLAS_ROUTE, "kicker")
	ui.stripTitle:SetPoint("LEFT")
	ui.stripEmpty = Skin.Text(ui.strip, "GameTooltipTextSmall", "muted")
	ui.stripEmpty:SetPoint("LEFT", ui.stripTitle, "RIGHT", 12, 0)
	ui.stripEmpty:SetText(L.ATLAS_ROUTE_EMPTY)
	ui.stripClear = Skin.SmallButton(ui.strip, L.ATLAS_CLEAR, function() ns.ClearAsked() end)
	ui.stripClear:SetPoint("RIGHT")
	-- (the arrows of a long route: the steps hidden before, after; a page's jump, never past the ends)
	ui.stripPrev = Skin.SmallButton(ui.strip, "<", function()
		-- (the first page holds a step more, without this arrow: two steps from it, it is that page)
		local back = (ui.stripFirstNow or 1) - (ui.stripShown or 1)
		ui.stripFirst = back > 2 and back or 1
		DrawStrip()
	end, function() return L.ATLAS_STEPS_MORE end)
	ui.stripNext = Skin.SmallButton(ui.strip, ">", function()
		ui.stripFirst = (ui.stripFirstNow or 1) + (ui.stripShown or 1)
		DrawStrip()
	end, function() return L.ATLAS_STEPS_MORE end)
	ui.stripPrev:Hide()
	ui.stripNext:Hide()

	-- On the map: the zoom, where the mouse is.
	local zoomBox = CreateFrame("Frame", nil, window)
	ui.zoomBox = zoomBox
	zoomBox:SetSize(78, 26)
	zoomBox:SetPoint("TOPRIGHT", ui.clip, "TOPRIGHT", -6, -6)
	zoomBox:SetFrameLevel(ui.overlay:GetFrameLevel() + 90)
	local plus = Skin.GlyphButton(zoomBox, "plus", 14, L.ATLAS_ZOOM_IN, function() ns.AtlasNotch(1) end)
	plus:SetPoint("LEFT")
	local minus = Skin.GlyphButton(zoomBox, "minus", 14, L.ATLAS_ZOOM_OUT, function() ns.AtlasNotch(-1) end)
	minus:SetPoint("LEFT", plus, "RIGHT", 2, 0)
	local whole = Skin.GlyphButton(zoomBox, "home", 14, L.ATLAS_ZOOM_ALL, function() ns.AtlasReset() end)
	whole:SetPoint("LEFT", minus, "RIGHT", 2, 0)
	local foot = CreateFrame("Frame", nil, ui.clip)
	foot:SetPoint("BOTTOMLEFT", 8, LEGEND_HEIGHT + 3)
	foot:SetPoint("BOTTOMRIGHT", -8, LEGEND_HEIGHT + 3)
	foot:SetHeight(16)
	foot:SetFrameLevel(ui.overlay:GetFrameLevel() + 90)
	ui.coords = Skin.Text(foot, "GameTooltipTextSmall", "text")
	ui.coords:SetPoint("LEFT")
	local help = Skin.Help(window, L.ATLAS_HELP, "HEADING")
	-- (a controller: its own keys, not the mouse's)
	if help then help:HookScript("OnEnter", function(self) if U.UsingPad() then Skin.ShowTip(self, L.ATLAS_HELP_PAD, "ANCHOR_BOTTOM") end end) end

	ui.glow = ui.world:CreateTexture(nil, "ARTWORK", nil, 2)
	ui.glow:SetBlendMode("ADD")
	ui.glow:SetAlpha(0.45)
	ui.glow:Hide()

	-- You, your group, your corpse: over everything.
	-- (above the pins, under the search and the legend)
	local marks = CreateFrame("Frame", nil, ui.overlay)
	marks:SetAllPoints()
	marks:SetFrameLevel(ui.overlay:GetFrameLevel() + 80)
	ui.you = marks:CreateTexture(nil, "OVERLAY", nil, 3)
	ui.you:SetSize(YOU_SIZE, YOU_SIZE)
	ui.you:SetTexture(ARROW_ICON)
	-- You, at a glance: one thin golden circle around the arrow, a darker line under it for any map behind.
	ui.youRing = CreateFrame("Frame", nil, marks)
	ui.youRing:SetAllPoints()
	Ring(ui.youRing, ui.you, YOU_RING, { { 3, 0, 0, 0, 0.55, 1 }, { 1.4, GOLD[1], GOLD[2], GOLD[3], 1, 2 } })
	-- The group: made as they come (a raid has up to 39 others), each a disc in its class colour on a dark edge,
	-- its name under the mouse.
	ui.party = {}
	ui.memberHolder = marks
	-- Your corpse: plain to see over any map, the skull alone (its own dark edge), above the other marks.
	ui.corpse = CreateFrame("Frame", nil, marks)
	ui.corpse:SetSize(24, 24)
	ui.corpse:SetFrameLevel(marks:GetFrameLevel() + 30)
	local skull = ui.corpse:CreateTexture(nil, "ARTWORK")
	skull:SetAllPoints()
	-- (the game's skull: the minimap's sheet holds no corpse at the place once used, it drew a strip of icons)
	skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
	ui.corpse:Hide()
	ui.marks = { ui.you, ui.corpse }
	for at = 1, 4 do ns.AtlasMember(at) end
end

-- The game asked ahead of time -------------------------------------------------------------------------------------
-- After the login, a change of zone, a quest taken or an objective gone forward, the quests of the map you are on, then of the
-- other maps of your journal, are asked softly with the atlas closed (a hundred and fifty cells a frame at most, a millisecond),
-- so that it opens at once. Nothing in a fight, on a flight, in a loading screen, or with the atlas off. A silence is never
-- kept: the dump says what came of it.
function Z.Now() return _G.GetTime and _G.GetTime() or 0 end

function Z.AdvanceOn()
	return ns.On() and ns.Settings().atlas and true or false
end

function Z.AdvanceWanted()
	if not Z.AdvanceOn() then return false end
	if InCombatLockdown() or (UnitOnTaxi and UnitOnTaxi("player")) or Z.loading then return false end
	local window = ns.AtlasFrame and ns.AtlasFrame()
	return not (window and window:IsShown())
end

-- What is to be asked: { map, quest, game, wide, tall }, the map you are on first.
function Z.AdvanceList()
	local maps, seen = {}, {}
	local function Note(map)
		if map and map ~= 0 and not seen[map] and #maps < 8 then
			seen[map] = true
			maps[#maps + 1] = map
		end
	end
	Note(C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player")))
	local log = C_QuestLog
	if log and log.GetNumQuestLogEntries and log.GetInfo then
		for at = 1, Clean(Safe(log.GetNumQuestLogEntries)) or 0 do
			local info = Safe(log.GetInfo, at)
			if type(info) == "table" and not Clean(info.isHeader) and Clean(info.questID) then Note(QuestMapOf(Clean(info.questID))) end
		end
	end
	local list = {}
	for _, map in ipairs(maps) do
		local columns, rows
		if not Far(map) then columns, rows = Z.GridOf(map) end
		if columns then
			for _, quest in ipairs(QuestsOn(map)) do
				if not quest.done then
					list[#list + 1] = { quest = quest.id, wide = columns, tall = rows,
						game = { x = quest.x, y = quest.y, map = map, advance = true, key = Z.GameKey(map, quest.id, ns.AtlasProgress(quest.id), columns, rows, nil) } }
				end
			end
		end
	end
	return list
end

-- A frame of the driver: a slice of the work, stopped at once when the game says so.
function Z.AdvanceStep()
	local advance = Z.advance
	-- (the atlas turned off meanwhile: nothing more asked, no frame spent)
	if not Z.AdvanceOn() then advance.dirty, advance.list, advance.queue = nil, nil, {} end
	if not (advance.dirty or advance.list) then
		if Z.driver then Z.driver:SetScript("OnUpdate", nil) end
		return
	end
	if not Z.AdvanceWanted() then return end
	if advance.dirty then
		if Z.Now() < advance.at then return end
		advance.dirty, advance.list = nil, Z.AdvanceList()
	end
	local saved, savedCap, clock = Z.queue, Z.cap, _G.debugprofilestop
	local started = clock and clock()
	Z.tick, Z.framed, Z.queue, Z.cap = Z.tick + 1, 0, advance.queue, 100
	local ok = pcall(function()
		while true do
			if not advance.queue[1] then
				local item = advance.list and table.remove(advance.list, 1)
				if not item then
					advance.list = nil
					Z.GiveMapBack()
					return
				end
				if not Z.shapes[item.game.key] then table.insert(advance.queue, Z.ShapeWork(item.quest, item.game, item.wide, item.tall, { 1, 3 }, 0)) end
			end
			if advance.queue[1] then table.remove(advance.queue, 1)() end
			if Z.hold or Z.framed >= Z.cap or (clock and clock() - started > 1) then return end
		end
	end)
	Z.hold, Z.queue, Z.cap = nil, saved, savedCap
	if not ok then advance.list, advance.queue = nil, {} end
end

Z.advance = { queue = {} }
function ns.AtlasAdvanceStart()
	if Z.driver or not CreateFrame then return end
	Z.driver = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED" }) do
		pcall(Z.driver.RegisterEvent, Z.driver, event)
	end
	Z.driver:SetScript("OnEvent", function(_, event) Z.AdvanceEvent(event) end)
	-- (the per frame step is set only while there is work: AdvanceEvent sets it, AdvanceStep takes it off)
end

function Z.AdvanceEvent(event)
	if event == "LOADING_SCREEN_ENABLED" then
		Z.loading = true
		return
	elseif event == "LOADING_SCREEN_DISABLED" then
		Z.loading = nil
	end
	if not Z.AdvanceOn() then return end
	Z.advance.dirty, Z.advance.at = true, Z.Now() + (event == "PLAYER_ENTERING_WORLD" and 6 or 3)
	if Z.driver then Z.driver:SetScript("OnUpdate", Z.AdvanceStep) end
end
ns.AtlasAdvanceEvent, ns.AtlasAdvanceStep = Z.AdvanceEvent, Z.AdvanceStep

function ns.AtlasZoneWork() return { frames = Z.stats.frames, maxCells = Z.stats.maxUnits, maxMs = Z.stats.maxMs, computed = Z.stats.computed, reused = Z.stats.reused, queued = #Z.queue, drawn = Z.stats.drawn,
	sampled = Z.stats.sampled, samples = Z.stats.samples, sampleMs = Z.stats.sampleMs } end

-- The zones' grid as it stands (the tests, the dump): { wide, tall, union = cell -> height }.
function ns.AtlasZoneGrid() return zones and { wide = zones.wide, tall = zones.tall, union = zones.union, step = zones.step } or nil end

function ns.AtlasDumpContent(out)
	out.pins = #pins
	out.zones = zones and true or false
	-- (what the zones cost: frames of work, the most cells a frame did, the most milliseconds, quests worked out and kept)
	out.zoneWork = ns.AtlasZoneWork()
	-- (each quest's zone: where it comes from (jeu: the game's shape, donnees: our data, point: a disc round the game's one point),
	-- how many cells, the milliseconds the game was asked for, the looks it took, whether the frame was made)
	out.shapeFrame = Z.frame and true or false
	out.frame = Z.FrameInfo()
	-- (the time from the atlas' opening to the first drawing of the zones, then to the last; the game asked ahead of time)
	out.timing = { first = Z.firstDraw, last = Z.lastDraw }
	out.advance = { asked = Z.stats.advanced, found = Z.stats.advanceFound, left = Z.advance.list and #Z.advance.list or 0 }
	out.shapes = {}
	for id, info in pairs(zones and zones.quests or {}) do
		local from = info.source
		out.shapes[tostring(id)] = from and ("%s cells=%d tries=%d passes=%d asked=%d ms=%.1f raw=%s frame=%s%s"):format(from.from, from.cells or 0, from.tries or 0,
			from.passes or 0, from.asked or 0, from.ms or 0, tostring(from.raw), tostring(from.frame), from.why and (" why=" .. from.why) or "") or "none"
	end
	-- (the game asked now at the point of each quest it places on the map, the atlas open or not)
	out.probes = {}
	local at = ns.AtlasMap() or out.here
	for number, quest in ipairs(at and not Far(at) and QuestsOn(at) or {}) do
		if number > 6 then break end
		out.probes[tostring(quest.id)] = Z.Probe(at, quest.id, quest.x, quest.y)
	end
	local map = ns.AtlasMap()
	out.questsShown = map and #QuestsOn(map) or 0
	-- (the route's line: why it is drawn or not)
	local route = ns.Route()
	local dots = 0
	for _, dot in ipairs(ui and ui.dots or {}) do if dot:IsShown() then dots = dots + 1 end end
	out.route = { current = route.current, layer = Shown("route") and true or false, habitat = HabitatHere() and true or false,
		you = youAt and (youAt[1] .. "," .. youAt[2]) or "none", dots = dots, steps = {}, line = ns.atlasLine }
	for number, step in ipairs(route.steps) do
		local x, y
		if map then x, y = OnThisMap(step, map) end
		out.route.steps[number] = ("%s %s,%s done=%s here=%s"):format(tostring(step.map), tostring(step.x), tostring(step.y),
			tostring(step.done), x and (x .. "," .. y) or "off")
	end
end
