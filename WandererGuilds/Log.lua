local _, ns = ...
local L = ns.L

-- The guild's journal, kept by Wanderer on this computer for each guild (shared by your characters in it), well past
-- the game's own: arrivals, departures, ranks, levels, the message of the day. Two complete reads of the roster are
-- compared; a departure is written only when two reads in a row agree that the member is gone (a roster coming in
-- pieces never makes a false departure). The game's own log (who invited, promoted, removed whom) fills in who did it.
-- The very first read of a guild only learns who is there: nothing is written for it.
--
-- "Since your last visit": what changed since you last closed the window, for this character.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

ns.LOG_MOST = 600 -- entries kept for a guild, the oldest leaving first
local MATCH_HOURS = 36 -- the game's log and ours speak of the same event within this many hours
local GONE_READS = 2 -- complete reads in a row without a member before its departure is written

local function Now() return time and time() or 0 end

local function Account()
	WandererGuildsAccountDB = type(WandererGuildsAccountDB) == "table" and WandererGuildsAccountDB or {}
	local db = WandererGuildsAccountDB
	db.guilds = type(db.guilds) == "table" and db.guilds or {}
	db.notes = type(db.notes) == "table" and db.notes or {}
	return db
end

function ns.Character()
	WandererGuildsDB = type(WandererGuildsDB) == "table" and WandererGuildsDB or {}
	local db = WandererGuildsDB
	db.visits = type(db.visits) == "table" and db.visits or {}
	return db
end

-- This guild's own record: { log, known, gone, mains }; an empty one when not in a guild (never kept).
local empty = { log = {}, known = {}, gone = {}, mains = {}, banned = {}, hours = {} }
function ns.GuildData()
	local key = ns.Guild().key
	if not key then return empty end
	local guilds = Account().guilds
	local data = type(guilds[key]) == "table" and guilds[key] or {}
	guilds[key] = data
	for _, field in ipairs({ "log", "known", "gone", "mains", "banned", "hours" }) do data[field] = type(data[field]) == "table" and data[field] or {} end
	-- (a main's field emptied was once kept as "none at all": it means "as their note says" now)
	if not data.mainsRead then
		for full, main in pairs(data.mains) do if main == false then data.mains[full] = nil end end
		data.mainsRead = true
	end
	return data
end

-- The addon turned off: what is known of every guild grows old. Turned on again, it is learnt anew, silently (Compare).
function ns.KnownIsOld()
	for _, data in pairs(Account().guilds) do if type(data) == "table" then data.stale = true end end
end

function ns.Log() return ns.GuildData().log end

local function SortLog(log) table.sort(log, function(a, b) return (a.t or 0) < (b.t or 0) end) end
local sorting = false -- (true during Compare: the log is sorted once at the end)
local function Add(entry)
	local log = ns.Log()
	entry.t = entry.t or Now()
	log[#log + 1] = entry
	if not sorting then SortLog(log) end
	-- (too many: the oldest levels leave first, arrivals, departures and ranks are kept longer)
	while #log > ns.LOG_MOST do
		local oldest = 1
		for at, item in ipairs(log) do
			if item.kind == "level" then oldest = at break end
		end
		table.remove(log, oldest)
	end
	return entry
end

-- An entry of the same kind about the same member near that time (the game's log and ours both saw it).
local function Near(kind, who, t)
	for _, entry in ipairs(ns.Log()) do
		if entry.kind == kind and entry.who == who and math.abs((entry.t or 0) - t) <= MATCH_HOURS * 3600 then return entry end
	end
	return nil
end

-- Our latest entry about a member among one or two kinds: what a new read is compared with, so that leaving and
-- coming back (or going down a rank and up again) within hours is written each time.
local function Latest(who, kind, other)
	local found
	for _, entry in ipairs(ns.Log()) do
		if entry.who == who and (entry.kind == kind or entry.kind == other) and (not found or (entry.t or 0) >= (found.t or 0)) then found = entry end
	end
	return found
end
local function Said(entry, kind, t) return entry ~= nil and entry.kind == kind and math.abs((entry.t or 0) - t) <= MATCH_HOURS * 3600 end

local function Logging()
	local settings = ns.Settings()
	return settings and settings.enabled and settings.log ~= false
end

-- Two reads compared -------------------------------------------------------------------------------------------------

-- The scan itself, apart so that an error in it cannot leave the log unsorted for good (see Compare).
local function Scan(data)
	local known, gone = data.known, data.gone
	local first = next(known) == nil
	local now = Now()
	local here = {}
	for _, member in ipairs(ns.Members()) do
		local full = member.full
		here[full] = true
		gone[full] = nil
		local was = known[full]
		if not was then
			known[full] = { rank = member.rankIndex, level = member.level, class = member.class, joined = not first and now or nil }
			if not first and not Said(Latest(full, "join", "leave"), "join", now) then
				Add({ kind = "join", who = full, class = member.class })
				ns.BannedSeen(full, "BANNED_JOINED")
			end
		else
			if was.rank ~= member.rankIndex and was.rank then
				local entry = Latest(full, "rank")
				if not (Said(entry, "rank", now) and entry.to == member.rank) then
					Add({ kind = "rank", who = full, class = member.class, from = ns.Guild().ranks[was.rank] or "", to = member.rank,
						up = member.rankIndex < was.rank })
				end
			end
			if was.level and member.level > was.level then
				Add({ kind = "level", who = full, class = member.class, to = member.level })
			end
			was.rank, was.level, was.class = member.rankIndex, member.level, member.class
		end
	end
	for full, was in pairs(known) do
		if not here[full] then
			gone[full] = (gone[full] or 0) + 1
			if gone[full] >= GONE_READS then
				known[full], gone[full] = nil, nil
				if ns.ForgetCard then ns.ForgetCard(full) end -- (the card of one who left is not kept)
				if not Said(Latest(full, "join", "leave"), "leave", now) then
					Add({ kind = "leave", who = full, class = was.class, from = ns.Guild().ranks[was.rank or -1] or "" })
				end
			end
		end
	end
	-- The message of the day changed (its text as it is now).
	local motd = ns.Guild().motd or ""
	if data.motd ~= nil and data.motd ~= motd and motd ~= "" then Add({ kind = "motd", text = motd }) end
	-- (none read yet, a list that came in a fight: not a message taken away)
	if motd ~= "" or data.motd == nil then data.motd = motd end
end

-- The journal off: a banned player's arrival is still told, against who was there at the last read.
local function WatchBanned(data)
	local present = {}
	for _, member in ipairs(ns.Members()) do
		present[member.full] = true
		if data.present and not data.present[member.full] then ns.BannedSeen(member.full, "BANNED_JOINED") end
	end
	data.present = present
end

function ns.Compare(complete)
	if not complete then return end
	local data = ns.GuildData()
	-- (the journal turned off: what it knows grows old; turned on again, it learns the guild anew, silently)
	if not Logging() then
		if ns.Guild().key then
			data.stale = true
			local settings = ns.Settings()
			if settings and settings.enabled then WatchBanned(data) end
		end
		return
	end
	if data.stale then
		wipe(data.known)
		wipe(data.gone)
		data.stale = nil
	end
	data.present = nil
	sorting = true
	local ok, err = pcall(Scan, data)
	sorting = false
	SortLog(ns.Log())
	if ns.LogChanged then ns.LogChanged() end
	if not ok then error(err, 0) end
end

-- The game's own log ---------------------------------------------------------------------------------------------------

-- Its kinds, as ours: invite and join fill an arrival, promote/demote a rank, remove and quit a departure.
local function GameEvent(index)
	local kind, one, two, rank, years, months, days, hours = Safe(GetGuildEventInfo, index)
	kind, one, two, rank = Clean(kind), Clean(one), Clean(two), Clean(rank)
	-- (a rank given by its number: its name, the game numbering them from 1)
	if type(rank) == "number" then rank = ns.Guild().ranks[rank - 1] end
	if type(rank) ~= "string" then rank = nil end
	local ago = ((((tonumber(Clean(years)) or 0) * 365 + (tonumber(Clean(months)) or 0) * 30 + (tonumber(Clean(days)) or 0)) * 24)
		+ (tonumber(Clean(hours)) or 0)) * 3600
	return kind, one, two, rank, Now() - ago
end

-- A name of the game's log as the roster writes it (the game often leaves the realm out).
local function Full(name)
	if type(name) ~= "string" or name == "" then return nil end
	local member = ns.Member(name)
	return member and member.full or name
end

-- The game's own log asked, its answer (GUILD_EVENT_LOG_UPDATE) not there yet: the journal says it waits, for a while.
local gameLogAsked
function ns.ReadGameLog()
	gameLogAsked = nil
	if not (Logging() and ns.Guild().key) then return end
	local count = tonumber(Clean(Safe(rawget(_G, "GetNumGuildEvents")))) or 0
	for index = 1, count do
		local kind, one, two, rank, t = GameEvent(index)
		if kind == "invite" and two then
			local entry = Near("join", Full(two), t)
			if entry and not entry.by then entry.by = Full(one) end
		elseif kind == "join" and one then
			local who = Full(one)
			if not Near("join", who, t) and ns.GuildData().known[who] then
				local member = ns.Member(who)
				Add({ kind = "join", who = who, class = member and member.class, t = t, game = true })
			end
		elseif (kind == "promote" or kind == "demote") and two then
			local who = Full(two)
			local entry = Near("rank", who, t)
			if entry then
				entry.by = entry.by or Full(one)
			else
				local member = ns.Member(who)
				Add({ kind = "rank", who = who, class = member and member.class, to = rank or "", up = kind == "promote", by = Full(one), t = t, game = true })
			end
		elseif kind == "remove" and two then
			local who = Full(two)
			local entry = Near("leave", who, t)
			if entry then entry.by, entry.removed = entry.by or Full(one), true
			elseif not ns.Member(who) then Add({ kind = "leave", who = who, by = Full(one), removed = true, t = t, game = true }) end
		elseif kind == "quit" and one then
			local who = Full(one)
			if not Near("leave", who, t) and not ns.Member(who) then Add({ kind = "leave", who = who, t = t, game = true }) end
		end
	end
	if ns.LogChanged then ns.LogChanged() end
end

function ns.AskGameLog()
	local query = rawget(_G, "QueryGuildEventLog")
	if query and pcall(query) then gameLogAsked = Now() end
end
function ns.GameLogWaiting() return gameLogAsked ~= nil and Now() - gameLogAsked < 10 end

-- Words ------------------------------------------------------------------------------------------------------------------

-- An entry said in a sentence.
function ns.Sentence(entry)
	local who = U.ClassName(entry.who, entry.class)
	local by = entry.by and U.ClassName(entry.by, ns.Member(entry.by) and ns.Member(entry.by).class) or nil
	if entry.kind == "join" then return by and L.LOG_JOIN_BY:format(who, by) or L.LOG_JOIN:format(who) end
	if entry.kind == "leave" then
		if entry.removed then return by and L.LOG_REMOVED_BY:format(who, by) or L.LOG_REMOVED:format(who) end
		return (entry.from and entry.from ~= "") and L.LOG_LEAVE_RANK:format(who, entry.from) or L.LOG_LEAVE:format(who)
	end
	if entry.kind == "rank" then
		local words = entry.up and L.LOG_UP or L.LOG_DOWN
		local line = words:format(who, entry.to or "")
		return by and (line .. " " .. L.LOG_BY:format(by)) or line
	end
	if entry.kind == "level" then return L.LOG_LEVEL:format(who, entry.to or 0) end
	if entry.kind == "motd" then return L.LOG_MOTD:format(entry.text or "") end
	return ""
end

-- The kinds, their word and tone.
ns.KINDS = {
	join = { word = "KIND_JOIN", tone = "green" }, leave = { word = "KIND_LEAVE", tone = "red" },
	rank = { word = "KIND_RANK", tone = "gold" }, level = { word = "KIND_LEVEL", tone = "blue" }, motd = { word = "KIND_MOTD", tone = "grey" },
}

-- Since your last visit -----------------------------------------------------------------------------------------------

local function VisitKey() return ns.Guild().key end

-- When this character last closed the window, for this guild (nil: never opened).
function ns.LastVisit()
	local key = VisitKey()
	return key and ns.Character().visits[key] or nil
end

-- The window closed: the visit ends now.
function ns.VisitDone()
	local key = VisitKey()
	if key then ns.Character().visits[key] = Now() end
end

-- What changed since: arrivals, departures and ranks (levels and the message are in the journal, not counted here).
function ns.Since()
	local since = ns.LastVisit()
	local out = {}
	if not since then return out, nil end
	for _, entry in ipairs(ns.Log()) do
		if (entry.t or 0) > since and (entry.kind == "join" or entry.kind == "leave" or entry.kind == "rank") then out[#out + 1] = entry end
	end
	return out, since
end

-- Mains by hand ----------------------------------------------------------------------------------------------------------

-- A character linked to its main by you (main: a member's full name; false: never linked, the note aside; nil: as the note says).
function ns.SetMain(full, main)
	ns.GuildData().mains[full] = main
	ns.Alts()
	ns.Changed.Fire()
end

-- The blacklist ------------------------------------------------------------------------------------------------------
-- Players you do not want back, with your reason, kept for this guild on this computer only (never sent, never shared).
-- A quiet notice when one joins the guild again or whispers you; the guild invitation refuses them.

local function BanKey(name) return U.Fold(U.ShortName(name) or "") end

function ns.Banned(name)
	if type(name) ~= "string" or name == "" then return nil end
	return ns.GuildData().banned[BanKey(name)]
end

function ns.Ban(name, reason)
	name = strtrim(name or "")
	if name == "" then return end
	ns.GuildData().banned[BanKey(name)] = { name = U.ShortName(name), reason = strtrim(reason or ""), t = Now() }
	if ns.LogChanged then ns.LogChanged() end
end

function ns.Unban(name)
	ns.GuildData().banned[BanKey(name)] = nil
	if ns.LogChanged then ns.LogChanged() end
end

-- The list, newest first: { name, reason, t }.
function ns.BannedList()
	local out = {}
	for _, item in pairs(ns.GuildData().banned) do out[#out + 1] = item end
	table.sort(out, function(a, b) return (a.t or 0) > (b.t or 0) end)
	return out
end

-- One of them seen again (words: what happened): a notice, at most once a minute for the same player.
local told = {}
function ns.BannedSeen(name, words)
	local item = ns.Banned(name)
	if not item then return end
	local key = BanKey(name) .. words
	if told[key] and Now() - told[key] < 60 then return end
	told[key] = Now()
	local text = L[words]:format(item.name) .. (item.reason ~= "" and ("\n" .. L.BANNED_REASON:format(item.reason)) or "")
	W.Toast(L.BANNED_TITLE, text, { kicker = W.ModuleName("guild"), corner = true, duration = 8, tone = "red", kind = "guildBanned",
		kindName = L.BANNED_KIND, onClick = function() ns.Open("officers") end })
end

-- The guild's hours ---------------------------------------------------------------------------------------------------
-- How many are online, noted at most every ten minutes while you play (from the roster the game already sends):
-- each hour of the day, the average.

local SAMPLE_EVERY = 600
local sampledAt = 0
function ns.SampleHours(online)
	if not (ns.Guild().key and date and type(online) == "number") then return end
	if Now() - sampledAt < SAMPLE_EVERY then return end
	sampledAt = Now()
	local hour = tonumber(date("%H")) or 0
	local hours = ns.GuildData().hours
	local slot = hours[hour] or { sum = 0, n = 0 }
	slot.sum, slot.n = slot.sum + online, slot.n + 1
	hours[hour] = slot
end

-- The average for each hour (0 to 23; nil when never seen), and the busiest hour.
function ns.Hours()
	local out, best, bestHour = {}, nil, nil
	for hour = 0, 23 do
		local slot = ns.GuildData().hours[hour]
		if slot and slot.n > 0 then
			out[hour] = slot.sum / slot.n
			if not best or out[hour] > best then best, bestHour = out[hour], hour end
		end
	end
	return out, bestHour, best
end

-- Your private notes, when the Chat module is not there to keep them (it keeps them with its name card).
function ns.OwnNotes() return Account().notes end
