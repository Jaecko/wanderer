local _, ns = ...
local L = ns.L

-- Good deals: the items you keep an eye on (added from Sell, where grey lines show what sells under a
-- merchant's price, or from Buy), searched one after the other. For each, what is for sale under what a
-- merchant gives: how many, what it costs, what a merchant gives back, the gain. A purchase is guarded twice:
-- only what lies under the merchant's price, and the game's final price checked against the one counted
-- before you are asked (higher by a copper: nothing bought, said why). What was bought that way is sold back
-- in one click at a merchant (those quantities only, never the rest of your bags). Putting it up again at the
-- auction house is shown as what it is, a bet: the usual price, the cut, what would remain.
--
-- Selling to a merchant has no market risk (his price is fixed and the game knows it); a purchase has no cut
-- (the auction house takes it from the seller). So the gain is the merchant's price less what you paid.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local AH = ns.AH

local STATUS = Enum and Enum.ItemCommodityStatus or { Item = 1, Commodity = 2 } -- (0: not known yet)
local DETAIL_LEAST = 340 -- the item chosen, at its narrowest
local DROP_HEIGHT = 40 -- the box an item is dropped on
local LOOK_WAIT = 5 -- seconds without an answer before the next item
local MAIL_KEEPS = 30 * 86400 -- how long the mailbox may still hold what was bought

-- Kept for this character -----------------------------------------------------------------------------------

-- The items watched: id -> { commodity (true, false, nil: not known yet), key (an item's own key) }.
function ns.Deals()
	local mine = ns.Mine()
	mine.deals = type(mine.deals) == "table" and mine.deals or {}
	return mine.deals
end

-- What was bought to be sold back to a merchant: id -> how many.
function ns.Resell()
	local mine = ns.Mine()
	mine.resell = type(mine.resell) == "table" and mine.resell or {}
	return mine.resell
end
-- A purchase comes by the mail: when it was made, and how many of the item you carried then (yours, never sold here).
local function Mailed()
	local mine = ns.Mine()
	mine.resellSince = type(mine.resellSince) == "table" and mine.resellSince or {}
	mine.resellOwn = type(mine.resellOwn) == "table" and mine.resellOwn or {}
	return mine.resellSince, mine.resellOwn
end
local function SetResell(id, count)
	local since, own = Mailed()
	ns.Resell()[id] = count > 0 and count or nil
	if count <= 0 then since[id], own[id] = nil, nil end
end

-- What a merchant gives for one (0: none buys it), by the item's id.
local function VendorOf(id)
	local _, link = U.ItemInfo(id)
	return ns.Vendor(link or ("item:" .. id))
end
ns.DealVendor = VendorOf

-- Whether an item is sold as a commodity: by its place (the one in hand), else by what the game says of its key; nil
-- while it does not know (its search's answer tells, Got).
local function Kind(id, location)
	local status = location and Clean(Safe(AH.GetItemCommodityStatus, location))
	if status == STATUS.Commodity then return true elseif status == STATUS.Item then return false end
	local key = Safe(AH.MakeItemKey, id)
	local info = key and Safe(AH.GetItemKeyInfo, key)
	local commodity = type(info) == "table" and Clean(info.isCommodity)
	if type(commodity) == "boolean" then return commodity end
	return nil
end

-- An item's key as the auction house wants it, kept as plain numbers.
local function PlainKey(key)
	if type(key) ~= "table" then return nil end
	return { itemID = Clean(key.itemID), itemLevel = Clean(key.itemLevel) or 0, itemSuffix = Clean(key.itemSuffix) or 0,
		battlePetSpeciesID = Clean(key.battlePetSpeciesID) or 0 }
end

-- Added (from Sell or Buy): an item a merchant buys, once. Said in the chat.
function ns.AddDeal(id, commodity, key)
	id = tonumber(id)
	if not id then return false end
	if VendorOf(id) <= 0 then
		W.Print(L.DEAL_NO_MERCHANT:format((U.ItemLabel(id))))
		return false
	end
	local deals = ns.Deals()
	if deals[id] then
		W.Print(L.DEAL_ALREADY:format((U.ItemLabel(id))))
		return false
	end
	deals[id] = { commodity = commodity, key = (not commodity) and PlainKey(key) or nil }
	W.Print(L.DEAL_ADDED:format((U.ItemLabel(id))))
	if ns.RefreshDeals then ns.RefreshDeals() end
	return true
end

function ns.RemoveDeal(id)
	if not ns.Deals()[id] then return end
	ns.Deals()[id] = nil
	W.Print(L.DEAL_REMOVED:format((U.ItemLabel(id))))
	if ns.RefreshDeals then ns.RefreshDeals() end
end

-- Reading the auction house ---------------------------------------------------------------------------------

-- What is for sale under the merchant's price, from the game's answer for one item:
-- { vendor, count, cost, gain, each (the dearest one taken), auctions (an item's, cheapest first) }.
-- A commodity's lines are read from the cheapest, until one costs as much as the merchant gives; yours left out.
function ns.ReadDeal(id, commodity, key)
	local vendor = VendorOf(id)
	local deal = { vendor = vendor, count = 0, cost = 0, gain = 0, each = 0, auctions = {} }
	if vendor <= 0 then return deal end
	if commodity then
		local count = Clean(Safe(AH.GetNumCommoditySearchResults, id)) or 0
		for index = 1, count do
			local result = Safe(AH.GetCommoditySearchResultInfo, id, index)
			if type(result) ~= "table" then break end
			local unit = Clean(result.unitPrice)
			if not unit or unit <= 0 or unit >= vendor then break end
			local quantity = (Clean(result.quantity) or 0) - (Clean(result.numOwnerItems) or 0)
			if quantity > 0 then
				deal.count = deal.count + quantity
				deal.cost = deal.cost + unit * quantity
				deal.each = math.max(deal.each, unit)
			end
		end
	elseif key then
		local count = Clean(Safe(AH.GetNumItemSearchResults, key)) or 0
		for index = 1, count do
			local result = Safe(AH.GetItemSearchResultInfo, key, index)
			if type(result) == "table" then
				local buyout, quantity = Clean(result.buyoutAmount), Clean(result.quantity) or 1
				local auction = Clean(result.auctionID)
				if buyout and buyout > 0 and quantity > 0 and auction and not Clean(result.containsOwnerItem)
					and buyout < vendor * quantity then
					deal.auctions[#deal.auctions + 1] = { id = auction, buyout = buyout, quantity = quantity }
					deal.count = deal.count + quantity
					deal.cost = deal.cost + buyout
					deal.each = math.max(deal.each, math.ceil(buyout / quantity))
				end
			end
		end
		table.sort(deal.auctions, function(a, b) return a.buyout / a.quantity < b.buyout / b.quantity end)
	end
	deal.gain = deal.count * vendor - deal.cost
	return deal
end

-- The page ------------------------------------------------------------------------------------------------------

local list, rows = nil, {}
local found = {} -- item id -> its deal (this visit), false: no answer
local queue, sent = {}, nil -- the items waiting for their search, the one asked ({ id, at })
local chosen -- the item id shown on the right
local detail = {}
local bidding -- an item's purchase under way: { id, count, cost, vendor, name }

local function Visible() return list ~= nil and list:IsVisible() end

local function Gather()
	rows = {}
	for id, deal in pairs(ns.Deals()) do
		local name, link, quality = U.ItemInfo(id)
		name = name or U.ItemName(id) or (U.ItemLabel(id))
		rows[#rows + 1] = { id = id, name = name, link = link, quality = quality or U.ItemQuality(id) or 1,
			icon = U.ItemIcon(id), commodity = deal.commodity, key = deal.key }
	end
	-- (what brings the most first, then by name)
	table.sort(rows, function(a, b)
		local ga, gb = found[a.id] and found[a.id].gain or -1, found[b.id] and found[b.id].gain or -1
		if ga ~= gb then return ga > gb end
		return a.name < b.name
	end)
end

-- Whether an item has its search coming: the one being asked, or one in the queue.
local function Pending(id)
	if sent and sent.id == id then return true end
	for _, q in ipairs(queue) do if q == id then return true end end
	return false
end

-- Where an item stands: a chip and its tone.
local function State(id)
	local deal = found[id]
	if sent and sent.id == id then return L.DEAL_LOOKING, "grey" end
	-- (no answer yet: "waiting" only when queued; nothing asked (auction house closed): a neutral dash)
	if deal == nil then return Pending(id) and L.DEAL_WAITING or "-", "grey" end
	if deal == false then return L.DEAL_NO_ANSWER, "grey" end
	if deal.gain > 0 then return L.DEAL_GAIN:format(U.Coins(deal.gain)), "green" end
	return L.DEAL_NOTHING, "grey"
end

local DrawDetail

local function Draw()
	if not Visible() then return end
	local offset = list:Clamp(#rows)
	for index, row in ipairs(list.rows) do
		local entry = rows[index + offset]
		local values, chip, tone
		if entry then
			local deal = found[entry.id]
			local some = deal and deal.count > 0
			values = {
				count = some and tostring(deal.count) or (deal and Skin.Colorize("0", "muted") or ""),
				cost = some and U.Coins(deal.cost) or "",
				merchant = U.Coins(VendorOf(entry.id)),
			}
			chip, tone = State(entry.id)
		end
		row:Fill(entry, entry ~= nil and entry.id == chosen, values, chip, tone)
	end
	list.empty:SetShown(#rows == 0)
	if DrawDetail then DrawDetail() end
end

-- The searches: one at a time, each when the auction house takes it.
local function Send(id)
	local deal = ns.Deals()[id]
	if not deal then return false end
	if deal.commodity == nil then deal.commodity = Kind(id) end
	local commodity = deal.commodity
	local key = commodity and Safe(AH.MakeItemKey, id) or deal.key or Safe(AH.MakeItemKey, id)
	if not key then return false end
	local order = Enum.AuctionHouseSortOrder
	Safe(AH.SendSearchQuery, key, { { sortOrder = order.Price, reverseSort = false } }, true)
	sent = { id = id, at = GetTime(), key = key, commodity = commodity }
	return true
end

local function Pump()
	if sent or not queue[1] or not ns.Ready() then return end
	local id = table.remove(queue, 1)
	if not Send(id) then
		found[id] = false
		return Pump()
	end
	Draw()
end

local function Got(id, commodity, key)
	-- (its kind, not known when it was asked: the answer tells it)
	local kept = ns.Deals()[id]
	if kept and kept.commodity == nil then kept.commodity = commodity end
	found[id] = ns.ReadDeal(id, commodity, key)
	sent = nil
	Gather()
	Draw()
	if ns.RefreshTabs then ns.RefreshTabs() end
	Pump()
end

-- Searched again: one item (after a purchase), or all of them.
local function Look(id)
	for index = #queue, 1, -1 do if queue[index] == id then table.remove(queue, index) end end
	found[id] = nil
	queue[#queue + 1] = id
	Pump()
	Draw()
end
local function LookAll()
	wipe(queue)
	for _, entry in ipairs(rows) do
		if not (sent and sent.id == entry.id) then
			found[entry.id] = nil
			queue[#queue + 1] = entry.id
		end
	end
	Pump()
	Draw()
end

-- Twice a second while shown: an answer never announced, or none at all (that item given up, the next one).
local watching = false
local function Watch()
	if not Visible() then
		watching = false
		return
	end
	if sent then
		local id, key, commodity = sent.id, sent.key, sent.commodity
		-- (its kind not known: the one that found something)
		local known = commodity ~= nil
		if commodity ~= false and Clean(Safe(AH.HasFullCommoditySearchResults, id))
			and (known or (Clean(Safe(AH.GetNumCommoditySearchResults, id)) or 0) > 0) then
			Got(id, true, key)
		elseif not commodity and Clean(Safe(AH.HasFullItemSearchResults, key))
			and (known or (Clean(Safe(AH.GetNumItemSearchResults, key)) or 0) > 0) then
			Got(id, false, key)
		elseif GetTime() - sent.at > LOOK_WAIT then
			found[id], sent = false, nil
			Draw()
		end
	end
	Pump()
	C_Timer.After(0.5, Watch)
end

-- Buying ---------------------------------------------------------------------------------------------------------

local function Entry(id)
	for _, entry in ipairs(rows) do if entry.id == id then return entry end end
end

-- The words of a purchase asked: how many, what for, what a merchant gives back, the gain.
local function Question(name, count, cost, vendor)
	return L.DEAL_CONFIRM:format(L.POST_WHAT:format(count, name), U.Coins(cost), U.Coins(vendor * count),
		U.Coins(vendor * count - cost))
end

local function Bought(purchase)
	local id, before = purchase.id, ns.Resell()[purchase.id] or 0
	local since, own = Mailed()
	if not since[id] then own[id] = math.max(0, U.ItemCount(id) - before) end
	since[id] = time()
	SetResell(id, before + purchase.count)
	W.Print(L.DEAL_BOUGHT:format(L.POST_WHAT:format(purchase.count, purchase.name), U.Coins(purchase.cost),
		U.Coins(purchase.vendor * purchase.count - purchase.cost)))
	Skin.Play("confirm")
end

local function Buy()
	local id = chosen
	local deal = id and found[id]
	local entry = id and Entry(id)
	if not (deal and entry and deal.gain > 0) or ns.BuyingLot() or bidding then return end
	local name = entry.link or entry.name
	-- (the game refused a purchase from here before: the item given as a link, bought in the game's window)
	if not ns.BuyDirect(entry.commodity) then return ns.BuyInGame(id, entry.link, entry.name) end
	local money = U.Money()
	if entry.commodity then
		if deal.cost > money then return W.Print(L.DEAL_NO_MONEY:format(U.Coins(deal.cost))) end
		local purchase = { id = id, count = deal.count, cost = deal.cost, vendor = deal.vendor, name = name }
		ns.Click(ns.BuyLot, { id = id, count = deal.count, name = name, link = entry.link,
			judge = function(total)
				-- (no price given, or no gain left: someone bought the cheapest meanwhile; nothing bought, said why)
				if total <= 0 or total >= purchase.vendor * purchase.count then
					return "drop", L.DEAL_PRICE_MOVED:format(U.Coins(purchase.cost), U.Coins(total))
				end
				-- Not dearer than the page said: bought at once, no question. Dearer (the gain still there): asked.
				if total <= purchase.cost then return "buy" end
				purchase.cost = total
				return "ask", Question(name, purchase.count, total, purchase.vendor)
			end,
			done = function(how)
				if how == "bought" then Bought(purchase) end
				if how == "bought" or how == "failed" then return Look(id) end
				Draw()
			end })
	else
		-- An item: its cheapest auction under the merchant's price, one per click (its price cannot move).
		local auction = deal.auctions[1]
		if not auction then return end
		if auction.buyout > money then return W.Print(L.DEAL_NO_MONEY:format(U.Coins(auction.buyout))) end
		if auction.buyout >= deal.vendor * auction.quantity then return end
		local purchase = { id = id, count = auction.quantity, cost = auction.buyout, vendor = deal.vendor, name = name }
		-- (its price and its gain are on the page: the click is the word, the call goes straight from it)
		ns.Click(function()
			if not ns.Purchase("PlaceBid", auction.id, auction.buyout) then
				return ns.BuyInGame(id, entry.link, entry.name)
			end
			bidding = purchase
			-- (no word from the game: let go, the item looked at again)
			C_Timer.After(10, function() if bidding == purchase then bidding = nil; Look(id) end end)
		end)
	end
end

-- The game's own error on the auction house: nothing left waiting for a purchase's word.
ns.Listen("AUCTION_HOUSE_SHOW_ERROR", function()
	if not bidding then return end
	local id = bidding.id
	bidding = nil
	W.Print(L.BUY_FAILED)
	Look(id)
end)
ns.Listen("ITEM_PURCHASED", function(itemID)
	-- (another item's purchase, from another page: not this one's word)
	itemID = Clean(itemID)
	if not bidding or (itemID ~= nil and itemID ~= bidding.id) then return end
	local purchase = bidding
	bidding = nil
	Bought(purchase)
	Look(purchase.id)
end)

ns.Listen("COMMODITY_SEARCH_RESULTS_UPDATED", function(id)
	if sent and sent.commodity ~= false and sent.id == id then Got(id, true) end
end)
ns.Listen("ITEM_SEARCH_RESULTS_UPDATED", function(key)
	if sent and sent.commodity ~= true and type(key) == "table" and key.itemID == sent.id then Got(sent.id, false, sent.key) end
end)
ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() if Visible() then Pump() end end)
ns.Listen("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
	if sent then
		table.insert(queue, 1, sent.id)
		sent = nil
	end
end)

-- The right side: the item chosen ----------------------------------------------------------------------------

function DrawDetail()
	if not detail.frame then return end
	local entry = chosen and Entry(chosen)
	detail.frame:SetShown(entry ~= nil)
	detail.pick:SetShown(entry == nil and #rows > 0)
	if not entry then return end
	local deal = found[entry.id]
	detail.icon:Set(entry.icon, entry.quality)
	detail.name:SetText(entry.name)
	Skin.Quality(detail.name, entry.quality)
	local vendor = VendorOf(entry.id)
	detail.merchant.value:SetText(U.Coins(vendor))
	local some = deal and deal.count > 0
	detail.count.value:SetText(some and tostring(deal.count) or (deal and "0" or "-"))
	detail.cost.value:SetText(some and U.Coins(deal.cost) or "-")
	detail.back.value:SetText(some and U.Coins(deal.count * vendor) or "-")
	detail.gain.value:SetText(some and U.Coins(deal.gain) or "-")
	-- Put up again at the auction house: a bet, said as such (the usual price, the cut, what would remain).
	local usual = ns.Market(entry.id)
	if some and usual and ns.Net(usual) > vendor then
		local remain = ns.Net(usual) * deal.count - deal.cost
		detail.bet:SetText(L.DEAL_BET:format(U.Coins(usual), ns.CutPercent(), U.Coins(math.max(remain, 0))))
	else
		detail.bet:SetText(some and L.DEAL_BET_NONE or "")
	end
	local why, waitingWords
	if Pending(entry.id) then
		why = L.DEAL_LOOKING_LONG
		waitingWords = L.LOADING_DEALS
	elseif deal == nil then
		why = "" -- (nothing asked yet: no loading state)
	elseif deal == false then
		why = L.DEAL_NO_ANSWER_LONG
	elseif not some then
		why = L.DEAL_NOTHING_LONG
	elseif entry.commodity then
		why = L.DEAL_WHY_COMMODITY:format(deal.count, U.Coins(deal.each))
	else
		why = L.DEAL_WHY_ITEM:format(#deal.auctions)
	end
	-- (the offers on their way: the words animated, never a verdict before the answer)
	if waitingWords then Skin.Waiting(detail.why, waitingWords) else Skin.Waiting(detail.why); detail.why:SetText(why) end
	detail.buy:SetEnabled(some and deal.gain > 0 and not ns.BuyingLot() and not bidding)
	detail.buy:SetText(not ns.BuyDirect(entry.commodity) and L.GEAR_BUY_IN_GAME or entry.commodity and L.DEAL_BUY_ALL or L.DEAL_BUY_ONE)
	detail.buy:Fit()
end

local function Choose(entry)
	chosen = entry and entry.id or nil
	Draw()
end

-- The beginner's word: the two ways to gain, and their risks.
local function Guide(owner) Skin.ShowHelp(owner, L.DEALS_GUIDE, "ANCHOR_BOTTOM", L.DEALS_GUIDE_TITLE) end

local function Build(page)
	local intro = Skin.Text(page, "GameTooltipText", "soft")
	intro:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -8)
	intro:SetPoint("RIGHT", page, "RIGHT", -320, 0)
	intro:SetHeight(32)
	intro:SetJustifyH("LEFT")
	intro:SetText(L.DEALS_INTRO)
	local search = Skin.Button(page, L.SEARCH_ALL, LookAll, "main", 140)
	search:SetPoint("TOPRIGHT")
	local guide = Skin.Button(page, L.DEALS_GUIDE_BUTTON, function(self)
		if Skin.HelpOwner() == self then return Skin.HideHelp(self) end
		Guide(self)
	end, nil, 120)
	guide:SetHeight(search:GetHeight())
	guide:SetPoint("RIGHT", search, "LEFT", -8, 0)
	guide:HookScript("OnHide", function(self) Skin.HideHelp(self) end)
	-- Adding one: an item of your bags dropped on this box (or on the list), or Shift+clicked anywhere while the
	-- page is shown.
	local drop = Skin.Panel(page)
	drop:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -44)
	drop:SetSize(600, DROP_HEIGHT)
	drop:EnableMouse(true)
	local plus = Skin.Glyph(drop, "plus", 16)
	plus:SetPoint("LEFT", drop, "LEFT", 14, 0)
	local dropWords = Skin.Text(drop, "GameTooltipTextSmall", "soft")
	dropWords:SetPoint("LEFT", plus, "RIGHT", 10, 0)
	dropWords:SetPoint("RIGHT", drop, "RIGHT", -14, 0)
	dropWords:SetJustifyH("LEFT")
	local function Take()
		if ns.CurrentPage() ~= "deals" or InCombatLockdown() then return end
		local kind, id = GetCursorInfo()
		if kind ~= "item" or not id then return end
		local cursor = rawget(_G, "C_Cursor")
		local location = cursor and cursor.GetCursorItem and Safe(cursor.GetCursorItem)
		local key = location and Safe(AH.GetItemKeyFromItem, location)
		local commodity = Kind(id, location)
		ClearCursor()
		ns.AddDeal(id, commodity, key)
	end
	drop:SetScript("OnReceiveDrag", Take)
	drop:SetScript("OnMouseUp", Take)
	local spec = {
		nameTitle = L.COL_ITEM, rowHeight = ns.ChipRowHeight(), width = 600, rows = 12, most = 60, nameLeast = 150, onClick = Choose, onDraw = Draw,
		-- (the merchant's price leaves first when the room is short, then the count; the cost takes the room spare)
		columns = {
			{ key = "count", title = L.DEAL_COL_COUNT, width = 80, drop = 1 },
			{ key = "cost", title = L.COL_COST, width = 100, grow = 1 },
			{ key = "merchant", title = L.MERCHANT, width = 80, drop = 2, grow = 1 },
		},
	}
	list = Skin.Table(page, spec)
	ns.CapChips(list, spec)
	list:SetPoint("TOPLEFT", drop, "BOTTOMLEFT", 0, -10)
	-- (the words for the hand in use, told again at each opening)
	local function Told()
		dropWords:SetText(U.PadWords(L, "DEALS_DROP"))
		list.empty:SetText(U.PadWords(L, "DEALS_EMPTY"))
	end
	Told()
	drop:HookScript("OnShow", Told)
	list:EachRow(function(row) row:HookScript("OnReceiveDrag", Take) end)
	list:EnableMouse(true)
	list:HookScript("OnReceiveDrag", Take)
	-- On the right: the item chosen.
	local frame = Skin.Panel(page)
	frame:SetPoint("TOPLEFT", list, "TOPRIGHT", ns.GAP, 0)
	frame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	detail.pick = Skin.Empty(frame, L.DEALS_PICK)
	local inner = CreateFrame("Frame", nil, frame)
	inner:SetPoint("TOPLEFT", 14, -14)
	inner:SetPoint("BOTTOMRIGHT", -14, 14)
	detail.frame = inner
	detail.icon = Skin.Icon(inner, 40)
	detail.icon:SetPoint("TOPLEFT")
	detail.name = W.Skin.CreateText(inner, "GameFontNormalLarge")
	detail.name:SetPoint("TOPLEFT", detail.icon, "TOPRIGHT", 10, -2)
	detail.name:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
	detail.name:SetJustifyH("LEFT")
	detail.why = Skin.Text(inner, "GameTooltipTextSmall", "muted")
	detail.why:SetPoint("TOPLEFT", detail.icon, "BOTTOMLEFT", 0, -10)
	detail.why:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
	detail.why:SetJustifyH("LEFT")
	local caps = Skin.Caps(inner, L.DEAL_TO_MERCHANT, "kicker")
	caps:SetPoint("TOPLEFT", detail.why, "BOTTOMLEFT", 0, -16)
	local function Line(anchor, label, big)
		local line = Skin.SummaryLine(inner, anchor, label, big)
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -8)
		line:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
		return line
	end
	detail.merchant = Line(caps, L.DEAL_MERCHANT_EACH)
	detail.count = Line(detail.merchant, L.DEAL_UNDER)
	detail.cost = Line(detail.count, L.DEAL_COST)
	detail.back = Line(detail.cost, L.DEAL_BACK)
	detail.gain = Line(detail.back, L.DEAL_GAIN_LINE, true)
	local betCaps = Skin.Caps(inner, L.DEAL_TO_AUCTION, "kicker")
	betCaps:SetPoint("TOPLEFT", detail.gain, "BOTTOMLEFT", 0, -18)
	detail.bet = Skin.Text(inner, "GameTooltipTextSmall", "soft")
	detail.bet:SetPoint("TOPLEFT", betCaps, "BOTTOMLEFT", 0, -6)
	detail.bet:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
	detail.bet:SetJustifyH("LEFT")
	detail.buy = Skin.Button(inner, L.DEAL_BUY_ALL, Buy, "main", 170)
	detail.buy:SetPoint("BOTTOMRIGHT")
	-- (the game refused a purchase once, or it is tried again: the button's words)
	table.insert(ns.buyModeHooks, DrawDetail)
	local remove = Skin.Button(inner, L.DEAL_REMOVE, function() if chosen then ns.RemoveDeal(chosen) end end, nil, 110)
	remove:SetHeight(detail.buy:GetHeight())
	remove:SetPoint("BOTTOMLEFT")
	-- (the list takes a little more than half, the item chosen what is left, never less than it needs)
	function page:Fit(height, width)
		local wide = math.max(300, math.min(math.floor(width * 0.58), width - ns.GAP - DETAIL_LEAST))
		drop:SetWidth(wide)
		list:Resize(wide, height - 44 - DROP_HEIGHT - 10)
	end
	DrawDetail()
end

local function Shown()
	list.offset = 0
	Gather()
	Draw()
	if not watching then
		watching = true
		C_Timer.After(0.5, Watch)
	end
	-- (searched by itself the first time it is shown at this visit)
	local any = false
	for _ in pairs(found) do any = true end
	if not any and rows[1] then LookAll() end
end

local function Closed()
	found, queue, sent, chosen = {}, {}, nil, nil
	bidding = nil
end

-- (how many items bring a gain now)
local function Badge()
	local count = 0
	for _, deal in pairs(found) do if deal and deal.gain > 0 then count = count + 1 end end
	return count > 0 and count or nil
end

ns.AddPage("deals", L.DEALS, Build, Shown, Closed, Badge, "green")
ns.PageHelp("deals", L.HELP_DEALS, L.HELP_DEALS_PAD)

function ns.RefreshDeals()
	-- (one taken off, from here or elsewhere: its search and its gain forgotten with it, the tab's count too)
	local deals = ns.Deals()
	if chosen and not deals[chosen] then chosen = nil end
	for id in pairs(found) do if not deals[id] then found[id] = nil end end
	for index = #queue, 1, -1 do if not deals[queue[index]] then table.remove(queue, index) end end
	if Visible() then
		Gather()
		for id in pairs(ns.Deals()) do
			if found[id] == nil and not Pending(id) then queue[#queue + 1] = id end
		end
		Pump()
		Draw()
	end
	if ns.RefreshTabs then ns.RefreshTabs() end
end

-- (an item name arriving: read again once, and only for an item of this list)
local regatherSoon = U.Debounce(0.2, function() if Visible() then Gather(); Draw() end end)
ns.Listen("GET_ITEM_INFO_RECEIVED", function(itemID)
	if Visible() and (itemID == nil or ns.Deals()[itemID]) then regatherSoon() end
end)

-- A Shift+click on an item (your bags, a link) while this page is shown: added.
ns.OnShiftItem(function(link)
	local id = Visible() and U.ItemID(link)
	if not id then return false end
	ns.AddDeal(id, Kind(id))
	return true
end)

-- At a merchant: what was bought to be sold back, in one click ---------------------------------------------------

local function Queue()
	local since, own = Mailed()
	local lots, gain, left = {}, 0, 0
	for id, count in pairs(ns.Resell()) do
		local carried = U.ItemCount(id)
		if since[id] and time() - since[id] < MAIL_KEEPS then
			-- (some of it may still be in the mailbox: kept; only what came on top of yours is offered)
			own[id] = math.min(own[id] or 0, carried)
			count = math.min(count, carried - own[id])
		elseif carried < count then
			-- (what you no longer carry: forgotten)
			count = carried
			SetResell(id, count)
		end
		if count > 0 then
			local remaining = count
			U.EachBagItem(function(bag, slot, info)
				if Clean(info.itemID) ~= id or Clean(info.isLocked) or Clean(info.hasNoValue) then return end
				local stack = Clean(info.stackCount) or 1
				-- (a stack holding more than was bought: yours too, left alone)
				if stack <= remaining then
					lots[#lots + 1] = { bag = bag, slot = slot, id = id, count = stack }
					remaining = remaining - stack
					gain = gain + VendorOf(id) * stack
				end
			end)
			left = left + remaining
		end
	end
	return lots, gain, left
end
ns.ResellLots = Queue -- (tests)

local button, refreshSoon
local function RefreshButton()
	if not button then return end
	local here = ns.On() and MerchantFrame and MerchantFrame:IsShown()
	-- (your junk being sold: one sale at a time, or the merchant refuses some; offered right after)
	local busy = here and W.IsSellingJunk()
	button:SetShown(here and not busy and Queue()[1] ~= nil or false)
	if busy then refreshSoon() end
end
refreshSoon = U.Debounce(0.5, RefreshButton)

-- Sold by Wanderer's own sale, one stack at a time, each checked again before it goes; the words are ours.
local SALE = {
	each = function(lot, stack) SetResell(lot.id, (ns.Resell()[lot.id] or 0) - stack) end,
	done = function(count, gain)
		if count > 0 then W.Print(L.DEAL_SOLD:format(count, U.Coins(gain))) end
		RefreshButton()
	end,
}
local function SellBack()
	if W.IsSellingJunk() then return RefreshButton() end
	local lots, _, left = Queue()
	if not lots[1] then return end
	-- (a merchant who buys nothing, or his buyback tab open: nothing taken, said by Wanderer)
	if not W.SellItems(lots, SALE) then return end
	if left > 0 then W.Print(L.DEAL_SOLD_LEFT:format(left)) end
	button:Hide()
end

ns.AtStart(function()
	if not MerchantFrame then return end
	button = Skin.Button(MerchantFrame, L.DEAL_SELL_BACK, SellBack, "main", 200)
	button.padOutside = true
	local function Place()
		local host = ns.MerchantHost()
		if not host then return end
		button:SetParent(host)
		button:ClearAllPoints()
		button:SetPoint("BOTTOMLEFT", host, "TOPLEFT", 0, 4)
	end
	Place()
	ns.FollowMerchant(Place)
	button:Hide()
	Skin.Tooltip(button, function()
		local lots, gain = Queue()
		local count = 0
		for _, lot in ipairs(lots) do count = count + lot.count end
		return L.DEAL_SELL_BACK_DESC:format(count, U.Coins(gain))
	end, "ANCHOR_TOP")
	local events = CreateFrame("Frame")
	events:SetScript("OnEvent", function(_, event)
		if event == "MERCHANT_CLOSED" then
			button:Hide()
		else
			RefreshButton()
		end
	end)
	pcall(events.RegisterEvent, events, "MERCHANT_SHOW")
	pcall(events.RegisterEvent, events, "MERCHANT_CLOSED")
	pcall(events.RegisterEvent, events, "BAG_UPDATE_DELAYED")
end)

-- (tests: the item chosen, its deal read, a purchase asked)
ns.DealChoose = function(id) chosen = id; Draw() end
ns.DealFound = function(id) return found[id] end
ns.DealBuy = function() Buy() end
