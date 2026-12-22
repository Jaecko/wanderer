local _, ns = ...
local L = ns.L

-- Making room, from the items' verdict (ItemVerdict.lua):
-- * Bags full: when the game says your bags are full (loot, a quest's reward, a purchase), a card lists what you
--   could let go, the least useful first, each with its reason. A click on one sells it at a merchant, else asks
--   the game's own question to destroy it: nothing goes without your click. Never in a fight (after it), once a
--   minute at most, the card's last line turns it off (option world.bagsFull).
-- * The guard: an item that still has a use, sold by hand at a merchant, is named in a notice with its use, a click
--   buys it back; about to be destroyed, a notice says what it is still for, and Wanderer no longer writes the
--   destroy word for you there (hands.easyDestroy). Wanderer's own junk sale is never questioned. (option
--   world.itemGuard)

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local MOST = 8 -- items offered on the card
local AGAIN = 60 -- seconds between two cards
local KEEP_ABOVE = 75 -- worth keeping this much or more: never offered
local GUARD_WEIGHT = 55 -- a use this strong makes the guard speak
local HOME = { "TOPLEFT", UIParent, "BOTTOMRIGHT", -720, 550 } -- the card's first place: beside the loot feed, over the conversation scene

local function World() local db = ns.db return db and db.enabled and db.world or nil end
local function CardOn() local w = World() return w ~= nil and w.bagsFull ~= false end
local function GuardOn() local w = World() return w ~= nil and w.itemGuard ~= false end
ns.GuardOn = GuardOn

local lastCard = -AGAIN
local anchor

-- What could go, the least useful first: { bag, slot, id, link, count, worth, reason, icon, name }.
function ns.RoomCandidates()
	local list, seen = {}, {}
	U.EachBagItem(function(bag, slot, info)
		local id, link = Clean(info.itemID), Clean(info.hyperlink)
		if not id or seen[id] then return end
		seen[id] = true
		-- (what can be neither sold nor destroyed: a quest's, a locked one)
		if Clean(info.isLocked) then return end
		local worth, reasons = ns.ItemWorthKeeping({ id = id, link = link, bag = bag, slot = slot })
		if worth >= KEEP_ABOVE then return end
		local first = reasons[1]
		list[#list + 1] = { bag = bag, slot = slot, id = id, link = link, count = Clean(info.stackCount) or 1, worth = worth,
			reason = first and first.text or L.ROOM_NO_USE_KNOWN, icon = Clean(info.iconFileID),
			name = U.ItemName(id) or link or ("#" .. id), quality = Clean(info.quality) or 1,
			price = U.SellPrice(id) or 0 }
	end)
	table.sort(list, function(a, b)
		if a.worth ~= b.worth then return a.worth < b.worth end
		-- (as useless: the cheapest first)
		return a.price * a.count < b.price * b.count
	end)
	return list
end

-- An open merchant that buys (some only repair, or sell).
local function Buyer() return ns.IsMerchantOpen() and ns.MerchantBuys() end

-- Sold at an open merchant, else the game's own question to destroy it (the item taken in hand).
local function LetGo(entry)
	if InCombatLockdown() then return end
	if entry.price > 0 and Buyer() and ns.SellItems({ entry }) then return end
	local container = C_Container or {}
	if ClearCursor then ClearCursor() end
	Safe(container.PickupContainerItem, entry.bag, entry.slot)
	local kind, id = Safe(GetCursorInfo)
	if Clean(kind) ~= "item" then return end
	if Clean(id) ~= entry.id then
		-- (the bags moved since the card was shown: never another item; the list made again)
		if ClearCursor then ClearCursor() end
		return ns.ShowRoom(true)
	end
	if StaticPopup_Show then
		-- (the game's own question, its own word to type when the item is worth it)
		local which = (entry.quality or 1) >= 2 and "DELETE_GOOD_ITEM" or "DELETE_ITEM"
		StaticPopup_Show(which, entry.link or entry.name)
	end
end

local function Anchor()
	if anchor then return anchor end
	anchor = CreateFrame("Frame", nil, UIParent)
	anchor:SetSize(1, 1)
	anchor:SetPoint(unpack(HOME))
	-- (where this character put it: the placing mode, Place.lua)
	if ns.PlaceApply then ns.PlaceApply("roomCard", anchor) end
	return anchor
end

-- The card of what could go (asked: shown whatever the minute; nothing to offer: said once).
function ns.ShowRoom(asked)
	if not (asked or CardOn()) then return end
	if InCombatLockdown() then return U.AfterFight("bagsFull", function() ns.ShowRoom(asked) end) end
	local list = ns.RoomCandidates()
	if not list[1] then
		if asked then ns.Toast(L.ROOM_TITLE, L.ROOM_NOTHING) end
		return
	end
	local merchant = Buyer()
	local rows = {}
	for index = 1, math.min(MOST, #list) do
		local entry = list[index]
		local count = entry.count > 1 and (" ×" .. entry.count) or ""
		local icon = entry.icon and ("|T%s:16:16:0:0|t "):format(entry.icon) or ""
		local r, g, b = U.QualityColor(entry.quality)
		local name = r and U.Colorize(entry.name, r, g, b) or entry.name
		rows[#rows + 1] = { text = icon .. name .. count, hint = entry.reason,
			right = merchant and entry.price > 0 and U.Coins(entry.price * entry.count) or nil,
			onClick = function() LetGo(entry) end }
	end
	rows[#rows + 1] = { text = L.ROOM_OFF, role = "muted", onClick = function()
		ns.ChangeEverywhere(function() ns.db.world.bagsFull = false end)
		ns.Toast(L.ROOM_TITLE, L.ROOM_OFF_DONE)
	end }
	lastCard = GetTime()
	local foot, more = merchant and L.ROOM_FOOT_MERCHANT or L.ROOM_FOOT, #list - MOST
	if more > 0 then foot = foot .. "  " .. L.PLAY_MORE:format(more) end
	ns.Skin.ActionCard(Anchor(), { title = L.ROOM_TITLE, rows = rows, width = 360, foot = foot })
end

local function Full(message)
	if not (CardOn() and message) then return end
	if message ~= ERR_INV_FULL and message ~= _G.ERR_BAG_FULL then return end
	if GetTime() - lastCard < AGAIN then return end
	ns.ShowRoom(false)
end

-- The guard ------------------------------------------------------------------------------------------------------

-- An item that still has a use strong enough to be said, and its reason (nil: none).
function ns.StillUseful(item)
	local useful, reasons = ns.ItemUseful(item)
	local first = reasons[1]
	if useful and first and (first.weight or 0) >= GUARD_WEIGHT then return first end
	return nil
end

-- What the merchant would give back: how many, and which (once full, the oldest leaves as another comes).
local buybacks, bought
local function ReadBuybacks()
	local links = {}
	buybacks = tonumber(Clean(Safe(_G.GetNumBuybackItems))) or 0
	for index = 1, buybacks do links[index] = Clean(Safe(_G.GetBuybackItemLink, index)) or "?" end
	bought = table.concat(links)
end

-- A sale: the buyback list grew, or changed while full; its newest line still useful (and not Wanderer's own junk sale):
-- said, a click buys it back.
local function Sold()
	local before, was = buybacks, bought
	ReadBuybacks()
	local count = buybacks
	local sold = before and (count > before or (count == before and count >= (_G.BUYBACK_ITEMS_PER_PAGE or 12) and bought ~= was))
	if not (sold and GuardOn()) then return end
	if ns.IsSellingJunk and ns.IsSellingJunk() then return end
	local link = Clean(Safe(_G.GetBuybackItemLink, count))
	local id = link and U.ItemID(link)
	local reason = id and ns.StillUseful({ id = id, link = link })
	if not reason then return end
	ns.Toast(L.GUARD_SOLD_TITLE, L.GUARD_SOLD:format(link, reason.text), { kind = "itemGuard", kindName = L.GUARD_KIND,
		hint = L.GUARD_BUY_BACK, onClick = function()
			-- (the same line still there: bought back; the merchant gone: said)
			local index
			for at = 1, tonumber(Clean(Safe(_G.GetNumBuybackItems))) or 0 do
				if Clean(Safe(_G.GetBuybackItemLink, at)) == link then index = at end
			end
			if index and ns.IsMerchantOpen and ns.IsMerchantOpen() then Safe(_G.BuybackItem, index) else ns.Toast(L.GUARD_SOLD_TITLE, L.GUARD_TOO_LATE) end
		end })
end

-- The game asks to destroy the item in hand: still useful, said (and the word left for you to type).
function ns.GuardDestroy()
	if not GuardOn() then return false end
	local kind, id, link = Safe(GetCursorInfo)
	if Clean(kind) ~= "item" then return false end
	id, link = Clean(id), Clean(link)
	local reason = ns.StillUseful({ id = id, link = link })
	if not reason then return false end
	ns.Toast(L.GUARD_DESTROY_TITLE, L.GUARD_DESTROY:format(link or U.ItemName(id) or "?", reason.text), { kind = "itemGuard",
		kindName = L.GUARD_KIND, tone = "warn" })
	return true
end

function ns.InitRoom()
	-- (the card hangs from its anchor: placed with the other pieces of the screen, its usual size shown)
	ns.Placeable({ key = "roomCard", label = function() return L.PLACING_ROOM end, frame = function() return anchor end,
		size = { 360, 240 }, live = false, scale = function() return ns.db and ns.Skin.Scale() or 1 end,
		default = { HOME[1], HOME[3], HOME[4], HOME[5] }, enabled = CardOn })
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "UI_ERROR_MESSAGE", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED" }) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", function(_, event, a, b)
		if event == "UI_ERROR_MESSAGE" then
			Full(Clean(b) or Clean(a))
		elseif event == "MERCHANT_SHOW" then
			ReadBuybacks()
		elseif event == "MERCHANT_UPDATE" then
			Sold()
		else
			buybacks, bought = nil, nil
		end
	end)
	if StaticPopup_Show then
		hooksecurefunc("StaticPopup_Show", function(which)
			if which == "DELETE_ITEM" or which == "DELETE_GOOD_ITEM" or which == "DELETE_QUEST_ITEM" or which == "DELETE_GOOD_QUEST_ITEM" then
				ns.GuardDestroy()
			end
		end)
	end
end
