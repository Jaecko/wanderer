local _, ns = ...
local L = ns.L

-- The guided route: from where you stand to a place, the best way through what
-- you have, time and money weighed as you chose ("travel": the fastest, a
-- balance, or the cheapest: a flight's fare counted as the time your level
-- takes to earn it, a fare you cannot pay left out): your feet (as the crow flies, between two
-- points of the same continent), the flight paths you know, the boats and
-- zeppelins, your hearthstone (an option; its wait counted while it cools
-- down). A flight's time is the one your flights taught (FlightLine.lua),
-- else guessed from the distance. A way is a list of legs: walk
-- to a point, take a flight, board a boat, use the stone. Nothing of the
-- roads: the arrow points straight, you choose the path.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local RUN, MOUNT = 7, 14 -- yards a second
local FLIGHT_SPEED, FLIGHT_WAIT = 32, 20 -- a flight: its speed, boarding
local BOAT_WAIT = 180 -- a crossing, the wait at the dock counted
local TRAM_WAIT = 90 -- the tram
local HEARTH_CAST = 15
local STRAIGHT_FIRST = 150 -- yards: closer than this, no flight nor boat is worth it
-- A crossing learned between two zones (Passages.lua) is walked through when the way through it is at most DETOUR_MAX
-- times the straight line, and PASS_SLACK yards more (the width of a border: two places beside it always pass). A road
-- bends a third to a half more than the straight line; twice it and more, the only crossing known is another one than
-- the way the straight line wants (a range between), and the straight line is kept as it was.
local DETOUR_MAX, PASS_SLACK = 2, 150
local MAX_PASS = 160 -- crossings in the graph: the ones nearest to you and to the goal when there are more

-- What a copper weighs in seconds of travel, as you chose: nothing (the fastest), the time a character of your level
-- takes to earn it (a balance), four times that (the cheapest).
local TRAVEL_WEIGHT = { fast = 0, balanced = 1, cheap = 4 }
local function MoneyWeight()
	local settings = ns.Settings()
	local weight = TRAVEL_WEIGHT[settings and settings.travel or "balanced"] or 1
	if weight == 0 then return 0 end
	local level = Clean(Safe(UnitLevel, "player")) or 1
	local perMinute = math.max(20, 2 * level * level) -- copper earned in a minute, about
	return weight * 60 / perMinute
end

local function WalkSpeed()
	return Clean(Safe(IsMounted)) and MOUNT or RUN
end

-- The islands no one walks off nor onto (Teldrassil, Darnassus): a walk between a node known on one and a node
-- known on a zone elsewhere is left out (the boat or a flight then). A node whose map is not a zone's (unknown, a
-- continent's) walks as before. Island(map): true, false (a zone elsewhere), nil (not known).
local ISLANDS = { [1438] = true, [1457] = true }
local zoneMaps = {}
local function Island(map)
	if not map then return nil end
	if ISLANDS[map] then return true end
	if zoneMaps[map] == nil then zoneMaps[map] = U.MapKind(map) == U.MAP_TYPES.zone end
	if zoneMaps[map] then return false end
	return nil
end
local function Walkable(a, b)
	return a.island == nil or b.island == nil or a.island == b.island
end

local function Distance(a, b)
	local dx, dy = a.wx - b.wx, a.wy - b.wy
	return math.sqrt(dx * dx + dy * dy)
end

-- The crossings learned between zones, as nodes (nodes.byPair: the ones of a pair of zones); every node gets its zone.
local function PairKey(a, b)
	if a > b then a, b = b, a end
	return a .. ":" .. b
end
local function AddPasses(nodes)
	local settings = ns.Settings()
	if not (ns.PassageList and ns.ZoneOf and not (settings and settings.passages == false)) then return end
	local list = ns.PassageList()
	if not list[1] then return end
	local zones = {}
	for _, node in ipairs(nodes) do
		if node.map then
			if zones[node.map] == nil then zones[node.map] = ns.ZoneOf(node.map) or false end
			node.zone = zones[node.map] or nil
		end
	end
	if #list > MAX_PASS then
		local start, goal = nodes[1], nodes[2]
		local function Near(entry)
			local best = math.huge
			for _, node in ipairs({ start, goal }) do
				if node.instance == entry.instance then best = math.min(best, math.sqrt((node.wx - entry.wx) ^ 2 + (node.wy - entry.wy) ^ 2)) end
			end
			return best
		end
		for _, entry in ipairs(list) do entry.near = Near(entry) end
		table.sort(list, function(x, y) return x.near < y.near end)
		for at = #list, MAX_PASS + 1, -1 do list[at] = nil end
	end
	local byPair = {}
	for _, entry in ipairs(list) do
		local map, x, y = ns.PassagePlace(entry)
		if map then
			local node = { kind = "pass", wx = entry.wx, wy = entry.wy, instance = entry.instance, name = "", map = map, x = x, y = y,
				zones = { entry.a, entry.b }, island = Island(map) }
			nodes[#nodes + 1] = node
			local key = PairKey(entry.a, entry.b)
			byPair[key] = byPair[key] or {}
			table.insert(byPair[key], node)
		end
	end
	if next(byPair) then nodes.byPair = byPair end
end

-- Whether a crossing node and another node touch on foot: a node standing in one of its two zones, or a crossing
-- sharing a zone with it.
local function Touches(a, b)
	local pass, other = a, b
	if a.kind ~= "pass" then pass, other = b, a end
	if other.kind == "pass" then
		return pass.zones[1] == other.zones[1] or pass.zones[1] == other.zones[2] or pass.zones[2] == other.zones[1] or pass.zones[2] == other.zones[2]
	end
	return other.zone ~= nil and (other.zone == pass.zones[1] or other.zone == pass.zones[2])
end

-- A walk from a place of one zone to a place of another one given up for the crossings known between them: one of
-- them leads there without too long a detour.
local function Detoured(nodes, a, b)
	if not (nodes.byPair and a.zone and b.zone and a.zone ~= b.zone) then return false end
	local passes = nodes.byPair[PairKey(a.zone, b.zone)]
	if not passes then return false end
	local limit = DETOUR_MAX * Distance(a, b) + PASS_SLACK
	for _, pass in ipairs(passes) do
		if pass.instance == a.instance and Distance(a, pass) + Distance(pass, b) <= limit then return true end
	end
	return false
end

-- The nodes of the graph: you, the goal, the flight nodes, the docks, your inn; each with its world place.
local function Nodes(goal)
	local px, py, here = ns.Here()
	if not px then return nil end
	local nodes = { { kind = "start", wx = px, wy = py, instance = here, name = "", map = (U.HereOnMap()) } }
	nodes[2] = { kind = "goal", wx = goal.wx, wy = goal.wy, instance = goal.instance, name = goal.title, map = goal.map, x = goal.x, y = goal.y }
	for _, node in ipairs(ns.KnownTaxi()) do
		node.kind = "taxi"
		nodes[#nodes + 1] = node
	end
	-- (each dock once, with where it sails to)
	local docks = {}
	local function Dock(dock)
		local key = dock.map .. ":" .. dock.x .. ":" .. dock.y
		if not docks[key] then
			docks[key] = { kind = "dock", wx = dock.wx, wy = dock.wy, instance = dock.instance, name = dock.name, map = dock.map, x = dock.x, y = dock.y, links = {} }
			nodes[#nodes + 1] = docks[key]
		end
		return docks[key]
	end
	for _, crossing in ipairs(ns.Crossings()) do
		local from, to = Dock(crossing.from), Dock(crossing.to)
		from.links[#from.links + 1] = { to = to, kind = crossing.kind }
	end
	-- (the stone left out of the routes: this character's choice)
	local settings = ns.Settings()
	local hearth = not (settings and settings.hearth == false) and ns.Hearth()
	if hearth then
		hearth.kind = "hearth"
		nodes[#nodes + 1] = hearth
	end
	for _, node in ipairs(nodes) do node.island = Island(node.map) end
	AddPasses(nodes)
	return nodes
end

-- The edges out of a node: { to = index, cost, kind } (no walk off an island).
local function Edges(nodes, from)
	local list = {}
	local a = nodes[from]
	local speed = WalkSpeed()
	local weight, money = MoneyWeight(), U.Money()
	for index, b in ipairs(nodes) do
		if index ~= from and b.kind ~= "start" and b.kind ~= "hearth" and a.instance == b.instance then
			if a.kind == "pass" or b.kind == "pass" then
				if Touches(a, b) and Walkable(a, b) then list[#list + 1] = { to = index, cost = Distance(a, b) / speed, kind = "walk" } end
			elseif Walkable(a, b) and not Detoured(nodes, a, b) then
				list[#list + 1] = { to = index, cost = Distance(a, b) / speed, kind = "walk" }
			end
			if a.kind == "taxi" and b.kind == "taxi" then
				local learned = ns.HopSeconds and ns.HopSeconds(a.id, b.id)
				local seconds = FLIGHT_WAIT + (learned or Distance(a, b) / FLIGHT_SPEED)
				local fare, sure = ns.Fare(a.id, b.id, Distance(a, b))
				fare = fare or 0
				-- (a fare the flight master asked and your purse cannot pay: no such flight)
				if not (sure and fare > money) then
					list[#list + 1] = { to = index, cost = seconds + fare * weight, seconds = seconds, fare = fare, kind = "fly" }
				end
			end
		end
	end
	if a.kind == "dock" then
		for _, link in ipairs(a.links) do
			for index, b in ipairs(nodes) do
				if b == link.to then list[#list + 1] = { to = index, cost = link.kind == "tram" and TRAM_WAIT or BOAT_WAIT, kind = link.kind } end
			end
		end
	end
	if a.kind == "start" then
		for index, b in ipairs(nodes) do
			if b.kind == "hearth" then list[#list + 1] = { to = index, cost = HEARTH_CAST + (b.wait or 0), kind = "hearth" } end
		end
	end
	return list
end

-- The cheapest way: the legs to the goal, or nil (no way known: as the crow flies then).
function ns.Plan(goal)
	local nodes = Nodes(goal)
	if not nodes then return nil end
	local start, target = nodes[1], nodes[2]
	-- (close by on the same continent: your feet)
	if start.instance == target.instance and Distance(start, target) < STRAIGHT_FIRST then return nil end
	local best, via, done = {}, {}, {}
	for index in ipairs(nodes) do best[index] = math.huge end
	best[1] = 0
	for _ = 1, #nodes do
		local current, lowest = nil, math.huge
		for index, cost in ipairs(best) do
			if not done[index] and cost < lowest then current, lowest = index, cost end
		end
		if not current or current == 2 then break end
		done[current] = true
		for _, edge in ipairs(Edges(nodes, current)) do
			local cost = lowest + edge.cost
			if cost < best[edge.to] then
				best[edge.to] = cost
				via[edge.to] = { from = current, kind = edge.kind, seconds = edge.seconds or edge.cost, fare = edge.fare }
			end
		end
	end
	if best[2] == math.huge then return nil end
	-- Back from the goal: the legs, one for each stretch.
	-- (a crossing's name is the zone it leads into, from the zone you are in as the way goes)
	if nodes.byPair then
		local path, cursor = {}, 2
		while via[cursor] do
			table.insert(path, 1, cursor)
			cursor = via[cursor].from
		end
		local zone = nodes[1].zone
		for _, index in ipairs(path) do
			local node = nodes[index]
			if node.kind == "pass" then
				node.heading = node.zones[1] == zone and node.zones[2] or node.zones[1]
				zone = node.heading
			elseif node.zone then
				zone = node.zone
			end
		end
	end
	local legs, at = {}, 2
	while via[at] do
		local step = via[at]
		local node = nodes[at]
		local leg = { kind = step.kind, map = node.map, x = node.x, y = node.y, wx = node.wx, wy = node.wy, instance = node.instance,
			name = node.kind == "pass" and (U.MapName(node.heading) or "?") or node.name, cross = node.heading, target = node.kind,
			cost = best[at] - best[step.from], seconds = step.seconds, fare = step.fare }
		-- (the stone still cooling down: when it is ready, as the plan was made)
		if step.kind == "hearth" and (node.wait or 0) > 0 then leg.readyAt = GetTime() + node.wait end
		table.insert(legs, 1, leg)
		at = step.from
	end
	-- (two walks in a row, through a flight master or a dock passed on the way: one walk)
	for index = #legs, 2, -1 do
		local leg, before = legs[index], legs[index - 1]
		-- (never into a crossing: it is a place of its own on the way)
		if leg.kind == "walk" and before.kind == "walk" and before.target ~= "pass" then
			leg.seconds = (leg.seconds or leg.cost or 0) + (before.seconds or before.cost or 0)
			leg.cost = (leg.cost or 0) + (before.cost or 0)
			table.remove(legs, index - 1)
		end
	end
	-- (a walk to the goal straight from the start: no way worth saying)
	if #legs == 1 and legs[1].kind == "walk" then return nil end
	return legs
end

-- The way adapted to where you stand -------------------------------------------------------------------------
-- While a route is followed (on foot, out of a fight, off a flight), the way to the step followed is worked out
-- again from where you stand now; a way clearly better than what is left of the one followed (a portal taken,
-- another flight, a detour) replaces it, said once in a quiet line.

local LOOK_EVERY = 10 -- seconds
local BETTER_BY, BETTER_SHARE = 20, 0.15 -- seconds, share of what is left: below that, the way followed is kept
local SAY_EVERY = 60

-- What is left of the way followed, weighed as a plan is (time and money), from where you stand.
local function LeftOfWay(route)
	local legs = route.legs
	local px, py, here = ns.Here()
	if not px then return nil end
	if not legs then
		local step = ns.CurrentStep()
		if not step then return nil end
		local wx, wy, instance = ns.WorldOf(step.map, step.x, step.y)
		if not wx or instance ~= here then return nil end
		return math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2) / WalkSpeed()
	end
	local total = 0
	for index = route.leg or 1, #legs do
		local leg = legs[index]
		if index == (route.leg or 1) and leg.kind == "walk" then
			if leg.instance ~= here then return nil end
			total = total + math.sqrt((leg.wx - px) ^ 2 + (leg.wy - py) ^ 2) / WalkSpeed()
		else
			total = total + (tonumber(leg.cost) or 0)
		end
	end
	return total
end

-- again: the look made now and then; you stand still, the same step on the same way: nothing worked out again.
local lastSaid = 0
local looked = {}
local LOOK_STILL = 60 -- seconds before looking again though you stand still (the stone ready again, a boat's time)
function ns.BetterWay(again)
	local settings = ns.Settings()
	local route = ns.Route()
	local step = ns.CurrentStep()
	if not (settings and settings.enabled and settings.gps and step) then return false end
	if Clean(Safe(UnitOnTaxi, "player")) or Clean(Safe(InCombatLockdown)) then return false end
	-- (a crossing or the stone under way: kept)
	local leg = route.legs and route.legs[route.leg or 1]
	if leg and leg.kind ~= "walk" then return false end
	local x, y = ns.Here()
	if again and x and x == looked.x and y == looked.y and step == looked.step and route.legs == looked.legs
		and GetTime() - looked.at < LOOK_STILL then return false end
	local left = LeftOfWay(route)
	if not left then return false end
	looked.x, looked.y, looked.step, looked.legs, looked.at = x, y, step, route.legs, GetTime()
	local wx, wy, instance = ns.WorldOf(step.map, step.x, step.y)
	if not wx then return false end
	local legs = ns.Plan({ wx = wx, wy = wy, instance = instance, map = step.map, x = step.x, y = step.y, title = step.title })
	local cost = 0
	if legs then
		for _, each in ipairs(legs) do cost = cost + (tonumber(each.cost) or 0) end
	else
		local px, py, here = ns.Here()
		if not px or here ~= instance then return false end
		cost = math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2) / WalkSpeed()
	end
	if cost >= left - math.max(BETTER_BY, left * BETTER_SHARE) then return false end
	route.legs, route.leg = legs, 1
	ns.Changed()
	if GetTime() - lastSaid > SAY_EVERY then
		lastSaid = GetTime()
		W.Print(L.ROUTE_ADJUSTED)
	end
	return true
end

function ns.InitRouter()
	local ticker
	local function Watch()
		local route = ns.Route()
		local on = ns.On() and route and route.steps and route.steps[1] ~= nil
		if on and not ticker then
			ticker = C_Timer.NewTicker(LOOK_EVERY, function() ns.BetterWay(true) end)
		elseif not on and ticker then
			ticker:Cancel()
			ticker = nil
		end
	end
	if ns.OnChanged then ns.OnChanged(Watch) end
	Watch()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "PLAYER_CONTROL_GAINED" }) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", function() C_Timer.After(2, function() ns.BetterWay() end) end)
end

-- The words of a leg: what to do, where.
function ns.LegWords(leg)
	if leg.kind == "fly" then return L.LEG_FLY:format(leg.name) end
	if leg.kind == "boat" then return L.LEG_BOAT:format(leg.name) end
	if leg.kind == "zeppelin" then return L.LEG_ZEPPELIN:format(leg.name) end
	if leg.kind == "tram" then return L.LEG_TRAM:format(leg.name) end
	if leg.kind == "hearth" then
		local wait = leg.readyAt and leg.readyAt - GetTime() or 0
		if wait >= 1 then return L.LEG_HEARTH_WAIT:format(leg.name, U.Clock(wait + 0.5)) end
		return L.LEG_HEARTH:format(leg.name)
	end
	if leg.target == "taxi" then return L.LEG_WALK_FM:format(leg.name) end
	if leg.target == "dock" then return L.LEG_DOCK:format(leg.name) end
	if leg.target == "pass" then return L.LEG_PASS:format(leg.name) end
	return L.LEG_WALK:format(leg.name)
end

function ns.LegKind(leg)
	return L["KIND_" .. leg.kind:upper()] or leg.kind
end

-- Time of arrival --------------------------------------------------------------------------------------------
-- How long until there, in seconds, from what the plan counted: a walk at your pace (mounted or not), the
-- flights, crossings and the stone as their legs cost. Always a guess, said with "~".

-- A leg's seconds: a walk from its distance now (nil: as planned), the stone from its wait now.
local function LegSeconds(leg, distance)
	if leg.kind == "walk" and distance then return distance / WalkSpeed() end
	-- (in the air: what is left of the flight)
	if leg.kind == "fly" and distance and Clean(Safe(UnitOnTaxi, "player")) then return distance / FLIGHT_SPEED end
	if leg.kind == "hearth" and leg.readyAt then return HEARTH_CAST + math.max(0, leg.readyAt - GetTime()) end
	return tonumber(leg.seconds) or tonumber(leg.cost) or 0
end

-- To the step followed, from the distance to the point the arrow shows (a leg's or the step's): the leg followed,
-- then the legs after it. Nil when the distance is unknown.
function ns.StepSeconds(distance)
	if not distance then return nil end
	local route = ns.Route()
	local legs = route.legs
	if not legs then return distance / WalkSpeed() end
	local seconds = 0
	for index = route.leg or 1, #legs do
		seconds = seconds + LegSeconds(legs[index], index == (route.leg or 1) and distance or nil)
	end
	return seconds
end

-- From the step followed to the route's end, step to step on foot (nil: a step on another continent, no guess).
-- Its yards kept until the route changes (ns.version); the seconds at your pace now (mounted or not).
local rest = { version = -1 }
local function RestSeconds()
	local route = ns.Route()
	if not (rest.version == ns.version and rest.steps == route.steps and rest.current == route.current) then
		local yards, last = 0, route.steps[route.current]
		local lx, ly, linstance
		if last then lx, ly, linstance = ns.WorldOf(last.map, last.x, last.y) end
		for index = route.current + 1, #route.steps do
			local step = route.steps[index]
			if not step.done then
				local wx, wy, instance = ns.WorldOf(step.map, step.x, step.y)
				if not (wx and lx) or instance ~= linstance then
					yards = nil
					break
				end
				yards = yards + math.sqrt((wx - lx) ^ 2 + (wy - ly) ^ 2)
				lx, ly, linstance = wx, wy, instance
			end
		end
		rest.version, rest.steps, rest.current, rest.yards = ns.version, route.steps, route.current, yards
	end
	return rest.yards and rest.yards / WalkSpeed() or nil
end

-- To the route's end: the step followed and the steps after it (nil: unknown).
function ns.RouteSeconds(distance)
	local first = ns.StepSeconds(distance)
	local after = first and RestSeconds()
	return after and first + after or nil
end

-- A time of arrival in words: "~2 min", "~1 h 05" (a minute at least).
function ns.EtaWords(seconds)
	return "~" .. U.Duration(seconds)
end
