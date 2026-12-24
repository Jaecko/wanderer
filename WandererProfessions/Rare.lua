local _, ns = ...

-- The merchants' rare stock: what they sell a few at a time (RareData.lua), what each merchant you visit still has of it, and when an
-- empty shelf is full again at the latest: from the moment it was first seen empty, the time one takes to come back. Kept for the
-- realm (its merchants are the same for all your characters); a merchant or an item the list does not know is learned on the way.
-- RarePage.lua shows it.

local W = Wanderer
local U = W and W.Util
local Clean, Safe = U and U.Clean, U and U.Safe

local EMPTY = {}
local DAY, MINUTE = 86400, 60
local RECENT = 2 * DAY -- (the visits counted on the page)
local MISSES, BETWEEN = 3, 7200 -- (never on his shelf in as many visits, each so long after the other: he does not sell it here)
local BOUND = 1 -- (bound when picked up)

local Rare = { KINDS = { "learn", "sell", "empty", "all" } }
ns.Rare = Rare

local catalog -- what is known of the realm's shelves: { [item] = { price, sellers = { npc, ... } } }

local function Shelves()
	local realms = U.Sub(ns.Account(), "shelves")
	return U.Sub(realms, Clean(Safe(GetRealmName)) or "?")
end
-- Where the merchants met stand, those the list does not know, and their names: { map, x, y, side, name }.
local function Met() return U.Sub(ns.Account(), "sellers") end

-- Whether another merchant with this item sells it, one by one: how many he has at most, how long one takes to come back (seconds, nil
-- when nobody knows).
local function Shelf(item, npc)
	local row = ns.RARE[item]
	for index = 2, row and #row or 0 do
		if row[index] == npc then
			local most, wait = row.n, row.w
			if type(most) == "table" then most = most[index - 1] end
			if type(wait) == "table" then wait = wait[index - 1] end
			return most, wait > 0 and wait * MINUTE or nil
		end
	end
end
local function Listed(item, npc)
	local row = ns.RARE[item]
	for index = 2, row and #row or 0 do if row[index] == npc then return true end end
	return false
end

-- A visit ---------------------------------------------------------------------------------------------------------------------

-- An item seen on his shelf (left: how many) or not (0). An empty shelf keeps the moment it was first seen empty, until one had the time
-- to come back: someone took that one too.
local function Note(shelf, item, npc, left, price)
	local now = time()
	local seen = U.Sub(shelf, item)
	local _, wait = Shelf(item, npc)
	if left > 0 then
		seen.since, seen.misses, seen.had = nil, nil, true
	else
		if not seen.since or seen.left ~= 0 or wait and now >= seen.since + wait then seen.since = now end
		if not seen.had and now - (seen.missed or 0) >= math.max(wait or 0, BETWEEN) then
			seen.misses, seen.missed = (seen.misses or 0) + 1, now
		end
	end
	seen.at, seen.left, seen.price, seen.endless = now, left, price or seen.price, nil
end

local function Everything()
	local filter, all = _G.GetMerchantFilter, _G.LE_LOOT_FILTER_ALL
	return not (filter and all) or Clean(Safe(filter)) == all
end

-- The merchant open: what he has of what he sells a few at a time. What is sold out leaves his list: known to be his and not there,
-- it is gone (when his whole list was read).
function Rare.Visit()
	local npc = U.NpcID(Safe(UnitGUID, "npc"))
	local count = npc and Clean(Safe(GetMerchantNumItems)) or 0
	if count == 0 then return end
	local shelves, there, whole = Shelves(), {}, Everything()
	local kept = type(shelves[npc]) == "table" and shelves[npc] or nil
	local function Kept()
		if not kept then
			kept = {}
			shelves[npc] = kept
		end
		return kept
	end
	for index = 1, count do
		local item = Clean(Safe(GetMerchantItemID, index))
		if item then
			local price, lot, left, forGold = U.MerchantOffer(index)
			local each = price and math.max(1, math.floor(price / lot + 0.5))
			there[item] = true
			if left and left >= 0 and forGold then
				Note(Kept(), item, npc, left, each)
				if left > 0 then Rare.reminders:Drop(npc .. ":" .. item) end
			elseif Listed(item, npc) or kept and kept[item] then
				-- (without end after all: nothing rare here)
				Kept()[item] = { at = time(), endless = true }
			end
		else
			whole = false
		end
	end
	if whole then
		for item in pairs(ns.RARE) do if not there[item] and Listed(item, npc) then Note(Kept(), item, npc, 0) end end
		for item, seen in pairs(kept or EMPTY) do if not there[item] and not Listed(item, npc) and not seen.endless then Note(kept, item, npc, 0) end end
	end
	if not kept then return end
	local map, x, y = U.HereOnMap()
	local side = Clean(Safe(UnitFactionGroup, "npc"))
	local met = Met()
	met[npc] = { map, x, y, side == "Alliance" and 1 or side == "Horde" and 2 or nil }
	met[npc].name = Clean(Safe(UnitName, "npc"))
	catalog = nil
	ns.Changed()
end

-- What is known -----------------------------------------------------------------------------------------------------------------

local function Gone(seen) return seen and (seen.endless or not seen.had and (seen.misses or 0) >= MISSES) and true or false end

-- One shelf as it is now: nil never seen; { full, at } still there then; { back, at } empty, back at that moment at the latest (nil: no
-- one knows).
function Rare.State(item, npc)
	local seen = (Shelves()[npc] or EMPTY)[item]
	if not seen or Gone(seen) then return nil end
	if (seen.left or 0) > 0 then return { full = true, at = seen.at } end
	local _, wait = Shelf(item, npc)
	return { at = seen.at, back = wait and seen.since and seen.since + wait or nil }
end

local places -- merchant -> his place (the list's, else where you met him)
local function Catalog()
	if catalog then return catalog end
	local shelves = Shelves()
	local goods, known = W.MerchantGoods()
	catalog, places = {}, setmetatable({}, { __index = known })
	for npc, met in pairs(Met()) do if not places[npc] and met[1] and met[2] and met[3] then places[npc] = met end end
	local real = C_Item and C_Item.DoesItemExistByID
	for item, row in pairs(ns.RARE) do
		local sellers = {} -- (none for an item this game says it does not have)
		for index = 2, #row do if not Gone((shelves[row[index]] or EMPTY)[item]) then sellers[#sellers + 1] = row[index] end end
		if sellers[1] and not (real and U.Clean(U.Safe(real, item)) == false) then catalog[item] = { price = goods[item][1], sellers = sellers } end
	end
	for npc, shelf in pairs(shelves) do
		for item, seen in pairs(places[npc] and shelf or EMPTY) do
			if not Gone(seen) and not Listed(item, npc) then
				catalog[item] = catalog[item] or { price = seen.price or 0, sellers = {} }
				table.insert(catalog[item].sellers, npc)
			end
		end
	end
	return catalog
end

-- What the page shows ------------------------------------------------------------------------------------------------------------

local function Pending(item, npc)
	local state = Rare.State(item, npc)
	return state and not state.full and (not state.back or state.back > time())
end

-- The merchant to go to for an item: the nearest of those not known empty, else the nearest of all.
local function Seller(item, row, stand)
	local open = {}
	for _, npc in ipairs(row.sellers) do if not Pending(item, npc) then open[#open + 1] = npc end end
	local place, npc, far = U.Nearest(open, 1, places, stand)
	if not place then place, npc, far = U.Nearest(row.sellers, 1, places, stand) end
	return place, npc, far
end

local function Offer(item, npc, place, far, price)
	local seen = (Shelves()[npc] or EMPTY)[item]
	return { id = item, npc = npc, place = place, far = far or 0, name = (Met()[npc] or EMPTY).name or W.CreatureName(npc), price = seen and seen.price or price,
		state = Rare.State(item, npc) }
end

-- Who can still learn what it teaches: { spell, line, skill, me = points missing (0: now; nil: not you), others = { { name, class,
-- short } } }, or nil.
local function Learners(item)
	local spell = ns.SpellOfRecipeItem(item)
	local who = spell and ns.Holders(spell)
	if not (who and who.learn[1]) then return nil end
	local found = { spell = spell, line = ns.LineOf(spell), skill = who.learn[1].skill, others = {} }
	for _, one in ipairs(who.learn) do
		if one.me then found.me = one.short else found.others[#found.others + 1] = one end
	end
	-- (you first, those who can learn it now first; the fewest points missing first)
	local least = found.me
	for _, one in ipairs(found.others) do least = found.me or math.min(least or one.short, one.short) end
	found.order = (found.me and 0 or 2) + (least > 0 and 1 or 0)
	found.least = least
	return found
end

local function ByFar(a, b)
	if a.far ~= b.far then return a.far < b.far end
	return a.id < b.id
end
local function ByLearner(a, b)
	local x, y = a.learn, b.learn
	if x.order ~= y.order then return x.order < y.order end
	if x.least ~= y.least then return x.least < y.least end
	return ByFar(a, b)
end
local function ByRank(a, b)
	if a.resale.rank ~= b.resale.rank then return a.resale.rank > b.resale.rank end
	return a.id < b.id
end
-- (the next one back first; those back by now after them, then those nobody knows the time of)
local function ByBack(a, b)
	local now = time()
	local x, y = a.state.back, b.state.back
	local first, second = not x and 3 or x <= now and 2 or 1, not y and 3 or y <= now and 2 or 1
	if first ~= second then return first < second end
	if x ~= y then return x < y end
	if a.id ~= b.id then return a.id < b.id end
	return a.npc < b.npc
end

-- Wanderer Auction, its prices known: { Resale, HasPrices, ShowItemSheet }, or nil without it.
function Rare.Auction()
	local auction = rawget(_G, "WandererAuction")
	return type(auction) == "table" and auction.Resale and auction.IsOn() and auction or nil
end

-- { learn, sell (nil without Wanderer Auction), empty, all: the lists of offers; visits: how many merchants with rare stock were met
-- these last two days }.
function Rare.Gather()
	local found, auction, stand = { learn = {}, empty = {}, all = {}, visits = 0 }, Rare.Auction(), U.Stand()
	found.sell = auction and {} or nil
	for item, row in pairs(Catalog()) do
		local place, npc, far = Seller(item, row, stand)
		if place then
			local offer = Offer(item, npc, place, far, row.price)
			offer.learn = Learners(item)
			found.all[#found.all + 1] = offer
			if offer.learn then found.learn[#found.learn + 1] = offer end
			if auction and offer.price > 0 and U.ItemBind(item) ~= BOUND then
				offer.resale = auction.Resale(item, offer.price)
				if offer.resale then found.sell[#found.sell + 1] = offer end
			end
		end
	end
	local now = time()
	for npc, shelf in pairs(Shelves()) do
		local met = false
		for item, seen in pairs(shelf) do
			met = met or now - (seen.at or 0) <= RECENT
			local state = places[npc] and Rare.State(item, npc)
			if state and not state.full and now - (state.back or state.at) < DAY then
				local offer = Offer(item, npc, places[npc], 0, ((W.MerchantGoods())[item] or EMPTY)[1] or 0)
				offer.learn = Learners(item)
				found.empty[#found.empty + 1] = offer
			end
		end
		if met then found.visits = found.visits + 1 end
	end
	table.sort(found.all, ByFar)
	table.sort(found.learn, ByLearner)
	if found.sell then table.sort(found.sell, ByRank) end
	table.sort(found.empty, ByBack)
	return found
end
