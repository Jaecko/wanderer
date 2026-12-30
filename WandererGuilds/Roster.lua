local _, ns = ...

-- The guild as the game tells it: its name, your rank, its message of the day and its information, its ranks, and
-- every member (name, class, level, rank, where they are or how long ago they were last seen, their notes). Read
-- again a moment after the game says the roster changed; asked of the server while the window is open, no more
-- often than the game allows. A read the game could not finish (secret values in a fight, a roster still coming)
-- is marked incomplete: the journal never compares one.
--
-- Each player's characters: one of yours is linked to a main by your own hand (kept for the guild), or by its
-- public note ("alt of Brannok", "reroll Brannok", "Main: Brannok"): a note naming another member with one of
-- those words, or a note that is only that name.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

ns.ASK_EVERY = 20 -- seconds: the roster asked again of the server while the window is open (the game: 10 at most)

local members, byName = {}, {}
local guild = { ranks = {}, can = {} }
ns.Changed = U.Signal()

function ns.Members() return members end
function ns.Guild() return guild end
function ns.Member(name) return name and (byName[name] or byName[U.Fold(name)]) or nil end
function ns.InGuild() return Clean(Safe(IsInGuild)) and true or false end

-- Your own full name as the roster writes it.
function ns.MyFull()
	local me = ns.Member(Clean(Safe(UnitName, "player")))
	return me and me.full or nil
end

-- The lowest rank of the guild (the ranks counted from 0; -1: not read yet).
function ns.LowestRank()
	local lowest = -1
	for at in pairs(guild.ranks) do lowest = math.max(lowest, at) end
	return lowest
end

-- Whether the game lets you move a member one rank up or down: only those under you, never up to your own rank, never
-- under the lowest.
function ns.CanRank(member, up)
	local mine = guild.rankIndex
	if not (member and mine) or member.full == ns.MyFull() or member.rankIndex >= 99 then return false end
	if up then return guild.can.promote and member.rankIndex > mine + 1 or false end
	local lowest = ns.LowestRank()
	return guild.can.demote and member.rankIndex > mine and (lowest < 0 or member.rankIndex < lowest) or false
end

local function Text(value)
	value = Clean(value)
	return type(value) == "string" and value or ""
end

-- The guild's two texts, from the newest call the game has.
local function Motd()
	local get = C_GuildInfo and C_GuildInfo.GetMOTD or rawget(_G, "GetGuildRosterMOTD")
	return Text(get and Safe(get))
end
local function InfoText()
	local get = C_GuildInfo and C_GuildInfo.GetInfoText or rawget(_G, "GetGuildInfoText")
	return Text(get and Safe(get))
end
function ns.SetMotd(text) guild.motd = Text(text) end -- (the game's GUILD_MOTD event brings it)

-- What your rank allows, asked of the game (each call may be missing: then not allowed).
local function Can(name, ...)
	local fn = rawget(_G, name)
	if C_GuildInfo and C_GuildInfo[name] then fn = C_GuildInfo[name] end
	return fn and Clean(Safe(fn, ...)) and true or false
end

-- Alts -------------------------------------------------------------------------------------------------------------

-- Words of a note saying "another character of": folded, in the ten languages (and what players write).
local ALT_WORDS = { "alt", "alts", "reroll", "rerolle", "reroule", "rr", "twink", "twinkie", "zweitchar", "main", "principal",
	"principale", "personnage", "perso", "pj", "secondario", "secundario", "альт", "твинк", "мейн", "부캐", "본캐", "小号", "小號", "大号", "大號" }
local IS_ALT_WORD = {}
for _, word in ipairs(ALT_WORDS) do IS_ALT_WORD[word] = true end

local function Words(text)
	local out = {}
	for word in U.Fold(text):gmatch("[%a\128-\255]+") do out[#out + 1] = word end
	return out
end

-- The member a note points to as its main, or nil: the note is only that name, or the name stands right by one of the
-- words (at most two words after it: "alt of Kaelis", "Main: Brannok"; or just before it: "Kaelis alt"). A name
-- further from them ("main tank, see Rin") links nothing: a link by hand is there for the rest.
local function MainFromNote(member, folded)
	local note = member.note
	if note == "" then return nil end
	local words = Words(note)
	local function Named(at)
		-- (a name in two words first)
		local word = words[at]
		local other = word and (words[at + 1] and folded[word .. " " .. words[at + 1]] or #word >= 3 and folded[word])
		return other and other ~= member and other or nil
	end
	if #words == 1 then return Named(1) end
	if #words == 2 and folded[words[1] .. " " .. words[2]] then return Named(1) end
	for at, word in ipairs(words) do
		if IS_ALT_WORD[word] then
			local found = Named(at + 1) or Named(at + 2) or Named(at - 1)
				or (at > 2 and folded[words[at - 2] .. " " .. words[at - 1]] and Named(at - 2)) or nil
			if found then return found end
		end
	end
	return nil
end

-- Mains chosen by hand for this guild (Log.lua keeps them): full name -> the main's full name.
local function Links() return ns.GuildData and ns.GuildData().mains or {} end

-- Characters naming each other as main (two notes, a longer ring): one of them is the main, or the player would have
-- none and leave every count. The one another was surely linked to (by hand, by a card), else the highest level, the
-- best rank, the first name.
local function BreakRing(member, sure)
	local ring, seen, at = {}, {}, member
	while at and not seen[at] do
		seen[at] = true
		ring[#ring + 1] = at
		at = at.main
	end
	if at ~= member then return end
	local wanted = {}
	for _, one in ipairs(ring) do if sure[one] then wanted[one.main] = true end end
	table.sort(ring, function(a, b)
		if (wanted[a] or false) ~= (wanted[b] or false) then return wanted[a] or false end
		if a.level ~= b.level then return a.level > b.level end
		if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
		return a.full < b.full
	end)
	ring[1].main = nil
end

-- The mains the players declared themselves, with the Guilds module's sharing (their characters of this guild): full name ->
-- main, and the characters whose own card says whose they are. Nobody speaks for another player's character: one with a
-- card of its own (or yours) must name the sender back; one without is taken at the only word there is, two players
-- claiming it link nothing. The newest word of a same player counts.
local function Declared()
	local cards = ns.Cards and ns.Cards() or {}
	local lists, claims, declared = {}, {}, {}
	local function List(full, chars)
		lists[full] = {}
		for _, one in ipairs(chars) do lists[full][one] = true end
	end
	for full, card in pairs(cards) do if card.chars then List(full, card.chars) end end
	local mine = ns.MyCharacters and ns.MyCharacters() or {}
	for _, full in ipairs(mine) do List(full, mine) end
	local me = ns.MyFull()
	if me and not lists[me] then List(me, { me }) end
	local function Confirms(other, from) return other == from or not lists[other] or lists[other][from] end
	for from, card in pairs(cards) do
		local own = card.chars and lists[from]
		if own and own[from] and card.main and own[card.main] and Confirms(card.main, from) then
			for full in pairs(own) do
				if Confirms(full, from) then
					local last = claims[full]
					if not last then
						claims[full] = { from = from, card = card }
					elseif not (own[last.from] and lists[last.from][from]) then
						last.doubt = true
					elseif (card.t or 0) > (last.card.t or 0) or (card.t or 0) == (last.card.t or 0) and from < last.from then
						last.from, last.card = from, card
					end
				end
			end
		end
	end
	for full, claim in pairs(claims) do
		if not claim.doubt and claim.card.main ~= full then declared[full] = claim.card.main end
	end
	return declared, lists
end

local function Alts()
	local folded = {}
	for _, member in ipairs(members) do
		member.main, member.alts = nil, nil
		folded[U.Fold(member.name)] = folded[U.Fold(member.name)] or member
	end
	local links = Links()
	local declared, spoken = Declared()
	local sure = {}
	for _, member in ipairs(members) do
		local chosen = links[member.full]
		local noted = MainFromNote(member, folded)
		local said = declared[member.full] and byName[declared[member.full]] or nil
		-- (its note naming someone else outweighs what only another character says of it)
		if said and noted and noted ~= said and not spoken[member.full] then said = nil end
		local main = chosen and byName[chosen] or said
		sure[member] = main ~= nil and main ~= member or nil
		main = main or noted
		member.main = main ~= member and main or nil
	end
	for _, member in ipairs(members) do if member.main then BreakRing(member, sure) end end
	-- (a main that is itself another's alt: the one above it)
	for _, member in ipairs(members) do
		while member.main and member.main.main do member.main = member.main.main end
	end
	for _, member in ipairs(members) do
		local main = member.main
		if main then
			main.alts = main.alts or {}
			main.alts[#main.alts + 1] = member
		end
	end
end
ns.Alts = Alts

-- The player behind a character: its main, else itself.
function ns.Player(member) return member and (member.main or member) or nil end

-- Reading -----------------------------------------------------------------------------------------------------------

function ns.Read()
	wipe(members)
	wipe(byName)
	guild.complete = false
	if not ns.InGuild() then
		guild.name, guild.key, guild.total, guild.online = nil, nil, 0, 0
		guild.motd, guild.info, guild.rank, guild.rankIndex = nil, nil, nil, nil
		wipe(guild.ranks)
		wipe(guild.can)
		ns.Changed.Fire()
		return false
	end
	local name, rankName, rankIndex = Safe(GetGuildInfo, "player")
	guild.name, guild.rank, guild.rankIndex = Clean(name), Clean(rankName), tonumber(Clean(rankIndex))
	local realm = Clean(Safe(GetRealmName)) or ""
	guild.key = guild.name and (realm .. "|" .. guild.name) or nil
	-- (the roster as the kit reads it for the whole family; a member whose rank, level or class the game kept secret is
	-- shown, but the read is not complete for the journal)
	local read, complete = U.GuildRoster()
	local online = 0
	for _, member in ipairs(read) do
		if member.online then online = online + 1 end
		members[#members + 1] = member
		byName[member.full] = member
		byName[member.name] = byName[member.name] or member
		byName[U.Fold(member.name)] = byName[U.Fold(member.name)] or member
	end
	guild.total, guild.online = tonumber(Clean(Safe(GetNumGuildMembers))) or #read, online
	guild.complete = complete
	-- Ranks: the game's are numbered from 1, a member's from 0.
	wipe(guild.ranks)
	local count = tonumber(Clean(Safe(GuildControlGetNumRanks))) or 0
	for at = 1, count do guild.ranks[at - 1] = Text(Safe(GuildControlGetRankName, at)) end
	-- (the game forbids reading the message of the day in a fight: the last one known stays, read again after it)
	if not InCombatLockdown() then
		local motd = Motd()
		guild.motd = motd ~= "" and motd or (guild.motd or "")
		guild.info = InfoText()
	end
	local can = guild.can
	can.promote, can.demote, can.invite, can.remove = Can("CanGuildPromote"), Can("CanGuildDemote"), Can("CanGuildInvite"), Can("CanGuildRemove")
	can.motd, can.info = Can("CanEditMOTD"), Can("CanEditGuildInfo")
	can.viewOfficer, can.editOfficer, can.editPublic = Can("CanViewOfficerNote"), Can("CanEditOfficerNote"), Can("CanEditPublicNote")
	can.officer = Can("IsGuildOfficer") or can.promote or can.remove or can.viewOfficer
	Alts()
	ns.Changed.Fire()
	return guild.complete
end

-- The server asked for a fresh roster (its answer: GUILD_ROSTER_UPDATE), never more often than the game allows.
local askedAt = 0
local waitFrom -- (when the first ask of this wait went out: the loading state ends ROSTER_WAIT seconds later)
local ROSTER_WAIT = 15
function ns.Ask()
	local now = GetTime and GetTime() or 0
	if now - askedAt < 10 then return end
	askedAt = now
	waitFrom = waitFrom or now
	U.AskGuildRoster()
end
-- Nobody read yet and the roster still within its time to come: the loading screen; past it, the "no member" words.
function ns.RosterWaiting()
	if members[1] then
		waitFrom = nil
		return false
	end
	return waitFrom == nil or (GetTime and GetTime() or 0) - waitFrom < ROSTER_WAIT
end
function ns.AskAgainSoon() askedAt = 0 end -- (after a change of ours: a rank, an invitation)

-- Where a member is, said: their zone (online), or how long ago they were seen, with its tone
-- ("good" online, nil within a week, "warn" after a week, "bad" after a month).
function ns.Where(member)
	if member.online then
		if member.mobile then return ns.L.ON_MOBILE, "good" end
		return member.zone ~= "" and member.zone or ns.L.ONLINE, "good"
	end
	if not member.hours then return ns.L.SEEN_UNKNOWN, nil end
	local tone = member.hours >= 24 * 30 and "bad" or member.hours >= 24 * 7 and "warn" or nil
	local when = member.hours < 1 and ns.L.SEEN_JUST or U.AgoWords(member.hours * 3600)
	-- (the zone the game kept from their last visit, when it says one)
	if member.zone ~= "" then when = ns.L.SEEN_WHERE:format(when, member.zone) end
	return when, tone
end

-- "Alt of Kaelis" for a character of the guild linked to its main, else nil (for the other addons of the family).
function ns.MainLine(name)
	local member = ns.Member(name)
	local main = member and member.main
	return main and ns.L.ALT_OF:format(main.name) or nil
end

-- How long the player behind a character was last seen: the most recent of its characters (0: one online).
function ns.PlayerHours(member)
	local main = ns.Player(member)
	local best = main.hours
	for _, alt in ipairs(main.alts or {}) do
		if alt.hours and (not best or alt.hours < best) then best = alt.hours end
	end
	return best
end

-- Init --------------------------------------------------------------------------------------------------------------

function ns.InitRoster()
	-- (turned off: nothing read, nothing kept; read again once turned on, Window.lua's refresh)
	local readSoon = U.Debounce(0.5, function()
		if not ns.On() then return ns.KnownIsOld() end
		local complete = ns.Read()
		if ns.Compare then ns.Compare(complete) end
		if complete and ns.SampleHours then ns.SampleHours(ns.Guild().online) end
	end)
	ns.ReadSoon = readSoon
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE", "GUILD_RANKS_UPDATE", "GUILD_MOTD" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event, text)
		if event == "GUILD_MOTD" then ns.SetMotd(text) end
		readSoon()
	end)
	-- (while the window is open: asked again now and then, the game answering with GUILD_ROSTER_UPDATE; a timer, so
	-- nothing runs on each frame)
	C_Timer.NewTicker(ns.ASK_EVERY, function()
		if ns.WindowShown and ns.WindowShown() then ns.Ask() end
	end)
	if ns.On() then ns.Ask() end
	readSoon()
end
