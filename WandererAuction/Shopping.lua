local _, ns = ...
local L = ns.L

-- Your shopping list: what you want to buy (added from the Quests module, a profession's window, the
-- reminders, a result of the buying page, or a Shift+click on an item here),
-- searched all at once. Each says what for, how many you carry against how
-- many you want, your highest price (yours to set, a right click), the best
-- price now and where it stands (under your highest, dearer, not on sale). A
-- click opens its card beside it (ShoppingCard.lua: how many, always on you,
-- your highest price, off the list, searched now), the same as in the small
-- window; what you already carry enough of leaves the list when it is
-- searched. What a merchant sells (Merchant.lua) says so, and is not searched
-- here.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local AH = ns.AH

local list, rows = nil, {}
local best = {} -- item id -> the cheapest now (searched this visit), false: not on sale
local searched = false
local asked = {} -- item ids a search of this visit asked (one added since: searched again)
local sent = {} -- those of the search waiting for its answer
local covered = {} -- those the last answer covered (the others: no chip yet)
local searching, pending = false, false
local detail = {}

local Ready = ns.Ready

-- What one costs at a merchant, when one was seen selling it (Merchant.lua).
local function AtMerchant(id) return ns.MerchantPrice and ns.MerchantPrice(id) or nil end

-- Where it stands: a chip and its tone.
local function State(entry)
	if entry.have >= entry.want then return L.CHIP_ENOUGH, "green" end
	local merchant = AtMerchant(entry.id)
	if merchant then return L.CHIP_AT_MERCHANT:format(U.Coins(merchant)), "gold" end
	if not covered[entry.id] then return nil end
	local price = best[entry.id]
	if not price then return L.CHIP_NOT_ON_SALE, "grey" end
	if entry.max then
		if price <= entry.max then return L.CHIP_UNDER_MAX, "green" end
		return L.CHIP_OVER_MAX, "gold"
	end
	return L.CHIP_ON_SALE, "grey"
end

-- Asked, not answered yet: this item's price is on its way.
local function Awaited(id) return (searching or pending) and sent[id] or false end

-- The line at the top: what the page does; the prices on their way; the search that failed.
local shownWords
local function Say(failed)
	local words = (searching or pending) and L.LOADING_SEARCH or failed and L.SHOPPING_FAILED or L.SHOPPING_INTRO
	if words == shownWords then return end
	shownWords = words
	Skin.Waiting(detail.intro, words == L.LOADING_SEARCH and words or nil)
	detail.intro:SetText(words)
	detail.intro:SetTextColor(Skin.RGB(words == L.SHOPPING_FAILED and "warn" or "soft"))
end

local function Draw()
	if not (list and list:IsVisible()) then return end
	local offset = list:Clamp(#rows)
	for index, row in ipairs(list.rows) do
		local entry = rows[index + offset]
		local values, chip, tone
		if entry then
			local price = best[entry.id]
			values = {
				what = ns.ShoppingWhat(entry),
				have = ns.HaveWant(entry.have, entry.want),
				max = entry.max and U.Coins(entry.max) or Skin.Colorize(L.NO_MAX, "muted"),
				best = Awaited(entry.id) and Skin.Colorize("...", "muted") or price and U.Coins(price)
					or (covered[entry.id] and Skin.Colorize("-", "muted") or ""),
			}
			chip, tone = State(entry)
			-- (always on you: said first, as on the list's own window)
			if entry.keep then chip = chip and (L.CHIP_KEEP .. U.SEPARATOR .. chip) or L.CHIP_KEEP; tone = tone or "gold" end
		end
		local card = ns.ShoppingCard and ns.ShoppingCard()
		local open = card and card:IsShown() and entry ~= nil and card.id == entry.id
		-- (taken off the list on its card only: one place)
		row:Fill(entry, open and true or false, values, chip, tone)
	end
	list.empty:SetShown(#rows == 0)
	-- (one search at a time)
	detail.search:SetEnabled(not searching)
end

-- The rows, from your list (what you carry read now).
local function Gather()
	rows = ns.ShoppingRows()
	Draw()
end

-- An item the list lacks that no search of this visit asked (added since), a merchant's left aside.
local function Unsearched()
	for id in pairs(ns.Shopping()) do
		if ns.Lacking(id) > 0 and not asked[id] and not AtMerchant(id) then return true end
	end
	return false
end

-- A search failed, or left unanswered (the page put away: its answer is read only while shown): let go, the
-- next visit searches again. failed: said at the top of the page.
local function LetGo(failed)
	if not searching then return end
	searching = false
	wipe(asked)
	Say(failed)
	Draw()
end

local ANSWER = 15 -- seconds the auction house has to answer
local waited -- the search under way (its own token)
-- All of them searched at once (what you carry enough of leaves the list first).
local function Search()
	-- (asked before the list is pruned: drawn again then, it does not search again)
	for id in pairs(ns.Shopping()) do
		if ns.Lacking(id) > 0 then asked[id] = true end
	end
	ns.PruneShopping()
	local keys, ids = {}, {}
	for id in pairs(ns.Shopping()) do
		-- (sold by a merchant: cheaper there, not asked here)
		if ns.Lacking(id) > 0 and not AtMerchant(id) then
			local key = Safe(AH.MakeItemKey, id)
			if key then
				keys[#keys + 1] = key
				ids[id] = true
			end
		end
	end
	-- (nothing to ask: nothing awaited; the auction house busy: asked as soon as it is free, awaited already)
	sent = ids
	pending = keys[1] ~= nil and not Ready()
	searching = keys[1] ~= nil and not pending
	Say()
	Gather()
	ns.RefreshTabs()
	if not searching then return end
	local mine = {}
	waited = mine
	C_Timer.After(ANSWER, function() if waited == mine then LetGo(true) end end)
	local order = Enum.AuctionHouseSortOrder
	ns.browsing = "shopping"
	Safe(AH.SearchForItemKeys, keys, { { sortOrder = order.Price, reverseSort = false } })
end

local function ReadResults()
	if not searching then return end
	best = {}
	-- (one row per variant of an item: the cheapest of them kept, remembered once)
	local found = Safe(AH.GetBrowseResults)
	for _, result in ipairs(type(found) == "table" and found or {}) do
		local id = type(result.itemKey) == "table" and Clean(result.itemKey.itemID)
		local price = Clean(result.minPrice)
		if id and price and price > 0 then best[id] = math.min(best[id] or price, price) end
	end
	for id, price in pairs(best) do ns.Remember(id, price) end
	searched, searching, covered = true, false, sent
	Say()
	Draw()
end

-- A click (left or right): its card beside its row.
local function Click(entry)
	local owner
	for _, row in ipairs(list.rows) do if row.entry == entry then owner = row end end
	ns.OpenShoppingCard(owner, entry.id)
	Draw()
end

local function Build(page)
	detail.search = Skin.Button(page, L.SEARCH_ALL, Search, "main", 140)
	detail.search:SetPoint("TOPRIGHT")
	-- (up to the button, in two lines when the room is short)
	local intro = Skin.Text(page, "GameTooltipText", "soft")
	intro:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -2)
	intro:SetPoint("RIGHT", detail.search, "LEFT", -16, 0)
	intro:SetHeight(32)
	intro:SetJustifyH("LEFT")
	detail.intro = intro
	Say()
	-- (the first to leave when the room is short: its note, the most it gives, the count carried; the one that
	-- takes the room spare when it is wide: its note)
	local spec = {
		nameTitle = L.COL_ITEM, rowHeight = ns.ChipRowHeight(),
		width = 992, rows = 12, most = 60, onClick = Click, onDraw = Draw,
		columns = {
			{ key = "what", title = L.COL_FOR, width = 210, justify = "LEFT", drop = 3, grow = 1 },
			{ key = "have", title = L.COL_CARRIED, width = 90, drop = 1 },
			{ key = "max", title = L.COL_MAX, width = 110, drop = 2 },
			{ key = "best", title = L.COL_BEST, width = 120 },
		},
	}
	list = Skin.Table(page, spec)
	ns.CapChips(list, spec)
	list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -44)
	list:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	function page:Fit(height, width) list:Resize(width, height - 44) end
	page:HookScript("OnHide", function() LetGo() end)
end

local function Shown()
	list.offset = 0
	list.empty:SetText(ns.ShoppingWords("LIST_EMPTY"))
	Gather()
	-- Searched by itself the first time it is shown at this visit, and again for an item added since.
	if not searching and (not searched or Unsearched()) then Search() end
end

local function Closed()
	best, searched, searching, pending = {}, false, false, false
	asked, sent, covered, waited = {}, {}, {}, nil
	if detail.intro then Say() end
end

-- (what the list still lacks, as the merchant's tab and the town line count it)
local function Badge()
	local lack = ns.ShoppingLack and ns.ShoppingLack() or 0
	return lack > 0 and lack or nil
end

ns.AddPage("shopping", L.SHOPPING, Build, Shown, Closed, Badge, "gold")
ns.PageHelp("shopping", function() return ns.ShoppingWords("HELP_SHOPPING") end)

-- The list changed (an item added or taken off): drawn again, the tab's count with it.
function ns.RefreshShopping()
	if list and list:IsVisible() then
		-- (an item added since the last search: searched too)
		if searched and not searching and Unsearched() then Search() else Gather() end
	end
	if ns.RefreshTabs then ns.RefreshTabs() end
	if ns.RefreshList then ns.RefreshList() end
	if ns.RefreshShoppingCard then ns.RefreshShoppingCard() end
end

-- This page shown (a Shift+click on an item then adds it: ShoppingList.lua).
function ns.ShoppingPageShown() return list ~= nil and list:IsVisible() end

-- A Shift+click on an item (your bags, a link) while this page is shown: added, how many asked.
ns.OnShiftItem(function(link)
	local id = ns.ShoppingPageShown() and U.ItemID(link)
	if not id then return false end
	ns.AskShopping(id)
	return true
end)

ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() if list and list:IsVisible() then ReadResults() end end)
ns.Listen("AUCTION_HOUSE_BROWSE_FAILURE", function() if list then LetGo(true) end end)
ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() if pending and list and list:IsVisible() then Search() end end)
-- (item names and bags change in bursts: read again once, an item not on the list ignored)
local regatherSoon = U.Debounce(0.2, function() if list and list:IsVisible() then Gather() end end)
ns.Listen("GET_ITEM_INFO_RECEIVED", function(itemID)
	if list and list:IsVisible() and (itemID == nil or ns.Shopping()[itemID]) then regatherSoon() end
end)
ns.Listen("BAG_UPDATE_DELAYED", function() if list and list:IsVisible() then regatherSoon() end end)
