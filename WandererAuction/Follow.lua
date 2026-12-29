local _, ns = ...
local L = ns.L

-- What you follow: your auctions and your bids, in one table. Each says
-- where it stands in a chip (cheaper elsewhere, the cheapest, sold and on its
-- way by mail; outbid, the best offer) and offers what to do in one button
-- (cancel, its cost asked first; bid again at the least possible; buy it
-- out). A row of filters: all, those to look at, those sold, your bids. The
-- tab says how many wait for you. A canceled auction goes back by mail (the
-- game's rule): to sell it again, take it from your mailbox.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local AH = ns.AH

local SOLD = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1

local list, rows = nil, {}
local sales, bids = {}, {}
local filter = "all"
local detail = {}
local canceling -- the name of the auction being canceled, for its message
local waiting = {} -- queries asked while the auction house was busy: owned, bids, look
local looking = false -- their prices looked up, the answer not come yet
local asked = {} -- your auctions, your bids: asked (or waiting for the auction house), the answer not come yet
local ANSWER_WAIT = 15 -- seconds: a word that never comes must not leave the list on its loading screen
local Draw -- (below)
local read = false -- your auctions answered this visit

local Ready = ns.Ready

local function Asked(kind)
	asked[kind] = true
	C_Timer.After(ANSWER_WAIT, function()
		if asked[kind] and not waiting[kind] then asked[kind] = nil; Draw(); if ns.DrawHome then ns.DrawHome() end end
	end)
end

local function QueryOwned()
	Asked("owned")
	waiting.owned = not Ready()
	if waiting.owned then return end
	Safe(AH.QueryOwnedAuctions, { { sortOrder = Enum.AuctionHouseSortOrder.Name, reverseSort = false } })
end

local function QueryBids()
	Asked("bids")
	waiting.bids = not Ready()
	if waiting.bids then return end
	Safe(AH.QueryBids, { { sortOrder = Enum.AuctionHouseSortOrder.TimeRemaining, reverseSort = false } }, {})
end

-- Your price for one: the buyout read as the whole auction's, divided by how many it holds. (Not verified on
-- Forever for a commodity, which the retail game may give for one already: "/wauction debug" writes the owned
-- auctions as the game gives them; this is the one place to change then.)
local function Each(entry)
	if not entry.buyout then return nil end
	return math.floor(entry.buyout / math.max(1, entry.quantity or 1))
end

-- The lowest price of the last hour, else nil: older, it may have changed, nothing is judged on it. An item with a
-- suffix: its own variant's only ("of the Owl" says nothing of "of the Bear").
local FRESH = 3600
local function Fresh(entry)
	local price, age = ns.Price(type(entry.key) == "table" and ns.VariantKey(entry.key) or entry.id)
	if price and age <= FRESH then return price end
	return nil
end

-- A lower price seen within the hour than yours (each): that price, else nil.
local function Undercut(entry)
	if entry.sold then return nil end
	local lowest, mine = Fresh(entry), Each(entry)
	return lowest ~= nil and mine ~= nil and lowest < mine and lowest or nil
end

-- What waits for you: auctions cheaper elsewhere, bids outbid.
local function ToReview(entry)
	if entry.bid then return entry.outbid end
	return Undercut(entry) ~= nil
end

local function Count()
	local all, review, sold, bidCount = 0, 0, 0, 0
	for _, entry in ipairs(sales) do
		all = all + 1
		if entry.sold then sold = sold + 1 elseif ToReview(entry) then review = review + 1 end
	end
	for _, entry in ipairs(bids) do
		all, bidCount = all + 1, bidCount + 1
		if ToReview(entry) then review = review + 1 end
	end
	return all, review, sold, bidCount
end

-- The actions ------------------------------------------------------------------------------------------

local takeBack = { on = false, aside = {}, done = 0 } -- (the queue card, below)

-- The game will not cancel it from Wanderer: nothing left waiting, said with the item's link, the game's own
-- window shown, where the player cancels it (its Auctions tab).
local function CancelInGame(name)
	canceling, takeBack.at = nil, nil
	ns.DoInGame(L.CANCEL_GAME:format(name))
end

-- The cancel sent, in the player's click. The game's word (AUCTION_CANCELED) lets it go; never waited for forever.
local CANCEL_WAIT = 15 -- seconds
local cancelingAt = 0
local function SendCancel(entry)
	local name = entry.link or entry.name
	local ran, refused = ns.Call("CancelAuction", entry.auctionID)
	canceling, cancelingAt = name, GetTime()
	if refused or not ran then
		CancelInGame(name)
		return false
	end
	C_Timer.After(CANCEL_WAIT + 0.1, function()
		if canceling == name and GetTime() - cancelingAt > CANCEL_WAIT then canceling = nil end
	end)
	return true
end

local function Cancel(entry)
	-- (the game refused a cancel from here this session: straight to its window)
	if ns.Restricted("cancel") then return CancelInGame(entry.link or entry.name) end
	local cost = Clean(Safe(AH.GetCancelCost, entry.auctionID)) or 0
	ns.AskClick(L.CONFIRM_CANCEL:format(entry.link or entry.name, U.Coins(cost)), function() SendCancel(entry) end)
end

ns.FollowCancel = function(entry) return Cancel(entry) end -- (tests)

-- Taking back what is cheaper elsewhere, in a queue card (as selling everything): one cancel per click, its
-- deposit said first. Only an auction worth it is offered: reposted at the cheapest price now, it would bring
-- more than a merchant gives by more than the deposit lost. Never by itself.
local CARD_WIDTH = 380 -- (narrower in a narrow window: Fit)
local cardWidth = CARD_WIDTH

-- What taking it back costs and brings: { lowest, cost, gain }, or nil when not worth it.
local function Worth(entry)
	local lowest = Undercut(entry)
	if not lowest or entry.bid or not Clean(Safe(AH.CanCancelAuction, entry.auctionID)) then return nil end
	local cost = Clean(Safe(AH.GetCancelCost, entry.auctionID)) or 0
	local gain = (ns.Net(lowest) - ns.Vendor(entry.link)) * (entry.quantity or 1)
	if gain <= cost then return nil end
	return { lowest = lowest, cost = cost, gain = gain }
end

-- The auctions to take back, in the table's order: { entry, lowest, cost, gain }.
local function TakeBackItems()
	local items = {}
	for _, entry in ipairs(sales) do
		local worth = not takeBack.aside[entry.auctionID] and Worth(entry)
		if worth then
			worth.entry = entry
			items[#items + 1] = worth
		end
	end
	return items
end
ns.TakeBackItems = TakeBackItems -- (tests)

-- (a cancel under way: the next waits for its answer; unanswered, a moment at most)
local function CancelWaiting() return takeBack.at ~= nil and GetTime() - takeBack.at < 10 end

-- The card as tall as its words (larger ones, a long line on two), never under its usual size.
local function FitTakeBack(card)
	local function Tall(text, least) return U.Measure(text, "GetStringHeight", least) end
	local words = 1 + Tall(card.name, 14) + 4 + Tall(card.cost, 12) + 3 + Tall(card.gain, 12)
	card.next:SetHeight(math.max(76, Tall(card.nextCaps, 12) + 6 + math.max(40, words)))
	card:SetHeight(math.max(270, 16 + Tall(card.caps, 12) + 6 + Tall(card.summary, 14) + 16 + card.next:GetHeight() + 12 + 3
		+ 14 + card.cancel:GetHeight() + 12 + card.skip:GetHeight() + 16))
end

local TakeBack, UpdateTakeBack -- (below)
-- (the auction house busy: looked at again a moment later, the button given back once it is free)
local recheckSoon = U.Debounce(0.5, function() UpdateTakeBack() end)
function UpdateTakeBack()
	local card = detail.takeBack
	if not card then return end
	local items = TakeBackItems()
	detail.takeBackButton:SetLabel(L.TAKE_BACK_COUNT:format(#items))
	detail.takeBackButton:SetEnabled(#items > 0 or takeBack.on)
	if not takeBack.on then return end
	local cost = 0
	for _, item in ipairs(items) do cost = cost + item.cost end
	card.summary:SetText(L.TAKE_BACK_SUMMARY:format(#items, U.Coins(cost)))
	local first, total = items[1], takeBack.done + #items
	-- (the one shown is the one a click cancels: never another, its cost unsaid, should the list change meanwhile)
	takeBack.shown = first and first.entry.auctionID or nil
	card.next:SetShown(first ~= nil)
	card.skip:SetEnabled(first ~= nil)
	card.progress:SetText(total > 0 and L.QUEUE_DONE:format(takeBack.done, total) or "")
	card.bar:Set(total > 0 and takeBack.done / total or 0)
	if first then
		local entry = first.entry
		card.icon:Set(entry.icon, entry.quality)
		card.name:SetText(L.POST_WHAT:format(entry.quantity or 1, entry.name or ""))
		Skin.Quality(card.name, entry.quality)
		card.cost:SetText(L.TAKE_BACK_COST:format(U.Coins(first.cost), U.Coins(first.lowest)))
		card.gain:SetText(L.TAKE_BACK_GAIN:format(U.Coins(first.gain)))
		card.cancel:SetText(L.TAKE_BACK_CANCEL:format(takeBack.done + 1, total))
	else
		card.cancel:SetText(takeBack.done > 0 and L.TAKE_BACK_FINISHED:format(takeBack.done) or L.TAKE_BACK_NONE)
	end
	FitTakeBack(card)
	-- (busy a moment after each cancel, your auctions read anew: a cancel sent then would be dropped unsaid)
	local ready = Ready()
	card.cancel:SetEnabled(first ~= nil and not CancelWaiting() and ready)
	if first and not ready then recheckSoon() end
end

-- The next one canceled: one per click, never while the last waits for its answer nor the auction house busy.
local function CancelNext()
	if not takeBack.on or CancelWaiting() or Skin.Asking() then return end
	if not Ready() then return UpdateTakeBack() end
	local item = TakeBackItems()[1]
	if not item then return end
	if item.entry.auctionID ~= takeBack.shown then return UpdateTakeBack() end
	if ns.Restricted("cancel") then return CancelInGame(item.entry.link or item.entry.name) end
	-- (the cancel first, in the click: nothing drawn before it)
	local sent
	ns.Click(function() sent = SendCancel(item.entry) end)
	if not sent then return UpdateTakeBack() end
	takeBack.at = GetTime()
	takeBack.auction = item.entry.auctionID
	UpdateTakeBack()
	-- (unanswered: the button given back once the wait is over)
	C_Timer.After(10.1, UpdateTakeBack)
end

-- The queue card shown (the table beside it) or put away.
function TakeBack(on)
	takeBack.on = on and true or false
	-- (the turn over: one you passed is offered again at the next)
	for id, why in pairs(takeBack.aside) do if why == "passed" then takeBack.aside[id] = nil end end
	if takeBack.on then takeBack.aside, takeBack.done, takeBack.at = {}, 0, nil end
	detail.takeBack:SetShown(takeBack.on)
	if detail.width then detail.page:Fit(detail.page:GetHeight(), detail.width) end
	UpdateTakeBack()
	Draw()
end
ns.TakeBack = function(on) TakeBack(on) end -- (tests)

local function BuildTakeBack(page)
	local card = Skin.Panel(page)
	card:SetWidth(cardWidth)
	card:SetHeight(270)
	card:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -46)
	card:Hide()
	detail.takeBack = card
	local pad = 16
	local caps = Skin.Caps(card, L.TAKE_BACK, "kicker")
	caps:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -pad)
	card.summary = Skin.Text(card, "GameTooltipText", "soft")
	card.summary:SetPoint("TOPLEFT", caps, "BOTTOMLEFT", 0, -6)
	card.summary:SetPoint("RIGHT", card, "RIGHT", -pad, 0)
	card.summary:SetJustifyH("LEFT")
	-- The next one: what it is, what canceling costs, what reposting would bring.
	card.next = CreateFrame("Frame", nil, card)
	card.next:SetPoint("TOPLEFT", card.summary, "BOTTOMLEFT", 0, -16)
	card.next:SetPoint("RIGHT", card, "RIGHT", -pad, 0)
	card.next:SetHeight(76)
	local nextCaps = Skin.Caps(card.next, L.QUEUE_NEXT)
	nextCaps:SetPoint("TOPLEFT")
	card.caps, card.nextCaps = caps, nextCaps
	card.icon = Skin.Icon(card.next, 40)
	card.icon:SetPoint("TOPLEFT", nextCaps, "BOTTOMLEFT", 0, -6)
	card.name = W.Skin.CreateText(card.next, "GameFontNormal")
	card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 10, -1)
	card.name:SetPoint("RIGHT", card.next, "RIGHT", 0, 0)
	card.name:SetJustifyH("LEFT")
	if card.name.SetWordWrap then card.name:SetWordWrap(false) end
	card.cost = Skin.Text(card.next, "GameTooltipTextSmall", "warn")
	card.cost:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
	card.cost:SetPoint("RIGHT", card.next, "RIGHT", 0, 0)
	card.cost:SetJustifyH("LEFT")
	card.gain = Skin.Text(card.next, "GameTooltipTextSmall", "soft")
	card.gain:SetPoint("TOPLEFT", card.cost, "BOTTOMLEFT", 0, -3)
	card.gain:SetPoint("RIGHT", card.next, "RIGHT", 0, 0)
	card.gain:SetJustifyH("LEFT")
	-- How far, the button, the quiet choices.
	card.bar = Skin.ProgressLine(card, 3)
	card.bar:SetPoint("TOPLEFT", card.next, "BOTTOMLEFT", 0, -12)
	card.bar:SetPoint("RIGHT", card, "RIGHT", -(pad + 90), 0)
	card.progress = Skin.Text(card, "GameTooltipTextSmall", "muted")
	card.progress:SetPoint("LEFT", card.bar, "RIGHT", 10, 0)
	card.cancel = Skin.Button(card, L.TAKE_BACK_NONE, CancelNext, "main")
	card.cancel:SetPoint("TOPLEFT", card.bar, "BOTTOMLEFT", 0, -14)
	card.cancel:SetPoint("RIGHT", card, "RIGHT", -pad, 0)
	Skin.Tooltip(card.cancel, L.TAKE_BACK_CANCEL_DESC, "ANCHOR_TOP")
	card.skip = Skin.SmallButton(card, L.TAKE_BACK_SKIP, function()
		local item = TakeBackItems()[1]
		if item then takeBack.aside[item.entry.auctionID] = "passed" end
		UpdateTakeBack()
	end, L.TAKE_BACK_SKIP_DESC)
	card.skip:SetPoint("TOPLEFT", card.cancel, "BOTTOMLEFT", 0, -12)
	card.back = Skin.SmallButton(card, L.CLOSE, function() TakeBack(false) end)
	card.back:SetPoint("LEFT", card.skip, "RIGHT", 6, 0)
end

local function BidAgain(entry)
	local amount = entry.minBid
	if not amount then return end
	if not ns.BuyDirect() then return ns.BuyInGame(entry.id, entry.link, entry.name) end
	ns.AskClick(L.CONFIRM_BID:format(U.Coins(amount), entry.link or entry.name), function()
		if ns.Purchase("PlaceBid", entry.auctionID, amount) then
			ns.BidOn = entry.link or entry.name
		else
			ns.BuyInGame(entry.id, entry.link, entry.name)
		end
	end)
end

local function Buyout(entry)
	if not entry.buyout then return end
	if not ns.BuyDirect() then return ns.BuyInGame(entry.id, entry.link, entry.name) end
	-- (the button says "Buy" with its price: the click is the word)
	ns.Click(function()
		if ns.Purchase("PlaceBid", entry.auctionID, entry.buyout) then
			ns.Bought = entry.link or entry.name
		else
			ns.BuyInGame(entry.id, entry.link, entry.name)
		end
	end)
end

-- Drawing ----------------------------------------------------------------------------------------------

-- A row's chip and button: where it stands, what to do.
local function State(entry)
	if entry.bid then
		if entry.outbid then
			return L.CHIP_OUTBID, "red", entry.minBid and L.BID_AT:format(U.Coins(entry.minBid)), function() BidAgain(entry) end
		end
		return L.CHIP_LEADING, "green", entry.buyout and L.BUY_AT:format(U.Coins(entry.buyout)), function() Buyout(entry) end
	end
	if entry.sold then return L.CHIP_SOLD, "blue" end
	local cancel = Clean(Safe(AH.CanCancelAuction, entry.auctionID)) and (ns.Restricted("cancel") and L.CANCEL_IN_GAME or L.CANCEL_BUTTON) or nil
	local lowest = Undercut(entry)
	if lowest then
		-- Cheaper elsewhere; below a merchant's price there, not worth following.
		local vendor = ns.Vendor(entry.link)
		if vendor > 0 and ns.Net(lowest) <= vendor then return L.CHIP_DONT_FOLLOW, "grey", cancel, function() Cancel(entry) end end
		return L.CHIP_UNDERCUT:format(U.Coins(lowest)), "red", cancel, function() Cancel(entry) end
	end
	if Fresh(entry) then return L.CHIP_CHEAPEST, "green", cancel, function() Cancel(entry) end end
	-- (no price of the last hour: nothing claimed; "Look up their prices" asks)
	return L.CHIP_NOT_TODAY, "grey", cancel, function() Cancel(entry) end
end

-- A row's kind and price: your bid; your sale's buyout, or its current bid once someone has bid (said in its
-- kind), or its starting bid when it has no buyout; never blank.
local function RowPrice(entry)
	if entry.bid then
		return L.KIND_BID, entry.bidAmount and U.Coins(entry.bidAmount) or ""
	end
	local bidden = not entry.sold and (entry.bidder ~= nil or (entry.bidAmount or 0) > 0)
	if bidden and entry.bidAmount and entry.bidAmount > 0 then return L.KIND_SALE_BID, U.Coins(entry.bidAmount) end
	if entry.buyout then return L.KIND_SALE, U.Coins(entry.buyout) end
	if entry.bidAmount and entry.bidAmount > 0 then return L.KIND_SALE, U.Coins(entry.bidAmount) end
	return L.KIND_SALE, Skin.Colorize(L.NO_BUYOUT, "muted")
end
ns.FollowRowPrice = RowPrice -- (tests)

function Draw()
	if not (list and list:IsVisible()) then return end
	local offset = list:Clamp(#rows)
	for index, row in ipairs(list.rows) do
		local entry = rows[index + offset]
		local values, chip, tone, action, run
		if entry then
			local kind, price = RowPrice(entry)
			values = {
				kind = kind,
				qty = tostring(entry.quantity or 1),
				price = price,
				left = entry.sold and "" or ns.TimeLeft(entry.timeLeft),
			}
			chip, tone, action, run = State(entry)
		end
		row:Fill(entry, false, values, chip, tone, action, run)
	end
	-- (nothing is said empty before the auction house has answered: its loading screen until then)
	local pending = #rows == 0 and (asked.owned or asked.bids)
	if pending then detail.loading:Start(L.LOADING_FOLLOW) else detail.loading:Stop() end
	list.empty:SetShown(#rows == 0 and not pending)
	list.empty:SetText(filter == "all" and L.FOLLOW_EMPTY or L.FILTER_EMPTY)
	-- The filters with their counts; what sold, said on the right.
	local all, review, sold, bidCount = Count()
	detail.filters:SetLabels({ L.FILTER_ALL:format(all), L.FILTER_REVIEW:format(review), L.FILTER_SOLD:format(sold), L.FILTER_BIDS:format(bidCount) })
	local gold, active = 0, 0
	for _, entry in ipairs(sales) do
		-- (what reaches your mail: the winning bid, else the buyout, once the cut taken)
		if entry.sold then gold = gold + ns.Net(entry.bidAmount or entry.buyout or 0) else active = active + 1 end
	end
	detail.summary:SetText(L.FOLLOW_SUMMARY:format(active, U.Coins(gold)))
	detail.look:SetEnabled(active > 0 and not looking)
	UpdateTakeBack()
end

-- The rows as the filter says: what waits for you first.
local function Gather()
	rows = {}
	local function Keep(entry)
		if filter == "review" then return ToReview(entry) and not entry.sold end
		if filter == "sold" then return entry.sold end
		if filter == "bids" then return entry.bid end
		return true
	end
	for _, entry in ipairs(sales) do if Keep(entry) then rows[#rows + 1] = entry end end
	for _, entry in ipairs(bids) do if Keep(entry) then rows[#rows + 1] = entry end end
	table.sort(rows, function(a, b)
		local ra, rb = ToReview(a) and not a.sold, ToReview(b) and not b.sold
		if ra ~= rb then return ra end
		if (a.sold or false) ~= (b.sold or false) then return not a.sold end
		return (a.name or "") < (b.name or "")
	end)
	Draw()
	if ns.RefreshTabs then ns.RefreshTabs() end
end

-- Reading ------------------------------------------------------------------------------------------------

local function ReadOwned()
	asked.owned, read = nil, true
	sales = {}
	local owned = Safe(AH.GetOwnedAuctions)
	-- (as the game gives them: the price of a commodity, for one or for all, to verify)
	if ns.debugging then ns.Debug("owned auctions", type(owned) == "table" and owned[1], type(owned) == "table" and owned[2]) end
	for _, info in ipairs(type(owned) == "table" and owned or {}) do
		local key = info.itemKey
		local id = type(key) == "table" and Clean(key.itemID)
		if id then
			local entry = { auctionID = Clean(info.auctionID), key = key, id = id, link = Clean(info.itemLink), name = "",
				quality = 1, quantity = Clean(info.quantity) or 1, buyout = Clean(info.buyoutAmount), bidAmount = Clean(info.bidAmount),
				bidder = Clean(info.bidder), timeLeft = Clean(info.timeLeft), sold = Clean(info.status) == SOLD }
			ns.Describe(entry)
			sales[#sales + 1] = entry
		end
	end
	Gather()
end

local function ReadBids()
	asked.bids = nil
	bids = {}
	local me = Clean(Safe(UnitGUID, "player"))
	local found = Safe(AH.GetBids)
	for _, info in ipairs(type(found) == "table" and found or {}) do
		local key = info.itemKey
		local id = type(key) == "table" and Clean(key.itemID)
		if id then
			local bidder = Clean(info.bidder)
			local entry = { auctionID = Clean(info.auctionID), key = key, id = id, link = Clean(info.itemLink), name = "", quality = 1,
				bid = true, bidAmount = Clean(info.bidAmount), minBid = Clean(info.minBid), buyout = Clean(info.buyoutAmount),
				timeLeft = Clean(info.timeLeft), outbid = bidder ~= nil and me ~= nil and bidder ~= me }
			ns.Describe(entry)
			bids[#bids + 1] = entry
		end
	end
	Gather()
end

-- Their prices looked up in one search (your auctions still for sale), as the shopping list does: remembered,
-- each judged against them for the hour.
local function LookUp()
	local keys, seen = {}, {}
	for _, entry in ipairs(sales) do
		local suffix = type(entry.key) == "table" and Clean(entry.key.itemSuffix) or 0
		local kind = entry.id .. ":" .. tostring(suffix)
		if not entry.sold and type(entry.key) == "table" and not seen[kind] then
			seen[kind] = true
			keys[#keys + 1] = entry.key
		end
	end
	if not keys[1] then return end
	waiting.look = not Ready() or nil
	if waiting.look then return end
	looking = true
	ns.browsing = "follow"
	Safe(AH.SearchForItemKeys, keys, { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } })
	Draw()
end

ns.FollowLook = LookUp -- (tests)

local function ReadLooked()
	looking = false
	-- (one row per variant: its own price, and the cheapest of them for the item)
	local low = {}
	local found = Safe(AH.GetBrowseResults)
	for _, result in ipairs(type(found) == "table" and found or {}) do
		local id = type(result.itemKey) == "table" and Clean(result.itemKey.itemID)
		local price = Clean(result.minPrice)
		if id and price and price > 0 then
			local variant = ns.VariantKey(result.itemKey)
			low[id], low[variant] = math.min(low[id] or price, price), math.min(low[variant] or price, price)
		end
	end
	for key, price in pairs(low) do ns.Remember(key, price) end
	Gather()
end

-- The page ---------------------------------------------------------------------------------------------------

local function Build(page)
	detail.page = page
	detail.filters = Skin.Choices(page, { { "all", "" }, { "review", "" }, { "sold", "" }, { "bids", "" } }, function(key)
		filter = key
		list.offset = 0
		Gather()
	end, Skin.BUTTON.small)
	detail.filters:SetPoint("TOPLEFT")
	detail.filters:Select("all")
	-- On the right, quiet: their prices looked up now, and what sold beside it.
	detail.look = Skin.SmallButton(page, L.FOLLOW_LOOK, LookUp, L.FOLLOW_LOOK_DESC)
	detail.look:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	detail.look:SetPoint("TOP", detail.filters, "TOP", 0, 0)
	-- Beside it: the auctions cheaper elsewhere taken back, one by one, in a queue card.
	detail.takeBackButton = Skin.SmallButton(page, L.TAKE_BACK_COUNT:format(0), function() TakeBack(not takeBack.on) end, L.TAKE_BACK_DESC)
	detail.takeBackButton:SetPoint("RIGHT", detail.look, "LEFT", -6, 0)
	-- The sales book: what sold, what came back, the deposits lost.
	detail.ledger = Skin.SmallButton(page, L.LEDGER_BUTTON, function() ns.LedgerReport() end, L.LEDGER_BUTTON_DESC)
	detail.ledger:SetPoint("RIGHT", detail.takeBackButton, "LEFT", -6, 0)
	detail.summary = Skin.Text(page, "GameTooltipTextSmall", "soft")
	-- (between the filters and the buttons, in two lines when the room is short)
	detail.summary:SetPoint("LEFT", detail.filters, "RIGHT", 16, 0)
	detail.summary:SetPoint("RIGHT", detail.ledger, "LEFT", -16, 0)
	detail.summary:SetHeight(42)
	detail.summary:SetJustifyH("RIGHT")
	local spec = {
		nameTitle = L.COL_ITEM, rowHeight = ns.ChipRowHeight(),
		width = 992, rows = 12, most = 60, nameLeast = 120, action = 150, onDraw = Draw,
		-- (the first to leave when the room is short: the kind, then the time, the count, last the price)
		columns = {
			{ key = "kind", title = L.COL_KIND, width = 110, justify = "LEFT", drop = 4, grow = 1 },
			{ key = "qty", title = L.COL_QTY, width = 50, drop = 2 },
			{ key = "price", title = L.COL_PRICE, width = 130, drop = 1, grow = 1 },
			{ key = "left", title = L.COL_TIME, width = 110, drop = 3, grow = 1 },
		},
	}
	list = Skin.Table(page, spec)
	ns.CapChips(list, spec)
	list:SetPoint("TOPLEFT", detail.filters, "BOTTOMLEFT", 0, -14)
	list:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	-- (the loading screen, in the empty list's place until the auction house has answered)
	detail.loading = Skin.Loading(list)
	detail.loading:SetPoint("TOPLEFT", list, "TOPLEFT", 10, -60)
	detail.loading:SetPoint("TOPRIGHT", list, "TOPRIGHT", -10, -60)
	-- (the cancel rule, which only matters once: under the page's "Help")
	function page:Fit(height, width)
		detail.width = width
		cardWidth = math.max(300, math.min(CARD_WIDTH, math.floor(width * 0.36)))
		detail.takeBack:SetWidth(cardWidth)
		-- (the sales told between the filters and the buttons; under the filters when the room is short, the table lower then)
		local narrow = width < 960
		detail.summary:ClearAllPoints()
		if narrow then
			detail.summary:SetPoint("TOPLEFT", detail.filters, "BOTTOMLEFT", 2, -5)
			detail.summary:SetWidth(width - 2)
			detail.summary:SetHeight(14)
			detail.summary:SetJustifyH("LEFT")
		else
			detail.summary:SetPoint("LEFT", detail.filters, "RIGHT", 16, 0)
			detail.summary:SetPoint("RIGHT", detail.ledger, "LEFT", -16, 0)
			detail.summary:SetHeight(30)
			detail.summary:SetJustifyH("RIGHT")
		end
		list:SetPoint("TOPLEFT", detail.filters, "BOTTOMLEFT", 0, narrow and -26 or -14)
		-- (the card beside it, or the whole width)
		list:SetPoint("RIGHT", page, "RIGHT", takeBack.on and -(cardWidth + ns.GAP) or 0, 0)
		list:Resize(width - (takeBack.on and cardWidth + ns.GAP or 0), height - 36 - (narrow and 12 or 0))
	end
	BuildTakeBack(page)
end

local function Shown()
	list.offset = 0
	-- (asked first: the list is never drawn empty before it knows it waits)
	QueryOwned()
	QueryBids()
	Gather()
end

local function Closed()
	sales, bids, rows, canceling = {}, {}, {}, nil
	waiting, looking, asked, read = {}, false, {}, false
	if detail.takeBack then TakeBack(false) end
end

-- For today's page: your auctions as read (nil until the auction house answered; then whether the answer is awaited).
function ns.Sales()
	if read then return sales end
	return nil, asked.owned or false
end
-- Where one stands: "sold", "under" (and that lower price), "cheapest", "unknown" (no price of the hour).
function ns.SaleStand(entry)
	if entry.sold then return "sold" end
	local lowest = Undercut(entry)
	if lowest then return "under", lowest end
	return Fresh(entry) and "cheapest" or "unknown"
end

-- The tab: how many wait for you (cheaper elsewhere, outbid).
local function Badge()
	local _, review = Count()
	return review
end

ns.AddPage("follow", L.FOLLOW, Build, Shown, Closed, Badge)
ns.PageHelp("follow", L.HELP_FOLLOW)

-- On arrival: what you follow, looked at (the tab says what waits).
function ns.OnArrive()
	QueryOwned()
	QueryBids()
	if ns.DrawHome then ns.DrawHome() end
end

-- (the game says an auction house error: no cancel left waiting for its word)
ns.Listen("AUCTION_HOUSE_SHOW_ERROR", function()
	if not (canceling or takeBack.at) then return end
	canceling, takeBack.at = nil, nil
	UpdateTakeBack()
end)
-- (the prices asked, thrown away by the busy auction house: asked again once it is free, the button back meanwhile)
ns.Listen("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
	if not looking then return end
	looking, waiting.look = false, true
	Draw()
end)
table.insert(ns.buyModeHooks, function() if list and list:IsVisible() then Draw() end end)
ns.Listen("OWNED_AUCTIONS_UPDATED", ReadOwned)
ns.Listen("BIDS_UPDATED", ReadBids)
ns.Listen("AUCTION_CANCELED", function()
	-- (one taken back from the queue: counted, the next one offered)
	-- (never offered again while your auctions are read anew: the auction house may wait before answering)
	if takeBack.at then
		takeBack.done, takeBack.at = takeBack.done + 1, nil
		if takeBack.auction then takeBack.aside[takeBack.auction] = true end
		UpdateTakeBack()
	end
	if canceling then W.Print(L.CANCELED:format(canceling)) end
	canceling = nil
	QueryOwned()
end)
local queryOwnedSoon = U.Debounce(2, function()
	if ns.SellingAll and ns.SellingAll() then return end
	QueryOwned()
end)
ns.Listen("AUCTION_HOUSE_AUCTION_CREATED", function() queryOwnedSoon() end)
-- (the names the game had not yet: the lines described again when they come, drawn once for a burst)
local gatherSoon = U.Debounce(0.3, function() Gather() end)
ns.Listen("ITEM_KEY_ITEM_INFO_RECEIVED", function(itemID)
	local again = false
	for _, set in ipairs({ sales, bids }) do
		for _, entry in ipairs(set) do
			if not entry.described and (itemID == nil or entry.id == itemID) and ns.Describe(entry) then again = true end
		end
	end
	if again then gatherSoon() end
end)
ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
	if not looking then return end
	if ns.browsing == "follow" then return ReadLooked() end
	-- (another page's search took its place: no answer will come, the button given back)
	looking = false
	Draw()
end)
ns.Listen("AUCTION_HOUSE_BROWSE_FAILURE", function()
	if not looking then return end
	looking = false
	Draw()
end)
ns.Listen("BID_ADDED", QueryBids)
ns.Listen("ITEM_PURCHASED", QueryBids)
ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
	if waiting.owned then QueryOwned() elseif waiting.bids then QueryBids() elseif waiting.look and list and list:IsVisible() then LookUp() end
	UpdateTakeBack()
end)
