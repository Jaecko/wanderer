local _, ns = ...
local L = ns.L

-- The run book (2026-12-12), phase 1: no window, only the recorder. Every dungeon run (a party instance) and every
-- tour (/wadventures tournee, outside) is written quietly in the account's WandererAdventuresBook: the time spent in it
-- (paused while AFK), the coins you picked up, the quests handed in, each item looted (its value at that moment: what
-- a merchant pays, and what it probably sells for at the auction), what was gathered (herbs, ore, skins, fish), the
-- durability lost (and its price once a repair has taught it), the deaths. A run is the same while you are out for
-- less than 10 minutes (death included) and while its copy is the same; a reset, 10 minutes outside, another dungeon
-- or 3 creatures of another copy close it. Raids are left alone for now. Only your own loot is read; nothing is
-- ever said in the chat unless you ask (/wadventures carnet). Off (the option), nothing is listened to.
-- Values the game hides (secret) are never compared or joined: they are passed over.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local KEEP = 500 -- runs kept by character (the oldest closed ones go first)
local GAP = 600 -- seconds out of a dungeon before its run is closed
local QUEST_WINDOW = 3 -- seconds after a quest is handed in: the items pushed are its reward
local LOOT_GRACE = 3 -- seconds after a loot window closed: still its loot
local COPY_SEEN = 3 -- creatures of another copy that make a new run
local ENTRY_HOUR = 3600
local GATHER = { herb = true, ore = true, skin = true, fish = true }
-- (the spells of the game, seen on you, and how long a loot window after them is theirs)
local SPELLS, VALID = {}, { herb = 3, ore = 3, skin = 3, fish = 30 }
for kind, ids in pairs({ herb = { 2366, 2368, 3570, 11993 }, ore = { 2575, 2576, 3564, 10248 },
	skin = { 8613, 8617, 8618, 10768 }, fish = U and U.FISHING_SPELLS }) do
	for _, id in ipairs(ids) do SPELLS[id] = kind end
end
local SOURCE_OF = { herb = "GameObject", ore = "GameObject", fish = "GameObject", skin = "Creature" }
local EVENTS = {
	"PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_LOGOUT", "CHAT_MSG_SYSTEM", "PLAYER_TARGET_CHANGED",
	"UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "CHAT_MSG_MONEY", "PLAYER_MONEY", "QUEST_TURNED_IN", "MERCHANT_SHOW",
	"MERCHANT_CLOSED", "CHAT_MSG_LOOT", "UNIT_SPELLCAST_SUCCEEDED", "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED",
	"GET_ITEM_INFO_RECEIVED", "UPDATE_INVENTORY_DURABILITY", "PLAYER_DEAD", "GROUP_ROSTER_UPDATE", "PLAYER_FLAGS_CHANGED",
}

local frame = CreateFrame("Frame")
local opened = {} -- kind -> the open run of this character (false: none)
local inside = false -- in a party instance
local entered = false -- the first loading screen has passed
local afk, merchantOpen = false, false
local spell, questUntil = nil, -100 -- spell: { kind, at, guid of the one window that was its own }
local lootOpen, lootHandled, lootSource, lootUntil, lootCount = false, false, "loot", -100, 0
local gathered = {} -- "kind:guid" -> true (a node opens several windows)
local pending = {} -- item id -> { entry = true } waiting for the game to know the item (entry.link kept)
local resumed -- the book whose items still unknown from before a reload have been asked again
local other -- { zu, guids, n }: creatures of another copy seen since the last visit
local lastMoney, moneyDelta = nil, 0
local patterns, Resume

-- Store -----------------------------------------------------------------------------------------------------------

local function Book()
	local book = WandererAdventuresBook
	if type(book) ~= "table" then book = {} WandererAdventuresBook = book end
	if type(book.runs) ~= "table" then book.runs = {} end
	if type(book.entries) ~= "table" then book.entries = {} end
	if type(book.rates) ~= "table" then book.rates = {} end
	if type(book.sessions) ~= "table" then book.sessions = nil end
	return book
end

ns.BookStore = Book

local function Now() return GetServerTime and GetServerTime() or time() end
ns.Now = Now

-- A place of the book, as one word: its kind and its name.
function ns.RunKey(kind, place) return tostring(kind) .. "|" .. tostring(place) end

local function Me()
	local guid, name = Clean(Safe(UnitGUID, "player")), Clean(Safe(UnitName, "player"))
	return guid or name or "?", name
end

function ns.BookOn()
	local settings = ns.Settings()
	return ns.On() and settings ~= nil and settings.book and true or false
end

local function Say(text)
	if Book().debug then W.Print(L.DEBUG_LINE:format(text)) end
end

-- Something counted changed (the run line draws it) / a run ended (the end card is made): said to RunLine.lua.
local function Changed() if ns.BookChanged then ns.BookChanged() end end

-- The run of this character still open, by kind ("dungeon" or "tour").
local function Open(kind)
	local run = opened[kind]
	if run and run.stop and not run.live then run = nil opened[kind] = nil end
	if run ~= nil then return run or nil end
	local guid, runs = Me(), Book().runs
	for index = #runs, 1, -1 do
		local found = runs[index]
		if found.char == guid and found.kind == kind and (not found.stop or found.live) then
			opened[kind] = found
			return found
		end
	end
	opened[kind] = false
end

-- The run that counts what happens now: the dungeon you are in, else the tour (never one taken out).
local function Active()
	local run = Open(inside and "dungeon" or "tour")
	if not run or run.removed or (inside and run.outAt) then return nil end
	return run
end

-- Time -------------------------------------------------------------------------------------------------------------

-- The time of a run, the one counting now included.
function ns.RunSecs(run)
	local live = run.inAt and not run.stop and math.max(0, Now() - run.inAt) or 0
	return (tonumber(run.secs) or 0) + live
end

local function Account(run, now)
	if run.inAt then
		run.secs = (run.secs or 0) + math.max(0, now - run.inAt)
		run.inAt = now
	end
end

-- Durability ---------------------------------------------------------------------------------------------------------

-- Slot by slot: { id of the item, its points, their most }.
local function Worn()
	local worn = {}
	for slot = 1, 19 do
		local now, most = Safe(GetInventoryItemDurability, slot)
		now, most = Clean(now), Clean(most)
		if type(now) == "number" and type(most) == "number" then
			worn[slot] = { id = Clean(Safe(GetInventoryItemID, "player", slot)), cur = now, max = most }
		end
	end
	return worn
end

local function Durability()
	local cur, max = 0, 0
	for _, piece in pairs(Worn()) do cur, max = cur + piece.cur, max + piece.max end
	return cur, max
end
ns.Durability = Durability

-- A piece changed or taken off is no wear: only the same item in the same slot is compared.
local function CheckWear(run)
	local worn, lost = Worn(), 0
	for slot, piece in pairs(worn) do
		local before = run.dur and run.dur[slot]
		if before and before.id == piece.id and piece.cur < before.cur then lost = lost + before.cur - piece.cur end
	end
	run.dur = worn
	if lost > 0 then
		run.wear = (run.wear or 0) + lost
		Changed()
	end
end

-- What the tooltips of the worn items say a repair costs, by missing point (a game that tells it, else nil).
local function TooltipRate()
	if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return nil end
	local cost = 0
	for slot = 1, 19 do
		local data = Clean(Safe(C_TooltipInfo.GetInventoryItem, "player", slot))
		local price = type(data) == "table" and Clean(data.repairCost)
		if type(price) == "number" then cost = cost + price end
	end
	local cur, max = Durability()
	if cost > 0 and max > cur then return cost / (max - cur) end
end

-- The price of a repair by point of durability, learned at a merchant (or from the tooltips), kept by character.
local function LearnRate()
	local guid, rates = Me(), Book().rates
	if not rates[guid] then rates[guid] = TooltipRate() end
end

function ns.RunRepair(run)
	if run.repair then return run.repair end
	local rate = tonumber(Book().rates[run.char])
	return rate and math.floor((tonumber(run.wear) or 0) * rate + 0.5) or nil
end

-- Runs -------------------------------------------------------------------------------------------------------------

local function Members() return math.max(1, tonumber(Clean(Safe(GetNumGroupMembers))) or 1) end

local function InstanceInfo()
	local name, _, _, _, _, _, _, mapID = Safe(GetInstanceInfo)
	return Clean(name), tonumber(Clean(mapID))
end

local function Trim(guid)
	local runs, count, index = Book().runs, 0, 1
	for _, run in ipairs(runs) do
		if run.char == guid then count = count + 1 end
	end
	while count > KEEP and index <= #runs do
		local run = runs[index]
		if run.char == guid and run.stop and not run.live then
			table.remove(runs, index)
			count = count - 1
		else
			index = index + 1
		end
	end
end

local function NewRun(kind, place, mapID, at)
	local guid, name = Me()
	local book = Book()
	local run = { char = guid, charName = name, kind = kind, place = place or "?", mapID = mapID,
		size = Members(), level = ns.Level(), start = at, secs = 0, coins = 0, quest = 0, items = {},
		gather = { herb = 0, ore = 0, skin = 0, fish = 0 }, wear = 0, deaths = 0, inAt = (not afk) and at or nil }
	run.dur = Worn()
	book.runs[#book.runs + 1] = run
	if kind == "dungeon" then book.entries[#book.entries + 1] = at end
	opened[kind] = run
	gathered, other, moneyDelta = {}, nil, 0
	Trim(guid)
	LearnRate()
	Say("run start " .. kind .. " " .. tostring(run.place))
	Changed()
	return run
end

local function CloseRun(run, stopAt)
	if run.live then -- (taken out before: already closed, only let go)
		run.live, run.outAt, run.lastOut, run.seg, run.dur, run.left = nil, nil, nil, nil, nil, nil
		opened[run.kind] = false
		return
	end
	if not run.outAt then CheckWear(run) end
	Account(run, Now())
	run.stop = stopAt or Now()
	LearnRate()
	run.repair = ns.RunRepair(run)
	run.inAt, run.outAt, run.lastOut, run.seg, run.dur, run.left = nil, nil, nil, nil, nil, nil
	opened[run.kind] = false
	if Book().debug then
		local counted = (run.coins or 0) + (run.quest or 0)
		Say(("run end %s: counted %s, received %s"):format(tostring(run.place), U.Coins(counted), U.Coins(moneyDelta)))
	end
	other, moneyDelta = nil, 0
	if ns.BookClosed then ns.BookClosed(run) end
	Changed()
end

local function Leave(run, now)
	CheckWear(run)
	Account(run, now)
	run.inAt, run.outAt, run.lastOut, run.left = nil, now, now, true
	Changed()
end

-- Back in (or on): outside for more than GAP, it was closed already.
local function Revive(run, now)
	if run.outAt and now - run.outAt > GAP then return CloseRun(run, run.outAt) end
	if run.outAt then
		run.outAt, run.seg = nil, now
		run.dur = Worn()
	end
	if not run.inAt and not afk and not run.live then run.inAt = now end
end

-- Where you are: opens, resumes, leaves or closes the runs. After every loading screen.
local function Evaluate()
	if resumed ~= Book() then Resume() end
	opened = {}
	local now = Now()
	local isIn, kind = Safe(IsInInstance)
	inside = isIn and kind == "party" and true or false
	local tour = Open("tour")
	if tour then
		if isIn then CloseRun(tour, now) else Revive(tour, now) end
	end
	local run = Open("dungeon")
	if inside then
		local name, mapID = InstanceInfo()
		if run and run.mapID == mapID and (not run.outAt or now - run.outAt <= GAP) then
			Revive(run, now)
		else
			if run then CloseRun(run, run.outAt or now) end
			NewRun("dungeon", name, mapID, now)
		end
	elseif run then
		if not run.outAt then Leave(run, now) end
		if now - run.outAt > GAP then CloseRun(run, run.outAt) end
	end
	lastMoney = Clean(Safe(GetMoney))
	Changed()
end

-- A dungeon left for more than GAP: closed at the hour it was left, whatever happens next.
local function CloseStale()
	local run = not inside and Open("dungeon")
	if run and run.outAt and Now() - run.outAt > GAP then CloseRun(run, run.outAt) end
end

-- Another copy of the dungeon: the old run ends where it was left, the time since the return starts the new one.
local function NewCopy(run, zu)
	local now = Now()
	Account(run, now)
	local at = run.seg or now
	local spent = math.min(run.secs or 0, math.max(0, now - at))
	run.secs = (run.secs or 0) - spent
	local cut, place, mapID = run.lastOut or at, run.place, run.mapID
	run.inAt = nil
	CloseRun(run, cut)
	local made = NewRun("dungeon", place, mapID, at)
	made.zu, made.secs = zu, spent
	made.inAt = (not afk) and now or nil
	Say("new copy " .. tostring(place))
end

-- The first creature seen tells the copy; the same copy as a run already closed is no new entry of the hour.
local function LearnCopy(run, zu)
	run.zu = zu
	local runs = Book().runs
	for index = #runs, 1, -1 do
		local before = runs[index]
		if before ~= run and before.char == run.char and before.kind == "dungeon" and before.mapID == run.mapID then
			if before.zu == zu then
				local entries = Book().entries
				for at = #entries, 1, -1 do
					if entries[at] == run.start then table.remove(entries, at) break end
				end
			end
			return
		end
	end
end

local function SeenUnit(unit)
	-- (a run taken out still tells a new copy)
	local run = inside and Open("dungeon")
	if not run or run.outAt then return end
	local guid = Clean(Safe(UnitGUID, unit))
	if type(guid) ~= "string" then return end
	-- Creature-0-server-instance-zoneUID-npc-spawn
	local zu = tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-(%d+)%-"))
	if not zu then return end
	if not run.zu then return LearnCopy(run, zu) end
	if zu == run.zu then other = nil return end
	if not run.left then return end
	if not other or other.zu ~= zu then other = { zu = zu, guids = {}, n = 0 } end
	if not other.guids[guid] then
		other.guids[guid] = true
		other.n = other.n + 1
	end
	if other.n >= COPY_SEEN then NewCopy(run, zu) end
end

-- The entries of the last hour (the game allows 5 per hour).
function ns.EntriesThisHour()
	local entries, now, count = Book().entries, Now(), 0
	for index = #entries, 1, -1 do
		if now - entries[index] >= ENTRY_HOUR then table.remove(entries, index) else count = count + 1 end
	end
	return count
end

-- Items --------------------------------------------------------------------------------------------------------------

-- "id" or "id:suffix" (the random suffix makes another item) and the id.
local function ItemKey(link)
	local id, suffix = link:match("item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d*)")
	id = id or link:match("item:(%d+)")
	if not id then return nil end
	suffix = tonumber(suffix)
	return (suffix and suffix ~= 0) and (id .. ":" .. suffix) or id, tonumber(id)
end
ns.BookItemKey = ItemKey

local function Info(link)
	local name, _, quality, _, _, _, _, _, _, _, sell, classID = Safe(C_Item and C_Item.GetItemInfo or GetItemInfo, link)
	if not Clean(name) then return nil end
	return { quality = tonumber(Clean(quality)) or 1, sell = tonumber(Clean(sell)) or 0,
		class = tonumber(Clean(classID)), bind = U.ItemBind(link) }
end

-- Its value now, by unit: what a merchant pays (vendor), and the probable value: the auction price (the Auction module,
-- seen within 7 days, 5% off) when it is worth more and the item can be sold there, else the merchant's.
local function Fill(entry, link)
	local info = Info(link)
	if not info then return false end
	local vendor, probable = info.sell, info.sell
	if info.class == 12 then
		vendor, probable = 0, 0
	else
		local auction = WandererAuction
		local price, age
		if auction and auction.Price then price, age = Safe(auction.Price, link) end
		price, age = tonumber(Clean(price)), tonumber(Clean(age))
		if price and age and age <= 7 and info.quality > 0 and info.bind ~= 1 then
			local net = math.floor(price * 0.95)
			if net > vendor then probable = net end
		end
	end
	entry.vendor, entry.probable, entry.quality = vendor, probable, info.quality
	entry.link = nil
	return true
end

-- Not known by the game yet: its link is kept in the book until it is.
local function Value(entry, id, link)
	if Fill(entry, link) then return end
	entry.link = link
	pending[id] = pending[id] or {}
	pending[id][entry] = true
end
ns.BookValue = Value

function Resume()
	resumed = Book()
	local function Again(items)
		for key, entry in pairs(items or {}) do
			local id = tonumber(tostring(key):match("^%d+"))
			if id and entry.link and not entry.vendor then Value(entry, id, entry.link) end
		end
	end
	for _, run in ipairs(Book().runs) do Again(run.items) end
	for _, session in ipairs(Book().sessions or {}) do Again(session.loot) end
end

local function AddItem(run, link, count, source)
	local key, id = ItemKey(link)
	if not key then return end
	local entry = run.items[key]
	if not entry then
		entry = { count = 0, source = source }
		run.items[key] = entry
	end
	entry.count = entry.count + count
	if not entry.vendor then Value(entry, id, link) end
	Say(("item %s x%d %s vendor=%s probable=%s"):format(key, count, source, tostring(entry.vendor), tostring(entry.probable)))
	Changed()
end

local function ItemKnown(id)
	id = tonumber(Clean(id)) or -1
	local list = pending[id]
	if not list then return end
	for entry in pairs(list) do
		if entry.vendor or Fill(entry, entry.link) then list[entry] = nil end
	end
	if not next(list) then pending[id] = nil end
	Changed()
end

-- Messages ------------------------------------------------------------------------------------------------------------

local function Patterns()
	if patterns then return patterns end
	patterns = { looted = U.LootPatterns("LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF"),
		pushed = U.LootPatterns("LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF"),
		money = U.LootPatterns("LOOT_MONEY_SPLIT", "YOU_LOOT_MONEY"),
		reset = U.FormatPattern(_G.INSTANCE_RESET_SUCCESS), others = U.FormatPattern(_G.LOOT_MONEY) }
	return patterns
end

local Coins, ReadItem = U and U.SaidMoney, U and U.ReadLoot

-- A loot window open, or closed a moment ago.
function ns.Looting() return lootOpen or GetTime() <= lootUntil end

local function OnLoot(text)
	local run = Active()
	text = Clean(text)
	if merchantOpen or type(text) ~= "string" then return end
	local list = Patterns()
	local link, count = ReadItem(text, list.looted)
	local pushed = false
	if not link then link, count = ReadItem(text, list.pushed) pushed = true end
	if not link or not link:find("|Hitem:", 1, true) then return end
	local now = GetTime()
	local source
	if pushed and now <= questUntil then
		source = "quest"
	elseif lootOpen or now <= lootUntil then
		source = lootSource
	elseif pushed then
		return -- (a trade, the mail, a gift: not earned by the run)
	else
		source = "roll"
	end
	ns.Sessions.Item(link, count or 1, source)
	if run then AddItem(run, link, count or 1, source) end
end

local function OnMoney(text)
	local run = Active()
	text = Clean(text)
	if type(text) ~= "string" then return end
	local list, amount = Patterns(), nil
	for _, pattern in ipairs(list.money) do
		local part = text:match(pattern.pattern)
		if part then amount = Coins(part) break end
	end
	if not amount and not (list.others and text:match(list.others)) then amount = Coins(text) end
	if not amount then return end
	ns.Sessions.Coins(amount)
	if not run then return end
	run.coins = (run.coins or 0) + amount
	Say("coins +" .. amount)
	Changed()
end

local function OnQuest(_, _, money)
	local run = Active()
	questUntil = GetTime() + QUEST_WINDOW
	if not run then return end
	money = tonumber(Clean(money))
	if money and money > 0 then
		run.quest = (run.quest or 0) + money
		Say("quest +" .. money)
		Changed()
	end
end

local function OnSystem(text)
	text = Clean(text)
	if type(text) ~= "string" or inside then return end
	local name = text:match(Patterns().reset or "^$")
	local run = name and Open("dungeon")
	if run and (run.place == name or not run.place) then CloseRun(run, run.outAt or Now()) end
end

-- Loot windows: what they are (a node, a corpse skinned, a fishing catch, a chest, a mob) and what was gathered -----------

-- The first thing looted, by its class, when no spell said what was gathered (herbs and ore from a node, leather from a corpse).
local function KindByItems(prefix)
	for slot = 1, tonumber(Clean(Safe(GetNumLootItems))) or 0 do
		local link = Clean(Safe(GetLootSlotLink, slot))
		if type(link) == "string" then
			local _, _, _, _, _, class, sub = U.ItemInstant(link)
			class, sub = tonumber(Clean(class)), tonumber(Clean(sub))
			if class == 7 and prefix == "GameObject" then
				if sub == 9 then return "herb" elseif sub == 7 then return "ore" end
			elseif class == 7 and sub == 6 and prefix == "Creature" then
				return "skin"
			end
		end
	end
end

local function OnLootOpened()
	if lootHandled then return end
	lootHandled, lootOpen = true, true
	lootCount = lootCount + 1
	local guid = Clean(Safe(GetLootSourceInfo, 1))
	local prefix = type(guid) == "string" and guid:match("^(%a+)%-") or nil
	local kind
	if Clean(Safe(IsFishingLoot)) == true then
		kind = "fish"
	elseif spell and GetTime() - spell.at <= VALID[spell.kind] and (not prefix or prefix == SOURCE_OF[spell.kind])
		and (spell.guid == nil or spell.guid == guid) then
		kind = spell.kind
		spell.guid = guid or false
	else
		kind = KindByItems(prefix)
	end
	lootSource = kind or (prefix == "GameObject" and "chest") or (prefix == "Creature" and "mob") or "loot"
	local run = Active()
	if not (kind and run) then return end
	local key = kind .. ":" .. (type(guid) == "string" and guid or ("#" .. lootCount))
	if gathered[key] then return end
	gathered[key] = true
	run.gather[kind] = (run.gather[kind] or 0) + 1
	Say("gather " .. kind)
	Changed()
end

-- Money and durability ------------------------------------------------------------------------------------------------

local function OnPlayerMoney()
	local money = Clean(Safe(GetMoney))
	if money and lastMoney and not merchantOpen and Active() then moneyDelta = moneyDelta + money - lastMoney end
	lastMoney = money or lastMoney
end

-- At a merchant who repairs: the price of the whole repair, by missing point, is learned.
local function OnMerchant()
	merchantOpen = true
	if not Clean(Safe(CanMerchantRepair)) then return end
	local cost = tonumber(Clean(Safe(GetRepairAllCost)))
	local cur, max = Durability()
	if cost and cost > 0 and max > cur then Book().rates[(Me())] = cost / (max - cur) end
end

local function CheckAFK()
	local value = Clean(Safe(UnitIsAFK, "player"))
	if value == nil then return end
	value = value and true or false
	if value == afk then return end
	afk = value
	local run = Active()
	if not run then return end
	if afk then
		Account(run, Now())
		run.inAt = nil
	elseif not run.outAt then
		run.inAt = Now()
	end
	Say(afk and "afk" or "back")
	Changed()
end

-- Events -------------------------------------------------------------------------------------------------------------

local function OnEvent(_, event, ...)
	if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		entered = true
		return Evaluate()
	elseif not entered then
		return
	end
	CloseStale()
	if event == "PLAYER_LOGOUT" then
		for _, run in ipairs({ Open("dungeon") or false, Open("tour") or false }) do
			if run and not run.outAt then Leave(run, Now()) end
		end
	elseif event == "CHAT_MSG_SYSTEM" then OnSystem((...))
	elseif event == "PLAYER_TARGET_CHANGED" then SeenUnit("target")
	elseif event == "UPDATE_MOUSEOVER_UNIT" then SeenUnit("mouseover")
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		local unit = ...
		if type(unit) == "string" then SeenUnit(unit) end
	elseif event == "CHAT_MSG_MONEY" then OnMoney((...))
	elseif event == "PLAYER_MONEY" then OnPlayerMoney()
	elseif event == "QUEST_TURNED_IN" then OnQuest(...)
	elseif event == "MERCHANT_SHOW" then OnMerchant()
	elseif event == "MERCHANT_CLOSED" then merchantOpen = false
	elseif event == "CHAT_MSG_LOOT" then OnLoot((...))
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local unit, _, spellID = ...
		local kind = unit == "player" and SPELLS[Clean(spellID)]
		if kind then spell = { kind = kind, at = GetTime() } end
	elseif event == "LOOT_READY" or event == "LOOT_OPENED" then OnLootOpened()
	elseif event == "LOOT_CLOSED" then
		lootOpen, lootHandled, lootUntil = false, false, GetTime() + LOOT_GRACE
	elseif event == "GET_ITEM_INFO_RECEIVED" then ItemKnown((...))
	elseif event == "UPDATE_INVENTORY_DURABILITY" then
		local run = Active()
		if run then CheckWear(run) end
	elseif event == "PLAYER_DEAD" then
		local run = Active()
		if run then
			run.deaths = (run.deaths or 0) + 1
			Say("death")
		end
	elseif event == "GROUP_ROSTER_UPDATE" then
		local run = Active()
		if run then run.size = math.max(tonumber(run.size) or 1, Members()) end
	elseif event == "PLAYER_FLAGS_CHANGED" then
		if (...) == "player" then CheckAFK() end
	end
end
frame:SetScript("OnEvent", OnEvent)

-- On or off (the option): off, nothing is listened to and the time stops counting.
function ns.BookListen()
	local on = ns.BookOn()
	for _, event in ipairs(EVENTS) do
		if not on then
			pcall(frame.UnregisterEvent, frame, event)
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			pcall(frame.RegisterUnitEvent, frame, event, "player")
		else
			pcall(frame.RegisterEvent, frame, event)
		end
	end
	if on then
		-- (turned on in the middle of the game: where you are is read now, else at the first loading screen)
		if entered or Safe(IsLoggedIn) then
			entered = true
			Evaluate()
		end
	else
		for _, run in ipairs({ Open("dungeon") or false, Open("tour") or false }) do
			if run and not run.outAt then Leave(run, Now()) end
		end
	end
	ns.Sessions.Listen()
	if ns.RunLineListen then ns.RunLineListen(on) end
end

-- Tours ----------------------------------------------------------------------------------------------------------------

-- Whether a tour is open now (the carnet's button says start or end).
function ns.BookTourOpen() return ns.BookOn() and Open("tour") ~= nil end

function ns.BookTour()
	if not ns.On() then return ns.SayOff() end
	if not ns.BookOn() then return W.Print(L.BOOK_OFF) end
	local tour = Open("tour")
	if tour then
		CloseRun(tour, Now())
		return W.Print(L.TOUR_OFF:format(tostring(tour.place)))
	end
	if Safe(IsInInstance) then return W.Print(L.TOUR_INSIDE) end
	local zone = Clean(Safe(GetRealZoneText)) or Clean(Safe(GetZoneText)) or "?"
	local mapID = C_Map and C_Map.GetBestMapForUnit and tonumber(Clean(Safe(C_Map.GetBestMapForUnit, "player")))
	NewRun("tour", zone, mapID or nil, Now())
	W.Print(L.TOUR_ON:format(zone))
end

-- The sums ---------------------------------------------------------------------------------------------------------------

-- What an item sold at the auction really fetched (the Auction module's sales book), net, by unit: nil when unknown or
-- when Auction is not there (then nothing changes).
local function RealPrice(key)
	local auction = WandererAuction
	if not (auction and type(auction.Sold) == "function") then return nil end
	local price = tonumber(Clean(Safe(auction.Sold, tonumber(key) or key)))
	return price and price > 0 and math.floor(price + 0.5) or nil
end
ns.BookRealPrice = RealPrice

-- What a run is worth, in copper: sure (the merchant's prices) and probable (the auction's where it is likely, an
-- item already sold there at the price it really fetched), the repair taken off; gross is before the repair; gather
-- the part of the probable that is gathered; top the dearest item, one of it (topKey: which). parts says where it comes from, for
-- each way of counting: coins, quests, merchant (items, the gathered ones apart), plus (what the auction adds to the
-- merchant's price), gather, repair; kindSure and kindProbable the gathered part by kind (skin, herb, ore, fish).
function ns.RunValues(run)
	local sure, probable, gather, top, topKey = 0, 0, 0, 0, nil
	local vendorSure, vendorProb, plus, gatherSure = 0, 0, 0, 0
	local kindSure, kindProb = {}, {}
	for key, entry in pairs(run.items or {}) do
		local count = tonumber(entry.count) or 0
		local unitSure = tonumber(entry.vendor) or 0
		local unitProb = RealPrice(key) or tonumber(entry.probable) or 0
		local s, p = count * unitSure, count * unitProb
		sure, probable = sure + s, probable + p
		if GATHER[entry.source] then
			gather, gatherSure = gather + p, gatherSure + s
			kindSure[entry.source] = (kindSure[entry.source] or 0) + s
			kindProb[entry.source] = (kindProb[entry.source] or 0) + p
		else
			local own = math.min(s, p)
			vendorSure, vendorProb, plus = vendorSure + s, vendorProb + own, plus + p - own
		end
		if count > 0 and unitProb > top then top, topKey = unitProb, key end
	end
	local coins, quest = tonumber(run.coins) or 0, tonumber(run.quest) or 0
	local base = coins + quest
	local repair = ns.RunRepair(run) or 0
	return { sure = base + sure - repair, probable = base + probable - repair, gross = base + probable,
		gather = gather, top = top, topKey = topKey, secs = ns.RunSecs(run), kindSure = kindSure, kindProbable = kindProb,
		parts = {
			sure = { coins = coins, quest = quest, merchant = vendorSure, plus = 0, gather = gatherSure, repair = repair },
			probable = { coins = coins, quest = quest, merchant = vendorProb, plus = plus, gather = gather, repair = repair },
		} }
end

local function Median(list)
	if #list == 0 then return 0 end
	local sorted = { unpack(list) }
	table.sort(sorted)
	local mid = #sorted
	if mid % 2 == 1 then return sorted[(mid + 1) / 2] end
	return (sorted[mid / 2] + sorted[mid / 2 + 1]) / 2
end

local function Rates(values)
	local sure, probable, secs = 0, 0, 0
	for _, value in ipairs(values) do sure, probable, secs = sure + value.sure, probable + value.probable, secs + value.secs end
	local count = math.max(1, #values)
	local hours = secs / 3600
	return { sure = sure / count, probable = probable / count }, { sure = hours > 0 and sure / hours or 0, probable = hours > 0 and probable / hours or 0 }, secs
end

-- The means of each part of the money, by run, for each way of counting.
local function PartMeans(values)
	local means = { sure = {}, probable = {} }
	for mode, sum in pairs(means) do
		for _, name in ipairs({ "coins", "quest", "merchant", "plus", "gather", "repair" }) do
			local total = 0
			for _, value in ipairs(values) do total = total + value.parts[mode][name] end
			sum[name] = total / math.max(1, #values)
		end
	end
	return means
end

-- Place by place for a character: runs, time, and the money by run and by hour (total over total time, not a mean
-- of ratios), sure and probable. An exceptional run (one item worth more than half of it and its money by hour more
-- than twice the median of the others) is left out of the means, and counted: the means with it are given too (outs: those left
-- out, each { run, value }). skip: a run not counted at all (the one an end card tells about, against the others).
-- Also: key, size (the usual group), kinds (what was gathered, by kind), parts (the means of each part of the money).
function ns.BookSummary(charGUID, skip)
	local groups, order = {}, {}
	for _, run in ipairs(Book().runs) do
		if run.char == charGUID and run ~= skip and not run.removed and ns.RunSecs(run) > 0 then
			local key = ns.RunKey(run.kind, run.place)
			if not groups[key] then
				groups[key] = { key = key, place = run.place, kind = run.kind, values = {}, runs = {} }
				order[#order + 1] = groups[key]
			end
			local group = groups[key]
			group.values[#group.values + 1] = ns.RunValues(run)
			group.runs[#group.runs + 1] = run
		end
	end
	local result = {}
	for _, group in ipairs(order) do
		local values, kept, left, outs = group.values, {}, 0, {}
		local probables, rates = {}, {}
		for index, value in ipairs(values) do probables[index], rates[index] = value.probable, value.probable / value.secs end
		for index, value in ipairs(values) do
			local others = {}
			for at, rate in ipairs(rates) do if at ~= index then others[#others + 1] = rate end end
			if #others > 0 and value.gross > 0 and value.top > value.gross / 2 and rates[index] > 2 * Median(others) then
				left = left + 1
				outs[#outs + 1] = { run = group.runs[index], value = value }
			else
				kept[#kept + 1] = value
			end
		end
		if #kept == 0 then kept, left, outs = values, 0, {} end
		local perRun, perHour, secs = Rates(kept)
		local allRun, allHour, allSecs = Rates(values)
		local gross, gather = 0, 0
		for _, value in ipairs(kept) do gross, gather = gross + value.gross, gather + value.gather end
		local sizes, size, kinds = {}, 1, {}
		for _, run in ipairs(group.runs) do
			local n = tonumber(run.size) or 1
			sizes[n] = (sizes[n] or 0) + 1
			for kind in pairs(GATHER) do kinds[kind] = (kinds[kind] or 0) + (tonumber(run.gather and run.gather[kind]) or 0) end
		end
		for n, count in pairs(sizes) do
			if count > (sizes[size] or 0) or (count == sizes[size] and n > size) then size = n end
		end
		result[#result + 1] = { key = group.key, place = group.place, kind = group.kind, runs = #values, kept = #kept, outliers = left,
			outs = outs, secs = secs, avg = secs / #kept, median = Median(probables), gather = gross > 0 and gather / gross or 0,
			perRun = perRun, perHour = perHour, all = { perRun = allRun, perHour = allHour, secs = allSecs }, size = size, kinds = kinds,
			mapID = group.runs[1].mapID, parts = PartMeans(kept) }
	end
	table.sort(result, function(a, b) return tostring(a.place) < tostring(b.place) end)
	return result
end

-- The runs of a place of this character (those kept in the book, not removed), the newest first.
function ns.BookRuns(charGUID, key)
	local list = {}
	for _, run in ipairs(Book().runs) do
		if run.char == charGUID and not run.removed and ns.RunSecs(run) > 0 and ns.RunKey(run.kind, run.place) == key then
			list[#list + 1] = run
		end
	end
	table.sort(list, function(a, b) return (tonumber(a.start) or 0) > (tonumber(b.start) or 0) end)
	return list
end

-- Where this character earns the most, for the Auction module's page of where the money is: { name, perHour, runs, mean (words), last,
-- open() }, by the way of counting chosen in the book. Nil when Adventures is off.
_G.WandererAdventures = { GoldPlaces = function()
	if not (ns.ready and ns.On()) then return nil end
	local list, me, mode = {}, ns.BookMe(), ns.BookMode()
	for _, row in ipairs(ns.BookOn() and ns.BookSummary(me) or {}) do
		list[#list + 1] = { name = ns.PlaceName(row), perHour = row.perHour[mode], runs = row.runs, mean = ns.Clock(row.avg),
			last = tonumber(ns.BookRuns(me, row.key)[1].start), open = function()
				ns.OpenBook("carnet")
				ns.Carnet.Choose(row.kind, row.place)
			end }
	end
	return list
end }

-- A run taken out of the means (kept in the book, marked): the player's own word. The one counting now is closed; a
-- dungeon's stays "live" (Open) so that staying inside makes no second run and no second entry.
function ns.BookRemove(run)
	if type(run) ~= "table" then return end
	run.removed = true
	if not run.stop then
		Account(run, Now())
		run.inAt, run.stop = nil, Now()
		if run.kind == "dungeon" then run.live = true else opened[run.kind] = false end
	end
	Changed()
end

-- How the carnet counts, for this character: "sure" or "probable" (the default).
function ns.BookMode(set)
	local db = ns.DB()
	if set == "sure" or set == "probable" then db.bookMode = set end
	return db.bookMode == "sure" and "sure" or "probable"
end

-- The run counting now (the dungeon you are in, else the tour) and the character's own id.
function ns.BookActive() return ns.BookOn() and Active() or nil end
function ns.BookMe() return (Me()) end

-- Every second (RunLine.lua): a run left for more than 10 minutes is closed, even when nothing else happens.
function ns.BookTick()
	if entered and ns.BookOn() then CloseStale() end
end

-- The book said in the chat (only on request).
local function Clock(secs) return U.Clock(math.floor(secs + 0.5)) end
ns.Clock = Clock

function ns.BookPrint()
	if not ns.On() then return ns.SayOff() end
	if not ns.BookOn() then return W.Print(L.BOOK_OFF) end
	local list = ns.BookSummary((Me()))
	if #list == 0 then return W.Print(L.BOOK_EMPTY) end
	local Money = U.Coins
	for _, row in ipairs(list) do
		W.Print(L.BOOK_LINE:format(tostring(row.place), row.runs, Clock(row.avg), Money(row.perRun.sure), Money(row.perRun.probable),
			Money(row.perHour.sure), Money(row.perHour.probable)))
		if row.outliers > 0 then
			W.Print(L.BOOK_LEFT_OUT:format(row.outliers, Money(row.all.perHour.sure), Money(row.all.perHour.probable)))
		end
	end
	W.Print(L.BOOK_ENTRIES:format(ns.EntriesThisHour()))
end

function ns.BookDebug()
	local book = Book()
	book.debug = not book.debug or nil
	W.Print(book.debug and L.DEBUG_ON or L.DEBUG_OFF)
end

-- The slash words of the book; false for anything else (the window opens).
function ns.BookSlash(message)
	-- (folded: the capitals of an accented word are not lowered by the game)
	local word, rest = U.Fold(message):match("^%s*(%S+)%s*(%S*)")
	if word == "carnet" or word == "book" then
		-- (the carnet's page; "carnet texte": the old summary in the chat)
		if rest == "texte" or rest == "text" or not (ns.On() and ns.OpenBook("carnet")) then ns.BookPrint() end -- (off: said, no page)
	elseif word == "debug" then ns.BookDebug()
	elseif word == "tournee" or word == "tour" then ns.BookTour()
	else return false end
	return true
end
