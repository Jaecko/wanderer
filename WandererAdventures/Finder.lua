local ADDON, ns = ...
local L = ns.L

-- The game's group finder, read for the Adventures module's window. Nothing here is written in the game: the places, their
-- levels and the listings all come from C_LFGList. A search is only ever asked by the player's click (Refresh), never
-- by a timer, and never twice within GAP seconds (the game's own searches counted too). The results are read when the
-- game sends them (whoever asked) and kept per category, grouped by place: groups and players alone. Values the game
-- hides (secret, in some places and fights) are never compared: such a list is said hidden, nothing guessed.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

-- The game's categories (its own numbers: dungeons, raids, quests and zones).
ns.CATEGORIES = { dungeons = 2, raids = 114, quests = 116 }
ns.GAP = 5 -- seconds between two searches
ns.SOON = 5 -- levels ahead: "soon"
ns.ROLES = { "TANK", "HEALER", "DAMAGER" }
local STUCK = 15 -- seconds without an answer: the search let go
local INVITE_TIME = 60 -- seconds an invitation stands: then it can be sent again
local REFUSAL_WINDOW = 2 -- seconds after one of our calls: a refusal heard then is ours

local function Has(name) return C_LFGList ~= nil and type(C_LFGList[name]) == "function" end

-- This character's own choices (role, languages, the folded list): the saved table is per character.
function ns.DB()
	if type(WandererAdventuresDB) ~= "table" then WandererAdventuresDB = {} end
	return WandererAdventuresDB
end

-- (the family's common start: settings, the switch, "turned off" said as every addon says it)
local kit = W and W.ModuleKit and W.ModuleKit("adventures") or {}
ns.Settings, ns.On = kit.Settings or function() return nil end, kit.On or function() return false end
ns.SayOff = kit.SayOff or function() end
-- The group search has its own switch in the module: its window, its key, the game's button, the ads of the chat.
function ns.FinderOn()
	local settings = ns.On() and ns.Settings()
	return settings and settings.finder ~= false or false
end

function ns.Level() return tonumber(Clean(Safe(UnitLevel, "player"))) or 1 end

-- Places (the game's activities) --------------------------------------------------------------------------------

local activities = {} -- id -> { id, name, low, high, category, order, size, map }
function ns.Activity(id)
	if activities[id] then return activities[id] end
	local info = Has("GetActivityInfoTable") and Safe(C_LFGList.GetActivityInfoTable, id)
	if type(info) ~= "table" or U.IsSecret(info) then return nil end
	-- (the short name first, as the game's own list says it)
	local name = Clean(info.shortName) or Clean(info.fullName)
	if type(name) ~= "string" then return nil end
	local low = tonumber(Clean(info.minLevelSuggestion)) or 0
	if low <= 0 then low = tonumber(Clean(info.minLevel)) or 0 end
	local made = { id = id, name = name, low = low, high = tonumber(Clean(info.maxLevelSuggestion)) or 0,
		category = tonumber(Clean(info.categoryID)), order = tonumber(Clean(info.orderIndex)) or 0,
		size = tonumber(Clean(info.maxNumPlayers)) or 0, map = tonumber(Clean(info.mapID)) }
	activities[id] = made
	return made
end

-- A category's places, by their levels (all of them: the game's list filtered by level is the window's own business).
function ns.Activities(category)
	local ids = Has("GetAvailableActivities") and Safe(C_LFGList.GetAvailableActivities, category)
	local list = {}
	if type(ids) == "table" and not U.IsSecret(ids) then
		for _, id in ipairs(ids) do
			id = Clean(id)
			local activity = type(id) == "number" and ns.Activity(id)
			if activity then list[#list + 1] = activity end
		end
	end
	table.sort(list, function(a, b)
		if a.low ~= b.low then return a.low < b.low end
		if a.order ~= b.order then return a.order < b.order end
		if a.name ~= b.name then return a.name < b.name end
		return a.id < b.id
	end)
	return list
end

-- Where a place stands for you: "here" (your level is in its range), "soon" (a few levels ahead), "other".
function ns.Where(activity, level)
	level = level or ns.Level()
	if activity.low <= level and (activity.high <= 0 or level <= activity.high) then return "here" end
	if activity.low > level and activity.low <= level + ns.SOON then return "soon" end
	return "other"
end

-- A category's places that are yours now: at your level; when it has none, those a few levels ahead; else all of them.
-- What is counted and shown first is theirs alone: a level 48 is not told of the groups of Shadowfang Keep.
function ns.Yours(category)
	local level, all, by = ns.Level(), ns.Activities(category), { here = {}, soon = {}, other = {} }
	for _, activity in ipairs(all) do
		local list = by[ns.Where(activity, level)]
		list[#list + 1] = activity
	end
	return by.here[1] and by.here or by.soon[1] and by.soon or all, all
end

-- "13-18", "60", "40+" (its levels as the game gives them; "?" when it gives none).
function ns.Levels(activity)
	if activity.low <= 0 and activity.high <= 0 then return "?" end
	if activity.high <= 0 then return activity.low .. "+" end
	if activity.high == activity.low then return tostring(activity.low) end
	return activity.low .. "-" .. activity.high
end

-- Your role -------------------------------------------------------------------------------------------------------
-- Yours once chosen here (this character); before: the one role ticked in the game's own group finder, else what you
-- play as told to Wanderer (a branch that tanks or heals), else your class's usual one.

local BRANCH_ROLE = { WARRIOR = { [3] = "TANK" }, PALADIN = { [1] = "HEALER", [2] = "TANK" }, PRIEST = { [1] = "HEALER", [2] = "HEALER" },
	SHAMAN = { [3] = "HEALER" }, DRUID = { [3] = "HEALER" } }
local CLASS_ROLE = { PRIEST = "HEALER" }
local GAME_ROLES = { tank = "TANK", healer = "HEALER", dps = "DAMAGER" }

function ns.GuessRole()
	local roles = C_LFGListRoles and Safe(C_LFGListRoles.GetRoles)
	if type(roles) == "table" and not U.IsSecret(roles) then
		local one, count = nil, 0
		for key, role in pairs(GAME_ROLES) do
			if Clean(roles[key]) == true then one, count = role, count + 1 end
		end
		if count == 1 then return one end
	end
	local _, class = Safe(UnitClass, "player")
	class = Clean(class)
	local choice = Safe(W.PlayChoice)
	if type(choice) == "string" then
		local branch, scale = choice:match("^(%d+):?(%a*)$")
		if class == "DRUID" and scale and scale:upper() == "BEAR" then return "TANK" end
		local role = class and BRANCH_ROLE[class] and BRANCH_ROLE[class][tonumber(branch)]
		if role then return role end
		if branch then return "DAMAGER" end
	end
	return class and CLASS_ROLE[class] or "DAMAGER"
end

function ns.Role(set)
	local db = ns.DB()
	if set then db.role = set end
	for _, role in ipairs(ns.ROLES) do
		if db.role == role then return role end
	end
	return ns.GuessRole()
end

-- Languages -------------------------------------------------------------------------------------------------------
-- The same choice as Wanderer's button in the game's window, shared with it: the game's (nothing said to the
-- search), every language the game offers, or your selection (for this character). Nothing is translated.

-- (one choice with Wanderer's button in the game's window, kept by Wanderer: this window's own, from before,
-- given to it once when Wanderer's was still the game's)
local function Shared()
	local choice, db = W.LanguageChoice(), ns.DB()
	local own = db.languages
	if type(own) == "table" then
		if choice.mode == "game" and (own.mode == "all" or own.mode == "mine") then
			choice.mode = own.mode
			for code, on in pairs(type(own.chosen) == "table" and own.chosen or {}) do choice.chosen[code] = on end
		end
		db.languages = nil
		W.LanguagesChanged()
	end
	return choice
end

ns.LanguageChoice = Shared

-- The choice written: Wanderer's button and the game's filter follow it.
function ns.LanguagesChanged()
	Shared()
	W.LanguagesChanged()
end

-- The set the search asks for ({ frFR = true... }) and how many; nil: the game's own.
function ns.LanguageSet()
	Shared()
	return W.LanguageSet()
end

-- A listing's language: the only one searched, else the alphabet of its words (Cyrillic, Hangul); nil: not known.
function ns.LanguageOf(entry, searched)
	if searched then
		local only, count = nil, 0
		for code in pairs(searched) do only, count = code, count + 1 end
		if count == 1 then return only end
	end
	local words = (entry.comment or "") .. " " .. (entry.leader or "")
	if words:find("[\208\209][\128-\191]") then return "ruRU" end
	if words:find("[\234-\237][\128-\191][\128-\191]") then return "koKR" end
	return nil
end

-- Searching ---------------------------------------------------------------------------------------------------------

local lastSearch, calledAt = -math.huge, -math.huge
local searching, searchedAt, ours, oursLanguages = false, nil, nil, nil
local asked -- the last search's category and places (anyone's: ours or the game's window's)
ns.snapshots = {} -- category -> { at, byActivity = { [id] = { groups = {}, solos = {} } }, languages }
ns.hidden = false -- the last results hidden by the game (secret)
ns.refused = false -- the game refused one of our actions this session

-- (the game hides its group finder's values while messaging is locked: in some fights and places)
local function Locked()
	return C_ChatInfo ~= nil and type(C_ChatInfo.InChatMessagingLockdown) == "function"
		and Clean(Safe(C_ChatInfo.InChatMessagingLockdown)) == true or false
end

function ns.Wait() return math.max(0, math.ceil(ns.GAP - (GetTime() - lastSearch))) end
function ns.Searching()
	if searching and GetTime() - (searchedAt or 0) > STUCK then
		searching, ns.failed = false, true
		if ns.Changed then ns.Changed() end
	end
	return searching
end

-- Whether a search can be asked now; else the reason's text key (and the seconds to wait).
function ns.CanSearch(category)
	if not Has("Search") then return false, "CANT_SEARCH" end
	if InCombatLockdown() then return false, "AFTER_FIGHT" end
	if Locked() then return false, "HIDDEN_HERE" end
	if ns.Searching() then return false, "SEARCHING" end
	if category and #ns.Activities(category) == 0 then return false, "NO_PLACES" end
	local wait = ns.Wait()
	if wait > 0 then return false, "WAIT", wait end
	return true
end

-- One search of a category, all its places, in the chosen languages (the player's click only).
function ns.Search(category)
	if not ns.CanSearch(category) then return false end
	local ids = {}
	for _, activity in ipairs(ns.Activities(category)) do ids[#ids + 1] = activity.id end
	local languages = ns.LanguageSet()
	ours, oursLanguages, searching, searchedAt = category, languages, true, GetTime()
	lastSearch, calledAt = GetTime(), GetTime()
	ns.failed = false
	local ok = pcall(C_LFGList.Search, category, 0, 0, languages, false, nil, ids)
	if not ok then
		searching, ours = false, nil
		return false
	end
	-- (refused or failed within the call itself: already said)
	if not searching then return false end
	if ns.Changed then ns.Changed() end
	return true
end

local function Count(entry, list) list[#list + 1] = entry end

-- One listing, read: nil when it is gone, delisted, or hidden.
function ns.ReadResult(id)
	local info = Has("GetSearchResultInfo") and Safe(C_LFGList.GetSearchResultInfo, id)
	if type(info) ~= "table" or U.IsSecret(info) or Clean(info.isDelisted) == true then return nil end
	-- (hidden by the game: not known, never guessed)
	local members = tonumber(Clean(info.numMembers))
	local entry = { id = id, members = members, solo = members ~= nil and members <= 1, self = Clean(info.hasSelf) == true,
		leader = Clean(info.leaderName), age = tonumber(Clean(info.age)), activities = {} }
	if type(entry.leader) ~= "string" then entry.leader = nil end
	-- (a comment the game hid as rude stays hidden)
	local comment = Clean(info.censored) ~= true and Clean(info.comment) or nil
	entry.comment = type(comment) == "string" and comment or nil
	local ids = Clean(info.activityIDs)
	for _, activity in ipairs(type(ids) == "table" and ids or {}) do
		activity = Clean(activity)
		if type(activity) == "number" then Count(activity, entry.activities) end
	end
	-- Who: the player alone, or the group's leader (level, class; the roles a player alone offers).
	local who
	if entry.solo then who = Has("GetSearchResultPlayerInfo") and Safe(C_LFGList.GetSearchResultPlayerInfo, id, 1)
	else who = Has("GetSearchResultLeaderInfo") and Safe(C_LFGList.GetSearchResultLeaderInfo, id) end
	if type(who) == "table" and not U.IsSecret(who) then
		entry.level = tonumber(Clean(who.level))
		entry.class = Clean(who.classFilename)
		entry.leader = entry.leader or (type(Clean(who.name)) == "string" and Clean(who.name) or nil)
		local roles = Clean(who.lfgRoles)
		if type(roles) == "table" then
			entry.offers = {}
			for key, role in pairs(GAME_ROLES) do entry.offers[role] = Clean(roles[key]) == true end
		end
	end
	-- The places of a group: taken and free per role, and the members whose role is not said.
	local counts = Has("GetSearchResultMemberCounts") and Safe(C_LFGList.GetSearchResultMemberCounts, id)
	if type(counts) == "table" and not U.IsSecret(counts) then
		entry.taken, entry.free = {}, {}
		for _, role in ipairs(ns.ROLES) do
			entry.taken[role] = tonumber(Clean(counts[role])) or 0
			entry.free[role] = tonumber(Clean(counts[role .. "_REMAINING"]))
		end
		entry.unknown = tonumber(Clean(counts.NOROLE)) or 0
	end
	-- A small group's members, each with the role taken, the class, the name and who leads (as the game's own list
	-- says them: their places drawn as their class, the leader crowned).
	if not entry.solo and members and members <= 5 and Has("GetSearchResultPlayerInfo") then
		entry.roster = {}
		for index = 1, members do
			local member = Safe(C_LFGList.GetSearchResultPlayerInfo, id, index)
			if type(member) == "table" and not U.IsSecret(member) then
				local role, class, name = Clean(member.assignedRole), Clean(member.classFilename), Clean(member.name)
				entry.roster[#entry.roster + 1] = { role = type(role) == "string" and role or nil, class = type(class) == "string" and class or nil,
					name = type(name) == "string" and name or nil, leader = Clean(member.isLeader) == true }
			end
		end
	end
	-- The bosses this group has already defeated there (the game's own words, its group window's tooltip).
	if not entry.solo and Has("GetSearchResultEncounterInfo") then
		local down = Safe(C_LFGList.GetSearchResultEncounterInfo, id)
		if type(down) == "table" and not U.IsSecret(down) then
			for _, boss in ipairs(down) do
				boss = Clean(boss)
				if type(boss) == "string" and boss ~= "" then
					entry.down = entry.down or {}
					entry.down[#entry.down + 1] = boss
				end
			end
		end
	end
	return entry
end

-- The game's results now; nil and true when it hides them.
local function ReadAll()
	local read = (Has("GetFilteredSearchResults") and C_LFGList.GetFilteredSearchResults)
		or (Has("GetSearchResults") and C_LFGList.GetSearchResults)
	if not read then return nil end
	local ok, total, ids = pcall(read)
	if not ok or U.IsSecret(total) or U.IsSecret(ids) or type(ids) ~= "table" then return nil, true end
	local list = {}
	for _, id in ipairs(ids) do
		if U.IsSecret(id) then return nil, true end
		local entry = ns.ReadResult(id)
		if entry then list[#list + 1] = entry end
	end
	return list
end

local function Bucket(snapshot, id)
	snapshot.byActivity[id] = snapshot.byActivity[id] or { groups = {}, solos = {} }
	return snapshot.byActivity[id]
end

-- The places a search left out (the game's window searching one dungeon): nil when it asked the whole category.
local function Partial(search)
	if not (search and search.ids) then return nil end
	for _, activity in ipairs(ns.Activities(search.category)) do
		if not search.ids[activity.id] then return search.ids end
	end
end

-- The results arrived (our search or the game's): kept for each category they speak of (the searched one always,
-- even empty). A search of some places only replaces those: the others stay, with their own age.
function ns.Received()
	local list, hidden = ReadAll()
	local mine = ours
	searching, ours, ns.failed = false, nil, false
	ns.hidden = hidden and true or false
	if not list then
		if ns.Changed then ns.Changed() end
		return
	end
	local made = {}
	local function Snapshot(category)
		if not made[category] then
			made[category] = { at = GetTime(), byActivity = {}, languages = category == mine and oursLanguages or nil }
		end
		return made[category]
	end
	local about = asked and asked.category or mine
	local partial = Partial(asked)
	if about then Snapshot(about) end
	for _, entry in ipairs(list) do
		-- (your own listing: said at the foot, never among the others)
		if not entry.self then
			for _, id in ipairs(entry.activities) do
				local activity = ns.Activity(id)
				if activity and activity.category and not (partial and activity.category == about and not partial[id]) then
					local snapshot = Snapshot(activity.category)
					entry.language = ns.LanguageOf(entry, snapshot.languages)
					local bucket = Bucket(snapshot, id)
					Count(entry, entry.solo and bucket.solos or bucket.groups)
				end
			end
		end
	end
	if partial then
		local snapshot, old = made[about], ns.snapshots[about]
		snapshot.at = old and old.at
		for id in pairs(partial) do Bucket(snapshot, id).at = GetTime() end
		for id, bucket in pairs(old and old.byActivity or {}) do
			if not partial[id] then
				bucket.at = bucket.at or old.at
				snapshot.byActivity[id] = bucket
			end
		end
	end
	for category, snapshot in pairs(made) do ns.snapshots[category] = snapshot end
	if ns.Changed then ns.Changed() end
end

-- One listing changed (a member came, it was delisted): read again where it stands.
function ns.Updated(id)
	if U.IsSecret(id) or type(id) ~= "number" then return end
	local fresh
	local found = false
	for _, snapshot in pairs(ns.snapshots) do
		for _, bucket in pairs(snapshot.byActivity) do
			for _, list in ipairs({ bucket.groups, bucket.solos }) do
				for index = #list, 1, -1 do
					if list[index].id == id then
						found = true
						fresh = fresh or ns.ReadResult(id) or false
						if not fresh then
							table.remove(list, index)
						else
							fresh.language = list[index].language
							if fresh.members == nil then fresh.solo = list[index].solo end
							if fresh.solo == list[index].solo then
								list[index] = fresh
							else
								-- (a player alone become a group, or the reverse: the other list)
								table.remove(list, index)
								Count(fresh, fresh.solo and bucket.solos or bucket.groups)
							end
						end
					end
				end
			end
		end
	end
	if found and ns.Changed then ns.Changed() end
end

function ns.Snapshot(category) return ns.snapshots[category] end

-- "just now", "2 min ago" for a place of a category's results (nil: not searched yet).
function ns.Age(snapshot, id)
	local bucket = snapshot and id and snapshot.byActivity[id]
	local at = bucket and bucket.at or snapshot and snapshot.at
	return at and ns.Since(at) or nil
end

-- Your own listing: its places (names, and ids: activity id -> true), its comment; nil when you have none.
function ns.MyListing()
	if not (Has("HasActiveEntryInfo") and Clean(Safe(C_LFGList.HasActiveEntryInfo)) == true) then return nil end
	local info = Has("GetActiveEntryInfo") and Safe(C_LFGList.GetActiveEntryInfo)
	-- (unreadable: it exists but its places are not known, never updated from an empty list, that would wipe them)
	if type(info) ~= "table" or U.IsSecret(info) then return { names = {}, ids = {}, unreadable = true } end
	local names, known = {}, {}
	local ids = Clean(info.activityIDs)
	for _, id in ipairs(type(ids) == "table" and ids or {}) do
		id = Clean(id)
		if type(id) == "number" then
			known[id] = true -- (every place stays in the list sent back, known to Wanderer or not)
			local activity = ns.Activity(id)
			if activity then names[#names + 1] = activity.name end
		end
	end
	local comment = Clean(info.comment)
	local voice = Clean(info.voiceMode)
	return { names = names, ids = known, newPlayerFriendly = Clean(info.newPlayerFriendly) == true,
		voiceMode = type(voice) == "number" and voice or nil, comment = type(comment) == "string" and comment or nil }
end

-- Posting ---------------------------------------------------------------------------------------------------------
-- Your listing, posted from Wanderer's window, only on your click (the game wants one: never done by itself), as the
-- game's own form posts it: the place, and alone, your role told to the game first.

-- Why you cannot post now ("NOT_LEADER": in a group, only its leader posts; "CANT_POST": the game offers no
-- posting), else nil.
function ns.CannotPost()
	if not Has("CreateListing") then return "CANT_POST" end
	if Clean(Safe(IsInGroup)) and not Clean(Safe(UnitIsGroupLeader, "player")) then return "NOT_LEADER" end
	return nil
end

-- activity (an id) posted: a new listing, or one more place in yours. True when the game took it.
function ns.Post(activity)
	if type(activity) ~= "number" or ns.CannotPost() then return false end
	if not Clean(Safe(IsInGroup)) and C_LFGListRoles and C_LFGListRoles.SetRoles then
		local role = ns.Role()
		Safe(C_LFGListRoles.SetRoles, { tank = role == "TANK", healer = role == "HEALER", dps = role == "DAMAGER" })
	end
	local mine = ns.MyListing()
	if mine and mine.unreadable then return false end
	calledAt = GetTime()
	local ok, done
	if mine then
		local ids = {}
		for id in pairs(mine.ids or {}) do ids[#ids + 1] = id end
		if not (mine.ids and mine.ids[activity]) then ids[#ids + 1] = activity end
		-- (what the game's own form sends back: your choice of voice stays)
		ok, done = pcall(C_LFGList.UpdateListing, { activityIDs = ids, newPlayerFriendly = mine.newPlayerFriendly or false,
			voiceMode = mine.voiceMode })
	else
		ok, done = pcall(C_LFGList.CreateListing, { activityIDs = { activity }, newPlayerFriendly = false })
	end
	if ns.Changed then ns.Changed() end
	return ok and Clean(done) ~= false
end

-- Your listing taken down. True when asked.
function ns.Unpost()
	if not Has("RemoveListing") then return false end
	calledAt = GetTime()
	local ok = pcall(C_LFGList.RemoveListing)
	if ns.Changed then ns.Changed() end
	return ok
end

-- Writing and inviting ------------------------------------------------------------------------------------------------

local written, answered, invited = {}, {}, {} -- (this session) a name's key -> true (invited: when)
local function Key(name)
	if type(name) ~= "string" or U.IsSecret(name) then return nil end
	return (name:gsub("%-.*$", "")):lower()
end
ns.Key = Key

-- "write", "written", "answered" (where a conversation with that leader stands, this session).
function ns.Talk(name)
	local key = Key(name)
	if key and answered[key] then return "answered" end
	if key and written[key] then return "written" end
	return "write"
end
function ns.Invited(name)
	local key = Key(name)
	return key ~= nil and invited[key] ~= nil and GetTime() - invited[key] < INVITE_TIME
end

-- The chat's line opened to them, the words ready: sent only by the player's own Enter.
function ns.Write(name, words)
	if type(name) ~= "string" or name == "" then return false end
	if not U.UsingPad() then return U.Whisper(name, words or "") end
	-- (a controller has no keyboard for the chat's line: the words asked for, then sent by its answer)
	W.Skin.AskText(L.WRITE_TO:format(name), words or "", function(text)
		local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
		if send and text and text ~= "" then Safe(send, text, "WHISPER", nil, name) end
	end, 255)
	return true
end

function ns.CanInvite()
	if not Clean(Safe(IsInGroup)) then return true end
	return Clean(Safe(UnitIsGroupLeader, "player")) == true or Clean(Safe(UnitIsGroupAssistant, "player")) == true
end

function ns.Invite(name)
	-- (an invitation still standing: a double click asks once)
	if type(name) ~= "string" or name == "" or not ns.CanInvite() or ns.Invited(name) then return false end
	local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or rawget(_G, "InviteUnit")
	if not invite then return false end
	calledAt = GetTime()
	local ok = pcall(invite, name)
	if ok then
		invited[Key(name)] = GetTime()
		C_Timer.After(INVITE_TIME, function() if ns.Changed then ns.Changed() end end)
	end
	if ns.Changed then ns.Changed() end
	return ok
end

-- The game refused something of ours: said once, the window says it too and points to the game's.
local function Refused()
	if not ns.refused then W.Print(L.REFUSED) end
	ns.refused = true
	searching, ours = false, nil
	if ns.Changed then ns.Changed() end
end

-- Events ---------------------------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
local LISTENED = { "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_FAILED", "LFG_LIST_SEARCH_RESULT_UPDATED",
	"LFG_LIST_ACTIVE_ENTRY_UPDATE", "LFG_LIST_AVAILABILITY_UPDATE", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
	"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP",
	"GROUP_ROSTER_UPDATE" }

-- Heard while the addon is on; let go when it is turned off.
function ns.Listen(on)
	U.Hear(events, LISTENED, on and true or false)
end

events:SetScript("OnEvent", function(_, event, ...)
	if event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then return ns.Received() end
	if event == "LFG_LIST_SEARCH_RESULT_UPDATED" then return ns.Updated((...)) end
	if event == "LFG_LIST_SEARCH_FAILED" then
		searching, ours = false, nil
		ns.failed = true
		if ns.Changed then ns.Changed() end
		return
	end
	if event == "CHAT_MSG_WHISPER_INFORM" or event == "CHAT_MSG_WHISPER" then
		local text, who = ...
		-- (a candidate: from the Chat module's own feed when it is there, which leaves out gold sellers; else from here)
		if event == "CHAT_MSG_WHISPER" and ns.OnWhisper and not ns.Fed() then ns.OnWhisper(Clean(text), Clean(who), Clean((select(12, ...)))) end
		local key = Key(Clean(who))
		if not key then return end
		if event == "CHAT_MSG_WHISPER_INFORM" then written[key] = true
		elseif written[key] then answered[key] = true end
		if ns.Changed then ns.Changed() end
		return
	end
	if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		local addon = ...
		if addon == ADDON and GetTime() - calledAt <= REFUSAL_WINDOW then Refused() end
		return
	end
	-- (a fight begins: the kit's secure buttons hide by themselves, nothing to do here)
	if (event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" or event == "GROUP_ROSTER_UPDATE") and ns.CandidatesCheck then ns.CandidatesCheck() end
	if ns.Changed then ns.Changed() end
end)

-- Every search of the game's own window counts too: never two within GAP seconds.
function ns.HookSearch()
	if ns.searchHooked or not Has("Search") then return end
	ns.searchHooked = true
	hooksecurefunc(C_LFGList, "Search", function(category, _, _, _, _, _, ids)
		lastSearch = GetTime()
		category, ids = Clean(category), Clean(ids)
		local places
		if type(ids) == "table" and #ids > 0 then
			places = {}
			for _, id in ipairs(ids) do
				id = Clean(id)
				if type(id) == "number" then places[id] = true end
			end
		end
		asked = type(category) == "number" and { category = category, ids = places } or nil
	end)
end

-- Filters ----------------------------------------------------------------------------------------------------
-- The window's filters, kept for this character: for the groups "a place for my role", for the players alone the role they
-- look for, for both their classes and "near my level". A filter only ever hides what the game says plainly: someone whose
-- class, level or role the game hides (or leaves out) is never hidden. The window says how many are hidden.

ns.LEVEL_GAP = 5 -- levels around yours that are "near my level"
ns.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

-- The saved table (made whole: a missing part is an empty one).
function ns.Filters()
	local db = ns.DB()
	local filters = type(db.filters) == "table" and db.filters or {}
	db.filters = filters
	filters.roles = type(filters.roles) == "table" and filters.roles or {}
	filters.classes = type(filters.classes) == "table" and filters.classes or {}
	return filters
end

-- How many filters are on (a role or a class ticked or more counts for one).
function ns.FilterCount()
	local filters = ns.Filters()
	local count = (filters.room and 1 or 0) + (filters.level and 1 or 0)
	if next(filters.roles) then count = count + 1 end
	if next(filters.classes) then count = count + 1 end
	return count
end

function ns.FilterClear()
	local filters = ns.Filters()
	filters.room, filters.level = nil, nil
	wipe(filters.roles)
	wipe(filters.classes)
end

-- Whether the filters hide a listing: kind "group", "solo" or "ad" (an ad of the chat: its class is the only thing known).
function ns.Hidden(entry, kind)
	local filters = ns.Filters()
	-- A group with no free place for your role (the places the game does not say: kept).
	if filters.room and kind == "group" then
		local free = entry.free and entry.free[ns.Role()]
		if free ~= nil and free <= 0 then return true end
	end
	-- A player alone who offers none of the roles ticked (no role said: kept).
	if kind == "solo" and entry.offers and next(filters.roles) then
		local said, wanted = false, false
		for _, role in ipairs(ns.ROLES) do
			if entry.offers[role] then
				said = true
				wanted = wanted or filters.roles[role] == true
			end
		end
		if said and not wanted then return true end
	end
	if next(filters.classes) and entry.class and not filters.classes[entry.class] then return true end
	if filters.level and entry.level and math.abs(entry.level - ns.Level()) > ns.LEVEL_GAP then return true end
	return false
end

-- Chat, candidates, where -------------------------------------------------------------------------------------
-- What comes from the public chat and from whispers, kept in memory only (never written to the disk): the group ads of the
-- last minutes, the candidates who whisper you while your group is listed, and where a name is found by /who. All
-- of it is read through the Chat module (its recognition of ads, its quiet channels, its one /who): without it, only the
-- candidates (read here from your whispers) work. Nothing is sent, invited or searched without the player's click.

local AD_KEEP = 15 * 60 -- seconds an ad of the chat stays
local AD_MOST = 100 -- ads kept (the oldest go first)
local CANDIDATE_MOST = 50
local WHERE_KEEP = 5 * 60 -- seconds an answer of /who stays
local EXCERPT = 150

local function Chat() return rawget(_G, "WandererChat") end

-- A text of the chat: plain, cut at a whole letter.
local function Excerpt(text)
	text = U.PlainText(text)
	if #text > EXCERPT then text = text:sub(1, EXCERPT):gsub("[\192-\255][\128-\191]*$", "") .. "..." end
	return text
end


-- The Chat module's feed -----------------------------------------------------------------------------------------------

local attached = false

-- Whether the chat's feed gives the whispers (Chat there and on): else they are read here, from the game's event.
function ns.Fed()
	local chat = Chat()
	return attached and type(chat) == "table" and chat.Active ~= nil and chat.Active() and true or false
end

-- Whether the ads are wanted and can be read.
function ns.AdsOn()
	local settings = ns.Settings()
	return settings ~= nil and settings.enabled and settings.ads and ns.Fed() or false
end

local ads = {} -- a player's key -> { key, name, class, text, at, dungeons = { { name } } }

local function PruneAds()
	local now, count, oldest = GetTime(), 0, nil
	for key, ad in pairs(ads) do
		if now - ad.at > AD_KEEP then
			ads[key] = nil
		else
			count = count + 1
			if not oldest or ad.at < ads[oldest].at then oldest = key end
		end
	end
	if count > AD_MOST and oldest then ads[oldest] = nil end
end

local function OnAd(line)
	if line.me or not ns.AdsOn() then return end
	local read = Chat().ReadAd(line.text)
	local key = ns.Key(line.sender or line.who)
	if not (read and key) then return end
	-- (one a player: the latest)
	ads[key] = { key = key, name = line.who or line.sender, class = U.ClassOfGuid(line.guid), text = Excerpt(line.text), at = GetTime(),
		dungeons = read.dungeons }
	PruneAds()
	if ns.Changed then ns.Changed() end
end

-- The listening begins once the Chat module's table is there (it is made when the game has logged in, after the addons).
function ns.AdsAttach()
	local chat = Chat()
	if attached or type(chat) ~= "table" or not (chat.Heard and chat.ReadAd and chat.Active) then return attached end
	attached = true
	chat.Heard(function(line)
		if not ns.FinderOn() then return end
		if line.kind == "channel" then OnAd(line)
		elseif line.kind == "whisper" then ns.OnWhisper(line.text, line.sender, line.guid) end
	end)
	return true
end

function ns.AdsChanged()
	if not ns.AdsOn() then wipe(ads) end
	if ns.Changed then ns.Changed() end
end

-- The place's name in an ad's (both folded: "Les Mortemines" and "Deadmines", the same words either way).
local function Same(place, said)
	place, said = U.Fold(place), U.Fold(said or "")
	if place == "" or said == "" then return false end
	if place == said then return true end
	return (#said >= 5 and place:find(said, 1, true) ~= nil) or (#place >= 5 and said:find(place, 1, true) ~= nil)
end

-- The newest first (two of the same moment by their key, always in the same order).
local function Newest(a, b)
	if a.at ~= b.at then return a.at > b.at end
	return a.key < b.key
end

-- The ads of a place (an activity), the newest first.
function ns.AdsFor(activity)
	local list = {}
	if not (activity and ns.AdsOn()) then return list end
	PruneAds()
	for _, ad in pairs(ads) do
		for _, dungeon in ipairs(ad.dungeons or {}) do
			if Same(activity.name, dungeon.name) then
				list[#list + 1] = ad
				break
			end
		end
	end
	table.sort(list, Newest)
	return list
end

-- "just now", "3 min ago" for a moment of GetTime().
function ns.Since(at)
	local seconds = math.max(0, GetTime() - at)
	return seconds < 60 and L.AGE_NOW or U.AgoWords(seconds)
end

-- Your candidates -------------------------------------------------------------------------------------------------------
-- The whispers of players out of your group while your listing is up (you lead, or you are alone): name, class,
-- the role they say or their class has only one, their words. No sound, no window opened.

local candidates, dismissed = {}, {} -- a player's key -> { key, name, class, role, text, at } (dismissed: key -> true)

-- (the words that say a role, in capitals; a text that says two roles says none)
local ROLE_WORDS = {
	TANK = { "TANK", "MT", "TANKING", "TANKEN" },
	HEALER = { "HEAL", "HEALS", "HEALER", "HEALING", "SOIN", "SOINS", "SOIGNEUR", "HEILER", "HEILEN", "SANADOR", "CURA", "CURANDEIRO",
		"GUARIGIONE", "ХИЛ", "ХИЛЛЕР", "ЛЕКАРЬ" },
	DAMAGER = { "DPS", "DD", "DMG", "DAMAGE", "DEGATS", "DÉGÂTS", "SCHADEN", "DAÑO", "DANO", "DANNI", "ДПС", "ДД" },
}
-- (a class that has one role only)
local ONLY_ROLE = { ROGUE = "DAMAGER", MAGE = "DAMAGER", WARLOCK = "DAMAGER", HUNTER = "DAMAGER" }

function ns.SaidRole(text, class)
	if type(text) == "string" and not U.IsSecret(text) then
		local words = " " .. U.Upper(text):gsub("[%p%c]", " "):gsub("%s+", " ") .. " "
		local found, count = nil, 0
		for role, list in pairs(ROLE_WORDS) do
			for _, word in ipairs(list) do
				if words:find(" " .. word .. " ", 1, true) then
					found, count = role, count + 1
					break
				end
			end
		end
		if count == 1 then return found end
		if count > 1 then return nil end
	end
	return class and ONLY_ROLE[class] or nil
end

-- Whether a group is listed by you (alone, or leading it), and its listing.
function ns.Recruiting()
	local mine = ns.MyListing()
	if not mine then return false end
	if Clean(Safe(IsInGroup)) and not Clean(Safe(UnitIsGroupLeader, "player")) then return false end
	return true, mine
end

-- No place left: the group is as big as the largest place listed (5 when the game does not say).
local function Complete(mine)
	local size = 0
	for id in pairs(mine.ids or {}) do
		local activity = ns.Activity(id)
		if activity and activity.size > size then size = activity.size end
	end
	if size <= 0 then size = 5 end
	return (tonumber(Clean(Safe(GetNumGroupMembers))) or 0) >= size
end

-- The list given up (turned off, listing gone, group complete) or those who joined gone from it; true when something changed.
function ns.CandidatesCheck()
	if not next(candidates) and not next(dismissed) then return false end
	local recruiting, mine = false, nil
	if ns.FinderOn() then recruiting, mine = ns.Recruiting() end
	local changed = false
	if not recruiting or Complete(mine) then
		changed = next(candidates) ~= nil
		wipe(candidates)
		wipe(dismissed)
	else
		for key, candidate in pairs(candidates) do
			if U.InGroup(candidate.name) then
				candidates[key] = nil
				changed = true
			end
		end
	end
	if changed and ns.RefreshGameButton then ns.RefreshGameButton() end
	return changed
end

-- A whisper heard (text, sender, guid: each already clean, or nil when the game hides it).
function ns.OnWhisper(text, sender, guid)
	if type(text) ~= "string" or type(sender) ~= "string" or sender == "" then return end
	local key = ns.Key(sender)
	if not key or dismissed[key] then return end
	if not candidates[key] then
		-- (only while the listing is up and the group has room, from outside the group: a list of the sort is never started otherwise)
		local recruiting, mine = ns.Recruiting()
		if not recruiting or Complete(mine) or U.InGroup(sender) then return end
		local count = 0
		for _ in pairs(candidates) do count = count + 1 end
		if count >= CANDIDATE_MOST then return end
	end
	local class = U.ClassOfGuid(guid) or (candidates[key] and candidates[key].class)
	local old = candidates[key]
	candidates[key] = { key = key, name = old and old.name or sender, class = class, text = Excerpt(text), at = GetTime(),
		role = ns.SaidRole(text, class) or (old and old.role) }
	if ns.RefreshGameButton then ns.RefreshGameButton() end
	if ns.Changed then ns.Changed() end
end

-- The candidates, the newest first.
function ns.Candidates()
	ns.CandidatesCheck()
	local list = {}
	for _, candidate in pairs(candidates) do list[#list + 1] = candidate end
	table.sort(list, Newest)
	return list
end

function ns.CandidateCount()
	local count = 0
	for _ in pairs(ns.Candidates()) do count = count + 1 end
	return count
end

function ns.Dismiss(key)
	candidates[key] = nil
	dismissed[key] = true
	if ns.RefreshGameButton then ns.RefreshGameButton() end
	if ns.Changed then ns.Changed() end
end

-- Where is it? -----------------------------------------------------------------------------------------------------------
-- A /who on one name, asked by the player's click only, through the Chat module's piece (the game's delay, the game's own list
-- of friends left closed). The answer is kept 5 minutes: { at, zone, level, class } or { at, miss = true, silent }.

local located = {} -- a name's key -> the answer
local asking -- the key being asked

function ns.CanLocate()
	local chat = Chat()
	return type(chat) == "table" and chat.Who ~= nil and chat.Active ~= nil and chat.Active() and true or false
end

function ns.Located(name)
	local key = ns.Key(name)
	local found = key and located[key]
	if found and GetTime() - found.at > WHERE_KEEP then
		located[key], found = nil, nil
	end
	return found, key ~= nil and key == asking
end

-- True when the question went out.
function ns.Locate(name)
	local key = ns.Key(name)
	local chat = Chat()
	if not (key and ns.CanLocate()) or asking then return false end
	asking = key
	local done = function(entry, dropped, silent)
		if asking == key then asking = nil end
		-- (another question took its place: nothing learned; the game silent: said as such, never as "not online")
		if entry then located[key] = { at = GetTime(), zone = entry.zone, level = entry.level, class = entry.class }
		elseif not dropped then located[key] = { at = GetTime(), miss = true, silent = silent } end
		if ns.Changed then ns.Changed() end
	end
	if not chat.Who(name, done) then
		asking = nil
		return false
	end
	if ns.Changed then ns.Changed() end
	return true
end

-- Whether a question is out now (the others wait: one /who at a time).
function ns.Locating() return asking ~= nil end

-- The answer told in a few words ("Stormwind, level 24"), or why not (nil: nothing asked or kept).
-- short: without the level (said beside it already).
function ns.WhereWords(name, short)
	local found, now = ns.Located(name)
	if now then return L.WHERE_LOOKING end
	if not found then return nil end
	if found.miss then return found.silent and L.WHERE_SILENT or L.WHERE_NONE end
	local words = found.zone and found.zone ~= "" and found.zone or L.UNKNOWN_PLACE
	if found.level and not short then words = words .. ", " .. L.LEVEL_SHORT:format(tostring(found.level)) end
	return words
end

-- A class the game gave only in the answer (a name's class when the listing hid it).
function ns.LocatedClass(name)
	local found = ns.Located(name)
	return found and found.class or nil
end

-- Listening begins when the world is there (the Chat module's table is made at login).
local entering = CreateFrame("Frame")
entering:RegisterEvent("PLAYER_ENTERING_WORLD")
entering:SetScript("OnEvent", function() ns.AdsAttach() end)
