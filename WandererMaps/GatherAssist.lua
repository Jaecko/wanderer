local _, ns = ...
local L = ns.L

-- The gathering assistant: what is known of each place where an herb or a vein may grow, so the minimap does not lie.
-- The data (the Professions module) only says where a node MAY be: the game turns its nodes over a set of possible places,
-- and only some are taken at a time. So each place has a state:
--   possible   the data's word alone: a small pale dot, never a big icon;
--   confirmed  you, or one of your characters, gathered there: the real icon;
--   taken      you gathered it just now: hidden for a while (herbs come back sooner than veins), then "perhaps back";
--   empty      you walked right up to it, facing it, and the game's own soft interaction offered nothing: it pales a while.
-- What a gathering teaches (the spell, then the loot, then where you stand) confirms the nearest known place, or makes a
-- new one (the places of Forever the data does not have). All of it is the account's (the world is shared), bounded in
-- size. Nothing here changes a game setting: the soft interaction is only read.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local DEFAULTS = { gatherFree = 22, gatherNear = 30, gatherMost = 15, gatherRespawn = 10, gatherEmpty = true }
local SAME_SPOT, SAME_FOR = 2, 60 -- yards and seconds: gathered again without a step aside, it is the same node (a vein struck again, a loot opened again)
local MERGE = 7 -- yards: a gathering strictly closer than this to a known place is that place (not wider: the second node of a cluster is its own)
local DEDUPE = 8 -- yards: two places this close are one stop of a tour
local EMPTY_SECONDS = 300 -- a place seen empty stays pale this long
local BACK_FACTOR = 6 -- after the hidden time, "perhaps back" lasts this many times as long, then the timer is forgotten
local ORE_FACTOR = 2 -- veins come back later than herbs
local CAPS = { seen = 4000, taken = 400, empty = 300, places = 800 }
local SOFT_RANGE, SOFT_DWELL, SOFT_CONE = 4, 2, 0.6 -- yards, seconds, radians: how close, how long and how squarely you face it
local TOUR_MOST = 24 -- the stops of a tour
local EDGE_SHARE = 0.9 -- (the minimap: nothing past this share of its radius, never glued to the edge)
-- The spells of a gathering (the ranks of Herb Gathering and of Mining); others are found by the name of these.
local SPELLS = { [2366] = "herb", [2368] = "herb", [3570] = "herb", [11993] = "herb", [2575] = "ore", [2576] = "ore", [3564] = "ore", [10248] = "ore" }

-- The settings ---------------------------------------------------------------------------------------------------

-- One of the gathering settings of this character (the default when it is not written).
function ns.GatherSetting(key)
	local settings = ns.Settings()
	local value = settings and settings[key]
	if value == nil then return DEFAULTS[key] end
	return value
end

local function Number(key)
	return tonumber(ns.GatherSetting(key)) or DEFAULTS[key]
end

-- The clock (seconds): the game's server time; a test may move it.
local function Now()
	if ns.gatherClock then return ns.gatherClock() end
	return (rawget(_G, "GetServerTime") or time)()
end

-- What is kept ---------------------------------------------------------------------------------------------------

-- The account's table (all characters: the world is shared): places learned, places confirmed, timers.
local store
local function Store()
	if store and store == (WandererMapsAccountDB or {}).gather then return store end
	if type(WandererMapsAccountDB) ~= "table" then WandererMapsAccountDB = {} end
	store = U.Sub(WandererMapsAccountDB, "gather")
	for key in pairs(CAPS) do U.Sub(store, key) end
	return store
end

-- A table kept to a size: past its cap, the oldest go (each value is a time, or a record with .t).
local function Trim(list, cap)
	local count = 0
	for _ in pairs(list) do count = count + 1 end
	if count <= cap then return end
	local ages = {}
	for key, value in pairs(list) do ages[#ages + 1] = { key, type(value) == "table" and value.t or value } end
	table.sort(ages, function(a, b) return (tonumber(a[2]) or 0) < (tonumber(b[2]) or 0) end)
	for index = 1, count - cap + math.floor(cap / 10) do
		if ages[index] then list[ages[index][1]] = nil end
	end
end

-- A place's key: its map, what grows there and where (to a thousandth of the map).
function ns.GatherKey(map, item, x, y)
	return ("%d:%d:%d:%d"):format(tonumber(map) or 0, tonumber(item) or 0, math.floor((tonumber(x) or 0) * 1000 + 0.5), math.floor((tonumber(y) or 0) * 1000 + 0.5))
end

-- How long a place stays hidden once you gathered it (seconds), by its kind.
local function Hidden(spot)
	return Number("gatherRespawn") * 60 * (spot.kind == "ore" and ORE_FACTOR or 1)
end

-- Where a place stands: "confirmed", "possible", "taken" (hidden), "back" (taken before, perhaps back) or "empty".
function ns.GatherState(spot, now)
	local data = Store()
	local key = spot.key
	now = now or Now()
	local took = key and data.taken[key]
	if took then
		local age, hidden = now - took, Hidden(spot)
		if age < hidden then return "taken" end
		if age < hidden * (1 + BACK_FACTOR) then return "back" end
	end
	local void = key and data.empty[key]
	if void and now - void < EMPTY_SECONDS then return "empty" end
	if spot.learned or (key and data.seen[key]) then return "confirmed" end
	return "possible"
end

-- What each item is (herb or ore, its rank, its name), from the Professions module (asked once it answers).
local kinds
local function Kinds()
	if kinds then return kinds end
	local api = _G.WandererProfessions
	local ok, found = pcall(function() return type(api) == "table" and api.GatherKinds and api.GatherKinds() end)
	if ok and type(found) == "table" and next(found) then kinds = found end
	return kinds or {}
end

-- The places you and your characters found that the data does not have, on a map, as spots for your trades.
function ns.GatherLearnedOn(map)
	local out = {}
	local data = Store()
	local jobs = {}
	for _, job in ipairs(ns.GatherJobList()) do jobs[job.kind == 1 and "herb" or "ore"] = job end
	local known = Kinds()
	for key, place in pairs(data.places) do
		local info = type(place) == "table" and place.map == map and known[place.item]
		local job = info and jobs[info.kind]
		if job and info.skill <= job.rank then
			out[#out + 1] = { kind = info.kind, item = place.item, name = info.name or tostring(place.item), job = job.name, skill = info.skill,
				x = place.x, y = place.y, reachable = true, learned = true, key = key }
		end
	end
	return out
end

-- The places of the map you are on, each with its place in the world (read once; asked again when anything changed).
local worldMap, worldList
function ns.GatherForget() worldMap, worldList = nil, nil end
local function World(map)
	if map == worldMap and worldList then return worldList end
	local list = {}
	for _, spot in ipairs(ns.GatherSpotsIn(map)) do
		local wx, wy, instance = ns.WorldOf(map, spot.x, spot.y)
		if wx then
			spot.world = { wx, wy, instance }
			list[#list + 1] = spot
		end
	end
	worldMap, worldList = map, list
	return list
end

-- The places around you (the map you are on), with their world place; nothing while the one switch is off.
function ns.GatherWorldSpots()
	if not ns.GatherOn() then return {} end
	local map = Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	return map and World(map) or {}
end

-- A change of state, shown: the minimap and the atlas draw again.
local function Changed()
	ns.GatherForget()
	if ns.RefreshMinimap then ns.RefreshMinimap() end
	local window = ns.AtlasFrame and ns.AtlasFrame()
	if window and window:IsShown() and ns.AtlasRefresh then ns.AtlasRefresh() end
end

-- The tour stop that was this place is over (gathered, or seen empty): the next one is followed.
-- Another stop of the tour on this place (not the one followed) is marked done, so it is passed when the tour gets there.
local function Advance(key)
	local step = ns.CurrentStep and ns.CurrentStep()
	if step and step.gatherKey == key then return ns.NextStep() end
	local marked = false
	for _, other in ipairs(ns.Route and ns.Route().steps or {}) do
		if other.gatherKey == key and not other.done then other.done, marked = true, true end
	end
	if marked and ns.Changed then ns.Changed() end
end

-- Learning ---------------------------------------------------------------------------------------------------------

-- A gathering of an item at a place (at: { map, x, y (the map's), wx, wy, instance (the world's) }): the nearest known
-- place of that item within MERGE yards is confirmed and taken, else a new place is learned there. True when kept.
local lastNode -- the last one kept: { key, item, wx, wy, t }
function ns.GatherHarvested(item, at)
	local info = Kinds()[tonumber(item)]
	if not (info and type(at) == "table" and at.map) then return false end
	-- (a gathering of one kind never teaches a place of the other: an ore dropped by a creature after an herb)
	if at.kind and at.kind ~= info.kind then return false end
	local data = Store()
	local now = Now()
	local node = lastNode
	if node and node.item == item and at.wx and node.wx and now >= node.t and now - node.t <= SAME_FOR and (data.seen[node.key] or data.places[node.key])
		and (at.wx - node.wx) ^ 2 + (at.wy - node.wy) ^ 2 <= SAME_SPOT * SAME_SPOT then
		data.taken[node.key] = now
		node.t = now
		return true
	end
	local best, bestSquared = nil, MERGE * MERGE
	if at.wx then
		for _, spot in ipairs(World(at.map)) do
			local w = spot.world
			if spot.item == item and (w[3] == nil or at.instance == nil or w[3] == at.instance) then
				local squared = (w[1] - at.wx) ^ 2 + (w[2] - at.wy) ^ 2
				-- (a place already taken is not the one gathered now)
				if squared < bestSquared and ns.GatherState(spot, now) ~= "taken" then best, bestSquared = spot, squared end
			end
		end
	end
	local key = best and best.key
	if not key then
		-- (no known place: a new one, where you stand)
		if not (at.x and at.y) then return false end
		key = ns.GatherKey(at.map, item, at.x, at.y)
		data.places[key] = { map = at.map, x = math.floor(at.x * 10000 + 0.5) / 10000, y = math.floor(at.y * 10000 + 0.5) / 10000, item = tonumber(item), t = now }
		Trim(data.places, CAPS.places)
	end
	data.seen[key] = now
	data.taken[key] = now
	data.empty[key] = nil
	Trim(data.seen, CAPS.seen)
	Trim(data.taken, CAPS.taken)
	lastNode = { key = key, item = item, wx = at.wx, wy = at.wy, t = now }
	Advance(key)
	Changed()
	return true
end

-- A place seen empty (your own look, the soft interaction offering nothing).
function ns.GatherSeenEmpty(spot)
	if not (spot and spot.key) then return end
	local data = Store()
	data.empty[spot.key] = Now()
	Trim(data.empty, CAPS.empty)
	Advance(spot.key)
	Changed()
end

-- What the minimap shows --------------------------------------------------------------------------------------------

-- The places to draw now: { { spot, state, alpha } }, the nearest ones. list: the places with their world place;
-- at: { x, y, instance, radius (yards the minimap reaches), half (its radius in pixels) }. Nothing within the clear
-- circle around your arrow nor within the distance chosen (the true point of the game's own tracking is left to
-- show), fading as it comes near; nothing past the edge's share; the taken ones are hidden.
function ns.GatherPick(list, at)
	local out = {}
	-- (a minimap whose size is not known yet: the game's usual 140 pixels across)
	local half, radius = tonumber(at.half) or 0, tonumber(at.radius) or 0
	if half <= 0 then half = 70 end
	if radius <= 0 then return out end
	local free, near, most = Number("gatherFree"), Number("gatherNear"), math.max(1, math.floor(Number("gatherMost")))
	local yardsPerPixel = radius / half
	local now = Now()
	local reach = radius * EDGE_SHARE
	for _, spot in ipairs(list) do
		local w = spot.world
		if w[3] == nil or at.instance == nil or w[3] == at.instance then
			local dx, dy = w[1] - at.x, w[2] - at.y
			local squared = dx * dx + dy * dy
			-- (squared first: the root only for the few within reach)
			if squared <= reach * reach then
				local yards = math.sqrt(squared)
				local pixels = yards / yardsPerPixel
				-- (fading in from each limit over half as far again)
				local fade = math.min(free > 0 and math.max(0, (pixels - free) / (free * 0.5)) or 1, near > 0 and math.max(0, (yards - near) / (near * 0.5)) or 1, 1)
				if fade > 0.02 then
					local state = ns.GatherState(spot, now)
					if state ~= "taken" then
						-- (on purpose: the confirmed ones count as nearer, they are the ones worth the walk and show the real icons)
						out[#out + 1] = { spot = spot, state = state, alpha = fade, rank = state == "confirmed" and yards * 0.5 or yards }
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.rank < b.rank end)
	for index = #out, most + 1, -1 do out[index] = nil end
	return out
end

-- The minimap's pins ------------------------------------------------------------------------------------------------

local BACK_TINT = { 1, 0.82, 0.35 }
-- On the minimap the game draws its own blips for the herbs and veins its tracking finds, and a frame of ours always
-- lies over them (a child of the minimap is drawn after the minimap's own picture, and one below it would be hidden by
-- the map). So a mark of ours is a thin hollow ring: its hole (78 percent of its width, 14 pixels at least) lets a blip
-- of the game show whole, the mark standing round it; with no blip, the ring still says where to go. The state shows in
-- the width and the opacity (confirmed bolder, seen empty the quietest), the kind in the tint (the real icons stay on
-- the atlas). The pins take no mouse, so the game's own tip for its blip still shows. A dark ring a pixel wider outside
-- it keeps it readable on snow or sand.
ns.GATHER_RING = "Interface\\AddOns\\WandererMaps\\Media\\GatherRing"
ns.GATHER_RING_HOLE = 0.78
local RING_SIZE = { confirmed = 22, back = 20, possible = 18, empty = 18 }
local RING_EXTRA = 2
ns.GATHER_RING_ALPHA = 0.55
ns.GATHER_ALPHA = { possible = 0.6, possibleFar = 0.4, back = 0.7, empty = 0.35, confirmed = 0.9, confirmedFar = 0.65 }

-- A pin dressed for a place and its state: a ring (see above) tinted by the kind, sized and faded by the state.
function ns.GatherDress(pin, spot, state, alpha)
	local look = state .. ":" .. tostring(spot.kind) .. ":" .. tostring(spot.reachable) .. ":" .. W.ColorMode()
	if pin.look ~= look then
		pin.look = look
		local size = RING_SIZE[state] or RING_SIZE.possible
		local tint = state == "back" and BACK_TINT or not spot.reachable and W.Skin.SCREEN_COLORS.muted or ns.GatherTint(spot.kind)
		pin:SetSize(size, size)
		if pin.ring then pin.ring:SetSize(size + RING_EXTRA, size + RING_EXTRA) end
		pin.icon:SetTexture(ns.GATHER_RING)
		pin.icon:SetTexCoord(0, 1, 0, 1)
		pin.icon:SetVertexColor(tint[1], tint[2], tint[3], 1)
		pin.icon:SetDesaturated(false)
	end
	local A = ns.GATHER_ALPHA
	local base = state == "confirmed" and (spot.reachable and A.confirmed or A.confirmedFar) or state == "back" and A.back or state == "empty" and A.empty or (spot.reachable and A.possible or A.possibleFar)
	pin:SetAlpha(base * alpha)
end

-- The events ---------------------------------------------------------------------------------------------------------

local pending, looted -- a gathering cast just now ({ kind, at, place }), the loot just opened ({ items, at })
local softSeen = false -- the game's soft interaction has offered something this session (so its silence means something)
local tick, held, heldKey = 0, 0, nil -- the look's clock, how long the same place has been faced, and which
local names -- the gathering spells' names (a rank not in SPELLS is found by them)

local judged = {} -- the spell ids already judged: id -> kind, or false (not a gathering)
local function SpellKind(id)
	if SPELLS[id] then return SPELLS[id] end
	if judged[id] ~= nil then return judged[id] or nil end
	if not names then
		names = {}
		for known, kind in pairs({ [2366] = "herb", [2575] = "ore" }) do
			local name = C_Spell and C_Spell.GetSpellName and Clean(Safe(C_Spell.GetSpellName, known))
			if type(name) == "string" then names[name] = kind end
		end
	end
	local name = C_Spell and C_Spell.GetSpellName and Clean(Safe(C_Spell.GetSpellName, id))
	if type(name) ~= "string" then return nil end
	judged[id] = names[name] or false
	return names[name]
end

-- Where you stand now: the world's place and the map's.
local function Standing()
	local at = {}
	local px, py, here = ns.Here()
	at.wx, at.wy, at.instance = px, py, here
	at.map, at.x, at.y = U.HereOnMap()
	-- (the map's own place unknown: the map alone still lets a known place be found by where you stand in the world)
	if not at.map then at.map = Clean(Safe(C_Map.GetBestMapForUnit, "player")) end
	return at
end

local function OnSpell(unit, _, spellId)
	if unit ~= "player" then return end
	-- (the cheap checks first: the switch and a gathering trade, then the ids already judged)
	if not ns.GatherOn() then return end
	local kind = SpellKind(tonumber(spellId) or 0)
	if not kind then return end
	pending = { kind = kind, at = Now(), place = Standing() }
	pending.place.kind = kind
	if looted and math.abs(pending.at - looted.at) <= 6 then
		local items, place = looted.items, pending.place
		pending, looted = nil, nil
		for _, item in ipairs(items) do if ns.GatherHarvested(item, place) then return end end
	end
end

local function OnLoot()
	local items = {}
	for slot = 1, tonumber(Clean(Safe(GetNumLootItems))) or 0 do
		local link = Clean(Safe(GetLootSlotLink, slot))
		local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		if id and Kinds()[id] then items[#items + 1] = id end
	end
	if not items[1] then looted, pending = nil, nil return end
	looted = { items = items, at = Now() }
	if pending and math.abs(pending.at - looted.at) <= 6 then
		local place = pending.place
		pending, looted = nil, nil
		for _, item in ipairs(items) do if ns.GatherHarvested(item, place) then return end end
	end
end

-- The soft interaction offered a thing (or nothing): what it offered only counts once it has offered something.
local function OnSoft(_, now)
	-- (a thing to gather, a game object: a creature or a door offered says nothing of a node out of reach)
	local guid = Clean(now)
	if type(guid) == "string" and guid:find("^GameObject") then softSeen = true end
	held, heldKey = 0, nil
end

-- Whether the game's soft interaction is on (its setting is only read, never written).
local function SoftOn()
	local value = Clean(Safe(GetCVar, "softTargetInteract"))
	return value ~= nil and tostring(value) ~= "0"
end

-- A look at the places right before you: facing one within a few yards and the game offers nothing to gather, for a
-- moment: it looks empty. Quiet in combat, on a mount in the air, or when the game never offered anything.
local function Watch(elapsed)
	tick = tick + elapsed
	if tick < 0.25 then return end
	local gap = tick
	tick = 0
	-- (a cast that gave no loot teaches nothing later)
	if pending and Now() - pending.at > 6 then pending = nil end
	local function Rest() held, heldKey = 0, nil end
	if not (softSeen and ns.GatherSetting("gatherEmpty") and ns.GatherOn()) then return Rest() end
	if Clean(Safe(InCombatLockdown)) or Clean(Safe(UnitAffectingCombat, "player")) or Clean(Safe(IsFlying)) or not SoftOn() then return Rest() end
	-- (nor dead or a ghost, casting, nor on a flight path: the game offers nothing then)
	if Clean(Safe(UnitIsDeadOrGhost, "player")) or Clean(Safe(UnitCastingInfo, "player")) or Clean(Safe(UnitChannelInfo, "player")) or Clean(Safe(UnitOnTaxi, "player")) then return Rest() end
	local px, py, here = ns.Here()
	local facing = Clean(Safe(GetPlayerFacing))
	if Clean(Safe(UnitExists, "softinteract")) or not (px and facing) then return Rest() end
	-- (the nearest place within reach and in front of you, one not gathered nor seen empty already)
	local found, foundAt = nil, SOFT_RANGE
	for _, spot in ipairs(ns.GatherWorldSpots()) do
		local w = spot.world
		-- (a place out of your rank's reach is not one the game would offer)
		if spot.reachable ~= false and math.abs(w[1] - px) <= SOFT_RANGE and math.abs(w[2] - py) <= SOFT_RANGE then
			local angle, yards = ns.VectorFrom(px, py, here, w[1], w[2], w[3])
			if angle and yards <= foundAt and math.abs((angle - facing + math.pi) % (2 * math.pi) - math.pi) <= SOFT_CONE then
				local state = ns.GatherState(spot)
				if state ~= "taken" and state ~= "empty" then found, foundAt = spot, yards end
			end
		end
	end
	if not found or found.key ~= heldKey then
		held, heldKey = 0, found and found.key or nil
		return
	end
	held = held + gap
	if held >= SOFT_DWELL then
		held, heldKey = 0, nil
		ns.GatherSeenEmpty(found)
	end
end
ns.GatherWatch = Watch

-- Registered once the Maps module starts (nothing is listened to before).
function ns.InitGatherAssist()
	local events = CreateFrame("Frame")
	-- (your own spells only: the game says every unit's otherwise)
	if not (events.RegisterUnitEvent and pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")) then
		pcall(events.RegisterEvent, events, "UNIT_SPELLCAST_SUCCEEDED")
	end
	for _, event in ipairs({ "LOOT_OPENED", "PLAYER_SOFT_INTERACT_CHANGED", "PLAYER_ENTERING_WORLD" }) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", function(_, event, ...)
		-- (nothing in a fight that costs: a cheap check first)
		if event == "UNIT_SPELLCAST_SUCCEEDED" then OnSpell(...)
		elseif event == "LOOT_OPENED" then OnLoot()
		elseif event == "PLAYER_SOFT_INTERACT_CHANGED" then OnSoft(...)
		else ns.GatherForget() pending, looted, held, heldKey = nil, nil, 0, nil end
	end)
	events:SetScript("OnUpdate", function(_, elapsed) Watch(elapsed) end)
	-- (another colour-vision mode: the rings and the dots painted again)
	W.OnColorMode(function() ns.GatherChanged() end)
end

-- The tour ----------------------------------------------------------------------------------------------------------------

local function Clock()
	local stop = rawget(_G, "debugprofilestop")
	if stop then return stop() end
	return os and os.clock and os.clock() * 1000 or 0
end

-- A tour ordered: from your place, each stop the nearest from the last, then the crossings undone (2-opt) for a while,
-- as a loop that ends near where it began. stops: { { wx, wy } }; start: { wx, wy }. The stops' order (indexes).
function ns.GatherOrder(start, stops)
	local nodes = { start }
	for _, stop in ipairs(stops) do nodes[#nodes + 1] = stop end
	local count = #nodes
	local function Gap(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
	local order, left = { 1 }, {}
	for index = 2, count do left[index] = true end
	while #order < count do
		local last, best, bestAt = nodes[order[#order]], math.huge, nil
		for index in pairs(left) do
			local gap = Gap(last, nodes[index])
			if gap < best or (gap == best and bestAt and index < bestAt) then best, bestAt = gap, index end
		end
		order[#order + 1] = bestAt
		left[bestAt] = nil
	end
	-- (a loop: undone the crossings where reversing a stretch shortens it, with the start fixed; bounded in time)
	local began, improved, rounds = Clock(), true, 0
	while improved and rounds < 60 and Clock() - began < 20 do
		improved = false
		rounds = rounds + 1
		for i = 2, count - 1 do
			for j = i + 1, count do
				local a, b = nodes[order[i - 1]], nodes[order[i]]
				local c, d = nodes[order[j]], nodes[order[j % count + 1]]
				if Gap(a, c) + Gap(b, d) < Gap(a, b) + Gap(c, d) - 1e-9 then
					local low, high = i, j
					while low < high do
						order[low], order[high] = order[high], order[low]
						low, high = low + 1, high - 1
					end
					improved = true
				end
			end
		end
	end
	local out = {}
	for index = 2, count do out[#out + 1] = order[index] - 1 end
	return out
end

-- The tour is the route: its stops are the gathering ones.
function ns.GatherTourActive()
	for _, step in ipairs(ns.Route().steps) do if step.gather then return true end end
	return false
end

-- A tour of the map's places: the confirmed ones first, the others near you after, the gathered and the seen-empty
-- left out, ordered as a loop from where you stand, laid as the route (asked first when a route is followed).
-- Returns the steps made, 0 when there is nothing to visit, -1 when the question was asked.
function ns.GatherTour(map)
	map = tonumber(map)
	if not (map and ns.GatherOn()) then return 0 end
	local px, py, here = ns.Here()
	local pool = {}
	for _, spot in ipairs(World(map)) do
		local w = spot.world
		local state = ns.GatherState(spot)
		if state ~= "taken" and state ~= "empty" and spot.reachable ~= false and (not (px and here and w[3]) or w[3] == here) then
			local gap = px and math.sqrt((w[1] - px) ^ 2 + (w[2] - py) ^ 2) or 0
			pool[#pool + 1] = { spot = spot, confirmed = state == "confirmed", gap = gap, wx = w[1], wy = w[2] }
		end
	end
	table.sort(pool, function(a, b)
		if a.confirmed ~= b.confirmed then return a.confirmed end
		if a.gap ~= b.gap then return a.gap < b.gap end
		return a.spot.key < b.spot.key
	end)
	local chosen = {}
	for _, entry in ipairs(pool) do
		if #chosen >= TOUR_MOST then break end
		local twin = false
		for _, other in ipairs(chosen) do
			if (other.wx - entry.wx) ^ 2 + (other.wy - entry.wy) ^ 2 < DEDUPE * DEDUPE then twin = true break end
		end
		if not twin then chosen[#chosen + 1] = entry end
	end
	if not chosen[1] then
		W.Print(L.GATHER_TOUR_NONE)
		return 0
	end
	local start = px and { wx = px, wy = py } or { wx = chosen[1].wx, wy = chosen[1].wy }
	local order = ns.GatherOrder(start, chosen)
	local places = {}
	for _, index in ipairs(order) do
		local spot = chosen[index].spot
		places[#places + 1] = { map = map, x = spot.x, y = spot.y, title = spot.name, gather = true, gatherKey = spot.key }
	end
	return ns.RouteFrom(places, { ordered = true, ask = L.GATHER_TOUR_REPLACE, made = L.GATHER_TOUR_MADE })
end

-- The tour ended by hand: the route it was is cleared.
-- Only the tour's own stops go: the places added by hand stay as the route.
function ns.GatherTourStop()
	if not ns.GatherTourActive() then return end
	local route = ns.Route()
	local kept = {}
	for _, step in ipairs(route.steps) do
		if not (step.gather or step.gatherKey) then kept[#kept + 1] = step end
	end
	if kept[1] then
		route.steps, route.current = kept, 1
		for index, step in ipairs(kept) do
			if not step.done then route.current = index break end
		end
		ns.PlanLegs()
		ns.Changed()
	else
		ns.ClearRoute()
	end
	W.Print(L.GATHER_TOUR_STOPPED)
end

-- A tour begun on the map given, or ended when one is going on (the atlas's button, the command).
function ns.GatherTourToggle(map)
	if ns.GatherTourActive() then return ns.GatherTourStop() end
	return ns.GatherTour(map or Clean(Safe(C_Map.GetBestMapForUnit, "player")))
end

-- The gathering tour from a key, without the atlas: begun on the map you are on (the arrow leads from herb to herb,
-- vein to vein), ended when one goes on. Nothing to visit, no gathering trade, the Maps module off: said.
BINDING_NAME_WANDERERMAPS_GATHER = L.GATHER_TOUR
function WandererMaps_GatherTour()
	if not ns.ready then return end
	if not ns.On() then return ns.SayOff() end
	if not (ns.GatherTourActive() or ns.GatherOn()) then return W.Print(L.GATHER_TOUR_NONE) end
	ns.GatherTourToggle()
	if ns.GatherAtlasDraw then ns.GatherAtlasDraw() end
end

-- The atlas -------------------------------------------------------------------------------------------------------------

-- The tour's button, on the map's corner: shown on a map with places to visit (the tour's end while one goes on).
local function DrawButton(ui)
	local view = ns.GatherView()
	local active = ns.GatherTourActive()
	local want = (view and view.any or active) and ns.GatherOn() and true or false
	local button = ui.gatherTour
	if not button then
		if not want then return end
		button = W.Skin.SmallButton(ui.clip, L.GATHER_TOUR, function() ns.GatherTourToggle(ns.AtlasMap()) ns.GatherAtlasDraw() end, L.GATHER_TOUR_DESC)
		-- (beside the zoom buttons, never over them: the row of the map's commands grows to the left with the label)
		if ui.zoomBox then
			button:SetPoint("RIGHT", ui.zoomBox, "LEFT", -6, 0)
		else
			button:SetPoint("TOPRIGHT", ui.clip, "TOPRIGHT", -8, -8)
		end
		button:SetFrameLevel(ui.clip:GetFrameLevel() + 30)
		ui.gatherTour = button
	end
	local label = active and L.GATHER_TOUR_STOP or L.GATHER_TOUR
	if button.wanted ~= label then
		button.wanted = label
		button:SetLabel(label)
	end
	button:SetShown(want)
end

-- Drawn with the atlas's zones: the tour's button.
function ns.GatherAtlasDraw()
	local ui = ns.AtlasUI and ns.AtlasUI()
	if not (ui and ui.world and ui.clip) then return end
	DrawButton(ui)
end
