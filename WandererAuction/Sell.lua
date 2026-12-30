local _, ns = ...
local L = ns.L

-- Selling, as plain as it can be. On the left, what your bags can sell (what
-- the Bags module sets aside for the auction house first). In the middle, the
-- item chosen: one price, how many, how long, the total, one big button (Space)
-- and one to pass to the next (Shift+Space). On the right, what is for sale now,
-- one line per price with how many are sold at it: a click on a line puts you
-- at that price. Lines a merchant beats are grey, still yours to click (asked
-- first). One place is advised (a star): at the cheapest price worth matching,
-- or between a lone cheap offer and the next ones when the gap is wide.
--
-- Reliable first: one search at a time, the latest asked replacing one that
-- waits, sent only when the auction house is ready, asked again when it gives
-- no answer; the button waits while the auction house is busy, says so, and a
-- sale is never sent twice.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local AH = ns.AH

local COMMODITY = Enum and Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Commodity or 2
local POOR = Enum and Enum.ItemQuality and Enum.ItemQuality.Poor or 0
local listWidth, levelsWidth = 300, 300 -- (the list of your bags, and what is for sale: from the room, see Fit)
local PANE_LEAST, DETAIL_LEAST = 240, 310 -- the least of each list, of the item chosen between them
local STRIP = 22 -- the status strip at the bottom of the page
local SILVER = rawget(_G, "COPPER_PER_SILVER") or 100

-- When a lone cheap offer is passed by: it holds this share of what is for sale or less, and the next price is
-- this much higher or more. Placed then this share of the gap under the next price.
ns.LONE_SHARE, ns.GAP_JUMP, ns.GAP_PLACE = 0.05, 1.15, 0.3
-- The cheapest price held by this many sellers or fewer is not followed when LURE_REST prices or more stand above
-- it (a seller each at least): one seller under everyone, often there to make the others sell lower, then buy
-- and sell again dearer.
ns.LURE_MOST, ns.LURE_REST = 2, 4

local list, levelsList, entries, selected = nil, nil, {}, nil
local detail = {}
local posting -- the sale sent, waiting for the game's answer: { id, name, quantity, unit, at, ... }
local look = { want = nil, sent = nil, at = 0, tries = 0 } -- the one search: wanted, sent (an entry), when, how often
local LOOK_WAIT, LOOK_TRIES = 4, 3 -- seconds without an answer before asking again, and how often at most
local Draw, DrawLevels, UpdateSale, Select, Pump, FitDetail -- (below)

ns.sellDetail = detail -- (tests)

-- What the Bags module says ----------------------------------------------------------------------------------------

local Marks = ns.Marks
local function Mark(name, ...)
	local fn = Marks()[name]
	if type(fn) ~= "function" then return nil end
	local ok, value = pcall(fn, ...)
	return ok and value or nil
end
-- Not offered: what the Bags module keeps (an outfit's piece too), or an outfit's piece without Bags. Kept when it
-- cannot say: an item you keep is never offered by mistake.
local function NotForAuction(id)
	local fn = Marks().NotForAuction or Marks().IsKept
	if type(fn) ~= "function" then return false end
	local ok, kept = pcall(fn, id)
	return not ok or kept and true or false
end
-- The pieces of your outfits (the Outfits module), nil without it.
local function Pieces()
	local api = type(WandererOutfits) == "table" and WandererOutfits.Pieces
	if type(api) ~= "function" then return nil end
	local ok, pieces = pcall(api)
	return ok and type(pieces) == "table" and pieces or nil
end
local function OutfitPieces()
	if type(Marks().NotForAuction) == "function" then return nil end
	return Pieces()
end

-- Whether you would part with it here: not kept, not of an outfit, nor what a quest still asks, unless you set it aside for the
-- auction house yourself (that choice wins). And the quest's need.
local function May(id, pieces)
	local quest = W.QuestNeed(id)
	return not NotForAuction(id) and not (pieces and pieces[id]) and (not quest or Mark("IsForAuction", id)) and true or false, quest
end
function ns.MaySell(id) return (May(id, OutfitPieces())) end

-- Your bags ---------------------------------------------------------------------------------------------------

-- What your bags hold that you may sell here, wherever you are (Gold.lua): fn(id, link, count, whether it stacks).
function ns.EachForSale(fn)
	local pieces = OutfitPieces()
	U.EachBagItem(function(_, _, info)
		local id = Clean(info.itemID)
		if id and not Clean(info.isBound) and May(id, pieces) then
			fn(id, Clean(info.hyperlink), Clean(info.stackCount) or 1, U.ItemMaxStack(id) > 1)
		end
	end)
end

-- Everything your bags can sell here (what you would part with: May): a commodity once (all its stacks), identical items
-- once (the same link), set aside for the auction house first; a title before each part.
local function Read()
	local found, commodities, items = {}, {}, {}
	local pieces = OutfitPieces()
	U.EachBagItem(function(bag, slot, info)
		local id = Clean(info.itemID)
		local location = ItemLocation and ItemLocation:CreateFromBagAndSlot(bag, slot)
		local may, quest
		if id then may, quest = May(id, pieces) end
		if location and may and not Clean(info.isBound) and Clean(Safe(AH.IsSellItemValid, location, false)) then
			local commodity = Clean(Safe(AH.GetItemCommodityStatus, location)) == COMMODITY
			local count = Clean(info.stackCount) or 1
			local link = Clean(info.hyperlink)
			local entry
			if commodity then entry = commodities[id] elseif link then entry = items[link] end
			if entry then
				entry.count = entry.count + count
				entry.slots[#entry.slots + 1] = { bag, slot }
				entry.stacked = entry.stacked or count > 1
			else
				entry = { id = id, bag = bag, slot = slot, location = location, link = link, count = count, stacked = count > 1,
					name = U.LinkName(link) or "", quality = Clean(info.quality) or 1, icon = Clean(info.iconFileID),
					commodity = commodity, quest = quest or nil, auction = Mark("IsForAuction", id) and true or false, slots = { { bag, slot } } }
				found[#found + 1] = entry
				if commodity then commodities[id] = entry elseif link then items[link] = entry end
			end
		end
	end)
	table.sort(found, function(a, b)
		if a.auction ~= b.auction then return a.auction end
		if a.quality ~= b.quality then return a.quality > b.quality end
		if a.name ~= b.name then return a.name < b.name end
		return a.bag * 100 + a.slot < b.bag * 100 + b.slot
	end)
	local drawn, part = {}, nil
	for _, entry in ipairs(found) do
		local here = entry.auction and "auction" or "rest"
		if here ~= part then
			part = here
			drawn[#drawn + 1] = { header = here == "auction" and L.FOR_AUCTION or L.SECTION_REST }
		end
		drawn[#drawn + 1] = entry
	end
	return drawn
end

-- Prices --------------------------------------------------------------------------------------------------------

-- Copper kept: a price chosen or matched stays exactly as it is (1s 35c is 1s 35c). Should the auction house
-- refuse the same copper price twice in a row, prices go to the whole silver for the rest of the session (said once):
-- one refusal alone may be about anything (the gold for the deposit, the item itself...).
local copperRefused = false
local lastRefused -- the last sale refused with copper in its price
local function WholeSilver() return copperRefused end
ns.WholeSilver = WholeSilver
function ns.SellCopperRefused(refused) copperRefused, lastRefused = refused and true or false, nil end
local function Step() return SILVER end
-- A price found by Wanderer (between two, remembered, the merchant's line): a round one, in whole silver, down
-- (up when said), a silver at least.
local function Whole(price, up)
	price = math.floor(tonumber(price) or 0)
	if price <= 0 then return price end
	local whole = up and math.ceil(price / SILVER) * SILVER or math.floor(price / SILVER) * SILVER
	return math.max(SILVER, whole)
end
ns.Whole = Whole
-- A price chosen or matched: kept to the copper, unless copper was refused.
local function Keep(price)
	price = math.floor(tonumber(price) or 0)
	if price <= 0 or not copperRefused then return price end
	return Whole(price)
end
ns.Keep = Keep

-- An item's starting bid: this share of its buyout, kept to the copper (some auction houses refuse an item
-- without one), never equal to it; shown in the money card. A commodity has none.
local BID_SHARE = 0.95
local function StartBid(buyout)
	if not buyout or buyout <= 1 then return nil end
	local bid = Keep(math.floor(buyout * BID_SHARE))
	if bid >= buyout then bid = copperRefused and buyout - SILVER or buyout - 1 end
	return bid > 0 and bid or nil
end
ns.StartBid = StartBid -- (tests)

-- What a merchant gives for one, and the least price that brings more here once the cut and the deposit are taken
-- (the deposit as the sales book knows it: this item's, else your sales' rate; none known yet: the cut alone).
local function Vendor(entry) return ns.Vendor(entry.link) end
local function MerchantLine(entry)
	local vendor = Vendor(entry)
	if vendor <= 0 then return 0 end
	return ns.Floor(vendor + (ns.DepositFor and ns.DepositFor(entry.link) or 0))
end
-- The least price advised: above the merchant's line, whole; for an item, one step more and its starting bid
-- above the line too.
local function Least(entry)
	local line = MerchantLine(entry)
	if line <= 0 then return 0 end
	if entry.commodity then return Whole(line, true) end
	return math.max(Whole(line, true) + Step(), Whole(math.ceil(line / BID_SHARE), true))
end
-- A price a merchant beats.
local function UnderMerchant(entry, price) return price > 0 and price < MerchantLine(entry) end

-- The price an item was last known at (the market's days, else the last seen, else Auctionator's through Bags).
local function Known(entry)
	-- (an item with a suffix: its own price first)
	local key = ns.ItemKey and ns.ItemKey(entry.link) or entry.id
	local price = ns.Market(key) or ns.Price(key) or ns.Market(entry.id) or ns.Price(entry.id) or Mark("AuctionPrice", entry.link)
	return type(price) == "number" and price > 0 and price or nil
end

-- An item (not a commodity) that stacks: one per auction (what the game does with part of a stack of such an
-- item is not sure on this server: a whole stack at the price of one would be lost money).
local function OnePerAuction(entry)
	return not entry.commodity and (entry.stacked or U.ItemMaxStack(entry.id) > 1) and true or false
end
-- How many can be posted at once.
local function Most(entry)
	if OnePerAuction(entry) then return 1 end
	return math.max(1, math.min(Clean(Safe(AH.GetAvailablePostCount, entry.location)) or entry.count, entry.count))
end
ns.PostCount = Most
-- How many at first: all of a commodity, one of anything else.
-- (a commodity a quest asks for, set aside by you: what lies beyond what the quest asks, else all of it)
local function FirstQuantity(entry)
	if not entry.commodity then return 1 end
	local most, quest = Most(entry), entry.quest
	-- (quest.have is capped at what the quest asks by the game: the real count is the bags' own)
	local extra = quest and (entry.count or 0) - (quest.need or 0) or 0
	return extra > 0 and math.min(extra, most) or most
end

local function Deposit(entry, duration, quantity)
	if entry.commodity then return Clean(Safe(AH.CalculateCommodityDeposit, entry.id, duration, quantity)) end
	return Clean(Safe(AH.CalculateItemDeposit, entry.location, duration, quantity))
end

-- What is for sale now, one line per price, cheapest first: { price (each), count, mine, offers }. offers: how
-- many others sell at that price, when the game says it (it names sellers on the cheapest line only; the other
-- lines come with one seller and no name, a number that means nothing: nil then).
local READ_MOST = 500
local function ReadLevels(entry)
	local byPrice, levels = {}, {}
	-- (a debug session: the game's first lines as they come, their sellers too)
	local function Row(index, result)
		if not ns.debugging or index > 20 then return end
		local names = {}
		for _, owner in ipairs(type(result.owners) == "table" and result.owners or {}) do names[#names + 1] = tostring(Clean(owner)) end
		ns.Debug("sell row", { index = index, unit = Clean(result.unitPrice), buyout = Clean(result.buyoutAmount),
			quantity = Clean(result.quantity), owners = table.concat(names, ","), total = Clean(result.totalNumberOfOwners),
			ownItems = Clean(result.numOwnerItems), mine = Clean(result.containsOwnerItem), auction = Clean(result.auctionID) })
	end
	local function Add(price, count, mine, owners, total)
		if not (price and price > 0) then return end
		local level = byPrice[price]
		if not level then
			level = { price = price, count = 0, mine = false, sellers = {} }
			byPrice[price] = level
			levels[#levels + 1] = level
		end
		level.count = level.count + (count or 1)
		level.mine = level.mine or (mine and true or false)
		-- (the sellers named, each once over the lines; the number said counts the ones not named, yours left out)
		local me = Clean(Safe(UnitName, "player"))
		local named, added = 0, 0
		for _, owner in ipairs(type(owners) == "table" and owners or {}) do
			owner = Clean(owner)
			if type(owner) == "string" and owner ~= "" and owner ~= me then
				named = named + 1
				if not level.sellers[owner] then
					level.sellers[owner] = true
					added = added + 1
				end
			end
		end
		if named == 0 then return end
		local said = Clean(total)
		local others = type(said) == "number" and math.max(said - (mine and 1 or 0), named) or named
		level.offers = (level.offers or 0) + added + (others - named)
	end
	if entry.commodity then
		local count = Clean(Safe(AH.GetNumCommoditySearchResults, entry.id)) or 0
		for index = 1, math.min(count, READ_MOST) do
			local result = Safe(AH.GetCommoditySearchResultInfo, entry.id, index)
			if type(result) == "table" then
				Row(index, result)
				Add(Clean(result.unitPrice), Clean(result.quantity) or 1,
					Clean(result.containsOwnerItem) or (Clean(result.numOwnerItems) or 0) > 0, result.owners, result.totalNumberOfOwners)
			end
		end
	elseif entry.key then
		local count = Clean(Safe(AH.GetNumItemSearchResults, entry.key)) or 0
		for index = 1, math.min(count, READ_MOST) do
			local result = Safe(AH.GetItemSearchResultInfo, entry.key, index)
			if type(result) == "table" then
				Row(index, result)
				local buyout, quantity = Clean(result.buyoutAmount), Clean(result.quantity) or 1
				-- (an auction without a buyout cannot be bought at once: left out)
				if buyout and buyout > 0 then
					Add(math.floor(buyout / math.max(1, quantity)), quantity, Clean(result.containsOwnerItem), result.owners,
						result.totalNumberOfOwners)
				end
			end
		end
	end
	table.sort(levels, function(a, b) return a.price < b.price end)
	for _, level in ipairs(levels) do level.sellers = nil end
	return levels
end
ns.ReadLevels = ReadLevels

-- The next price, when the cheapest is held by one or two sellers alone (a lure) under enough prices; else nil.
-- others: the levels of others a merchant does not beat, cheapest first.
local function Crowded(others)
	local first = others[1]
	if not (first and first.offers and first.offers > 0 and first.offers <= ns.LURE_MOST) then return nil end
	if #others - 1 < ns.LURE_REST then return nil end
	return others[2]
end

-- The place advised: a price, and how it was found ("yours", "match", "between", "low", "memory"), or nil.
-- levels nil: not looked yet; {}: nobody sells it.
function ns.Advise(entry, levels)
	local least = Least(entry)
	if not levels or not levels[1] then
		local known = Known(entry)
		if not known then return nil end
		return math.max(Whole(known), least), "memory"
	end
	local line = MerchantLine(entry)
	local first, firstIndex, total = nil, nil, 0
	for index, level in ipairs(levels) do
		if level.price >= line then
			total = total + level.count
			if not first then first, firstIndex = level, index end
		end
	end
	if not first then return least > 0 and least or nil, "low" end
	if first.mine then return math.max(Keep(first.price), least), "yours" end
	local others = {}
	for index = firstIndex, #levels do
		if not levels[index].mine then others[#others + 1] = levels[index] end
	end
	local crowd = Crowded(others)
	if crowd then return math.max(Keep(crowd.price), least), "crowd" end
	local nextOne
	for index = firstIndex + 1, #levels do
		if not levels[index].mine then
			nextOne = levels[index]
			break
		end
	end
	if nextOne and first.count <= math.max(1, total * ns.LONE_SHARE) and nextOne.price >= first.price * ns.GAP_JUMP then
		local price = Whole(nextOne.price - math.max(Step(), (nextOne.price - first.price) * ns.GAP_PLACE))
		if price > first.price and price < nextOne.price then return math.max(price, least), "between" end
	end
	return math.max(Keep(first.price), least), "match"
end

-- How many others sell cheaper than this price.
local function Ahead(levels, price)
	local count = 0
	for _, level in ipairs(levels or {}) do
		if level.price < price and not level.mine then count = count + level.count end
	end
	return count
end

-- The search ---------------------------------------------------------------------------------------------------
-- One at a time. A new item chosen replaces the one waiting; an answer for an item no longer chosen is read all
-- the same (its prices remembered) and the next one goes.

local function Answered(entry)
	if entry.commodity then
		if Clean(Safe(AH.HasFullCommoditySearchResults, entry.id)) then return true end
		return (Clean(Safe(AH.GetNumCommoditySearchResults, entry.id)) or 0) > 0
	end
	if not entry.key then return false end
	if Clean(Safe(AH.HasFullItemSearchResults, entry.key)) then return true end
	return (Clean(Safe(AH.GetNumItemSearchResults, entry.key)) or 0) > 0
end

-- Set aside for the auction house, but a merchant beats everything for sale: made junk (the option), said once.
local function MakeJunk(entry)
	if not (ns.Settings() and ns.Settings().toMerchant and entry.auction) then return end
	if not Mark("ToJunk", entry.id) then return end
	ns.MadeJunk(entry.id, true)
	entry.auction = false
	W.Print(((tonumber(entry.quality) or POOR) > POOR and L.MOVED_TO_JUNK_ASK or L.MOVED_TO_JUNK):format(entry.link or entry.name or ""))
end

-- The prices of an item read: remembered (the tooltips, the days), and shown when it is the one chosen.
local function Got(entry, silent)
	if look.sent == entry then look.sent, look.tries = nil, 0 end
	entry.levels = ReadLevels(entry)
	entry.searched = true
	entry.silent = silent and not entry.levels[1] or nil
	local others, total = {}, 0
	for _, level in ipairs(entry.levels) do
		if not level.mine then
			others[#others + 1] = { level.price, level.count }
			total = total + level.count
		end
	end
	if others[1] then
		ns.Remember(entry.id, others[1][1], true)
		local value = ns.MarketValue(others)
		if value then ns.RememberMarket(entry.id, value) end
		-- (an item with a suffix: its own price too, for the sales book; and the price advised for it)
		local key = ns.ItemKey and ns.ItemKey(entry.link) or entry.id
		if key ~= entry.id then
			ns.Remember(key, others[1][1], true)
			if value then ns.RememberMarket(key, value) end
		end
		local advised, how = ns.Advise(entry, entry.levels)
		ns.RememberAdvised(key, how ~= "low" and advised or nil)
		if total >= 3 and UnderMerchant(entry, others[#others][1]) then MakeJunk(entry) end
	end
	if entry == selected then
		if not detail.typed then
			local price, how = ns.Advise(entry, entry.levels)
			detail.price, detail.how = price or 0, how
		end
		UpdateSale()
		DrawLevels()
	end
	Draw()
	Pump()
end

local function Send(entry)
	local key = Safe(AH.GetItemKeyFromItem, entry.location)
	if not key then
		-- (no key for it: nothing to ask; nobody sells it, as far as can be known)
		return Got(entry)
	end
	entry.key = key
	local order = Enum.AuctionHouseSortOrder
	Safe(AH.SendSearchQuery, key, { { sortOrder = order.Price, reverseSort = false }, { sortOrder = order.Name, reverseSort = false } }, true)
	look.sent, look.at = entry, GetTime()
	ns.Debug("sell search", { id = entry.id, link = entry.link, commodity = entry.commodity, try = look.tries })
end

-- The next search, when the auction house takes it.
function Pump()
	if look.sent or not look.want then return end
	if not ns.Ready() then return end
	local entry = look.want
	look.want = nil
	Send(entry)
end

local function Ask(entry)
	if not entry then return end
	entry.searched, entry.levels, entry.silent = false, nil, nil
	if look.sent == entry then return end
	look.want, look.tries = entry, 0
	Pump()
end

-- Twice a second while the page is shown: an answer the game did not announce, one that never came (asked again,
-- then given up), the auction house ready again.
local function Watch()
	local entry = look.sent
	if entry then
		if Answered(entry) then return Got(entry) end
		if GetTime() - look.at > LOOK_WAIT then
			look.sent = nil
			look.tries = look.tries + 1
			if look.tries >= LOOK_TRIES then return Got(entry, true) end
			if not look.want then look.want = entry end
		end
	end
	Pump()
end

ns.SellWatch = function() Watch() end -- (tests)

-- The page -------------------------------------------------------------------------------------------------------

local function Ready() return ns.Ready() and not posting end

-- The status strip: what was done last (left), the auction house (right).
local function ShowStrip()
	if not detail.stripRight then return end
	local busy = not ns.Ready()
	detail.stripRight:SetText(busy and L.HOUSE_BUSY or L.HOUSE_READY)
	detail.stripRight:SetTextColor(Skin.RGB(busy and "warn" or "good"))
	if detail.last then
		detail.stripLeft:SetText(detail.last[1])
		detail.stripLeft:SetTextColor(Skin.RGB(detail.last[2] or "soft"))
	else
		detail.stripLeft:SetText("")
	end
end

local function Quantity()
	if not selected then return 1, 1 end
	local most = Most(selected)
	return math.max(1, math.min(most, detail.qty or FirstQuantity(selected))), most
end

-- (1 to 3 only: an odd value in old saved settings never reaches the auction house)
local function Duration()
	local duration = tonumber(ns.Settings() and ns.Settings().duration)
	return (duration == 1 or duration == 3) and duration or 2
end

-- The keys' words on the two buttons: never with a controller, nor without room beside the button's own words.
local function ShowKeys()
	local keys = not U.UsingPad()
	detail.post.keyLabel:SetShown(keys and Ready() and detail.post:KeyFits())
	detail.skip.keyLabel:SetShown(keys and detail.skip:KeyFits())
end

-- The number being written: in its line, or on the controller's keyboard.
local function WritingQuantity()
	local board = rawget(_G, "WandererPadKeyboard")
	return detail.qtyBox:HasFocus() or (board and board:IsShown() and board.input == detail.qtyBox) or false
end

local WHY = { yours = "WHY_YOURS", match = "WHY_MATCH", crowd = "WHY_CROWD", between = "WHY_BETWEEN", low = "WHY_LOW", memory = "WHY_MEMORY" }
function UpdateSale()
	if not (selected and detail.frame) then return end
	local quantity, most = Quantity()
	local price = detail.price or 0
	if not WritingQuantity() then detail.qtyBox:SetText(tostring(quantity)) end
	detail.max:SetText(L.SELL_MAX:format(most))
	detail.max:Fit()
	detail.max:SetEnabled(not OnePerAuction(selected) and most > 1)
	detail.durations:Refresh()
	if not detail.priceBox.input:HasFocus() then detail.priceBox:Set(price) end
	-- Why this price, in one line.
	local waiting = not selected.searched and (look.sent == selected or look.want == selected)
	local why, tone
	if UnderMerchant(selected, price) then
		why, tone = L.WHY_UNDER_MERCHANT:format(U.Coins(Vendor(selected))), "bad"
	elseif detail.typed then
		why, tone = L.WHY_CHOSEN, "soft"
	elseif waiting then
		why, tone = detail.how == "memory" and L.WHY_SEARCHING_MEMORY or L.WHY_SEARCHING, "muted"
	elseif selected.silent then
		why, tone = L.WHY_SILENT, "bad"
	elseif detail.how == "memory" then
		why, tone = L.WHY_NOBODY, "kicker"
	elseif detail.how then
		why, tone = L[WHY[detail.how]], detail.how == "low" and "bad" or "kicker"
	else
		why, tone = L.WHY_NONE, "muted"
	end
	detail.why:SetText(why)
	detail.why:SetTextColor(Skin.RGB(tone))
	local usual = ns.Market(selected.id)
	-- (with how many others sell at the cheapest price, when the game says it)
	local cheapest
	for _, level in ipairs(selected.levels or {}) do
		if not level.mine and not UnderMerchant(selected, level.price) then
			cheapest = level
			break
		end
	end
	local words = {}
	if usual then words[#words + 1] = L.SELL_USUAL:format(U.Coins(usual)) end
	if cheapest and cheapest.offers then words[#words + 1] = L.SELLERS_CHEAPEST:format(cheapest.offers) end
	-- (a quest asks for it: said, though you set it aside yourself)
	local quest = selected.quest
	if quest then words[#words + 1] = L.SELL_QUEST_NOTE:format(quest.quest or "", quest.need or 0, selected.count or quest.have or 0) end
	detail.usual:SetText(table.concat(words, U.SEPARATOR))
	-- The money.
	local deposit = Deposit(selected, Duration(), quantity)
	if deposit and deposit > 0 and ns.NoteDeposit then ns.NoteDeposit(selected.link, Duration(), deposit / math.max(1, quantity)) end
	detail.total:SetText(price > 0 and U.Coins(price * quantity) or "")
	detail.net:SetText(price > 0 and U.Coins(ns.Net(price * quantity)) or "")
	-- (the cut: a neutral auction house takes more)
	detail.netLabel:SetText(L.SELL_NET:format(ns.CutPercent()))
	detail.deposit:SetText(deposit and U.Coins(deposit) or "")
	-- (each copy: back before or not, and whether the merchant does better)
	local advice, mood = ns.VerdictText(selected.link, Vendor(selected), price, most, deposit and deposit / math.max(1, quantity), quantity)
	detail.verdict:SetText(advice or "")
	if advice then detail.verdict:SetTextColor(Skin.RGB(mood)) end
	if detail.market then
		local said, how = ns.MarketText(selected.link, Vendor(selected), price, deposit and deposit / math.max(1, quantity), mood == "bad")
		detail.market:SetText(said or "")
		if said then detail.market:SetTextColor(Skin.RGB(how)) end
	end
	-- (an item's starting bid, said: nothing hidden; a commodity has none)
	local bid = not selected.commodity and price > 0 and StartBid(price) or nil
	detail.bid:SetText(bid and U.Coins(bid) or "")
	detail.bidLabel:SetShown(bid ~= nil)
	-- The button: ready, waiting for the auction house, or for the game's answer.
	-- (the price looked up first, unless you typed it: never posted at an old price by a quick Space)
	detail.post:SetEnabled(price > 0 and Ready() and (selected.searched or detail.typed) and true or false)
	detail.skip:SetEnabled(ns.SellNext() ~= nil)
	detail.post:SetText(posting and L.SELL_SENDING or (not ns.Ready()) and L.SELL_WAIT or ns.Restricted("post") and L.SELL_POST_IN_GAME or L.SELL_POST)
	ShowKeys()
	detail.what:SetText(OnePerAuction(selected) and L.SELL_ONE_EACH or "")
	-- How many sell cheaper.
	if selected.levels and selected.levels[1] and price > 0 then
		local ahead = Ahead(selected.levels, price)
		detail.ahead:SetText(ahead > 0 and L.AHEAD_SOME:format(ahead) or L.AHEAD_NONE)
	else
		detail.ahead:SetText("")
	end
	FitDetail()
	ShowStrip()
end

-- The blocks of the item chosen, between its icon and the money card (which never moves): as much air as the height
-- leaves; the lines above long (the sales book's advice), the air goes first, then the duration comes beside the
-- quantity, or, too narrow for it, gives up its title.
local GAPS, TIGHT = { 22, 10, 14 }, { 10, 6, 8 } -- over the price, the quantity and the duration
function FitDetail()
	local card = detail.card
	local height = card and detail.frame:GetHeight() or 0
	if height <= 0 then return end
	local function High(text) return (text:GetText() or "") ~= "" and U.Measure(text, "GetStringHeight", 12) or 0 end
	local caps, chips = High(detail.qtyCaps), detail.durations:GetHeight()
	local used = 40 + caps + 6 + detail.priceBox:GetHeight() + 6 + High(detail.why) + 4 + High(detail.ahead) + 4 + High(detail.usual)
		+ 6 + High(detail.verdict) + (detail.market and 6 + High(detail.market) or 0) + caps + 6 + detail.qtyBox:GetHeight()
	local room = height - (Skin.BUTTON.main + 14) - card:GetHeight() - 10 - used
	local under = caps + 6 + chips
	local beside, titled = false, true
	local x = detail.qtyBox:GetWidth() + 8 + detail.max:GetWidth() + 24
	if room < under + TIGHT[1] + TIGHT[2] + TIGHT[3] then
		beside = x + detail.durations:GetWidth() <= detail.frame:GetWidth()
		titled = beside
		under = beside and (High(detail.what) > 0 and 6 + High(detail.what) or 0) or chips
	end
	local spare = room - under - GAPS[1] - GAPS[2] - (beside and 0 or GAPS[3])
	local gaps = {}
	for index = 1, 3 do
		if spare >= 0 then
			gaps[index] = GAPS[index] + math.min(detail.airMost or 0, math.floor(spare / 3))
		else
			local most = GAPS[1] + GAPS[2] - TIGHT[1] - TIGHT[2] + (beside and 0 or GAPS[3] - TIGHT[3])
			gaps[index] = math.floor(GAPS[index] - (GAPS[index] - TIGHT[index]) * math.min(1, -spare / most))
		end
	end
	detail.priceCaps:SetPoint("TOPLEFT", detail.icon, "BOTTOMLEFT", 0, -gaps[1])
	detail.qtyCaps:SetPoint("TOPLEFT", detail.market or detail.verdict, "BOTTOMLEFT", 0, -gaps[2])
	detail.durationCaps:SetShown(titled)
	detail.durationCaps:ClearAllPoints()
	detail.durations:ClearAllPoints()
	detail.what:ClearAllPoints()
	if beside then
		detail.durationCaps:SetPoint("TOPLEFT", detail.qtyCaps, "TOPLEFT", x, 0)
		detail.what:SetPoint("TOPLEFT", detail.qtyBox, "BOTTOMLEFT", 0, -6)
	else
		detail.durationCaps:SetPoint("TOPLEFT", detail.qtyBox, "BOTTOMLEFT", 0, -gaps[3])
		detail.what:SetPoint("LEFT", detail.max, "RIGHT", 10, 0)
	end
	if titled then
		detail.durations:SetPoint("TOPLEFT", detail.durationCaps, "BOTTOMLEFT", 0, -6)
	else
		detail.durations:SetPoint("TOPLEFT", detail.qtyBox, "BOTTOMLEFT", 0, -gaps[3])
	end
end

-- The list on the left.
function Draw()
	if not (list and list:IsVisible()) then return end
	local offset = list:Clamp(#entries)
	for index, row in ipairs(list.rows) do
		local entry = entries[offset + index]
		local values
		if entry and not entry.header then
			local known = entry.levels and entry.levels[1] and entry.levels[1].price or Known(entry)
			values = { qty = tostring(entry.count), price = known and U.Coins(known) or "" }
		end
		row:Fill(entry, entry ~= nil and entry == selected, values)
	end
	list.empty:SetShown(#entries == 0)
	-- ("choose an item": only when there is one to choose)
	detail.pick:SetShown(selected == nil and #entries > 0)
end

-- What is for sale now, on the right: one line per price (the advised place among them, a line of its own when
-- it falls between two prices, or above them all).
local levelRows = {}
function DrawLevels()
	if not levelsList then return end
	wipe(levelRows)
	local entry = selected
	local levels = entry and entry.levels
	local advised, how
	if entry and levels then advised, how = ns.Advise(entry, levels) end
	for _, level in ipairs(levels or {}) do levelRows[#levelRows + 1] = level end
	if advised and levels and levels[1] then
		local there = false
		for _, level in ipairs(levelRows) do if level.price == advised then there = true end end
		if not there then
			levelRows[#levelRows + 1] = { price = advised, count = 0, gap = true }
			table.sort(levelRows, function(a, b) return a.price < b.price end)
		end
	end
	local offset = levelsList:Clamp(#levelRows)
	for index, row in ipairs(levelsList.rows) do
		local level = levelRows[offset + index]
		if level then
			local low = UnderMerchant(entry, level.price)
			local tag, tagRole = "", "muted"
			if level.mine then tag, tagRole = L.TAG_YOU, "kicker" end
			if low then tag, tagRole = L.TAG_MERCHANT, "muted" end
			if level.price == advised then tag, tagRole = level.gap and L.TAG_BETWEEN or L.TAG_ADVISED, "gold" end
			level.name = U.Coins(level.price, low and Skin.COLORS.muted or nil)
			level.color = low and Skin.COLORS.muted or (level.gap and Skin.COLORS.gold) or nil
			level.quality = 1
			-- (the few listings passed by under the advised price: said why on the pointer)
			local lure = how == "crowd" and not low and not level.mine and not level.gap and level.price < advised
			level.tip = low and L.TIP_UNDER_MERCHANT:format(U.Coins(Vendor(entry))) or lure and L.TIP_LURE or nil
			row:Fill(level, level.price == detail.price, { count = level.gap and "-" or tostring(level.count), tag = tag })
			row.cells.tag:SetTextColor(Skin.RGB(tagRole))
			row.cells.count:SetTextColor(Skin.RGB((low or lure) and "muted" or "soft"))
		else
			row:Fill(nil)
		end
	end
	-- (a merchant buys it and it is not watched yet: the good deals offered, the button gold when others sell it
	-- under his price right now)
	local cheap, offered = false, false
	if entry and ns.Deals and not ns.Deals()[entry.id] and Vendor(entry) > 0 then
		offered = true
		local vendor = Vendor(entry)
		for _, level in ipairs(levels or {}) do
			if not level.mine and level.price < vendor then cheap = true end
		end
	end
	detail.toDeals:SetShown(offered)
	detail.toDeals:SetLabel(cheap and Skin.Colorize(L.DEAL_WATCH, "gold") or L.DEAL_WATCH)
	-- (the sellers on their way: animated, "nobody" only once the answer is come)
	if entry and not levels then
		Skin.Waiting(levelsList.empty, L.LOADING_BUYERS)
	else
		Skin.Waiting(levelsList.empty)
		levelsList.empty:SetText(not entry and "" or entry.silent and L.WHY_SILENT or L.NOBODY)
	end
	levelsList.empty:SetShown(#levelRows == 0)
end

-- A price chosen (a line clicked, or typed): yours, until another item is chosen.
local function SetPrice(price)
	if not selected then return end
	detail.price, detail.typed = Keep(price), true
	if detail.priceBox.input:HasFocus() then detail.priceBox.input:ClearFocus() end
	UpdateSale()
	DrawLevels()
end
ns.SellSetPrice = SetPrice -- (tests)

function Select(entry)
	selected = entry
	if not detail.frame then return end
	detail.frame:SetShown(entry ~= nil)
	detail.pick:SetShown(entry == nil and #entries > 0)
	levelsList:SetShown(entry ~= nil)
	detail.levelsCaps:SetShown(entry ~= nil)
	detail.levelsHint:SetShown(entry ~= nil)
	if entry then
		ns.Debug("sell select", { link = entry.link, id = entry.id, count = entry.count, commodity = entry.commodity, stacked = entry.stacked })
		detail.icon:Set(entry.icon, entry.quality)
		detail.name:SetText(entry.name or "")
		Skin.Quality(detail.name, entry.quality)
		detail.sub:SetText(L.IN_BAGS:format(entry.count))
		-- (a number being written was the last item's)
		if detail.qtyBox:HasFocus() then detail.qtyBox:ClearFocus() end
		detail.qty, detail.typed = nil, false
		if detail.priceBox.input:HasFocus() then detail.priceBox.input:ClearFocus() end
		-- The price remembered at once, the search corrects it.
		local price, how = ns.Advise(entry, nil)
		detail.price, detail.how = price or 0, how
		levelsList.offset = 0
		Ask(entry)
		UpdateSale()
	end
	DrawLevels()
	Draw()
end
ns.SellSelect = function(entry) Select(entry) end -- (tests)
ns.SellEntries = function() return entries end -- (tests)

-- The item after the one chosen (or before), and where it stands in the list; nil at the end.
local function Neighbour(delta)
	local at
	for index, entry in ipairs(entries) do if entry == selected then at = index end end
	local index = (at or 0) + delta
	while entries[index] and entries[index].header do index = index + delta end
	return entries[index], index
end
function ns.SellNext() return (Neighbour(1)) end

-- The next item in the list (or the previous), scrolled into view.
local function Move(delta)
	local entry, index = Neighbour(delta)
	if not entry then return end
	if index <= list.offset then
		list.offset = math.max(0, index - 2)
	elseif index > list.offset + list.count then
		list.offset = index - list.count
	end
	Select(entry)
end

-- The item chosen, found again in the list just read, with what was looked up of it; false when it is gone.
local function Relink()
	local before, still = selected, nil
	for _, entry in ipairs(entries) do
		if not entry.header and entry.id == before.id and (before.commodity or entry.link == before.link) then still = entry end
	end
	if not still then return false end
	for _, key in ipairs({ "key", "levels", "searched", "silent" }) do still[key] = before[key] end
	if look.sent == before then look.sent = still end
	if look.want == before then look.want = still end
	selected = still
	detail.sub:SetText(L.IN_BAGS:format(still.count))
	return true
end

local function Refresh()
	if not (list and list:IsVisible()) then return end
	local before = selected
	local at
	for index, entry in ipairs(entries) do if entry == before then at = index end end
	entries = Read()
	if before then
		if Relink() then
			UpdateSale()
		else
			-- (all of it posted: the next one in the list, where it stood)
			selected = nil
			local index = math.min(at or 1, #entries)
			while entries[index] and entries[index].header do index = index + 1 end
			Select(entries[index])
			return
		end
	end
	Draw()
end

-- Posting --------------------------------------------------------------------------------------------------------

-- A sale the game will not take from Wanderer (or whose confirmation it will not take): let go at once, said with
-- the item's link, the game's own window shown, where the player does it.
local function SaleToGame(sale, words)
	if posting == sale then posting = nil end
	local said = words:format(sale.name or "")
	detail.last = { said, "warn" }
	ns.DoInGame(said)
	UpdateSale()
end

-- The item still where it was (the bags may change meanwhile): the same one, "of the Bear" never for "of the Monkey".
local function InPlace(entry)
	local info = Safe(C_Container and C_Container.GetContainerItemInfo, entry.bag, entry.slot)
	if type(info) ~= "table" or Clean(info.itemID) ~= entry.id then return false end
	local link = Clean(info.hyperlink)
	return entry.commodity or not (link and entry.link) or link == entry.link
end

-- The game warned of this sale (a price far below the market...): its confirmation posts exactly this. Asked once
-- per sale (the game's answer and its event may both say it); known refused from Wanderer: no question, the game's
-- window does it.
local function Confirmation(sale)
	if posting ~= sale or sale.asked then return end
	sale.asked = true
	if ns.Restricted("confirm") then return SaleToGame(sale, L.SELL_CONFIRM_GAME) end
	ns.AskClick(L.CONFIRM, function()
		-- (the bags sorted while it is asked: whatever stands there now is not sold at this price)
		if not InPlace(sale) then
			if posting == sale then posting = nil end
			detail.last = { L.SELL_REFUSED:format(sale.name or "", rawget(_G, "ERR_ITEM_NOT_FOUND") or ""), "warn" }
			UpdateSale()
			return Refresh()
		end
		-- (the call first, in the click; the game's answer waited for from the yes: a slow yes never gives the button
		-- back before it)
		local ran, refused, problem
		if sale.commodity then
			ran, refused, problem = ns.Call("ConfirmPostCommodity", sale.location, sale.duration, sale.quantity, sale.unit)
		else
			ran, refused, problem = ns.Call("ConfirmPostItem", sale.location, sale.duration, sale.quantity, sale.bid, sale.unit)
		end
		sale.at = GetTime()
		if refused then return SaleToGame(sale, L.SELL_CONFIRM_GAME) end
		if not ran then
			if posting == sale then posting = nil end
			detail.last = { L.SELL_REFUSED:format(sale.name or "", tostring(problem)), "bad" }
			UpdateSale()
		end
	end, function()
		if posting == sale then posting = nil end
		UpdateSale()
	end)
end

local function SendSale(sale)
	if ns.Restricted("post") then return SaleToGame(sale, L.SELL_POST_GAME) end
	-- (set before the call: the game's warning may come inside it)
	posting = sale
	sale.at = GetTime()
	local ran, refused, answer
	if sale.commodity then
		ran, refused, answer = ns.Call("PostCommodity", sale.location, sale.duration, sale.quantity, sale.unit)
	else
		ran, refused, answer = ns.Call("PostItem", sale.location, sale.duration, sale.quantity, sale.bid, sale.unit)
	end
	ns.Debug("sell send", { id = sale.id, link = sale.name, quantity = sale.quantity, unit = sale.unit, bid = sale.bid, ok = ran, refused = refused })
	if refused then return SaleToGame(sale, L.SELL_POST_GAME) end
	if not ran then
		if posting == sale then posting = nil end
		detail.last = { L.SELL_REFUSED:format(sale.name or "", tostring(answer)), "bad" }
		return UpdateSale()
	end
	if Clean(answer) then Confirmation(sale) end
	UpdateSale()
end

local function Post()
	if not selected or posting then return end
	local price = detail.price or 0
	if price <= 0 or not ns.Ready() or not (selected.searched or detail.typed) then return UpdateSale() end
	local entry = selected
	-- (moved or just sold: the list read again, nothing posted from an empty or other slot)
	if not InPlace(entry) then return Refresh() end
	local sale = { id = entry.id, name = entry.link or entry.name, commodity = entry.commodity, location = entry.location,
		bag = entry.bag, slot = entry.slot, link = entry.link,
		quantity = Quantity(), unit = price, bid = not entry.commodity and StartBid(price) or nil, duration = Duration() }
	-- A price a merchant beats, or far under its usual value: asked first.
	local question
	if UnderMerchant(entry, price) then
		question = L.ASK_UNDER_MERCHANT:format(U.Coins(Vendor(entry)), U.Coins(ns.Net(price)))
	elseif ns.OddPrice(entry.id, price) == "low" then
		question = L.ASK_LOW:format(U.Coins(ns.Market(entry.id) or 0))
	end
	if not question then return SendSale(sale) end
	ns.AskClick(question, function()
		if posting or not InPlace(entry) then return end
		if not ns.Ready() then
			detail.last = { L.HOUSE_BUSY, "warn" }
			return UpdateSale()
		end
		SendSale(sale)
	end)
end
ns.SellPost = Post
-- (the game refused a sale, or its confirmation, from here this session: the button says where it is done)
table.insert(ns.buyModeHooks, function() if selected and list and list:IsVisible() then UpdateSale() end end)

function WandererAuction_PostNext()
	if ns.IsShown() and ns.CurrentPage() == "sell" then Post() end
end

-- The page --------------------------------------------------------------------------------------------------------

local function Build(page)
	list = Skin.Table(page, {
		nameTitle = L.COL_ITEM, width = listWidth, rows = 12, most = 40, nameLeast = 100, onDraw = function() Draw() end,
		onClick = function(entry) Select(entry) end,
		-- (the price leaves first when the room is short)
		columns = { { key = "qty", title = L.COL_QTY, width = math.max(34, math.floor(24 * Skin.TextScale())) }, { key = "price", title = L.COL_PRICE, width = 92, drop = 1 } },
	})
	list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	list.empty:SetText(L.EMPTY)
	-- What is for sale now, on the right.
	detail.levelsCaps = Skin.Caps(page, L.LEVELS_TITLE, "kicker")
	detail.levelsCaps:SetPoint("TOPLEFT", page, "TOPRIGHT", -levelsWidth, 0)
	detail.levelsCaps:Hide()
	levelsList = Skin.Table(page, {
		nameTitle = L.LEVEL_PRICE, width = levelsWidth, rows = 12, most = 40, nameLeast = 70, icon = false, rowHeight = Skin.ROW.normal,
		onDraw = function() DrawLevels() end,
		onClick = function(level) SetPrice(level.price) end,
		-- (how many are sold leaves first when the room is short: the tag, "advised", stays)
		columns = { { key = "count", title = L.LEVEL_COUNT, width = 58, drop = 1 }, { key = "tag", title = "", width = 92 } },
	})
	levelsList:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -22)
	levelsList:Hide()
	detail.levelsHint = Skin.Text(page, "GameTooltipTextSmall", "muted")
	detail.levelsHint:SetPoint("TOPLEFT", levelsList, "BOTTOMLEFT", 6, -6)
	detail.levelsHint:SetWidth(levelsWidth - 12)
	detail.levelsHint:SetJustifyH("LEFT")
	detail.levelsHint:SetText(L.LEVELS_HINT)
	detail.levelsHint:Hide()
	-- Others sell it under what a merchant gives: kept among the good deals, to come back and buy (Deals.lua).
	detail.toDeals = Skin.SmallButton(page, L.DEAL_WATCH, function()
		if selected and ns.AddDeal then ns.AddDeal(selected.id, selected.commodity, selected.key) end
		DrawLevels()
	end, L.DEAL_WATCH_DESC)
	detail.toDeals:SetPoint("TOPLEFT", detail.levelsHint, "BOTTOMLEFT", -6, -6)
	detail.toDeals:Hide()
	-- The two lists take a little under a third each, the item chosen what is left (never less than it needs).
	function page:Fit(height, width)
		local room = width - 2 * ns.GAP - DETAIL_LEAST
		listWidth = math.max(PANE_LEAST, math.min(math.floor(width * 0.3), 480))
		levelsWidth = math.max(PANE_LEAST, math.min(math.floor(width * 0.28), 420))
		if listWidth + levelsWidth > room then listWidth = math.max(PANE_LEAST, room - levelsWidth) end
		detail.levelsCaps:SetPoint("TOPLEFT", self, "TOPRIGHT", -levelsWidth, 0)
		detail.levelsHint:SetWidth(levelsWidth - 12)
		detail.frame:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -(levelsWidth + ns.GAP), STRIP)
		-- (the height beyond the first one shared as air between the blocks, up to 14 each)
		-- (the main button stays the widest, whatever the language: the next one takes 45 % of the room at most)
		local least = U.Measure(detail.skip.caption, "GetStringWidth", 60) + 28
		detail.skip:SetWidth(math.max(least, math.min(least + U.Measure(detail.skip.keyLabel, "GetStringWidth", 60) + 16,
			math.floor((width - listWidth - levelsWidth - 2 * ns.GAP) * 0.45))))
		ShowKeys()
		detail.airMost = math.max(0, math.min(14, math.floor((height - 498) / 5)))
		FitDetail()
		list:Resize(listWidth, height - STRIP - 8)
		levelsList:Resize(levelsWidth, height - STRIP - 22 - 90)
	end
	-- The status strip.
	local stripRule = Skin.Rule(page, false, 0.1)
	stripRule:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, STRIP - 6)
	stripRule:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	detail.stripRight = Skin.Text(page, "GameTooltipTextSmall", "good")
	detail.stripRight:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	detail.stripLeft = Skin.Text(page, "GameTooltipTextSmall", "soft")
	detail.stripLeft:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
	detail.stripLeft:SetPoint("RIGHT", detail.stripRight, "LEFT", -16, 0)
	detail.stripLeft:SetJustifyH("LEFT")
	if detail.stripLeft.SetWordWrap then detail.stripLeft:SetWordWrap(false) end
	-- The search watched, twice a second while the page is shown.
	local ticker = CreateFrame("Frame", nil, page)
	ticker.elapsed = 0
	ticker:SetScript("OnUpdate", function(self, elapsed)
		self.elapsed = self.elapsed + elapsed
		if self.elapsed < 0.5 then return end
		self.elapsed = 0
		-- (the game's answer to a sale lost: the button given back after a while)
		-- (unless its question, ours, is still open)
		if posting and GetTime() - (posting.at or 0) > 10 and not (posting.asked and Skin.Asking()) then posting = nil end
		Watch()
		if selected then UpdateSale() else ShowStrip() end
	end)
	-- In the middle: the item chosen.
	local rule = Skin.Rule(page, true, 0.12)
	rule:SetPoint("TOPLEFT", list, "TOPRIGHT", ns.GAP / 2, 0)
	rule:SetPoint("BOTTOM", page, "BOTTOM", 0, STRIP)
	detail.pick = Skin.Text(page, "GameTooltipText", "muted")
	detail.pick:SetPoint("LEFT", list, "RIGHT", ns.GAP, 0)
	detail.pick:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	detail.pick:SetJustifyH("CENTER")
	detail.pick:SetText(L.PICK)
	local frame = CreateFrame("Frame", nil, page)
	frame:SetPoint("TOPLEFT", list, "TOPRIGHT", ns.GAP, 0)
	frame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(levelsWidth + ns.GAP), STRIP)
	frame:Hide()
	detail.frame = frame
	detail.icon = Skin.Icon(frame, 40)
	detail.icon:SetPoint("TOPLEFT")
	-- An item of your bags dropped here (dragged, or carried and clicked): chosen to sell, as on the game's
	-- slot. On the window, the lists' rows and the item's icon.
	local function Take()
		if ns.CurrentPage() ~= "sell" or InCombatLockdown() then return end
		local cursor = rawget(_G, "C_Cursor")
		local location = cursor and cursor.GetCursorItem and Safe(cursor.GetCursorItem)
		if not (location and location.GetBagAndSlot) then return end
		ClearCursor()
		ns.SellLocation(location)
	end
	local window = page:GetParent()
	window:HookScript("OnReceiveDrag", Take)
	window:HookScript("OnMouseDown", Take)
	detail.icon:EnableMouse(true)
	detail.icon:HookScript("OnReceiveDrag", Take)
	for _, shown in ipairs({ list, levelsList }) do shown:EachRow(function(row) row:HookScript("OnReceiveDrag", Take) end) end
	-- (the item's sheet, at the right of its name: its sales, what it cost and brought, a plan to sell it)
	detail.sheet = W.Skin.SmallButton(frame, L.SHEET_BUTTON, function()
		if selected and ns.ShowItemSheet then ns.ShowItemSheet(selected.link or selected.id) end
	end, L.SHEET_BUTTON_DESC)
	detail.sheet:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	detail.name = W.Skin.CreateText(frame, "GameFontNormalLarge")
	detail.name:SetPoint("TOPLEFT", detail.icon, "TOPRIGHT", 10, -2)
	detail.name:SetPoint("RIGHT", detail.sheet, "LEFT", -8, 0)
	detail.name:SetJustifyH("LEFT")
	detail.sub = Skin.Text(frame, "GameTooltipTextSmall", "muted")
	detail.sub:SetPoint("TOPLEFT", detail.name, "BOTTOMLEFT", 0, -4)
	-- The price.
	local priceCaps = Skin.Caps(frame, L.SELL_PRICE_EACH)
	priceCaps:SetPoint("TOPLEFT", detail.icon, "BOTTOMLEFT", 0, -22)
	local function PriceChosen(copper)
		detail.price, detail.typed = Keep(copper), true
		UpdateSale()
		DrawLevels()
	end
	detail.priceBox = ns.PriceBox(frame, { width = 220, height = 40, big = true, tip = L.PRICE_TIP, onChange = PriceChosen })
	detail.priceBox:SetPoint("TOPLEFT", priceCaps, "BOTTOMLEFT", 0, -6)
	-- (a controller: nothing typed, the cross steps the price, as the bid on the Buy page)
	ns.PadSteps(detail.priceBox, L.SELL_PRICE_EACH, nil, PriceChosen)
	detail.why = Skin.Text(frame, "GameTooltipTextSmall", "kicker")
	detail.why:SetPoint("TOPLEFT", detail.priceBox, "BOTTOMLEFT", 0, -6)
	detail.why:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
	detail.why:SetJustifyH("LEFT")
	detail.ahead = Skin.Text(frame, "GameTooltipTextSmall", "soft")
	detail.ahead:SetPoint("TOPLEFT", detail.why, "BOTTOMLEFT", 0, -4)
	detail.usual = Skin.Text(frame, "GameTooltipTextSmall", "muted")
	detail.usual:SetPoint("TOPLEFT", detail.ahead, "BOTTOMLEFT", 0, -4)
	detail.usual:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
	detail.usual:SetJustifyH("LEFT")
	-- Marchand or auction house, from the sales book.
	detail.verdict = Skin.Text(frame, "GameTooltipTextSmall", "gold")
	detail.verdict:SetPoint("TOPLEFT", detail.usual, "BOTTOMLEFT", 0, -6)
	detail.verdict:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
	detail.verdict:SetJustifyH("LEFT")
	-- How many, how long.
	local qtyCaps = Skin.Caps(frame, L.SELL_QUANTITY)
	-- (the market through the day, only with its companion: Market.lua)
	if ns.MarketThere and ns.MarketThere() then
		detail.market = Skin.Text(frame, "GameTooltipTextSmall", "soft")
		detail.market:SetPoint("TOPLEFT", detail.verdict, "BOTTOMLEFT", 0, -6)
		detail.market:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
		detail.market:SetJustifyH("LEFT")
	end
	qtyCaps:SetPoint("TOPLEFT", detail.market or detail.verdict, "BOTTOMLEFT", 0, -10)
	detail.qtyBox = Skin.CreateInput(frame, nil, 5)
	detail.qtyBox:SetSize(70, Skin.BUTTON.normal)
	if detail.qtyBox.SetNumeric then detail.qtyBox:SetNumeric(true) end
	detail.qtyBox:SetPoint("TOPLEFT", qtyCaps, "BOTTOMLEFT", 0, -6)
	detail.qtyBox:SetScript("OnTextChanged", function(self, typed)
		if not typed then return end
		local n = tonumber(self:GetText())
		if n and n > 0 then
			detail.qty = n
			UpdateSale()
		end
	end)
	detail.qtyBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	detail.qtyBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	detail.qtyBox:HookScript("OnEditFocusLost", function() UpdateSale() end)
	-- (a controller: the cross steps the number, as on the Buy page)
	detail.qtyBox:EnableMouse(true)
	detail.qtyBox.padTip = true
	detail.qtyBox.padAdjust = function(_, delta)
		if not selected then return end
		detail.qty = Quantity() + (delta > 0 and 1 or -1)
		UpdateSale()
	end
	Skin.Tooltip(detail.qtyBox, function() return U.UsingPad() and { L.HOW_MANY, L.HOW_MANY_PAD } or nil end, "ANCHOR_TOP")
	detail.max = Skin.Button(frame, L.SELL_MAX:format(1), function()
		if selected then
			detail.qty = Most(selected)
			UpdateSale()
		end
	end)
	detail.max:SetPoint("LEFT", detail.qtyBox, "RIGHT", 8, 0)
	detail.what = Skin.Text(frame, "GameTooltipTextSmall", "muted")
	detail.what:SetPoint("LEFT", detail.max, "RIGHT", 10, 0)
	local durationCaps = Skin.Caps(frame, L.SELL_DURATION)
	durationCaps:SetPoint("TOPLEFT", detail.qtyBox, "BOTTOMLEFT", 0, -14)
	local durations = {}
	for value = 1, 3 do durations[value] = { id = value, label = ns.DurationName(value) } end
	detail.durations = Skin.Dropdown(frame, function() return durations end, function() return Duration() end, function(value)
		-- (the last one chosen, kept: the next sale uses it)
		W.ChangeEverywhere(function() if ns.Settings() then ns.Settings().duration = tostring(value) end end)
		UpdateSale()
	end, nil, 110, nil, { L.SELL_DURATION })
	detail.durations:SetHeight(Skin.BUTTON.small)
	detail.durations:SetPoint("TOPLEFT", durationCaps, "BOTTOMLEFT", 0, -6)
	detail.priceCaps, detail.qtyCaps, detail.durationCaps = priceCaps, qtyCaps, durationCaps
	-- The money.
	local card = Skin.Panel(frame)
	detail.card = card
	-- (the money card stands over the buttons, at one place for every item: the hint lines above it come and go)
	card:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, Skin.BUTTON.main + 14)
	card:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, Skin.BUTTON.main + 14)
	card:SetHeight(90 + (ns.ChipRowHeight() - 38) * 3) -- (taller with the words)
	local totalLabel = Skin.Text(card, "GameTooltipText", "soft")
	totalLabel:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
	totalLabel:SetText(L.SELL_TOTAL)
	detail.total = Skin.Text(card, "GameTooltipHeaderText", "text")
	detail.total:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -8)
	-- (what comes to your mailbox once the auction house's cut is taken)
	detail.netLabel = Skin.Text(card, "GameTooltipText", "soft")
	detail.netLabel:SetPoint("TOPLEFT", totalLabel, "BOTTOMLEFT", 0, -8)
	detail.net = Skin.Text(card, "GameTooltipText", "good")
	-- (level with its label, whatever the size of the words)
	detail.net:SetPoint("TOPLEFT", detail.netLabel, "TOPRIGHT", 8, 0)
	detail.net:SetPoint("RIGHT", card, "RIGHT", -12, 0)
	detail.net:SetJustifyH("RIGHT")
	local depositLabel = Skin.Text(card, "GameTooltipTextSmall", "soft")
	depositLabel:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 8)
	depositLabel:SetText(L.SELL_DEPOSIT)
	detail.deposit = Skin.Text(card, "GameTooltipTextSmall", "text")
	detail.deposit:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 8)
	-- (an item's starting bid, above the deposit)
	detail.bidLabel = Skin.Text(card, "GameTooltipTextSmall", "soft")
	detail.bidLabel:SetPoint("BOTTOMLEFT", depositLabel, "TOPLEFT", 0, 6)
	detail.bidLabel:SetText(L.START_BID)
	detail.bid = Skin.Text(card, "GameTooltipTextSmall", "text")
	detail.bid:SetPoint("BOTTOMRIGHT", detail.deposit, "TOPRIGHT", 0, 6)
	-- The buttons: post (Space), pass (Shift+Space).
	detail.skip = Skin.Button(frame, L.SELL_SKIP, function() Move(1) end, nil, 150)
	detail.skip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	ns.KeyLabel(detail.skip, L.KEY_SHIFT_SPACE)
	detail.post = Skin.Button(frame, L.SELL_POST, function() Post() end, "main")
	detail.skip:SetHeight(detail.post:GetHeight())
	detail.post:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	detail.post:SetPoint("RIGHT", detail.skip, "LEFT", -10, 0)
	ns.KeyLabel(detail.post, L.KEY_SPACE, true)
end

local function Shown()
	list.offset = 0
	entries = Read()
	-- (the bags may have changed meanwhile: the item chosen found again, or let go)
	if selected and not Relink() then Select(nil) end
	Draw()
	if selected then
		Ask(selected)
		UpdateSale()
	end
	DrawLevels()
	ShowStrip()
end

local function Closed()
	posting = nil
	look.want, look.sent, look.tries = nil, nil, 0
	detail.last = nil
	if detail.frame then Select(nil) else selected = nil end
end

ns.AddPage("sell", L.SELL, Build, Shown, Closed)
ns.PageHelp("sell", L.HELP_SELL, L.HELP_SELL_PAD)

-- The keys (the pointer over the window): Space posts, Shift+Space passes to the next one, the arrows choose the
-- item above or below. (never Enter: the game's key to chat)
ns.PageKeys("sell", function(key)
	if key == "SPACE" and IsShiftKeyDown() then
		Move(1)
		return true
	end
	if key == "SPACE" then
		if selected then Post() end
		return selected ~= nil
	end
	if key == "UP" or key == "DOWN" then
		Move(key == "UP" and -1 or 1)
		return true
	end
	return false
end)

-- Why an item of your bags is not in the list (the rules of Read, in its order): its words, nil when there is
-- no item there.
local function LeftOutWhy(bag, slot)
	local info = Safe(C_Container.GetContainerItemInfo, bag, slot)
	local id = type(info) == "table" and Clean(info.itemID)
	if not id then return nil end
	if Clean(info.isBound) then return _G.ERR_AUCTION_BOUND_ITEM or L.SELL_LEFT_OTHER end
	local pieces = Pieces()
	if pieces and pieces[id] then return L.SELL_LEFT_OUTFIT end
	if NotForAuction(id) then return L.SELL_LEFT_KEPT end
	if W.QuestNeed(id) ~= nil then return L.SELL_LEFT_QUEST end
	return L.SELL_LEFT_OTHER
end
ns.SellLeftOutWhy = LeftOutWhy -- (tests)

-- An item of your bags right-clicked at the auction house: this page, the item chosen; one the list leaves out,
-- why said in the page's line.
function ns.SellLocation(location)
	if not (location and location.GetBagAndSlot) then return end
	local bag, slot = location:GetBagAndSlot()
	if not (bag and slot) then return end
	-- (nothing to sell to away from it; the game's own window in use: ours takes its place, never both)
	if not ns.AtAuction() then return end
	if ns.IsShown() then ns.Open("sell") else ns.UseWanderer("sell") end
	for _, entry in ipairs(entries) do
		for _, place in ipairs(entry.slots or {}) do
			if place[1] == bag and place[2] == slot then return Select(entry) end
		end
	end
	-- Left out of the list: said why in the page's line (else the click seems lost).
	local why = LeftOutWhy(bag, slot)
	if not why then return end
	detail.last = { why, "bad" }
	if selected then UpdateSale() else ShowStrip() end
end

-- Events -----------------------------------------------------------------------------------------------------------

local refreshSoon = U.Debounce(0.2, Refresh)
local function Soon() if list and list:IsVisible() then refreshSoon() end end

ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
	Pump()
	if selected then UpdateSale() end
end)
-- A search thrown away by the auction house (asked too soon): asked again.
ns.Listen("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
	if look.sent then
		look.want = look.want or look.sent
		look.sent = nil
	end
end)
ns.Listen("COMMODITY_SEARCH_RESULTS_UPDATED", function(id)
	local entry = look.sent
	if entry and entry.commodity and entry.id == id then return Got(entry) end
	if selected and selected.commodity and selected.id == id and selected.searched then Got(selected) end
end)
-- (the same item: its id, suffix and level)
local function SameItem(entry, key)
	local mine = entry and entry.key
	if type(mine) ~= "table" or type(key) ~= "table" then return false end
	return mine.itemID == key.itemID and (mine.itemSuffix or 0) == (key.itemSuffix or 0) and (mine.itemLevel or 0) == (key.itemLevel or 0)
end
ns.Listen("ITEM_SEARCH_RESULTS_UPDATED", function(key)
	local entry = look.sent
	if entry and not entry.commodity and SameItem(entry, key) then return Got(entry) end
	if selected and not selected.commodity and selected.searched and SameItem(selected, key) then Got(selected) end
end)
ns.Listen("AUCTION_HOUSE_AUCTION_CREATED", function()
	local sale = posting
	posting, lastRefused = nil, nil
	if sale then
		local said = L.POSTED:format(sale.name or "", sale.quantity, U.Coins(sale.unit))
		W.Print(said)
		detail.last = { said, "good" }
		-- (looked at again a moment later: your sale among the others)
		C_Timer.After(0.5, function() if selected and selected.id == sale.id then Ask(selected) end end)
	end
	Soon()
	if ns.RefreshTabs then ns.RefreshTabs() end
	if selected then UpdateSale() end
end)
-- A sale refused: said, the button given back. price: the game's own word on the price (ERR_AUCTION_...).
local function Refused(words, price)
	local sale = posting
	if not sale then return end
	posting = nil
	local said = L.SELL_REFUSED:format(sale.name or "", words or "")
	-- The same price with copper refused again: whole silver from now on, the price shown rounded, posted again by you.
	if price and not copperRefused and (sale.unit % SILVER ~= 0 or (sale.bid and sale.bid % SILVER ~= 0)) then
		if lastRefused and lastRefused.id == sale.id and lastRefused.unit == sale.unit then
			copperRefused = true
			if detail.price then detail.price = Keep(detail.price) end
			said = L.SELL_COPPER_REFUSED:format(U.Coins(detail.price or 0))
		end
		lastRefused = sale
	elseif price then
		lastRefused = nil
	end
	W.Print(said)
	detail.last = { said, "bad" }
	if selected then UpdateSale() end
end
ns.Listen("AUCTION_HOUSE_POST_ERROR", function() Refused("", true) end)
ns.Listen("AUCTION_HOUSE_SHOW_ERROR", function() Refused("") end)
-- (the game's warning, when it comes as an event rather than as the answer to the sale)
ns.Listen("AUCTION_HOUSE_POST_WARNING", function() if posting then Confirmation(posting) end end)
-- The game's own words on an auction (ERR_AUCTION_...): the only errors that are this sale's. Any other, from
-- anything else in the game, is none of its business.
local function AuctionError(message)
	for key, text in pairs(_G) do
		if type(key) == "string" and key:sub(1, 12) == "ERR_AUCTION_" and text == message then return true end
	end
	return false
end
ns.Listen("UI_ERROR_MESSAGE", function(_, message)
	message = Clean(message)
	if posting and type(message) == "string" and GetTime() - (posting.at or 0) < 3 and AuctionError(message) then Refused(message, true) end
end)
ns.Listen("BAG_UPDATE_DELAYED", Soon)
