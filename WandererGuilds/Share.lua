local _, ns = ...

-- Sharing with the guild (off until the player turns it on, each part chosen): what the game does not share itself,
-- between members who use the Guilds module. Each player publishes only their own card:
--   main and characters (from Wanderer's ledger of your characters), roles, raids wanted and when (the Raids tab),
--   gear (what you wear, its average level), keys and attunements, the dungeon quests of your log (the Quests module),
--   the recipes you know (the Professions module); and, apart, what you saw in the guild bank.
-- By addon messages (nothing in any chat): a short "hello" in the guild channel with the date of your card; who has an
-- older one asks you in a whisper, you answer in a whisper. A card is taken only from its own owner (the game says
-- who sent a message: nobody can write another's card); a bank seen is taken from any member, shown only to members of
-- the same rank or higher (never more than the one who saw it could see). Nothing is relayed for someone else.
-- Slow on purpose (one piece of a message every 1.2 seconds), paused in a fight and in an instance (the kit's
-- U.AddonChannel).

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local PREFIX = "WGuild1"
local CHUNK = 230 -- letters of a message's piece
local EVERY = 1.2 -- seconds between two pieces
local BURST = 3 -- pieces at once before waiting
local HELLO_AGAIN = 300 -- seconds between two hellos at most
local HELLO_SAME = 1800 -- seconds before the same hello is said again after a loading screen
local CARD_SKILLS = 1800 -- seconds between two new dates of the card when only trade ranks changed
local HELLO_LEAST = 120 -- seconds between two hellos at least (unless asked by the player)
local ANSWER_AGAIN = 60 -- seconds before answering the same member again
local CARD_VERSION = 1

local SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
-- Keys and attunements (items carried, quests done), as Forever's data names them.
ns.KEYS = { 6893, 7146, 5396, 13704, 11140, 11000, 18249, 12382, 12344, 12324, 16309, 17191 }
ns.ATTUNEMENTS = { { id = "mc", quest = 7848 }, { id = "bwl", quest = 7761 } }

local function Now() return time and time() or 0 end
local function Settings() return ns.Settings() end
local function On()
	local settings = Settings()
	return settings and settings.enabled and settings.share and true or false
end
function ns.Sharing() return On() end
local function Part(key)
	local settings = Settings()
	return On() and settings[key] ~= false
end

-- Store -----------------------------------------------------------------------------------------------------------------

-- The cards received for this guild: full name -> card ({ t, main, chars, roles, raid, grid, ilvl, gear, keys, att,
-- quests, recipes, got }); the bank seen: { t, by, rank, tabs }.
local function Cards()
	local data = ns.GuildData()
	data.cards = type(data.cards) == "table" and data.cards or {}
	return data.cards
end
function ns.Card(full) return full and Cards()[full] or nil end
function ns.ForgetCard(full) if full then Cards()[full] = nil end end -- (one who left the guild)
function ns.Cards() return Cards() end
function ns.SharedBank()
	local data = ns.GuildData()
	return type(data.bank) == "table" and data.bank or nil
end

-- Encoding: fields "key^value" separated by "~"; lists by ","; quests "area:q.q;area:q"; gear "slot=id:enchant".
local function Join(list, sep) return table.concat(list, sep or ",") end
local function Split(text, sep)
	local out = {}
	if type(text) ~= "string" or text == "" then return out end
	for piece in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
	return out
end

local function Encode(card)
	local fields = { "v^" .. CARD_VERSION, "t^" .. (card.t or 0) }
	local function Add(key, value) if value and value ~= "" then fields[#fields + 1] = key .. "^" .. value end end
	Add("m", card.main)
	Add("c", card.chars and Join(card.chars))
	Add("r", card.roles)
	Add("w", card.raid and "1" or nil)
	Add("g", card.grid)
	Add("l", card.ilvl and tostring(card.ilvl))
	if card.gear then
		local gear = {}
		for slot, item in pairs(card.gear) do gear[#gear + 1] = slot .. "=" .. item end
		table.sort(gear)
		Add("e", Join(gear))
	end
	Add("k", card.keys and Join(card.keys))
	Add("a", card.att and Join(card.att))
	if card.quests then
		local quests = {}
		for area, list in pairs(card.quests) do quests[#quests + 1] = area .. ":" .. Join(list, ".") end
		table.sort(quests)
		Add("q", Join(quests, ";"))
	end
	Add("p", card.recipes and Join(card.recipes))
	Add("s", card.spec)
	Add("x", card.race and card.sex and (card.race .. "," .. card.sex))
	Add("f", card.reps)
	Add("u", card.skills)
	Add("z", card.resist)
	return Join(fields, "~")
end

local function Numbers(text, sep)
	local out = {}
	for _, piece in ipairs(Split(text, sep or ",")) do
		local number = tonumber(piece)
		if number then out[#out + 1] = number end
	end
	return out
end

local function Decode(text)
	local card = {}
	for _, field in ipairs(Split(text, "~")) do
		local key, value = field:match("^(%a)%^(.*)$")
		if key then card[key] = value end
	end
	if tonumber(card.v) ~= CARD_VERSION then return nil end
	local out = { t = tonumber(card.t) or 0, main = card.m, roles = card.r, raid = card.w == "1", ilvl = tonumber(card.l) }
	if card.c then out.chars = Split(card.c, ",") end
	if card.g and card.g:match("^%x+$") and #card.g == 42 then out.grid = card.g end
	if card.e then
		out.gear = {}
		for _, piece in ipairs(Split(card.e, ",")) do
			local slot, item = piece:match("^(%d+)=(%d+:?%d*)$")
			if slot then out.gear[tonumber(slot)] = item end
		end
	end
	if card.k then out.keys = Numbers(card.k) end
	-- (only those known here: a newer the Guilds module may send others)
	if card.a then
		local att = {}
		for _, id in ipairs(Split(card.a, ",")) do
			for _, item in ipairs(ns.ATTUNEMENTS) do if item.id == id then att[#att + 1] = id end end
		end
		out.att = att[1] and att or nil
	end
	if card.q then
		out.quests = {}
		for _, piece in ipairs(Split(card.q, ";")) do
			local area, list = piece:match("^(%d+):(.*)$")
			if area then out.quests[tonumber(area)] = Numbers(list, ".") end
		end
	end
	if card.p then out.recipes = Numbers(card.p) end
	-- (talents: "Branch:points;Branch:points", the branches named in the sender's language)
	if card.s and card.s:match("^[^~^]+$") then out.spec = card.s end
	-- (the character sheet: race and sex for a model, reputations "faction:standing", skills "name:rank:most",
	-- resistances "fire,nature,frost,shadow,arcane")
	if card.x then
		local race, sex = card.x:match("^(%d+),(%d)$")
		out.race, out.sex = tonumber(race), tonumber(sex)
	end
	if card.f and card.f:match("^[%d:,]+$") then out.reps = card.f end
	if card.u and card.u:match("^[^~^]+$") then out.skills = card.u end
	if card.z and card.z:match("^[%d,]+$") then out.resist = card.z end
	if out.roles and not out.roles:match("^[THD]*$") then out.roles = nil end
	return out
end
ns.EncodeCard, ns.DecodeCard = Encode, Decode -- (tests)

-- Your own card -----------------------------------------------------------------------------------------------------

-- A character of the ledger as the roster has it, never another player's of the same name: by its realm (its name
-- alone only on yours), and its class.
local function InRoster(who, realm)
	local member = ns.Member(who.name .. "-" .. (who.realm or realm or ""):gsub("[%s%-]", ""))
		or ((who.me or not who.realm or who.realm == realm) and ns.Member(who.name)) or nil
	if member and not who.me and who.class and member.class and who.class ~= member.class then return nil end
	return member
end

-- Your characters in this guild (Wanderer's ledger, as the roster names them) and the main among them.
local function MyCharacters()
	local mine, main = {}, nil
	local realm = Clean(Safe(GetRealmName))
	for _, who in ipairs(W.Characters(false)) do
		local member = InRoster(who, realm)
		if member then
			mine[#mine + 1] = member.full
			if who.main or (not main and who.me) then main = member.full end
		end
	end
	table.sort(mine)
	return mine, main
end
ns.MyCharacters = MyCharacters

local function Gear()
	local gear = {}
	for _, slot in ipairs(SLOTS) do
		local link = Clean(Safe(GetInventoryItemLink, "player", slot))
		local id, enchant
		if type(link) == "string" then id, enchant = link:match("item:(%d+):(%d*)") end
		if id then gear[slot] = id .. (enchant and enchant ~= "" and enchant ~= "0" and (":" .. enchant) or "") end
	end
	local _, equipped = Safe(rawget(_G, "GetAverageItemLevel"))
	return gear, equipped and math.floor(Clean(equipped) or 0) or nil
end

-- Your talents: points in each branch, the most first ("Feral:31;Restoration:20"), from Wanderer's reading of the tree.
local function Spec()
	local tree = W.TalentTree()
	if type(tree) ~= "table" or type(tree.nodes) ~= "table" then return nil end
	local points = {}
	for _, node in ipairs(tree.nodes) do
		if node.branch and (node.ranks or 0) > 0 then points[node.branch] = (points[node.branch] or 0) + node.ranks end
	end
	local out = {}
	for branch, count in pairs(points) do
		local name = (tree.names and tree.names[branch] or tostring(branch)):gsub("[~^:;,|]", " ")
		out[#out + 1] = { name = name, count = count }
	end
	table.sort(out, function(a, b) return a.count > b.count end)
	local words = {}
	for _, item in ipairs(out) do words[#words + 1] = item.name .. ":" .. item.count end
	return words[1] and Join(words, ";") or nil
end

-- Who you are on the sheet: race (its number) and sex.
local function RaceSex()
	local _, _, race = Safe(UnitRace, "player")
	return tonumber(Clean(race)), tonumber(Clean(Safe(UnitSex, "player")))
end

-- Your reputations: "faction:standing" (standing 1 hated to 8 exalted), every faction you know.
local function Reputations()
	local out = {}
	for id, standing in pairs(W.Reputations()) do out[#out + 1] = id .. ":" .. standing end
	table.sort(out) -- (always in the same order: the card is said again only when something changed)
	return out[1] and Join(out) or nil
end

-- Your skills: trades and weapons, "name:rank:most" (names in your language), headers left out.
local function Skills()
	local out = {}
	for _, skill in ipairs(U.Skills()) do
		if not skill.header and skill.rank and (skill.most or 0) > 1 then
			out[#out + 1] = skill.name:gsub("[~^:;,|]", " ") .. ":" .. skill.rank .. ":" .. skill.most
		end
	end
	return out[1] and Join(out, ";") or nil
end

-- Your resistances (fire, nature, frost, shadow, arcane).
local function Resistances()
	local out = {}
	for _, school in ipairs({ 2, 3, 4, 5, 6 }) do
		local _, total = Safe(rawget(_G, "UnitResistance"), "player", school)
		out[#out + 1] = tonumber(Clean(total)) or 0
	end
	return Join(out)
end

local function Keys()
	local keys, att = {}, {}
	for _, id in ipairs(ns.KEYS) do
		if U.ItemCount(id, true) > 0 then keys[#keys + 1] = id end
	end
	local done = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
	for _, item in ipairs(ns.ATTUNEMENTS) do
		if done and Clean(Safe(done, item.quest)) then att[#att + 1] = item.id end
	end
	return keys, att
end

local function Family(name, fn, ...)
	local addon = rawget(_G, name)
	if type(addon) ~= "table" or type(addon[fn]) ~= "function" then return nil end
	local ok, value = pcall(addon[fn], ...)
	return ok and value or nil
end

function ns.MyCard()
	local settings = Settings() or {}
	local card = { t = 0 }
	if Part("shareMain") then card.chars, card.main = MyCharacters() end
	if On() then
		card.roles = type(settings.roles) == "string" and settings.roles or nil
		card.spec = Spec()
		card.raid = settings.raid and true or false
		if card.raid and type(settings.grid) == "string" and settings.grid:find("[^0]") then card.grid = settings.grid end
	end
	if Part("shareGear") then
		card.gear, card.ilvl = Gear()
		card.race, card.sex = RaceSex()
		card.resist = Resistances()
	end
	if Part("shareSheet") then
		card.reps, card.skills = Reputations(), Skills()
	end
	if Part("shareKeys") then card.keys, card.att = Keys() end
	if Part("shareQuests") then card.quests = Family("WandererQuests", "DungeonQuests") end
	if Part("shareRecipes") then card.recipes = Family("WandererProfessions", "KnownRecipes") end
	return card
end

-- The card as it would be sent; its date changes only when its words do (kept for the character).
local function Published()
	local db = ns.Character()
	local card = ns.MyCard()
	local words = Encode(card)
	if db.cardWords ~= words then
		-- (only the ranks of the trades changed: a new date at most every half hour; anything else at once)
		local shape = (words:gsub("([^;:~^]+):%d+:(%d+)", "%1:%2"))
		local ranksOnly = db.cardShape == shape and db.cardTime and Now() - db.cardTime < CARD_SKILLS
		db.cardWords, db.cardShape = words, shape
		if not ranksOnly then db.cardTime = Now() end
	end
	card.t = db.cardTime or 0
	return card.t, Encode(card)
end

-- The channel (the kit's U.AddonChannel: pieces, slow, paused in a fight and in an instance) ---------------------------

local channel
local function Send(kind, text, chatType, target, key)
	if channel then channel:Send(kind .. "|" .. text, chatType, target, key) end
end
ns.ShareQueue = function() return channel and channel.queue or {} end -- (tests)

-- Talking ----------------------------------------------------------------------------------------------------------------

local helloAt, helloSaid, helloLater, answered, asked = 0, nil, false, {}, {}
-- What was asked of the members and not answered yet ("C" cards, "B" the bank): the pages say they wait, for a while.
local awaiting, ANSWER_WAIT = {}, 25
function ns.ShareWaiting(what)
	local now = Now()
	for key, at in pairs(awaiting) do
		if now - at >= ANSWER_WAIT then awaiting[key] = nil
		elseif key:sub(1, 1) == what then return true end
	end
	return false
end

-- "Here is the date of my card (and of the bank I saw)": when it changed, else not more than every five minutes.
function ns.Hello(force, again)
	if not On() or not ns.InGuild() then return end
	local stamp = Published()
	local bank = ns.SharedBank()
	local myBank = Part("shareBank") and bank and bank.by == ns.MyFull() and bank.t or 0
	local said = stamp .. ":" .. myBank
	if not force and said == helloSaid and Now() - helloAt < (again or HELLO_AGAIN) then return end
	-- (a card that changes often, a weapon skill rising: said at most every two minutes)
	if not force and Now() - helloAt < HELLO_LEAST then
		if not helloLater then
			helloLater = true
			C_Timer.After(HELLO_LEAST - (Now() - helloAt) + 1, function() helloLater = false ns.Hello() end)
		end
		return
	end
	helloAt, helloSaid = Now(), said
	Send("H", stamp .. ":" .. myBank, "GUILD", nil, "hello")
end

-- The tabs of a bank as sent (in tab order, so two equal banks give the same words).
local function BankTabs(tabs)
	local out = {}
	for tab, info in pairs(tabs or {}) do out[#out + 1] = { tab, tab .. "=" .. (info.name or ""):gsub("[~^=;,|]", " ") .. "=" .. (info.items or "") } end
	table.sort(out, function(a, b) return a[1] < b[1] end)
	for at, item in ipairs(out) do out[at] = item[2] end
	return Join(out, ";")
end

local function Answer(kind, to)
	local key = kind .. to
	if answered[key] and Now() - answered[key] < ANSWER_AGAIN then return end
	answered[key] = Now()
	if kind == "C" then
		local _, words = Published()
		Send("C", words, "WHISPER", to, "card")
	elseif kind == "B" then
		local bank = ns.SharedBank()
		if not (bank and bank.by == ns.MyFull() and Part("shareBank")) then return end
		Send("B", bank.t .. "~" .. (bank.rank or 99) .. "~" .. BankTabs(bank.tabs), "WHISPER", to, "bank")
	end
end

local function StoreBank(sender, text)
	local t, rank, tabs = text:match("^(%d+)~(%d+)~(.*)$")
	t, rank = tonumber(t), tonumber(rank)
	if not t then return end
	local sent = t
	-- (a clock ahead of yours never holds back the readings to come)
	t = math.min(t, Now())
	local data = ns.GuildData()
	if type(data.bank) == "table" and math.min(data.bank.t or 0, Now()) >= t then return end
	-- (that very reading, already kept: its date ahead of yours makes it no newer)
	local seen = U.Sub(data, "bankSent")
	if seen[sender] == sent then return end
	seen[sender] = sent
	local bank = { t = t, by = sender, rank = rank, tabs = {} }
	for _, piece in ipairs(Split(tabs, ";")) do
		local tab, name, items = piece:match("^(%d+)=([^=]*)=(.*)$")
		if tab then bank.tabs[tonumber(tab)] = { name = name, items = items } end
	end
	data.bank = bank
end

-- A whole message heard (sender: the game's own word for who sent it; chatType "GUILD" or "WHISPER").
function ns.OnShare(sender, text, chatType)
	if type(text) ~= "string" or type(sender) ~= "string" then return end
	local member = ns.Member(sender)
	-- (only members of the guild, never yourself)
	if not member or member.full == ns.MyFull() then return end
	local kind, whole = text:match("^(%u)|(.*)$")
	-- (sharing off: nothing asked of anybody, nothing kept)
	if not kind or not On() then return end
	if kind == "H" and chatType == "GUILD" then
		local stamp, bankStamp = whole:match("^(%d+):(%d+)$")
		stamp, bankStamp = tonumber(stamp), tonumber(bankStamp)
		local known = Cards()[member.full]
		local function Ask(what)
			local key = what .. member.full
			if asked[key] and Now() - asked[key] < ANSWER_AGAIN then return end
			asked[key], awaiting[key] = Now(), Now()
			C_Timer.After(1 + math.random() * 5, function() Send("Q", what, "WHISPER", member.full) end)
		end
		if stamp and stamp > 0 and (not known or (known.t or 0) < stamp) then Ask("C") end
		local bank = ns.SharedBank()
		if bankStamp and bankStamp > 0 and (not bank or (bank.t or 0) < bankStamp)
			and U.Sub(ns.GuildData(), "bankSent")[member.full] ~= bankStamp then Ask("B") end
	elseif kind == "Q" and chatType == "WHISPER" then
		if whole == "C" or whole == "B" then Answer(whole, member.full) end
	elseif kind == "C" and chatType == "WHISPER" then
		-- (the card of the one who sent it, never of another)
		local card = Decode(whole)
		awaiting["C" .. member.full] = nil
		if card then
			card.got = Now()
			Cards()[member.full] = card
			ns.Alts()
			ns.Changed.Fire()
		end
	elseif kind == "B" and chatType == "WHISPER" then
		awaiting["B" .. member.full] = nil
		StoreBank(member.full, whole)
		ns.Changed.Fire()
	end
end

-- The guild bank seen -------------------------------------------------------------------------------------------------
-- At the guild bank, the tabs you can see: their items and counts, with your rank (a member of a lower rank never sees
-- them through you). Your own sight replaces an older one.

local SLOTS_PER_TAB = 98
local emptied -- the tab on screen, known with items, seen empty (forgotten when the bank closes)
-- sure: the second look at that tab, its emptiness believed.
function ns.ReadBank(sure)
	if not Part("shareBank") then return end
	local tabs = {}
	local count = tonumber(Clean(Safe(rawget(_G, "GetNumGuildBankTabs")))) or 0
	-- (the tab on screen is loaded: seen empty, it is empty; another with nothing may only not have arrived yet)
	local open = tonumber(Clean(Safe(rawget(_G, "GetCurrentGuildBankTab"))))
	for tab = 1, count do
		local name, _, view = Safe(rawget(_G, "GetGuildBankTabInfo"), tab)
		if Clean(view) then
			local items = {}
			for slot = 1, SLOTS_PER_TAB do
				local link = Clean(Safe(rawget(_G, "GetGuildBankItemLink"), tab, slot))
				local id = U.ItemID(link)
				if id then
					local _, amount = Safe(rawget(_G, "GetGuildBankItemInfo"), tab, slot)
					items[#items + 1] = id .. ":" .. (tonumber(Clean(amount)) or 1)
				end
			end
			if items[1] or tab == open then tabs[tab] = { name = Clean(name) or "", items = Join(items) } end
		end
	end
	if not next(tabs) then return end
	-- (the tabs seen now joined to those seen before at your rank; nothing changed: no new date, nothing said)
	local rank = ns.Guild().rankIndex or 99
	local old = ns.SharedBank()
	local before = old and old.by == ns.MyFull() and old.rank == rank and old.tabs or nil
	local merged = {}
	for tab, info in pairs(before or {}) do merged[tab] = info end
	for tab, info in pairs(tabs) do merged[tab] = info end
	-- (the tab just opened, its items maybe not come yet: empty only when it still is a moment later)
	if before and open and tabs[open] and tabs[open].items == "" and before[open] and before[open].items ~= "" then
		if sure and emptied == open then
			emptied = nil
		else
			merged[open] = before[open]
			if emptied ~= open then
				emptied = open
				C_Timer.After(3, function() if emptied == open then ns.ReadBank(true) end end)
			end
		end
	else
		emptied = nil
	end
	if before and BankTabs(merged) == BankTabs(before) then return end
	ns.GuildData().bank = { t = Now(), by = ns.MyFull(), rank = rank, tabs = merged }
	ns.Changed.Fire()
	ns.Hello(true)
end

-- The items of the bank you may see (a sight by your rank or a lower one): { id, count, tab }, and who saw it when.
function ns.BankItems()
	local bank = ns.SharedBank()
	local out = {}
	if not bank then return out, nil end
	local mine = ns.Guild().rankIndex or 99
	if (bank.rank or 99) < mine then return out, bank, true end
	for tab, info in pairs(bank.tabs or {}) do
		for _, piece in ipairs(Split(info.items or "", ",")) do
			local id, amount = piece:match("^(%d+):(%d+)$")
			if id then out[#out + 1] = { id = tonumber(id), count = tonumber(amount), tab = tab, tabName = info.name } end
		end
	end
	return out, bank
end

-- Reading what is shared ------------------------------------------------------------------------------------------------

-- Every dungeon someone of the guild has quests in: { area -> count of members }.
function ns.QuestPlaces()
	local out = {}
	for full, card in pairs(Cards()) do
		if ns.Member(full) then
			for area, list in pairs(card.quests or {}) do
				if list[1] then out[area] = (out[area] or 0) + 1 end
			end
		end
	end
	return out
end

-- How many members have quests in the dungeon of that name (the Adventures module knows its places by name only).
function ns.QuestCountByName(name)
	local wanted = U.Fold(name or "")
	if wanted == "" then return 0 end
	for area, count in pairs(ns.QuestPlaces()) do
		if U.Fold(U.AreaName(area) or "") == wanted then return count end
	end
	return 0
end

-- Who knows a recipe (its spell id): their names.
function ns.Crafters(spell)
	local out = {}
	for full, card in pairs(Cards()) do
		local member = ns.Member(full)
		if member then
			for _, known in ipairs(card.recipes or {}) do
				if known == spell then out[#out + 1] = member.name break end
			end
		end
	end
	table.sort(out)
	return out
end

-- The members who want raids: { member, card }.
function ns.Raiders()
	local out = {}
	for full, card in pairs(Cards()) do
		local member = ns.Member(full)
		if member and card.raid then out[#out + 1] = { member = member, card = card } end
	end
	local mine = ns.Member(ns.MyFull() or "")
	local settings = Settings()
	if mine and On() and settings.raid then out[#out + 1] = { member = mine, card = ns.MyCard(), mine = true } end
	table.sort(out, function(a, b) return a.member.name < b.member.name end)
	return out
end

-- A grid of availability: 7 days (Monday first) x 24 hours, as 168 bits in 42 hex letters.
function ns.GridHas(grid, day, hour)
	if type(grid) ~= "string" or #grid ~= 42 then return false end
	local bit = (day - 1) * 24 + hour
	local letter = tonumber(grid:sub(math.floor(bit / 4) + 1, math.floor(bit / 4) + 1), 16) or 0
	return math.floor(letter / 2 ^ (3 - bit % 4)) % 2 == 1
end

function ns.GridSet(grid, day, hour, on)
	if type(grid) ~= "string" or #grid ~= 42 then grid = ("0"):rep(42) end
	local bit = (day - 1) * 24 + hour
	local at = math.floor(bit / 4) + 1
	local letter = tonumber(grid:sub(at, at), 16) or 0
	local mask = 2 ^ (3 - bit % 4)
	local has = math.floor(letter / mask) % 2 == 1
	if has ~= on then letter = letter + (on and mask or -mask) end
	return grid:sub(1, at - 1) .. ("%x"):format(letter) .. grid:sub(at + 1)
end

-- Your card changed (a setting, your gear, a quest): said to the guild a little later (once for many changes).
local helloSoon
function ns.CardChanged()
	if helloSoon then helloSoon() end
end

-- Init -------------------------------------------------------------------------------------------------------------------

function ns.InitShare()
	channel = U.AddonChannel(PREFIX, { every = EVERY, burst = BURST, chunk = CHUNK })
	channel:On(ns.OnShare)
	helloSoon = U.Debounce(30, function() ns.Hello() end)
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "QUEST_LOG_UPDATE", "TRAIT_CONFIG_UPDATED",
		"UPDATE_FACTION", "SKILL_LINES_CHANGED",
		"GUILDBANKBAGSLOTS_CHANGED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do pcall(events.RegisterEvent, events, event) end
	local readBank = U.Debounce(2, function() ns.ReadBank() end)
	events:SetScript("OnEvent", function(_, event)
		if not On() then return end
		if event == "PLAYER_ENTERING_WORLD" then
			C_Timer.After(20 + math.random() * 20, function() ns.Hello(nil, HELLO_SAME) end)
		elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
			readBank()
		elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
			emptied = nil
		else
			ns.CardChanged()
		end
	end)
end
