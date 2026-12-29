local _, ns = ...
local L = ns.L

-- Where the money is today: a few things worth doing with what this character has, each with what it brings and what it risks. What
-- you own and would sell better here than at a merchant (your bags, what stacks in your bank), what your professions make for less
-- than it sells, what merchants sell for less than the auction house gives (ns.Goods), and the runs that brought you the
-- most (the Adventures module). Only prices of less than two days, never the price asked alone: the lower of it and of what the item
-- usually fetches. Gathered a little at a time, never a frame held; drawn by GoldPage.lua.

local W = Wanderer
local U = W and W.Util
local Clean = U and U.Clean

local Clock = rawget(_G, "debugprofilestop") or function() return GetTime() * 1000 end

local Gold = {}
ns.Gold = Gold

local RECENT = 2 * 86400
local LEAST = 500 -- (copper: less is not worth a trip)
local SHARE = 0.1 -- (nor less than this much of what it costs)
local UNKNOWN = 25 -- (percent: how likely a sale nobody can tell counts, to sort)
local BUDGET = 4 -- (milliseconds of a frame)

Gold.KINDS = { "sell", "craft", "goods", "runs" }

-- Items the game has not told of yet (what a merchant gives is not known then): asked, the page gathered again once they are there,
-- a few times at most.
local late, tries = false, 0
local function Known(id, link)
	if U.SellPrice(link or id) then return true end
	U.LoadItem(id)
	late = true
	return false
end

-- What one is worth sold here, how old that is, how many sell in a day and how likely one does (either nil: unknown). Nil without a
-- recent price, or when nobody bought any.
local function Fair(id)
	local price, age, sold = ns.FreshPrice(id)
	if not price or age > RECENT then return nil end
	local chance, _, market = ns.SaleChance(id)
	if market and not sold then return nil end
	return math.min(price, market and market.average or price, ns.Market(id) or price), age, sold, chance
end
Gold.Fair = Fair


-- What is known of a sale, in sentences: how many sell a day, how likely, else that nothing tells.
function Gold.Sales(offer)
	local said = {}
	if offer.sold then said[#said + 1] = L.TOOLTIP_SOLD:format(U.Thousands(offer.sold)) .. "." end
	said[#said + 1] = offer.chance and L.MARKET_CHANCE:format(offer.chance) or not offer.sold and L.GOLD_UNSURE or nil
	return said
end

-- What selling one leaves over its cost: the house's cut taken, and the deposits its returns would lose before it sells.
local function Left(id, cost, count)
	local value, age, sold, chance = Fair(id)
	if not value then return nil end
	local lost = chance and chance > 0 and (ns.DepositFor(id) or 0) * (100 - chance) / chance or 0
	local gain = math.floor((ns.Net(value) - lost) * (count or 1) - cost + 0.5)
	return { id = id, cost = cost, value = value, age = age, sold = sold, chance = chance, gain = gain, rank = gain * (chance or UNKNOWN) }
end
local function Worth(offer) return offer and offer.gain >= LEAST and offer.gain >= offer.cost * SHARE and offer or nil end

-- For the other addons (the Professions module's rare stock): an item bought at this price and sold here, { gain, value, rank (its gain
-- by its chance), said (what is known of its sale, in sentences) }, nil when it is not worth it; whether any price is known.
function ns.public.Resale(id, cost)
	local offer = ns.On() and Worth(Left(id, cost))
	if not offer then return nil end
	if not U.SellPrice(id) then U.LoadItem(id) end
	return { gain = offer.gain, value = offer.value, rank = offer.rank, said = table.concat(Gold.Sales(offer), " ") }
end
function ns.public.HasPrices() return ns.On() and Gold.HasPrices() or false end

local function ByRank(a, b)
	if a.rank ~= b.rank then return a.rank > b.rank end
	return a.id < b.id
end
ns.ByRank = ByRank -- (the home page sorts what is wanted the same way)

-- To sell ---------------------------------------------------------------------------------------------------------------------

-- One item of yours: kept when the plan (ItemSheet.lua) sells it here for more than a merchant gives.
local function Sale(list, id, link, bags, bank)
	if not ns.FreshPrice(id) or not Known(id, link) then return end
	local plan = ns.SalePlan(link or id, bags + bank)
	if not plan.each or plan.when == "merchant" or plan.age > RECENT then return end
	local gain, odd = plan.gain, nil
	local usual = Fair(id)
	-- (asked far above what it fetches: counted at what it fetches, said so)
	if usual and plan.each > usual * ns.ODD_HIGH then
		odd, gain = usual, math.floor((ns.Net(usual) - plan.vendor) * plan.lot * plan.lots)
	end
	if gain < LEAST then return end
	list[#list + 1] = { id = id, link = link, bags = bags, bank = bank, plan = plan, odd = odd, gain = gain, age = plan.age, sold = plan.sold, chance = plan.chance,
		-- (at the right hour first, then what brings the most)
		rank = gain * (plan.when == "now" and 2 or plan.when == "wait" and 0.5 or 1) }
end

local function FromBags(list)
	local mine, order = {}, {}
	ns.EachForSale(function(id, link, count, stacks)
		local key = stacks and id or link or id
		if not mine[key] then
			mine[key] = { id, not stacks and link or nil, 0 }
			order[#order + 1] = mine[key]
		end
		mine[key][3] = mine[key][3] + count
	end)
	local seen = {}
	for _, one in ipairs(order) do
		local id, stacks = one[1], one[2] == nil
		seen[id] = true
		Sale(list, id, one[2], one[3], stacks and math.max(0, U.ItemCount(id, true) - U.ItemCount(id)) or 0)
	end
	return seen
end

-- What of your bags sells better here than at a merchant, at once, the best first (today's page, Home.lua).
function Gold.InBags()
	local list = {}
	FromBags(list)
	table.sort(list, ByRank)
	return list
end

-- Every item with a price, one in your bank worth a look: only what stacks (a lone piece there may be bound to you, nobody can tell).
local function PricedIds()
	local ids = {}
	for id in pairs(ns.DB().prices) do ids[#ids + 1] = tonumber(id) end
	ns.EachMarketItem(function(id) ids[#ids + 1] = id end)
	return ids
end

-- To make ---------------------------------------------------------------------------------------------------------------------

local function Crafts()
	local api = rawget(_G, "WandererProfessions")
	local crafts = type(api) == "table" and api.Crafts
	if not crafts then return nil end
	local ok, list = pcall(crafts)
	return ok and type(list) == "table" and list or nil
end

local function ToMake()
	local crafts = Crafts()
	if not crafts then return nil end
	local list = {}
	for _, craft in ipairs(crafts) do
		local cost = ns.ReagentsCost(craft.reagents, RECENT)
		local offer = cost and Worth(Left(craft.id, cost, craft.made))
		if offer then
			Known(offer.id)
			offer.craft = craft
			list[#list + 1] = offer
		end
	end
	table.sort(list, ByRank)
	return list
end

-- To sell again ---------------------------------------------------------------------------------------------------------------

local function FromMerchants()
	local list, here = {}, U.Stand()
	local goods, places = W.MerchantGoods()
	for id in pairs(goods) do
		local row = ns.Goods(id)
		local offer = row and Worth(Left(id, ns.MerchantPrice(id) or row[1]))
		local seller = offer and U.Nearest(row, 2, places, here)
		if seller then
			Known(id)
			offer.seller, offer.few = seller, row.few
			list[#list + 1] = offer
		end
	end
	table.sort(list, ByRank)
	return list
end

-- The runs --------------------------------------------------------------------------------------------------------------------

local function Runs()
	local api = rawget(_G, "WandererAdventures")
	local places = type(api) == "table" and api.GoldPlaces
	if not places then return nil end
	local ok, rows = pcall(places)
	if not (ok and type(rows) == "table") then return nil end
	local list = {}
	for index, row in ipairs(rows) do
		if row.perHour > 0 then list[#list + 1] = { id = index, run = row, gain = row.perHour, rank = row.perHour } end
	end
	table.sort(list, ByRank)
	return list
end

-- Gathered --------------------------------------------------------------------------------------------------------------------

local found -- kind -> its offers, the best first (nil: its addon is not there); age: the freshest price's
local run -- the one under way: { found, step, ids, at, seen }
local changed = U.Signal()
Gold.OnChanged = changed.On

local worker = CreateFrame("Frame")
worker:Hide()

local STEPS = {
	function()
		run.found.sell, run.ids, run.at = {}, PricedIds(), 1
		run.seen = FromBags(run.found.sell)
	end,
	function() run.found.craft = ToMake() end,
	function() run.found.goods = FromMerchants() end,
	function() run.found.runs = Runs() end,
}

worker:SetScript("OnUpdate", function()
	if not run then return worker:Hide() end
	run.step = run.step + 1
	local step = STEPS[run.step]
	if step then return step() end
	local started = Clock()
	while run.ids[run.at] do
		local id = run.ids[run.at]
		run.at = run.at + 1
		if not run.seen[id] then
			run.seen[id] = true
			local bank = U.ItemCount(id, true) - U.ItemCount(id)
			if bank > 0 and U.ItemMaxStack(id) > 1 and ns.MaySell(id) then Sale(run.found.sell, id, nil, 0, bank) end
		end
		if Clock() - started > BUDGET then return end
	end
	worker:Hide()
	table.sort(run.found.sell, ByRank)
	for _, kind in ipairs({ "sell", "craft", "goods" }) do
		for _, offer in ipairs(run.found[kind] or {}) do run.found.age = math.min(run.found.age or offer.age, offer.age) end
	end
	found, run = run.found, nil
	changed.Fire()
end)

function Gold.Gather()
	late = false
	run = { found = {}, step = 0 }
	worker:Show()
end
function Gold.Busy() return run ~= nil end
function Gold.Found() return found end

-- A recent price known at all (else the page says where they come from).
function Gold.HasPrices()
	if ns.HasMarket() then return true end
	for _, seen in pairs(ns.DB().prices) do if type(seen) == "table" and time() - (seen.time or 0) <= RECENT then return true end end
	return false
end

-- What the full read of the auction house keeps the prices of (Gear.lua), those this page needs: merchants' goods, your recipes and
-- what they take, what you hold. A set of ids.
function Gold.Wanted()
	local ids = {}
	for id in pairs((W.MerchantGoods())) do ids[id] = ns.Goods(id) and true or nil end
	for _, craft in ipairs(Crafts() or {}) do
		ids[craft.id] = true
		for _, reagent in ipairs(craft.reagents) do ids[reagent.id] = true end
	end
	U.EachBagItem(function(_, _, info)
		local id = Clean(info.itemID)
		if id and not Clean(info.isBound) then ids[id] = true end
	end)
	return ids
end

-- Listens only while the page is shown (GoldPage.lua).
local wanted = false
local again = U and U.Debounce(0.6, function() if wanted then Gold.Gather() end end)
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event)
	if event == "GET_ITEM_INFO_RECEIVED" then
		if not late or run or tries >= 4 then return end
		late, tries = false, tries + 1
	end
	again()
end)
function Gold.Watch(on)
	wanted = on and true or false
	tries = 0
	U.Hear(frame, { "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED" }, wanted)
	if wanted then Gold.Gather() else
		run = nil
		worker:Hide()
	end
end
function Gold.Again() if wanted then again() end end -- (the full read brought its prices)
function Gold.Forget() found, run = nil, nil end -- (tests)
