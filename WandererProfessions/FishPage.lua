local _, ns = ...
local L = ns.L

-- The window of the fishing book (Fish.lua): four tiles, what bites where you stand, the waters within your reach, where each fish bites
-- best for you, the rare catches; under them the cards of the one chosen.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Fish = ns.Fish

local EMPTY = {}
local TOP, PLACES = 4, 3 -- (the catches and the places named on a card; the others counted)
local TITLES = { here = L.FISH_HERE, reach = L.FISH_REACH, fish = L.FISH_ALL, rare = L.FISH_RARE }
local ABOUT = { here = L.FISH_HERE_DESC, reach = L.FISH_REACH_DESC:format(75), fish = L.FISH_ALL_DESC, rare = L.FISH_RARE_DESC }

local page, found, search

-- Words -----------------------------------------------------------------------------------------------------------------------

local function Name(id) return (U.ItemLabel(id, search.redraw)) end

-- How often it bites: "59 %", or "1 in 250" for what nearly never does.
local function Often(share)
	if share >= 2 then return L.FISH_SHARE:format(math.floor(share + 0.5)) end
	return L.FISH_ONE_IN:format(U.Thousands(math.floor(100 / math.max(share, 0.001) + 0.5)))
end

-- The first words of a list, the others counted.
local function Few(list, most)
	if #list <= most then return table.concat(list, ", ") end
	return L.FISH_AND_MORE:format(table.concat(list, ", ", 1, most), #list - most)
end

local function Places(water)
	local names = {}
	if water.whole then return L.FISH_WHOLE end
	for _, area in ipairs(water.areas) do names[#names + 1] = Fish.Name(area) end
	return Few(names, PLACES)
end
local function WaterName(water)
	local zone = Fish.Name(water.zone)
	return water.whole and zone or L.FISH_PLACE:format(zone, Places(water))
end

local function Mark(mark)
	return mark == "w" and L.FISH_WINTER or mark == "s" and L.FISH_SUMMER or mark == "q" and L.FISH_QUEST or nil
end
local function Caught(id)
	local count = Fish.Caught(id)
	return count > 0 and U.Plural(count, L.FISH_CAUGHT_ONE, L.FISH_CAUGHT) or L.FISH_NEVER
end
local function Price(id)
	local auction = rawget(_G, "WandererAuction")
	local price = type(auction) == "table" and auction.Price and auction.Price(id)
	return price and L.FISH_PRICE:format(U.Coins(price)) or nil
end
-- What you lose there: said when something gets away.
local function Loses(base)
	if not base then return nil end
	local kept = Fish.Kept(base)
	if kept >= 100 then return Skin.Colorize(L.FISH_KEPT_ALL, "good") end
	return Skin.Colorize(L.FISH_KEPT:format(kept, Fish.Asked(base)), kept >= 50 and "warn" or "bad")
end

local function Words(offer)
	if offer.areas then
		local top = {}
		for _, row in ipairs(ns.FISH_TABLES[offer.table]) do
			if row[2] >= 2 and Fish.InSeason(row[3]) then top[#top + 1] = Name(row[1]) .. " " .. Often(row[2]) end
		end
		return { icon = U.ItemIcon(offer.id), name = Fish.Name(offer.zone), gain = L.FISH_KEEP:format(offer.kept), role = offer.kept >= 100 and "good" or "gold",
			from = Places(offer), note = Few(top, TOP) .. ". " .. L.FISH_ASKED:format(Fish.Asked(offer.base)), tip = offer.areas[PLACES + 1] and function()
				local names = {}
				for _, area in ipairs(offer.areas) do names[#names + 1] = Fish.Name(area) end
				return { Fish.Name(offer.zone), { table.concat(names, ", "), Skin.RGB("soft") } }
			end or nil }
	end
	local name, link, quality = U.ItemInfo(offer.id)
	local note = {}
	local from
	if offer.waters then
		local best = offer.waters[1]
		from = WaterName(best.water)
		note[1] = Loses(best.water.base)
		local zones, seen = {}, { [best.water.zone] = true }
		for _, one in ipairs(offer.waters) do
			if not seen[one.water.zone] then
				seen[one.water.zone] = true
				zones[#zones + 1] = Fish.Name(one.water.zone)
			end
		end
		if zones[1] then note[#note + 1] = L.FISH_ALSO:format(Few(zones, PLACES)) end
		note[#note + 1] = Caught(offer.id)
	else
		from = Caught(offer.id)
		if offer.own then note[1] = L.FISH_OWN end
	end
	local mark, price = Mark(offer.mark), Price(offer.id)
	if mark then note[#note + 1] = mark end
	if price then note[#note + 1] = price end
	local schools = offer.schools
	if schools then note[#note + 1] = U.Plural(#schools, L.FISH_SCHOOL_ONE, L.FISH_SCHOOL_MANY) end
	return { icon = U.ItemIcon(offer.id), quality = quality, name = name or Name(offer.id), link = link or "item:" .. offer.id,
		gain = Often(offer.share), role = offer.share >= 2 and "gold" or "soft", from = from, note = table.concat(note, " ") }
end

local function Actions(offer)
	local list, maps = {}, _G.WandererMaps
	local atlas = type(maps) == "table" and maps.ShowMap and maps.AtlasOn() and maps
	if atlas and offer.map then
		if offer.schools then
			list[1] = { text = L.FISH_SCHOOLS, tip = L.FISH_SCHOOLS_DESC, run = function() atlas.ShowHabitat("fish", Name(offer.id), { { map = offer.map, points = offer.schools } }) end }
		end
		list[#list + 1] = { text = L.FISH_ATLAS, tip = L.FISH_ATLAS_DESC, run = function() atlas.ShowMap(offer.map) end }
	end
	local auction = not offer.areas and ns.Rare.Auction()
	if auction then list[#list + 1] = { text = L.RARE_SHEET, tip = L.RARE_SHEET_DESC, run = function() auction.ShowItemSheet(offer.id) end } end
	return list
end

-- Drawn -----------------------------------------------------------------------------------------------------------------------

local function Gather()
	local here = Fish.Here()
	local common, rare = Fish.All()
	local all = { place = here, here = Fish.Bites(here), reach = Fish.Reach(), fish = common, rare = rare }
	local map = U.HereOnMap()
	for _, offer in ipairs(all.here) do offer.map = map end
	for _, water in ipairs(all.reach) do water.id, water.map = ns.FISH_TABLES[water.table][1][1], Fish.Map(water.zone) end
	for _, list in ipairs({ common, rare }) do
		for _, item in ipairs(list) do item.share, item.map = item.waters[1].share, Fish.Map(item.waters[1].water.zone) end
	end
	for _, list in ipairs({ all.here, common, rare }) do
		for _, offer in ipairs(list) do offer.schools = Fish.Schools(offer.map, offer.id) end
	end
	for _, kind in ipairs(Fish.KINDS) do for _, offer in ipairs(all[kind]) do offer.actions = Actions end end
	return all
end

local function Others(offer)
	local words = {}
	local function Water(water)
		words[#words + 1] = Fish.Name(water.zone)
		for _, area in ipairs(water.areas) do words[#words + 1] = Fish.Name(area) end
	end
	if offer.areas then
		Water(offer)
		for _, row in ipairs(ns.FISH_TABLES[offer.table]) do words[#words + 1] = U.ItemName(row[1]) end
	end
	for _, one in ipairs(offer.waters or EMPTY) do Water(one.water) end
	return words
end

local function Sub()
	local rank, bonus = Fish.Skill()
	if not rank then return L.FISH_UNLEARNED end
	local said = { bonus > 0 and L.FISH_SKILL_BONUS:format(rank, rank + bonus) or L.FISH_SKILL:format(rank) }
	if found.place.base then said[#said + 1] = Loses(found.place.base) end
	if Fish.Casts() > 0 then said[#said + 1] = U.Plural(Fish.Casts(), L.FISH_CASTS_ONE, L.FISH_CASTS) end
	return table.concat(said, U.SEPARATOR)
end

local function Read()
	found = found or Gather()
	local kind = ns.Mine().fishKind
	if not TITLES[kind or ""] then kind = found.here[1] and "here" or "reach" end
	page.kind = kind
	local list, ready = search:Keep(found[kind])
	local none = search.active() and L.FISH_NOT_FOUND or kind == "here" and L.FISH_HERE_NONE or L.FISH_REACH_NONE
	local function Tile(list_, line, role) return { value = #list_ > 0 and tostring(#list_) or "-", line = line, role = #list_ > 0 and role or "muted" } end
	return { ready = ready, chosen = kind, offers = list, none = none, sub = Sub(), tiles = {
		here = Tile(found.here, found.place.name ~= "" and found.place.name or L.FISH_NOWHERE, "gold"), reach = Tile(found.reach, L.FISH_REACH_LINE, "good"),
		fish = Tile(found.fish, L.FISH_ALL_LINE, "text"), rare = Tile(found.rare, L.FISH_RARE_LINE, "text") } }
end

local again = U and U.Debounce(0.3, function()
	if not (page and page.window and page.window:IsShown()) then return end
	found = nil
	page:Draw()
end)

function ns.OpenFish()
	if not ns.On() then return ns.SayOff() end
	if not page then
		search = ns.CardSearch(function() return page end, L.FISH_SEARCH, Others)
		page = Skin.OffersWindow({ kinds = Fish.KINDS, titles = TITLES, about = ABOUT, loading = L.RARE_LOADING, read = Read,
			tool = function(panel) return search:Tool(panel) end,
			cards = { words = Words, more = L.RARE_MORE }, choose = function(kind) ns.Mine().fishKind = kind end,
			onShow = function() found = nil end,
			window = { name = "WandererProfessionsFish", title = L.FISH_TITLE, settings = "module:professions", help = L.FISH_HELP, helpPad = L.FISH_HELP_PAD,
				save = "professionsFishPos", key = "professionsFish" } })
	end
	page:Open()
end
function ns.ToggleFish() if page and page.window:IsShown() then page:Close() else ns.OpenFish() end end

function ns.InitFishPage()
	ns.OnChanged(function()
		if page and not ns.On() then page:Close() end
	end)
	-- (you walk to another water, your skill grows, a catch: the book follows)
	Fish.OnCatch = again
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "SKILL_LINES_CHANGED" }) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", again)
end

BINDING_NAME_WANDERERPROFESSIONS_FISH = L.FISH_TITLE
function WandererProfessions_ToggleFish() if ns.ready then ns.ToggleFish() end end

ns.FishWindow = function() return page and page.window, page end -- (tests)
