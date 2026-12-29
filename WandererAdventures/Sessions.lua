local _, ns = ...

-- The play sessions (2026-12-22): from the moment a character is in the world to the moment it leaves, what came into
-- its purse and what left it, and where from. Nothing to start: a session opens by itself, goes on after a /reload or a
-- cut of less than 15 minutes, stops counting its time while AFK. Every change of the purse is written once (PLAYER_MONEY),
-- so the sums are always right; what the game says around it (the coins picked up, a quest handed in, a letter taken, a
-- repair) only tells which line it goes to. What nothing explains stands under "Other". Gold that is only moved (letters
-- and trades between players, the guild's and the warband's banks) is kept apart: neither earned nor spent.
-- The loot is followed too: what is still yours or up for sale is an estimate, never added to the sums; once sold (merchant,
-- auction house), the session of the sale says which dungeon, or which gathering, it came from.
-- Kept in the account's WandererAdventuresBook.sessions:
-- { char, start, last, secs, away, inAt, got = { key = copper }, paid = { key = copper }, moved, n = { key = count },
--   from = { merchant = { origin = copper }, auction = ... }, places = { { name, at, secs, dungeon, map or zone } }, loot = { key = entry } }
-- keys of got: coins, quest, merchant, auction, other, "place:<dungeon>"; of paid: repair, buy, deposit, flight, trainer,
-- postage, other. An origin: "place:<dungeon>" or what was gathered (skin, herb, ore, fish).

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local KEEP = 200 -- sessions kept by character
local BACK = 900 -- seconds away after which it is another session
local SHORT = 120 -- a place crossed in less than this is no line of its own
local EMPTY = 120 -- a session shorter than this, with no money in it, is not kept
local LOOT_KEPT = 60 * 86400 -- how long the loot of a session is followed
local LATE = 3 -- seconds: the purse may change a little before the game says why
local SMALL_POST = 1000 -- (a letter's postage is never more: above it, gold was sent)
local GATHER = { herb = true, ore = true, skin = true, fish = true }
local EVENTS = {
	"PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_LOGOUT", "PLAYER_FLAGS_CHANGED", "PLAYER_CONTROL_GAINED",
	"PLAYER_MONEY", "QUEST_TURNED_IN", "MERCHANT_SHOW", "MERCHANT_CLOSED", "UPDATE_INVENTORY_DURABILITY", "MAIL_SHOW", "MAIL_CLOSED",
	"AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED", "TRADE_SHOW", "TRADE_CLOSED",
	"GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
}

local Sessions = {}
ns.Sessions = Sessions

local frame = CreateFrame("Frame")
local current -- this character's session, open
local entered, listening, hooked = false, false, false
local purse -- what the purse held when last read
local afk = false
local at = {} -- the windows open: merchant, mail, auction, trainer, trade, guild
local since = {} -- when something was last done: quest, taxi, post, trade, merchant left (GetTime)
local hints = {} -- what the game said of a change to come: { sign, key, amount, till, done }
local loose = {} -- changes nothing explained yet: { sign, key, amount, at }
local visit -- at a merchant: { repair (asked, still to be paid), cost, counts (id -> how many before), gain }

local function Now() return ns.Now() end
local function Changed() if ns.BookChanged then ns.BookChanged() end end

function Sessions.On()
	local settings = ns.Settings()
	return ns.BookOn() and settings ~= nil and settings.sessions and true or false
end

local function Store()
	local book = ns.BookStore()
	if type(book.sessions) ~= "table" then book.sessions = {} end
	return book.sessions
end

-- This character's sessions, the newest first.
function Sessions.List()
	local me, list, all = ns.BookMe(), {}, Store()
	for index = #all, 1, -1 do
		if all[index].char == me then list[#list + 1] = all[index] end
	end
	return list
end

function Sessions.Current() return current end

-- Sums --------------------------------------------------------------------------------------------------------------

local function Sum(map)
	local total = 0
	for _, copper in pairs(map or {}) do total = total + (tonumber(copper) or 0) end
	return total
end

function Sessions.Got(session) return Sum(session.got) end
function Sessions.Paid(session) return Sum(session.paid) end
function Sessions.Net(session) return Sum(session.got) - Sum(session.paid) end

-- Its time, the one counting now included (the time away left out).
function Sessions.Secs(session)
	return (tonumber(session.secs) or 0) + (session.inAt and math.max(0, Now() - session.inAt) or 0)
end

-- The time of one of its places, the same way (the last one is where you are).
function Sessions.PlaceSecs(session, place)
	local live = session.inAt and session.places[#session.places] == place and math.max(0, Now() - session.inAt) or 0
	return (tonumber(place.secs) or 0) + live
end

-- Adding ------------------------------------------------------------------------------------------------------------

local function Put(map, key, amount)
	local sum = (map[key] or 0) + amount
	map[key] = sum > 0 and sum or nil
end

-- A change written to its line. "moved": neither earned nor spent. "buyback" and "refund" (spent, given back) undo the
-- line they come from as far as it goes, the rest being a purchase, or gold come back from before.
local function Add(session, sign, key, amount)
	if amount <= 0 then return end
	if key == "moved" then
		session.moved = (session.moved or 0) + sign * amount
	elseif key == "buyback" then
		local undone = math.min(amount, session.got.merchant or 0)
		Put(session.got, "merchant", -undone)
		Put(session.paid, "buy", amount - undone)
	elseif key == "refund" then
		local undone = math.min(amount, session.paid.buy or 0)
		Put(session.paid, "buy", -undone)
		Put(session.got, "other", amount - undone)
	else
		Put(sign > 0 and session.got or session.paid, key, amount)
	end
end

local function Count(session, key) session.n[key] = (session.n[key] or 0) + 1 end

-- Where you are --------------------------------------------------------------------------------------------------------

-- The dungeon or raid you are in, else nil.
local function Dungeon()
	local isIn, kind = Safe(IsInInstance)
	if not (isIn and (kind == "party" or kind == "raid")) then return nil end
	local name, _, _, _, _, _, _, map = Safe(GetInstanceInfo)
	return Clean(name), tonumber(Clean(map))
end

-- Its picture (Skin.PlaceArt): a dungeon's instance, else the zone's map.
local function Pictured(place, map)
	if map then place.map = map
	elseif not place.dungeon then place.zone = tonumber(Clean(Safe(C_Map and C_Map.GetBestMapForUnit, "player"))) end
	return place
end

local function CoinKey()
	local dungeon = Dungeon()
	return dungeon and "place:" .. dungeon or "coins"
end

-- The time run since the last look, given to the session and to its place.
local function Touch(session)
	local now = Now()
	if session.inAt then
		local spent = math.max(0, now - session.inAt)
		session.secs = (session.secs or 0) + spent
		local place = session.places[#session.places]
		if place then place.secs = (place.secs or 0) + spent end
		session.inAt = now
	end
	session.last = now
end

local function LookAround()
	local session = current
	if not session or Clean(Safe(UnitOnTaxi, "player")) then return end -- (what is flown over is no place)
	local dungeon, map = Dungeon()
	local name = dungeon or Clean(Safe(GetRealZoneText)) or Clean(Safe(GetZoneText))
	if type(name) ~= "string" or name == "" then return end
	Touch(session)
	local places = session.places
	local last = places[#places]
	if last and last.name == name then return end
	if last and not last.dungeon and (last.secs or 0) < SHORT then
		table.remove(places)
		local before = places[#places]
		if not before then
			places[1] = Pictured({ name = name, at = last.at, secs = last.secs, dungeon = dungeon and true or nil }, map)
			return
		end
		before.secs = (before.secs or 0) + (last.secs or 0)
		if before.name == name then return end
	end
	places[#places + 1] = Pictured({ name = name, at = Now(), secs = 0, dungeon = dungeon and true or nil }, map)
end

-- The purse -----------------------------------------------------------------------------------------------------------

local function Recent(what, seconds) return since[what] ~= nil and GetTime() - since[what] <= seconds end

-- Said by the game around a change: the line it belongs to. The purse may have changed just before: moved there then.
local function Hint(sign, key, amount, life, done)
	amount = tonumber(Clean(amount))
	if not (current and amount and amount > 0) then return end
	local now = GetTime()
	for index = #loose, 1, -1 do
		local change = loose[index]
		if now - change.at > LATE then
			table.remove(loose, index)
		elseif change.sign == sign and change.amount >= amount then
			change.amount = change.amount - amount
			if change.amount <= 0 then table.remove(loose, index) end
			Put(sign > 0 and current.got or current.paid, change.key, -amount)
			Add(current, sign, key, amount)
			if done then done(amount) end
			return Changed()
		end
	end
	hints[#hints + 1] = { sign = sign, key = key, amount = amount, till = now + life, done = done }
end

-- The part of a change the hints explain, written; what is left of it.
local function Explained(session, sign, amount)
	local now, index = GetTime(), 1
	while index <= #hints do
		local hint = hints[index]
		if hint.till < now then
			table.remove(hints, index)
		elseif hint.sign == sign and hint.amount <= amount then
			table.remove(hints, index)
			amount = amount - hint.amount
			Add(session, sign, hint.key, hint.amount)
			if hint.done then hint.done(hint.amount) end
		else
			index = index + 1
		end
	end
	return amount
end

local function Loose(session, sign, key, amount)
	Add(session, sign, key, amount)
	loose[#loose + 1] = { sign = sign, key = key, amount = amount, at = GetTime() }
end

local function Gain(session, amount)
	amount = Explained(session, 1, amount)
	if amount <= 0 then return end
	if visit then
		visit.gain = visit.gain + amount
		return Add(session, 1, "merchant", amount)
	end
	if at.trade or at.guild or Recent("trade", LATE) then return Add(session, 1, "moved", amount) end
	-- (the last sale's gold, come as the merchant's window had just closed)
	if Recent("merchant", 2) and not ns.Looting() then return Add(session, 1, "merchant", amount) end
	if Recent("quest", LATE) then return Add(session, 1, "quest", amount) end
	Loose(session, 1, ns.Looting() and CoinKey() or "other", amount)
end

local function Spend(session, amount)
	amount = Explained(session, -1, amount)
	if amount <= 0 then return end
	if visit then
		if Clean(Safe(InRepairMode)) == true then return Add(session, -1, "repair", amount) end
		-- (a repair is paid whole: less than its cost gone, a sale came in with it)
		local repair = visit.repair
		visit.repair = 0
		Add(session, -1, "repair", repair)
		if amount >= repair then return Add(session, -1, "buy", amount - repair) end
		visit.gain = visit.gain + repair - amount
		return Add(session, 1, "merchant", repair - amount)
	end
	if at.trade or at.guild or Recent("trade", LATE) then return Add(session, -1, "moved", amount) end
	if Recent("merchant", 2) then return Add(session, -1, "buy", amount) end
	if Recent("taxi", 5) then
		since.taxi = nil
		return Add(session, -1, "flight", amount)
	end
	if at.trainer then
		Count(session, "trainer")
		return Add(session, -1, "trainer", amount)
	end
	if at.auction then return Add(session, -1, Recent("post", 5) and "deposit" or "buy", amount) end
	if at.mail then return Add(session, -1, amount <= SMALL_POST and "postage" or "moved", amount) end
	Loose(session, -1, "other", amount)
end

local function ReadPurse()
	local money = Clean(Safe(GetMoney))
	if type(money) ~= "number" then return end
	local before = purse
	purse = money
	-- (the purse reads empty for a moment as the character comes in or goes: no gain, no loss)
	if not (current and before) or money == before or (before == 0 and Recent("entered", 5)) then return end
	if money > before then Gain(current, money - before) else Spend(current, before - money) end
	Touch(current)
	Changed()
end

-- Loot ----------------------------------------------------------------------------------------------------------------

-- Something looted (Book.lua says it, whatever is counted besides): kept with where it comes from.
function Sessions.Item(link, count, source)
	if not current then return end
	local key, id = ns.BookItemKey(link)
	if not key then return end
	local dungeon = Dungeon()
	local from = dungeon and "place:" .. dungeon or GATHER[source] and source or nil
	local slot = key .. "@" .. (from or "")
	local entry = current.loot[slot]
	if not entry then
		entry = { key = key, id = id, left = 0, from = from }
		current.loot[slot] = entry
	end
	entry.left = entry.left + count
	if not entry.vendor then ns.BookValue(entry, id, link) end
end

function Sessions.Coins(amount) Hint(1, CoinKey(), amount, LATE) end

-- Copies sold: taken from the oldest loot first, and what they fetched (each) written to where they came from.
local function Sold(fits, count, channel, each)
	local list = Sessions.List()
	for index = #list, 1, -1 do
		for slot, entry in pairs(list[index].loot) do
			if count > 0 and fits(entry) then
				local taken = math.min(count, entry.left)
				count, entry.left = count - taken, entry.left - taken
				if entry.left <= 0 then list[index].loot[slot] = nil end
				if entry.from and current then
					local from = current.from[channel] or {}
					current.from[channel] = from
					Put(from, entry.from, math.floor(taken * (each or entry.vendor or 0) + 0.5))
				end
			end
		end
	end
end

local function CountOf(id) return tonumber(Clean(Safe(C_Item and C_Item.GetItemCount or GetItemCount, id))) or 0 end

-- What this character still has of what a session looted: { entry, count, copper }, the dearest first, and the sum. The copies
-- owned (bags, bank, up for sale) are shared between the sessions, the newest served first.
function Sessions.Left(wanted)
	local owned, asked, rows, sum = {}, {}, {}, 0
	local auction = WandererAuction
	for _, entry in pairs(wanted.loot) do
		asked[entry.key] = ns.BookRealPrice(entry.key) or tonumber(entry.probable) or 0
	end
	for _, session in ipairs(Sessions.List()) do
		for _, entry in pairs(session.loot) do
			local each = asked[entry.key] or 0
			if each > 0 then
				local have = owned[entry.key]
				if not have then
					have = tonumber(Clean(Safe(C_Item and C_Item.GetItemCount or GetItemCount, entry.id, true))) or 0
					if Clean(Safe(C_Item and C_Item.IsEquippedItem or IsEquippedItem, entry.id)) then have = have - 1 end
					local listed = auction and auction.Listed and tonumber(Clean(Safe(auction.Listed, tonumber(entry.key) or entry.key)))
					have = math.max(0, have) + (listed or 0)
				end
				local count = math.min(entry.left, have)
				owned[entry.key] = have - count
				if session == wanted and count > 0 then
					rows[#rows + 1] = { entry = entry, count = count, copper = count * each }
					sum = sum + count * each
				end
			end
		end
		if session == wanted then break end
	end
	table.sort(rows, function(a, b)
		if a.copper ~= b.copper then return a.copper > b.copper end
		return tostring(a.entry.key) < tostring(b.entry.key)
	end)
	return rows, sum
end

-- At a merchant ----------------------------------------------------------------------------------------------------------

local function RepairCost() return tonumber(Clean(Safe(GetRepairAllCost))) or 0 end

local function Arrive()
	if visit or not current then return end
	visit = { repair = 0, gain = 0, cost = RepairCost(), counts = {} }
	for _, session in ipairs(Sessions.List()) do
		for _, entry in pairs(session.loot) do
			visit.counts[entry.id] = visit.counts[entry.id] or CountOf(entry.id)
		end
	end
end

local function Depart()
	local done = visit
	visit = nil
	if not (done and current) then return end
	since.merchant = GetTime()
	-- (a sale and the repair paid in one go: the purse only told their difference)
	if done.repair > 0 then
		local cur, max = ns.Durability()
		if cur >= max then
			Add(current, 1, "merchant", done.repair)
			Add(current, -1, "repair", done.repair)
			done.gain = done.gain + done.repair
		end
	end
	if done.gain > 0 then
		for id, before in pairs(done.counts) do
			local gone = before - CountOf(id)
			if gone > 0 then Sold(function(entry) return entry.id == id and (entry.vendor or 0) > 0 end, gone, "merchant") end
		end
	end
	Changed()
end

-- A letter ----------------------------------------------------------------------------------------------------------------

local paidOnDelivery -- (the subject of a letter paid on delivery, as a pattern)

local function OnTakeMoney(index)
	if not current then return end
	local _, _, _, subject, money, _, _, _, _, returned, _, canReply = Safe(GetInboxHeaderInfo, index)
	money, subject = tonumber(Clean(money)), Clean(subject)
	if not money or money <= 0 then return end
	local kind, canceled = U.AuctionLetter(index)
	if kind == "sold" then
		local _, item, _, _, _, _, _, _, _, _, count = Safe(rawget(_G, "GetInboxInvoiceInfo"), index)
		item, count = Clean(item), math.max(1, tonumber(Clean(count)) or 1)
		return Hint(1, "auction", money, 15, function(amount)
			if not current then return end
			Count(current, "auction")
			Sold(function(entry) return item ~= nil and U.ItemName(entry.id) == item end, count, "auction", amount / count)
		end)
	end
	if kind == "outbid" or canceled then return Hint(1, "refund", money, 15) end
	paidOnDelivery = paidOnDelivery or U.FormatPattern(rawget(_G, "COD_PAYMENT"))
	if paidOnDelivery and type(subject) == "string" and subject:match(paidOnDelivery) then return Hint(1, "other", money, 15) end
	Hint(1, (Clean(canReply) or Clean(returned)) and "moved" or "other", money, 15)
end

local function OnTakeItem(index)
	local cod = select(6, Safe(GetInboxHeaderInfo, index))
	Hint(-1, "buy", cod, 15)
end

-- The game's own calls, watched whoever makes them (Wanderer's windows, the game's, another addon's).
local function Hook()
	if hooked or not hooksecurefunc then return end
	hooked = true
	local function Watch(name, fn, home)
		if type((home or _G)[name]) ~= "function" then return end
		local function Run(...) if current then fn(...) end end
		if home then hooksecurefunc(home, name, Run) else hooksecurefunc(name, Run) end
	end
	Watch("RepairAllItems", function(guild)
		if guild then return end
		-- (Wanderer's own repair, done as the merchant opens, may come before this file hears of it)
		if not visit and Clean(Safe(CanMerchantRepair)) then Arrive() end
		if not visit then return end
		local cost = RepairCost()
		visit.repair = cost > 0 and cost or visit.cost
	end)
	Watch("BuybackItem", function(index)
		local _, _, price = Safe(GetBuybackItemInfo, index)
		Hint(-1, "buyback", price, 5)
	end)
	Watch("TakeTaxiNode", function() since.taxi = GetTime() end)
	Watch("TakeInboxMoney", OnTakeMoney)
	Watch("AutoLootMailItem", function(index) OnTakeMoney(index) OnTakeItem(index) end)
	Watch("TakeInboxItem", OnTakeItem)
	Watch("SendMail", function()
		Hint(-1, "moved", Safe(rawget(_G, "GetSendMailMoney")), 15)
		Hint(-1, "postage", Safe(rawget(_G, "GetSendMailPrice")), 15)
	end)
	for _, name in ipairs({ "PostItem", "ConfirmPostItem", "PostCommodity", "ConfirmPostCommodity", "CancelAuction" }) do
		if type(C_AuctionHouse) == "table" then Watch(name, function() since.post = GetTime() end, C_AuctionHouse) end
	end
	if type(C_Bank) == "table" then
		Watch("DepositMoney", function(_, amount) Hint(-1, "moved", amount, 5) end, C_Bank)
		Watch("WithdrawMoney", function(_, amount) Hint(1, "moved", amount, 5) end, C_Bank)
	end
end

-- A session --------------------------------------------------------------------------------------------------------------

local function Idle(session)
	return not next(session.got) and not next(session.paid) and not next(session.loot) and (session.moved or 0) == 0
		and (session.secs or 0) < EMPTY
end

-- The oldest let go past those kept, and the loot of long ago no longer followed.
local function Trim(me)
	local all, count = Store(), 0
	for index = #all, 1, -1 do
		local session = all[index]
		if session.char == me then
			count = count + 1
			if count > KEEP or (session ~= current and Idle(session)) then
				table.remove(all, index)
				count = count - 1
			elseif Now() - (session.last or 0) > LOOT_KEPT then
				session.loot = {}
			end
		end
	end
end

local function CheckAFK()
	local value = Clean(Safe(UnitIsAFK, "player"))
	if value == nil then return end
	value = value and true or false
	if value == afk then return end
	afk = value
	if not current then return end
	if afk then
		Touch(current)
		current.inAt, current.leftAt = nil, Now()
	else
		if current.leftAt then current.away = (current.away or 0) + math.max(0, Now() - current.leftAt) end
		current.inAt, current.leftAt = Now(), nil
	end
	Changed()
end

-- In the world: the session goes on, or another one starts.
local function Begin()
	if current then return end
	local me, now = ns.BookMe(), Now()
	local last = Sessions.List()[1]
	if last and now - (last.last or 0) <= BACK then
		current = last
	else
		current = { char = me, start = now, last = now, secs = 0, away = 0, moved = 0, got = {}, paid = {}, n = {}, from = {}, places = {}, loot = {} }
		local all = Store()
		all[#all + 1] = current
		Trim(me)
	end
	afk = Clean(Safe(UnitIsAFK, "player")) and true or false
	current.inAt, current.leftAt = (not afk) and now or nil, afk and now or nil
	purse = Clean(Safe(GetMoney))
	hints, loose, since = {}, {}, { entered = GetTime() }
end

local function Finish()
	if not current then return end
	visit = nil
	Touch(current)
	if current.leftAt then current.away = (current.away or 0) + math.max(0, Now() - current.leftAt) end
	current.inAt, current.leftAt = nil, nil
end

-- A session taken out of the list by the player (never the one going on).
function Sessions.Forget(session)
	if session == current then return end
	local all = Store()
	for index = #all, 1, -1 do
		if all[index] == session then table.remove(all, index) end
	end
	Changed()
end

-- Events ------------------------------------------------------------------------------------------------------------------

local WINDOWS = {
	MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail" }, AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction" },
	TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer" }, TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade" },
	GUILDBANKFRAME_OPENED = { "guild", true }, GUILDBANKFRAME_CLOSED = { "guild" },
}

local function OnEvent(_, event, ...)
	if event == "PLAYER_ENTERING_WORLD" then
		entered = true
		wipe(at)
		Depart()
		Begin()
		since.entered = GetTime()
		LookAround()
		return Changed()
	end
	if not current then return end
	local shown = WINDOWS[event]
	if shown then
		at[shown[1]] = shown[2]
		if event == "TRADE_CLOSED" then since.trade = GetTime() end
	elseif event == "PLAYER_MONEY" then ReadPurse()
	elseif event == "QUEST_TURNED_IN" then
		local _, _, money = ...
		Count(current, "quest")
		since.quest = GetTime()
		Hint(1, "quest", money, 5)
	elseif event == "MERCHANT_SHOW" then Arrive()
	elseif event == "MERCHANT_CLOSED" then Depart()
	elseif event == "UPDATE_INVENTORY_DURABILITY" then
		if visit then visit.cost = RepairCost() end
	elseif event == "ZONE_CHANGED_NEW_AREA" then
		LookAround()
		Changed()
	elseif event == "PLAYER_CONTROL_GAINED" then
		-- (landed: the game says so a moment before it is true)
		C_Timer.After(1, function()
			LookAround()
			Changed()
		end)
	elseif event == "PLAYER_FLAGS_CHANGED" then
		if (...) == "player" then CheckAFK() end
	elseif event == "PLAYER_LOGOUT" then Finish()
	else
		local guild = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
		if guild and (...) == guild then at.guild = event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or nil end
	end
end
frame:SetScript("OnEvent", OnEvent)

-- On or off with the book and its own option: off, nothing is heard and the session stops where it is.
function Sessions.Listen()
	local on = Sessions.On()
	if on == listening then return end
	listening = on
	U.Hear(frame, EVENTS, on and true or false)
	if on then
		Hook()
		if entered or Safe(IsLoggedIn) then
			entered = true
			Begin()
			LookAround()
		end
	else
		Finish()
		current, purse = nil, nil
		wipe(at)
	end
	Changed()
end

-- The sums of the last days (seven by default): net, time, how many sessions, and the line that brought in the most.
function Sessions.Lately(days)
	local from, net, secs, count, lines = Now() - (days or 7) * 86400, 0, 0, 0, {}
	for _, session in ipairs(Sessions.List()) do
		if (session.last or 0) >= from then
			net, secs, count = net + Sessions.Net(session), secs + Sessions.Secs(session), count + 1
			for key, copper in pairs(session.got) do lines[key] = (lines[key] or 0) + copper end
		end
	end
	local best
	for key, copper in pairs(lines) do
		if key ~= "other" and (not best or copper > lines[best] or (copper == lines[best] and key < best)) then best = key end
	end
	return { net = net, secs = secs, count = count, best = best, bestCopper = best and lines[best] or 0 }
end
