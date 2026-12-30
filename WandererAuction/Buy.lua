local _, ns = ...
local L = ns.L


-- Buying, as the game's own auction house: on the left, its categories and
-- their subcategories (the game's own list, else the item classes: weapons by
-- type, armor by type and slot...), the one chosen in gold; at the top, the
-- words to search within it, a range of levels, the rarities shown, usable
-- only, your favorites. Below, the results in a table, sorted by name, level
-- or price (a click on a column's title), each with its usual price (14 days:
-- the price in green when well under it, red when well over) and what a
-- merchant gives (in green when it is more). A result chosen takes the
-- table's place (a button goes back): a commodity by the quantity (its total,
-- the average, the dearest one you will pay), an item by its auctions, the
-- cheapest first, bought or bid on. Every purchase and every bid is asked
-- first (and the game wants your click for it). One click puts it on your
-- shopping list.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local TOTAL_AT, ALL_AT = 250, 142 -- the total's place after how many; where the All button starts (less, number, more)
local Safe, Clean = U and U.Safe, U and U.Clean
local AH = ns.AH

local AUCTION_ROWS = 20 -- (the most shown: as many as the height holds)
local QTY_WIDTH = 64 -- an item's auctions: the count's column, before the buyout's
local bidShift = 160 -- the bid's column, from the buyout's (wider with the room, see Fit)
local auctionStep = 30 -- an auction's line and the space under it (taller with the size of the words)
local RAIL_WIDTH, RAIL_ROWS = 180, 40
local USUAL_GOOD, USUAL_DEAR = 0.9, 1.25 -- a price under 90 % of its usual one: good; over 125 %: dear

local box, list, results = nil, nil, {}
local chosen, auctions, auctionOffset, auction = nil, {}, 0, nil
local detail, buttons = {}, {}
local pendingSearch, pendingQuery -- waiting for the auction house to be ready (the search to send, a look)
-- This page's search sent, its answer not read yet (sent again when the page comes back and another page's
-- search took its place); that answer come while the page was put away (read when it comes back).
local again, unread = nil, false
local last -- the last search of the visit (words or favorites): sent again by a column's title
local buying -- a commodity's purchase under way, this page's or the good deals' (ns.BuyLot)
local Again -- (below: the one chosen looked at again)
local category -- the game's category chosen (its filters), or nil for all

local Ready = ns.Ready

-- What the search keeps between visits, for this character: its filters, its sort.
local function Saved()
	local db = ns.Mine()
	-- (once the whole account's: let go, each character starts from the game's)
	local account = ns.DB()
	account.filters, account.sort = nil, nil
	-- The game's own defaults, once they are there (its auction house loaded).
	if type(db.filters) ~= "table" then
		db.filters = {}
		for filter, on in pairs(AUCTION_HOUSE_DEFAULT_FILTERS or {}) do db.filters[filter] = on end
	end
	db.sort = db.sort or "price"
	return db
end

local function Filters() return Saved().filters or {} end

-- The game's filters shown at the top: the rarities (Poor to Epic) and usable only, by their names in the game's
-- list (none of them where the game has no such list: its saved filters then, as they are).
local QUALITIES = { { "PoorQuality", 0 }, { "CommonQuality", 1 }, { "UncommonQuality", 2 }, { "RareQuality", 3 }, { "EpicQuality", 4 } }
local function FilterValue(name)
	local filters = Enum and Enum.AuctionHouseFilter
	return type(filters) == "table" and filters[name] or nil
end

-- The categories --------------------------------------------------------------------------------------------
-- A tree of { name, filters (the game's item class filters), implicitFilter, children, depth }: the game's own
-- (AuctionCategories, once its auction house is loaded), else made from the item classes.

local tree, treeFromGame -- (made once; again once the game's own list is there)
local expanded = {} -- the categories opened, this visit

local function GameTree()
	local source = rawget(_G, "AuctionCategories")
	if type(source) ~= "table" or not source[1] then return nil end
	local function Copy(data, depth)
		if type(data) ~= "table" or type(data.name) ~= "string" then return nil end
		if type(data.flags) == "table" and data.flags.WOW_TOKEN_FLAG then return nil end
		local node = { name = data.name, filters = data.filters, implicitFilter = data.implicitFilter, depth = depth, children = {} }
		for _, child in ipairs(type(data.subCategories) == "table" and data.subCategories or {}) do
			local made = Copy(child, depth + 1)
			if made then node.children[#node.children + 1] = made end
		end
		return node
	end
	local made = {}
	for _, data in ipairs(source) do made[#made + 1] = Copy(data, 0) end
	return made[1] and made or nil
end

-- (the classic item classes in the game's order: weapons, armor, containers, consumables, trade goods,
-- projectiles, quivers, recipes, reagents, gems, miscellaneous, quest items)
local CLASSES = { 2, 4, 1, 0, 7, 6, 11, 9, 5, 3, 15, 12 }
local ARMOR = 4
-- Armor by slot, for each kind of armor (cloth: the cloaks too; miscellaneous: the jewels and what is held).
local SLOTS = { { 1, "INVTYPE_HEAD" }, { 3, "INVTYPE_SHOULDER" }, { 5, "INVTYPE_CHEST", 20 }, { 6, "INVTYPE_WAIST" },
	{ 7, "INVTYPE_LEGS" }, { 8, "INVTYPE_FEET" }, { 9, "INVTYPE_WRIST" }, { 10, "INVTYPE_HAND" } }
local ARMOR_SLOTS = { [0] = { { 2, "INVTYPE_NECK" }, { 11, "INVTYPE_FINGER" }, { 12, "INVTYPE_TRINKET" }, { 23, "INVTYPE_HOLDABLE" } },
	[1] = SLOTS, [2] = SLOTS, [3] = SLOTS, [4] = SLOTS }

local function ClassName(class)
	return U.Clean(U.Safe(C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo"), class))
end
local function SubclassName(class, sub)
	return U.Clean(U.Safe(C_Item and C_Item.GetItemSubClassInfo or rawget(_G, "GetItemSubClassInfo"), class, sub))
end

local function ClassTree()
	local made = {}
	for _, class in ipairs(CLASSES) do
		local name = ClassName(class)
		if type(name) == "string" and name ~= "" then
			local node = { name = name, filters = { { classID = class } }, depth = 0, children = {} }
			for sub = 0, 20 do
				local subName = SubclassName(class, sub)
				if type(subName) == "string" and subName ~= "" then
					local child = { name = subName, filters = { { classID = class, subClassID = sub } }, depth = 1, children = {} }
					for _, slot in ipairs(class == ARMOR and ARMOR_SLOTS[sub] or {}) do
						local word = _G[slot[2]]
						if type(word) == "string" then
							local filters = { { classID = class, subClassID = sub, inventoryType = slot[1] } }
							if slot[3] then filters[2] = { classID = class, subClassID = sub, inventoryType = slot[3] } end
							child.children[#child.children + 1] = { name = word, filters = filters, depth = 2, children = {} }
						end
					end
					node.children[#node.children + 1] = child
				end
			end
			made[#made + 1] = node
		end
	end
	return made
end

-- The tree, the game's once it is there.
local function Tree()
	if not tree or not treeFromGame then
		local game = GameTree()
		if game then
			tree, treeFromGame = game, true
		elseif not tree then
			tree = ClassTree()
		end
	end
	return tree
end
ns.BuyCategories = Tree -- (tests)

-- The rows of the rail: all categories, then each one, its children under it when opened.
local function RailRows()
	local rows = { { all = true, depth = 0, children = {} } }
	local function Add(nodes)
		for _, node in ipairs(nodes) do
			rows[#rows + 1] = node
			if expanded[node] then Add(node.children) end
		end
	end
	Add(Tree())
	return rows
end

local function Sorts()
	local order = Enum.AuctionHouseSortOrder
	local first = ({ price = order.Price, name = order.Name, level = order.Level })[Saved().sort] or order.Price
	local second = first == order.Price and order.Name or order.Price
	return { { sortOrder = first, reverseSort = Saved().sort == "level" }, { sortOrder = second, reverseSort = false } }
end

-- Searching ---------------------------------------------------------------------------------------------

-- The query as set: words, category, filters, levels, sort.
local function Query(text)
	local filters = {}
	if FilterValue("PoorQuality") then
		-- The rarities lit (none lit: all of them), usable only when asked.
		local qualities = {}
		for _, quality in ipairs(QUALITIES) do
			local value = FilterValue(quality[1])
			if value and Filters()[value] then qualities[#qualities + 1] = value end
		end
		if not qualities[1] then
			for _, quality in ipairs(QUALITIES) do qualities[#qualities + 1] = FilterValue(quality[1]) end
			-- (those without a button of their own: asked too, or they would never be found)
			for _, name in ipairs({ "LegendaryQuality", "ArtifactQuality" }) do qualities[#qualities + 1] = FilterValue(name) end
		end
		for _, value in ipairs(qualities) do filters[#filters + 1] = value end
		local usable = FilterValue("UsableOnly")
		if usable and Filters()[usable] then filters[#filters + 1] = usable end
	else
		for filter, on in pairs(Filters()) do
			if on then filters[#filters + 1] = filter end
		end
	end
	if category and category.implicitFilter then filters[#filters + 1] = category.implicitFilter end
	local minimum, maximum = tonumber(detail.minLevel:GetText()), tonumber(detail.maxLevel:GetText())
	return { searchString = text, sorts = Sorts(), filters = filters, itemClassFilters = category and category.filters or {},
		minLevel = minimum and minimum > 0 and minimum or nil, maxLevel = maximum and maximum > 0 and maximum or nil }
end

-- Your recent searches (the words), the last first, this character's own: 8 kept, one of them clicked to search
-- again, forgotten by a right click.
local RECENT_KEPT, RECENT_LEAST = 8, 10 -- (cut to this many letters at the shortest)
local recent = {} -- the buttons
local TOP, TOP_RECENT = 92, 122 -- where the table starts: under the filters, under your recent searches too
local function Recent()
	local mine = ns.Mine()
	mine.searches = type(mine.searches) == "table" and mine.searches or {}
	return mine.searches
end
ns.RecentSearches = Recent -- (tests)

local DrawRecent, Choose -- (below)
local function Remember(text)
	local searches, folded = Recent(), text:lower()
	for index = #searches, 1, -1 do
		if type(searches[index]) ~= "string" or searches[index]:lower() == folded then table.remove(searches, index) end
	end
	table.insert(searches, 1, text)
	while #searches > RECENT_KEPT do table.remove(searches) end
	DrawRecent()
end

local DrawResults
local ANSWER = 15 -- seconds the auction house has to answer (a later answer is read all the same)
-- A search sent as soon as the auction house takes it, its loading screen in the results' place until then.
-- search: the whole of it, to send it again; send: the game's call.
local function Search(search, send)
	-- (a result chosen: the results' place given back, else the answer is never read, Ours)
	if chosen then Choose(nil) end
	last, results = search, {}
	list.empty:Hide()
	detail.loading:Start(L.LOADING_SEARCH)
	DrawResults()
	if not Ready() then
		pendingSearch = search
		return
	end
	pendingSearch = nil
	ns.browsing, again, unread = "buy", search, false
	send()
	C_Timer.After(ANSWER, function()
		if again ~= search or last ~= search or chosen or unread or pendingSearch then return end
		detail.loading:Stop()
		list.empty:SetText(L.GEAR_NO_ANSWER)
		list.empty:Show()
	end)
end

local function Browse(text)
	text = strtrim(text or "")
	if text == "" and not category then return end
	if text ~= "" then Remember(text) end
	Search(function() Browse(text) end, function() Safe(AH.SendBrowseQuery, Query(text)) end)
end

local function Favorites()
	Search(Favorites, function() Safe(AH.SearchForFavorites, Sorts()) end)
end

local asked = false -- the rest of the results asked, not come yet
function DrawResults()
	if not (list and list:IsVisible()) then return end
	local offset = list:Clamp(#results)
	-- (no usual price for any of them, as for most searches of a buyer: the column left blank, not a wall of "-")
	local anyUsual = false
	for _, entry in ipairs(results) do
		if ns.Market(entry.id) then
			anyUsual = true
			break
		end
	end
	for index, row in ipairs(list.rows) do
		local entry = results[index + offset]
		local values
		if entry then
			if entry.name == "" then ns.Describe(entry) end
			local vendor = ns.Vendor(entry.link)
			local better = vendor > 0 and entry.minPrice and vendor > entry.minPrice
			-- (the price against its usual one: green well under it, red well over)
			local usual = ns.Market(entry.id)
			local price = entry.minPrice and U.Coins(entry.minPrice) or ""
			local tone = usual and entry.minPrice and (entry.minPrice <= usual * USUAL_GOOD and "good" or entry.minPrice >= usual * USUAL_DEAR and "bad")
			-- (the coins keep their own colors: the gap said in front, in green or red, -25 % or +40 %)
			if tone then
				local gap = math.floor((entry.minPrice / usual - 1) * 100 + 0.5)
				price = Skin.Colorize(("%+d %%"):format(gap), tone) .. "  " .. price
			end
			values = {
				level = entry.level and entry.level > 1 and tostring(entry.level) or "",
				total = tostring(entry.total or ""),
				price = price,
				usual = usual and U.Coins(usual) or (anyUsual and Skin.Colorize("-", "muted") or ""),
				merchant = vendor > 0 and Skin.Colorize((better and "+ " or "") .. U.Coins(vendor), better and "good" or "muted") or "",
			}
		end
		row:Fill(entry, entry ~= nil and chosen ~= nil and entry.id == chosen.id, values, entry and entry.favorite and L.FAVORITE or nil, "gold")
	end
	list:SetSort(Saved().sort)
	-- Scrolled to the end of what came: the rest asked, as the game does.
	if results[1] and offset + #list.rows >= #results and not asked and not Clean(Safe(AH.HasFullBrowseResults)) then
		asked = true
		Safe(AH.RequestMoreBrowseResults)
	end
end

local function ReadResults()
	if pendingSearch == again then pendingSearch = nil end
	asked, again, unread = false, nil, false
	results = {}
	local cheapest = {}
	local found = Safe(AH.GetBrowseResults)
	for _, result in ipairs(type(found) == "table" and found or {}) do
		local key = result.itemKey
		local id = type(key) == "table" and Clean(key.itemID)
		if id then
			local entry = { key = key, id = id, total = Clean(result.totalQuantity) or 0, minPrice = Clean(result.minPrice),
				name = "", quality = 1, favorite = Clean(Safe(AH.IsFavoriteItem, key)) and true or false,
				level = Clean(key.itemLevel) }
			if #results < 40 then ns.Describe(entry) end
			-- (one row per variant of an item: its own price, and the cheapest of them for the item, remembered below)
			if entry.minPrice and entry.minPrice > 0 then
				local variant = ns.VariantKey(key)
				cheapest[id], cheapest[variant] = math.min(cheapest[id] or entry.minPrice, entry.minPrice), math.min(cheapest[variant] or entry.minPrice, entry.minPrice)
			end
			results[#results + 1] = entry
		end
	end
	for each, price in pairs(cheapest) do ns.Remember(each, price) end
	detail.loading:Stop()
	list.empty:SetText(L.NOTHING_FOUND)
	list.empty:SetShown(not results[1])
	DrawResults()
end

-- The auctions of the item chosen (or the cheapest of a commodity).
local function Look()
	if not chosen then return end
	if not Ready() then
		pendingQuery = true
		return
	end
	pendingQuery, chosen.unread = false, nil
	-- (by price whatever the list's order: the first one is the cheapest)
	local order = Enum.AuctionHouseSortOrder
	Safe(AH.SendSearchQuery, chosen.key, { { sortOrder = order.Price, reverseSort = false }, { sortOrder = order.Name, reverseSort = false } }, true)
	local mine = chosen
	C_Timer.After(ANSWER, function()
		if chosen ~= mine or mine.nothing ~= nil or auctions[1] or pendingQuery or mine.unread then return end
		Skin.Waiting(detail.sub)
		detail.sub:SetText(L.GEAR_NO_ANSWER)
	end)
end

-- A commodity ------------------------------------------------------------------------------------------

-- What buying this many costs, from the cheapest up (your own auctions left out): the total, how many can
-- be bought, whether enough, the dearest one paid.
local function Cost(quantity)
	local id = chosen.id
	local count = Clean(Safe(AH.GetNumCommoditySearchResults, id)) or 0
	local left, total, available, top = quantity, 0, 0, 0
	for index = 1, count do
		local result = Safe(AH.GetCommoditySearchResultInfo, id, index)
		if type(result) == "table" then
			local here = (Clean(result.quantity) or 0) - (Clean(result.numOwnerItems) or 0)
			local unit = Clean(result.unitPrice) or 0
			available = available + math.max(0, here)
			local take = math.max(0, math.min(here, left))
			if take > 0 then top = unit end
			total, left = total + take * unit, left - take
		end
	end
	return total, available, left <= 0, top
end

-- How much, how many ------------------------------------------------------------------------------------

local sold = {} -- the auctions bought: never bought again, whatever a list not read again still holds
local run -- an item's series under way: { left = how many are still wanted, waiting = the purchase not answered yet }
local Update -- (below: all that is shown, drawn again)
local DrawAuctions

-- The whole answer of the game came (nothing more to ask for).
local function Complete()
	if not chosen then return true end
	if chosen.commodity then return Clean(Safe(AH.HasFullCommoditySearchResults, chosen.id)) and true or false end
	return Clean(Safe(AH.HasFullItemSearchResults, chosen.key)) and true or false
end

-- The rest of the answer asked, once until it comes.
local function AskMore()
	chosen.askedMore = true
	if chosen.commodity then Safe(AH.RequestMoreCommoditySearchResults, chosen.id) else Safe(AH.RequestMoreItemSearchResults, chosen.key) end
end

local function Buyable(entry)
	return entry.buyout ~= nil and entry.buyout > 0 and not entry.mine and not sold[entry.id]
end

-- An item's auctions to buy for this many: from the one chosen on, whole auctions (one with several in it counts for
-- them all), those with a buyout that are not yours. Returns them, how many they hold, what they cost.
local function Series(wanted)
	local picked, held, total = {}, 0, 0
	local started = auction == nil
	for _, entry in ipairs(auctions) do
		if entry == auction then started = true end
		if started and held < wanted and Buyable(entry) then
			picked[#picked + 1] = entry
			held, total = held + math.max(1, entry.quantity or 1), total + entry.buyout
		end
	end
	return picked, held, total
end

-- How many can be bought now: a commodity's on sale (not yours), an item's from the auction chosen on.
local function Available()
	if not chosen then return 0 end
	if chosen.commodity then return (select(2, Cost(0))) end
	return (select(2, Series(math.huge)))
end

-- How many are wanted: the number in the box, between one and what is on sale (a series under way: what is left of it).
local function Wanted()
	if not chosen then return 1 end
	if run then return math.max(1, run.left) end
	if detail.all then return math.max(1, Available()) end
	local wanted = math.max(1, math.floor(tonumber(detail.want) or 1))
	-- (only once everything came: the rest may still be coming)
	if Complete() then wanted = math.min(wanted, math.max(1, Available())) end
	return wanted
end

-- What is offered now: what would be bought, for how much, whether it can be, whether you can pay it.
local function Offer()
	local offer = { count = 0, total = 0, enough = false, wanted = 1 }
	if not chosen then return offer end
	local wanted = Wanted()
	offer.wanted = wanted
	if chosen.commodity then
		local total, _, enough = Cost(wanted)
		offer.total, offer.enough, offer.count = total, enough, wanted
	else
		local picked, held, total = Series(wanted)
		offer.list, offer.count, offer.total, offer.enough = picked, held, total, picked[1] ~= nil
	end
	local money = Clean(Safe(GetMoney))
	offer.poor = money ~= nil and offer.enough and offer.total > money
	offer.short = offer.poor and offer.total - money or 0
	return offer
end

-- The number wanted changed by you: a series under way is let go, the box says it.
local function SetWant(number, all)
	run = nil
	detail.all = all or false
	detail.want = math.max(1, math.floor(tonumber(number) or 1))
	if chosen and Complete() then detail.want = math.min(detail.want, math.max(1, Available())) end
	Update()
end

function Update()
	if not (chosen and detail.frame) then return end
	-- (nothing on sale: said once, in the list's place, no number to choose nor total under it)
	for _, piece in ipairs({ detail.qty, detail.totalCaps, detail.total, detail.average }) do piece:SetShown(not chosen.nothing) end
	local offer = Offer()
	local commodity = chosen.commodity
	-- Not all of them came yet: the rest asked (once until it comes), the total said after.
	if offer.count < offer.wanted or (commodity and not offer.enough) then
		if not Complete() and not chosen.askedMore then
			AskMore()
			detail.total:SetText(L.SEARCHING)
			detail.average:SetText("")
			buttons.buy:SetEnabled(false)
			return
		end
	end
	local wanted = offer.wanted
	if not detail.amount:HasFocus() then detail.amount:SetText(tostring(wanted)) end
	detail.series = {}
	for _, entry in ipairs(offer.list or {}) do detail.series[entry] = true end
	local available = Available()
	detail.allButton:SetText(L.ALL_COUNT:format(available))
	detail.allButton:Fit()
	-- (the total never under the All button: pushed after it when its number grows long)
	local from = detail.allButton:GetLeft() and detail.qty:GetLeft() and detail.allButton:GetLeft() - detail.qty:GetLeft() or ALL_AT
	local at = math.max(TOTAL_AT, math.floor(from + detail.allButton:GetWidth() + 18 + 0.5))
	detail.totalCaps:ClearAllPoints()
	detail.totalCaps:SetPoint("TOPLEFT", detail.qty, "TOPLEFT", at, 0)
	-- The total, big; the price of each when several; what is missing in red when you cannot pay.
	if offer.enough then
		detail.total:SetText(U.Coins(offer.total))
		detail.total:SetTextColor(Skin.RGB(offer.poor and "bad" or "text"))
		detail.average:SetText(offer.poor and Skin.Colorize(L.SHORT_OF:format(U.Coins(offer.short)), "bad")
			or offer.count > 1 and L.AVERAGE_EACH:format(U.Coins(math.floor(offer.total / offer.count))) or "")
	else
		detail.total:SetTextColor(Skin.RGB("bad"))
		detail.total:SetText(available > 0 and L.NOT_ENOUGH or L.NOTHING_FOUND)
		detail.average:SetText("")
	end
	-- The button says what it costs: nothing is bought but by it.
	local direct = ns.BuyDirect(commodity)
	local first = offer.list and offer.list[1]
	local text = L.BUY
	if not direct then
		text = L.GEAR_BUY_IN_GAME
	elseif offer.enough then
		-- (an item bought auction by auction: one per click, the price of this one, how many still wait after it)
		local after = first and offer.count - math.max(1, first.quantity or 1) or 0
		if first and run then text = after > 0 and L.BUY_NEXT:format(U.Coins(first.buyout), after) or L.BUY_FOR:format(U.Coins(first.buyout))
		elseif first and after > 0 then text = L.BUY_FIRST:format(U.Coins(first.buyout), after)
		else text = L.BUY_FOR:format(U.Coins(offer.total)) end
	end
	buttons.buy:SetText(text)
	buttons.buy:SetEnabled(offer.enough and (not direct or (not offer.poor and not buying and not (run and run.waiting))) and true or false)
	buttons.shopping:SetText(wanted > 1 and (L.TO_SHOPPING .. " \194\183 " .. wanted) or L.TO_SHOPPING)
	buttons.shopping:Fit()
	-- A bid only where one is possible (an auction with a least bid, not yours).
	local bidding = not commodity and direct and auction ~= nil and (auction.minBid or 0) > 0 and not auction.mine
	buttons.bidOpen:SetShown(bidding and true or false)
	if not bidding then detail.bidOpen = false end
	detail.bidBox:SetShown(detail.bidOpen and true or false)
	local bid = detail.bidMoney:Get()
	buttons.bid:SetEnabled(bidding and bid >= (auction.minBid or 0) and true or false)
	detail.item:SetPoint("BOTTOMRIGHT", detail.bidOpen and detail.bidBox or buttons.buy, "TOPRIGHT", 0, 10)
	DrawAuctions()
end

local function ShowCommodity()
	local first = Safe(AH.GetCommoditySearchResultInfo, chosen.id, 1)
	local unit = type(first) == "table" and Clean(first.unitPrice)
	if unit then ns.Remember(chosen.id, unit) end
	-- Its prices, the cheapest first: how many at each (yours left out, as in what is bought).
	auctions = {}
	for index = 1, Clean(Safe(AH.GetNumCommoditySearchResults, chosen.id)) or 0 do
		local result = Safe(AH.GetCommoditySearchResultInfo, chosen.id, index)
		local here = type(result) == "table" and (Clean(result.quantity) or 0) - (Clean(result.numOwnerItems) or 0) or 0
		if here > 0 then auctions[#auctions + 1] = { quantity = here, unit = Clean(result.unitPrice) or 0 } end
	end
	local onSale = Clean(Safe(AH.GetCommoditySearchResultsQuantity, chosen.id)) or 0
	chosen.nothing = not unit
	Skin.Waiting(detail.sub)
	detail.sub:SetText(unit and L.ON_SALE:format(onSale) or "")
	Update()
end

-- An item: its auctions ------------------------------------------------------------------------------

-- An auction's bid in words: yours when you are the highest bidder, else someone's current one, else the least
-- to offer; nil without a bid at all. With its color's role.
local function BidWords(entry)
	if not ((entry.bid and entry.bid > 0) or (entry.minBid and entry.minBid > 0)) then return nil end
	if entry.highest then return L.BID_YOURS, "good" end
	if entry.bid and entry.bid > 0 then return L.BID_CURRENT, "muted" end
	return L.BID_MINIMUM, "muted"
end
ns.BuyBidWords = BidWords -- (tests)

-- You, the highest bidder on an auction (the game names its bidder).
local function HighestBidder(result)
	local bidder = Clean(result.bidder)
	if not bidder then return false end
	local me = Clean(Safe(UnitGUID, "player"))
	return me ~= nil and bidder == me
end
ns.BuyHighestBidder = HighestBidder -- (tests)
function ns.BuyChosen() return chosen, auction, buttons.buy, buttons.bid end -- (tests)
function ns.BuyPanel() return detail, buttons end -- (tests)

-- How many auctions the list shows: as many as its place holds (four before it is laid out).
local function Rows()
	local height = U.Measure(detail.item, "GetHeight", 0)
	if height <= 0 then return 4 end
	return math.max(2, math.min(#detail.auctionRows, math.floor((height - 28) / auctionStep)))
end

-- A commodity's price: how many at that price, each; lit when a purchase of this many takes some of them.
local function FillPrice(row, entry, taken)
	row.chosen:SetShown(taken)
	row.qty:SetText(tostring(entry.quantity))
	row.buyout:SetText(U.Coins(entry.unit))
	row.buyout:ClearAllPoints()
	row.buyout:SetPoint("LEFT", row, "LEFT", 8 + QTY_WIDTH, 0)
	for _, text in ipairs({ row.each, row.bid, row.bidWhat, row.time }) do text:SetText("") end
end

function DrawAuctions()
	local rows = Rows()
	auctionOffset = math.max(0, math.min(auctionOffset, #auctions - rows))
	if chosen and auctions[1] and auctionOffset + rows >= #auctions and not chosen.askedMore and not Complete() then AskMore() end
	local commodity = chosen and chosen.commodity
	detail.itsAuctions:SetShown(not commodity)
	detail.itsPrices:SetShown(commodity and true or false)
	-- (a commodity's prices a purchase of this many takes: the first ones, until it has enough)
	local above, wanted = 0, commodity and Wanted() or 0
	for index = 1, commodity and math.min(auctionOffset, #auctions) or 0 do above = above + auctions[index].quantity end
	local anyBid = false
	for _, entry in ipairs(auctions) do
		if (entry.minBid or 0) > 0 or (entry.bid or 0) > 0 then anyBid = true end
	end
	-- (no line, no titles; no bid possible on any of them: no column for it)
	detail.heads[1]:SetShown(auctions[1] ~= nil)
	detail.heads[2]:SetShown(auctions[1] ~= nil and not commodity)
	detail.heads[3]:SetShown(anyBid)
	detail.heads[4]:SetShown(auctions[1] ~= nil and not commodity)
	detail.priceHead:SetShown(auctions[1] ~= nil and commodity and true or false)
	for index, row in ipairs(detail.auctionRows) do
		local entry = index <= rows and auctions[index + auctionOffset] or nil
		row.entry = entry
		row:SetShown(entry ~= nil)
		if entry and commodity then
			FillPrice(row, entry, above < wanted)
			above = above + entry.quantity
		elseif entry then
			-- (the auctions a purchase of this many takes, from the one chosen on)
			row.chosen:SetShown(detail.series ~= nil and detail.series[entry] == true)
			local quantity = math.max(1, entry.quantity or 1)
			row.qty:SetText(tostring(quantity))
			-- (several in one auction: the price each under the buyout; one alone: the buyout in the middle)
			local each = entry.buyout and quantity > 1 and L.QUEUE_EACH:format(U.Coins(math.floor(entry.buyout / quantity)))
			row.buyout:SetText(entry.buyout and U.Coins(entry.buyout) or Skin.Colorize(L.NO_BUYOUT, "muted"))
			row.buyout:ClearAllPoints()
			if each then
				row.buyout:SetPoint("TOPLEFT", row, "TOPLEFT", 8 + QTY_WIDTH, -1)
			else
				row.buyout:SetPoint("LEFT", row, "LEFT", 8 + QTY_WIDTH, 0)
			end
			row.each:SetText(each or "")
			-- The bid: someone's (the current one, yours when you are the highest), else the least to offer.
			local word, tone = BidWords(entry)
			local shown = entry.bid and entry.bid > 0 and entry.bid or entry.minBid
			row.bid:SetText(shown and shown > 0 and U.Coins(shown) or "")
			row.bid:ClearAllPoints()
			if word then
				row.bid:SetPoint("TOPLEFT", row, "TOPLEFT", 8 + QTY_WIDTH + bidShift, -2)
			else
				row.bid:SetPoint("LEFT", row, "LEFT", 8 + QTY_WIDTH + bidShift, 0)
			end
			row.bidWhat:SetText(word or "")
			row.bidWhat:SetTextColor(Skin.RGB(tone or "muted"))
			row.time:SetText((entry.mine and (Skin.Colorize(L.YOURS, "gold") .. "  ") or "") .. ns.TimeLeft(entry.timeLeft))
		end
	end
	detail.noAuction:SetShown(chosen ~= nil and chosen.nothing == true)
	detail.auctionBar:SetHeight(rows * auctionStep - 2)
	detail.auctionBar:Set(#auctions, rows, auctionOffset)
end

local function ChooseAuction(entry)
	-- (the same auction come again, refreshed: the bid you chose kept while the auction still takes it)
	local same = entry and auction and entry.id ~= nil and entry.id == auction.id
	auction = entry
	if entry and entry.minBid and not (same and detail.bidMoney:Get() >= entry.minBid) then detail.bidMoney:Set(entry.minBid) end
	Update()
end

local function ShowItem()
	auctions = {}
	local count = Clean(Safe(AH.GetNumItemSearchResults, chosen.key)) or 0
	for index = 1, count do
		local result = Safe(AH.GetItemSearchResultInfo, chosen.key, index)
		local id = type(result) == "table" and Clean(result.auctionID)
		-- (one bought is not shown again: the game may still list it until it reads its list again)
		if id and not sold[id] then
			auctions[#auctions + 1] = { id = id, buyout = Clean(result.buyoutAmount),
				bid = Clean(result.bidAmount), minBid = Clean(result.minBid), quantity = Clean(result.quantity) or 1,
				timeLeft = Clean(result.timeLeft), mine = Clean(result.containsOwnerItem) and true or false,
				link = Clean(result.itemLink), highest = HighestBidder(result) }
		end
	end
	local cheapest = auctions[1] and auctions[1].buyout
	if cheapest then ns.Remember(chosen.id, math.floor(cheapest / math.max(1, auctions[1].quantity))) end
	Skin.Waiting(detail.sub)
	chosen.nothing = not auctions[1]
	detail.sub:SetText(auctions[1] and L.ON_SALE:format(#auctions) or "")
	-- The one chosen, still there: kept; else the cheapest you can buy.
	local keep
	for _, entry in ipairs(auctions) do
		if auction and entry.id == auction.id then keep = entry end
	end
	if not keep then
		for _, entry in ipairs(auctions) do
			if not keep and Buyable(entry) then keep = entry end
		end
	end
	-- (opened from Gear: the very auction of that piece, said when it is gone)
	local want = chosen.want
	if want and auctions[1] then
		local found
		for _, entry in ipairs(auctions) do
			if not found and entry.buyout == want.buyout and U.SamePiece(entry.link, want.link) then found = entry end
		end
		if found or Clean(Safe(AH.HasFullItemSearchResults, chosen.key)) then
			chosen.want = nil
			if found then keep = found else W.Print(L.BUY_UNAVAILABLE) end
		end
	end
	ChooseAuction(keep or auctions[1])
end

-- A result's card (its right click, its "⋯"): a favorite (the game's own) or one no more, to the shopping list.
local function ResultCard(owner, entry, atCursor)
	Skin.ActionCard(owner, { title = entry.name ~= "" and entry.name or nil, atCursor = atCursor, rows = {
		{ text = entry.favorite and L.FAVORITE_OFF or L.FAVORITE_ON, glyph = "star", onClick = function()
			entry.favorite = not entry.favorite
			Safe(AH.SetFavoriteItem, entry.key, entry.favorite)
			DrawResults()
		end },
		{ text = L.TO_SHOPPING, glyph = "plus", onClick = function() ns.AskShopping(entry.id) end },
		-- (a merchant buys it: kept among the good deals, to come back when it sells under his price)
		ns.DealVendor and ns.DealVendor(entry.id) > 0 and { text = L.DEAL_WATCH, glyph = "plus", onClick = function()
			ns.AddDeal(entry.id, entry.commodity, entry.key)
		end } or nil,
	} })
end

function Choose(entry, mouse)
	if mouse == "RightButton" then
		if entry then ResultCard(nil, entry, true) end
		return
	end
	chosen, auctions, auction, auctionOffset, run = entry, {}, nil, 0, nil
	if not detail.frame then return end
	-- (the one chosen takes the results' place, as in the game's window; back: the results as they were)
	detail.frame:SetShown(entry ~= nil)
	list:SetShown(entry == nil)
	if entry then
		entry.nothing = nil -- (not answered yet)
		if not entry.described then ns.Describe(entry) end
		detail.icon:Set(entry.icon, entry.quality)
		detail.name:SetText(entry.name or "")
		Skin.Quality(detail.name, entry.quality)
		local vendor = ns.Vendor(entry.link)
		local usual = ns.Market(entry.id)
		local _, age = ns.Price(entry.id)
		detail.usual.value:SetText(usual and U.Coins(usual) or Skin.Colorize(L.NEVER_SEEN, "muted"))
		detail.seen.value:SetText(age and (ns.Fresh(entry.id) .. ns.Age(age)) or "")
		detail.merchant.value:SetText(vendor > 0 and U.Coins(vendor) or L.NO_MERCHANT)
		-- (a merchant buys it: one click to keep it among the good deals)
		if buttons.deals then buttons.deals:SetShown(vendor > 0 and ns.Deals and not ns.Deals()[entry.id] or false) end
		Skin.Waiting(detail.sub, L.LOADING_SEARCH)
		-- (one number, one to start; a series, a bid unfolded and a number let go of)
		detail.want, detail.all, detail.bidOpen, detail.series = 1, false, false, nil
		detail.amount:SetText("1")
		detail.bidMoney:Set(0)
		Update()
		Look()
	end
	DrawResults()
end

-- Buying and bidding --------------------------------------------------------------------------------------

-- A commodity's purchase, one at a time for the whole addon (this page, the good deals): started in the player's
-- click, the game's final price judged, then confirmed or let go; whatever ends it (the game's word, an error, a
-- question left, no answer at all) ends it here. lot: { id, count, name, link (when known),
--   judge(total): "buy", "ask" and the question's words, or "drop" and why,
--   done(how): "bought", "failed" (the item to be looked at again), "refused" (your no), "game" (to its window) }
local function EndLot(lot, how, words, cancel)
	if not lot or buying ~= lot then return end
	buying = nil
	if cancel then Safe(AH.CancelCommoditiesPurchase) end
	if words then W.Print(words) end
	lot.done(how)
end

-- (the game's word never coming: let go; its question open meanwhile keeps it, ns.Guard)
local function GuardLot(lot)
	ns.Guard(lot, function() return buying == lot end, function() EndLot(lot, "failed", L.BUY_FAILED, true) end)
end

-- One of the two calls the game may refuse: refused, the item given in its own window.
local function CallLot(lot, name)
	if ns.Purchase(name, lot.id, lot.count) then return GuardLot(lot) end
	ns.BuyInGame(lot.id, lot.link, lot.name)
	EndLot(lot, "game")
end

local function ConfirmLot(lot)
	if buying ~= lot then return end
	lot.confirmed = true
	CallLot(lot, "ConfirmCommoditiesPurchase")
end

function ns.BuyLot(lot)
	if buying then return end
	buying = lot
	CallLot(lot, "StartCommoditiesPurchase")
end
function ns.BuyingLot() return buying ~= nil end

ns.Listen("COMMODITY_PRICE_UPDATED", function(_, total)
	local lot = buying
	if not lot then return end
	-- (a price hidden or not given: 0, for its judge to let go)
	local verdict, words = lot.judge(Clean(total) or 0)
	if verdict == "drop" then return EndLot(lot, "failed", words, true) end
	-- (no question: the call goes at once)
	if verdict ~= "ask" then return ConfirmLot(lot) end
	local answered = false
	local question = ns.AskClick(words, function()
		ConfirmLot(lot)
		answered = true
	end, function()
		answered = true
		EndLot(lot, "refused", nil, true)
	end)
	lot.question = question
	-- (another question asked in its place never answers it: let go, as if refused)
	local function Watch()
		if answered or buying ~= lot or lot.question ~= question then return end
		if not Skin.IsAsking(question) then return EndLot(lot, "refused", nil, true) end
		C_Timer.After(0.5, Watch)
	end
	C_Timer.After(0.5, Watch)
end)
ns.Listen("COMMODITY_PRICE_UNAVAILABLE", function() EndLot(buying, "failed", L.BUY_UNAVAILABLE) end)
ns.Listen("COMMODITY_PURCHASE_FAILED", function() EndLot(buying, "failed", L.BUY_FAILED) end)
ns.Listen("COMMODITY_PURCHASE_SUCCEEDED", function() if buying and buying.confirmed then EndLot(buying, "bought") end end)
-- (the game's own error on the auction house: nothing left waiting)
ns.Listen("AUCTION_HOUSE_SHOW_ERROR", function() EndLot(buying, "failed", L.BUY_FAILED, true) end)

-- What the button says it costs, bought: a commodity's purchase started (the game tells the final price, below), an
-- item's cheapest auction bid on at its buyout (a series: this one, the next one at the next click).
local function Go(offer)
	local name = chosen.link or chosen.name
	if chosen.commodity then
		local what = L.POST_WHAT:format(offer.count, name)
		ns.BuyLot({ id = chosen.id, count = offer.count, name = name, link = chosen.link,
			-- Not dearer than the button said: bought at once, no question. Dearer: asked, with both prices.
			judge = function(total)
				if total <= 0 then return "drop", L.BUY_FAILED end
				if total <= offer.total then return "buy" end
				return "ask", L.ASK_PRICE_UP:format(what, U.Coins(offer.total), U.Coins(total))
			end,
			done = function(how)
				if how == "bought" then W.Print(L.BOUGHT:format(what)) end
				if how == "bought" or how == "failed" then return Again() end
				Update()
			end })
		return Update()
	end
	local entry = offer.list and offer.list[1]
	if not entry or sold[entry.id] then return end
	-- (a buyout is a bid of the buyout's amount; the call first, nothing done before it in the click)
	if ns.Purchase("PlaceBid", entry.id, entry.buyout) then
		ns.Bought = name
		run = run or { left = offer.count }
		local purchase = { entry = entry }
		run.waiting = purchase
		-- (the game's word never coming: the series let go)
		ns.Guard(purchase, function() return run ~= nil and run.waiting == purchase end, function()
			run = nil
			W.Print(L.BUY_FAILED)
			Again()
			Update()
		end)
	else
		ns.BuyInGame(chosen.id, chosen.link, chosen.name)
	end
	Update()
end

-- The button: the price is on it, so a click is the word (the call goes straight from the click). A question only
-- when the total is over twice the usual price: it says why.
local function Buy()
	if not chosen then return end
	if not ns.BuyDirect(chosen.commodity) then return ns.BuyInGame(chosen.id, chosen.link, chosen.name) end
	local offer = Offer()
	if not offer.enough or offer.poor or buying or (run and run.waiting) then return end
	local usual = ns.Market(chosen.id)
	if not run and usual and usual > 0 and offer.total > 2 * usual * offer.count then
		-- (another item opened while it is asked: the yes was for the one named, nothing bought)
		local named = chosen
		ns.AskClick(L.ASK_DEAR:format(chosen.link or chosen.name, U.Coins(offer.total), U.Coins(usual * offer.count)), function()
			if chosen and chosen.id == named.id and chosen.link == named.link then Go(offer) end
		end)
		return
	end
	ns.Click(Go, offer)
end

local function Bid()
	if not (chosen and auction) then return end
	local amount = detail.bidMoney:Get()
	if amount < (auction.minBid or 0) then return end
	if not ns.BuyDirect() then return ns.BuyInGame(chosen.id, chosen.link, chosen.name) end
	local id, name = auction.id, chosen.link or chosen.name
	local itemID, link, itemName = chosen.id, chosen.link, chosen.name
	ns.AskClick(L.CONFIRM_BID:format(U.Coins(amount), name), function()
		if ns.Purchase("PlaceBid", id, amount) then
			ns.BidOn = name
		else
			ns.BuyInGame(itemID, link, itemName)
		end
	end)
end

-- On your shopping list: this many.
local function ToShopping()
	if not chosen then return end
	ns.AddToShopping(chosen.id, Wanted())
end

-- The page --------------------------------------------------------------------------------------------------

-- The rail of categories: one row each (opened: its children under it, stepped right), the one chosen in gold
-- with a thin gold bar before it. A click chooses it (and opens or closes it), then searches within it.
local rail = {}

local function DrawRail()
	if not rail.rows then return end
	local rows = RailRows()
	rail.offset = math.max(0, math.min(rail.offset or 0, #rows - rail.count))
	rail.bar:Set(#rows, rail.count, rail.offset)
	for index, row in ipairs(rail.rows) do
		local node = rows[index + rail.offset]
		row.node = node
		row:SetShown(node ~= nil and index <= rail.count)
		if node then
			local chosenOne = node.all and category == nil or node == category
			row.text:SetText(node.all and L.ALL_CATEGORIES or node.name)
			row.text:SetFontObject(node.depth == 0 and Skin.FontFor("GameTooltipText") or Skin.FontFor("GameTooltipTextSmall"))
			local c = Skin.COLORS[chosenOne and "gold" or node.depth == 0 and "text" or "soft"]
			row.text:SetTextColor(c[1], c[2], c[3])
			row.mark:SetShown(chosenOne)
			row.ground:SetShown(chosenOne)
			local open = node.children and node.children[1] ~= nil
			row.sign:SetShown(open)
			if open then Skin.SetGlyph(row.sign, expanded[node] and "down" or "chevron") end
			local indent = 10 + node.depth * 12
			row.sign:ClearAllPoints()
			row.sign:SetPoint("LEFT", row, "LEFT", indent, 0)
			row.text:ClearAllPoints()
			row.text:SetPoint("LEFT", row, "LEFT", indent + 14, 0)
			row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		end
	end
end

local function PickCategory(node)
	if node.all then
		category = nil
	else
		category = node
		-- (a category with children: opened when chosen, closed when chosen again)
		if node.children[1] then expanded[node] = not expanded[node] or nil end
	end
	DrawRail()
	if chosen then Choose(nil) end
	Browse(box:GetText())
end

local function BuildRail(page)
	local frame = CreateFrame("Frame", nil, page)
	frame:SetPoint("TOPLEFT")
	frame:SetPoint("BOTTOMLEFT")
	frame:SetWidth(RAIL_WIDTH)
	local caps = Skin.Caps(frame, L.CATEGORIES, "kicker")
	caps:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -4)
	rail.frame, rail.rows, rail.count, rail.offset = frame, {}, RAIL_ROWS, 0
	for index = 1, RAIL_ROWS do
		local row = CreateFrame("Button", nil, frame)
		row:SetHeight(Skin.ROW.compact)
		row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -22 - (index - 1) * Skin.ROW.compact)
		row:SetPoint("RIGHT", frame, "RIGHT", -Skin.SCROLL_WIDTH, 0)
		row.ground = row:CreateTexture(nil, "BACKGROUND")
		row.ground:SetAllPoints()
		local gold = Skin.COLORS.gold
		Skin.ChosenTint(row.ground)
		row.mark = row:CreateTexture(nil, "ARTWORK")
		row.mark:SetPoint("TOPLEFT")
		row.mark:SetPoint("BOTTOMLEFT")
		row.mark:SetWidth(2)
		row.mark:SetColorTexture(gold[1], gold[2], gold[3], 1)
		-- (the game look: its chosen row says it alone, no gold bar)
		if Skin.GameWindows() then row.mark:SetAlpha(0) end
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		Skin.HoverTint(hover)
		row.sign = Skin.Glyph(row, "chevron", 9)
		row.text = Skin.Text(row, "GameTooltipText", "text")
		if row.text.SetWordWrap then row.text:SetWordWrap(false) end
		row:SetScript("OnClick", function(self)
			if not self.node then return end
			Skin.Play("click")
			PickCategory(self.node)
		end)
		row:Hide()
		rail.rows[index] = row
	end
	-- (the least it takes to say the widest of the first categories, in the words in use)
	local probe = Skin.Text(frame, "GameTooltipText", "text")
	probe:SetText(L.ALL_CATEGORIES)
	local widest = U.Measure(probe, "GetStringWidth", 100)
	for _, node in ipairs(Tree()) do
		probe:SetText(node.name)
		widest = math.max(widest, U.Measure(probe, "GetStringWidth", 100))
	end
	probe:Hide()
	rail.least = math.ceil(widest) + 10 + 14 + 4 + Skin.SCROLL_WIDTH
	rail.bar = Skin.RowScroller(frame, function(offset)
		rail.offset = offset
		DrawRail()
	end)
	rail.bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -22)
	rail.bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	local rule = Skin.Rule(page, true, 0.12)
	rule:SetPoint("TOPLEFT", frame, "TOPRIGHT", 8, 0)
	rule:SetPoint("BOTTOM", page, "BOTTOM", 0, 0)
	function rail.Fit(height)
		rail.count = math.max(1, math.min(RAIL_ROWS, math.floor((height - 22) / Skin.ROW.compact)))
		DrawRail()
	end
end

-- The rarities shown and usable only, at the top: each a word in its rarity's color, lit when on; off, in the
-- muted words (still read, to switch it back on).
local function PaintQuality(toggle)
	local on = Filters()[toggle.filter] and true or false
	if on then
		toggle.caption:SetTextColor(U.QualityColor(toggle.quality))
	else
		toggle.caption:SetTextColor(Skin.RGB("muted"))
	end
	toggle.caption:SetAlpha(1)
	-- (the game look: its button hides our ground and takes its own words' color back, so lit it keeps its highlight)
	if Skin.GameWindows() then
		if on then toggle:LockHighlight() else toggle:UnlockHighlight() end
	else
		toggle.ground:SetColorTexture(1, 1, 1, on and 0.08 or 0.02)
	end
end

local function BuildFilters(page, anchor)
	local x = anchor
	buttons.qualities = {}
	for _, quality in ipairs(QUALITIES) do
		local value = FilterValue(quality[1])
		if value then
			local toggle = Skin.SmallButton(page, _G["ITEM_QUALITY" .. quality[2] .. "_DESC"] or tostring(quality[2]), function(self)
				Filters()[self.filter] = not Filters()[self.filter] or nil
				PaintQuality(self)
				Browse(box:GetText())
			end, L.QUALITY_DESC)
			toggle.filter, toggle.quality = value, quality[2]
			toggle:HookScript("OnLeave", PaintQuality)
			toggle:SetPoint("LEFT", x, "RIGHT", x == anchor and 16 or 4, 0)
			PaintQuality(toggle)
			buttons.qualities[#buttons.qualities + 1] = toggle
			x = toggle
		end
	end
	local usable = FilterValue("UsableOnly")
	if usable then
		buttons.usable = Skin.Check(page, L.USABLE_ONLY, function() return Filters()[usable] and true or false end, function(value)
			Filters()[usable] = value or nil
			Browse(box:GetText())
		end, L.USABLE_ONLY_DESC)
		buttons.usable:SetPoint("LEFT", x, "RIGHT", 14, 0)
	end
end

-- The filters in a line; when the room is short, "usable only" goes under them (the table lower by that line).
local function LayFilters(room)
	local usable = buttons.usable
	if not usable then return end
	local width = detail.levelsLabel:GetStringWidth() + 6 + detail.minLevel:GetWidth() + 4 + detail.dash:GetStringWidth() + 4 + detail.maxLevel:GetWidth()
	for _, toggle in ipairs(buttons.qualities) do width = width + (toggle == buttons.qualities[1] and 16 or 4) + toggle:GetWidth() end
	width = width + 14 + usable:GetWidth()
	usable:ClearAllPoints()
	if width > room then
		usable:SetPoint("TOPLEFT", detail.levelsLabel, "BOTTOMLEFT", -3, -6)
		detail.extra = 28
	else
		usable:SetPoint("LEFT", buttons.qualities[#buttons.qualities] or detail.maxLevel, "RIGHT", 14, 0)
		detail.extra = 0
	end
end

-- Your recent searches under the filters, a small button each (as many as the row holds); the table lower then.
local function Top() return (Recent()[1] and TOP_RECENT or TOP) + (detail.extra or 0) end
-- Their words whole; when the row lacks room, the widest cut, letter after letter, until they all hold.
local function LabelRecent(room)
	local searches = Recent()
	local count = math.min(#searches, RECENT_KEPT)
	for index = 1, count do
		recent[index].letters = nil
		recent[index]:SetLabel(searches[index])
	end
	while true do
		local width, widest = 0, nil
		for index = 1, count do
			local button = recent[index]
			width = width + button:GetWidth() + (index > 1 and 6 or 0)
			local letters = button.letters or #U.Letters(searches[index])
			if letters > RECENT_LEAST and (not widest or button:GetWidth() > widest:GetWidth()) then widest = button end
		end
		if width <= room or not widest then return end
		widest.letters = (widest.letters or #U.Letters(widest.search)) - 1
		widest:SetLabel(U.Short(widest.search, widest.letters))
	end
end
function DrawRecent()
	local page = detail.page
	if not page then return end
	local searches, x, room = Recent(), 0, (page.width or 992) - detail.left
	for index = 1, RECENT_KEPT do
		local text, button = searches[index], recent[index]
		if text and not button then
			button = Skin.SmallButton(page, "", function(self, mouse)
				if mouse == "RightButton" then
					for at, search in ipairs(Recent()) do
						if search == self.search then
							table.remove(Recent(), at)
							break
						end
					end
					return DrawRecent()
				end
				box:SetText(self.search)
				box:ClearFocus()
				Browse(self.search)
			end, function(self)
				local words = U.PadWords(L, "RECENT_SEARCH_DESC")
				return self.letters and { { self.search, Skin.RGB("gold") }, words } or words
			end)
			button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			button.padRight, button.padRightWord = true, L.FORGET
			recent[index] = button
		end
		if button then button.search = text end
	end
	LabelRecent(room)
	for index, button in ipairs(recent) do
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", page, "TOPLEFT", detail.left + x, -(84 + (detail.extra or 0)))
		x = x + (button:GetWidth() or 0) + 6
		button:SetShown(searches[index] ~= nil and x - 6 <= room)
	end
	list:SetPoint("TOPLEFT", page, "TOPLEFT", detail.left, -Top())
	detail.frame:SetPoint("TOPLEFT", page, "TOPLEFT", detail.left, -Top())
	if page.height then page:Fit(page.height, page.width) end
end

local function Build(page)
	BuildRail(page)
	local left = RAIL_WIDTH + 18
	detail.page, detail.left = page, left
	-- The search: words within the category chosen, the button.
	buttons.search = Skin.Button(page, L.SEARCH_BUTTON, function() Browse(box:GetText()) end, "main", 110)
	buttons.search:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
	box = Skin.CreateInput(page, "WandererAuctionSearch", 60, {
		hint = L.SEARCH_ITEM,
		onEnter = function(self)
			self:ClearFocus()
			Browse(self:GetText())
		end,
	})
	box:SetHeight(buttons.search:GetHeight()) -- (level with the button beside it)
	box:SetPoint("TOPLEFT", page, "TOPLEFT", left, 0)
	-- Your favorites, quiet, beside the search (the row under it holds the filters, long in some languages).
	buttons.favorites = Skin.SmallButton(page, L.FAVORITES, function() Favorites() end,
		function() return U.PadWords(L, "FAVORITES_DESC") end)
	buttons.favorites:SetHeight(buttons.search:GetHeight())
	buttons.favorites:SetPoint("RIGHT", buttons.search, "LEFT", -8, 0)
	box:SetPoint("RIGHT", buttons.favorites, "LEFT", -8, 0)
	-- Under it: the levels, the rarities, usable only.
	local levels = Skin.Text(page, "GameTooltipTextSmall", "muted")
	levels:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -16)
	levels:SetText(L.COL_LEVEL)
	detail.levelsLabel = levels
	detail.minLevel = W.Skin.CreateInput(page, nil, 3)
	detail.minLevel:SetSize(40, 24)
	detail.minLevel:SetNumeric(true)
	detail.minLevel:SetPoint("LEFT", levels, "RIGHT", 6, 0)
	local dash = Skin.Text(page, "GameTooltipTextSmall", "muted")
	dash:SetPoint("LEFT", detail.minLevel, "RIGHT", 4, 0)
	dash:SetText(L.TO)
	detail.dash = dash
	detail.maxLevel = W.Skin.CreateInput(page, nil, 3)
	detail.maxLevel:SetSize(40, 24)
	detail.maxLevel:SetNumeric(true)
	detail.maxLevel:SetPoint("LEFT", dash, "RIGHT", 4, 0)
	for _, levelBox in ipairs({ detail.minLevel, detail.maxLevel }) do
		levelBox:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
			Browse(box:GetText())
		end)
		levelBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	end
	BuildFilters(page, detail.maxLevel)
	-- The results: sorted by a click on a column's title.
	local spec = {
		nameTitle = L.COL_ITEM, nameLeast = 200, rowHeight = ns.ChipRowHeight(),
		width = 794, rows = 12, most = 60, onClick = Choose, onDraw = DrawResults, nameSort = "name",
		padRight = true, padRightWord = L.ITS_CARD, -- (its right click: the item's card)
		onSort = function(sort)
			Saved().sort = sort
			-- (what is shown, sorted: the last search sent again, whatever was typed since; else the title alone)
			if last then last() else DrawResults() end
		end,
		columns = {
			-- (as the room falls: the merchant's price leaves first, then the usual one, then the level)
			{ key = "level", title = L.COL_LEVEL, width = 48, sort = "level", drop = 1 },
			{ key = "total", title = L.COL_AVAILABLE, width = 64 },
			{ key = "price", title = L.COL_PRICE, width = 110, sort = "price", grow = 1 },
			{ key = "usual", title = L.COL_USUAL, width = 110, drop = 2, grow = 1 },
			{ key = "merchant", title = L.MERCHANT, width = 96, drop = 3, grow = 1 },
		},
	}
	list = Skin.Table(page, spec)
	ns.CapChips(list, spec)
	list:SetPoint("TOPLEFT", page, "TOPLEFT", left, -TOP)
	list:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	list.empty:SetText(L.SEARCH_START)
	-- (the loading screen, in the results' place until the auction house has answered)
	detail.loading = Skin.Loading(list)
	detail.loading:SetPoint("TOPLEFT", list, "TOPLEFT", 10, -60)
	detail.loading:SetPoint("TOPRIGHT", list, "TOPRIGHT", -10, -60)
	-- (each result's "⋯", before its columns: its card, as its right click)
	list:EachRow(function(row)
		row.menu = Skin.RowMore(row, function(owner) if owner.entry then ResultCard(owner.menu, owner.entry) end end, row.cells.level)
	end)
	-- The rail of categories, the results (or the item chosen, in their place) and its two parts take the room.
	function page:Fit(height, width)
		self.height = height
		width = width or self.width or 992
		local before = self.width
		self.width = width
		local railWidth = math.max(150, rail.least or 0, math.min(220, math.floor(width * 0.18)))
		rail.frame:SetWidth(railWidth)
		detail.left = railWidth + 18
		local room = width - detail.left
		box:SetPoint("TOPLEFT", self, "TOPLEFT", detail.left, 0)
		list:SetPoint("TOPLEFT", self, "TOPLEFT", detail.left, -Top())
		detail.frame:SetPoint("TOPLEFT", self, "TOPLEFT", detail.left, -Top())
		-- (the market beside the item: a little over a third, never too narrow for its lines; the two stay together)
		local aside = math.max(230, detail.asideLeast or 0, math.min(460, math.floor(room * 0.38)))
		local mainWidth = room - ns.GAP - aside
		detail.main:SetWidth(mainWidth)
		detail.aside:ClearAllPoints()
		detail.aside:SetPoint("TOPRIGHT", detail.frame, "TOPRIGHT", 0, 0)
		detail.aside:SetWidth(aside)
		bidShift = math.max(100, math.min(200, math.floor((mainWidth - QTY_WIDTH - 118) * 0.55)))
		LayFilters(room)
		box:SetPoint("TOPLEFT", self, "TOPLEFT", detail.left, 0)
		list:SetPoint("TOPLEFT", self, "TOPLEFT", detail.left, -Top())
		detail.frame:SetPoint("TOPLEFT", self, "TOPLEFT", detail.left, -Top())
		detail.heads[3]:SetPoint("LEFT", detail.heads[2], "LEFT", bidShift, 0)
		for _, row in ipairs(detail.auctionRows) do
			row.bidWhat:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8 + QTY_WIDTH + bidShift, 2)
		end
		list:Resize(room, height - Top())
		rail.Fit(height)
		if before ~= width then DrawRecent() end
		if chosen then DrawAuctions() end
	end
	list.empty:Show()
	-- The one chosen, in the results' place: back to them, the item, its auctions or how many, the buttons; the
	-- usual price and what a merchant gives beside.
	local frame = CreateFrame("Frame", nil, page)
	frame:SetPoint("TOPLEFT", page, "TOPLEFT", left, -TOP)
	frame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	frame:Hide()
	detail.frame = frame
	local back = Skin.SmallButton(frame, L.BACK_TO_RESULTS, function()
		Choose(nil)
		DrawResults()
	end, L.BACK_TO_RESULTS_DESC)
	back:SetPoint("TOPLEFT")
	local main = CreateFrame("Frame", nil, frame)
	main:SetPoint("TOPLEFT", back, "BOTTOMLEFT", 0, -14)
	main:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	main:SetWidth(470)
	detail.main = main
	detail.icon = Skin.Icon(main, 40)
	detail.icon:SetPoint("TOPLEFT")
	detail.name = W.Skin.CreateText(main, "GameFontNormalLarge")
	detail.name:SetPoint("TOPLEFT", detail.icon, "TOPRIGHT", 10, -2)
	detail.name:SetPoint("RIGHT", main, "RIGHT", 0, 0)
	detail.name:SetJustifyH("LEFT")
	detail.sub = Skin.Text(main, "GameTooltipTextSmall", "muted")
	detail.sub:SetPoint("TOPLEFT", detail.name, "BOTTOMLEFT", 0, -4)
	-- Beside: its usual price, when it was seen, what a merchant gives.
	local aside = Skin.Panel(frame)
	aside:SetPoint("TOPLEFT", main, "TOPRIGHT", ns.GAP, 0)
	aside:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
	detail.aside = aside
	aside:SetHeight(104 + (ns.ChipRowHeight() - 38) * 2)
	local asideCaps = Skin.Caps(aside, L.MARKET, "kicker")
	asideCaps:SetPoint("TOPLEFT", aside, "TOPLEFT", 14, -12)
	detail.usual = Skin.SummaryLine(aside, nil, L.USUAL_PRICE)
	detail.usual:ClearAllPoints()
	detail.usual:SetPoint("TOPLEFT", asideCaps, "BOTTOMLEFT", 0, -10)
	detail.usual:SetPoint("RIGHT", aside, "RIGHT", -14, 0)
	detail.seen = Skin.SummaryLine(aside, detail.usual, L.SEEN)
	detail.merchant = Skin.SummaryLine(aside, detail.seen, L.MERCHANT_LINE)
	-- (each a line, the label and its value: the market beside the item is never narrower than the two together)
	detail.asideLeast = 0
	for _, line in ipairs({ detail.usual, detail.seen, detail.merchant }) do
		if line.label.SetWordWrap then line.label:SetWordWrap(false) end
		detail.asideLeast = math.max(detail.asideLeast, math.ceil(U.Measure(line.label, "GetStringWidth", 100)) + 150)
	end
	buttons.deals = Skin.SmallButton(frame, L.DEAL_WATCH, function(self)
		if chosen and ns.AddDeal and ns.AddDeal(chosen.id, chosen.commodity, chosen.key) then self:Hide() end
	end, L.DEAL_WATCH_DESC_BUY)
	buttons.deals:SetPoint("TOPRIGHT", aside, "BOTTOMRIGHT", 0, -8)
	buttons.deals:Hide()
	-- How many: less, the number (always there, one to start), more, all of them. Typed, the wheel on the number, or
	-- the buttons; never more than is on sale. Enter keeps the number (it never buys).
	local qty = CreateFrame("Frame", nil, main)
	qty:SetPoint("TOPLEFT", detail.icon, "BOTTOMLEFT", 0, -16)
	qty:SetPoint("RIGHT", main, "RIGHT", 0, 0)
	qty:SetHeight(58)
	local howMany = Skin.Caps(qty, L.HOW_MANY)
	howMany:SetPoint("TOPLEFT")
	local function Step(delta) SetWant(Wanted() + delta) end
	detail.less = Skin.GlyphButton(qty, "minus", 22, nil, function() Step(-1) end)
	detail.less:SetPoint("TOPLEFT", howMany, "BOTTOMLEFT", 0, -6)
	detail.amount = W.Skin.CreateInput(qty, nil, 6)
	detail.amount:SetSize(72, 28)
	detail.amount:SetNumeric(true)
	detail.amount:SetJustifyH("CENTER")
	detail.amount:SetText("1")
	detail.amount:SetPoint("LEFT", detail.less, "RIGHT", 6, 0)
	detail.more = Skin.GlyphButton(qty, "plus", 22, nil, function() Step(1) end)
	detail.more:SetPoint("LEFT", detail.amount, "RIGHT", 6, 0)
	detail.allButton = Skin.SmallButton(qty, L.ALL_COUNT:format(0), function()
		SetWant(Available(), true)
	end)
	detail.allButton:SetPoint("LEFT", detail.more, "RIGHT", 14, 0)
	detail.amount:SetScript("OnTextChanged", function(self, typed)
		if not typed then return end
		local n = tonumber(self:GetText())
		if n and n > 0 then
			SetWant(n)
			-- (more than is on sale: the number shown is the one kept)
			if tonumber(self:GetText()) ~= Wanted() then self:SetText(tostring(Wanted())) end
		end
	end)
	-- (left: put back what is kept; Enter and Escape leave the box, nothing more)
	detail.amount:HookScript("OnEditFocusLost", function(self) self:SetText(tostring(Wanted())) end)
	detail.amount:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	detail.amount:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	detail.amount:EnableMouseWheel(true)
	detail.amount:SetScript("OnMouseWheel", function(_, delta) Step(delta > 0 and 1 or -1) end)
	-- (a controller: the cross steps the number)
	detail.amount:EnableMouse(true)
	detail.amount.padTip = true
	detail.amount.padAdjust = function(_, delta) Step(delta > 0 and 1 or -1) end
	Skin.Tooltip(detail.amount, function() return U.UsingPad() and { L.HOW_MANY, L.HOW_MANY_PAD } or nil end, "ANCHOR_TOP")
	-- The total, big, and under it what each costs (or what is missing).
	local totalCaps = Skin.Caps(main, L.TOTAL_LABEL)
	-- (the total beside how many, so that the auctions have the room; after the All button, however long its number)
	totalCaps:SetPoint("TOPLEFT", qty, "TOPLEFT", TOTAL_AT, 0)
	detail.totalCaps, detail.qty = totalCaps, qty
	detail.total = Skin.Text(main, "GameTooltipHeaderText", "text")
	detail.total:SetFontObject(Skin.FONT.xl)
	detail.total:SetPoint("TOPLEFT", totalCaps, "BOTTOMLEFT", 0, -4)
	detail.average = Skin.Text(main, "GameTooltipText", "muted")
	detail.average:SetPoint("TOPLEFT", detail.total, "BOTTOMLEFT", 0, -4)
	-- The buttons, at the bottom: the purchase, big, with its price; under it, quiet, the shopping list and a bid.
	buttons.shopping = Skin.SmallButton(main, L.TO_SHOPPING, ToShopping)
	buttons.shopping:SetPoint("BOTTOMLEFT")
	buttons.bidOpen = Skin.SmallButton(main, L.BID_OPEN, function()
		detail.bidOpen = not detail.bidOpen
		Update()
	end)
	buttons.bidOpen:SetPoint("BOTTOMRIGHT")
	buttons.bidOpen:Hide()
	buttons.buy = Skin.Button(main, L.BUY, Buy, "main", 130)
	buttons.buy:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 0, 34)
	buttons.buy:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", 0, 34)
	-- (refused by the game this session, for the kind of the one chosen: "Buy in the game's window"; tried again, or
	-- the next session: as before)
	table.insert(ns.buyModeHooks, function() Update() end)
	-- A bid, unfolded by "Bid..." (only where an auction takes one).
	detail.bidBox = CreateFrame("Frame", nil, main)
	detail.bidBox:SetHeight(50)
	detail.bidBox:SetPoint("BOTTOMLEFT", buttons.buy, "TOPLEFT", 0, 10)
	detail.bidBox:SetPoint("BOTTOMRIGHT", buttons.buy, "TOPRIGHT", 0, 10)
	detail.bidBox:Hide()
	local bidCaps = Skin.Caps(detail.bidBox, L.YOUR_BID)
	bidCaps:SetPoint("TOPLEFT")
	detail.bidMoney = ns.PriceBox(detail.bidBox, { width = 170, height = Skin.BUTTON.normal, onChange = function() Update() end, tip = L.PRICE_FIELD_DESC })
	detail.bidMoney:SetPoint("TOPLEFT", bidCaps, "BOTTOMLEFT", 0, -6)
	buttons.bid = Skin.Button(detail.bidBox, L.BID_BUTTON, Bid, nil, 100)
	buttons.bid:SetPoint("LEFT", detail.bidMoney, "RIGHT", 10, 0)
	-- (a controller: nothing typed, the cross steps your bid, never under the least the auction takes)
	ns.PadSteps(detail.bidMoney, L.YOUR_BID, function() return auction and auction.minBid or 0 end, function() Update() end)
	-- An item: its auctions (the cheapest first, the ones a purchase of this many takes lit).
	local item = CreateFrame("Frame", nil, main)
	item:SetPoint("TOPLEFT", qty, "BOTTOMLEFT", 0, -10)
	item:SetPoint("BOTTOMRIGHT", buttons.buy, "TOPRIGHT", 0, 10)
	item:SetScript("OnSizeChanged", function() if chosen then DrawAuctions() end end)
	detail.item = item
	local itsAuctions = Skin.Caps(item, L.ITS_AUCTIONS, "kicker")
	itsAuctions:SetPoint("TOPLEFT")
	detail.itsAuctions, detail.itsPrices = itsAuctions, Skin.Caps(item, L.ITS_PRICES, "kicker")
	detail.itsPrices:SetPoint("TOPLEFT")
	-- (the columns' titles, one line under it, whatever the size of the words)
	local headRow = CreateFrame("Frame", nil, item)
	headRow:SetPoint("TOPLEFT", itsAuctions, "BOTTOMLEFT", 0, -10)
	headRow:SetPoint("RIGHT", item, "RIGHT", -Skin.SCROLL_WIDTH, 0)
	headRow:SetHeight(12)
	detail.heads = {}
	for index, text in ipairs({ L.COL_QTY, L.COL_BUYOUT, L.COL_BID, L.COL_TIME }) do
		detail.heads[index] = Skin.Caps(headRow, text)
	end
	detail.heads[1]:SetPoint("LEFT", headRow, "LEFT", 8, 0)
	detail.heads[2]:SetPoint("LEFT", detail.heads[1], "LEFT", QTY_WIDTH, 0)
	detail.heads[3]:SetPoint("LEFT", detail.heads[2], "LEFT", bidShift, 0)
	detail.heads[4]:SetPoint("RIGHT", headRow, "RIGHT", -8, 0)
	detail.priceHead = Skin.Caps(headRow, L.COL_PRICE)
	detail.priceHead:SetPoint("LEFT", detail.heads[1], "LEFT", QTY_WIDTH, 0)
	detail.auctionRows = {}
	-- (two lines of the words in use: the bid, what it is, in a line)
	local probe, probeSmall = Skin.Text(item, "GameTooltipTextSmall", "soft"), Skin.Text(item, "GameTooltipTextSmall", "muted")
	probe:SetText("0")
	probeSmall:SetText("0")
	auctionStep = math.max(30, math.ceil(U.Measure(probe, "GetStringHeight", 12) + U.Measure(probeSmall, "GetStringHeight", 12)) + 8)
	probe:Hide()
	probeSmall:Hide()
	for index = 1, AUCTION_ROWS do
		local row = CreateFrame("Button", nil, item)
		row:SetHeight(auctionStep - 2)
		row:SetPoint("TOPLEFT", itsAuctions, "BOTTOMLEFT", 0, -26 - (index - 1) * auctionStep)
		row:SetPoint("RIGHT", item, "RIGHT", -Skin.SCROLL_WIDTH, 0)
		row.ground = row:CreateTexture(nil, "BACKGROUND")
		row.ground:SetAllPoints()
		row.chosen = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.chosen:SetAllPoints()
		Skin.ChosenTint(row.chosen)
		if Skin.GameWindows() then
			-- (the game look: its list rows, no light ground of their own, its hover under the mouse)
			row.ground:Hide()
			Skin.HoverTint(row:CreateTexture(nil, "HIGHLIGHT")):SetAllPoints()
		else
			row.ground:SetColorTexture(1, 1, 1, 0.035)
		end
		-- (how many; the buyout, the price each under it; the bid, which one under it)
		row.qty = Skin.Text(row, "GameTooltipText", "text")
		row.qty:SetPoint("LEFT", row, "LEFT", 8, 0)
		row.buyout = Skin.Text(row, "GameTooltipText", "text")
		row.each = Skin.Text(row, "GameTooltipTextSmall", "muted")
		row.each:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8 + QTY_WIDTH, 2)
		row.bid = Skin.Text(row, "GameTooltipTextSmall", "soft")
		row.bidWhat = Skin.Text(row, "GameTooltipTextSmall", "muted")
		row.bidWhat:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8 + QTY_WIDTH + bidShift, 2)
		row.time = Skin.Text(row, "GameTooltipTextSmall", "muted")
		row.time:SetPoint("RIGHT", row, "RIGHT", -8, 0)
		-- (each a line of its own, never wrapped)
		for _, text in ipairs({ row.qty, row.buyout, row.each, row.bid, row.bidWhat, row.time }) do
			if text.SetWordWrap then text:SetWordWrap(false) end
		end
		-- (the game's own modified clicks first: Shift links it in the chat, Ctrl tries it on)
		row:SetScript("OnClick", function(self)
			if not self.entry or U.ItemClick(self.entry.link or (chosen and chosen.link)) then return end
			-- (a commodity's prices are taken from the cheapest up: none to choose)
			if not (chosen and chosen.commodity) then ChooseAuction(self.entry) end
		end)
		Skin.ItemTooltip(row, function(self) return self.entry and self.entry.link end)
		detail.auctionRows[index] = row
	end
	detail.auctionBar = Skin.RowScroller(item, function(offset)
		auctionOffset = offset
		DrawAuctions()
	end)
	detail.auctionBar:SetPoint("TOPLEFT", detail.auctionRows[1], "TOPRIGHT", 0, 0)
	detail.auctionBar:SetHeight(AUCTION_ROWS * auctionStep - 2)
	detail.noAuction = Skin.Text(item, "GameTooltipTextSmall", "muted")
	detail.noAuction:SetPoint("TOPLEFT", itsAuctions, "BOTTOMLEFT", 0, -30)
	detail.noAuction:SetText(L.NOTHING_FOUND)
	DrawRail()
	DrawRecent()
end

local function Shown()
	-- (the game's own categories, once its auction house is loaded)
	DrawRail()
	-- An answer come while the page was put away: read now; taken by another page's search: asked again. The
	-- one chosen, its auctions answered meanwhile: looked at again.
	if again and not chosen then
		if ns.browsing ~= "buy" then again() elseif unread then ReadResults() end
	end
	if chosen and chosen.unread then Look() end
	-- (a purchase of the good deals ended meanwhile: the button given back)
	if chosen and chosen.nothing ~= nil then Update() end
	DrawResults()
	-- (with a controller nothing is typed: the keys stay on the buttons)
	if box and (box:GetText() or "") == "" and not category and not U.UsingPad() then box:SetFocus() end
end

local function Closed()
	run = nil
	Choose(nil)
	-- (a purchase still waiting for your word, from here or the good deals: let go with the auction house)
	if buying then Safe(AH.CancelCommoditiesPurchase) end
	results, buying, again, unread, last = {}, nil, nil, false, nil
	if detail.sub then Skin.Waiting(detail.sub) end
	if list then
		detail.loading:Stop()
		list.empty:SetText(L.SEARCH_START)
		list.empty:Show()
	end
	pendingSearch, pendingQuery = nil, false
end

ns.AddPage("buy", L.BUY, Build, Shown, Closed)
ns.PageHelp("buy", L.HELP_BUY, L.HELP_BUY_PAD)

-- From another addon (the Bags module): this name searched at once (at the auction house, Wanderer's
-- window in use; true when done).
function ns.SearchFor(text)
	if not (ns.AtAuction() and ns.On()) then return false end
	if ns.IsShown() then ns.Open("buy") else ns.UseWanderer("buy") end
	if box then
		box:SetText(text or "")
		box:ClearFocus()
	end
	Browse(text)
	return true
end

-- From the shopping list: this item, chosen at once (its auctions looked at).
-- want ({ link, buyout }, from Gear): the auction of that very piece (its variant, its price) chosen once they come.
-- An item's key at the auction house: with its link, its level and suffix ("of the Bear": the game files each
-- variant under its own key).
function ns.ItemKeyOf(id, link)
	local fields = U.ItemFields(link)
	local key = fields and Safe(AH.MakeItemKey, id, Clean(Safe(C_Item and C_Item.GetDetailedItemLevelInfo, link)) or 0, tonumber(fields[7]) or 0)
	return key or Safe(AH.MakeItemKey, id)
end

function ns.BuyItem(id, name, want)
	local key = ns.ItemKeyOf(id, want and want.link)
	if not key then return ns.SearchFor(name) end
	ns.Open("buy")
	if box then
		box:SetText(name or "")
		box:ClearFocus()
	end
	local entry = { key = key, id = id, name = name or "", quality = 1, want = want }
	ns.Describe(entry)
	-- (a search waiting or unanswered let go: this item takes its place)
	pendingSearch, again, unread, last = nil, nil, false, nil
	results = { entry }
	list.empty:Hide()
	detail.loading:Stop()
	Choose(entry)
end

-- An item shift-clicked (in your bags, a link) while Wanderer's window is shown, told to the pages: the one that takes
-- it (fn(link) true) ends it. Heard where the game passes the link on (its modified click, then its insertion of a
-- link: whichever this client calls), once per click; a link for the chat, while you write there, stays the chat's.
local takers, own, heardAt, heardLink = {}, nil, nil, nil
-- itsOwn: a window of its own (the shopping list), asked first and wherever you are; the pages, at the auction house.
function ns.OnShiftItem(fn, itsOwn)
	if itsOwn then own = fn else takers[#takers + 1] = fn end
end
local function Taken(link)
	if own and own(link) then return true end
	if not (ns.IsShown() and ns.AtAuction() and U.PadShiftDown()) then return false end
	for _, take in ipairs(takers) do
		if take(link) then return true end
	end
	return false
end
local function Writing()
	local util = rawget(_G, "ChatFrameUtil")
	local active = ChatEdit_GetActiveWindow or (type(util) == "table" and util.GetActiveWindow) or nil
	if active and active() ~= nil then return true end
	-- (another line to write in has the keyboard: a whisper's answer, a note)
	local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
	return focus ~= nil and focus ~= box
end
local function Shifted(link)
	if type(link) ~= "string" or U.IsSecret(link) or not link:find("item:", 1, true) then return end
	if not ns.On() or Writing() then return end
	if heardAt == GetTime() and heardLink == link then return end
	-- (the game opens its stack splitter on the same shift-click: put away, it was for who took it)
	if Taken(link) then
		heardAt, heardLink = GetTime(), link
		C_Timer.After(0, function()
			if StackSplitFrame and StackSplitFrame:IsShown() then StackSplitFrame:Hide() end
		end)
	end
end
ns.ShiftSearch = Shifted -- (tests)

-- Here: its name searched at once, as the game's own window does, the search box chosen or not.
ns.OnShiftItem(function(link)
	-- (the shopping list and the good deals take it for themselves: no search then, but with the box chosen)
	local page = ns.CurrentPage()
	if (page == "shopping" or page == "deals") and not (box and box:HasFocus()) then return false end
	local name = U.LinkName(link)
	return name ~= nil and ns.SearchFor(name)
end)
ns.AtStart(function()
	if not hooksecurefunc then return end
	-- (every modified click passes here: Ctrl, to try a piece on, is not for us)
	if HandleModifiedItemClick then hooksecurefunc("HandleModifiedItemClick", function(link) if U.PadShiftDown() then Shifted(link) end end) end
	if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", function(link) Shifted(link) end) end
	local util = rawget(_G, "ChatFrameUtil")
	if type(util) == "table" and type(util.InsertLink) == "function" then hooksecurefunc(util, "InsertLink", function(link) Shifted(link) end) end
end)

-- Events --------------------------------------------------------------------------------------------------

function Again()
	if chosen then
		Look()
		Update()
	end
end

local function Visible() return list and list:IsVisible() end
-- (the results of a browse this page sent: not those of the shopping list's or the selling page's)
local function Ours() return Visible() and ns.browsing == "buy" end

ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
	if pendingSearch then pendingSearch() elseif pendingQuery then Look() end
end)
-- (what was asked, thrown away by the busy auction house: asked again once it is free)
ns.Listen("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
	if again and ns.browsing == "buy" and not chosen then
		pendingSearch = pendingSearch or again
	elseif chosen and chosen.nothing == nil then
		pendingQuery = true
	end
end)
-- (the page put away meanwhile: read when it comes back)
local function Answer()
	if Ours() then ReadResults() elseif ns.browsing == "buy" then unread = true end
end
ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", Answer)
ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", Answer)
ns.Listen("AUCTION_HOUSE_BROWSE_FAILURE", function()
	if not Ours() then
		-- (the page put away: "none" said when it comes back)
		if ns.browsing == "buy" then unread = true end
		return
	end
	again = nil
	detail.loading:Stop()
	list.empty:SetText(L.NOTHING_FOUND)
	list.empty:Show()
end)
local describeSoon = U.Debounce(0.2, function()
	-- (the results, or the one chosen in their place)
	if not (Visible() or (detail.frame and detail.frame:IsVisible())) then return end
	if chosen and not chosen.described then
		local wasCommodity = chosen.commodity and true or false
		if ns.Describe(chosen) then
			if (chosen.commodity and true or false) ~= wasCommodity then return Choose(chosen) end
			detail.icon:Set(chosen.icon, chosen.quality)
			detail.name:SetText(chosen.name or "")
			Skin.Quality(detail.name, chosen.quality)
		end
	end
	DrawResults()
end)
ns.Listen("ITEM_KEY_ITEM_INFO_RECEIVED", function(itemID)
	for _, entry in ipairs(results) do
		if entry.id == itemID then entry.asked = 0 end
	end
	if chosen and chosen.id == itemID then chosen.asked = 0 end
	describeSoon()
end)

-- The answer to a look tells the kind of the item chosen when its words never came: chosen again as that kind.
local function KindFromAnswer(commodity)
	if not chosen or chosen.described or chosen.kindAnswered or (chosen.commodity and true or false) == commodity then return false end
	chosen.commodity, chosen.kindAnswered = commodity, true
	Choose(chosen)
	return true
end
ns.Listen("COMMODITY_SEARCH_RESULTS_ADDED", function(id)
	if not (chosen and chosen.commodity and id == chosen.id) then return end
	chosen.askedMore = false
	if detail.frame:IsVisible() then ShowCommodity() end
end)
ns.Listen("ITEM_SEARCH_RESULTS_ADDED", function(key)
	if not (chosen and not chosen.commodity and type(key) == "table" and key.itemID == chosen.id) then return end
	chosen.askedMore = false
	if detail.frame:IsVisible() then ShowItem() end
end)
-- (the page put away meanwhile: its auctions looked at again when it comes back)
ns.Listen("COMMODITY_SEARCH_RESULTS_UPDATED", function(id)
	if chosen and id == chosen.id and KindFromAnswer(true) then return end
	if chosen and chosen.commodity and id == chosen.id then
		if detail.frame:IsVisible() then ShowCommodity() else chosen.unread = true end
	end
end)
ns.Listen("ITEM_SEARCH_RESULTS_UPDATED", function(key)
	if chosen and type(key) == "table" and key.itemID == chosen.id and KindFromAnswer(false) then return end
	if chosen and not chosen.commodity and type(key) == "table" and key.itemID == chosen.id then
		if detail.frame:IsVisible() then ShowItem() else chosen.unread = true end
	end
end)
-- The game's own error on the auction house: no single purchase nor bid left waiting for its word (a series stops).
ns.Listen("AUCTION_HOUSE_SHOW_ERROR", function()
	ns.Bought, ns.BidOn = nil, nil
	if not run then return end
	run = nil
	if chosen then Update() end
end)
ns.Listen("ITEM_PURCHASED", function(itemID)
	-- (another item's purchase while this one waits: not its word)
	itemID = Clean(itemID)
	local waiting = run and run.waiting
	if waiting and chosen and itemID ~= nil and itemID ~= chosen.id then return end
	if ns.Bought then W.Print(L.BOUGHT:format(ns.Bought)) end
	ns.Bought = nil
	-- A series: this auction is bought for good (never shown nor bought again), the next one is ready to buy.
	if waiting then
		sold[waiting.entry.id] = true
		run.left = run.left - math.max(1, waiting.entry.quantity or 1)
		run.waiting = nil
		if run.left <= 0 then run = nil end
	end
	Again()
	if chosen and not chosen.commodity and detail.frame and detail.frame:IsVisible() then ShowItem() end
end)
ns.Listen("BID_ADDED", function()
	if ns.BidOn then W.Print(L.BID_PLACED:format(ns.BidOn)) end
	ns.BidOn = nil
	Again()
end)
