local _, ns = ...
local L = ns.L

-- Places by their coordinates: "/way 45.2 62.1 name" (the zone you are on), "/way zone 45 62 name" (the zone's name in
-- your language, accents and capitals aside, or its map's number as TomTom writes it: "#1429"), commas or points,
-- several lines pasted at once. Each one is a step: the route followed at once when it has none, else added to it.
-- "/way" alone says how and where you are. The same under "/wmaps way"; "/way" itself only when no other addon
-- (TomTom) has it, decided once all are loaded.

local W = Wanderer
local U = W and W.Util

local LINES_MOST = 50
local SLASH = "/way"

-- A word as a number ("45.2", "45,2"; a comma ending it is a separator): nil when it is not one.
local function Number(word)
	word = word:gsub(",+$", "")
	if word:find("^%d+[%.,]?%d*$") then return tonumber((word:gsub(",", "."))) end
	return nil
end

-- One line: { zone (words before the numbers, nil: here), x, y (0 to 1), name } or nil when it holds no two numbers
-- from 0 to 100.
function ns.ParseWay(line)
	local words = {}
	for word in tostring(line):gmatch("%S+") do words[#words + 1] = word end
	-- (a pasted line may still carry the command)
	if words[1] and words[1]:lower():find("^/?way$") then table.remove(words, 1) end
	local first
	for at, word in ipairs(words) do
		if Number(word) or word:find("^%d+%.?%d*,%d+%.?%d*,?$") then
			first = at
			break
		end
	end
	if not first then return nil end
	local x, y, used = Number(words[first]), words[first + 1] and Number(words[first + 1]), 2
	if not (x and y) then
		-- ("45,62", "45.5,62.5": both in one word)
		local a, b = words[first]:match("^(%d+%.?%d*),(%d+%.?%d*),?$")
		if not a then return nil end
		x, y, used = tonumber(a), tonumber(b), 1
	end
	if x > 100 or y > 100 then return nil end
	local zone = first > 1 and table.concat(words, " ", 1, first - 1) or nil
	local name = first + used <= #words and table.concat(words, " ", first + used) or nil
	if name then name = name:gsub("^%[(.*)%]$", "%1") end
	if name == "" then name = nil end
	return { zone = zone, x = x / 100, y = y / 100, name = name }
end

-- Two numbers alone ("45 62"): that point, x and y from 0 to 1 (the atlas's search).
function ns.ParseCoords(text)
	local point = ns.ParseWay(text)
	if point and not point.zone and not point.name then return point.x, point.y end
	return nil
end

-- A zone by its name as typed: the same name, else the only one holding it.
function ns.ZoneByName(text)
	local folded = U.Fold(text)
	local zones, found, count = ns.WorldZones and ns.WorldZones() or {}, nil, 0
	for _, zone in ipairs(zones) do
		local name = U.Fold(zone.name)
		if name == folded then return zone.map end
		if name:find(folded, 1, true) then found, count = zone.map, count + 1 end
	end
	return count == 1 and found or nil
end

-- The lines of a text as steps. How many were made.
function ns.Way(text)
	if not ns.On() then
		ns.SayOff()
		return 0
	end
	local here, hx, hy = U.HereOnMap()
	local lines = {}
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		if line:find("%S") and #lines < LINES_MOST then lines[#lines + 1] = line end
	end
	if not lines[1] then
		W.Print(L.WAY_USAGE)
		W.Print(here and L.WAY_HERE:format(U.MapName(here) or "?", hx * 100, hy * 100) or L.HERE_UNKNOWN)
		return 0
	end
	local made = 0
	for _, line in ipairs(lines) do
		local point = ns.ParseWay(line)
		local map = here
		if not point then
			W.Print(L.WAY_BAD:format(line))
		elseif point.zone then
			local id = tonumber(point.zone:match("^#(%d+)$"))
			map = id and U.MapName(id) and id or ns.ZoneByName(point.zone)
			if not map then W.Print(L.WAY_ZONE:format(point.zone)) end
		elseif not map then
			W.Print(L.HERE_UNKNOWN)
			return made
		end
		if point and map then
			local title = point.name or ("%s %.1f, %.1f"):format(U.MapName(map) or "?", point.x * 100, point.y * 100)
			-- (the route followed at once when it has no step, else the end of it; full or already there: said by the route)
			local step, why = ns.AddStep(map, point.x, point.y, title)
			if step then
				made = made + 1
				W.Print(L.STEP_ADDED:format(step.title))
			elseif why == "full" then
				return made
			end
		end
	end
	return made
end

-- Whether a word is another addon's command already (any of its names).
local function Taken(word)
	for name in pairs(SlashCmdList) do
		if name ~= "WANDERERMAPSWAY" then
			for at = 1, 12 do
				local slash = _G["SLASH_" .. name .. at]
				if not slash then break end
				if type(slash) == "string" and slash:lower() == word then return true end
			end
		end
	end
	return false
end

-- "/way" taken once every addon is loaded, and only when nobody else has it.
local function Claim()
	if Taken(SLASH) then return end
	_G.SLASH_WANDERERMAPSWAY1 = SLASH
	SlashCmdList.WANDERERMAPSWAY = function(text) ns.Way(text) end
end

function ns.InitWay()
	if IsLoggedIn and IsLoggedIn() then return Claim() end
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("PLAYER_LOGIN")
	frame:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		Claim()
	end)
end
