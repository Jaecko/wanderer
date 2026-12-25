local _, ns = ...
local L = ns.L

-- Gear: what the auction house sells that is better than what you wear, for what you play, laid out as your
-- character sheet. One look at the whole auction house (the game allows it once every quarter of an hour, for the
-- whole game; a look another addon asked is read too), then each piece you can wear weighed by Wanderer's own
-- judgment, the one of its tooltips and of the bags' arrows: your choice of play (a branch of your talents, a feral
-- druid's bear or cat, a Pawn scale). Each place of the sheet shows one piece: the biggest gain you can buy now
-- (under your price ceiling, the gold you carry if you want it so), its gain on its icon, its price. A place
-- without one says why: nothing better on sale, from what price, from what level, better already in your bags, or the
-- hand a two-handed weapon takes.
-- A place chosen: its piece on the right (what it replaces, what it costs in the end) and the other choices
-- there; your character wears it on the model while the pointer is over it. A purchase looks at the piece's
-- auctions first: the price checked, asked, then bought (the game wants your click).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local AH = ns.AH

local SCAN_EVERY = 15 * 60 -- seconds between two looks at the whole auction house (the game's rule)
local BATCH = 400 -- auctions read at a time
local WEIGH_WAIT, WEIGH_STEP = 45, 2 -- seconds the pieces the game has not told enough of yet are waited for before the result
local LOAD_WAIT, LOAD_STEP = 30, 2 -- seconds the items the game did not know yet are waited for, asked again every
local ARMOR_CLASS, WEAPON_CLASS = 4, 2
local CARD_W, CARD_H, CARD_GAP = 196, 42, 6 -- a place of the sheet (CARD_W: at the first size; wider with the room)
-- (two lines of very large words are taller than a place: as much taller)
local function Tall() return math.max(CARD_H, math.floor(33 * Skin.TextScale())) end
local DOLL_W, SIDE_LEAST = 640, 270 -- the sheet's width at first (two columns, the model between them), the least of the piece chosen beside it
local SHEET_LEAST, SHEET_MOST, SHEET_TOP = 556, 960, 86 -- the sheet's width within these; where it begins under the filters
local OTHERS_MOST = 6 -- other choices listed for a place (more of them: a page of them, the last line to the next page)
local VALUE_FLOOR = 0.5 -- the best value: only among pieces bringing at least this share of the biggest gain
local LEAST_GAIN = 0.5 -- percent: under it, as good as what you wear (Wanderer's own threshold)

local PLACE = { INVTYPE_ROBE = "INVTYPE_CHEST", INVTYPE_RANGEDRIGHT = "INVTYPE_RANGED" }

-- The sheet: its places, as the game's character sheet lays them (shirt and tabard aside). Each: the kinds of
-- pieces that go there, the slot worn (what it replaces), its name.
local function Place(key, slot, kinds, name) return { key = key, slot = slot, kinds = kinds, name = name } end
local LEFT = {
	Place("head", 1, { "INVTYPE_HEAD" }, "INVTYPE_HEAD"), Place("neck", 2, { "INVTYPE_NECK" }, "INVTYPE_NECK"),
	Place("shoulder", 3, { "INVTYPE_SHOULDER" }, "INVTYPE_SHOULDER"), Place("back", 15, { "INVTYPE_CLOAK" }, "INVTYPE_CLOAK"),
	Place("chest", 5, { "INVTYPE_CHEST" }, "INVTYPE_CHEST"), Place("wrist", 9, { "INVTYPE_WRIST" }, "INVTYPE_WRIST"),
}
local RIGHT = {
	Place("hand", 10, { "INVTYPE_HAND" }, "INVTYPE_HAND"), Place("waist", 6, { "INVTYPE_WAIST" }, "INVTYPE_WAIST"),
	Place("legs", 7, { "INVTYPE_LEGS" }, "INVTYPE_LEGS"), Place("feet", 8, { "INVTYPE_FEET" }, "INVTYPE_FEET"),
	Place("finger1", 11, { "INVTYPE_FINGER" }, "INVTYPE_FINGER"), Place("finger2", 12, { "INVTYPE_FINGER" }, "INVTYPE_FINGER"),
	Place("trinket1", 13, { "INVTYPE_TRINKET" }, "INVTYPE_TRINKET"), Place("trinket2", 14, { "INVTYPE_TRINKET" }, "INVTYPE_TRINKET"),
}
local BOTTOM = {
	Place("main", 16, { "INVTYPE_2HWEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPON" }, "INVTYPE_WEAPONMAINHAND"),
	Place("off", 17, { "INVTYPE_WEAPONOFFHAND", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE", "INVTYPE_WEAPON" }, "INVTYPE_WEAPONOFFHAND"),
	Place("ranged", 18, { "INVTYPE_RANGED", "INVTYPE_THROWN", "INVTYPE_RELIC" }, "INVTYPE_RANGED"),
}
local PLACES = {}
for _, column in ipairs({ LEFT, RIGHT, BOTTOM }) do
	for _, place in ipairs(column) do PLACES[#PLACES + 1] = place end
end
-- (two places for the same kind: the weaker of the two pieces worn there is the one replaced first)
local PAIR = { finger2 = "finger1", trinket2 = "trinket1" }

-- Kept for this character: the filters.
local function Prefs()
	local mine = ns.Mine()
	mine.gear = type(mine.gear) == "table" and mine.gear or {}
	local prefs = mine.gear
	if prefs.afford == nil then prefs.afford = true end
	prefs.cap = tonumber(prefs.cap) or 0
	if prefs.weapons ~= "one" and prefs.weapons ~= "two" then prefs.weapons = "both" end
	-- (what each place shows: the best value for the gold, as levelling wants it, or the biggest gain)
	if prefs.mode ~= "gain" then prefs.mode = "value" end
	return prefs
end

-- When the whole auction house was last looked at (for the whole account: the game counts it so).
local function LastScan() return tonumber(ns.DB().gearScanAt) or 0 end
local function NextScanIn() return math.max(0, LastScan() + SCAN_EVERY - time()) end
ns.GearNextScanIn = NextScanIn

-- The look ------------------------------------------------------------------------------------------------------

local scan = { state = nil, read = 0, total = 0, pending = {}, byLink = {}, at = nil }
local Judge, Draw -- (below)

local function Me() return Clean(Safe(UnitName, "player")) end

-- A piece of gear, by the game's quick answer: its kind (its place's), or nil (not gear, not worn).
local function GearKind(item)
	local _, _, _, equip, _, class = U.ItemInstant(item)
	equip, class = Clean(equip), Clean(class)
	if not (equip and U.EQUIP_SLOTS[equip]) then return nil end
	if class ~= ARMOR_CLASS and class ~= WEAPON_CLASS then return nil end
	return PLACE[equip] or equip
end

-- One auction read: kept when it is gear sold at once, by itself, not yours (the cheapest of each piece).
-- first: read for the first time (what the page of where the money is needs noted then, once each: Gold.lua).
local function Take(index, first)
	local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAll = Safe(AH.GetReplicateItemInfo, index)
	count, buyout, itemID, owner = Clean(count), Clean(buyout), Clean(itemID), Clean(owner)
	if not (itemID and buyout and buyout > 0 and count and count > 0) then return end
	if first and scan.wanted and scan.wanted[itemID] and not (owner and owner == Me()) then
		local offers = scan.offers[itemID] or {}
		scan.offers[itemID] = offers
		offers[#offers + 1] = { math.floor(buyout / count + 0.5), count }
	end
	if count ~= 1 then return end
	if not GearKind(itemID) then return end
	if owner and owner == Me() then return end
	if not Clean(hasAll) then
		scan.pending[#scan.pending + 1] = index
		U.LoadItem(itemID)
		return
	end
	local link = Clean(Safe(AH.GetReplicateItemLink, index))
	if type(link) ~= "string" then return end
	local known = scan.byLink[link]
	if known then
		known.offers = known.offers + 1
		if buyout < known.buyout then known.buyout = buyout end
	else
		scan.byLink[link] = { link = link, id = itemID, buyout = buyout, offers = 1 }
	end
end

-- What a look found, kept for this character: the pieces it can wear, their price, until the next look. Closed by
-- mistake, a reload, another day: the sheet comes back as it was, its age said (the price is checked at the purchase
-- anyway). A day old, let go: the auction house has changed too much.
local KEPT_FOR = 24 * 3600
local function Save()
	local list = {}
	-- (only what is better for you, or was for another way of play tried since the look: a few hundred lines, not the
	-- whole auction house; and what the game has not told yet, to be weighed once it has)
	for _, piece in pairs(scan.byLink) do
		if piece.better or piece.unknown then
			list[#list + 1] = piece.link .. "	" .. piece.id .. "	" .. piece.buyout .. "	" .. piece.offers
		end
	end
	ns.Mine().gearScan = { at = scan.at, partial = scan.partial, list = list }
end
-- (what was kept: its pieces by link, and its record; nil when there is none, or a day old)
local function Kept()
	local kept = ns.Mine().gearScan
	if type(kept) ~= "table" or type(kept.list) ~= "table" or not tonumber(kept.at) then return nil end
	if time() - kept.at > KEPT_FOR then
		ns.Mine().gearScan = nil
		return nil
	end
	local byLink = {}
	for _, line in ipairs(kept.list) do
		local link, id, buyout, offers = tostring(line):match("^(.-)	(%d+)	(%d+)	(%d+)$")
		if link then
			byLink[link] = { link = link, id = tonumber(id), buyout = tonumber(buyout), offers = tonumber(offers), better = true }
		end
	end
	return byLink, kept
end

local function Restore()
	if scan.at or scan.state then return end
	local byLink, kept = Kept()
	if not byLink then return end
	scan.byLink = byLink
	scan.at, scan.partial, scan.state = kept.at, kept.partial, "weighing"
	scan.weighingSince, scan.weighStart = GetTime(), nil
end
ns.GearRestore = Restore -- (tests)

-- The looks a day old let go, every character's: one not played since would keep its own for good (over a megabyte).
function ns.GearForgetOld()
	local characters = ns.DB().characters
	for _, mine in pairs(type(characters) == "table" and characters or {}) do
		local kept = type(mine) == "table" and mine.gearScan
		if kept and not (type(kept) == "table" and tonumber(kept.at) and time() - kept.at <= KEPT_FOR) then mine.gearScan = nil end
	end
end

-- The pieces of the last look worth weighing (the page never opened since: those kept), and when it was; nil when there is
-- none of less than a day.
function ns.GearLastLook()
	local byLink, at = scan.byLink, scan.at
	-- (a new look under way: the last one stands until it is done)
	if not at or time() - at > KEPT_FOR or (scan.state and scan.state ~= "done" and scan.state ~= "weighing") then
		local kept
		byLink, kept = Kept()
		at = kept and kept.at
	end
	if not at then return nil end
	local list = {}
	for _, piece in pairs(byLink) do if piece.better then list[#list + 1] = piece end end
	return list, at
end

-- The prices of a whole read kept: the cheapest of each, and the market's value of the day.
local function KeepPrices()
	for id, offers in pairs(scan.offers or {}) do
		table.sort(offers, function(a, b) return a[1] < b[1] end)
		ns.Remember(id, offers[1][1])
		ns.RememberMarket(id, ns.MarketValue(offers))
	end
	scan.offers, scan.wanted = nil, nil
	if ns.Gold then ns.Gold.Again() end
end

local function Finish(partial)
	KeepPrices()
	-- (the items the game did not know yet: read again once loaded, the others left out)
	local late = scan.pending
	scan.pending = {}
	for _, index in ipairs(late) do
		if Clean(select(18, Safe(AH.GetReplicateItemInfo, index))) then Take(index) end
	end
	-- (then weighed until every piece is known, or the wait is over: one result, never one that changes after)
	scan.state, scan.at, scan.partial = "weighing", time(), partial and math.floor(scan.read / math.max(scan.total, 1) * 100) or nil
	scan.weighingSince, scan.weighStart = GetTime(), nil
	ns.GearWeigh()
end

-- The items the game did not know yet: those it knows now taken, the others asked again, a little at a time, until
-- all are known or the wait is over (the rest left out then).
function ns.GearWaitItems()
	if scan.state ~= "loading" then return end
	local still = {}
	for _, index in ipairs(scan.pending) do
		local itemID = Clean(select(17, Safe(AH.GetReplicateItemInfo, index)))
		if Clean(select(18, Safe(AH.GetReplicateItemInfo, index))) then
			Take(index)
		elseif itemID then
			still[#still + 1] = index
			U.LoadItem(itemID)
		end
	end
	scan.pending = still
	if Draw then Draw() end
	if not still[1] or GetTime() - (scan.loadingSince or 0) >= LOAD_WAIT then return Finish() end
	C_Timer.After(LOAD_STEP, ns.GearWaitItems)
end

local function ReadFrom(start)
	if scan.state ~= "reading" then return end
	local last = math.min(start + BATCH, scan.total) - 1
	for index = start, last do Take(index, true) end
	scan.read = last + 1
	if Draw then Draw() end
	if scan.read >= scan.total then
		if scan.pending[1] then
			scan.state, scan.loadingSince, scan.loadStart = "loading", GetTime(), #scan.pending
			C_Timer.After(LOAD_STEP, ns.GearWaitItems)
		else
			Finish()
		end
		return
	end
	C_Timer.After(0.01, function() ReadFrom(scan.read) end)
end

-- A look under way: asked, read, items waited for, weighed. The sheet waits for the end (one result).
local function Busy()
	local state = scan.state
	return state == "asking" or state == "reading" or state == "loading" or state == "weighing"
end
ns.GearBusy = Busy

-- The game's answer. It is sent again and again while the game loads the items of a look: only the first one
-- counts. Ours (a click): read. One another addon asked (Auctionator's full scan): read once, only while nothing
-- was read yet, and never on our clock (the quarter of an hour counts from our own looks).
local function Answered()
	scan.answers = (scan.answers or 0) + 1
	if scan.state == "reading" or scan.state == "loading" then return end
	if scan.state ~= "asking" and (scan.at or scan.state == "done") then return end
	scan.total = Clean(Safe(AH.GetNumReplicateItems)) or 0
	scan.state, scan.read, scan.byLink, scan.pending = "reading", 0, {}, {}
	scan.wanted, scan.offers = ns.Gold and ns.Gold.Wanted(), {}
	ReadFrom(0)
end

-- The look asked (a click): once every quarter of an hour, said when it is too soon.
local function Scan(_, mouse)
	if Busy() then return end
	if not (ns.AtAuction() and AH.ReplicateItems) then return end
	local wait = NextScanIn()
	-- (Shift held, or a controller's top button: tried all the same; the game itself says no by not answering, said
	-- after a minute)
	if wait > 0 and not (mouse == "RightButton" or U.PadShiftDown()) then
		return W.Print(U.PadWords(L, "GEAR_TOO_SOON"):format(math.ceil(wait / 60)))
	end
	ns.DB().gearScanAt = time()
	scan.state, scan.askedAt = "asking", time()
	Safe(AH.ReplicateItems)
	-- (no answer: let go, the button back)
	C_Timer.After(60, function()
		if scan.state == "asking" then
			scan.state = nil
			W.Print(L.GEAR_NO_ANSWER)
			if Draw then Draw() end
		end
	end)
	if Draw then Draw() end
end
ns.GearScan = Scan -- (tests)

ns.Listen("REPLICATE_ITEM_LIST_UPDATE", Answered)

-- Weighed --------------------------------------------------------------------------------------------------------

local judged = {} -- each piece better than what you wear: { link, id, kind, gain, buyout, net, level, ... }
local inBags = {} -- the same for the pieces of your bags
local unknowns = 0 -- how many the game has not told enough of yet

local function ItemFacts(link)
	local info = { Safe(C_Item and C_Item.GetItemInfo or GetItemInfo, link) }
	return Clean(info[1]), Clean(info[3]), Clean(info[5]), Clean(info[10]), Clean(info[11])
end

-- A piece weighed: what it brings, or nil when it is no better; true then when the game has not told enough of it yet
-- (Wanderer asks it, and says when it knows: weighed again).
local BETTER = { better = true, new = true, useful = true }
local function Weigh(link, id)
	local state = W.UpgradeVerdict(link)
	local gain = BETTER[state] and W.UpgradeGain(link)
	if not gain then return nil, state == "unknown" end
	local name, quality, level, icon, sell = ItemFacts(link)
	return { link = link, id = id, kind = GearKind(link) or GearKind(id), gain = gain, level = level or 1, name = name or "?",
		quality = quality or 1, icon = icon, sell = sell or 0, score = W.UpgradeScore(link) or 0 }
end

-- All weighed: the result, kept and shown.
local function Weighed()
	judged, unknowns = {}, 0
	for _, piece in pairs(scan.byLink) do
		if piece.unknown then unknowns = unknowns + 1 end
		if piece.found then judged[#judged + 1] = piece.found end
	end
	if scan.state == "weighing" then
		scan.weighStart = math.max(scan.weighStart or 0, unknowns)
		if unknowns == 0 or GetTime() - (scan.weighingSince or 0) >= WEIGH_WAIT then
			scan.state = "done"
			W.GearSourceChanged("auction")
		end
	end
	-- (kept as soon as it is read, then once it is done: not at each turn between)
	if scan.at and (scan.state ~= "weighing" or scan.savedFor ~= scan.at) then
		scan.savedFor = scan.at
		Save()
	end
	-- What your bags already hold, worth as much (never suggested to buy what you own better).
	inBags = {}
	U.EachBagItem(function(_, _, info)
		local link = Clean(info.hyperlink)
		inBags[#inBags + 1] = link and GearKind(link) and Weigh(link, Clean(info.itemID)) or nil
	end)
	if Draw then Draw() end
end

local function WeighPiece(piece)
	local found, unknown = Weigh(piece.link, piece.id)
	piece.unknown, piece.found, piece.weighed = unknown, found, not unknown
	if found then
		piece.better = true
		found.buyout, found.offers, found.net = piece.buyout, piece.offers, math.max(0, piece.buyout - found.sell)
	end
end

-- What a piece is weighed against: other gear worn, another level or way of play, and every piece is weighed again.
local function Against()
	local parts = { tostring(Clean(Safe(UnitLevel, "player"))), tostring(W.PlayChoice()) }
	local links = U.WornLinks("player")
	for slot = 1, 19 do parts[#parts + 1] = tostring(links[slot] or "") end
	return table.concat(parts, "|")
end

-- Every piece weighed (while the game still tells them: only those not known yet). A whole auction house is thousands
-- of pieces: a few each frame, the game never held. Asked again meanwhile: done once more after, never cut short.
-- after: called once it is done.
local PER_FRAME = 150
local weighing -- the weighing under way: { list, at, again, after }
function Judge(after)
	if weighing then
		weighing.again, weighing.after = true, after or weighing.after
		return
	end
	local against = Against()
	local all = scan.state ~= "weighing" or against ~= scan.against
	scan.against = against
	local list = {}
	for _, piece in pairs(scan.byLink) do if all or not piece.weighed then list[#list + 1] = piece end end
	local run = { list = list, at = 0, after = after }
	weighing = run
	local function Step()
		local stop = math.min(#list, run.at + PER_FRAME)
		while run.at < stop do
			run.at = run.at + 1
			WeighPiece(list[run.at])
		end
		if run.at < #list then return C_Timer.After(0, Step) end
		weighing = nil
		Weighed()
		if run.again then Judge(run.after) elseif run.after then run.after() end
	end
	Step()
end
ns.GearJudge = function() Judge() return judged end -- (tests)

-- Weighed again every two seconds while the game tells the pieces it did not know (Wanderer asks them), until done.
function ns.GearWeigh()
	if scan.state ~= "weighing" then return end
	Judge(function()
		if scan.state ~= "weighing" or scan.turn then return end
		scan.turn = true -- (one turn waiting at a time, however often the page is opened)
		C_Timer.After(WEIGH_STEP, function()
			scan.turn = nil
			ns.GearWeigh()
		end)
	end)
end
ns.GearJudged = function() return judged end

-- (links: what U.WornLinks gave already, to read it once for many places)
local function Worn(place, links) return (links or U.WornLinks("player"))[place.slot] end

-- A piece better than another for the same place: more gain; on a place left empty, where all are "new", more worth.
local function Beats(piece, other)
	if piece.gain ~= other.gain then return piece.gain > other.gain end
	return piece.gain >= 100 and piece.score > other.score
end

local function Goes(kind, place, prefs, dual)
	local fits = false
	for _, each in ipairs(place.kinds) do if each == kind then fits = true end end
	if not fits then return false end
	-- (which weapons you want: both, one hand and the other, or two hands)
	if place.key == "main" and prefs.weapons == "one" and kind == "INVTYPE_2HWEAPON" then return false end
	if place.key == "main" and prefs.weapons == "two" and kind ~= "INVTYPE_2HWEAPON" then return false end
	if place.key == "off" and prefs.weapons == "two" then return false end
	if place.key == "off" and kind == "INVTYPE_WEAPON" and not dual then return false end
	return true
end

-- Each place of the sheet: its piece, or why none ({ place, pick, state, note, others }).
-- state: "pick", "bags" (better in your bags), "budget" (from a price), "level" (from a level), "hands" (the two-handed
-- weapon takes it), "none".
local overrides = {} -- place key -> a link chosen among its other choices
local function Picks()
	local prefs = Prefs()
	local money = U.Money()
	local most = math.huge
	if prefs.afford then most = money end
	if prefs.cap > 0 then most = math.min(most, prefs.cap) end
	local level = Clean(Safe(UnitLevel, "player")) or 60
	local dual = Clean(Safe(_G.CanDualWield)) and true or false
	-- What is worn at each place, weighed, and all of it.
	local worn, whole, order = {}, 0, {}
	local links = U.WornLinks("player")
	for index, place in ipairs(PLACES) do
		local link = Worn(place, links)
		worn[place.key] = link and { kind = GearKind(link), score = W.UpgradeScore(link) or 0 } or nil
		whole = whole + (link and worn[place.key].score or 0)
		order[index] = place
	end
	-- The two rings, the two trinkets: the place of the weaker one first (an empty one above all). Its first choice
	-- takes it: the other place is then weighed against what stays worn there, never against the weaker one again.
	local before = { off = "main" } -- place -> the one served before it
	for index = 2, #order do
		local one, two = order[index - 1], order[index]
		if PAIR[two.key] == one.key then
			if (worn[two.key] and worn[two.key].score or -1) < (worn[one.key] and worn[one.key].score or -1) then
				order[index - 1], order[index] = two, one
			end
			before[order[index].key] = order[index - 1].key
		end
	end
	-- What a piece brings at this very place (Wanderer's own gain is against the weaker of the two places it may go).
	local hands = dual and worn.main ~= nil and worn.main.kind ~= "INVTYPE_2HWEAPON"
	local function At(piece, place)
		local there, weapon = worn[place.key], piece.kind == "INVTYPE_WEAPON"
		local own = (before[place.key] and place.key ~= "off") or (weapon and hands and (place.key == "main"
			or (there and (there.kind == "INVTYPE_WEAPON" or there.kind == "INVTYPE_WEAPONOFFHAND"))))
		if not (own and there and whole > 0) then return piece end
		local gain = math.floor((piece.score - there.score) / whole * 1000 + 0.5) / 10
		if gain < LEAST_GAIN then return nil end
		local here = {}
		for key, value in pairs(piece) do here[key] = value end
		here.gain = gain
		return here
	end
	local result, taken = {}, {}
	for _, place in ipairs(order) do
		local twin = before[place.key] and taken[before[place.key]]
		local list = {}
		-- The best your bags hold for it (that you can wear already, not the one meant for the twin place).
		local bag
		for _, piece in ipairs(inBags) do
			local here = piece.level <= level and not (twin and twin.link == piece.link) and Goes(piece.kind, place, prefs, dual)
				and At(piece, place)
			if here and (not bag or Beats(here, bag)) then bag = here end
		end
		-- (only what beats them is offered)
		for _, piece in ipairs(judged) do
			local here = Goes(piece.kind, place, prefs, dual) and At(piece, place)
			if here and (not bag or Beats(here, bag)) then list[#list + 1] = here end
		end
		-- (the biggest gain; between two of the same gain, a place left empty above all, the piece worth more on its
		-- own, then the cheaper; at last a fixed order: the same choice each time the page is shown)
		table.sort(list, function(a, b)
			if a.gain ~= b.gain then return a.gain > b.gain end
			if a.score ~= b.score then return a.score > b.score end
			if a.buyout ~= b.buyout then return a.buyout < b.buyout end
			return a.link < b.link
		end)
		local buyable, over, later = {}, nil, nil
		for _, piece in ipairs(list) do
			-- (the twin place's piece is not offered twice: another ring, another hand)
			local same = twin and (twin.link == piece.link or (twin.id == piece.id and place.key ~= "off"))
			if not same then
				if piece.level > level then
					if not later or piece.level < later.level then later = piece end
				elseif piece.buyout > most then
					if not over or piece.buyout < over.buyout then over = piece end
				else
					buyable[#buyable + 1] = piece
				end
			end
		end
		local entry = { place = place, others = buyable }
		local chosen = overrides[place.key]
		local pick = buyable[1]
		-- The best value: among the pieces bringing at least half the biggest gain here (never a tiny gain for a
		-- copper), the most gain for the gold.
		if pick and prefs.mode == "value" then
			local floor = pick.gain * VALUE_FLOOR
			for _, piece in ipairs(buyable) do
				if piece.gain >= floor then
					local mine, best = piece.gain / math.max(piece.buyout, 1), pick.gain / math.max(pick.buyout, 1)
					if mine > best or (mine == best and piece.score > pick.score) then pick = piece end
				end
			end
		end
		entry.value = prefs.mode == "value" and pick or nil
		for _, piece in ipairs(buyable) do if piece.link == chosen then pick = piece end end
		if place.key == "off" and twin and twin.kind == "INVTYPE_2HWEAPON" then
			entry.state, entry.note, entry.others, entry.value = "hands", L.GEAR_TWO_HANDS, {}, nil
		elseif pick then
			entry.state, entry.pick = "pick", pick
			taken[place.key] = pick
		elseif bag then
			entry.state, entry.note = "bags", L.GEAR_IN_BAGS
			taken[place.key] = bag
		elseif over then
			entry.state, entry.note, entry.hint = "budget", L.GEAR_FROM:format(U.Coins(over.buyout)), over
		elseif later then
			entry.state, entry.note, entry.hint = "level", L.GEAR_FROM_LEVEL:format(later.level), later
		else
			-- (nothing read yet: nothing claimed)
			entry.state, entry.note = "none", scan.at and L.GEAR_NOTHING_BETTER or nil
		end
		result[place.key] = entry
	end
	return result
end
ns.GearPicks = Picks -- (tests)

-- Buying --------------------------------------------------------------------------------------------------------

local bidding -- the piece bought, waiting for the game's word

ns.GearSame = U.SamePiece -- (tests)

local function Forget(piece)
	for index, each in ipairs(judged) do
		if each.link == piece.link then table.remove(judged, index) break end
	end
	scan.byLink[piece.link] = nil
end

-- Bought here, on this page: a first click looks at the piece's auctions now (the look may be old: sold since, another
-- price); found, the button shows its price and a second click buys it (the click is your word). Gone: said, and the
-- piece leaves the sheet. Looked up by its name first, as the Buy tab does: the game says under which keys (level,
-- "of the Bear") it files the piece, never guessed from its link (a guessed key finds nothing).
local offer -- { piece, state = "browsing" | "looking" | "ready" | "buying", keys, at, auction, buyout }
ns.GearOffer = function() return offer end -- (tests)

local function Gone()
	local piece = offer.piece
	offer = nil
	W.Print(L.GEAR_GONE:format(piece.link or piece.name))
	Forget(piece)
	if scan.at then Save() end
	if Draw then Draw() end
end

-- (no answer from the game: let go, the button back; counted from the last thing asked of it)
local OFFER_WAIT = 10 -- seconds
local function Timeout(mine)
	mine.asked = GetTime()
	C_Timer.After(OFFER_WAIT + 0.1, function()
		if offer ~= mine or (mine.state ~= "browsing" and mine.state ~= "looking") or GetTime() - mine.asked < OFFER_WAIT then return end
		offer = nil
		W.Print(L.GEAR_OFFER_NO_ANSWER)
		if Draw then Draw() end
	end)
end

local function LookOffer()
	if not offer or (offer.state ~= "browsing" and offer.state ~= "looking") then return end
	Timeout(offer)
	if not ns.Ready() then offer.waiting = true return end
	offer.waiting = nil
	local order = Enum and Enum.AuctionHouseSortOrder
	local sorts = order and { { sortOrder = order.Price, reverseSort = false } } or {}
	if offer.state == "browsing" then
		ns.browsing = "gear"
		Safe(AH.SendBrowseQuery, { searchString = offer.piece.name or "", sorts = sorts, filters = {}, itemClassFilters = {} })
	else
		Safe(AH.SendSearchQuery, offer.keys[offer.at], sorts, true)
	end
end
ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() if offer and offer.waiting then LookOffer() end end)

-- The name's answer: the keys of this very item (its variants), each looked at in turn.
local function ReadKeys()
	if not (offer and offer.state == "browsing" and ns.browsing == "gear") then return end
	local keys = {}
	local found = Safe(AH.GetBrowseResults)
	for _, result in ipairs(type(found) == "table" and found or {}) do
		local key = result.itemKey
		if type(key) == "table" and Clean(key.itemID) == offer.piece.id then keys[#keys + 1] = key end
	end
	if not keys[1] then
		-- (the game still has more to send: asked, read when it comes)
		if Clean(Safe(AH.HasFullBrowseResults)) == false then
			Timeout(offer)
			return Safe(AH.RequestMoreBrowseResults)
		end
		return Gone()
	end
	offer.keys, offer.at, offer.state = keys, 1, "looking"
	LookOffer()
end
ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", ReadKeys)
ns.Listen("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", ReadKeys)

local function ReadOffer(key)
	if not (offer and offer.state == "looking" and type(key) == "table" and Clean(key.itemID) == offer.piece.id) then return end
	local best
	local count = Clean(Safe(AH.GetNumItemSearchResults, key)) or 0
	for index = 1, count do
		local result = Safe(AH.GetItemSearchResultInfo, key, index)
		if type(result) == "table" then
			local id, buyout, link = Clean(result.auctionID), Clean(result.buyoutAmount), Clean(result.itemLink)
			if id and buyout and buyout > 0 and not Clean(result.containsOwnerItem) and (Clean(result.quantity) or 1) == 1
				and (type(link) ~= "string" or U.SamePiece(link, offer.piece.link)) and (not best or buyout < best.buyout) then
				best = { id = id, buyout = buyout }
			end
		end
	end
	if not best then
		if Clean(Safe(AH.HasFullItemSearchResults, key)) == false and count > 0 then
			Timeout(offer)
			return Safe(AH.RequestMoreItemSearchResults, key)
		end
		-- (another variant's key next; none left: gone)
		if offer.at < #offer.keys then
			offer.at = offer.at + 1
			return LookOffer()
		end
		return Gone()
	end
	offer.state, offer.auction, offer.buyout = "ready", best.id, best.buyout
	-- (its price now, on the sheet too)
	offer.piece.buyout = best.buyout
	offer.piece.net = math.max(0, best.buyout - (offer.piece.sell or 0))
	local kept = scan.byLink[offer.piece.link]
	if kept then kept.buyout = best.buyout end
	if Draw then Draw() end
end
ns.Listen("ITEM_SEARCH_RESULTS_UPDATED", ReadOffer)
ns.Listen("ITEM_SEARCH_RESULTS_ADDED", ReadOffer)

local function Buy(piece)
	if not piece or not ns.AtAuction() then return end
	-- (the game refused Wanderer's purchases before: its own window, where you buy it)
	if not ns.BuyDirect(false) then return ns.BuyInGame(piece.id, piece.link, piece.name) end
	local same = offer and offer.piece.link == piece.link
	if same and offer.state == "ready" then
		local mine = offer
		ns.Click(function()
			if ns.Purchase("PlaceBid", mine.auction, mine.buyout) then
				mine.state, bidding, ns.Bought = "buying", piece, piece.link or piece.name
				ns.Guard(mine, function() return offer == mine and mine.state == "buying" end, function()
					offer, bidding = nil, nil
					W.Print(L.BUY_FAILED)
					if Draw then Draw() end
				end)
			else
				offer = nil
				ns.BuyInGame(piece.id, piece.link, piece.name)
			end
		end)
		if Draw then Draw() end
		return
	end
	if same or (offer and offer.state == "buying") then return end
	-- (its name for the search: the game's, the piece's own unknown yet)
	if not piece.name or piece.name == "?" then piece.name = Clean(Safe(C_Item and C_Item.GetItemNameByID, piece.id)) end
	if not piece.name then return ns.BuyInGame(piece.id, piece.link, nil) end
	offer = { piece = piece, state = "browsing" }
	LookOffer()
	if Draw then Draw() end
end

-- The piece opened from here, once bought, leaves the sheet.
ns.Listen("ITEM_PURCHASED", function(itemID)
	-- (the game names the item: anything else bought meanwhile leaves the sheet as it is; the Buy tab says it)
	if not bidding or Clean(itemID) ~= bidding.id then return end
	local piece = bidding
	bidding, offer = nil, nil
	Skin.Play("confirm")
	Forget(piece)
	if scan.at then Save() end
	if Draw then Draw() end
end)

-- A gain as said: "+3.2 %" (one decimal under 10), "new" for a place left empty.
function ns.GearPercent(gain)
	if gain >= 100 then return L.GEAR_NEW end
	local text = gain >= 10 and ("%d"):format(math.floor(gain + 0.5)) or ("%.1f"):format(gain):gsub("%.0$", "")
	return "+" .. text .. " %"
end

-- The page -------------------------------------------------------------------------------------------------------

local page, detail, cards, model = nil, {}, {}, nil
local chosenPlace = "head"
local picks = {}

local function Visible() return page ~= nil and page:IsVisible() end

local function Status()
	if scan.state == "asking" then return L.GEAR_ASKING end
	if scan.state == "reading" then return L.GEAR_READING:format(math.floor(scan.read / math.max(scan.total, 1) * 100)) end
	if scan.state == "loading" then return L.GEAR_LOADING_COUNT:format(#scan.pending) end
	if scan.state == "weighing" then return L.GEAR_WEIGHING_COUNT:format(unknowns) end
	local wait = NextScanIn()
	if scan.at then
		local ago = math.floor((time() - scan.at) / 60)
		local words = ago >= 120 and L.GEAR_SCANNED_HOURS:format(math.floor(ago / 60)) or L.GEAR_SCANNED:format(ago)
		if scan.partial then words = words .. U.SEPARATOR .. L.GEAR_PARTIAL:format(scan.partial) end
		if wait > 0 then words = words .. U.SEPARATOR .. L.GEAR_NEXT:format(math.ceil(wait / 60)) end
		return words
	end
	if wait > 0 then return L.GEAR_WAIT:format(math.ceil(wait / 60)) end
	return L.GEAR_READY
end

-- Your character on the model: as you are, or wearing a piece while the pointer is over it. The character is
-- loaded once (as the page shows); a piece is only put on and taken off, never the whole model again (it would
-- blink). Going from one piece to the next, the undressing waits a moment: the next piece comes in its place.
local dressed, undressing = nil, nil
local function Load()
	if not model then return end
	dressed = nil
	pcall(model.ShowUnit, model, "player")
end
local function Dress(link)
	if not model or link == dressed then return end
	if not link then
		local mine = {}
		undressing = mine
		C_Timer.After(0.08, function()
			if undressing ~= mine then return end
			undressing, dressed = nil, nil
			pcall(function() model:Dress() end)
		end)
		return
	end
	undressing = nil
	pcall(function()
		-- (another piece of the same place put on over the last one; one of another place: the last taken off first)
		if dressed then model:Dress() end
		model:TryOn(link)
	end)
	dressed = link
end

-- The piece shown for the place chosen (its pick, or the one chosen among its other choices).
local function Shown()
	local entry = picks[chosenPlace]
	return entry and entry.pick, entry
end

local function DrawCard(card)
	local entry = picks[card.place.key]
	local pick = entry and entry.pick
	local worn = Worn(card.place)
	local icon = pick and pick.icon or (worn and Clean(select(5, U.ItemInstant(worn))))
	card.icon:Set(icon, pick and pick.quality or 1)
	card.icon.texture:SetDesaturated(pick == nil)
	card.icon:SetAlpha(pick and 1 or 0.45)
	card.badge:SetText(pick and ns.GearPercent(pick.gain) or "")
	card.badgeGround:SetShown(pick ~= nil)
	card.title:SetText(pick and pick.name or _G[card.place.name] or "")
	if pick then Skin.Quality(card.title, pick.quality) else card.title:SetTextColor(Skin.RGB("muted")) end
	card.sub:SetText(pick and U.Coins(pick.buyout) or (entry and entry.note) or "")
	card.sub:SetTextColor(Skin.RGB(pick and "soft" or (entry and entry.state == "bags") and "good" or "muted"))
	card.chosen:SetShown(card.place.key == chosenPlace)
end

local function DrawDetail()
	local pick, entry = Shown()
	local place = entry and entry.place
	detail.caps:SetText(place and (_G[place.name] or place.name) or "")
	detail.frame:SetShown(pick ~= nil)
	detail.why:SetShown(pick == nil)
	if not pick then
		detail.why:SetText(not scan.at and L.GEAR_EMPTY
			or (entry and entry.note and L.GEAR_WHY:format(entry.note)) or L.GEAR_PICK)
		detail.othersCaps:Hide()
		for _, row in ipairs(detail.others) do row:Hide() end
		return
	end
	detail.icon:Set(pick.icon, pick.quality)
	detail.name:SetText(pick.name)
	Skin.Quality(detail.name, pick.quality)
	local worn = Worn(place)
	detail.gain.value:SetText(Skin.Colorize(ns.GearPercent(pick.gain), "good"))
	detail.worn.value:SetText(worn and (U.ItemInfo(worn) or worn) or L.GEAR_NOTHING_WORN)
	detail.level.value:SetText(tostring(pick.level))
	detail.price.value:SetText(U.Coins(pick.buyout))
	detail.back.value:SetText(U.Coins(pick.buyout - pick.net))
	detail.net.value:SetText(U.Coins(pick.net))
	-- (the button says where the purchase stands: looked at, its price now, under way)
	local mine = offer and offer.piece.link == pick.link and offer or nil
	local state = mine and mine.state
	detail.buy:SetText((state == "browsing" or state == "looking") and L.GEAR_BUY_LOOKING or state == "ready" and L.GEAR_BUY_PRICE:format(U.Coins(mine.buyout))
		or state == "buying" and L.GEAR_BUY_BUYING or L.BUY)
	detail.buy:SetEnabled(ns.AtAuction() and (state == nil or state == "ready"))
	-- The other choices for this place, the shown one in gold.
	local all = entry.others or {}
	local paged = #all > OTHERS_MOST
	local per = paged and OTHERS_MOST - 1 or #all
	-- (another place, or the list got shorter: the first page)
	if detail.othersFor ~= place or not paged or (detail.othersPage or 0) * per >= #all then detail.othersPage = 0 end
	detail.othersFor = place
	local first = (detail.othersPage or 0) * per
	local others = { unpack(all, first + 1, first + per) }
	detail.othersCaps:SetShown(all[2] ~= nil)
	for index, row in ipairs(detail.others) do
		local piece = others[index]
		local more = paged and index == OTHERS_MOST
		row.piece, row.more = piece, more or nil
		row:SetShown((piece ~= nil or more) and all[2] ~= nil)
		if more then
			local left = #all - first - per
			row.name:SetText(Skin.Colorize(left > 0 and L.GEAR_OTHERS_MORE:format(left) or L.GEAR_OTHERS_FIRST, "muted"))
			row.gain:SetText("")
			row.price:SetText("")
			row.mark:Hide()
		elseif piece then
			row.name:SetText(piece.name)
			Skin.Quality(row.name, piece.quality)
			row.gain:SetText(ns.GearPercent(piece.gain))
			row.price:SetText(U.Coins(piece.buyout))
			row.mark:SetShown(piece == pick)
		end
	end
end

-- The veil over the whole page while a look is under way: what it does, its step, how far.
local STEPS = { asking = 1, reading = 2, loading = 3, weighing = 4 }
local function DrawVeil()
	local veil = detail.veil
	if not veil then return end
	local step = STEPS[scan.state]
	veil:SetShown(step ~= nil)
	if not step then return end
	veil.step:SetText(L.GEAR_STEP:format(step, 4))
	veil.status:SetText(Status())
	local share
	if scan.state == "reading" then share = scan.read / math.max(scan.total, 1)
	elseif scan.state == "loading" then share = 1 - #scan.pending / math.max(scan.loadStart or 1, 1)
	elseif scan.state == "weighing" and (scan.weighStart or 0) > 0 then share = 1 - unknowns / scan.weighStart end
	veil.bar:Wander(share == nil)
	if share then veil.bar:Set(share) end
end

local tabCount = 0 -- the places with a piece, as the tab says it
function Draw()
	if not Visible() then return end
	DrawVeil()
	-- (a look under way: nothing shown before its end, the result would change under the eyes)
	picks = Busy() and {} or Picks()
	for _, card in ipairs(cards) do DrawCard(card) end
	detail.status:SetText(Status())
	-- (one piece a place, as shown: what buying them all would cost; red past the gold you carry)
	local count, sum = 0, 0
	for _, entry in pairs(picks) do
		if entry.pick then count, sum = count + 1, sum + entry.pick.buyout end
	end
	detail.total:SetText(count > 0 and L.GEAR_TOTAL:format(count, U.Coins(sum)) or "")
	detail.total:SetTextColor(Skin.RGB(sum > U.Money() and "bad" or "text"))
	detail.scan:SetEnabled(not Busy() and ns.AtAuction())
	if detail.spec then detail.spec:Refresh() end
	if detail.weapons then detail.weapons:Refresh() end
	if detail.mode then detail.mode:Refresh() end
	DrawDetail()
	-- (the tab's count follows)
	if count ~= tabCount then
		tabCount = count
		ns.RefreshTabs()
	end
end
ns.GearDraw = function() if Draw then Draw() end end

-- A place of the sheet: the piece's square (its gain on it), its name, its price or why there is none. On the
-- left column the words stand right of the square, on the right column left of it, as on the game's sheet.
local function Card(parent, place, mirrored)
	local card = CreateFrame("Button", nil, parent)
	card:SetSize(CARD_W, Tall())
	card.place = place
	card.chosen = card:CreateTexture(nil, "BACKGROUND")
	card.chosen:SetAllPoints()
	Skin.ChosenTint(card.chosen)
	card.hover = card:CreateTexture(nil, "HIGHLIGHT")
	card.hover:SetAllPoints()
	Skin.HoverTint(card.hover)
	card.icon = Skin.Icon(card, Tall() - 4)
	card.icon:SetPoint(mirrored and "RIGHT" or "LEFT", mirrored and -2 or 2, 0)
	card.badgeGround = card:CreateTexture(nil, "OVERLAY", nil, 1)
	card.badgeGround:SetColorTexture(0, 0, 0, 0.7)
	card.badgeGround:SetPoint("BOTTOMLEFT", card.icon, "BOTTOMLEFT", 1, 1)
	card.badgeGround:SetPoint("BOTTOMRIGHT", card.icon, "BOTTOMRIGHT", -1, 1)
	card.badge = Skin.Text(card, "GameTooltipTextSmall", "good")
	card.badge:SetDrawLayer("OVERLAY", 2)
	card.badge:SetPoint("CENTER", card.badgeGround, "CENTER", 0, 0)
	card.badge:SetWidth(Tall() - 6)
	card.badge:SetJustifyH("CENTER")
	card.badge:SetWordWrap(false)
	card.badgeGround:SetHeight(Skin.LineHeight(card.badge))
	card.title = Skin.Text(card, "GameTooltipText", "text")
	card.sub = Skin.Text(card, "GameTooltipTextSmall", "soft")
	for _, text in ipairs({ card.title, card.sub }) do
		if text.SetWordWrap then text:SetWordWrap(false) end
		text:SetJustifyH(mirrored and "RIGHT" or "LEFT")
		text:SetWidth(CARD_W - Tall() - 8)
	end
	if mirrored then
		card.title:SetPoint("TOPRIGHT", card.icon, "TOPLEFT", -6, -3)
		card.sub:SetPoint("BOTTOMRIGHT", card.icon, "BOTTOMLEFT", -6, 3)
	else
		card.title:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 6, -3)
		card.sub:SetPoint("BOTTOMLEFT", card.icon, "BOTTOMRIGHT", 6, 3)
	end
	card:SetScript("OnClick", function(self)
		Skin.Play("click")
		chosenPlace = self.place.key
		Draw()
	end)
	card:SetScript("OnEnter", function(self)
		local entry = picks[self.place.key]
		local pick = entry and entry.pick
		local anchor = mirrored and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
		if pick then
			Skin.ShowGameTip(self, pick.link, anchor)
			Dress(pick.link)
		else
			local lines = { _G[self.place.name] or "" }
			if entry and entry.note then lines[2] = { entry.note, Skin.RGB("soft") } end
			Skin.ShowTip(self, lines, anchor)
		end
	end)
	card:SetScript("OnLeave", function(self)
		Skin.HideTip(self)
		Dress(nil)
	end)
	card:SetFrameLevel(parent:GetFrameLevel() + 3)
	cards[#cards + 1] = card
	return card
end

local function Build(built)
	page = built
	-- At the top: what you play (Wanderer's own choice, the same as its tooltips and bag arrows), the weapons
	-- wanted, a price ceiling, the gold you carry; the look and where it stands.
	local forCaps = Skin.Caps(page, L.GEAR_FOR)
	forCaps:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -14)
	detail.spec = Skin.Dropdown(page, function()
		local choices = {}
		for _, choice in ipairs(W.PlayChoices() or {}) do choices[#choices + 1] = { id = choice.id, label = choice.label } end
		return choices
	end, function() return (W.PlayChoice()) end, function(id)
		W.PlayChoice(id)
		-- (Wanderer weighs again a moment later: the sheet follows)
		C_Timer.After(0.4, function() Judge() end)
	end, L.GEAR_FOR_TALENTS, 170, 240, L.GEAR_FOR_DESC)
	detail.spec:SetPoint("LEFT", forCaps, "RIGHT", 8, 0)
	local weaponsCaps = Skin.Caps(page, L.GEAR_WEAPONS)
	weaponsCaps:SetPoint("LEFT", detail.spec, "RIGHT", 16, 0)
	detail.weapons = Skin.Dropdown(page, function()
		return { { id = "both", label = L.GEAR_WEAPONS_BOTH }, { id = "one", label = L.GEAR_WEAPONS_ONE }, { id = "two", label = L.GEAR_WEAPONS_TWO } }
	end, function() return Prefs().weapons end, function(id)
		Prefs().weapons = id
		overrides = {}
		Draw()
	end, nil, 130, 200, L.GEAR_WEAPONS_DESC)
	detail.weapons:SetPoint("LEFT", weaponsCaps, "RIGHT", 8, 0)
	local modeCaps = Skin.Caps(page, L.GEAR_MODE)
	modeCaps:SetPoint("LEFT", detail.weapons, "RIGHT", 16, 0)
	detail.mode = Skin.Dropdown(page, function()
		return { { id = "value", label = L.GEAR_MODE_VALUE }, { id = "gain", label = L.GEAR_MODE_GAIN } }
	end, function() return Prefs().mode end, function(id)
		Prefs().mode = id
		overrides = {}
		Draw()
	end, nil, 150, 200, L.GEAR_MODE_DESC)
	detail.mode:SetPoint("LEFT", modeCaps, "RIGHT", 8, 0)
	detail.scan = Skin.Button(page, L.GEAR_SCAN, Scan, "main", 140)
	detail.scan:SetPoint("TOPRIGHT")
	detail.scan:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	detail.scan.padRight, detail.scan.padRightWord = true, L.PAD_TRY_ANYWAY
	Skin.Tooltip(detail.scan, function() return U.PadWords(L, "GEAR_SCAN_DESC") end, "ANCHOR_BOTTOM")
	detail.status = Skin.Text(page, "GameTooltipTextSmall", "muted")
	detail.status:SetPoint("TOPRIGHT", detail.scan, "BOTTOMRIGHT", 0, -4)
	-- What all the pieces proposed would cost together.
	detail.total = Skin.Text(page, "GameTooltipText", "text")
	detail.total:SetPoint("TOPRIGHT", detail.status, "BOTTOMRIGHT", 0, -6)
	-- Second line: the ceiling, the gold you carry.
	local capCaps = Skin.Caps(page, L.GEAR_CAP)
	capCaps:SetPoint("TOPLEFT", forCaps, "BOTTOMLEFT", 0, -22)
	detail.cap = Skin.Money(page, function(copper, typed)
		if not typed then return end
		Prefs().cap = math.max(0, copper or 0)
		overrides = {}
		Draw()
	end, { width = 170, tip = L.GEAR_CAP_DESC })
	detail.cap:SetPoint("LEFT", capCaps, "RIGHT", 8, 0)
	detail.cap:ShowCopper(false)
	local afford = Skin.Check(page, L.GEAR_AFFORD, function() return Prefs().afford end, function(on)
		Prefs().afford = on
		overrides = {}
		Draw()
	end, L.GEAR_AFFORD_DESC)
	afford:SetPoint("LEFT", detail.cap, "RIGHT", 16, 0)
	-- The sheet: two columns of places, your character between them, the hands below.
	-- (no ground of its own: the game wipes what is drawn under a model, its frame would show as a box)
	local doll = CreateFrame("Frame", nil, page)
	doll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -SHEET_TOP)
	doll:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
	doll:SetWidth(DOLL_W)
	-- (the kit's character: drag turns it, the wheel zooms it)
	model = Skin.Model3D(doll, { dress = true })
	model:SetFrameLevel(doll:GetFrameLevel() + 1)
	-- (another window in front over the auction house: your character put away meanwhile)
	Skin.ShareModel(model, page:GetParent())
	model:SetPoint("TOPLEFT", doll, "TOPLEFT", CARD_W + 20, -10)
	model:SetPoint("BOTTOMRIGHT", doll, "BOTTOMRIGHT", -(CARD_W + 20), Tall() + 24) -- (and from the room: Fit)
	-- (the cards are placed from the room: Fit)
	detail.doll, detail.sheet = doll, { left = {}, right = {}, bottom = {} }
	for _, place in ipairs(LEFT) do table.insert(detail.sheet.left, Card(doll, place, false)) end
	for _, place in ipairs(RIGHT) do table.insert(detail.sheet.right, Card(doll, place, true)) end
	for _, place in ipairs(BOTTOM) do table.insert(detail.sheet.bottom, Card(doll, place, false)) end
	-- On the right: the place chosen, its piece, the other choices.
	local side = Skin.Panel(page)
	side:SetPoint("TOPLEFT", doll, "TOPRIGHT", ns.GAP, 0)
	side:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	detail.caps = Skin.Caps(side, "", "kicker")
	detail.caps:SetPoint("TOPLEFT", side, "TOPLEFT", 14, -12)
	detail.why = Skin.Text(side, "GameTooltipText", "muted")
	detail.why:SetPoint("TOPLEFT", detail.caps, "BOTTOMLEFT", 0, -14)
	detail.why:SetPoint("RIGHT", side, "RIGHT", -14, 0)
	detail.why:SetJustifyH("LEFT")
	local inner = CreateFrame("Frame", nil, side)
	inner:SetPoint("TOPLEFT", detail.caps, "BOTTOMLEFT", 0, -10)
	inner:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -14, 14)
	detail.frame = inner
	detail.icon = Skin.Icon(inner, 40)
	detail.icon:SetPoint("TOPLEFT")
	detail.icon:EnableMouse(true)
	detail.icon.padTip = true -- (a controller stops on it to read the item)
	detail.icon:SetScript("OnEnter", function(self)
		local pick = Shown()
		if not pick then return end
		Skin.ShowGameTip(self, pick.link, "ANCHOR_RIGHT")
		Dress(pick.link)
	end)
	detail.icon:SetScript("OnLeave", function(self) Skin.HideTip(self) Dress(nil) end)
	-- (beside its square, up to the panel's edge, two lines at most: the whole is in the square's tooltip)
	detail.name = W.Skin.CreateText(inner, "GameFontNormalLarge")
	-- (two lines of large words are taller than the square: as much over it as under it)
	local nameHeight = math.max(40, 2 * Skin.LineHeight(detail.name))
	detail.name:SetPoint("TOPLEFT", detail.icon, "TOPRIGHT", 10, (nameHeight - 40) / 2)
	detail.name:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
	detail.name:SetHeight(nameHeight)
	detail.name:SetJustifyH("LEFT")
	detail.name:SetJustifyV("MIDDLE")
	if detail.name.SetMaxLines then detail.name:SetMaxLines(2) end
	local function Line(anchor, label, big, gap)
		local line = Skin.SummaryLine(inner, anchor, label, big)
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 6))
		line:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
		return line
	end
	detail.gain = Line(detail.icon, L.GEAR_GAIN_LINE, true, 12 + (nameHeight - 40) / 2)
	detail.worn = Line(detail.gain, L.GEAR_WORN)
	detail.level = Line(detail.worn, L.GEAR_LEVEL)
	detail.price = Line(detail.level, L.COL_PRICE)
	detail.back = Line(detail.price, L.GEAR_BACK)
	detail.net = Line(detail.back, L.GEAR_NET_LINE)
	detail.othersCaps = Skin.Caps(inner, L.GEAR_OTHERS, "kicker")
	detail.othersCaps:SetPoint("TOPLEFT", detail.net, "BOTTOMLEFT", 0, -16)
	detail.others = {}
	for index = 1, OTHERS_MOST do
		local row = CreateFrame("Button", nil, inner)
		row:SetHeight(20)
		row:SetPoint("TOPLEFT", detail.othersCaps, "BOTTOMLEFT", 0, -4 - (index - 1) * 21)
		row:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		Skin.HoverTint(hover)
		row.mark = row:CreateTexture(nil, "BACKGROUND")
		row.mark:SetAllPoints()
		Skin.ChosenTint(row.mark)
		row.price = Skin.Text(row, "GameTooltipTextSmall", "soft")
		row.price:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		row.gain = Skin.Text(row, "GameTooltipTextSmall", "good")
		row.gain:SetPoint("RIGHT", row, "RIGHT", -96, 0)
		row.name = Skin.Text(row, "GameTooltipTextSmall", "text")
		row.name:SetPoint("LEFT", row, "LEFT", 4, 0)
		row.name:SetPoint("RIGHT", row.gain, "LEFT", -8, 0)
		row.name:SetJustifyH("LEFT")
		if row.name.SetWordWrap then row.name:SetWordWrap(false) end
		row:SetScript("OnClick", function(self)
			Skin.Play("click")
			-- (the last line of a long list: the next pieces, after the last ones the first again)
			if self.more then
				detail.othersPage = (detail.othersPage or 0) + 1
				return Draw()
			end
			if not self.piece then return end
			overrides[chosenPlace] = self.piece.link
			Draw()
		end)
		row:SetScript("OnEnter", function(self)
			if not self.piece then return end
			Skin.ShowGameTip(self, self.piece.link, "ANCHOR_LEFT")
			Dress(self.piece.link)
		end)
		row:SetScript("OnLeave", function(self) Skin.HideTip(self) Dress(nil) end)
		detail.others[index] = row
	end
	detail.buy = Skin.Button(inner, L.BUY, function() Buy((Shown())) end, "main", 190)
	detail.buy:SetPoint("BOTTOMRIGHT")
	local how = Skin.Text(inner, "GameTooltipTextSmall", "muted")
	how:SetJustifyH("LEFT")
	how:SetText(L.GEAR_HOW)
	-- The sheet takes a little over half, the piece chosen what is left; the cards spread over the height, and take
	-- the width the sheet gives them.
	function page:Fit(height, width)
		local sheetWidth = math.max(SHEET_LEAST, math.min(SHEET_MOST, math.floor(width * 0.645), width - ns.GAP - SIDE_LEAST))
		detail.doll:SetWidth(sheetWidth)
		local cardWidth = math.max(190, math.min(280, CARD_W + math.floor((sheetWidth - DOLL_W) * 0.35)))
		local room = height - SHEET_TOP
		-- (the right column, the longest, from the top to just over the weapons)
		local gap = math.max(CARD_GAP, math.min(30, math.floor((room - 8 - Tall() - 10 - 8 - #RIGHT * Tall()) / (#RIGHT - 1))))
		local function Size(card, wide)
			card:SetSize(wide, Tall())
			card.title:SetWidth(wide - Tall() - 8)
			card.sub:SetWidth(wide - Tall() - 8)
			card:ClearAllPoints()
		end
		for index, card in ipairs(detail.sheet.left) do
			Size(card, cardWidth)
			card:SetPoint("TOPLEFT", detail.doll, "TOPLEFT", 8, -8 - (index - 1) * (Tall() + gap))
		end
		for index, card in ipairs(detail.sheet.right) do
			Size(card, cardWidth)
			card:SetPoint("TOPRIGHT", detail.doll, "TOPRIGHT", -8, -8 - (index - 1) * (Tall() + gap))
		end
		local bottomCard = math.min(cardWidth, math.floor((sheetWidth - 16 - (#BOTTOM - 1) * CARD_GAP) / #BOTTOM))
		local bottomWidth = #BOTTOM * bottomCard + (#BOTTOM - 1) * CARD_GAP
		for index, card in ipairs(detail.sheet.bottom) do
			Size(card, bottomCard)
			card:SetPoint("BOTTOMLEFT", detail.doll, "BOTTOM", -bottomWidth / 2 + (index - 1) * (bottomCard + CARD_GAP), 8)
		end
		if model then
			model:SetPoint("TOPLEFT", detail.doll, "TOPLEFT", cardWidth + 20, -10)
			model:SetPoint("BOTTOMRIGHT", detail.doll, "BOTTOMRIGHT", -(cardWidth + 20), Tall() + 24)
		end
		-- (the words how it is done: beside the button, or above it when the panel is narrow)
		how:ClearAllPoints()
		if width - sheetWidth - ns.GAP - 28 >= 340 then
			how:SetPoint("BOTTOMLEFT", inner, "BOTTOMLEFT", 0, 0)
			how:SetPoint("RIGHT", detail.buy, "LEFT", -12, 0)
		else
			how:SetPoint("BOTTOMLEFT", inner, "BOTTOMLEFT", 0, 44)
			how:SetPoint("RIGHT", inner, "RIGHT", 0, 0)
		end
	end
	-- The veil of a look under way: over the whole page, its clicks kept (the tabs stay free).
	local veil = CreateFrame("Frame", nil, page)
	veil:SetAllPoints(page)
	veil:SetFrameLevel(page:GetFrameLevel() + 40)
	veil:EnableMouse(true)
	veil.shade = veil:CreateTexture(nil, "BACKGROUND")
	veil.shade:SetAllPoints()
	veil.shade:SetColorTexture(0, 0, 0, 0.82)
	veil.title = Skin.Text(veil, "GameFontNormalLarge", "gold")
	veil.title:SetPoint("BOTTOM", veil, "CENTER", 0, 34)
	veil.title:SetText(L.GEAR_BUSY)
	veil.step = Skin.Caps(veil, "")
	veil.step:SetPoint("BOTTOM", veil.title, "TOP", 0, 8)
	veil.status = Skin.Text(veil, "GameFontHighlight", "text")
	veil.status:SetPoint("TOP", veil, "CENTER", 0, 18)
	veil.bar = Skin.ProgressLine(veil, 4)
	veil.bar:SetSize(360, 4)
	veil.bar:SetPoint("CENTER", veil, "CENTER", 0, 26)
	veil.hint = Skin.Text(veil, "GameTooltipTextSmall", "muted")
	veil.hint:SetPoint("TOP", veil.status, "BOTTOM", 0, -10)
	veil.hint:SetText(L.GEAR_BUSY_HINT)
	veil:Hide()
	detail.veil = veil
	Load()
end

local function OnShow()
	local prefs = Prefs()
	if detail.cap then detail.cap:Set(prefs.cap) end
	Load()
	Restore()
	if scan.state == "weighing" then ns.GearWeigh() elseif scan.at then Judge() else Draw() end
end

local function Closed()
	bidding, offer = nil, nil
	-- (a look under way when the auction house closes: what was read so far kept, said to be part of it; asked
	-- and not answered yet: let go)
	if scan.state == "reading" or scan.state == "loading" then
		Finish(scan.state == "reading")
	elseif scan.state == "asking" then
		scan.state = nil
	end
end

-- (the places with a piece worth buying, beside the tab)
local function Badge()
	local count = 0
	for _, entry in pairs(picks) do if entry.pick then count = count + 1 end end
	return count > 0 and count or nil
end

ns.AddPage("gear", L.GEAR, Build, OnShow, Closed, Badge, "green")
ns.PageHelp("gear", L.HELP_GEAR, L.HELP_GEAR_PAD)

-- Other gear worn, your level, your bags, what you play, an item the game had not told yet: weighed again (the page not
-- shown: as it opens).
ns.AtStart(function()
	ns.GearForgetOld()
	local function Again() if scan.at and not Busy() and Visible() then Judge() end end
	local later = U.Debounce(0.5, Again)
	for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED" }) do ns.Listen(event, later) end
	-- (a look under way weighs itself, every two seconds, until its end. Once done the result stays: an item the game
	-- tells later (one opened, one under the pointer) changes nothing; your way of play or its weights changed, it does)
	W.OnComparisonChanged(function() if unknowns == 0 then later() end end)
end)

-- (tests)
function ns.GearState() return scan end
function ns.GearChoosePlace(key) chosenPlace = key; Draw() end
function ns.GearShown() return (Shown()) end
function ns.GearBuyButton() return detail.buy end

-- /wauction gear: where the pieces of the last look went (read, kept, waiting for the game, weighed better,
-- shown), for a problem seen in game.
function ns.GearReport()
	local kept, better, unknown, sample = 0, 0, 0, nil
	for link, piece in pairs(scan.byLink) do
		kept, unknown = kept + 1, unknown + (piece.unknown and 1 or 0)
		local gain = W.UpgradeGain(link)
		if gain then better = better + 1 elseif not sample then sample = link end
	end
	local shown = 0
	for _, entry in pairs(picks) do if entry.pick then shown = shown + 1 end end
	local prefs = Prefs()
	W.Print(("gear: state %s, read %d/%d, waiting %d, kept %d, better %d, unknown %d, judged %d, shown %d"):format(tostring(scan.state),
		scan.read or 0, scan.total or 0, #scan.pending, kept, better, unknown, #judged, shown))
	W.Print(("gear: afford %s, cap %d, weapons %s, money %d, choice %s"):format(tostring(prefs.afford), prefs.cap,
		prefs.weapons, U.Money(), tostring(W.PlayChoice())))
	local saved = ns.Mine().gearScan
	W.Print(("gear: asked %s ago, answers %d, saved %s"):format(scan.askedAt and (time() - scan.askedAt) .. " s" or "never",
		scan.answers or 0, type(saved) == "table" and type(saved.list) == "table" and (#saved.list .. " pieces") or "none"))
	if sample then
		local stats = U.ItemStats(sample)
		local count = 0
		for _ in pairs(stats) do count = count + 1 end
		W.Print(("gear: sample %s, kind %s, wear %s, stats %d"):format(sample, tostring(GearKind(sample)),
			tostring(W.CanWear(sample)), count))
	end
end
