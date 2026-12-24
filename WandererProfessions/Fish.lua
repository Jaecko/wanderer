local _, ns = ...

-- The fishing book: what bites where in the old world (FishData.lua), how much of it you keep with your skill, and what you caught
-- yourself, noted water by water: a place nobody described fills with your own catches. FishPage.lua shows it.

local W = Wanderer
local U = W and W.Util
local Clean, Safe = U and U.Clean, U and U.Safe

local EMPTY = {}
local FISHING_LINE = 356
local ALL_KEPT = 95 -- (skill over the base of a water: nothing gets away)
local KEEP = 75 -- (of a hundred bites: a water within your reach)

local Fish = { KINDS = { "here", "reach", "fish", "rare" } }
ns.Fish = Fish

-- Your fishing: its rank, what your pole, your lure and your gear add (nil: not learned).
function Fish.Skill()
	for _, known in ipairs(U.Professions()) do
		if known.line == FISHING_LINE then return known.rank, known.bonus or 0 end
	end
	return nil, 0
end

-- Of a hundred bites, those you keep in a water of this base skill.
function Fish.Kept(base)
	local rank, bonus = Fish.Skill()
	return math.max(0, math.min(100, (rank or 0) + bonus - base + 5))
end
function Fish.Asked(base) return base + ALL_KEPT end

-- The cold season runs from the autumn's first day to the spring's (the squids), the warm one the rest of the year (the bass).
function Fish.InSeason(season)
	if season ~= "w" and season ~= "s" then return true end
	local now = date("*t")
	local day = now.month * 100 + now.day
	local cold = day >= 922 or day <= 320
	return (season == "w") == cold
end

-- Your catches --------------------------------------------------------------------------------------------------------------------

-- { items = { [item] = how many }, waters = { ["zone\nplace"] = { n = casts, [item] = casts it came with } }, casts }: this character's.
local function Mine() return U.Sub(ns.Mine(), "fish") end
function Fish.Caught(item) return U.Sub(Mine(), "items")[item] or 0 end
function Fish.Casts() return Mine().casts or 0 end

local function Zone()
	return Clean(Safe(GetRealZoneText)) or "", Clean(Safe(GetSubZoneText)) or ""
end
local function Water()
	local zone, place = Zone()
	return zone .. "\n" .. place
end

local noted = false -- (the loot open is already written down: its two events tell the same one)
local function Note()
	if noted or not (ns.On() and Clean(Safe(IsFishingLoot))) then return end
	local got = {}
	for slot = 1, tonumber(Clean(Safe(GetNumLootItems))) or 0 do
		local link = Clean(Safe(GetLootSlotLink, slot))
		local item = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		if item then
			local _, _, count = Safe(GetLootSlotInfo, slot)
			got[item] = (got[item] or 0) + math.max(1, tonumber(Clean(count)) or 1)
		end
	end
	if not next(got) then return end
	noted = true
	local mine = Mine()
	local items, water = U.Sub(mine, "items"), U.Sub(U.Sub(mine, "waters"), Water())
	mine.casts, water.n = (mine.casts or 0) + 1, (water.n or 0) + 1
	for item, count in pairs(got) do
		items[item] = (items[item] or 0) + count
		water[item] = (water[item] or 0) + 1
	end
	if Fish.OnCatch then Fish.OnCatch() end
end

-- Places --------------------------------------------------------------------------------------------------------------------------

local named -- { ["zone\nplace"] = area }, in your language
local function Named()
	if named then return named end
	named = {}
	for area, place in pairs(ns.FISH_PLACES) do
		local name, zone = U.PlainName(U.AreaName(area)), place[3] and U.PlainName(U.AreaName(place[3]))
		if name then named[zone and (zone .. "\n" .. name) or (name .. "\n")] = area end
	end
	return named
end

-- Where you stand: { area (nil: nobody described it), name, zone, base }.
function Fish.Here()
	local zone, sub = Zone()
	local plain, under = U.PlainName(zone) or "", U.PlainName(sub) or ""
	local area = under ~= "" and Named()[plain .. "\n" .. under] or Named()[plain .. "\n"]
	return { area = area, name = sub ~= "" and sub or zone, zone = zone, base = area and ns.FISH_PLACES[area][2] or nil, water = zone .. "\n" .. sub }
end

function Fish.Name(area)
	return U.AreaName(area) or "?"
end
-- A place's zone: its map, for the atlas.
function Fish.Map(area)
	return U.MapOfArea(ns.FISH_PLACES[area][3] or area)
end

-- Where the schools of a fish come up on a map: { { x, y } } (0 to 1).
function Fish.Schools(map, item)
	local list = map and ns.FISH_SCHOOLS[map] and ns.FISH_SCHOOLS[map][item]
	if not list then return nil end
	local points = {}
	for at = 1, #list - 1, 2 do points[#points + 1] = { list[at] / 1000, list[at + 1] / 1000 } end
	return points
end

-- What bites here: { { id, share, mark ("w", "s", "q"), base } }, the most common first. What nobody described: your own catches there.
function Fish.Bites(here)
	local list, seen = {}, {}
	local own = U.Sub(Mine(), "waters")[here.water]
	for _, row in ipairs(here.area and ns.FISH_TABLES[ns.FISH_PLACES[here.area][1]] or EMPTY) do
		if Fish.InSeason(row[3]) then
			list[#list + 1] = { id = row[1], share = row[2], mark = row[3], base = here.base, area = here.area }
			seen[row[1]] = true
		end
	end
	for item, count in pairs(own or EMPTY) do
		if item ~= "n" and not seen[item] then list[#list + 1] = { id = item, share = count * 100 / math.max(1, own.n or 1), own = true, base = here.base, area = here.area } end
	end
	table.sort(list, function(a, b)
		if a.share ~= b.share then return a.share > b.share end
		return a.id < b.id
	end)
	return list
end

-- The waters of the old world, those with the same fish and the same skill in one zone together: { { areas, zone, table, base, kept } }.
local waters
local function Waters()
	if waters then return waters end
	waters = {}
	local byKey = {}
	for area, place in pairs(ns.FISH_PLACES) do
		local zone = place[3] or area
		local key = zone .. ":" .. place[1] .. ":" .. place[2]
		local one = byKey[key]
		if not one then
			one = { zone = zone, table = place[1], base = place[2], areas = {} }
			byKey[key] = one
			waters[#waters + 1] = one
		end
		-- (a zone's own waters: all of it but the places said apart)
		if area == zone then one.whole = true else one.areas[#one.areas + 1] = area end
	end
	for _, one in ipairs(waters) do table.sort(one.areas, function(a, b) return Fish.Name(a) < Fish.Name(b) end) end
	return waters
end

-- Those where you keep three bites out of four, the most demanding first.
function Fish.Reach()
	local list = {}
	for _, one in ipairs(Waters()) do
		one.kept = Fish.Kept(one.base)
		if one.kept >= KEEP then list[#list + 1] = one end
	end
	table.sort(list, function(a, b)
		if a.base ~= b.base then return a.base > b.base end
		if a.zone ~= b.zone then return Fish.Name(a.zone) < Fish.Name(b.zone) end
		return a.table < b.table
	end)
	return list
end

-- Each fish with its waters, the best for you first (how often it bites, how often you keep it): the common ones, then the rare ones.
function Fish.All()
	local byItem, common, rare = {}, {}, {}
	for _, one in ipairs(Waters()) do
		one.kept = Fish.Kept(one.base)
		for _, row in ipairs(ns.FISH_TABLES[one.table]) do
			local item = byItem[row[1]]
			if not item then
				item = { id = row[1], waters = {}, mark = row[3] }
				byItem[row[1]] = item
				local into = ns.FISH_RARE[row[1]] and rare or (row[2] > 2 or row[3]) and common
				if into then into[#into + 1] = item end
			end
			item.waters[#item.waters + 1] = { water = one, share = row[2], worth = row[2] * math.max(1, one.kept) }
		end
	end
	for _, item in pairs(byItem) do
		table.sort(item.waters, function(a, b)
			if a.worth ~= b.worth then return a.worth > b.worth end
			if a.share ~= b.share then return a.share > b.share end
			if a.water.base ~= b.water.base then return a.water.base < b.water.base end
			return a.water.zone < b.water.zone
		end)
	end
	-- (what only bites with its quest: after the others)
	local function ByWorth(a, b)
		if (a.mark == "q") ~= (b.mark == "q") then return b.mark == "q" end
		local x, y = a.waters[1], b.waters[1]
		if x.worth ~= y.worth then return x.worth > y.worth end
		return a.id < b.id
	end
	table.sort(common, ByWorth)
	table.sort(rare, ByWorth)
	return common, rare
end

function ns.InitFish()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED" }) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", function(_, event)
		if event == "LOOT_CLOSED" then noted = false else Note() end
	end)
	ns.InitFishPage()
end
