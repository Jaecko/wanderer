local _, ns = ...
local L = ns.L

-- The window of the fishing book (Fish.lua). "Here": the water you stand by on its picture, what bites in it, the next water for this
-- character and your book of catches. The other pages: the waters within your reach, where each fish bites best for you and the rare
-- catches, a list on pictures at the left and the one chosen told at the right.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Fish = ns.Fish

local EMPTY = {}
local PLACES = 3 -- (the places named of a water; the others counted)
local SQUARE, APART = 26, 4 -- (a catch of the book)
local TITLES = { here = L.FISH_HERE, reach = L.FISH_REACH, fish = L.FISH_ALL, rare = L.FISH_RARE }
local ABOUT = { reach = L.FISH_REACH_DESC:format(75), fish = L.FISH_ALL_DESC, rare = L.FISH_RARE_DESC }

local page, found, search
local picked, species = {}, nil -- (the one chosen on each page; the catch of the book asked about)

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
	if water.whole then return L.FISH_WHOLE end
	local names = {}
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
	return count > 0 and U.Plural(count, L.FISH_CAUGHT_ONE, L.FISH_CAUGHT) or L.FISH_NEVER, count > 0 and "good" or "warn"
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
local function Words(list, between)
	local said = {}
	for index = 1, list.n do if list[index] then said[#said + 1] = list[index] end end
	return said[1] and table.concat(said, between or " ") or nil
end

-- What can be done ------------------------------------------------------------------------------------------------------------

local function Maps()
	local maps = _G.WandererMaps
	return type(maps) == "table" and maps.ShowMap and maps.AtlasOn() and maps or nil
end

-- The way to a water, when a school of one of its fish is known on its map: the only places the book knows where to stand.
local function WayTo(water)
	local map = water.map
	for _, row in ipairs(map and ns.FISH_TABLES[water.table] or EMPTY) do
		local points = Fish.InSeason(row[3]) and Fish.Schools(map, row[1])
		if points and points[1] then
			local fish = Name(row[1])
			return { L.GO_THERE, function()
				if not U.Go(map, points[1][1], points[1][2], fish) then W.Print(L.NO_WAY_THERE) end
			end, L.FISH_GO_DESC:format(fish) }
		end
	end
end

local function Actions(offer)
	local list, atlas = {}, Maps()
	if offer.areas then list[1] = WayTo(offer) end
	if atlas and offer.map then
		if offer.schools then
			list[#list + 1] = { L.FISH_SCHOOLS, function() atlas.ShowHabitat("fish", Name(offer.id), { { map = offer.map, points = offer.schools } }) end, L.FISH_SCHOOLS_DESC }
		end
		list[#list + 1] = { L.FISH_ATLAS, function() atlas.ShowMap(offer.map) end, L.FISH_ATLAS_DESC }
	end
	local auction = not offer.areas and ns.Rare.Auction()
	if auction then list[#list + 1] = { L.RARE_SHEET, function() auction.ShowItemSheet(offer.id) end, L.RARE_SHEET_DESC } end
	return list
end

-- A fish's line: its share of the bites, what you took of it, one button (its schools, else its sheet); Shift: its link.
local function FishLine(story, offer, where, rule)
	local name, link, quality = U.ItemInfo(offer.id)
	link = link or "item:" .. offer.id
	local auction, atlas = ns.Rare.Auction(), Maps()
	local sheet = auction and { L.RARE_SHEET, function() auction.ShowItemSheet(offer.id) end, L.RARE_SHEET_DESC }
	local schools = atlas and offer.schools and { L.FISH_SCHOOLS, function() atlas.ShowHabitat("fish", Name(offer.id), { { map = offer.map, points = offer.schools } }) end,
		L.FISH_SCHOOLS_DESC }
	local state, role = Caught(offer.id)
	story:Line({ icon = U.ItemIcon(offer.id), quality = quality, name = name or Name(offer.id), item = link, rule = rule,
		where = where, state = state, stateRole = role, share = math.min(1, offer.share / 100), button = schools or sheet or nil,
		run = function()
			if not U.ItemClick(link) and sheet then sheet[2]() end
		end })
end

local function BiteWords(offer)
	local mark, price = Mark(offer.mark), Price(offer.id)
	return Words({ n = 4, L.FISH_SHARE_OF:format(Often(offer.share)), offer.own and L.FISH_OWN, mark, price }, U.SEPARATOR)
end

-- Drawn -----------------------------------------------------------------------------------------------------------------------

local function Gather()
	local here = Fish.Here()
	local common, rare = Fish.All()
	local all = { place = here, map = U.HereOnMap(), here = Fish.Bites(here), reach = Fish.Reach(), fish = common, rare = rare }
	for _, offer in ipairs(all.here) do offer.map = all.map end
	for _, water in ipairs(all.reach) do water.id, water.map = ns.FISH_TABLES[water.table][1][1], Fish.Map(water.zone) end
	for _, list in ipairs({ common, rare }) do
		for _, item in ipairs(list) do item.share, item.map = item.waters[1].share, Fish.Map(item.waters[1].water.zone) end
	end
	for _, list in ipairs({ all.here, common, rare }) do
		for _, offer in ipairs(list) do offer.schools = Fish.Schools(offer.map, offer.id) end
	end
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

local function SkillWords()
	local rank, bonus = Fish.Skill()
	if not rank then return L.FISH_UNLEARNED end
	local most
	for _, known in ipairs(U.Professions()) do if known.line == 356 then most = known.max end end
	return Words({ n = 3, bonus > 0 and L.FISH_SKILL_BONUS:format(rank, rank + bonus) or L.FISH_SKILL:format(rank),
		most and most > 0 and L.FISH_CAP:format(most), Fish.Casts() > 0 and U.Plural(Fish.Casts(), L.FISH_CASTS_ONE, L.FISH_CASTS) }, U.SEPARATOR)
end

-- The next water for this character: within reach, not this one, the most demanding with a fish you never caught; else the most
-- demanding. (nil: nothing within reach, or fishing not learned)
local function Next(here)
	if not Fish.Skill() then return nil end
	local spot = here.area and ns.FISH_PLACES[here.area]
	local first
	for _, water in ipairs(found.reach) do
		if not (spot and water.table == spot[1] and water.base == spot[2]) then
			first = first or water
			for _, row in ipairs(ns.FISH_TABLES[water.table]) do
				if row[2] >= 2 and Fish.InSeason(row[3]) and Fish.Caught(row[1]) == 0 then return water, true end
			end
		end
	end
	return first, false
end

-- The book of catches: every species the waters hold, those you took first, the others grey; a click says in which water.
local function Species()
	local list, missing = {}, {}
	for _, group in ipairs({ found.fish, found.rare }) do
		for _, item in ipairs(group) do
			local into = Fish.Caught(item.id) > 0 and list or missing
			into[#into + 1] = item
		end
	end
	local have = #list
	for _, item in ipairs(missing) do list[#list + 1] = item end
	return list, have
end

local function MakeCatch(canvas)
	local button = CreateFrame("Button", nil, canvas)
	button:SetSize(SQUARE, SQUARE)
	button.icon = Skin.Icon(button, SQUARE)
	button.icon:SetAllPoints()
	button.icon:EnableMouse(false)
	button:SetScript("OnClick", function(self)
		Skin.Play("click")
		if U.ItemClick(self.link) then return end
		species = self.item.id
		page:Draw()
	end)
	Skin.ItemTooltip(button, function(self) return self.link end, "ANCHOR_RIGHT")
	return button
end

local function Book(story)
	local list, have = Species()
	story:Head(L.FISH_BOOK)
	story:Words(L.FISH_BOOK_COUNT:format(have, #list), "GameTooltipText", "text")
	story:Gap(8)
	local across = math.max(1, math.floor((story.wide + APART) / (SQUARE + APART)))
	local asked
	for index, item in ipairs(list) do
		local button = page:Piece("catch", MakeCatch)
		local column, line = (index - 1) % across, math.floor((index - 1) / across)
		local _, link, quality = U.ItemInfo(item.id)
		button.item, button.link = item, link or "item:" .. item.id
		local got = index <= have
		button.icon:Set(U.ItemIcon(item.id), got and quality or nil)
		button.icon.texture:SetDesaturated(not got)
		button:SetAlpha(got and 1 or 0.4)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", page.area.canvas, "TOPLEFT", story.x + column * (SQUARE + APART), -(story.y + line * (SQUARE + APART)))
		if species == item.id then asked = item end
	end
	story:Gap(math.ceil(#list / across) * (SQUARE + APART))
	if asked then
		local best = asked.waters[1].water
		story:Now({ caption = Name(asked.id), name = WaterName(best), where = Loses(best.base), buttons = Actions(asked) })
	else
		story:Words(L.FISH_BOOK_HINT, "GameTooltipTextSmall", "muted", 4)
	end
end

local function DrawHere(story, bites, none)
	local here = found.place
	local told = here.area and Skin.PlaceStory(here.area)
	local buttons = {}
	local atlas = Maps()
	if atlas and found.map then
		for _, offer in ipairs(found.here) do
			if offer.schools then
				buttons[1] = { L.FISH_SCHOOLS, function() atlas.ShowHabitat("fish", Name(offer.id), { { map = offer.map, points = offer.schools } }) end, L.FISH_SCHOOLS_DESC }
				break
			end
		end
		buttons[#buttons + 1] = { L.FISH_ATLAS, function() atlas.ShowMap(found.map) end, L.FISH_ATLAS_DESC }
	end
	story:Banner({ art = { area = here.area, zone = found.map }, over = L.FISH_NOWHERE, name = here.name ~= "" and here.name or L.FISH_NOWHERE,
		story = Words({ n = 2, told, Fish.Skill() and Loses(here.base) }), buttons = buttons, note = SkillWords() })
	local water, fresh = Next(here)
	story:Columns({
		{ title = L.FISH_BITES, draw = function()
			for index, offer in ipairs(bites) do FishLine(story, offer, BiteWords(offer), index > 1) end
			if not bites[1] then story:Words(none, "GameTooltipText", "muted") end
		end },
		{ draw = function()
			if water then
				local way = WayTo(water)
				local atlasHere = Maps()
				if not way and atlasHere and water.map then way = { L.FISH_ATLAS, function() atlasHere.ShowMap(water.map) end, L.FISH_ATLAS_DESC } end
				story:Now({ caption = L.FISH_NEXT, name = WaterName(water), bright = true,
					where = Words({ n = 2, L.FISH_KEEP:format(water.kept), fresh and L.FISH_NEW_THERE }, U.SEPARATOR), buttons = way and { way } or nil })
			end
			Book(story)
		end },
	})
end

local function DrawWater(story, water)
	local told = Skin.PlaceStory(water.zone)
	story:Banner({ art = { area = water.zone }, over = L.FISH_REACH, name = Fish.Name(water.zone),
		story = Words({ n = 2, told, L.FISH_ASKED:format(Fish.Asked(water.base)) }), buttons = Actions(water),
		note = L.FISH_KEEP:format(water.kept) .. U.SEPARATOR .. Places(water), noteRole = water.kept >= 100 and "good" or "gold" })
	story:Head(L.FISH_BITES)
	for index, row in ipairs(ns.FISH_TABLES[water.table]) do
		if Fish.InSeason(row[3]) then
			local offer = { id = row[1], share = row[2], mark = row[3], map = water.map, schools = Fish.Schools(water.map, row[1]) }
			FishLine(story, offer, BiteWords(offer), index > 1)
		end
	end
end

local function DrawFish(story, offer)
	local best = offer.waters[1].water
	local name, link, quality = U.ItemInfo(offer.id)
	name, link = name or Name(offer.id), link or "item:" .. offer.id
	local mark, price, schools = Mark(offer.mark), Price(offer.id), offer.schools
	story:Banner({ art = { area = best.zone }, over = WaterName(best), name = name, story = Words({ n = 2, L.FISH_SHARE_OF:format(Often(offer.share)), Loses(best.base) }, U.SEPARATOR),
		rewards = { { item = link, icon = U.ItemIcon(offer.id), quality = quality, name = (Caught(offer.id)), run = function() U.ItemClick(link) end } },
		buttons = Actions(offer), note = Words({ n = 3, mark, price, schools and U.Plural(#schools, L.FISH_SCHOOL_ONE, L.FISH_SCHOOL_MANY) }) })
	story:Head(L.FISH_WATERS)
	local atlas = Maps()
	for index, one in ipairs(offer.waters) do
		local map = Fish.Map(one.water.zone)
		story:Line({ name = WaterName(one.water), where = Loses(one.water.base), state = Often(one.share),
			rule = index > 1, button = atlas and map and { L.FISH_ATLAS, function() atlas.ShowMap(map) end, L.FISH_ATLAS_DESC } or nil })
	end
end

local function Key(entry) return entry.areas and entry.zone .. ":" .. entry.table .. ":" .. entry.base or entry.id end

local function Tile(entry)
	if entry.areas then
		return { name = Fish.Name(entry.zone), word = Places(entry), role = entry.kept >= 100 and "good" or "gold",
			art = { area = entry.zone }, tip = L.FISH_KEEP:format(entry.kept) .. U.SEPARATOR .. L.FISH_ASKED:format(Fish.Asked(entry.base)) }
	end
	local name = U.ItemName(entry.id)
	local best = entry.waters[1].water
	local got = Fish.Caught(entry.id) > 0
	return { name = name or Name(entry.id), pending = not name, word = Often(entry.share) .. U.SEPARATOR .. Fish.Name(best.zone), art = { area = best.zone },
		role = "soft", sign = got and "check" or nil, signRole = "good", tip = (Caught(entry.id)) }
end

local function Read()
	found = found or Gather()
	local kind = ns.Mine().fishKind
	if not TITLES[kind or ""] then kind = found.here[1] and "here" or "reach" end
	page.kind = kind
	local list, ready = search:Keep(found[kind])
	local none = search.active() and L.FISH_NOT_FOUND or kind == "here" and L.FISH_HERE_NONE or L.FISH_REACH_NONE
	local tabs = {}
	for index, key in ipairs(Fish.KINDS) do
		tabs[index] = { key, TITLES[key] .. (key == "reach" and #found.reach > 0 and U.SEPARATOR .. #found.reach or "") }
	end
	local state = { head = L.FISH_ASK, tabs = tabs, chosen = kind, foot = kind ~= "here" and SkillWords() or nil }
	if kind == "here" then
		state.draw = function(story) DrawHere(story, list, none) end
		if ready == false then state.draw = function(story) story:Words(L.RARE_LOADING, "GameTooltipText", "soft", 20) end end
		return state
	end
	local chosen
	for _, entry in ipairs(list) do if Key(entry) == picked[kind] then chosen = entry end end
	chosen = chosen or list[1]
	state.entries, state.picked = list, chosen
	state.draw = function(story)
		if ready == false then return story:Words(L.RARE_LOADING, "GameTooltipText", "soft", 20) end
		if not chosen then return story:Words(none, "GameTooltipText", "muted", 20) end
		story:Words(ABOUT[kind], "GameTooltipTextSmall", "muted")
		story:Gap(8)
		if chosen.areas then DrawWater(story, chosen) else DrawFish(story, chosen) end
	end
	return state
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
		page = ns.Journey({ read = Read, tile = Tile, pick = function(entry) picked[page.kind] = Key(entry) end,
			tool = function(window) return search:Tool(window) end,
			choose = function(kind) ns.Mine().fishKind = kind end,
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
