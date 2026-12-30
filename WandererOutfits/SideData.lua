local _, ns = ...
local L = ns.L

-- What the side pane (Side.lua) shows: the game's reputation, currency, skills, PvP and statistics pages read and
-- made into plain lists, never through the game's frames (CharacterFrame, ReputationFrame, TokenFrame: never touched,
-- their taint is what this pane is for). Each page: Read() gives
--   { groups = { { key, title, folded, entries } }, figures = { { label, value, tip } }, mine = { id = { t, v } },
--     loading, empty }
-- an entry being { id, name, icon, share (0 to 1: its bar), value (at its right), next (what the bar brings next),
--   color, tip, detail = { lines, others, actions = { { label, tip, run } },
--   places = { title, none, rows = { { title, note, value, tip, run } } } } }.
-- The actions the game allows an addon are done here (watch a faction, make it inactive, at war, a currency on the
-- backpack...); the others (war mode, PvP queues, currency transfers, the renown book) are a link to the game's page.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local D = {}
ns.SideData = D

local API = ns.API
local function Num(value, default)
	value = Clean(value)
	return tonumber(value) or default
end
local function Str(value)
	value = Clean(value)
	if type(value) == "string" and value ~= "" then return value end
end
local function Table(value)
	if type(value) == "table" and not U.IsSecret(value) then return value end
end
local Big = U and U.Thousands
local function Share(value, most)
	if not (value and most and most > 0) then return 0 end
	return math.max(0, math.min(1, value / most))
end
-- A time left, in two units ("12 d 4 h", "3 h 20 min", "9 min"), nothing when it is not known.
local function Left(seconds)
	seconds = tonumber(seconds)
	if not (seconds and seconds > 0) then return nil end
	local days, hours, minutes = math.floor(seconds / 86400), math.floor(seconds / 3600) % 24, math.floor(seconds / 60) % 60
	if days > 0 then return L.SIDE_TIME_DH:format(days, hours) end
	if hours > 0 then return L.SIDE_TIME_HM:format(hours, minutes) end
	return L.SIDE_TIME_M:format(math.max(1, minutes))
end
-- The game writes some words in two forms, "Civil/Civile" (the first for a man, the second for a woman): the one that fits
-- your character (UnitSex: 2 a man, 3 a woman).
local function Gendered(text)
	if type(text) ~= "string" or not text:find("/", 1, true) then return text end
	local woman = Num(Safe(API("UnitSex"), "player"), 2) == 3
	return (text:gsub("([%a\128-\255][^%s/]*)/([%a\128-\255][^%s/]*)", function(first, second) return woman and second or first end))
end

local function WeekLeft()
	local api = C_DateAndTime
	return api and api.GetSecondsUntilWeeklyReset and Num(Safe(api.GetSecondsUntilWeeklyReset)) or nil
end
D.Left = Left

local ICON = {
	reputation = "Interface\\Icons\\Achievement_Reputation_01",
	currency = "Interface\\Icons\\INV_Misc_Coin_01",
	skill = "Interface\\Icons\\INV_Misc_Book_09",
	pvp = "Interface\\Icons\\INV_BannerPVP_02",
	stat = "Interface\\Icons\\INV_Misc_Note_01",
}
-- The pages' bookmarks wear the game's own: the pictures of the tabs of its character sheet.
local TAB_ICON = {
	reputation = "Interface\\ICONS\\INV_SideTab_Reputation2_c60", currency = "Interface\\ICONS\\INV_SideTab_Currency_c60",
	skills = "Interface\\ICONS\\Ability_Racial_JackofAllTrades", stats = "Interface\\ICONS\\INV_SideTab_Stats_c60",
}
function D.TabIcon(key)
	if key == "pvp" then
		local alliance = Clean(Safe(API("UnitFactionGroup"), "player")) == "Alliance"
		return alliance and "Interface\\ICONS\\INV_SideTab_Honor_Alliance_c60" or "Interface\\ICONS\\INV_SideTab_Honor_Horde_c60"
	end
	return TAB_ICON[key] or ICON.stat
end

-- The game's page behind a link (the few things an addon cannot do: asked from the game's own sheet). Never opened by a
-- call of ours: the button is covered by a secure one that clicks the game's own tab (Side.lua, SideKeys.lua); what is
-- left to the button itself is the word that a fight does not allow it.
local function GameLink(page, label, tip)
	return { label = label, tip = tip, game = page, run = function()
		if InCombatLockdown() then W.Print(L.NOT_IN_FIGHT) end
	end }
end

-- Your other characters (Wanderer's ledger), what each last read of a page said of one line:
-- { { name, text, v } } the furthest on first. The ledger is the core's; this addon keeps its lines in a table of its
-- own on each character's entry.
function D.Others(page, id)
	local list = {}
	for _, who in ipairs(Table(Safe(W.Characters, true)) or {}) do
		local kept = Table(who.entry) and Table(who.entry.outfitsSide)
		local line = kept and Table(kept[page]) and Table(kept[page][id])
		if line and type(line.t) == "string" then list[#list + 1] = { name = who.name or who.key, text = line.t, v = tonumber(line.v) or 0 } end
	end
	table.sort(list, function(a, b)
		if a.v ~= b.v then return a.v > b.v end
		return a.name < b.name
	end)
	return list
end

-- This character's own lines kept for the others to read.
function D.Remember(page, mine)
	if not mine then return end
	for _, who in ipairs(Table(Safe(W.Characters)) or {}) do
		if who.me and Table(who.entry) then
			who.entry.outfitsSide = type(who.entry.outfitsSide) == "table" and who.entry.outfitsSide or {}
			who.entry.outfitsSide[page] = mine
		end
	end
end

D.pages = {}

-- Reputation ---------------------------------------------------------------------------------------------------

local MAX_REACTION = 8
local function Standing(reaction)
	local name = "FACTION_STANDING_LABEL" .. tostring(reaction)
	local gender = Num(Safe(API("UnitSex"), "player"), 1)
	local words = API("GetText") and Str(Safe(API("GetText"), name, gender))
	return Gendered(words or Str(rawget(_G, name))) or tostring(reaction)
end

-- The game's list leaves out what is under a closed header: those are opened to read it all, and put back as they
-- were (found again by name, the indexes moving), so the game's own window keeps no trace. Gives the function
-- that puts them back. closedOf(header), keyOf(header), open() (all of them), close(index).
local function OpenHeaders(count, info, closedOf, keyOf, open, close)
	local closed = {}
	for index = 1, Num(Safe(count), 0) do
		local header = Table(Safe(info, index))
		if header and header.isHeader and closedOf(header) then closed[#closed + 1] = keyOf(header) end
	end
	if closed[1] then open() end
	return function()
		for at = #closed, 1, -1 do
			for index = 1, Num(Safe(count), 0) do
				local header = Table(Safe(info, index))
				if header and header.isHeader and keyOf(header) == closed[at] and not closedOf(header) then
					close(index)
					break
				end
			end
		end
	end
end

local function OpenFactions()
	local api = C_Reputation
	if not (api and api.GetNumFactions and api.GetFactionDataByIndex) then return function() end end
	return OpenHeaders(api.GetNumFactions, api.GetFactionDataByIndex, function(h) return h.isCollapsed == true end,
		function(h) return Num(h.factionID, 0) ~= 0 and Num(h.factionID) or h.name end,
		function() if api.ExpandAllFactionHeaders then Safe(api.ExpandAllFactionHeaders) end end,
		function(index) if api.CollapseFactionHeader then Safe(api.CollapseFactionHeader, index) end end)
end

-- An action on a faction: its list opened, its index found again, the list put back.
local function Acting(fn)
	local restore = OpenFactions()
	pcall(fn)
	restore()
end

local function FactionAt(id)
	local api = C_Reputation
	if not (api and api.GetNumFactions and api.GetFactionDataByIndex) then return nil end
	for index = 1, Num(Safe(api.GetNumFactions), 0) do
		local data = Table(Safe(api.GetFactionDataByIndex, index))
		if data and Num(data.factionID) == id then return index, data end
	end
end

-- Every faction, read with the headers opened (OpenFactions, by the caller).
local function Factions()
	local api = C_Reputation
	if not (api and api.GetNumFactions and api.GetFactionDataByIndex) then return nil end
	local list = {}
	for index = 1, Num(Safe(api.GetNumFactions), 0) do
		local data = Table(Safe(api.GetFactionDataByIndex, index))
		if data and Str(data.name) then list[#list + 1] = { index = index, data = data } end
	end
	return list
end

local function MajorRewards(factionID, level)
	local api = C_MajorFactions
	local rewards = api and api.GetRenownRewardsForLevel and Table(Safe(api.GetRenownRewardsForLevel, factionID, level))
	if not rewards then return nil end
	for _, reward in ipairs(rewards) do
		local words = Table(reward) and Str(reward.description) or Str(reward.name)
		if words then return Gendered(words), reward.icon end
	end
end

-- The bar of a faction: share, value, what comes next, a line for the detail.
local function FactionBar(data)
	local id = Num(data.factionID, 0)
	local bar = { share = 0, value = "", next = nil, standing = nil, raw = 0 }
	local friend = C_GossipInfo and C_GossipInfo.GetFriendshipReputation and Table(Safe(C_GossipInfo.GetFriendshipReputation, id))
	local major = C_MajorFactions ~= nil and C_Reputation.IsMajorFaction and Clean(Safe(C_Reputation.IsMajorFaction, id)) == true
	if friend and (Num(friend.friendshipFactionID, 0) > 0) then
		local low, high, cur = Num(friend.reactionThreshold, 0), Num(friend.nextThreshold), Num(friend.standing, 0)
		bar.standing = Gendered(Str(friend.reaction)) or ""
		if high then
			bar.share, bar.value = Share(cur - low, high - low), Big(cur - low) .. " / " .. Big(high - low)
			bar.next = L.SIDE_REP_NEXT_RANK:format(L.SIDE_REP_NEXT_FRIEND, Big(high - cur))
		else
			bar.share, bar.value, bar.max, bar.next = 1, bar.standing, true, L.SIDE_MAX_RANK
		end
		bar.raw = cur
	elseif major then
		local api = C_MajorFactions
		local info = Table(api.GetMajorFactionData and Safe(api.GetMajorFactionData, id))
		local top = api.HasMaximumRenown and Clean(Safe(api.HasMaximumRenown, id)) == true
		local level = info and Num(info.renownLevel, 0) or 0
		bar.standing = L.SIDE_RENOWN:format(level)
		if top then
			bar.share, bar.value, bar.max, bar.next = 1, bar.standing, true, L.SIDE_MAX_RENOWN
		elseif info then
			local need, got = Num(info.renownLevelThreshold, 0), Num(info.renownReputationEarned, 0)
			bar.share, bar.value = Share(got, need), Big(got) .. " / " .. Big(need)
			local reward = MajorRewards(id, level + 1)
			bar.next = reward and L.SIDE_NEXT_REWARD:format(level + 1, reward) or L.SIDE_REP_NEXT_RENOWN:format(level + 1)
		end
		bar.raw = level * 100000 + (info and Num(info.renownReputationEarned, 0) or 0)
	else
		local reaction = Num(data.reaction, 1)
		local low, high, cur = Num(data.currentReactionThreshold, 0), Num(data.nextReactionThreshold, 0), Num(data.currentStanding, 0)
		bar.standing = Standing(reaction)
		if reaction >= (Num(rawget(_G, "MAX_REPUTATION_REACTION"), MAX_REACTION)) or high <= low then
			bar.share, bar.value, bar.max, bar.next = 1, bar.standing, true, L.SIDE_MAX_RANK
		else
			bar.share, bar.value = Share(cur - low, high - low), Big(cur - low) .. " / " .. Big(high - low)
			bar.next = L.SIDE_REP_NEXT_RANK:format(Standing(reaction + 1), Big(high - cur))
			bar.kills = ns.ReputationKills(id, reaction, high - cur, Standing)
		end
		bar.raw = reaction * 100000 + (cur - low)
	end
	-- A paragon: the bar goes on past the highest rank, to a reward.
	local api = C_Reputation
	if bar.max and api.IsFactionParagonForCurrentPlayer and Clean(Safe(api.IsFactionParagonForCurrentPlayer, id)) == true then
		local cur, threshold, _, pending, low = Safe(api.GetFactionParagonInfo, id)
		cur, threshold = Num(cur), Num(threshold)
		if cur and threshold and threshold > 0 and Clean(low) ~= true then
			local into = cur % threshold
			if Clean(pending) == true then into = threshold end
			bar.share, bar.value = Share(into, threshold), Big(into) .. " / " .. Big(threshold)
			bar.next = Clean(pending) == true and L.SIDE_PARAGON_READY or L.SIDE_PARAGON_NEXT
			bar.paragon, bar.pending, bar.max = true, Clean(pending) == true, false
			bar.raw = bar.raw + cur
		end
	end
	return bar
end

local function FactionEntry(item)
	local data, index = item.data, item.index
	local id = Num(data.factionID, 0)
	local bar = FactionBar(data)
	local active = not (C_Reputation.IsFactionActive and Clean(Safe(C_Reputation.IsFactionActive, index)) == false)
	local entry = { id = "rep:" .. (id ~= 0 and id or data.name), name = data.name, icon = ICON.reputation, share = bar.share,
		value = bar.value, next = bar.next, inactive = not active, bar = bar, raw = bar.raw }
	if data.atWarWith then entry.color = Skin.COLORS.bad end
	local flags = {}
	if bar.standing and bar.standing ~= "" and bar.value ~= bar.standing then flags[#flags + 1] = bar.standing end
	if data.atWarWith then flags[#flags + 1] = L.SIDE_AT_WAR end
	if data.isAccountWide then flags[#flags + 1] = L.SIDE_ACCOUNT end
	if data.isWatched then flags[#flags + 1] = L.SIDE_WATCHED end
	if data.hasBonusRepGain then flags[#flags + 1] = L.SIDE_BONUS_GAIN end
	if bar.pending then flags[#flags + 1] = L.SIDE_PARAGON_READY end
	entry.flags = flags
	entry.tip = { entry.name, bar.standing and bar.standing ~= "" and (bar.standing .. (bar.value ~= bar.standing and (" · " .. bar.value) or "")) or bar.value,
		bar.next }
	local best = bar.kills and bar.kills.rows[1]
	if best then entry.tip[#entry.tip + 1] = L.REP_BEST:format(best.title, best.note, best.value) end
	-- The detail: its words, the actions the game allows (each looking its faction up again: the indexes move).
	local lines = {}
	local description = Str(data.description)
	if description then lines[#lines + 1] = description end
	if #flags > 0 then lines[#lines + 1] = table.concat(flags, " · ") end
	local actions = {}
	local rep = C_Reputation
	if rep.SetWatchedFactionByIndex then
		local watched = data.isWatched
		actions[#actions + 1] = { label = watched and L.SIDE_UNWATCH or L.SIDE_WATCH, tip = L.SIDE_WATCH_TIP, run = function()
			Acting(function()
				local now = FactionAt(id)
				if now then Safe(rep.SetWatchedFactionByIndex, watched and 0 or now) end
			end)
		end }
	end
	if rep.SetFactionActive and data.canSetInactive then
		actions[#actions + 1] = { label = active and L.SIDE_SET_INACTIVE or L.SIDE_SET_ACTIVE, tip = L.SIDE_INACTIVE_TIP, run = function()
			Acting(function()
				local now = FactionAt(id)
				if now then Safe(rep.SetFactionActive, now, not active) end
			end)
		end }
	end
	if rep.ToggleFactionAtWar and data.canToggleAtWar and not data.isHeader then
		actions[#actions + 1] = { label = data.atWarWith and L.SIDE_PEACE or L.SIDE_WAR, tip = L.SIDE_WAR_TIP, run = function()
			Acting(function()
				local now = FactionAt(id)
				if now then Safe(rep.ToggleFactionAtWar, now) end
			end)
		end }
	end
	if C_Reputation.IsMajorFaction and Clean(Safe(C_Reputation.IsMajorFaction, id)) == true then
		actions[#actions + 1] = GameLink("ReputationFrame", L.SIDE_RENOWN_BOOK, L.SIDE_RENOWN_BOOK_TIP)
	end
	entry.detail = { lines = lines, actions = actions, others = true, places = bar.kills }
	return entry
end

D.pages.reputation = {
	key = "reputation", frame = "ReputationFrame", title = function() return L.SIDE_TAB_REPUTATION end, icon = ICON.reputation,
	events = { "UPDATE_FACTION", "QUEST_LOG_UPDATE", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "MAJOR_FACTION_UNLOCKED" },
	search = L.SIDE_SEARCH_REPUTATION,
	Read = function()
		local restore = OpenFactions()
		local list = Factions()
		if not list then restore() return { groups = {}, figures = {}, empty = L.SIDE_UNAVAILABLE } end
		local groups, byKey, current, inactive, mine = {}, {}, nil, { key = "inactive", title = L.SIDE_INACTIVE, folded = true, entries = {} }, {}
		local near, atWar, exalted, total = 0, 0, 0, 0
		local function Open(item)
			local data = item.data
			local key = "h:" .. tostring(Num(data.factionID, 0) ~= 0 and Num(data.factionID) or data.name)
			if byKey[key] then current = byKey[key] return end
			current = { key = key, title = data.name, entries = {} }
			byKey[key] = current
			groups[#groups + 1] = current
		end
		for _, item in ipairs(list) do
			local data = item.data
			if data.isHeader then Open(item) end
			if not data.isHeader or data.isHeaderWithRep then
				if not current then
					current = { key = "h:none", title = L.SIDE_OTHERS, entries = {} }
					groups[#groups + 1] = current
				end
				local entry = FactionEntry(item)
				mine[entry.id] = { t = (entry.bar.standing ~= "" and entry.bar.standing or "") .. (entry.bar.max and "" or (" (" .. entry.value .. ")")), v = entry.raw }
				local into = entry.inactive and inactive or current
				into.entries[#into.entries + 1] = entry
				if not entry.inactive then
					total = total + 1
					if entry.bar.max then exalted = exalted + 1 elseif entry.share >= 0.8 then near = near + 1 end
					if data.atWarWith then atWar = atWar + 1 end
				end
			end
		end
		groups[#groups + 1] = inactive
		restore()
		local watched = Table(C_Reputation.GetWatchedFactionData and Safe(C_Reputation.GetWatchedFactionData))
		return { groups = groups, mine = mine, figures = {
			{ label = L.SIDE_FIG_ON_BAR, value = watched and Str(watched.name) or L.SIDE_FIG_NONE, tip = watched and L.SIDE_FIG_ON_BAR_TIP or L.SIDE_FIG_ON_BAR_NONE },
			{ label = L.SIDE_FIG_NEAR, value = tostring(near), tip = L.SIDE_FIG_NEAR_TIP },
			{ label = L.SIDE_FIG_TOP, value = total > 0 and (exalted .. " / " .. total) or "0", tip = L.SIDE_FIG_TOP_TIP },
			{ label = L.SIDE_FIG_WAR, value = tostring(atWar), tip = L.SIDE_FIG_WAR_TIP },
		}, empty = L.SIDE_EMPTY_REPUTATION }
	end,
}

-- Currencies ---------------------------------------------------------------------------------------------------

local function OpenCurrencies()
	local api = C_CurrencyInfo
	if not (api and api.GetCurrencyListSize and api.GetCurrencyListInfo and api.ExpandCurrencyList) then return function() end end
	return OpenHeaders(api.GetCurrencyListSize, api.GetCurrencyListInfo, function(h) return h.isHeaderExpanded == false end,
		function(h) return h.name end,
		function()
			-- (one by one: the indexes move)
			for _ = 1, 40 do
				local closed
				for index = 1, Num(Safe(api.GetCurrencyListSize), 0) do
					local info = Table(Safe(api.GetCurrencyListInfo, index))
					if info and info.isHeader and info.isHeaderExpanded == false then closed = index break end
				end
				if not closed then break end
				Safe(api.ExpandCurrencyList, closed, true)
			end
		end,
		function(index) Safe(api.ExpandCurrencyList, index, false) end)
end

local function CurrencyAt(id)
	local api = C_CurrencyInfo
	if not (api and api.GetCurrencyListSize and api.GetCurrencyListInfo) then return nil end
	for index = 1, Num(Safe(api.GetCurrencyListSize), 0) do
		local info = Table(Safe(api.GetCurrencyListInfo, index))
		if info and not info.isHeader and Num(info.currencyID) == id then return index, info end
	end
end

local function BackpackMost()
	local frame = rawget(_G, "BackpackTokenFrame")
	local most = frame and frame.GetMaxTokensWatched and Num(Safe(frame.GetMaxTokensWatched, frame))
	return most or 3
end

-- The most a bar can say: held, or earned this week.
local function CurrencyBar(info)
	local quantity, most = Num(info.quantity, 0), Num(info.maxQuantity, 0)
	local week, weekMost = Num(info.quantityEarnedThisWeek, 0), Num(info.maxWeeklyQuantity, 0)
	local bar = { share = 0, value = Big(quantity), next = nil }
	if info.canEarnPerWeek and weekMost > 0 then
		bar.share = Share(week, weekMost)
		local left = Left(WeekLeft())
		if week >= weekMost then
			bar.next = left and L.SIDE_WEEK_FULL_LEFT:format(Big(weekMost), left) or L.SIDE_WEEK_FULL:format(Big(weekMost))
			bar.nextRow = left and L.SIDE_WEEK_FULL_SHORT:format(left) or L.SIDE_WEEK_FULL:format(Big(weekMost))
		else
			bar.next = left and L.SIDE_WEEK_LEFT:format(Big(week), Big(weekMost), left) or L.SIDE_WEEK:format(Big(week), Big(weekMost))
			bar.nextRow = left and L.SIDE_WEEK_SHORT:format(Big(week), Big(weekMost), left) or bar.next
		end
		bar.weekly, bar.capped = true, week >= weekMost
	elseif most > 0 then
		local held = info.useTotalEarnedForMaxQty and Num(info.totalEarned, quantity) or quantity
		bar.share = Share(held, most)
		bar.value = Big(quantity) .. " / " .. Big(most)
		bar.next = held >= most and L.SIDE_CAP_FULL or L.SIDE_CAP_LEFT:format(Big(most - held))
		bar.capped = held >= most
	end
	return bar
end

local function CurrencyEntry(info)
	local id = Num(info.currencyID, 0)
	local bar = CurrencyBar(info)
	local quantity = Num(info.quantity, 0)
	local entry = { id = "cur:" .. id, name = info.name, icon = Clean(info.iconFileID) or ICON.currency, share = bar.share,
		value = bar.value, next = bar.next, nextRow = bar.nextRow, inactive = info.isTypeUnused == true, raw = quantity, quantity = quantity,
		quality = Num(info.quality), dim = quantity == 0, capped = bar.capped == true }
	entry.tip = { info.name, bar.value, bar.next }
	local lines = {}
	local words = Str(info.description) or (API("C_CurrencyInfo") and Str(Safe(C_CurrencyInfo.GetCurrencyDescription, id)))
	if words then lines[#lines + 1] = words end
	local flags = {}
	if info.isShowInBackpack then flags[#flags + 1] = L.SIDE_ON_BACKPACK end
	if info.isAccountWide then flags[#flags + 1] = L.SIDE_ACCOUNT end
	if info.isAccountTransferable then flags[#flags + 1] = L.SIDE_TRANSFERABLE end
	if #flags > 0 then lines[#lines + 1] = table.concat(flags, " · ") end
	local api = C_CurrencyInfo
	local actions = {}
	local shown = info.isShowInBackpack == true
	if api.SetCurrencyBackpack then
		actions[#actions + 1] = { label = shown and L.SIDE_BACKPACK_OFF or L.SIDE_BACKPACK_ON, tip = L.SIDE_BACKPACK_TIP, run = function()
			local restore = OpenCurrencies()
			local now = CurrencyAt(id)
			if not now then return restore() end
			if not shown then
				-- (the backpack shows only so many: said, never silently refused)
				local count = 0
				for at = 1, Num(Safe(api.GetCurrencyListSize), 0) do
					local one = Table(Safe(api.GetCurrencyListInfo, at))
					if one and not one.isHeader and one.isShowInBackpack then count = count + 1 end
				end
				if count >= BackpackMost() then
					restore()
					return W.Print(L.SIDE_BACKPACK_FULL:format(BackpackMost()))
				end
			end
			Safe(api.SetCurrencyBackpack, now, not shown)
			restore()
		end }
	end
	if api.SetCurrencyUnused then
		actions[#actions + 1] = { label = entry.inactive and L.SIDE_SET_ACTIVE or L.SIDE_SET_INACTIVE, tip = L.SIDE_CURRENCY_INACTIVE_TIP, run = function()
			local restore = OpenCurrencies()
			local now = CurrencyAt(id)
			if now then Safe(api.SetCurrencyUnused, now, not entry.inactive) end
			restore()
		end }
	end
	if info.isAccountTransferable then actions[#actions + 1] = GameLink("TokenFrame", L.SIDE_TRANSFER, L.SIDE_TRANSFER_TIP) end
	entry.detail = { lines = lines, actions = actions, others = true }
	return entry
end

local askedAccount -- (when the account's characters were last asked for)
D.pages.currency = {
	key = "currency", frame = "TokenFrame", title = function() return L.SIDE_TAB_CURRENCY end, icon = ICON.currency,
	events = { "CURRENCY_DISPLAY_UPDATE", "ACCOUNT_CHARACTER_CURRENCY_DATA_RECEIVED" },
	search = L.SIDE_SEARCH_CURRENCY, ticks = true,
	Read = function()
		local api = C_CurrencyInfo
		if not (api and api.GetCurrencyListSize and api.GetCurrencyListInfo) then return { groups = {}, figures = {}, empty = L.SIDE_UNAVAILABLE } end
		local money = Num(Safe(API("GetMoney")), 0)
		-- (the game's list may wait for the account's characters: said, then drawn when it comes)
		if api.DoesCurrentFilterRequireAccountCurrencyData and Clean(Safe(api.DoesCurrentFilterRequireAccountCurrencyData)) == true
			and api.IsAccountCharacterCurrencyDataReady and Clean(Safe(api.IsAccountCharacterCurrencyDataReady)) ~= true then
			-- (the game asks for them only from its own transfer button: asked here too)
			if not askedAccount or GetTime() - askedAccount > 10 then
				askedAccount = GetTime()
				Safe(api.RequestCurrencyDataForAccountCharacters)
			end
			return { groups = {}, figures = {}, loading = true, empty = L.SIDE_LOADING }
		end
		-- (every header opened to read, put back as they were: our own fold being the one that matters)
		local restore = OpenCurrencies()
		local groups, current, inactive, mine = {}, nil, { key = "inactive", title = L.SIDE_INACTIVE, folded = true, entries = {} }, {}
		local onBag, capped = 0, 0
		for index = 1, Num(Safe(api.GetCurrencyListSize), 0) do
			local info = Table(Safe(api.GetCurrencyListInfo, index))
			if info and Str(info.name) then
				if info.isHeader then
					current = { key = "c:" .. info.name, title = info.name, entries = {} }
					groups[#groups + 1] = current
				else
					if not current then
						current = { key = "c:none", title = L.SIDE_OTHERS, entries = {} }
						groups[#groups + 1] = current
					end
					local entry = CurrencyEntry(info)
					local into = entry.inactive and inactive or current
					into.entries[#into.entries + 1] = entry
					mine[entry.id] = { t = Big(entry.quantity), v = entry.quantity }
					if info.isShowInBackpack then onBag = onBag + 1 end
					if not entry.inactive and entry.capped then capped = capped + 1 end
				end
			end
		end
		groups[#groups + 1] = inactive
		restore()
		local left = Left(WeekLeft())
		return { groups = groups, mine = mine, figures = {
			{ label = L.SIDE_FIG_MONEY, value = U.Coins(money, Skin.COLORS.text), tip = L.SIDE_FIG_MONEY_TIP },
			{ label = L.SIDE_FIG_BACKPACK, value = onBag .. " / " .. BackpackMost(), tip = L.SIDE_FIG_BACKPACK_TIP },
			{ label = L.SIDE_FIG_CAPPED, value = tostring(capped), tip = L.SIDE_FIG_CAPPED_TIP },
			left and { label = L.SIDE_FIG_RESET, value = left, tip = L.SIDE_FIG_RESET_TIP } or nil,
		}, empty = L.SIDE_EMPTY_CURRENCY }
	end,
}

-- Skills -------------------------------------------------------------------------------------------------------

local WEAPONS = { [43] = false, [44] = false, [45] = true, [46] = true, [54] = false, [55] = false, [136] = false, [160] = false,
	[172] = false, [173] = false, [176] = true, [226] = true, [228] = true, [229] = false }
local DEFENSE = 95
local HIDDEN = { [7] = true } -- (the class's own skills: its spell book)

local function SignedPercent(value)
	value = math.max(-100, math.min(100, value))
	return (value >= 0 and "+" or "") .. ("%.2f%%"):format(value)
end

local function SkillEntry(info)
	local rank, most, bonus = Num(info.rank, 0), Num(info.maxRank, 0), Num(info.modifier, 0)
	if Num(info.skillID) == DEFENSE then
		local _, modifier = Safe(API("UnitDefenseSkill"), "player")
		bonus = Num(modifier, bonus)
	end
	local maxed = most > 0 and rank >= most
	local entry = { id = "skill:" .. (Num(info.skillID) or info.name), name = info.name, icon = ICON.skill, raw = rank }
	entry.share = most > 1 and Share(rank, most) or (maxed and 1 or 0)
	entry.value = most > 0 and (bonus ~= 0 and (rank .. " " .. Skin.Colorize("(+" .. bonus .. ")", "good") .. " / " .. most) or (rank .. " / " .. most)) or tostring(rank)
	if most <= 1 then
		entry.value, entry.share = rank >= 1 and L.SIDE_KNOWN or "-", rank >= 1 and 1 or 0
	end
	if maxed then
		entry.next = most >= 300 and L.SIDE_MAX_SKILL or L.SIDE_SKILL_CAP
	elseif most > 1 then
		entry.next = L.SIDE_SKILL_LEFT:format(most - rank)
	end
	entry.tip = { info.name, entry.value, entry.next }
	entry.maxed = maxed
	local lines = {}
	local words = Str(info.description)
	if words then lines[#lines + 1] = words end
	if bonus ~= 0 then lines[#lines + 1] = L.SIDE_SKILL_BONUS:format(rank, bonus) end
	local ranged = WEAPONS[Num(info.skillID)]
	local format = ranged ~= nil and Str(rawget(_G, ranged and "WEAPON_SKILL_DETAIL_SAME_LEVEL_RANGED" or "WEAPON_SKILL_DETAIL_SAME_LEVEL"))
	if format then
		-- (against a creature of your level: the game's own sums, 0.04 of a point for each point of skill)
		local diff = (Num(Safe(API("UnitLevel"), "player"), 1)) * 5 - (rank + bonus)
		local text = Safe(string.format, format, SignedPercent(diff * -0.04), SignedPercent(diff * -0.04))
		if text then lines[#lines + 1] = text end
	end
	entry.detail = { lines = lines, actions = {}, others = true }
	return entry
end

D.pages.skills = {
	key = "skills", frame = "SkillsFrame", title = function() return L.SIDE_TAB_SKILLS end, icon = ICON.skill,
	events = { "SKILL_LINES_CHANGED" },
	search = L.SIDE_SEARCH_SKILLS,
	Read = function()
		local api = C_SkillInfo
		if not (api and api.GetNumSkillLines and api.GetSkillLineInfo) then return { groups = {}, figures = {}, empty = L.SIDE_UNAVAILABLE } end
		-- (every header opened to read, one by one, the indexes moving; put back as they were after)
		local restore = OpenHeaders(api.GetNumSkillLines, api.GetSkillLineInfo, function(h) return h.isCollapsed == true end,
			function(h) return h.name end,
			function()
				for _ = 1, 40 do
					local closed
					for index = 1, Num(Safe(api.GetNumSkillLines), 0) do
						local info = Table(Safe(api.GetSkillLineInfo, index))
						if info and info.isHeader and info.isCollapsed then closed = index break end
					end
					if not (closed and api.ExpandSkillHeader) then break end
					Safe(api.ExpandSkillHeader, closed)
				end
			end,
			function(index) if api.CollapseSkillHeader then Safe(api.CollapseSkillHeader, index) end end)
		local groups, current, mine = {}, nil, {}
		local count, maxed, behind = 0, 0, 0
		for index = 1, Num(Safe(api.GetNumSkillLines), 0) do
			local info = Table(Safe(api.GetSkillLineInfo, index))
			if info and Str(info.name) and Num(info.parentSkillLineID, 0) == 0 then
				if info.isHeader then
					if not HIDDEN[Num(info.skillID)] then
						current = { key = "s:" .. info.name, title = info.name, entries = {} }
						groups[#groups + 1] = current
					else
						current = nil
					end
				elseif not HIDDEN[Num(info.skillLineCategoryID)] then
					if not current then
						current = { key = "s:none", title = L.SIDE_OTHERS, entries = {} }
						groups[#groups + 1] = current
					end
					local entry = SkillEntry(info)
					current.entries[#current.entries + 1] = entry
					-- (for your other characters: without the bonus and its colour)
					local most = Num(info.maxRank, 0)
					mine[entry.id] = { t = most > 1 and (entry.raw .. " / " .. most) or entry.value, v = entry.raw }
					count = count + 1
					if entry.maxed then maxed = maxed + 1 else behind = behind + 1 end
				end
			end
		end
		restore()
		return { groups = groups, mine = mine, figures = {
			{ label = L.SIDE_FIG_SKILLS, value = tostring(count), tip = L.SIDE_FIG_SKILLS_TIP },
			{ label = L.SIDE_FIG_MAXED, value = maxed .. " / " .. count, tip = L.SIDE_FIG_MAXED_TIP },
			{ label = L.SIDE_FIG_TO_RAISE, value = tostring(behind), tip = L.SIDE_FIG_TO_RAISE_TIP },
		}, empty = L.SIDE_EMPTY_SKILLS }
	end,
}

-- PvP ----------------------------------------------------------------------------------------------------------

local PVP_FACTION = 2800

local function RankTitle(rank)
	if not rank or rank <= 0 then return Gendered(Str(rawget(_G, "PVP_RANK_0_NAME"))) or L.SIDE_NO_RANK end
	local gender = Num(Safe(API("UnitSex"), "player"), 1)
	local alliance = Clean(Safe(API("UnitFactionGroup"), "player")) == "Alliance" and 1 or 0
	local ranks = rawget(_G, "Enum") and Enum.PvPRanks
	local first = ranks and ranks.Rank_1 or 1
	local words = API("GetText") and Str(Safe(API("GetText"), "PVP_RANK_" .. (first + rank - 1) .. "_" .. alliance, gender))
	return Gendered(words) or L.SIDE_RANK:format(rank)
end

D.pages.pvp = {
	key = "pvp", frame = "PVPRankFrame", title = function() return L.SIDE_TAB_PVP end, icon = ICON.pvp,
	events = { "UPDATE_FACTION", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" }, ticks = true,
	search = L.SIDE_SEARCH_PVP,
	Read = function()
		local api = C_MajorFactions
		local info = api and api.GetMajorFactionProgressionInfo and Table(Safe(api.GetMajorFactionProgressionInfo, PVP_FACTION))
		if not info then return { groups = {}, figures = {}, empty = L.SIDE_PVP_NONE } end
		local rank, points, threshold = Num(info.renownLevel, 0), Num(info.renownReputationEarned, 0), Num(info.renownLevelThreshold, 0)
		local topRank = Num(info.maxLevel, rank)
		local entries, rewards = {}, {}
		-- The rank: its bar goes to the next reward.
		local reward, rewardRank
		for level = rank + 1, topRank do
			local words = MajorRewards(PVP_FACTION, level)
			if words then reward, rewardRank = words, level break end
		end
		local rankEntry = { id = "pvp:rank", name = RankTitle(rank), icon = ICON.pvp, raw = rank,
			share = rank >= topRank and 1 or Share(points, threshold),
			value = rank >= topRank and L.SIDE_RANK:format(rank) or (Big(points) .. " / " .. Big(threshold)) }
		if rank >= topRank then
			rankEntry.next = L.SIDE_MAX_PVP
		elseif reward then
			rankEntry.next = L.SIDE_NEXT_REWARD:format(rewardRank, reward)
		else
			rankEntry.next = L.SIDE_PVP_NEXT_RANK:format(rank + 1, RankTitle(rank + 1))
		end
		rankEntry.tip = { rankEntry.name, L.SIDE_RANK:format(rank), rankEntry.next }
		rankEntry.detail = { lines = { L.SIDE_PVP_RANK_WORDS }, actions = { GameLink("PVPRankFrame", L.SIDE_PVP_GAME, L.SIDE_PVP_GAME_TIP) }, others = true }
		entries[#entries + 1] = rankEntry
		-- The week: points earned toward what this week allows.
		local total = api.GetTotalReputationForRenownLevel
		local weekRank = Num(info.currentWeekProgressiveMaxLevel, 0)
		if total and weekRank > 0 then
			local mineTotal = Num(Safe(total, PVP_FACTION, rank), 0) + points
			local weekMost = Num(Safe(total, PVP_FACTION, weekRank), 0)
			if weekMost > 0 then
				local left = Left(WeekLeft())
				entries[#entries + 1] = { id = "pvp:week", name = L.SIDE_PVP_WEEK, icon = ICON.pvp, raw = mineTotal, share = Share(mineTotal, weekMost),
					value = Big(mineTotal) .. " / " .. Big(weekMost),
					next = mineTotal >= weekMost and (left and L.SIDE_WEEK_FULL_LEFT:format(Big(weekMost), left) or L.SIDE_WEEK_FULL:format(Big(weekMost)))
						or (left and L.SIDE_PVP_WEEK_LEFT:format(Big(weekMost - mineTotal), left) or L.SIDE_PVP_WEEK_NEXT:format(Big(weekMost - mineTotal))),
					nextRow = mineTotal < weekMost and left and L.SIDE_PVP_WEEK_SHORT:format(Big(weekMost - mineTotal), left)
						or (mineTotal >= weekMost and left and L.SIDE_WEEK_FULL_SHORT:format(left)) or nil,
					tip = { L.SIDE_PVP_WEEK, Big(mineTotal) .. " / " .. Big(weekMost) },
					detail = { lines = { L.SIDE_PVP_WEEK_WORDS }, actions = {} } }
			end
		end
		-- Every reward of the season, rank by rank (those reached ticked).
		for level = 1, topRank do
			local words, icon = MajorRewards(PVP_FACTION, level)
			if words then
				local reached = level <= rank
				rewards[#rewards + 1] = { id = "pvp:reward:" .. level, name = words, icon = icon or ICON.pvp, raw = level, dim = false,
					share = reached and 1 or 0, value = L.SIDE_RANK:format(level), next = reached and L.SIDE_REWARD_REACHED or L.SIDE_REWARD_FROM:format(RankTitle(level)),
					tip = { words, L.SIDE_RANK:format(level) },
					detail = { lines = { L.SIDE_RANK:format(level) .. " · " .. RankTitle(level) }, actions = {} } }
			end
		end
		local season = Num(Safe(API("GetCurrentArenaSeason")), 0)
		local seasonLeft = C_SeasonInfo and C_SeasonInfo.GetTimeUntilCurrentPVPSeasonEnd and Left(Num(Safe(C_SeasonInfo.GetTimeUntilCurrentPVPSeasonEnd)))
		-- (no rank yet: said, with the first one to win; the season's end only when the game knows it, else its number alone)
		local figures = {
			{ label = L.SIDE_FIG_RANK, value = rank > 0 and tostring(rank) or L.SIDE_FIG_NO_RANK,
				tip = rank > 0 and RankTitle(rank) or L.SIDE_FIG_FIRST_RANK:format(RankTitle(1)) },
			{ label = L.SIDE_FIG_POINTS, value = rank >= topRank and L.SIDE_FIG_TOPPED or (threshold > 0 and (Big(points) .. " / " .. Big(threshold)) or Big(points)),
				tip = L.SIDE_FIG_POINTS_TIP },
		}
		if seasonLeft then
			figures[#figures + 1] = { label = L.SIDE_FIG_SEASON, value = seasonLeft, tip = L.SIDE_FIG_SEASON_TIP }
		elseif season > 0 then
			figures[#figures + 1] = { label = L.SIDE_FIG_SEASON_NUMBER, value = tostring(season), tip = L.SIDE_FIG_SEASON_NUMBER_TIP }
		end
		local groups = { { key = "p:rank", title = L.SIDE_PVP_PROGRESS, entries = entries } }
		if rewards[1] then groups[#groups + 1] = { key = "p:rewards", title = L.SIDE_PVP_REWARDS, entries = rewards } end
		return { groups = groups, figures = figures, mine = { ["pvp:rank"] = { t = RankTitle(rank), v = rank * 100000 + points } }, empty = L.SIDE_PVP_NONE }
	end,
}

-- Statistics ---------------------------------------------------------------------------------------------------

D.pages.stats = {
	key = "stats", frame = "StatisticsFrame", title = function() return L.SIDE_TAB_STATS end, icon = ICON.stat,
	events = { "CRITERIA_UPDATE" }, slow = true,
	search = L.SIDE_SEARCH_STATS,
	Read = function()
		local list = API("GetStatisticsCategoryList") and Table(Safe(API("GetStatisticsCategoryList")))
		if not (list and API("GetCategoryInfo") and API("GetCategoryNumAchievements") and API("GetStatistic")) then
			return { groups = {}, figures = {}, empty = L.SIDE_UNAVAILABLE }
		end
		-- (the game's order: its list keyed by position, parents before their children)
		local ordered = {}
		for key, id in pairs(list) do
			if type(key) == "number" and id then ordered[#ordered + 1] = { key = key, id = id } end
		end
		table.sort(ordered, function(a, b) return a.key < b.key end)
		local names, parents = {}, {}
		for _, item in ipairs(ordered) do
			local name, parent = Safe(API("GetCategoryInfo"), item.id)
			names[item.id], parents[item.id] = Str(name) or "?", Num(parent, -1)
		end
		local groups, withValue, total = {}, 0, 0
		local function Title(id)
			local parent = parents[id]
			if parent and parent ~= -1 and names[parent] then return L.SIDE_PAIR:format(names[parent], names[id]) end
			return names[id]
		end
		for _, item in ipairs(ordered) do
			local id = item.id
			local entries = {}
			for at = 1, Num(Safe(API("GetCategoryNumAchievements"), id), 0) do
				local quantity, skip, statID = Safe(API("GetStatistic"), id, at)
				if not Clean(skip) and Clean(statID) then
					local name = Safe(select, 2, Safe(API("GetAchievementInfo"), Clean(statID)))
					local text = Str(quantity)
					local number = tonumber(text)
					local shown = (number and number > 0 and Big(number)) or (not number and text and text ~= "--" and text) or "--"
					total = total + 1
					if shown ~= "--" then withValue = withValue + 1 end
					entries[#entries + 1] = { id = "stat:" .. tostring(Clean(statID)), name = Str(name) or "?", icon = ICON.stat, value = shown,
						raw = number or 0, dim = shown == "--", tip = { Str(name) or "?", shown },
						detail = { lines = { Title(id) }, actions = {} } }
				end
			end
			if entries[1] then groups[#groups + 1] = { key = "t:" .. id, title = Title(id), entries = entries, folded = true } end
		end
		return { groups = groups, figures = {
			{ label = L.SIDE_FIG_STATS, value = tostring(total), tip = L.SIDE_FIG_STATS_TIP },
			{ label = L.SIDE_FIG_STATS_SEEN, value = tostring(withValue), tip = L.SIDE_FIG_STATS_SEEN_TIP },
		}, empty = L.SIDE_EMPTY_STATS, pinsInBand = true }
	end,
}

D.order = { "reputation", "currency", "skills", "pvp", "stats" }
-- The game's frame names, to find a page from a link of the sheet's foot.
D.byFrame = {}
for _, key in ipairs(D.order) do D.byFrame[D.pages[key].frame] = key end
