local _, ns = ...

-- The maps WoW Forever ships but never shows (Underground_Data.lua): its dungeons' floors and its caves. Answered
-- here as the game answers for its own maps (ns.MapAPI: C_Map's questions, ours or the game's), so the atlas draws
-- them, glides into a cave from its zone and places you on them like any other map. Our numbers sit far above the
-- game's (dungeon floors 100000 +, caves 200000 +): the game's own maps go straight to the game.

local W = Wanderer
local Util = W and W.Util
local Safe, Clean = Util and Util.Safe, Util and Util.Clean
local DATA = ns.UNDERGROUND or { dungeons = {}, caves = {}, names = {} }
local LAYER = { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256, minScale = 1, maxScale = 2.14 }
local DUNGEON_TYPE, CAVE_TYPE = 4, 5 -- (Enum.UIMapType.Dungeon, Micro)

local UG = {}
ns.Underground = UG

-- Each dungeon floor: { instance, floor index, the dungeon's floors, its zone, box, tiles }.
local floorsOf = {}
for instance, dungeon in pairs(DATA.dungeons) do
	local list = {}
	for index, floor in ipairs(dungeon.floors) do list[index] = floor.id end
	for index, floor in ipairs(dungeon.floors) do
		floorsOf[floor.id] = { instance = instance, index = index, floors = list, zone = dungeon.zone, box = floor.box, tiles = floor.tiles }
	end
end
local function Cave(id) return DATA.caves[id] end
local function Floor(id) return floorsOf[id] end

function UG.Ours(id) return type(id) == "number" and (floorsOf[id] ~= nil or DATA.caves[id] ~= nil) end
function UG.IsDungeon(id) return floorsOf[id] ~= nil end
function UG.IsCave(id) return DATA.caves[id] ~= nil end

-- A dungeon's first floor, by its instance's number (nil: no map of it).
function UG.FirstFloor(instance)
	local dungeon = DATA.dungeons[instance]
	return dungeon and dungeon.floors[1] and dungeon.floors[1].id or nil
end

-- Each dungeon's and raid's area (its name and its levels are the core's: Util.AreaName, ZoneLevels), by its instance.
local AREAS = { [33] = 209, [34] = 717, [36] = 1581, [43] = 718, [47] = 1717, [48] = 719, [70] = 1517, [90] = 133, [109] = 1417, [129] = 722,
	[189] = 796, [209] = 978, [229] = 1583, [230] = 1584, [249] = 2159, [289] = 2057, [309] = 1977, [329] = 2017, [349] = 2100, [389] = 2437,
	[409] = 2717, [429] = 2557, [469] = 2677, [509] = 3429, [531] = 3428, [533] = 3456 }
UG.AREAS = AREAS

-- Every dungeon and raid, the lowest first, for the atlas's list: { name, raid, low, high, floor (its first floor, nil: no map of it),
-- door (its entrance, as ns.Doors gives it, nil: not known) }. One with neither a map nor a door is left out: nothing to show.
function UG.Places()
	local floors, doors, list = {}, {}, {}
	for instance, area in pairs(AREAS) do floors[area] = UG.FirstFloor(instance) end
	for _, door in ipairs(ns.Doors()) do
		if door.area then doors[door.area] = door end
	end
	for _, place in ipairs(W.ZoneLevels() or {}) do
		local floor, door = floors[place.area], doors[place.area]
		if place.kind ~= "zone" and (floor or door) then
			local name = Util.AreaName(place.area) or door and door.name or UG.Names(floor)
			if name then
				list[#list + 1] = { name = name, raid = place.kind == "raid", low = place.low, high = place.high, floor = floor, door = door }
			end
		end
	end
	table.sort(list, function(a, b)
		if a.low ~= b.low then return a.low < b.low end
		if a.high ~= b.high then return a.high < b.high end
		return a.name < b.name
	end)
	return list
end

-- The place's name and the floor's (nil on a place with one floor), in the client's language.
function UG.Names(id)
	local names = DATA.names[id]
	if not names then return nil end
	local floors = UG.Floors(id)
	return names[1], floors and #floors > 1 and names[2] or nil
end

-- The floors of a place (dungeon or cave, in the game's order) and this one's index among them.
function UG.Floors(id)
	local floor = Floor(id)
	if floor then return floor.floors, floor.index end
	local cave = Cave(id)
	if cave then
		for index, other in ipairs(cave.floors) do
			if other == id then return cave.floors, index end
		end
		return cave.floors, 1
	end
end

-- The dungeon behind a door (its name as the Quests module says it, the zone it stands in): its floor to open (the one
-- last looked at there, else the first), nil when it has no map. The name is matched as the game says it in your
-- language (GetRealZoneText of the instance), or within it (a wing: "Scarlet Monastery Graveyard"), in its zone.
local function Plain(text)
	if type(text) ~= "string" or text == "" then return nil end
	local plain = text:lower():gsub("^the ", ""):gsub("^les? ", ""):gsub("^la ", "")
	return plain
end
-- How well a name the game or our tables give matches the door's: 2 the same, 1 within it (the longest wins), else 0.
local function Score(wanted, said)
	said = Plain(said)
	if not said then return 0 end
	if wanted == said then return 2 end
	return wanted:find(said, 1, true) and 1 + #said / 1000 or 0
end
-- (each dungeon's names, read from the game once: the instances in a fixed order, the same answer every time)
local doorNames
local function DoorNames()
	if doorNames then return doorNames end
	doorNames = {}
	for instance, dungeon in pairs(DATA.dungeons) do
		local own = DATA.names[dungeon.floors[1].id]
		doorNames[#doorNames + 1] = { instance = instance, zone = dungeon.zone, own = own and own[1],
			real = GetRealZoneText and Clean(Safe(GetRealZoneText, instance)) or nil }
	end
	table.sort(doorNames, function(a, b) return a.instance < b.instance end)
	return doorNames
end
function UG.DungeonForDoor(name, zone, lastFloor)
	local wanted = Plain(name)
	if not wanted then return nil end
	-- (the best match; in its zone first, Blackrock Mountain's doors standing between two zones)
	local found, best = nil, 0
	for _, entry in ipairs(DoorNames()) do
		local score = math.max(Score(wanted, entry.real), Score(wanted, entry.own)) + (entry.zone == zone and 0.5 or 0)
		if score >= 1 and score > best then found, best = entry.instance, score end
	end
	if not found then return nil end
	if lastFloor and Floor(lastFloor) and Floor(lastFloor).instance == found then return lastFloor end
	return DATA.dungeons[found].floors[1].id
end

-- The zone around a place (a dungeon's entrance, a cave's mouth).
function UG.Zone(id)
	local floor, cave = Floor(id), Cave(id)
	return floor and floor.zone or cave and cave.zone or nil
end

-- The cave at a point of a zone (0 to 1), its first floor; nil elsewhere.
function UG.CaveAt(zone, x, y)
	if not (zone and x and y) then return nil end
	local best, size
	for id, cave in pairs(DATA.caves) do
		local r = cave.rect
		if cave.zone == zone and cave.floors[1] == id and x >= r[1] and x <= r[2] and y >= r[3] and y <= r[4] then
			local area = (r[2] - r[1]) * (r[4] - r[3])
			if not size or area < size then best, size = id, area end
		end
	end
	return best
end

-- Where you stand in a dungeon (yards, from the game), nil when the game keeps it (or you are elsewhere).
local function InInstance(instance)
	local y, x, z, where = Safe(UnitPosition, "player")
	y, x, z, where = Clean(y), Clean(x), Clean(z), Clean(where)
	if type(y) ~= "number" or type(x) ~= "number" or where ~= instance then return nil end
	-- (UnitPosition's first answer is the world's north axis, the tables' X)
	return y, x, z
end
-- Your place on one of ours (0 to 1), nil when it cannot be told.
local function PlayerOn(id)
	local cave = Cave(id)
	if cave then
		local position = Safe(C_Map.GetPlayerMapPosition, cave.zone, "player")
		if not position or Util.IsSecret(position) then return nil end
		local x, y = Safe(position.GetXY, position)
		x, y = Clean(x), Clean(y)
		if not (x and y) then return nil end
		local r = cave.rect
		return (x - r[1]) / (r[2] - r[1]), (y - r[3]) / (r[4] - r[3])
	end
	local floor = Floor(id)
	if not floor then return nil end
	local X, Y = InInstance(floor.instance)
	if not X then return nil end
	local b = floor.box
	-- box: world, u0, v0, u1, v1, x0, y0, z0, x1, y1, z1
	local u = b[2] + (b[10] - Y) / (b[10] - b[7]) * (b[4] - b[2])
	local v = b[3] + (b[9] - X) / (b[9] - b[6]) * (b[5] - b[3])
	return u, v
end
UG.PlayerOn = PlayerOn -- (tests)

-- Whether a point of the world is inside a floor's box: the floor you stand on. (The height counts only when the game
-- gives one: an addon is told 0.)
local function Holds(box, X, Y, Z)
	return X >= box[6] and X <= box[9] and Y >= box[7] and Y <= box[10] and (not Z or Z == 0 or (Z >= box[8] and Z <= box[11]))
end

-- The map of the place where you are now, when it is one of ours: the dungeon you are in (the floor you stand on,
-- else the one last looked at, else its first), or the cave you are inside (the floor last looked at there, else its
-- first: the game says no floor in a cave). lastCave: { [a cave's first floor] = the floor last looked at }. Nil elsewhere.
function UG.WhereYouAre(lastFloor, lastCave)
	local name, kind, _, _, _, _, _, instance = Safe(GetInstanceInfo)
	instance = Clean(instance)
	if Clean(name) and Clean(kind) ~= "none" and instance and DATA.dungeons[instance] then
		local X, Y, Z = InInstance(instance)
		local floors = DATA.dungeons[instance].floors
		if X then
			-- (boxes can overlap: the narrowest that holds you)
			local best, size
			for _, floor in ipairs(floors) do
				local b = floor.box
				if Holds(b, X, Y, Z) then
					local area = (b[9] - b[6]) * (b[10] - b[7])
					if not size or area < size then best, size = floor.id, area end
				end
			end
			if best then return best end
		end
		if lastFloor and Floor(lastFloor) and Floor(lastFloor).instance == instance then return lastFloor end
		return floors[1].id
	end
	-- A cave: indoors, inside its place on the zone.
	if not Clean(Safe(IsIndoors)) then return nil end
	local zone, x, y = Util.HereOnMap()
	if not zone then return nil end
	local cave = UG.CaveAt(zone, x, y)
	local seen = cave and type(lastCave) == "table" and lastCave[cave]
	if seen and Cave(seen) and Cave(seen).floors[1] == cave then return seen end
	return cave
end

-- C_Map's questions, ours answered here -----------------------------------------------------------------------------

local Position = {}
Position.__index = Position
function Position:GetXY() return self.x, self.y end

local API = setmetatable({}, { __index = function(_, key) return C_Map and C_Map[key] end })
ns.MapAPI = API

function API.GetMapInfo(id)
	if not UG.Ours(id) then return C_Map.GetMapInfo(id) end
	local name = UG.Names(id)
	return { mapID = id, name = name or "", parentMapID = UG.Zone(id) or 0, mapType = UG.IsCave(id) and CAVE_TYPE or DUNGEON_TYPE, flags = 0 }
end

function API.GetMapArtLayers(id)
	if not UG.Ours(id) then return C_Map.GetMapArtLayers(id) end
	return { LAYER }
end

function API.GetMapArtLayerTextures(id, layer)
	if not UG.Ours(id) then return C_Map.GetMapArtLayerTextures(id, layer) end
	local place = Floor(id) or Cave(id)
	return place.tiles
end

function API.GetMapArtBackgroundAtlas(id)
	if UG.Ours(id) then return nil end
	return C_Map.GetMapArtBackgroundAtlas and C_Map.GetMapArtBackgroundAtlas(id)
end

-- Where a cave lies on its zone (or on what is around that zone): its rectangle; a dungeon has none (it fades in).
function API.GetMapRectOnMap(id, on)
	local cave = Cave(id)
	if cave then
		local r = cave.rect
		if on == cave.zone then return r[1], r[2], r[3], r[4] end
		local x0, x1, y0, y1 = Safe(C_Map.GetMapRectOnMap, cave.zone, on)
		x0, x1, y0, y1 = Clean(x0), Clean(x1), Clean(y0), Clean(y1)
		if not (x0 and x1 and y0 and y1) then return nil end
		return x0 + r[1] * (x1 - x0), x0 + r[2] * (x1 - x0), y0 + r[3] * (y1 - y0), y0 + r[4] * (y1 - y0)
	end
	if UG.Ours(id) or UG.Ours(on) then return nil end
	return C_Map.GetMapRectOnMap(id, on)
end

function API.GetMapInfoAtPosition(id, x, y)
	if UG.Ours(id) then return API.GetMapInfo(id) end
	return C_Map.GetMapInfoAtPosition(id, x, y)
end

function API.GetMapChildrenInfo(id, ...)
	if UG.Ours(id) then return {} end
	return C_Map.GetMapChildrenInfo(id, ...)
end

function API.GetPlayerMapPosition(id, unit)
	if not UG.Ours(id) then return C_Map.GetPlayerMapPosition(id, unit) end
	if unit ~= "player" then return nil end
	local x, y = PlayerOn(id)
	if not (x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	return setmetatable({ x = x, y = y }, Position)
end

-- Diagnostic (/wmaps atlas dump, with the atlas's own): whether the game loads each picture of ours (SetTexture says it),
-- where the game says you stand (inside a dungeon an addon may be told nothing), and the map that would open now.
function UG.Dump(out)
	local probe = UG.probe or UIParent:CreateTexture(nil, "BACKGROUND")
	UG.probe = probe
	probe:Hide()
	local checked, failed = 0, {}
	local function Check(id, tiles)
		for _, file in ipairs(tiles) do
			checked = checked + 1
			local ok, loaded = pcall(probe.SetTexture, probe, file)
			if not (ok and loaded ~= false) then failed[#failed + 1] = id .. ":" .. file end
		end
	end
	for id, floor in pairs(floorsOf) do Check(id, floor.tiles) end
	for id, cave in pairs(DATA.caves) do Check(id, cave.tiles) end
	probe:SetTexture(nil)
	local y, x, z, instance = Safe(UnitPosition, "player")
	local name, kind, _, _, _, _, _, instanceID = Safe(GetInstanceInfo)
	out.underground = { pictures = checked, missing = failed, instance = Clean(instanceID), instanceName = Clean(name),
		instanceKind = Clean(kind), position = { Clean(y), Clean(x), Clean(z), Clean(instance) },
		indoors = Clean(Safe(IsIndoors)) and true or false, opens = UG.WhereYouAre() }
end
