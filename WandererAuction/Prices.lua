local _, ns = ...
local L = ns.L

-- What the auction house was seen asking for an item, remembered: the game
-- tells prices only there, so the ones shown elsewhere (the Bags module, the
-- tooltips) are those of your last visit, with how long ago. For the whole
-- account and the realm's market, by item id.

local W = Wanderer
local U = W and W.Util

local HOUR, DAY = 3600, 86400
local KEPT = 30 * DAY -- a price older than this says nothing more: let go

-- An auction's three durations, in hours (the game's order).
ns.DURATION_HOURS = { 2, 8, 24 }

-- What the Bags module says of the items (kept, for the auction house, made junk...): its marks, or none.
local NONE = {}
function ns.Marks()
	return type(WandererBags) == "table" and type(WandererBags.Marks) == "table" and WandererBags.Marks or NONE
end

-- What each file starts once Wanderer's check has passed (Init, Window.lua): no event heard, no hook, no table
-- for the other addons before it (an older Wanderer: nothing of Auction runs).
ns.starts = {}
function ns.AtStart(start)
	-- (a file read after Init: started at once)
	if ns.started then return start() end
	ns.starts[#ns.starts + 1] = start
end
function ns.Start()
	if ns.started then return end
	ns.started = true
	WandererAuction = ns.public
	for _, start in ipairs(ns.starts) do start() end
end

-- A debug session (Debug.lua): off, nothing written, until that file says otherwise.
ns.debugging = false
function ns.Debug() end
-- (the sales book, Ledger.lua: silent until that file says otherwise; Prices and Sell are read without it too)
function ns.VerdictText() end

-- The Bags module there and switched on (its marks: what "made junk" works with).
function ns.BagsLoaded()
	-- (Bags switched off answers nil: it does not know)
	local isJunk = ns.Marks().IsJunk
	return type(isJunk) == "function" and isJunk(0) ~= nil
end

local db
local function DB()
	if db then return db end
	WandererAuctionDB = WandererAuctionDB or {}
	WandererAuctionDB.prices = WandererAuctionDB.prices or {}
	db = WandererAuctionDB
	-- (once: the items remembered as refused by the server were refused for a copper in their price, which this
	-- auction house does not take; never sent now: forgotten, each may be posted again)
	if db.silverPrices ~= 2 then
		db.refused, db.strikes, db.silverPrices = nil, nil, 2
	end
	db.searches = nil -- (the recent searches were the whole account's: each character has its own, see Buy.lua)
	-- The old prices let go once a session (the file read at login stays small).
	local now = time()
	for id, seen in pairs(db.prices) do
		if type(seen) ~= "table" or now - (seen.time or 0) > KEPT then db.prices[id] = nil end
	end
	return db
end
ns.DB = DB

function ns.Settings()
	return W and W.Settings("auction")
end

-- An item's day (today's, made when missing): { day, the market's value (nil until a full look), how many
-- looks counted it, the cheapest seen }. The last 14 days kept.
local DAYS_KEPT = 14
local function Today(seen)
	local today = math.floor(time() / DAY)
	seen.days = seen.days or {}
	local last = seen.days[#seen.days]
	if not (last and last[1] == today) then
		last = { today, nil, 0, nil }
		seen.days[#seen.days + 1] = last
	end
	while seen.days[1] and today - seen.days[1][1] >= DAYS_KEPT do table.remove(seen.days, 1) end
	return last
end

-- Where a price is kept: the item's id, or its own key when it has a suffix (ns.ItemKey).
local function PriceKey(id)
	return tonumber(id) or (type(id) == "string" and id:match("^%d+:%-?%d+$") and id) or nil
end

-- The same for one of the auction house's own item keys: a row of its lists, an auction of yours.
function ns.VariantKey(key)
	local id, suffix = U.Clean(key.itemID), U.Clean(key.itemSuffix) or 0
	return id and suffix ~= 0 and id .. ":" .. suffix or id
end

-- The lowest price seen for an item, each (copper), now. followed: an item of yours looked up to sell, its
-- day's cheapest kept with its days (the history); a price only passing by (a search) keeps none.
function ns.Remember(id, price, followed)
	id, price = PriceKey(id), tonumber(price)
	if not (id and price and price > 0) then return end
	local seen = DB().prices[id] or {}
	seen.price, seen.time = price, time()
	DB().prices[id] = seen
	if followed then
		local day = Today(seen)
		day[4] = math.min(day[4] or price, price)
	end
end

-- The market's value ------------------------------------------------------------------------------
--
-- As TradeSkillMaster's AuctionDB counts it, from what is for sale now ({ price each, how many }, cheapest
-- first): only the cheapest part (at most 30 % of the quantity; past 15 %, cut where a price jumps by 20 %
-- or more), then what lies further than 1.5 standard deviations from their mean left out, then the mean of
-- the rest, weighted by quantity. Nil when nothing is for sale.
function ns.MarketValue(listings)
	local total = 0
	for _, offer in ipairs(listings) do total = total + offer[2] end
	if total <= 0 then return nil end
	-- (counted by units, as TSM does: the offer that crosses 30 % counts only for its share, so one cheap unit
	-- before a big pile never makes the whole value)
	local most = math.max(1, math.floor(total * 0.3))
	local kept, counted, last = {}, 0, nil
	for _, offer in ipairs(listings) do
		if counted >= most then break end
		if counted / total >= 0.15 and last and offer[1] >= last * 1.2 then break end
		local units = math.min(offer[2], most - counted)
		if units > 0 then kept[#kept + 1] = { offer[1], units } end
		counted, last = counted + units, offer[1]
	end
	local function Mean(list)
		local sum, weight = 0, 0
		for _, offer in ipairs(list) do sum, weight = sum + offer[1] * offer[2], weight + offer[2] end
		return weight > 0 and sum / weight or nil, weight
	end
	local mean, weight = Mean(kept)
	if not mean then return nil end
	local spread = 0
	for _, offer in ipairs(kept) do spread = spread + offer[2] * (offer[1] - mean) ^ 2 end
	spread = math.sqrt(spread / weight)
	local close = {}
	for _, offer in ipairs(kept) do
		if math.abs(offer[1] - mean) <= 1.5 * spread then close[#close + 1] = offer end
	end
	return math.floor((Mean(close[1] and close or kept)) + 0.5)
end

-- The market's value over the last 14 days, each day weighing half as much every 2 days (a day's value:
-- the mean of that day's looks). Kept with the item's price.
local HALF_LIFE = 2
function ns.RememberMarket(id, value)
	id, value = PriceKey(id), tonumber(value)
	if not (id and value and value > 0) then return end
	local seen = DB().prices[id]
	if not seen then
		seen = { time = time() }
		DB().prices[id] = seen
	end
	local day = Today(seen)
	local looks = day[3] or 0
	day[2], day[3] = ((day[2] or 0) * looks + value) / (looks + 1), looks + 1
end

-- The weighted value (beforeToday: without today's, to judge today against the days before).
function ns.Market(id, beforeToday)
	local seen = DB().prices[PriceKey(id) or -1]
	local days = seen and seen.days
	-- (never seen here: the price companion's price of the hour, when it is there)
	if not (days and days[1]) then
		if beforeToday or not ns.MarketPrice then return nil end
		local price, age = ns.MarketPrice(id)
		-- (a figure older than two days is no longer an observed price)
		return price and age <= 2 * DAY and price or nil
	end
	local today = math.floor(time() / DAY)
	local sum, weight = 0, 0
	for _, day in ipairs(days) do
		if day[2] and today - day[1] < DAYS_KEPT and not (beforeToday and day[1] == today) then
			local w = 0.5 ^ ((today - day[1]) / HALF_LIFE)
			sum, weight = sum + day[2] * w, weight + w
		end
	end
	return weight > 0 and math.floor(sum / weight + 0.5) or nil
end

-- A price far from an item's usual value (the market's days): "low" under half of it, "high" over 3 times;
-- with the usual value. Nil when it looks usual, or no usual value is known.
ns.ODD_LOW, ns.ODD_HIGH = 0.5, 3
function ns.OddPrice(id, unit)
	local usual = ns.Market(id)
	unit = tonumber(unit) or 0
	if not (usual and usual > 0 and unit > 0) then return nil end
	if unit < usual * ns.ODD_LOW then return "low", usual end
	if unit > usual * ns.ODD_HIGH then return "high", usual end
	return nil
end

-- The freshest auction house price known: yours seen there, or the price companion's of the hour (when fresher); its age
-- in seconds; and how many sell in a day (Market's, or nil). For the tooltips and the other addons (the Bags module).
function ns.FreshPrice(id)
	local price, age = ns.Price(id)
	local market, marketAge, sold
	if id and ns.MarketPrice then market, marketAge, sold = ns.MarketPrice(id) end
	if market and (not price or marketAge <= (age or math.huge)) then price, age = market, marketAge end
	return price, age, sold
end

-- The price remembered and its age in seconds, or nil.
function ns.Price(id)
	local seen = DB().prices[PriceKey(id) or -1]
	if not seen then return nil end
	return seen.price, math.max(0, time() - (seen.time or time()))
end

-- The price the sale page last advised for an item (nil: none any more).
function ns.RememberAdvised(id, price)
	local seen = DB().prices[PriceKey(id) or -1]
	if seen then seen.advised, seen.advisedAt = price, price and time() or nil end
end

-- What an item is worth, to judge it away from the sale page: the price advised there, else the market's value
-- (never the cheapest offer alone, which may be a lure); with its age in seconds. Nil: unknown.
function ns.Worth(id)
	local seen = DB().prices[PriceKey(id) or -1]
	if not seen then return nil end
	if seen.advised then return seen.advised, math.max(0, time() - (seen.advisedAt or 0)) end
	local value = ns.Market(id)
	if not value then return nil end
	-- (no day of yours: the value is the price companion's of the hour, with its age)
	if not (seen.days and seen.days[1]) then
		local _, age = ns.MarketPrice(id)
		return value, age or 0
	end
	local last = 0
	for _, day in ipairs(seen.days) do
		if day[2] then last = day[1] end
	end
	return value, math.max(0, math.floor(time() / DAY) - last) * DAY
end

-- "2 d ago"
function ns.Age(seconds)
	if not seconds or seconds < HOUR then return L.AGE_NOW end
	return U.AgoWords(seconds)
end

-- How fresh a remembered price is: a small dot before it, green when seen within the hour, gold within the
-- day, grey older (Wanderer's own dot, in the kit's colors). "" when no price was seen.
function ns.Fresh(id)
	local price, age = ns.Price(id)
	if not price then return "" end
	local role = age < HOUR and "good" or age < DAY and "gold" or "muted"
	return W.Skin.GlyphText("dot", role, 10) .. " "
end

-- Money ----------------------------------------------------------------------------------------

-- The auction house's cut on a sale (the game says it nowhere): 5 % at a faction's, 15 % at a neutral one
-- (the goblins' of Gadgetzan, Booty Bay and Everlook). Set on arrival at the auction house.
ns.FACTION_CUT, ns.NEUTRAL_CUT = 0.05, 0.15
ns.CUT = ns.FACTION_CUT

-- The zones whose only auction house is a neutral one (Tanaris, Stranglethorn, Winterspring), by map: the
-- classic ids and the modern ones (Booty Bay lies in the Cape of Stranglethorn there).
local NEUTRAL_MAPS = { [1446] = true, [1434] = true, [1452] = true, [71] = true, [224] = true, [210] = true, [83] = true }

-- The auction house open is a neutral one: its auctioneer of neither faction (an Alliance or Horde one says
-- his faction's), then the zone (and the zones around it, up the map).
function ns.NeutralHouse()
	local faction = U.Clean(U.Safe(UnitFactionGroup, "npc"))
	if faction == "Alliance" or faction == "Horde" then return false end
	local map = C_Map and U.Clean(U.Safe(C_Map.GetBestMapForUnit, "player"))
	local known = false -- (a zone read: its answer stands)
	for _ = 1, 8 do
		if not map or map == 0 then break end
		known = true
		if NEUTRAL_MAPS[map] then return true end
		local info = U.Safe(C_Map.GetMapInfo, map)
		map = type(info) == "table" and U.Clean(info.parentMapID) or nil
	end
	if known then return false end
	-- (no zone known: an auctioneer there, of no faction, is a goblin)
	return faction == "Neutral" or (faction == nil and U.Clean(U.Safe(UnitExists, "npc")) == true)
end

-- The cut set for the auction house open (left: back to a faction's).
function ns.SetCut(neutral)
	ns.CUT = neutral and ns.NEUTRAL_CUT or ns.FACTION_CUT
end

-- The cut as a percentage (5, 15).
function ns.CutPercent() return math.floor(ns.CUT * 100 + 0.5) end

-- What a sale at this price brings once the auction house has taken its cut (the deposit comes back).
function ns.Net(price)
	return math.floor((price or 0) * (1 - ns.CUT))
end

-- What a merchant gives for one (0: none buys it).
function ns.Vendor(link)
	local price = link and U.SellPrice(link)
	return price and price > 0 and price or 0
end

-- The least price worth asking, each: its net above the merchant's. 0 when no merchant buys it.
function ns.Floor(vendor)
	if not vendor or vendor <= 0 then return 0 end
	local price = math.ceil((vendor + 1) / (1 - ns.CUT))
	while ns.Net(price) <= vendor do price = price + 1 end
	return price
end

local ItemID = U.ItemID

-- The shopping list ------------------------------------------------------------------------------

-- This character's own: its list (item id -> { count, note (what for), time }), its automatic buying at
-- merchants (autoBuy, buyCap in gold). Its first time: the list once shared by the whole account, and the
-- buying as the settings had it, as its start; then its own.
local function Mine()
	local saved = DB()
	saved.characters = type(saved.characters) == "table" and saved.characters or {}
	local who = U.Clean(U.Safe(UnitGUID, "player"))
	local mine = who and saved.characters[who]
	if not mine then
		local list = {}
		-- (the old shared list, a month long after the first character took it: one made later starts clean)
		local now = time()
		saved.sharedUntil = saved.sharedUntil or now + 30 * 86400
		local sharing = now <= saved.sharedUntil
		local old = sharing and saved.shopping or nil
		for id, entry in pairs(type(old) == "table" and old or {}) do
			if type(entry) == "table" then list[id] = U.Copy(entry) end
		end
		-- (the old shared buying on arrival, only within that month too: a character made later never buys by
		-- itself before you switch it on for it)
		local settings = ns.Settings() or {}
		mine = { shopping = list, autoBuy = sharing and settings.autoBuy and true or false, buyCap = tonumber(settings.buyCap) or 5 }
		-- (the character not known yet, at the very start: a passing copy, nothing kept)
		if who then saved.characters[who] = mine end
	end
	mine.shopping = type(mine.shopping) == "table" and mine.shopping or {}
	return mine
end

ns.Mine = Mine

function ns.Shopping() return Mine().shopping end

-- What this character's auction house made junk (the Bags module's mark, set by Auction and not by you): item id
-- -> when (on: set, false: forgotten). Uncommon or better, such an item is never sold at a merchant by itself.
function ns.MadeJunk(id, on)
	id = tonumber(id)
	if not id then return false end
	local mine = Mine()
	mine.madeJunk = type(mine.madeJunk) == "table" and mine.madeJunk or {}
	if on ~= nil then mine.madeJunk[id] = on and time() or nil end
	return mine.madeJunk[id] ~= nil
end

-- Wanderer's junk rule at merchants: what Auction made junk, uncommon or better, waits for your click (the
-- junk button) instead of being sold by itself ("ask"). No longer junk in the Bags module (your mark changed or
-- taken off, the Bags module gone): yours, forgotten.
local POOR = Enum and Enum.ItemQuality and Enum.ItemQuality.Poor or 0
function ns.JunkRule(id, quality)
	if not ns.MadeJunk(id) then return nil end
	local marks = ns.Marks()
	local isJunk = type(marks) == "table" and marks.IsJunk or nil
	local ok, junk = true, false
	if type(isJunk) == "function" then ok, junk = pcall(isJunk, id) end
	-- (the Bags module switched off: it says nothing, the mark kept for when it is back)
	if ok and junk == nil then return nil end
	-- (the Bags module unable to say: still waiting for your click; only a clear no forgets it)
	if ok and junk == false then
		ns.MadeJunk(id, false)
		return nil
	end
	if (tonumber(quality) or POOR) > POOR then return "ask" end
	return nil
end

-- Buying on arrival at merchants, for this character: on or off (value: set), and its cap in gold.
function ns.AutoBuy(value)
	local mine = Mine()
	if value ~= nil then mine.autoBuy = value and true or false end
	return mine.autoBuy and true or false
end
-- Taking from the bank what the list lacks, at the banker, for this character (value: set). Off at first.
function ns.FromBank(value)
	local mine = Mine()
	if value ~= nil then mine.fromBank = value and true or false end
	return mine.fromBank and true or false
end
function ns.BuyCap(gold)
	local mine = Mine()
	if gold then mine.buyCap = math.max(1, math.min(math.floor(gold), 100)) end
	return tonumber(mine.buyCap) or 5
end

-- An item's name for a screen (the kit's U.ItemLabel: never its number, loaded when it is not known yet).
local function ItemName(id) return (U.ItemLabel(id)) end

-- (switched off: said as every addon of the family says it, Wanderer itself off told apart)
function ns.SayOff() W.ModuleKit("auction").SayOff() end

-- Asked from another addon (the Bags module, Quests, Wanderer's reminders): true while Auction is on; switched off,
-- nothing taken and said so (unless quiet), as its list's window does.
function ns.TellOff(quiet)
	if ns.On and ns.On() then return true end
	if not quiet then ns.SayOff() end
	return false
end

-- How many a line of the list may ask: a whole number, 1 to 9999.
local function Wanted(count) return math.max(1, math.min(9999, math.floor(tonumber(count) or 1))) end

-- An item added (or how many raised): said once (unless the caller says it for several).
function ns.AddToShopping(id, count, note, quiet)
	id, count = tonumber(id), Wanted(count)
	if not id then return false end
	local list = ns.Shopping()
	local entry = list[id]
	-- (already there for another reason, a recipe or a quest: both needs counted, both names kept; for the same
	-- one again: the larger need, never twice)
	local other = entry and type(note) == "string" and note ~= "" and type(entry.note) == "string"
		and not (", " .. entry.note .. ", "):find(", " .. note .. ", ", 1, true)
	if other then
		entry.count = Wanted((entry.count or 1) + count)
		entry.note = entry.note .. ", " .. note
	elseif entry then
		entry.count = math.max(entry.count or 1, count)
	else
		list[id] = { count = count, note = type(note) == "string" and note or nil, time = time() }
	end
	if not quiet then W.Print(L.SHOPPING_ADDED:format(ItemName(id))) end
	if ns.RefreshShopping then ns.RefreshShopping() end
	return true
end

function ns.RemoveFromShopping(id)
	local list = ns.Shopping()
	if not list[id] then return end
	list[id] = nil
	W.Print(L.SHOPPING_REMOVED:format(ItemName(id)))
	if ns.RefreshShopping then ns.RefreshShopping() end
end

local Carried = U.ItemCount

-- The list as rows for a table (its page at the auction house, its small window): { id, name, link, want,
-- have, note, keep, max, quality, icon }, by name. A name the game has not sent yet is asked for.
function ns.ShoppingRows()
	local rows = {}
	for id, wanted in pairs(ns.Shopping()) do
		local name, link, quality = U.ItemInfo(id)
		name = name or U.ItemName(id) or (U.ItemLabel(id))
		rows[#rows + 1] = { id = id, name = name, link = link, want = wanted.count or 1, have = Carried(id),
			note = wanted.note, keep = wanted.keep or false, max = wanted.max, quality = quality or U.ItemQuality(id) or 1,
			icon = U.ItemIcon(id) }
	end
	table.sort(rows, function(a, b) return a.name < b.name end)
	return rows
end

-- What a line of the list is for, the same words on both tables: its note, else always on you, else your list.
function ns.ShoppingWhat(entry)
	return entry.note or (entry.keep and L.KEEP_NOTE) or L.YOUR_LIST
end

-- The words on how to add an item (the list's page, its small window): the controller's while one is used, and without
-- the Bags module those that never speak of its gestures in the bags.
function ns.ShoppingWords(key)
	return U.PadWords(L, ns.BagsLoaded() and key or key .. "_ALONE")
end

-- How many you want to carry, set by hand (from your bags, the list). Once: what you already carry said,
-- nothing added then. Always (keep, or a line kept already): it stays on the list, filled up at each merchant.
function ns.SetShopping(id, count, note, keep)
	id, count = tonumber(id), tonumber(count)
	if not (id and count and count > 0) then return false end
	count = Wanted(count)
	local list = ns.Shopping()
	if keep == nil then keep = list[id] and list[id].keep or false end
	local have = Carried(id)
	-- (a line already there, only its kind changed: kept as it is, once now)
	if keep == false and list[id] and list[id].keep then
		list[id].keep = nil
		if ns.RefreshShopping then ns.RefreshShopping() end
		return true
	end
	if have >= count and not keep then
		W.Print(L.SHOPPING_ALREADY:format(have, ItemName(id)))
		return false
	end
	local entry = list[id] or { time = time() }
	entry.count, entry.note = count, type(note) == "string" and note or entry.note
	entry.keep = keep or nil
	list[id] = entry
	W.Print((keep and L.SHOPPING_KEEP_SET or L.SHOPPING_SET):format(ItemName(id), count, have))
	if ns.RefreshShopping then ns.RefreshShopping() end
	if ns.RefreshMerchant then ns.RefreshMerchant() end
	return true
end

-- From the shopping card (a click each, said on the card itself, not in the chat): how many, always on you or
-- once, your highest price for one (nil or 0: none). False when the item is not on the list.
local function Changed()
	if ns.RefreshShopping then ns.RefreshShopping() end
	if ns.RefreshMerchant then ns.RefreshMerchant() end
	return true
end
function ns.SetShoppingCount(id, count)
	local entry = ns.Shopping()[tonumber(id) or -1]
	count = tonumber(count)
	if not (entry and count) then return false end
	entry.count = Wanted(count)
	return Changed()
end
function ns.ToggleShoppingKeep(id)
	local entry = ns.Shopping()[tonumber(id) or -1]
	if not entry then return false end
	entry.keep = not entry.keep or nil
	return Changed()
end
function ns.SetShoppingMax(id, copper)
	local entry = ns.Shopping()[tonumber(id) or -1]
	if not entry then return false end
	copper = tonumber(copper)
	entry.max = copper and copper > 0 and math.floor(copper) or nil
	return Changed()
end

-- What the list still lacks of an item (0: nothing, or not on it).
function ns.Lacking(id)
	local entry = ns.Shopping()[id]
	if not entry then return 0 end
	return math.max(0, (entry.count or 1) - Carried(id))
end

-- "3 / 8" on a row of the list, in green once you carry enough.
function ns.HaveWant(have, want)
	local text = have .. " / " .. want
	return have >= want and W.Skin.Colorize(text, "good") or text
end

-- What you now carry enough of leaves the list, said (a line always on you stays).
-- Your bags changed (looted, made, bought anywhere), or the list searched at the auction house.
function ns.PruneShopping()
	local list = ns.Shopping()
	for id, entry in pairs(list) do
		if not entry.keep and Carried(id) >= (entry.count or 1) then
			list[id] = nil
			W.Print(L.SHOPPING_ENOUGH:format(ItemName(id)))
		end
	end
	if ns.RefreshShopping then ns.RefreshShopping() end
end
ns.AtStart(function()
	local bags = CreateFrame("Frame")
	pcall(bags.RegisterEvent, bags, "BAG_UPDATE_DELAYED")
	bags:SetScript("OnEvent", U.Debounce(1, function()
		-- (the addon switched off: its list left as it is, nothing said)
		if ns.On and ns.On() and next(ns.Shopping()) then ns.PruneShopping() end
	end))
end)

-- For the other addons (the Bags module): the price of an item by its link, and its age in days (switched off:
-- none, as everything else here). Given as WandererAuction by Init only.
ns.public = {
	-- An item's sheet: its sales, what it cost and brought, its price through the day, a plan to sell it (ItemSheet.lua).
	ShowItemSheet = function(link) if ns.ShowItemSheet then ns.ShowItemSheet(link) end end,
	Price = function(link)
		if not (ns.On and ns.On()) then return nil end
		-- (the price companion's price of the hour when fresher than yours: the bags' values as the house is now)
		local price, age = ns.FreshPrice(ItemID(link))
		return price, age and math.floor(age / DAY) or nil
	end,
	-- What the item really fetched, net, by unit (the sales book: earned over sold); nil when none was sold or Auction is off.
	Sold = function(link) return ns.On and ns.On() and ns.SoldAverage and ns.SoldAverage(link) or nil end,
	-- How many copies of an item this character has up for sale now (the sales book); nil when it knows nothing of it.
	Listed = function(link)
		local hands = ns.On and ns.On() and ns.Held and ns.Held(link)
		if not hands then return nil end
		local count = 0
		for _, batch in ipairs(hands.out) do
			if not batch.ends or batch.ends > time() then count = count + (tonumber(batch.n) or 0) end
		end
		return count
	end,
	-- A name searched at the auction house (open), in the window's buying page.
	Search = function(text) if ns.SearchFor then return ns.SearchFor(text) end end,
	-- The auction house open, in Wanderer's window (no addon of the family asks it: for others).
	IsOpen = function() return ns.IsShown and ns.IsShown() or false end,
	-- Auction switched on (off: nothing added to its list, said unless quiet).
	IsOn = function() return ns.On and ns.On() or false end,
	-- The shopping list: an item to buy (how many, what for; quiet: nothing said in the chat), one known.
	AddToShopping = function(id, count, note, quiet)
		if not ns.TellOff(quiet) then return false end
		return ns.AddToShopping(id, count, note, quiet)
	end,
	-- (Auction switched off: nothing on its list, nothing taken off it)
	InShopping = function(id) return (ns.On and ns.On()) and ns.Shopping()[tonumber(id) or -1] ~= nil or false end,
	-- What the list still lacks of an item, bags only counted (0: nothing, or not on it): the one count for all.
	Lacking = function(id)
		if not (ns.On and ns.On()) then return 0 end
		return ns.Lacking(tonumber(id) or -1)
	end,
	-- How many you want to carry, set by hand (for others too); how many the list wants (nil: not on it); off it.
	SetShopping = function(id, count, note, keep)
		if not ns.TellOff() then return false end
		return ns.SetShopping(id, count, note, keep)
	end,
	-- A line always on you (true), else nil (for others too).
	IsAlways = function(id)
		if not (ns.On and ns.On()) then return nil end
		local entry = ns.Shopping()[tonumber(id) or -1]
		return entry and entry.keep or nil
	end,
	ShoppingCount = function(id)
		if not (ns.On and ns.On()) then return nil end
		local entry = ns.Shopping()[tonumber(id) or -1]
		return entry and entry.count or nil
	end,
	RemoveFromShopping = function(id)
		if not (ns.On and ns.On()) then return false end
		return ns.RemoveFromShopping(tonumber(id))
	end,
}

-- Shift over an item priced: when and where to sell it, as the Sell page says (the sales book: the merchant or the
-- auction house with the deposits it risks; the price companion: the hour, the chance it sells, where its price goes).
-- withBook: the sales book's line (not when the copies back already said it). { { text, tone } }.
local function Advice(link, price, withBook)
	local vendor = ns.Vendor(link)
	local deposit = ns.DepositFor and ns.DepositFor(link) or nil
	local out, mood = {}, nil
	if withBook then
		local said
		said, mood = ns.VerdictText(link, vendor, price, nil, deposit, 1)
		if type(said) == "string" then out[#out + 1] = { said:match("^[^\n]+"), mood } end
	end
	local market, how
	if ns.MarketText then market, how = ns.MarketText(link, vendor, price, deposit, mood == "bad") end
	if market then out[#out + 1] = { market, how } end
	return out
end

-- Over an item: Auction's block, apart from the rest of the tooltip under its title: the price (the freshest of
-- yours and the price companion's, an option) and how many sell in a day, the shopping list, the copies that came back
-- unsold; with Shift, when and where to sell (else a word says Shift tells it).
function ns.InitTooltip()
	U.OnItemTooltip(function(tooltip, id)
		-- (the addon switched off: nothing of it over items either)
		if not ns.On() then return false end
		local lines, Skin = {}, W.Skin
		local function Add(text, tone, wrap) lines[#lines + 1] = { text, tone, wrap } end
		local shown, link = pcall(function() return select(2, tooltip:GetItem()) end)
		if not (shown and type(link) == "string" and U.ItemID(link) == id) then link = id end
		-- (the price first: most items have none, nothing more asked then)
		local price, age, sold = ns.FreshPrice(id)
		-- (a piece with a suffix, "of the Bear": its own price, when it was seen)
		local key = type(link) == "string" and ns.ItemKey and ns.ItemKey(link) or id
		if key ~= id then
			local own, ownAge = ns.Price(key)
			if own then price, age = own, ownAge end
		end
		-- (no price: silent, unless you put it aside for the auction house, or Shift asks and the price companion knows it)
		local aside = ns.Marks().IsForAuction
		if aside and id then
			local ok, said = pcall(aside, id)
			aside = ok and said or nil
		end
		local shift = U.PadShiftDown()
		local settings = (price or aside or shift) and ns.Settings()
		local priced = settings and settings.tooltip and price
		if settings and settings.tooltip and not price then
			local known = ns.MarketItem and ns.MarketItem(id)
			if aside or known then
				Add(L.PLAN_NO_PRICE, "muted", true)
				if known and known.sold then Add(L.TOOLTIP_SOLD:format(U.Thousands(known.sold)), "blue") end
				if known and known.chance then Add(L.MARKET_CHANCE:format(known.chance), "text", true) end
			end
		end
		if priced then
			Add(L.TOOLTIP_PRICE:format(U.Coins(price), ns.Age(age)), "blue")
			if sold then Add(L.TOOLTIP_SOLD:format(U.Thousands(sold)), "blue") end
		end
		-- On your shopping list: how many you carry, how many it wants.
		local entry = id and ns.Shopping()[id]
		if entry then Add((entry.keep and L.TOOLTIP_KEEP or L.TOOLTIP_SHOPPING):format(Carried(id), entry.count or 1), "gold") end
		-- Came back unsold before: each copy's story, and what to do with it.
		local copies = id and ns.TooltipCopies and ns.TooltipCopies(link) or nil
		for _, line in ipairs(copies or {}) do Add(line, "gold", true) end
		-- When and where to sell: with Shift (a quiet word says so when there is something to tell).
		if priced and type(link) == "string" then
			local advice = Advice(link, price, not (copies and copies[1]))
			if advice[1] then
				if shift then
					for _, line in ipairs(advice) do Add(line[1], line[2] or "text", true) end
					-- (the whole house, the price companion's: what is listed, its prices, its day; the sheet's words)
					local m = ns.MarketItem and ns.MarketItem(id)
					if m and m.wholeHouse and (m.listed or m.low) then
						local function Line(...)
							local parts = {}
							for index = 1, select("#", ...) do local part = select(index, ...) if part then parts[#parts + 1] = part end end
							if parts[1] then Add(table.concat(parts, U.SEPARATOR), "soft") end
						end
						Add(L.SHEET_HOUSE, "muted")
						Line(m.listed and (L.SHEET_LISTED .. " " .. U.Thousands(m.listed)), m.auctions and L.SHEET_AUCTIONS:format(U.Thousands(m.auctions)))
						Line(m.low and (L.SHEET_LOW .. " " .. U.Coins(m.low)), m.median and L.SHEET_MEDIAN:format(U.Coins(m.median)))
						Line(m.change and (L.SHEET_DAY_CHANGE .. " " .. (m.change > 0 and "+" or "") .. m.change .. " %"),
							m.average and L.SHEET_AVERAGE:format(U.Coins(m.average)))
					end
				else
					Add(L.TOOLTIP_SHIFT, "muted")
				end
			end
		end
		if not lines[1] then return false end
		U.TooltipBlock(tooltip, L.AUCTION_HOUSE)
		for _, line in ipairs(lines) do
			local r, g, b = Skin.RGB(line[2])
			tooltip:AddLine(line[1], r, g, b, line[3] and true or nil)
		end
		return true
	end)
end

-- Restricted calls -----------------------------------------------------------------------------------------------
-- WoW Forever may refuse what an addon asks of the auction house: a bid or buyout (PlaceBid), a lot's purchase
-- (StartCommoditiesPurchase, ConfirmCommoditiesPurchase), a sale (PostItem, PostCommodity), the confirmation of a
-- sale the game warned about (ConfirmPostItem, ConfirmPostCommodity), a cancel (CancelAuction). Each call is made
-- inside the player's own click, the first thing done in it (Buy, Deals, Follow, Sell: the question's button, asked
-- with inClick so the question is still shown), with plain numbers. A call the game drops raises no error: it is
-- heard as ADDON_ACTION_BLOCKED or ADDON_ACTION_FORBIDDEN, for the Auction module (or Wanderer, whose question's
-- button runs it), possibly named "UNKNOWN()". Then that kind is kept refused for the session only (a /reload tries
-- again): its buttons give the item as a link in the chat and show the game's own window, where the player does it.
-- Single purchases (buy: PlaceBid) and lots (lot: the commodities' two calls) are two kinds, so one refused never
-- blocks the other. The last refusals are listed in the account's saved variables (for us to read, never used).
-- "/wauction buy" tells where it stands; "/wauction buy retry" lifts the refusals now.
local KIND_OF = {
	PlaceBid = "buy", StartCommoditiesPurchase = "lot", ConfirmCommoditiesPurchase = "lot",
	PostItem = "post", PostCommodity = "post", ConfirmPostItem = "confirm", ConfirmPostCommodity = "confirm",
	CancelAuction = "cancel",
}
local KINDS = { "buy", "lot", "post", "confirm", "cancel" }
local KEPT_REFUSALS = 10
local refused = {} -- kind -> { action, when } (this session only)
local refusedNow = false
local answering = false -- inside a question's yes (or a click run by ns.Click)
ns.buyModeHooks = {} -- what to redraw when the mode changes (the buttons' words)

local function PurchaseState()
	WandererAuctionAccountDB = type(WandererAuctionAccountDB) == "table" and WandererAuctionAccountDB or {}
	return WandererAuctionAccountDB
end

-- (the refusals once kept for the account, and the default refusal: gone, the game is asked again; at the start only,
-- the saved variables come after the files)
ns.AtStart(function()
	local state = PurchaseState()
	state.purchase, state.restricted, state.tryDirect = nil, nil, nil
end)

-- The refusal kept for a kind (what, when), or nil while it is done from Wanderer.
function ns.Restricted(kind) return refused[kind] end
-- Buying from Wanderer allowed: a lot's purchase (commodity) or a single item's.
function ns.BuyDirect(commodity) return refused[commodity and "lot" or "buy"] == nil end

-- fn run as the player's click (the call it makes is noted as made in a click).
function ns.Click(fn, ...)
	local was = answering
	answering = true
	local ran, err = pcall(fn, ...)
	answering = was
	if not ran then error(err, 0) end
end

-- A question whose yes does the restricted call first, in the click: the question still shown, closed after.
function ns.AskClick(text, accept, refuse, opts)
	opts = opts or {}
	opts.inClick = true
	return W.Skin.Ask(text, function(...) return ns.Click(accept, ...) end, refuse, opts)
end

local function ModeChanged()
	for _, redraw in ipairs(ns.buyModeHooks) do pcall(redraw) end
end

-- A call refused: kept for the session, said once for a purchase (the same refusal twice says nothing more); the
-- other kinds' words are their callers' (they hold the item's link). The last ten are written down.
local lastKind, lastName, calledAt, calledIn = "buy", "?", -math.huge, false
local function Refused(action, kind)
	kind = kind or "buy"
	refusedNow = true
	local state = PurchaseState()
	local log = type(state.refusals) == "table" and state.refusals or {}
	state.refusals = log
	table.insert(log, { name = lastName, action = tostring(action or "?"), when = date and date("%Y-%m-%d %H:%M:%S") or "",
		inClick = calledIn, combat = InCombatLockdown and InCombatLockdown() and true or false })
	while #log > KEPT_REFUSALS do table.remove(log, 1) end
	if refused[kind] then return end
	refused[kind] = { action = tostring(action or "?"), when = date and date("%Y-%m-%d %H:%M:%S") or "" }
	if kind == "buy" or kind == "lot" then
		if W and W.Print then W.Print(L.PURCHASE_REFUSED) end
	end
	ModeChanged()
end
ns.BuyRefusedNow = function(action, kind) Refused(action, kind or "buy") end -- (tests)

-- "/wauction buy retry": everything done from Wanderer again (refused again, it falls back again).
function ns.BuyRetry()
	refused = {}
	if W and W.Print then W.Print(L.PURCHASE_RETRY) end
	ModeChanged()
end

-- "/wauction buy": where it stands.
function ns.BuyReport()
	if not (W and W.Print) then return end
	local any
	for _, kind in ipairs(KINDS) do
		local kept = refused[kind]
		if kept then
			any = true
			W.Print(L.RESTRICTED_KEPT:format(kept.action, kept.when ~= "" and kept.when or "?"))
		end
	end
	if not any then W.Print(L.PURCHASE_DIRECT) end
end

-- One of the game's restricted functions, called now (in the player's click). Returns: did it run (no Lua error),
-- did the game refuse it (the kind kept: the caller lets its action go and gives it in the game's window), then
-- what the game answered (or the error).
local REFUSAL_WINDOW = 2 -- seconds
function ns.Call(name, ...)
	local kind = KIND_OF[name] or "buy"
	-- (refused already this session: not asked again, the caller gives it in the game's window)
	if refused[kind] then return true, true, nil end
	refusedNow, lastKind, lastName, calledAt, calledIn = false, kind, name, GetTime(), answering
	local ran, answer = pcall(ns.AH[name], ...)
	if not ran and not refusedNow and (kind == "buy" or kind == "lot") then Refused("error: " .. tostring(name), kind) end
	return ran, refusedNow, answer
end

-- A purchase: true when the game took it, false when it refused it (kept for the session, said once).
function ns.Purchase(name, ...)
	local _, blocked = ns.Call(name, ...)
	return not blocked
end

-- A purchase, a sale or a cancel the game never answers: its flag let go after a while (re-armed at each step; kept
-- while its question is open). held(): still the one under way; release(): lets it go.
local GUARD = 15 -- seconds
function ns.Guard(purchase, held, release)
	purchase.at = GetTime()
	C_Timer.After(GUARD + 0.1, function()
		if not held() or GetTime() - (purchase.at or 0) < GUARD then return end
		if purchase.question and W.Skin.IsAsking(purchase.question) then return ns.Guard(purchase, held, release) end
		release()
	end)
end

-- The item given as a link in the chat (a Shift+click makes the game look it up in its own window), the game's own
-- window shown without being touched, where the player buys it. The link: the one known, else the game's.
function ns.BuyInGame(id, link, name)
	if not link and id then
		local _, found = U.ItemInfo(id)
		link = found
	end
	if ns.UseGame and ns.AtAuction and ns.AtAuction() then ns.UseGame() end
	if W and W.Print then W.Print(L.GEAR_OPENED:format(link or name or "?")) end
end

-- What Wanderer cannot do, said (with the item's link in it), the game's own window shown: the player does it there.
function ns.DoInGame(words)
	if ns.UseGame and ns.AtAuction and ns.AtAuction() then ns.UseGame() end
	if W and W.Print then W.Print(words) end
end

do
	local frame = CreateFrame("Frame")
	pcall(frame.RegisterEvent, frame, "ADDON_ACTION_BLOCKED")
	pcall(frame.RegisterEvent, frame, "ADDON_ACTION_FORBIDDEN")
	frame:SetScript("OnEvent", function(_, _, addon, action)
		if addon ~= "WandererAuction" and addon ~= "Wanderer" then return end
		action = type(action) == "string" and action or ""
		-- (the longest name: "ConfirmPostItem" holds "PostItem")
		local found
		for name in pairs(KIND_OF) do
			if action:find(name, 1, true) and (not found or #name > #found) then found = name end
		end
		if found then lastName = found; return Refused(action, KIND_OF[found]) end
		-- (WoW Forever may name the action "UNKNOWN()": any refusal right after one of our calls is its own)
		if GetTime() - calledAt <= REFUSAL_WINDOW then return Refused(action ~= "" and action or "UNKNOWN()", lastKind) end
	end)
end
