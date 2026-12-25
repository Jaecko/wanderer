local _, ns = ...
local L = ns.L

-- An item's sheet, as a ledger would keep it: how many you have and where (your bags and bank, your other characters with
-- the Bags module), its price at the auction house (the freshest: yours or the price companion's of the hour) and the
-- merchant's; what it did for you (sold, earned net, deposits lost, how much better than the merchant), everything
-- that happened to it (posted, sold, back unsold, canceled, sold at a merchant: the sales book, Ledger.lua); its
-- price through the day (the price companion); and a plan: when, how many lots, at what price, for how long, how likely it
-- sells, what it should bring over the merchant, and the floor it never goes under (the merchant, the house's cut and
-- the deposit covered). No sale is ever sure: the plan aims at the hour and price that sell most often. Opened by
-- the Bags module's Alt+click card, the Sell page, or "/wauction fiche <link>". A reminder at the hour advised (a notice).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Clean = U and U.Clean

local LOTS_MOST = 3 -- lots advised at once (the rest waits for the next good hour)
local STAT_H, TILE_H = 74, 74 -- (the least: more when their words need it)
local BAR_H, BAR_LEAST = 90, 40 -- the day's chart (a short window: down to the least)
local GAP = 14

local window, sheet

-- How many you have: here (bags and bank), on your other characters (the Bags module), their total.
local function Have(id)
	local here, bags = U.ItemCount(id, true), U.ItemCount(id)
	local others = {}
	local carriers = type(WandererBags) == "table" and WandererBags.Carriers
	if carriers then
		local ok, list = pcall(carriers, id)
		for _, who in ipairs(ok and type(list) == "table" and list or {}) do
			others[#others + 1] = { name = who.name, class = who.class, n = (who.bags or 0) + (who.bank or 0) }
		end
	end
	local total = here
	for _, who in ipairs(others) do total = total + who.n end
	return { here = here, bags = bags, bank = here - bags, others = others, total = total }
end

-- How likely one sells (percent), as the price companion's figures say, else your own sales of it (five tries at least: true then);
-- nil when nothing tells. And those figures.
function ns.SaleChance(link)
	local market = ns.MarketItem(U.ItemID(link) or tonumber(link))
	if market and market.chance then return market.chance, nil, market end
	local item = ns.History(link)
	local tried = item and (item.sold or 0) + (item.back or 0) or 0
	if tried >= 5 then return math.floor(item.sold / tried * 100 + 0.5), true, market end
	return nil, nil, market
end

-- The plan for what you hold here (have): { when ("now", "wait", "any", "merchant", "unknown", "none"), hour, each,
-- lot, lots, rest, hours (of the sale), depositLot (nil: unknown), chance (and yours: your own sales said it), gain,
-- floor, merchantNow, price, age, sold }.
function ns.SalePlan(link, have)
	local id = U.ItemID(link) or tonumber(link)
	local plan = { have = tonumber(have) or 0 }
	local vendor = ns.Vendor(link)
	local price, age, sold = ns.FreshPrice(id)
	plan.vendor, plan.price, plan.age, plan.sold = vendor, price, age, sold
	local deposit = ns.DepositFor(link)
	local each = deposit or 0
	-- (the merchant's price and the deposit covered, net of the house's cut: Prices.lua's floor)
	plan.floor = ns.Whole(ns.Floor(vendor + each), true)
	plan.merchantNow = vendor * plan.have
	plan.chance, plan.yours = ns.SaleChance(link)
	if plan.have <= 0 then plan.when = "none" return plan end
	if not price then plan.when = "unknown" return plan end
	local hour = tonumber(date("%H")) or 0
	local moment, better, hours = ns.MarketMoment(id, hour)
	local target = price
	if moment == "wait" and hours then
		-- (the price at its best hours: today's, raised as those hours usually raise it)
		target = price * (100 + hours.gain) / math.max(1, 100 + hours.p[hour + 1])
		plan.when, plan.hour, plan.better = "wait", hours.from, better
	else
		plan.when = moment == "now" and hours and "now" or "any"
		plan.untilHour = plan.when == "now" and hours.to or nil
	end
	plan.each = ns.Whole(target)
	-- (under the floor, or the sales book says the merchant: the merchant)
	local _, mood = ns.VerdictText(link, vendor, plan.each, nil, deposit, 1)
	if vendor > 0 and (plan.each < plan.floor or mood == "bad") then plan.when = "merchant" end
	plan.lot = math.max(1, math.min(U.ItemMaxStack(id), plan.have))
	-- (whole lots only, a few at once: what is left waits for the next good hour)
	plan.lots = math.max(1, math.min(LOTS_MOST, math.floor(plan.have / plan.lot)))
	plan.rest = math.max(0, plan.have - plan.lot * plan.lots)
	local settings = ns.Settings()
	local duration = tonumber(settings and settings.duration) or 2
	plan.hours = ns.DURATION_HOURS[duration] or 8
	plan.depositLot = deposit and math.floor(deposit * plan.lot + 0.5) or nil
	local c = (plan.chance or 100) / 100
	plan.gain = math.floor(((ns.Net(plan.each) - vendor) * c - each * (1 - c)) * plan.lot * plan.lots + 0.5)
	return plan
end

-- Pieces --------------------------------------------------------------------------------------------------------------

local function Words(parent, template, role)
	local text = Skin.Text(parent, template or "GameTooltipText", role or "text")
	text:SetJustifyH("LEFT")
	return text
end

-- A small box: its title in capitals, a value, a line under it (the kit's).
local function Stat(parent) return Skin.StatBox(parent) end

-- The history -----------------------------------------------------------------------------------------------------

local KINDS = {
	post = { "SHEET_POSTED", "blue" }, sold = { "SHEET_SOLD", "good" }, back = { "SHEET_BACK", "bad" },
	cancel = { "SHEET_CANCELED", "bad" }, merchant = { "SHEET_MERCHANT", "soft" },
}

local function DrawLog()
	local list, log = sheet.list, sheet.log or {}
	list:Clamp(#log)
	for index, row in ipairs(list.rows) do
		local event = log[#log - (list.offset + index - 1)]
		if not event then
			row:Fill(nil)
		else
			local kind = KINDS[event.k] or KINDS.post
			local words = L[kind[1]]
			if event.h then words = words .. "  " .. Skin.Colorize(L.SHEET_HOURS:format(event.h), "muted") end
			if event.who and event.who ~= "" then words = words .. "  " .. Skin.Colorize(event.who, "muted") end
			local net = ""
			if event.k == "sold" or event.k == "merchant" then
				net = Skin.Colorize("+ " .. U.Coins((event.p or 0) * event.n), "good")
			elseif (event.k == "back" or event.k == "cancel") and event.d then
				net = Skin.Colorize("- " .. U.Coins(event.d), "bad")
			end
			local deposit = ""
			if event.d then deposit = event.k == "post" and U.Coins(event.d) or Skin.Colorize(U.Coins(event.d), "bad") end
			row:Fill({ name = words, color = { Skin.RGB(kind[2]) } }, false, {
				when = U.ShortDate(event.t or 0) .. "  " .. U.Hour(event.t or 0), n = tostring(event.n or 1), each = event.p and U.Coins(event.p) or "",
				deposit = deposit, net = net })
		end
	end
end

-- The day's chart: 24 bars, the best hours in gold, this hour in blue.
local function DrawHours(hours)
	local chart = sheet.chart
	local now = tonumber(date("%H")) or 0
	if not hours then
		for _, bar in ipairs(chart.bars) do bar:Hide() end
		chart.empty:Show()
		return
	end
	chart.empty:Hide()
	local low, high = math.huge, -math.huge
	for index = 1, 24 do low, high = math.min(low, hours.p[index]), math.max(high, hours.p[index]) end
	local span = math.max(1, high - low)
	local long = (hours.to - hours.from) % 24
	for index, bar in ipairs(chart.bars) do
		local hour = index - 1
		bar.share = 0.15 + 0.85 * (hours.p[index] - low) / span
		local best = (hour - hours.from) % 24 < long
		if hour == now then bar:SetColorTexture(Skin.RGB("blue"))
		elseif best then bar:SetColorTexture(Skin.RGB("gold"))
		else bar:SetColorTexture(1, 1, 1, 0.16) end
		bar:Show()
	end
end

-- The window ----------------------------------------------------------------------------------------------------------

local Fill
-- (the game knows the item's name only a moment later: drawn again then)
local function Again() if window and window:IsShown() then Fill(window) end end

function Fill(self)
	local link = self.link
	if not link then return end
	local id = U.ItemID(link) or tonumber(link)
	local name, _, quality = U.ItemInfo(id)
	sheet.icon:Set(U.ItemIcon(id), quality)
	sheet.name:SetText(name or (U.ItemLabel(id, Again)))
	if quality then Skin.Quality(sheet.name, quality) end
	local _, kind, sub = U.ItemInstant(id)
	sheet.sub:SetText(table.concat({ Clean(kind) or "", Clean(sub) }, U.SEPARATOR))
	-- Where it is.
	local have = Have(id)
	local where = {}
	if have.here > 0 then where[1] = L.SHEET_HERE:format(have.bags, have.bank) end
	for index, who in ipairs(have.others) do
		if index <= 2 then where[#where + 1] = U.ClassName(who.name, who.class, true) .. " " .. who.n end
	end
	if #have.others > 2 then where[#where + 1] = "+" .. (#have.others - 2) end
	sheet.have:Set(L.SHEET_HAVE, tostring(have.total), table.concat(where, U.SEPARATOR))
	local plan = ns.SalePlan(link, have.bags)
	if plan.price then
		local line = ns.Age(plan.age)
		if plan.sold then line = line .. U.SEPARATOR .. L.TOOLTIP_SOLD:format(U.Thousands(plan.sold)) end
		sheet.house:Set(L.AUCTION_HOUSE, U.Coins(plan.price), line, "blue")
	else
		sheet.house:Set(L.AUCTION_HOUSE, L.SHEET_NO_PRICE, "", "muted")
	end
	sheet.merchant:Set(L.SHEET_MERCHANT_PRICE, plan.vendor > 0 and U.Coins(plan.vendor) or L.SHEET_NO_MERCHANT, L.SHEET_EACH)
	-- What it did for you.
	local item = ns.History(link) or {}
	local sold, back, earned, lost = item.sold or 0, item.back or 0, item.earned or 0, item.lost or 0
	local tried = sold + back
	sheet.tiles[1]:Set(L.SHEET_SOLD_TILE, L.COUNT_OF:format(sold, tried), tried > 0 and L.SHEET_RATE:format(math.floor(sold / tried * 100 + 0.5)) or "")
	sheet.tiles[2]:Set(L.SHEET_EARNED, U.Coins(earned), L.SHEET_EARNED_LINE, earned > 0 and "good" or "text")
	sheet.tiles[3]:Set(L.SHEET_LOST, U.Coins(lost), L.SHEET_LOST_LINE:format(back), lost > 0 and "bad" or "text")
	local better = earned - sold * plan.vendor - lost
	sheet.tiles[4]:Set(L.SHEET_BETTER, (better >= 0 and "+ " or "- ") .. U.Coins(math.abs(better)), L.SHEET_BETTER_LINE, better >= 0 and "gold" or "bad")
	-- The whole house (the price companion): hidden without its figures.
	local market = ns.MarketItem(id)
	local houseShown = market ~= nil and (market.listed or market.low or market.sold) ~= nil
	sheet.houseTitle:SetShown(houseShown)
	for _, box in ipairs(sheet.house4) do box:SetShown(houseShown) end
	if houseShown then
		sheet.house4[1]:Set(L.SHEET_LISTED, market.listed and U.Thousands(market.listed) or "-",
			market.auctions and L.SHEET_AUCTIONS:format(U.Thousands(market.auctions)) or "")
		sheet.house4[2]:Set(L.SHEET_LOW, market.low and U.Coins(market.low) or "-", market.median and L.SHEET_MEDIAN:format(U.Coins(market.median)) or "", "blue")
		local change = market.change
		sheet.house4[3]:Set(L.SHEET_DAY_CHANGE, change and ((change > 0 and "+ " or change < 0 and "- " or "") .. math.abs(change) .. " %") or "-",
			market.average and L.SHEET_AVERAGE:format(U.Coins(market.average)) or "", change and (change > 0 and "good" or change < 0 and "bad") or "text")
		sheet.house4[4]:Set(L.SHEET_SELLS, market.sold and L.SHEET_PER_DAY:format(U.Thousands(market.sold)) or "-",
			market.chance and L.MARKET_CHANCE:format(market.chance) or "")
	end
	sheet.log = type(item.log) == "table" and item.log or {}
	sheet.list.empty:SetText(L.SHEET_NO_LOG)
	sheet.list.empty:SetShown(#sheet.log == 0)
	DrawLog()
	-- The day (the price companion): hidden without its figures.
	sheet.day:SetShown(ns.HasMarket() and (ns.Settings() or {}).marketHours ~= false)
	local hours = market and market.hours
	DrawHours(hours)
	sheet.best:SetText(hours and L.SHEET_BEST:format(hours.from, hours.to, hours.gain, hours.good, hours.days) or "")
	local more = {}
	if market and market.trend and math.abs(market.trend) >= 15 then
		more[#more + 1] = Skin.Colorize((market.trend > 0 and L.MARKET_UP or L.MARKET_DOWN):format(math.abs(market.trend)), market.trend > 0 and "good" or "bad")
	end
	-- (the house's chance is in its row; yours, without the price companion, here)
	if plan.chance and plan.yours then more[#more + 1] = L.SHEET_CHANCE_YOURS:format(plan.chance) end
	sheet.trend:SetText(table.concat(more, "  "))
	-- The plan.
	local card = sheet.plan
	card.plan = plan
	local headline
	if plan.when == "none" then headline = L.PLAN_NONE_HAVE
	elseif plan.when == "unknown" then headline = L.PLAN_NO_PRICE
	elseif plan.when == "merchant" then headline = L.PLAN_MERCHANT:format(U.Coins(plan.merchantNow))
	else
		local lots = L.PLAN_LOTS:format(plan.lots, plan.lot)
		if plan.when == "wait" then headline = L.PLAN_AT:format(plan.hour, lots)
		elseif plan.when == "now" then headline = L.PLAN_NOW:format(lots)
		else headline = L.PLAN_ANY:format(lots) end
	end
	card.headline:SetText(headline)
	local selling = plan.when == "now" or plan.when == "wait" or plan.when == "any"
	for _, field in ipairs(card.fields) do field.caps:SetShown(selling) field.value:SetShown(selling) end
	if selling then
		card.fields[1].value:SetText(L.PLAN_EACH:format(U.Coins(plan.each)))
		card.fields[2].value:SetText(plan.depositLot and L.PLAN_DURATION:format(plan.hours, U.Coins(plan.depositLot)) or L.PLAN_DURATION_UNKNOWN:format(plan.hours))
		local chance = plan.chance
		local word = not chance and L.PLAN_CHANCE_UNKNOWN or chance >= 80 and L.PLAN_CHANCE_HIGH or chance >= 60 and L.PLAN_CHANCE_GOOD
			or chance >= 40 and L.PLAN_CHANCE_FAIR or L.PLAN_CHANCE_LOW
		card.fields[3].value:SetText(chance and (word .. "  " .. Skin.Colorize(chance .. " %", "muted")) or word)
		card.fields[3].value:SetTextColor(Skin.RGB(not chance and "muted" or chance >= 60 and "good" or chance >= 40 and "text" or "bad"))
		card.fields[4].value:SetText((plan.gain >= 0 and "+ " or "- ") .. U.Coins(math.abs(plan.gain)))
		card.fields[4].value:SetTextColor(Skin.RGB(plan.gain >= 0 and "gold" or "bad"))
	end
	local floor = plan.vendor > 0 and L.PLAN_FLOOR:format(U.Coins(plan.floor)) or ""
	if selling and plan.rest > 0 then floor = floor .. (floor ~= "" and " " or "") .. L.PLAN_REST:format(plan.rest) end
	if selling and not plan.depositLot then floor = floor .. (floor ~= "" and " " or "") .. L.PLAN_DEPOSIT_UNKNOWN end
	card.floor:SetText(floor)
	card.remind:SetShown(plan.when == "wait")
	if plan.when == "wait" then card.remind:SetText(L.PLAN_REMIND:format(plan.hour)) end
	card.prepare:SetShown(selling)
	card.merchantLine:SetText(selling and plan.vendor > 0 and plan.have > 0 and L.PLAN_OR_MERCHANT:format(U.Coins(plan.merchantNow), plan.have) or "")
	self:Layout(self:GetWidth(), self:GetHeight())
end

-- The item in your bags, chosen on the Sell page (the auction house open).
function ns.PrepareSale(link)
	-- (away from it: said, never a dead click)
	if not ns.AtAuction() then return W.Print(L.PLAN_PREPARE_AWAY) end
	local id = link and (U.ItemID(link) or tonumber(link))
	if not (id and ItemLocation) then return end
	-- (this very item first, its suffix with it; else one of the same kind)
	local wanted, exact, same = ns.ItemKey(link), nil, nil
	U.EachBagItem(function(bag, slot, info)
		if not exact and ns.ItemKey(Clean(info.hyperlink)) == wanted then exact = { bag, slot }
		elseif not same and tonumber(Clean(info.itemID)) == id then same = { bag, slot } end
	end)
	local place = exact or same
	if place then ns.SellLocation(ItemLocation:CreateFromBagAndSlot(place[1], place[2])) end
end

local function Build(self)
	sheet = {}
	sheet.icon = Skin.Icon(self, 44)
	sheet.name = Words(self, "GameFontNormalLarge", "gold")
	sheet.name:SetWordWrap(false)
	sheet.sub = Words(self, "GameTooltipTextSmall", "muted")
	sheet.sub:SetWordWrap(false)
	sheet.have, sheet.house, sheet.merchant = Stat(self), Stat(self), Stat(self)
	sheet.tiles = { Stat(self), Stat(self), Stat(self), Stat(self) }
	-- (the whole house beside yours: what is listed, its prices, its day, how it sells)
	sheet.yoursTitle = Skin.Caps(self, L.SHEET_YOURS, "kicker")
	sheet.houseTitle = Skin.Caps(self, L.SHEET_HOUSE, "kicker")
	sheet.house4 = { Stat(self), Stat(self), Stat(self), Stat(self) }
	-- The history.
	sheet.logTitle = Skin.Caps(self, L.SHEET_LOG_TITLE, "kicker")
	sheet.list = Skin.Table(self, {
		width = 600, rows = 8, most = 40, icon = false, nameTitle = L.SHEET_COL_WHAT, nameLeast = 150,
		onDraw = DrawLog,
		columns = {
			{ key = "when", title = L.SHEET_COL_WHEN, width = 104 },
			{ key = "n", title = L.SHEET_COL_N, width = 44, justify = "RIGHT" },
			{ key = "each", title = L.SHEET_COL_EACH, width = 96, justify = "RIGHT", drop = 2 },
			{ key = "deposit", title = L.SHEET_COL_DEPOSIT, width = 80, justify = "RIGHT", drop = 1 },
			{ key = "net", title = L.SHEET_COL_NET, width = 100, justify = "RIGHT" },
		},
	})
	-- The day.
	sheet.day = Skin.Panel(self)
	sheet.dayTitle = Skin.Caps(sheet.day, L.SHEET_DAY_TITLE, "kicker")
	sheet.dayTitle:SetPoint("TOPLEFT", sheet.day, "TOPLEFT", 10, -8)
	local chart = CreateFrame("Frame", nil, sheet.day)
	chart.bars = {}
	for index = 1, 24 do chart.bars[index] = chart:CreateTexture(nil, "ARTWORK") end
	chart.empty = Words(chart, "GameTooltipText", "muted")
	chart.empty:SetPoint("CENTER")
	chart.empty:SetText(L.SHEET_NO_HOURS)
	chart.marks = {}
	for index, hour in ipairs({ 0, 6, 12, 18 }) do
		chart.marks[index] = Words(sheet.day, "GameTooltipTextSmall", "muted")
		chart.marks[index]:SetText(hour .. " h")
	end
	sheet.chart = chart
	sheet.best = Words(sheet.day, "GameTooltipText")
	sheet.trend = Words(sheet.day, "GameTooltipTextSmall", "muted")
	-- The plan.
	local card = Skin.Panel(self)
	card.edges.Color(Skin.RGB("gold", 0.45))
	card.caps = Skin.Caps(card, L.PLAN_TITLE, "kicker")
	card.headline = Words(card, "GameFontNormalLarge", "gold")
	card.fields = {}
	for index, caps in ipairs({ L.PLAN_PRICE, L.PLAN_LENGTH, L.PLAN_CHANCE, L.PLAN_GAIN }) do
		local field = { caps = Words(card, "GameTooltipTextSmall", "muted"), value = Words(card, "GameTooltipText") }
		field.caps:SetText(caps)
		card.fields[index] = field
	end
	card.floor = Words(card, "GameTooltipTextSmall", "soft")
	card.remind = Skin.Button(card, "", function()
		local plan = card.plan
		if plan and plan.hour and window.link then ns.RemindSale(window.link, plan.hour) end
	end, "main")
	card.prepare = Skin.Button(card, L.PLAN_PREPARE, function() ns.PrepareSale(window.link) end)
	Skin.Tooltip(card.prepare, function() return ns.AtAuction() and L.PLAN_PREPARE_DESC or L.PLAN_PREPARE_AWAY end, "ANCHOR_TOP")
	card.prepareHeight = card.prepare:GetHeight()
	card.merchantLine = Words(card, "GameTooltipTextSmall", "muted")
	sheet.plan = card
	sheet.note = Words(self, "GameTooltipTextSmall", "muted")
	sheet.note:SetText(L.PLAN_NEVER_SURE)
	self:HookScript("OnShow", function(win) Fill(win) end)
end

local function Layout(self, width, height)
	if not sheet then return end
	local m, top = self.margin, self.bodyTop
	local inner = width - m * 2
	-- The heading: the item, then its three figures on the right.
	sheet.icon:ClearAllPoints()
	sheet.icon:SetPoint("TOPLEFT", self, "TOPLEFT", m, -top)
	local statW = math.floor(math.min(230, inner * 0.17))
	local x = width - m
	local figures = { sheet.merchant, sheet.house, sheet.have }
	local statH = Skin.StatRow(figures, statW, STAT_H)
	for _, box in ipairs(figures) do
		box:ClearAllPoints()
		box:SetPoint("TOPRIGHT", self, "TOPLEFT", x, -top)
		x = x - statW - 8
	end
	sheet.name:ClearAllPoints()
	sheet.name:SetPoint("TOPLEFT", sheet.icon, "TOPRIGHT", 12, -2)
	sheet.name:SetPoint("RIGHT", self, "LEFT", x - 8, 0)
	sheet.sub:ClearAllPoints()
	sheet.sub:SetPoint("TOPLEFT", sheet.name, "BOTTOMLEFT", 0, -4)
	sheet.sub:SetPoint("RIGHT", self, "LEFT", x - 8, 0)
	local y = top + statH + GAP
	-- Two columns: what happened (left), the day and the plan (right).
	local rightW = math.floor(inner * 0.4)
	local leftW = inner - rightW - GAP
	sheet.yoursTitle:ClearAllPoints()
	sheet.yoursTitle:SetPoint("TOPLEFT", self, "TOPLEFT", m, -y)
	y = y + 18
	local tileW = math.floor((leftW - 3 * 8) / 4)
	local tileH = Skin.StatRow(sheet.tiles, tileW, TILE_H)
	for index, tile in ipairs(sheet.tiles) do
		tile:ClearAllPoints()
		tile:SetPoint("TOPLEFT", self, "TOPLEFT", m + (index - 1) * (tileW + 8), -y)
	end
	-- (the whole house's row under yours, when the price companion gives it)
	local below = y + tileH + GAP
	sheet.houseTitle:ClearAllPoints()
	sheet.houseTitle:SetPoint("TOPLEFT", self, "TOPLEFT", m, -below)
	if sheet.houseTitle:IsShown() then
		local houseH = Skin.StatRow(sheet.house4, tileW, TILE_H)
		for index, box in ipairs(sheet.house4) do
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", self, "TOPLEFT", m + (index - 1) * (tileW + 8), -(below + 18))
		end
		below = below + 18 + houseH + GAP
	end
	sheet.logTitle:ClearAllPoints()
	sheet.logTitle:SetPoint("TOPLEFT", self, "TOPLEFT", m, -below)
	local listTop = below + 18
	sheet.list:ClearAllPoints()
	sheet.list:SetPoint("TOPLEFT", self, "TOPLEFT", m, -listTop)
	sheet.list:Resize(leftW, height - listTop - m)
	-- The right column.
	local rx = m + leftW + GAP
	local day, card = sheet.day, sheet.plan
	-- (barH: the chart's; gives where the plan's card ends)
	local function Right(barH)
		day:ClearAllPoints()
		day:SetPoint("TOPLEFT", self, "TOPLEFT", rx, -y)
		day:SetWidth(rightW)
		local chart = sheet.chart
		chart:ClearAllPoints()
		chart:SetPoint("TOPLEFT", day, "TOPLEFT", 10, -28)
		chart:SetSize(rightW - 20, barH)
		local barW = (rightW - 20) / 24
		for index, bar in ipairs(chart.bars) do
			bar:ClearAllPoints()
			bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", (index - 1) * barW, 0)
			bar:SetSize(math.max(2, barW - 2), math.max(2, barH * (bar.share or 0.2)))
		end
		for index, mark in ipairs(chart.marks) do
			mark:ClearAllPoints()
			mark:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", (index - 1) * 6 * barW, -3)
		end
		sheet.best:ClearAllPoints()
		sheet.best:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -20)
		sheet.best:SetWidth(rightW - 20)
		sheet.trend:ClearAllPoints()
		sheet.trend:SetPoint("TOPLEFT", sheet.best, "BOTTOMLEFT", 0, -4)
		sheet.trend:SetWidth(rightW - 20)
		local dayH = 28 + barH + 20 + U.Measure(sheet.best, "GetStringHeight", 14) + 4 + U.Measure(sheet.trend, "GetStringHeight", 12) + 12
		day:SetHeight(dayH)
		-- The plan's card.
		card:ClearAllPoints()
		local cardTop = day:IsShown() and y + dayH + GAP or y
		card:SetPoint("TOPLEFT", self, "TOPLEFT", rx, -cardTop)
		card:SetWidth(rightW)
		local cw = rightW - 24
		card.caps:ClearAllPoints()
		card.caps:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
		card.headline:ClearAllPoints()
		card.headline:SetPoint("TOPLEFT", card.caps, "BOTTOMLEFT", 0, -6)
		card.headline:SetWidth(cw)
		local cy = 10 + 14 + 6 + U.Measure(card.headline, "GetStringHeight", 18) + 10
		local half = math.floor((cw - 12) / 2)
		-- (two by two, each line as tall as its words: a value on two lines never touches the title under it)
		local fieldsH = 0
		for line = 0, 1 do
			local tall = 0
			for column = 0, 1 do
				local field = card.fields[line * 2 + column + 1]
				field.caps:SetWidth(half)
				field.value:SetWidth(half)
				field.caps:ClearAllPoints()
				field.caps:SetPoint("TOPLEFT", card, "TOPLEFT", 12 + column * (half + 12), -(cy + fieldsH))
				field.value:ClearAllPoints()
				field.value:SetPoint("TOPLEFT", field.caps, "BOTTOMLEFT", 0, -3)
				tall = math.max(tall, U.Measure(field.caps, "GetStringHeight", 12) + 3 + U.Measure(field.value, "GetStringHeight", 14))
			end
			fieldsH = fieldsH + math.max(40, math.ceil(tall) + 10)
		end
		if card.fields[1].value:IsShown() then cy = cy + fieldsH + 4 end
		card.floor:ClearAllPoints()
		card.floor:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -cy)
		card.floor:SetWidth(cw)
		local floorH = card.floor:GetText() ~= "" and U.Measure(card.floor, "GetStringHeight", 12) + 10 or 0
		cy = cy + floorH
		local buttons = card.remind:IsShown() or card.prepare:IsShown()
		card.remind:ClearAllPoints()
		card.prepare:ClearAllPoints()
		-- (beside the main button: as tall as it)
		card.prepare:SetHeight(card.remind:IsShown() and card.remind:GetHeight() or card.prepareHeight)
		if card.remind:IsShown() then
			card.remind:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -cy)
			card.remind:SetWidth(half)
			card.prepare:SetPoint("LEFT", card.remind, "RIGHT", 12, 0)
			card.prepare:SetWidth(half)
		else
			card.prepare:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -cy)
			card.prepare:SetWidth(cw)
		end
		if buttons then cy = cy + (card.prepare:GetHeight() or 30) + 10 end
		card.merchantLine:ClearAllPoints()
		card.merchantLine:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -cy)
		card.merchantLine:SetWidth(cw)
		if card.merchantLine:IsShown() and card.merchantLine:GetText() ~= "" then cy = cy + U.Measure(card.merchantLine, "GetStringHeight", 12) + 4 end
		card:SetHeight(cy + 8)
		return cardTop + cy + 8
	end
	-- (a short window: the chart gives way first, then the word on the merchant leaves)
	local room = height - m
	card.merchantLine:Show()
	local bottom = Right(BAR_H)
	if bottom > room then bottom = Right(math.max(BAR_LEAST, BAR_H - math.ceil(bottom - room))) end
	if bottom > room then
		card.merchantLine:Hide()
		bottom = Right(BAR_LEAST)
	end
	sheet.note:ClearAllPoints()
	sheet.note:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -10)
	sheet.note:SetWidth(rightW)
	-- (a short window: the word on sure sales leaves, the plan's floor says the same)
	sheet.note:SetShown(bottom + 10 + U.Measure(sheet.note, "GetStringHeight", 24) <= room)
end

local function Create()
	window = Skin.Window({ name = "WandererAuctionItemSheet", title = L.SHEET_TITLE, settings = ns.WindowSettings(),
		point = { "CENTER", UIParent, "CENTER", 0, 20 }, save = "auctionItemSheetPos", key = "auctionItemSheet",
		width = 1100, height = 720, minWidth = 900, minHeight = 620, maxWidth = 1600, maxHeight = 1100,
		Build = Build, Layout = Layout })
end

-- The sheet of an item (a link or an id), opened or drawn again; the same item again: closed.
function ns.ShowItemSheet(link)
	if not (link and ns.On()) then return end
	if type(link) == "number" then
		local _, made = U.ItemInfo(link)
		link = made or ("item:" .. link)
	end
	if not window then Create() end
	if window:IsShown() and window.link == link then return window:Hide() end
	window.link = link
	if window:IsShown() then Fill(window) else window:Show() end
	Skin.Front(window)
end
function ns.ItemSheetWindow() return window end
-- (an option of the market changed)
function ns.RedrawItemSheet() if window and window:IsShown() then Fill(window) end end

-- The reminder --------------------------------------------------------------------------------------------------------
-- At the hour advised (its next coming: later today, else tomorrow), a notice; a click opens the sheet. Kept in the
-- character's saved data (Util.Reminders).

local reminders = U and U.Reminders and U.Reminders({
	store = function() return U.Sub(ns.Mine(), "reminders") end,
	-- (Auction switched off: they wait for it)
	on = function() return ns.On() end,
	tell = function(id, when)
		local name = U.LinkName(when.link) or (U.ItemLabel(id))
		W.Toast(L.REMIND_TITLE, L.REMIND_TEXT:format(name), { onClick = function() ns.ShowItemSheet(when.link or id) end, hint = L.REMIND_HINT, id = "auctionRemind" .. id })
	end,
})
-- The next time the clock shows this hour (now when it is this hour already).
local function NextHour(hour)
	local now = date("*t")
	local at = time({ year = now.year, month = now.month, day = now.day, hour = hour, min = 0, sec = 0 })
	if hour < now.hour then at = at + 24 * 3600 end
	return at
end
function ns.RemindSale(link, hour)
	local id = U.ItemID(link) or tonumber(link)
	if not (id and hour) then return end
	reminders:Set(id, { at = NextHour(hour), hour = hour, link = type(link) == "string" and link or nil })
	W.Print(L.REMIND_SET:format(U.LinkName(link) or (U.ItemLabel(id)), hour))
end
function ns.InitItemSheet()
	ns.DB().reminders = nil -- (once the whole account's: each one lived a day and a half at most)
	reminders:Watch()
	-- (the character not known yet this early: looked at again once it is)
	local login = CreateFrame("Frame")
	login:RegisterEvent("PLAYER_LOGIN")
	login:SetScript("OnEvent", function() reminders:Watch() end)
end
