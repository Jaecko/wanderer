local _, ns = ...
local L = ns.L

-- The first page: what to do now. Three cards at most (what your bags would sell better here than at a merchant,
-- what came back unsold and is still worth another try, a good price on what you watch or buy), then your
-- auctions under way and your last seven days. Only what the module already knows: nothing is asked of the
-- auction house here, and nothing is sold or bought without your click on the other pages' own buttons.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Clean = U and U.Clean

local DAY, WEEK = 86400, 7 * 86400
local RECENT = 2 * DAY -- a price older than this says nothing (as in Gold.lua)
local UNDER = 20 -- percent under its usual price: a good buy on your list
local CARD_LEAST = 250 -- (narrower, the cards one under the other)
local ROWS = 4 -- auctions shown; the others are on "My auctions"
local BETWEEN = 10

local page, area, story, buttons = nil, nil, nil, {}
local Draw

local redraw = U and U.Debounce(0.2, function() Draw() end)
ns.DrawHome = function() if redraw then redraw() end end

local function Name(id, link)
	return U.ItemInfo(link or id) or U.LinkName(link) or (U.ItemLabel(id, redraw))
end
local function IconSign(icon)
	if not icon then return Skin.GlyphSign("dot", "gold") end
	return function(texture) texture:SetTexture(icon) end
end

-- What came back -----------------------------------------------------------------------------------------------

-- Came back unsold, still yours, and worth another try: a recent price (never above the usual one) that beats the
-- merchant once the deposits are counted. { id, link, n, price, inBags }, the one that brings the most first; the
-- ids of those in your bags.
local function Returned()
	local bags = {}
	U.EachBagItem(function(_, _, info)
		local link = Clean(info.hyperlink)
		local key = ns.ItemKey(link) or Clean(info.itemID)
		if key then bags[key] = link or true end
	end)
	local list, ids = {}, {}
	ns.EachBack(function(key, kept, copies, times)
		local id = tonumber(tostring(key):match("^%d+"))
		local link = type(bags[key]) == "string" and bags[key] or kept or ("item:" .. id)
		local price, age = ns.FreshPrice(key)
		local vendor = ns.Vendor(link)
		if not price or age > RECENT or vendor <= 0 then return end
		price = math.min(price, ns.Market(key) or price)
		local margin, left = ns.Verdict(vendor, price, ns.DepositFor(link) or 0)
		if margin <= 0 or left and times >= left then return end
		list[#list + 1] = { id = id, link = link, n = copies, price = price, inBags = bags[key] ~= nil, rank = margin * copies }
		if bags[key] then ids[id] = true end
	end)
	table.sort(list, function(a, b)
		if a.inBags ~= b.inBags then return a.inBags end
		return a.rank > b.rank
	end)
	return list, ids
end

-- A good price -------------------------------------------------------------------------------------------------

-- What you watch, under a merchant; what your list still lacks, under your highest price or well under usual.
-- Nothing searched: this visit's searches, else a price of the day. The best one first, and how many there are.
local function Bargains()
	local list = {}
	for id in pairs(ns.Deals()) do
		local found, vendor = ns.DealFound(id), ns.DealVendor(id)
		local price, age
		if found then
			if found.gain > 0 then list[#list + 1] = { id = id, deal = true, price = found.each, vendor = vendor, rank = found.gain } end
		elseif found == nil then
			price, age = ns.FreshPrice(id)
			if price and age <= DAY and price < vendor then
				list[#list + 1] = { id = id, deal = true, price = price, age = age, vendor = vendor, rank = vendor - price }
			end
		end
	end
	for id, wanted in pairs(ns.Shopping()) do
		local price, age = ns.FreshPrice(id)
		if price and age <= DAY and ns.Lacking(id) > 0 and not (ns.MerchantPrice and ns.MerchantPrice(id)) then
			local market = ns.MarketItem(id)
			local usual = ns.Market(id, true) or market and market.average
			local under = usual and usual > price and math.floor((1 - price / usual) * 100) or 0
			local max = wanted.max
			if max and price <= max or not max and under >= UNDER then
				list[#list + 1] = { id = id, price = price, age = age, under = under >= UNDER and under or nil,
					rank = (under >= UNDER and usual - price or max - price) * ns.Lacking(id) }
			end
		end
	end
	table.sort(list, function(a, b)
		if a.rank ~= b.rank then return a.rank > b.rank end
		return a.id < b.id
	end)
	return list[1], #list
end

-- The cards ----------------------------------------------------------------------------------------------------

local function Card(caption, name, where, icon, words, run)
	return { caption = caption, name = name, where = where, sign = IconSign(icon), run = run, buttons = words and { { words, run } } or nil }
end

local function Cards()
	local cards = {}
	local back, ids = Returned()
	local sell = {}
	for _, offer in ipairs(ns.Gold.InBags()) do
		-- (said by its own card when it came back)
		if not ids[offer.id] then sell[#sell + 1] = offer end
	end
	local best = sell[1]
	if best then
		local link = best.link or select(2, U.ItemInfo(best.id)) or best.id
		cards[#cards + 1] = Card(L.HOME_BAGS, U.Plural(#sell, L.HOME_BAGS_ONE, L.HOME_BAGS_MANY),
			L.HOME_BAGS_BEST:format(Name(best.id, best.link), U.Coins(best.gain)), U.ItemIcon(best.id), L.HOME_BAGS_GO,
			function() ns.PrepareSale(link) end)
	end
	local again = back[1]
	if again then
		local run = again.inBags and function() ns.PrepareSale(again.link) end or nil
		cards[#cards + 1] = Card(L.FOLLOW, U.Plural(#back, L.HOME_BACK_ONE, L.HOME_BACK_MANY),
			L.HOME_BACK_WHY:format(Name(again.id, again.link)) .. (again.inBags and "" or " " .. L.HOME_BACK_MAIL), U.ItemIcon(again.id),
			run and L.HOME_BACK_GO, run)
	end
	local deal, count = Bargains()
	if deal then
		local price = U.Coins(deal.price)
		if deal.age and deal.age > 3600 then price = L.NEXT_PRICE:format(price, ns.Age(deal.age)) end
		local name = Name(deal.id)
		local words = deal.deal and L.HOME_UNDER_MERCHANT:format(name, price, U.Coins(deal.vendor))
			or deal.under and L.HOME_UNDER_USUAL:format(name, price, deal.under)
			or L.HOME_UNDER_MAX:format(name, price)
		if count > 1 then words = words .. " " .. U.Plural(count - 1, L.HOME_MORE_ONE, L.HOME_MORE_MANY) end
		cards[#cards + 1] = Card(deal.deal and L.HOME_WATCHED or L.SHOPPING, deal.deal and L.HOME_DEAL or L.HOME_DEAL_LIST, words,
			U.ItemIcon(deal.id), L.HOME_SEE, function()
				if not deal.deal then return ns.Open("shopping") end
				ns.Open("deals")
				ns.DealChoose(deal.id)
			end)
	end
	-- The first in gold, the others quiet.
	for index, card in ipairs(cards) do
		card.bright = index == 1
		if index > 1 and card.buttons then card.buttons[1].quiet = true end
	end
	return cards
end

-- Side by side, as tall as the tallest; one under the other when the room is short.
local function LayCards(cards)
	local x, wide, top = story.x, story.wide, story.y
	local side = #cards > 1 and (wide - BETWEEN * (#cards - 1)) / #cards >= CARD_LEAST * math.max(1, Skin.TextScale())
	local each = side and math.floor((wide - BETWEEN * (#cards - 1)) / #cards) or wide
	local made, low = {}, top
	for index, spec in ipairs(cards) do
		if side then story.x, story.wide, story.y = x + (index - 1) * (each + BETWEEN), each, top end
		made[index] = story:Now(spec)
		low = math.max(low, story.y)
	end
	if side then
		for _, card in ipairs(made) do card:SetHeight(low - top - 10) end
	end
	story.x, story.wide, story.y = x, wide, low
end

-- The two panels -----------------------------------------------------------------------------------------------

-- A button in a panel, under what is written there.
local function PanelButton(key, words, run, tip)
	local button = buttons[key]
	if not button then
		button = Skin.SmallButton(area.canvas, words, function(self) self.run() end, tip)
		buttons[key] = button
	end
	button.run = run
	button:SetText(words)
	button:Fit()
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", story.x, -(story.y + 8))
	button:Show()
	story.y = story.y + 8 + button:GetHeight()
end

local STANDS = { under = { 1, "warn", "up" }, cheapest = { 2, "good", "dot" }, unknown = { 3, "muted", "dot" }, sold = { 4, "good", "check" } }

local function Follow() ns.Open("follow") end

local function Route()
	local sales, waiting = ns.Sales()
	if not sales then
		story:Words(waiting and L.LOADING_FOLLOW or L.HOME_UNREAD, "GameTooltipText", "soft", 2, waiting)
	elseif not sales[1] then
		story:Words(L.FOLLOW_EMPTY, "GameTooltipText", "soft", 2)
	else
		local rows = {}
		for index, entry in ipairs(sales) do
			local stand, lowest = ns.SaleStand(entry)
			rows[#rows + 1] = { entry = entry, stand = stand, lowest = lowest, order = STANDS[stand][1], index = index }
		end
		table.sort(rows, function(a, b)
			if a.order ~= b.order then return a.order < b.order end
			return a.index < b.index
		end)
		for index = 1, math.min(#rows, ROWS) do
			local row = rows[index]
			local entry, look = row.entry, STANDS[row.stand]
			local where = row.stand == "under" and L.CHIP_UNDERCUT:format(U.Coins(row.lowest))
				or row.stand == "cheapest" and L.CHIP_CHEAPEST or row.stand == "sold" and L.CHIP_SOLD or L.CHIP_NOT_TODAY
			local left = row.stand ~= "sold" and ns.TimeLeft(entry.timeLeft) or ""
			if left ~= "" then where = where .. U.SEPARATOR .. left end
			local price = entry.buyout or entry.bidAmount
			story:Line({ icon = entry.icon, quality = entry.quality, item = entry.link, rule = index > 1,
				name = L.POST_WHAT:format(entry.quantity or 1, entry.name ~= "" and entry.name or Name(entry.id, entry.link)),
				where = where, whereRole = look[2] ~= "muted" and look[2] or "soft",
				state = price and price > 0 and U.Coins(price) or nil, stateRole = "text", run = Follow })
		end
		if #rows > ROWS then
			story:Words(U.Plural(#rows - ROWS, L.HOME_MORE_ONE, L.HOME_MORE_MANY), "GameTooltipTextSmall", "muted", 4)
		end
	end
	PanelButton("follow", L.FOLLOW, Follow)
end

local function Week()
	local week = ns.Week(time() - WEEK)
	if week.sold == 0 and week.posted == 0 and week.lost == 0 then
		story:Words(L.HOME_WEEK_EMPTY, "GameTooltipText", "soft", 2)
	else
		local gained = week.earned - week.lost
		story:Words((gained < 0 and "- " or "") .. U.Coins(math.abs(gained)), "GameFontNormalHuge", gained < 0 and "bad" or "good", 2)
		story:Words(L.HOME_EARNED, "GameTooltipTextSmall", "soft", 2)
		-- (sold from before the week: no "of" then)
		local of = week.sold <= week.posted and week.posted > 0
		story:Words(of and L.HOME_SOLD_OF:format(week.sold, week.posted) or tostring(week.sold), "GameFontNormalHuge", "text", 10)
		story:Words(L.HOME_SOLD, "GameTooltipTextSmall", "soft", 2)
		if week.best then
			story:Words(L.HOME_BEST:format(week.best.link or Name(week.best.id)), "GameTooltipText", "text", 10)
		end
	end
	PanelButton("ledger", L.LEDGER_BUTTON, function() ns.LedgerReport() end, L.LEDGER_BUTTON_DESC)
end

-- The page -----------------------------------------------------------------------------------------------------

function Draw()
	if not (area and area:IsVisible()) then return end
	for _, button in pairs(buttons) do button:Hide() end
	story:Begin()
	story:Words(L.HOME_ASK, "GameFontNormalHuge", "gold")
	local cards = Cards()
	if cards[1] then
		LayCards(cards)
	else
		story:Now({ caption = L.TODAY, name = L.HOME_NOTHING, where = ns.Gold.HasPrices() and L.HOME_NOTHING_WHY or L.HOME_NO_PRICE,
			sign = Skin.GlyphSign("check", "good"), buttons = { { L.SELL, function() ns.Open("sell") end } } })
	end
	story:Columns({
		{ title = L.HOME_ROUTE, draw = Route },
		{ title = L.HOME_WEEK, draw = Week },
	}, 300)
	story:End()
end

local function Build(frame)
	page = frame
	area = Skin.Scroller(page, { inside = true })
	area:SetPoint("TOPLEFT")
	story = Skin.Story(area)
	ns.homeStory, ns.homeButtons = story, buttons -- (tests)
	function page:Fit(height, width)
		area:SetSize(width, height)
		Draw()
	end
	page:HookScript("OnHide", function() story:Rest() end)
end

local function Shown()
	area.scroll = 0
	-- (the page not yet sized at the window's first showing: its Fit draws it then)
	Draw()
end

local function Closed()
	if story then story:Rest() end
end

ns.AddPage("home", L.TODAY, Build, Shown, Closed)
ns.PageHelp("home", L.HELP_HOME)

-- (what the page tells changes: drawn again, once for a burst, only while shown)
local function Soon() if area and area:IsVisible() then redraw() end end
ns.Listen("OWNED_AUCTIONS_UPDATED", Soon)
ns.Listen("BAG_UPDATE_DELAYED", Soon)
ns.Listen("GET_ITEM_INFO_RECEIVED", Soon)
ns.Listen("ITEM_KEY_ITEM_INFO_RECEIVED", Soon)
