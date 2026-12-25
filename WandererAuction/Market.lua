local _, ns = ...
local L = ns.L

-- The market through the day: when an item sells best, how often it sells at all, where its price goes. An addon has
-- no way to the internet: these figures come from a small companion on your PC, whose only file (its global
-- WandererPricesData) is written outside the game. Without it (almost everyone), or when it is broken, too old, or
-- another auction house's: nothing here says a word and the Sell page stays as it is.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local VERSION = 2 -- what the companion writes, as read here
local HOUR, DAY = 3600, 86400
local HABITS_FOR = 7 * DAY -- the hours' habits hold this long
local TREND_FOR = 36 * HOUR -- where a price goes, not so long
local WAIT_GAIN = 8 -- percent: less is not worth waiting for
local WAIT_MOST = 14 -- hours
local TREND_LEAST = 15 -- percent in a week: less is no trend

-- One of its options (all on by default): "market" the whole, "marketHours" when to sell, "marketHouse" the whole house's
-- figures over items.
local function Wants(key)
	local settings = ns.Settings and ns.Settings()
	return not settings or settings[key] ~= false
end

-- Where this character trades: its region and its kind of realm, nil when the game does not say (the player chose them in
-- the companion: taken at their word).
local REGIONS = { "us", "asia", "eu", "asia" } -- (Korea and Taiwan answer the same number)
local function Region()
	local id = tonumber(Clean(Safe(rawget(_G, "GetCurrentRegion"))))
	return id and REGIONS[id > 90 and id - 90 or id]
end
local function Ruleset()
	local rules, enum = rawget(_G, "C_GameRules"), rawget(_G, "Enum")
	local names = enum and enum.GameRule
	if not (rules and rules.IsGameRuleActive and names and names.PvPRuleset and names.RPRuleset) then return nil end
	local function Active(rule) return rule and Clean(Safe(rules.IsGameRuleActive, rule)) == true end
	if Active(names.HardcoreRuleset) then return "hardcore" end
	local pvp = Active(names.PvPRuleset)
	return Active(names.RPRuleset) and (pvp and "rppvp" or "rp") or pvp and "pvp" or "normal"
end

-- The companion's figures when they can be trusted ({ at, items }), with their age (seconds); else nil.
local function There()
	local data = rawget(_G, "WandererPricesData")
	if type(data) ~= "table" or data.version ~= VERSION or type(data.houses) ~= "table" then return nil end
	local region, ruleset = Region(), Ruleset()
	local from = (data.region == "kr" or data.region == "tw") and "asia" or data.region
	if region and from ~= region or ruleset and data.ruleset ~= ruleset then return nil end
	local faction = Clean(Safe(UnitFactionGroup, "player"))
	local house = faction and data.houses[faction]
	local at = type(house) == "table" and tonumber(house.at)
	local age = at and time() - at
	if not age or age < -DAY or age > HABITS_FOR then return nil end
	-- (a side's items are made when first asked for, and the other side's are let go)
	if type(house.items) == "function" then
		local ok, items = pcall(house.items)
		house.items = ok and items or nil
		data.houses = { [faction] = house }
	end
	if type(house.items) ~= "table" then return nil end
	return house, age
end
-- (used only while its option is on)
local function Data()
	if not Wants("market") then return nil end
	return There()
end
-- Its figures are there to be used, whatever the options say: what offers them is shown only then.
function ns.MarketThere() return There() ~= nil end
-- The companion's market price of an item this hour (copper), how long ago it was read (seconds) and how many sell in a
-- day (or nil): the auction house's prices without going there. Nil without the companion, or for another auction house.
function ns.MarketPrice(id)
	local data, age = Data()
	local item = data and tonumber(id) and data.items[tonumber(id)]
	if type(item) ~= "table" or type(item.price) ~= "number" or item.price <= 0 then return nil end
	return math.floor(item.price), math.max(0, age), type(item.sold) == "number" and item.sold > 0 and math.floor(item.sold) or nil
end
function ns.HasMarket() return Data() ~= nil end

-- The hours as the companion found them: p (24 numbers, percent around the day's price, from midnight), from and to
-- (the best hours), good of days (how often it held). Written in universal time, given in the player's own. Anything
-- missing: nil.
local function Hours(item)
	local hours = item.hours
	if type(hours) ~= "table" or type(hours.p) ~= "table" then return nil end
	for index = 1, 24 do if type(hours.p[index]) ~= "number" then return nil end end
	for _, key in ipairs({ "from", "to", "gain", "good", "days" }) do if type(hours[key]) ~= "number" then return nil end end
	local ahead = ((tonumber(date("%H")) or 0) - (tonumber(date("!%H")) or 0)) % 24
	local here = { from = (hours.from + ahead) % 24, to = (hours.to + ahead) % 24, gain = hours.gain, good = hours.good, days = hours.days, p = {} }
	for hour = 0, 23 do here.p[(hour + ahead) % 24 + 1] = hours.p[hour + 1] end
	return here
end

-- When to sell: "now", "wait" (with the gain against now), "any", or nil (its hours unknown).
local function Moment(item, hour)
	local hours = Wants("marketHours") and Hours(item)
	if not hours then return nil end
	local ahead = (hours.from - hour) % 24
	local long = (hours.to - hours.from) % 24
	if hours.gain >= WAIT_GAIN and (hour - hours.from) % 24 < long then return "now", hours.gain, hours end
	local gain = math.floor(hours.gain - hours.p[hour + 1] + 0.5)
	if gain >= WAIT_GAIN and ahead <= WAIT_MOST then return "wait", gain, hours end
	return "any", 0, hours
end

-- For an item's sheet (ItemSheet.lua) and its tooltip: the companion's figures of an item (chance, trend, price, sold,
-- its hours when whole; the whole house: low, median, listed, auctions, change, average) and their age; and when to sell it at this hour (Moment's words, its gain, the hours). Nil without them.
function ns.MarketItem(id)
	local data, age = Data()
	local item = data and tonumber(id) and data.items[tonumber(id)]
	if type(item) ~= "table" then return nil end
	local chance = type(item.chance) == "number" and item.chance > 0 and math.min(item.chance, 100) or nil
	local function Count(key) return type(item[key]) == "number" and item[key] > 0 and math.floor(item[key]) or nil end
	-- (the whole house: lowest and median prices, quantity and auctions listed, the change in a day, the average sale)
	return { chance = chance, trend = age <= TREND_FOR and type(item.trend) == "number" and item.trend or nil,
		price = Count("price"), sold = Count("sold"), hours = Wants("marketHours") and Hours(item) or nil, wholeHouse = Wants("marketHouse"), low = Count("low"), median = Count("median"),
		listed = Count("listed"), auctions = Count("auctions"), average = Count("average"),
		change = type(item.change) == "number" and math.floor(item.change + 0.5) or nil }, age
end
-- Each item it has figures of (their ids).
function ns.EachMarketItem(fn)
	local data = Data()
	for id in pairs(data and data.items or {}) do fn(id) end
end
function ns.MarketMoment(id, hour)
	local data = Data()
	local item = data and tonumber(id) and data.items[tonumber(id)]
	if type(item) ~= "table" then return nil end
	return Moment(item, hour)
end

-- The advice in words, and its tone. price, vendor, deposit: for one. merchant: the sales book says the merchant
-- already (no word then on the hour to sell here).
local function Words(link, vendor, price, deposit, merchant)
	if ns.CUT == ns.NEUTRAL_CUT then return nil end -- (another market)
	local data, age = Data()
	local item = data and data.items[U.ItemID(link)]
	if type(item) ~= "table" then return nil end
	local chance = type(item.chance) == "number" and item.chance > 0 and math.min(item.chance, 100) or nil
	local said, tone = {}, "soft"
	local net = ns.Net(price)
	-- What its returns cost on the way to a sale: a deposit lost each time it comes back.
	local returns = chance and (deposit or 0) * (100 - chance) / chance or 0
	if not merchant and vendor > 0 and net > vendor and net - returns <= vendor then
		return L.MARKET_MERCHANT:format(chance, U.Coins(returns)), "bad"
	end
	if not merchant then
		local moment, gain, hours = Moment(item, tonumber(date("%H")) or 0)
		if moment == "now" then
			said[1], tone = L.MARKET_NOW:format(gain, hours.to), "good"
		elseif moment == "wait" then
			said[1], tone = L.MARKET_WAIT:format(hours.from, gain, hours.good, hours.days), "gold"
		elseif moment == "any" then
			said[1] = L.MARKET_ANY
		end
	end
	if chance then said[#said + 1] = L.MARKET_CHANCE:format(chance) end
	local trend = age <= TREND_FOR and type(item.trend) == "number" and item.trend or 0
	if trend >= TREND_LEAST then said[#said + 1] = L.MARKET_UP:format(trend)
	elseif trend <= -TREND_LEAST then said[#said + 1] = L.MARKET_DOWN:format(-trend) end
	if not said[1] then return nil end
	return table.concat(said, " "), tone
end

-- (the figures come from outside the game: whatever they hold, the Sell page never breaks for them)
function ns.MarketText(link, vendor, price, deposit, merchant)
	if not link or (tonumber(price) or 0) <= 0 then return nil end
	local ok, said, tone = pcall(Words, link, tonumber(vendor) or 0, tonumber(price), tonumber(deposit) or 0, merchant)
	if ok then return said, tone end
	return nil
end
