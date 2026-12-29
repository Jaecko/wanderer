local _, ns = ...
local L = ns.L

-- The sales book: what each item put up for sale ended as. Posted (the deposit paid), sold (the mail's account),
-- came back unsold (expired or canceled: that deposit is lost). From it: whether a merchant would do better now.
-- The totals for the whole account, as the prices are (the market is the same for every character); the copies
-- listed and back in hand for each character, as its bags are.

local W = Wanderer
local U = W and W.Util
local Clean, Safe = U and U.Clean, U and U.Safe

local DAY = 86400
local SAME = 120 -- seconds: the same mail read again (its end told in days, a little off each time)
local FORGET = 14 * DAY -- copies back longer ago than this are no longer followed
local STALE = 3 * DAY -- a price older than this gives no advice
local KEPT_MAIL = 30 * DAY -- how long the auction house's letters stay
local ROWS = 10 -- lines of /wauction bilan

local function Book()
	local db = ns.DB()
	db.ledger = type(db.ledger) == "table" and db.ledger or {}
	local book = db.ledger
	book.items = type(book.items) == "table" and book.items or {}
	book.names = type(book.names) == "table" and book.names or {}
	book.seen = type(book.seen) == "table" and book.seen or {}
	book.boxes = type(book.boxes) == "table" and book.boxes or {}
	book.mail = type(book.mail) == "table" and book.mail or {}
	book.rates = type(book.rates) == "table" and book.rates or {} -- duration -> a deposit against the merchant's price
	return book
end

local function Me() return W and W.CharacterKey and W.CharacterKey() or "" end

-- An item's own key: its id, and its suffix when it has one ("of Stamina" and "of Spirit" are two items).
local function Key(link)
	if type(link) == "number" then return link end
	if type(link) ~= "string" then return nil end
	-- (a key already made: the mail's item found by its name in the book)
	if link:match("^%d+:%-?%d+$") then return link end
	local id, suffix = link:match("item:(%d+):[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:(%-?%d+)")
	if id and suffix ~= "0" then return id .. ":" .. suffix end
	return tonumber(id or link:match("item:(%d+)"))
end
ns.ItemKey = Key

-- The item's totals (sold, earned, back, times, lost, lastDeposit), the account's.
local function Item(key, make)
	local items = Book().items
	local item = items[key]
	-- (a suffixed item first written under its bare id: taken over)
	if not item and type(key) == "string" then
		local bare = tonumber(key:match("^%d+"))
		item = items[bare]
		if item then items[bare], items[key] = nil, item end
	end
	if not item then
		if not make then return nil end
		item = { sold = 0, earned = 0, back = 0, times = 0, lost = 0, chars = {} }
		items[key] = item
	end
	-- (written before the copies were followed one by one: posted and back counted every listing ever made, sold
	-- ones too; still listed, those neither sold nor back, the ones back first; back in hand, the rest of those back
	-- since the last sale)
	if not item.pool and not item.chars then
		item.out, item.pool = {}, {}
		local posted, back = item.posted or 0, item.back or 0
		local each = posted > 0 and (item.deposit or 0) / posted or 0
		local listed = math.max(0, posted - (item.sold or 0) - back)
		local again = math.min(back, listed)
		if again > 0 then item.out[#item.out + 1] = { n = again, dep = each, lost = each, times = 1, at = time() } end
		if listed > again then item.out[#item.out + 1] = { n = listed - again, dep = each, lost = 0, times = 0, at = time() } end
		if back > again and item.lastBack then
			item.pool[1] = { n = back - again, lost = each, times = 1, at = item.lastBack }
		end
		item.posted, item.deposit, item.since, item.sinceTimes, item.lastBack = nil, nil, nil, nil, nil
	end
	return item
end

-- Up to count copies taken from batches, in their order: the batches taken, and how many were missing.
local function Take(list, count)
	local taken = {}
	while count > 0 and list[1] do
		local batch = list[1]
		local n = math.min(batch.n, count)
		taken[#taken + 1] = { n = n, dep = batch.dep, lost = batch.lost, times = batch.times }
		batch.n, count = batch.n - n, count - n
		if batch.n <= 0 then table.remove(list, 1) end
	end
	return taken, count
end

-- This character's copies of the item, in batches of copies with the same story: out (listed now: n, dep paid
-- each, lost each, times back, ends), pool (back in your hands: n, lost each, times). Identical copies are
-- interchangeable. Those followed before each character had its own stay nobody's (second return: true) until a
-- character puts the item up or gets a letter about it (claim): reading never takes them.
local function Hands(item, claim)
	local me = Me()
	item.chars = type(item.chars) == "table" and item.chars or {}
	local mine, shared = item.chars[me], false
	if type(mine) ~= "table" then
		mine = { out = type(item.out) == "table" and item.out or {}, pool = type(item.pool) == "table" and item.pool or {} }
		if claim then item.chars[me], item.out, item.pool = mine, nil, nil else shared = true end
	end
	for i = #mine.pool, 1, -1 do
		if time() - (mine.pool[i].at or 0) > FORGET then table.remove(mine.pool, i) end
	end
	return mine, shared
end

-- What happened to an item, in order, for its sheet (ItemSheet.lua): { t (when), k ("post", "sold", "back", "cancel",
-- "merchant"), n (how many), p (each: asked when posted, fetched net when sold, the merchant's), d (deposit: paid when
-- posted, lost when back), h (hours it was up for), who (the character) }, the last LOG_MOST kept.
local LOG_MOST = 60
local function Note(item, kind, n, each, deposit, hours)
	item.log = type(item.log) == "table" and item.log or {}
	local who = Clean(Safe(UnitName, "player"))
	item.log[#item.log + 1] = { t = time(), k = kind, n = tonumber(n) or 1, p = each and math.floor(each + 0.5) or nil,
		d = deposit and deposit > 0 and math.floor(deposit + 0.5) or nil, h = hours, who = who }
	while #item.log > LOG_MOST do table.remove(item.log, 1) end
end

function ns.History(link)
	local key = Key(link)
	return key and Item(key) or nil
end

-- A character let go in Wanderer: its copies in hand and its mailbox with it (the account's totals stay; book.owner
-- and book.seen too, the other characters' boxes start from them).
function ns.ForgetLedger(who)
	local book = Book()
	for _, item in pairs(book.items) do
		if type(item.chars) == "table" then item.chars[who] = nil end
	end
	book.boxes[who], book.mail[who] = nil, nil
end

-- What this character really has: in its bags, and waiting in its mailbox (as last read). Nil: bags unknown.
local function Owned()
	local bags = C_Container
	if not (bags and (Safe(bags.GetContainerNumSlots, 0) or 0) > 0) then return nil end
	local counts = {}
	U.EachBagItem(function(_, _, info)
		local key = Key(Clean(info.hyperlink)) or tonumber(Clean(info.itemID))
		if key then counts[key] = (counts[key] or 0) + (tonumber(Clean(info.stackCount)) or 1) end
	end)
	for key, n in pairs(Book().mail[Me()] or {}) do counts[key] = (counts[key] or 0) + n end
	return counts
end

-- Copies back that are no longer there (used, banked, sent away): let go, the oldest first.
local function Trim(pool, have)
	local extra = -have
	for _, batch in ipairs(pool) do extra = extra + batch.n end
	if extra <= 0 then return end
	table.sort(pool, function(a, b) return (a.at or 0) < (b.at or 0) end)
	Take(pool, extra)
end

local pending -- the sale just asked of the game, written once it says the auction is made
-- (a sale under way: the copies left the bags, not yet written as listed)
local function Posting() return pending ~= nil and GetTime() - pending.at < 20 end

-- This character's copies of an item ({ out, pool }), nil when the book has none.
function ns.Held(link)
	local item = ns.History(link)
	if not item then return nil end
	local hands, shared = Hands(item)
	if not shared and hands.pool[1] and not Posting() then
		local owned = Owned()
		if owned then Trim(hands.pool, owned[Key(link)] or 0) end
	end
	return hands
end

-- The bags changed: every item of this character bounded again.
function ns.TrimHeld()
	if Posting() then return end
	local owned
	for key, item in pairs(Book().items) do
		local mine = type(item.chars) == "table" and item.chars[Me()]
		if type(mine) == "table" and mine.pool and mine.pool[1] then
			owned = owned or Owned()
			if not owned then return end
			Trim(mine.pool, owned[key] or 0)
		end
	end
end

-- The item as last seen, its suffix kept (the report's line).
local function KeepLink(item, link)
	if type(link) == "string" and link:find("item:", 1, true) then item.link = link end
end

-- have: how many copies you carried as you posted.
function ns.Posted(link, name, quantity, deposit, have, duration, asked)
	local key = Key(link)
	quantity = tonumber(quantity) or 1
	if not key or quantity <= 0 then return end
	local item = Item(key, true)
	KeepLink(item, link)
	local hands = Hands(item, true)
	local hours = ns.DURATION_HOURS[duration]
	local ends = hours and time() + hours * 3600 or nil
	local each = (tonumber(deposit) or 0) / quantity
	-- (what a deposit costs, kept for an advice away from the auction house: this item's, and the house's rate
	-- against the merchant's price for this duration)
	if each > 0 then
		item.postDeposit = each
		local vendor = ns.Vendor(link)
		if vendor > 0 and duration then Book().rates[tostring(duration)] = each / vendor end
	end
	-- (the copy that cost least goes up again first: the others are the merchant's)
	table.sort(hands.pool, function(a, b) return a.lost < b.lost end)
	-- (a copy never listed among them goes first: those back are for the advice to settle)
	local pooled = 0
	for _, batch in ipairs(hands.pool) do pooled = pooled + batch.n end
	local fresh = math.max(0, math.min(quantity, (tonumber(have) or 0) - pooled))
	local taken, new = Take(hands.pool, quantity - fresh)
	new = new + fresh
	if new > 0 then taken[#taken + 1] = { n = new, lost = 0, times = 0 } end
	for _, batch in ipairs(taken) do
		-- (back before the book was kept, its deposit unknown: taken as today's)
		local lost = batch.lost == 0 and batch.times * each or batch.lost
		hands.out[#hands.out + 1] = { n = batch.n, dep = each, lost = lost, times = batch.times, at = time(), ends = ends }
	end
	if type(name) == "string" and name ~= "" then Book().names[name] = key end
	Note(item, "post", quantity, tonumber(asked), tonumber(deposit), hours)
end

-- Batches in the order of their rank, the oldest first at the same one.
local function ByRank(list, Rank)
	table.sort(list, function(a, b)
		local x, y = Rank(a), Rank(b)
		if x == y then return (a.at or 0) < (b.at or 0) end
		return x < y
	end)
end

-- arrived: when the letter came (an hour after the sale at most). The lot it is about: one for sale then, the one that
-- ends first. A canceled one (its own letter comes), one posted since, one that had ended unsold before: last.
local LETTER = 3900 -- seconds (an hour, and a little more)
function ns.Sold(link, quantity, earned, arrived)
	local key = Key(link) or link
	local item = Item(key, true)
	item.sold = item.sold + quantity
	item.earned = item.earned + earned
	Note(item, "sold", quantity, quantity > 0 and earned / quantity or nil)
	arrived = arrived or time()
	local out = Hands(item, true).out
	ByRank(out, function(batch)
		local other = (batch.at or 0) > arrived or (batch.ends and batch.ends < arrived - LETTER)
		return (batch.canceled and 2e11 or other and 1e11 or 0) + (batch.ends or batch.at or 0)
	end)
	Take(out, quantity)
end

-- What the item really fetched, net, by unit (earned over sold): nil when none was sold. For the Adventures module's book.
function ns.SoldAverage(link)
	local item = ns.History(link)
	local sold, earned = item and tonumber(item.sold), item and tonumber(item.earned)
	if sold and sold > 0 and earned and earned > 0 then return earned / sold end
	return nil
end

-- An auction of yours canceled (left: seconds it still had): its lot marked, for the letter to come.
function ns.Canceled(link, quantity, left)
	local item = ns.History(link)
	if not item then return end
	local hands, shared = Hands(item)
	if shared then return end
	local ends = time() + (tonumber(left) or 0)
	local best, gap
	for _, batch in ipairs(hands.out) do
		local away = math.abs((batch.ends or 0) - ends)
		if not batch.canceled and (not gap or away < gap) then best, gap = batch, away end
	end
	if not best then return end
	quantity = tonumber(quantity) or 1
	if best.n > quantity then
		hands.out[#hands.out + 1] = { n = best.n - quantity, dep = best.dep, lost = best.lost, times = best.times, at = best.at, ends = best.ends }
		best.n = quantity
	end
	best.canceled = true
end

-- Came back unsold: each copy carries its own deposit, lost. The copper lost this time.
-- arrived: when the letter came; canceled: a canceled auction's letter. The lot it is about goes first: a canceled
-- one for a cancel, else the one that ended closest to the letter.
function ns.CameBack(link, quantity, arrived, canceled)
	local key = Key(link)
	if not key then return 0 end
	local item = Item(key, true)
	KeepLink(item, link)
	local hands = Hands(item, true)
	arrived = arrived or time()
	ByRank(hands.out, function(batch)
		if canceled then return (batch.canceled and 0 or 1e11) + (batch.ends or batch.at or 0) end
		return (batch.canceled and 1e11 or 0) + math.abs((batch.ends or 0) - arrived)
	end)
	local taken, unknown = Take(hands.out, quantity)
	if unknown > 0 then taken[#taken + 1] = { n = unknown, dep = 0, lost = 0, times = 0 } end
	local now = 0
	for _, batch in ipairs(taken) do
		local dep = batch.dep or 0
		now = now + dep * batch.n
		hands.pool[#hands.pool + 1] = { n = batch.n, lost = batch.lost + dep, times = batch.times + 1, at = time() }
		if dep > 0 then item.lastDeposit = dep end
	end
	now = math.floor(now + 0.5)
	item.back = item.back + quantity
	item.times = item.times + 1
	item.lost = item.lost + now
	Note(item, canceled and "cancel" or "back", quantity, nil, now)
	return now
end

-- Sold at a merchant: the copies that had cost most are the ones gone.
function ns.GaveUp(link, quantity)
	local item = ns.History(link)
	if not item then return end
	Note(item, "merchant", quantity or 1, ns.Vendor(link))
	local hands, shared = Hands(item)
	if shared then return end
	table.sort(hands.pool, function(a, b) return a.lost > b.lost end)
	Take(hands.pool, quantity or 1)
end

-- Each item of this character back unsold and still in hand: fn(key, link kept, how many, the most times one came back).
function ns.EachBack(fn)
	local keys, me = {}, Me()
	for key, item in pairs(Book().items) do
		local mine = type(item.chars) == "table" and item.chars[me]
		if type(mine) == "table" and mine.pool and mine.pool[1] then keys[#keys + 1] = key end
	end
	for _, key in ipairs(keys) do
		local hands = ns.Held(key)
		local n, times = 0, 0
		for _, batch in ipairs(hands and hands.pool or {}) do n, times = n + batch.n, math.max(times, batch.times) end
		if n > 0 then fn(key, Book().items[key].link, n, times) end
	end
end

-- The account's sales since a time: { earned (net of the house's cut), lost (deposits), sold, posted (how many),
-- best ({ id, link, earned }: the item that brought the most, nil when none sold) }.
function ns.Week(since)
	local week = { earned = 0, lost = 0, sold = 0, posted = 0 }
	for key, item in pairs(Book().items) do
		local earned = 0
		for _, event in ipairs(item.log or {}) do
			if (event.t or 0) >= since then
				if event.k == "sold" then
					week.sold = week.sold + event.n
					earned = earned + (event.p or 0) * event.n
				elseif event.k == "post" then week.posted = week.posted + event.n
				elseif event.k == "back" or event.k == "cancel" then week.lost = week.lost + (event.d or 0) end
			end
		end
		week.earned = week.earned + earned
		if earned > 0 and (not week.best or earned > week.best.earned) then
			week.best = { id = tonumber(tostring(key):match("^%d+")), link = item.link, earned = earned }
		end
	end
	return week
end

-- The advice ------------------------------------------------------------------------------------------------------

-- One copy put up at price, with this deposit, against the merchant. Only what is still to win counts: the
-- deposits already lost are lost whichever way it goes. Its margin (0 or less: the merchant), and how many times
-- it may still come back unsold before the merchant wins (0: a single one more costs as much as the margin or more).
function ns.Verdict(vendor, price, deposit)
	local margin = math.floor(ns.Net(price) - vendor)
	if margin <= 0 then return margin end
	return margin, deposit > 0 and math.floor((margin - 1) / deposit) or nil
end

-- The copies you have, by story, the most costly first: { n, lost, times }; never back: times 0.
function ns.Copies(link, have)
	local hands = ns.Held(link)
	local list, left = {}, have or math.huge
	if hands then
		table.sort(hands.pool, function(a, b) return a.lost > b.lost end)
		for _, batch in ipairs(hands.pool) do
			if left <= 0 then break end
			local n = math.min(batch.n, left)
			local last = list[#list]
			if last and last.lost == batch.lost and last.times == batch.times then last.n = last.n + n
			else list[#list + 1] = { n = n, lost = batch.lost, times = batch.times } end
			left = left - n
		end
	end
	if have and left > 0 then list[#list + 1] = { n = left, lost = 0, times = 0 } end
	return list
end

local SHOWN = 3

-- The advice in one sentence, and its tone, the amounts for n copies. again: copies of it came back (put up
-- again, not up). times: how often the most tried one already did (as often as the gain stands: warned).
local function Advice(vendor, price, deposit, again, times, n)
	local margin, left = ns.Verdict(vendor, price, deposit)
	if margin <= 0 then return L.LEDGER_MERCHANT:format(U.Coins(vendor * n)), "bad" end
	local gain = math.floor(ns.Net(price * n) - vendor * n)
	if left == 0 then return L.LEDGER_RISK:format(U.Coins(deposit * n), U.Coins(gain)), "bad" end
	if left and times > 0 and times >= left then
		return L.LEDGER_WARN:format(times) .. " " .. L.LEDGER_AH:format(U.Coins(gain)), "warn"
	end
	local said = (again and L.LEDGER_AGAIN or L.LEDGER_AH):format(U.Coins(gain))
	if left then said = said .. " " .. L.LEDGER_LEFT:format(left) end
	return said, "good"
end

local function Times(copies)
	local most = 0
	for _, copy in ipairs(copies) do most = math.max(most, copy.times) end
	return most
end

-- A story, for information: what the deposits of these copies already cost, all of them.
local function Story(copy)
	if copy.times == 0 then return L.LEDGER_FRESH:format(copy.n) end
	if copy.lost <= 0 then return L.LEDGER_UNKNOWN:format(copy.n, copy.times) end
	return L.LEDGER_COPY:format(copy.n, copy.times, U.Coins(copy.lost * copy.n))
end

-- A deposit the game told for one (the Sell page, the auction house open): the house's rate kept for the duration.
function ns.NoteDeposit(link, duration, each)
	each = tonumber(each) or 0
	local vendor = ns.Vendor(link)
	if each > 0 and vendor > 0 and duration then Book().rates[tostring(duration)] = each / vendor end
end

-- A deposit for one, away from the auction house: the one this item cost when last posted or back, else the rate
-- your other sales paid for the duration you post for, times its merchant price; nil when nothing was ever posted.
function ns.DepositFor(link)
	local item = ns.History(link)
	local each = item and (item.postDeposit or item.lastDeposit)
	if each and each > 0 then return each end
	local settings = ns.Settings()
	local rate = Book().rates[tostring(settings and settings.duration or "2")]
	local vendor = ns.Vendor(link)
	if rate and vendor > 0 then return vendor * rate end
	return nil
end

-- The advice for the copies you hold, in words, and its tone. deposit: for one; quantity: how many go up.
function ns.VerdictText(link, vendor, price, have, deposit, quantity)
	vendor, price, deposit = tonumber(vendor) or 0, tonumber(price) or 0, tonumber(deposit) or 0
	if price <= 0 then return nil end
	if vendor <= 0 then return L.LEDGER_NO_VENDOR, "gold" end
	local copies = ns.Copies(link, have)
	local back = copies[1] and copies[1].times > 0
	local said, mood = Advice(vendor, price, deposit, back, Times(copies), tonumber(quantity) or 1)
	-- Copies back: their stories under it (never back: the sentence alone).
	if not back then return said, mood end
	local lines = { said }
	for index = 1, math.min(#copies, SHOWN) do lines[#lines + 1] = Story(copies[index]) end
	return table.concat(lines, "\n"), mood
end

-- Over an item that came back, wherever it is (bags, mail, merchant): the advice (one copy's, on a price still
-- recent, its age said), then one line per story.
function ns.TooltipCopies(link)
	local copies = ns.Copies(link)
	if not copies[1] then return nil end
	local price, age = ns.Worth(Key(link))
	local vendor = ns.Vendor(link)
	local deposit = ns.History(link).lastDeposit or 0
	local lines = {}
	if price and age <= STALE and vendor > 0 then
		local said = Advice(vendor, price, deposit, true, Times(copies), 1)
		if copies[2] or copies[1].n > 1 then said = said .. " " .. L.LEDGER_EACH end
		lines[1] = said .. " " .. L.LEDGER_PRICE_AGE:format(ns.Age(age))
	end
	for index = 1, math.min(#copies, SHOWN) do lines[#lines + 1] = Story(copies[index]) end
	return lines
end

-- /wauction bilan: what was sold, what came back, what the deposits cost.
function ns.LedgerReport()
	local rows, earned, lost = {}, 0, 0
	for key, item in pairs(Book().items) do
		earned, lost = earned + (item.earned or 0), lost + (item.lost or 0)
		if (item.times or 0) > 0 then rows[#rows + 1] = { key = key, id = tonumber(tostring(key):match("^%d+")), item = item } end
	end
	table.sort(rows, function(a, b) return a.item.lost > b.item.lost end)
	W.Print(L.LEDGER_TOTAL:format(U.Coins(earned), U.Coins(lost)))
	for index = 1, math.min(#rows, ROWS) do
		local row = rows[index]
		-- (its suffix kept: the link seen, else the name it was put up under)
		local label = row.item.link
		for name, key in pairs(Book().names) do
			if not label and key == row.key then label = name end
		end
		W.Print(L.LEDGER_ROW:format(label or (U.ItemLabel(row.id)), row.item.times, U.Coins(row.item.lost), row.item.sold))
	end
	if #rows > ROWS then W.Print(L.LEDGER_MORE:format(#rows - ROWS)) end
end

-- The mail --------------------------------------------------------------------------------------------------------


local function Attached(index, slot)
	local _, id, _, quantity = Safe(rawget(_G, "GetInboxItem"), index, slot)
	id = Key(Clean(Safe(rawget(_G, "GetInboxItemLink"), index, slot))) or tonumber(Clean(id))
	return id, quantity
end

-- A letter of the auction house about a sale of yours: kind "sold" (item, how many, received, the letter's sum)
-- or "back" (item, how many, canceled).
local function ReadMail(index)
	local invoice, name, _, bid, _, deposit, cut, _, _, _, count = Safe(rawget(_G, "GetInboxInvoiceInfo"), index)
	invoice = Clean(invoice)
	if invoice == "seller" then
		name = Clean(name)
		local id = name and Book().names[name]
		if not id then return nil end
		-- (received: the bid less the cut; the deposit given back is no gain. The letter's sum, its identity.)
		local earned = (tonumber(Clean(bid)) or 0) - (tonumber(Clean(cut)) or 0)
		return "sold", id, math.max(1, tonumber(Clean(count)) or 1), earned, earned + (tonumber(Clean(deposit)) or 0)
	end
	if invoice then return nil end
	local kind, canceled = U.AuctionLetter(index)
	if kind ~= "back" then return nil end
	-- (every attachment of it counted, the first one found giving the item)
	local key, total = nil, 0
	for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
		local id, quantity = Attached(index, slot)
		key = key or id
		if id and id == key then total = total + math.max(1, tonumber(Clean(quantity)) or 1) end
	end
	if not key then return nil end
	return "back", key, total, canceled == true
end

-- The inbox read: each letter counted once, however often it is shown. Twins (the same item, count and end)
-- counted as many times as there are of them. Letters gone after a full reading are forgotten, so that the next
-- one like them counts. Each character's mailbox its own.
function ns.ReadSalesMail()
	if not ns.On() then return end
	local book, now = Book(), time()
	-- (a letter come back was known by its count too before 1.3.22: an attachment taken out made it another one)
	local renamed = {}
	for key in pairs(book.seen) do
		local item = type(key) == "string" and key:match("^back:(.+):%d+:0$")
		if item then renamed[key] = "unsold:" .. item end
	end
	for old, new in pairs(renamed) do
		local list = book.seen[new] or {}
		for _, at in ipairs(book.seen[old]) do list[#list + 1] = at end
		book.seen[new], book.seen[old] = list, nil
	end
	-- (book.seen: the first character's to read it; each other one in its own box, started from it)
	local me = Me()
	book.owner = book.owner or me
	local seen = book.owner == me and book.seen or book.boxes[me]
	if type(seen) ~= "table" then
		seen = {}
		for key, list in pairs(book.seen) do seen[key] = { unpack(list) } end
		book.boxes[me] = seen
	end
	for key, list in pairs(seen) do
		for i = #list, 1, -1 do
			if now - list[i] > DAY then table.remove(list, i) end
		end
		if not list[1] then seen[key] = nil end
	end
	local shown, total = Safe(rawget(_G, "GetInboxNumItems"))
	shown, total = tonumber(Clean(shown)) or 0, tonumber(Clean(total))
	-- (first what waits attached: copies still yours)
	local waiting = {}
	for index = 1, shown do
		for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
			local id, quantity = Attached(index, slot)
			if id then waiting[id] = (waiting[id] or 0) + math.max(1, tonumber(Clean(quantity)) or 1) end
		end
	end
	book.mail[me] = waiting
	local matched, backs, unread = {}, {}, {}
	local complete = not total or shown >= total
	for index = 1, shown do
		local kind, id, quantity, earned, money = ReadMail(index)
		local _, _, _, _, _, _, daysLeft = Safe(GetInboxHeaderInfo, index)
		daysLeft = tonumber(Clean(daysLeft))
		if not daysLeft then
			complete = false
		else
			local ends = math.floor(now + daysLeft * DAY)
			if not kind then
				unread[#unread + 1] = ends
			else
				-- (earned: for "back", whether it was canceled)
				local key = kind == "back" and "unsold:" .. id or table.concat({ kind, id, quantity, money }, ":")
				local list = seen[key] or {}
				seen[key] = list
				local found
				for i, at in ipairs(list) do
					-- (a time left that says the full 30 days whatever its age tells no letter from another)
					if not matched[key .. "#" .. i] and (daysLeft == KEPT_MAIL / DAY or math.abs(at - ends) <= SAME) then
						found = i
						break
					end
				end
				if not found then
					list[#list + 1] = ends
					found = #list
					if kind == "sold" then
						ns.Sold(id, quantity, earned, math.min(now, ends - KEPT_MAIL))
					else
						local link = Clean(Safe(rawget(_G, "GetInboxItemLink"), index, 1))
						ns.CameBack(Key(link) == id and link or id, quantity, math.min(now, ends - KEPT_MAIL), earned)
						if link then backs[link] = true end
					end
				end
				matched[key .. "#" .. found] = true
			end
		end
	end
	if complete then
		for key, list in pairs(seen) do
			for i = #list, 1, -1 do
				local there = matched[key .. "#" .. i]
				-- (a letter not understood this time, ending then: kept)
				for _, ends in ipairs(unread) do there = there or math.abs(list[i] - ends) <= SAME end
				if not there then table.remove(list, i) end
			end
			if not list[1] then seen[key] = nil end
		end
	end
	-- Came back: what to do with it, said once as it arrives.
	for link in pairs(backs) do
		local lines = ns.TooltipCopies(link)
		for _, line in ipairs(lines or {}) do W.Print(L.LEDGER_LINE:format(link, line)) end
	end
end

-- Listening ---------------------------------------------------------------------------------------------------------

local function Asked(location, duration, quantity, commodity, each)
	if not (location and ns.On()) then return end
	local id = tonumber(Clean(Safe(C_Item and C_Item.GetItemID, location)))
	if not id then return end
	local link = Clean(Safe(C_Item and C_Item.GetItemLink, location))
	local AH = C_AuctionHouse
	local deposit
	if commodity then deposit = Safe(AH.CalculateCommodityDeposit, id, duration, quantity)
	else deposit = Safe(AH.CalculateItemDeposit, location, duration, quantity) end
	pending = { link = link or id, duration = duration, name = Clean(Safe(C_Item and C_Item.GetItemName, location)), quantity = quantity,
		deposit = tonumber(Clean(deposit)) or 0, have = U.ItemCount(id), at = GetTime(),
		each = tonumber(Clean(each)) }
end

ns.AtStart(function()
	-- Seen however the sale is made: Wanderer's window, the game's, another addon's.
	if hooksecurefunc and type(C_AuctionHouse) == "table" then
		for name, commodity in pairs({ PostItem = false, ConfirmPostItem = false, PostCommodity = true, ConfirmPostCommodity = true }) do
			if C_AuctionHouse[name] then
				-- (the price asked, each: a commodity's unit price, an item's buyout)
				hooksecurefunc(C_AuctionHouse, name, function(location, duration, quantity, fourth, fifth)
					Asked(location, duration, quantity, commodity, commodity and fourth or fifth)
				end)
			end
		end
	end
	if hooksecurefunc and type(C_AuctionHouse) == "table" and C_AuctionHouse.CancelAuction then
		hooksecurefunc(C_AuctionHouse, "CancelAuction", function(auctionID)
			if not ns.On() then return end
			local AH = C_AuctionHouse
			for index = 1, tonumber(Clean(Safe(AH.GetNumOwnedAuctions))) or 0 do
				local info = Safe(AH.GetOwnedAuctionInfo, index)
				if type(info) == "table" and Clean(info.auctionID) == Clean(auctionID) then
					local link = Clean(info.itemLink) or (type(info.itemKey) == "table" and tonumber(Clean(info.itemKey.itemID)))
					if link then ns.Canceled(link, tonumber(Clean(info.quantity)), tonumber(Clean(info.timeLeftSeconds))) end
					return
				end
			end
		end)
	end
	if hooksecurefunc and C_Container and C_Container.UseContainerItem then
		hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
			if not ns.On() then return end
			local merchant = rawget(_G, "MerchantFrame")
			if not (merchant and merchant:IsShown()) then return end
			local info = Safe(C_Container.GetContainerItemInfo, bag, slot)
			if type(info) ~= "table" then return end
			local link = Clean(info.hyperlink) or tonumber(Clean(info.itemID))
			-- (no merchant buys it: the click sold nothing)
			if link and ns.Vendor(link) > 0 then ns.GaveUp(link, tonumber(Clean(info.stackCount))) end
		end)
	end
	local events = CreateFrame("Frame")
	pcall(events.RegisterEvent, events, "AUCTION_HOUSE_AUCTION_CREATED")
	pcall(events.RegisterEvent, events, "MAIL_INBOX_UPDATE")
	pcall(events.RegisterEvent, events, "BAG_UPDATE_DELAYED")
	events:SetScript("OnEvent", function(_, event)
		if event == "MAIL_INBOX_UPDATE" then return ns.ReadSalesMail() end
		if event == "BAG_UPDATE_DELAYED" then return ns.On() and ns.TrimHeld() end
		if Posting() then ns.Posted(pending.link, pending.name, pending.quantity, pending.deposit, pending.have, pending.duration, pending.each) end
		pending = nil
	end)
end)
