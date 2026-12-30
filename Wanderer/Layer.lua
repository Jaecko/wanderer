local _, ns = ...
local L = ns.L

-- Changing layer (option, on): a small button on the line of the time and the coordinates under the minimap (without
-- Wanderer's band there: a round disc on the map's edge). Wanderer speaks the language of the layer networks already
-- played on WoW Forever, so that their hosts answer you and you answer them:
-- * Layer-Swap (the largest): on the click, a quiet /who of your zone (the game allows it only inside a click), then
--   each player found gets an invisible request (an addon whisper, "inv layer <LS 1446 not 123456-0 r3>"), eight a
--   second; its hosts answer ("heard ...") and invite you;
-- * AutoLayer: when nobody answered, a click on the notice writes its line in the chat for your Enter (the game keeps
--   addons out of public channels).
-- Only an invitation from another layer is accepted for you (the game tells it with the invitation); one from your
-- own layer is declined. In the host's group, the move is seen when the game moves you or when the leader no longer
-- stands on another layer; the group is left three seconds after. A click while searching asks more players (another
-- /who). Hosting (Social page, off until asked): alone, out of a fight and of an instance, on the ground, Wanderer
-- answers both networks' requests of your zone and invites (at most 6 every 10 minutes, a player once in 5 minutes),
-- and lets the guest go after a minute. Since November 2026 the game lets no addon read a layer's number: layers are
-- told apart by a random word, renewed at each move.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local PREFIXES = { "LayerSwap", "LFSw" } -- Layer-Swap's requests and answers (and the addons that share its words)
local THEIR_CHANNEL = "layer" -- AutoLayer's
local BURST, BURST_GAP = 8, 1 -- requests whispered at once, seconds between two bursts
local MOST = 49 -- players asked from one /who
local WHO_WAIT, WHO_GAP = 5, 2.5 -- seconds waiting for a /who, between two
local WAIT_AFTER = 15 -- seconds after the last request before saying that nobody answered
local WAIT_MOST = 90 -- seconds of searching at most
local JOIN_WAIT = 10 -- seconds for the group to take you after accepting
local SETTLE, LEADER_WAIT, LEAVE_AFTER = 2, 15, 1 -- in the host's group: first look, last look, leaving after the move (the new layer taken)
local STAY = 60 -- host: seconds a guest may stay in your group
local NOW_WAIT = 60 -- seconds the game's offer to move waits for your click
local INVITE_GAP, INVITE_MAX, INVITE_SPAN, SAME_AGAIN, HEARD_AGAIN = 2, 6, 600, 300, 10
local HOUR = 3600
local ANGLE, OUT = 315, 4 -- the round button (no band): degrees from the right, counterclockwise; units outside the edge
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a white disc: the button's round backing, like the day and night's
local REST, NEAR = 0.9, 1

-- The parts of the world, as AutoLayer names them (a request from another part is not for us).
local SEGMENTS = { [947] = "AZ", [1945] = "OL" }
local SEGMENT_OVERRIDES = { [908] = "AZ", [1941] = "OL", [1942] = "OL", [1943] = "OL", [1947] = "OL", [1950] = "OL",
	[1954] = "OL", [1957] = "OL", [2521] = "ZI", [2524] = "DI", [2665] = "ZI" }
local ZONE_OVERRIDES = { [2521] = 2521, [2524] = 2524, [2665] = 2521 }
-- Lines that speak of layers without asking for an invitation (AutoLayer leaves them too).
local NOT_ASKING = { "wts", "wtb", "lfm", "lfg", "ashen", "auto inv", "autoinv", "pst for", "guild", "raid", "enchant",
	"player", "what layer", "which layer", "worldbuffs" }

local hop -- the change asked now: { id, state ("ask", "joining", "joined", "now"), asked, queue, round, host }
local serial = 0
local moves = {} -- { at, zone } of the changes made (this session)
local lastMove -- when the game moved you last
local token, epoch = nil, 0 -- this layer's random word ("123456-3"): renewed at each move
-- The players found on your own layer (their invitation said so), and their layers' words: never asked again, and
-- named in each request so that their hosts pass you by, until the game moves you.
local here = { names = {}, ids = {}, said = {}, hidden = {} } -- said: name -> the layer's word its answer gave
-- id: the networks' word for your layer (a host's answer before it took you there, or a player found on it), shared by
-- all their players on it.
local NOTS = 6 -- the most layers named in a request (a whisper holds 255 letters)
-- Across the requests of this session: the layers left lately (never gone back to for a while), and each player's last
-- answer, so that nobody is asked again and again for nothing.
local LEFT_FOR, LEFT_MOST = 1800, 4 -- seconds a layer left stays avoided; how many are kept
local NOT_HOST_FOR, BUSY_FOR, QUIET_FOR, KNOWN_FOR = 1800, 180, 900, 1800 -- answered "o"; "p"; asked without a word; forgotten
local left = {} -- { { id, at } }, the newest first
local known = {} -- short name -> { at, flag ("h", "s", "o", "p"), layer }: their last answer
local lastAsked = {} -- short name -> when they were last asked
local selves = {} -- the names the game gives you in a /who (Forever adds your family name): never asked
local hosting = { times = {}, asked = {}, heard = {}, last = -math.huge } -- the invitations given as a host
local guest -- { name, at }: the player in your group to change layer
local lastWho = -math.huge
local joins = 0 -- groups joined since the game started (the one taken for a change is the one left after it)
local button

-- What the search did, step by step, kept in the saved data (WandererDB.layerTrace, the last 150 lines) to be read
-- outside the game when a change fails.
local Trace = U.TraceTo("layerTrace")

local NIGHT = ns.Skin.Tint({ 0.04, 0.04, 0.06 }, { 0.027, 0.098, 0.106 }) -- (the ground: the style's own)

local function On() return ns.db and ns.db.enabled and ns.db.world.layer and true or false end
local function Hosting() return ns.db and ns.db.enabled and ns.db.social.layerHost and true or false end
local Short = U.ShortName
local function Me() return Short(Safe(UnitName, "player")) end

-- Your own random word for your layer (said in your answers as a host).
local function MyToken()
	if not token then token = math.random(100000, 999999) end
	return token .. "-" .. (epoch % 100)
end
-- Your layer as you say it: the networks' word once known, else your own.
local function LayerId() return here.id or MyToken() end
-- A word never said to anyone, at the end of each request: a request naming it is your own, come back to you.
local secret
local function Secret()
	if not secret then secret = math.random(100000, 999999) .. "-" .. math.random(1000000, 9999999) end
	return secret
end

local function Prune()
	local now = GetTime()
	for name, at in pairs(lastAsked) do if now - at > KNOWN_FOR then lastAsked[name] = nil end end
	for name, one in pairs(known) do if now - one.at > KNOWN_FOR then known[name] = nil end end
	for index = #left, 1, -1 do if now - left[index].at > LEFT_FOR then table.remove(left, index) end end
end
local function LeftLately(id)
	if not id then return false end
	for _, one in ipairs(left) do if one.id == id then return true end end
	return false
end
-- Why a player is not worth asking now (nil: worth it): you, on your layer, on a layer left lately, not hosting, or
-- busy a moment ago.
local function Skip(short)
	if selves[short] then return "you" end
	if here.names[short] then return "here" end
	local one, now = known[short], GetTime()
	if not one then return nil end
	if one.layer and (here.ids[one.layer] or LeftLately(one.layer)) then return "layer" end
	if one.flag == "o" and now - one.at < NOT_HOST_FOR then return "not hosting" end
	if one.flag == "p" and now - one.at < BUSY_FOR then return "busy" end
	return nil
end

-- Where you stand ------------------------------------------------------------------------------------------------

-- The zone's map (a small place inside a zone: its zone), or nil.
local function Zone()
	local map = C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	if not map then return nil end
	if ZONE_OVERRIDES[map] then return ZONE_OVERRIDES[map] end
	for _ = 1, 8 do
		local info = Safe(C_Map.GetMapInfo, map)
		if type(info) ~= "table" then return nil end
		if info.mapType == 3 then return map end
		if info.mapType ~= 5 and info.mapType ~= 4 and info.mapType ~= 6 then return nil end
		map = Clean(info.parentMapID)
		if not map or map == 0 then return nil end
	end
	return nil
end

local function ZoneName(map)
	local info = map and C_Map and Safe(C_Map.GetMapInfo, map)
	return type(info) == "table" and Clean(info.name) or nil
end

-- The part of the world (Azeroth, Outland...), from the map upward.
local function Segment()
	local map = C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	for _ = 1, 32 do
		if not map or map == 0 then return nil end
		if SEGMENT_OVERRIDES[map] then return SEGMENT_OVERRIDES[map] end
		if SEGMENTS[map] then return SEGMENTS[map] end
		local info = Safe(C_Map.GetMapInfo, map)
		map = type(info) == "table" and Clean(info.parentMapID) or nil
	end
	return nil
end

-- A map's number in four letters, AutoLayer's way (A is nought, the first letter weighs most): 1446 -> "ACDQ".
local function Code(map)
	map = tonumber(map)
	if not map or map < 1 or map > 26 ^ 4 - 1 then return nil end
	local letters = {}
	for index = 4, 1, -1 do
		letters[index] = string.char(65 + map % 26)
		map = math.floor(map / 26)
	end
	return table.concat(letters)
end

-- AutoLayer's request, any layer: "<AZ> <ALZACDQ> inv layer ".
local function TheirLine()
	local segment, code = Segment(), Code(Zone())
	local line = segment and ("<" .. segment .. "> ") or ""
	if segment and code then line = line .. "<ALZ" .. code .. "> " end
	return line .. "inv layer "
end

-- An AutoLayer request read in a channel: its part of the world (false: none said) and its zone; nil: not one.
local function ReadAsk(text)
	text = Clean(text)
	if type(text) ~= "string" or text:sub(1, 5) == "[NWB]" then return nil end
	local rest = text
	local zone = rest:match("^<ALZ(%u%u%u%u)> ?")
	if zone then rest = rest:gsub("^<ALZ%u%u%u%u> ?", "", 1) end
	local segment = rest:match("^<(%w+)> ")
	if segment then rest = rest:sub(#segment + 4) end
	if not zone then
		zone = rest:match("^<ALZ(%u%u%u%u)> ?")
		if zone then rest = rest:gsub("^<ALZ%u%u%u%u> ?", "", 1) end
	end
	local low = rest:lower()
	-- (a layer asked by its number: nobody can tell layers apart any more)
	if low:find("%d") or not low:find("inv", 1, true) or not low:find("%f[%w]layer%f[%W]") then return nil end
	for _, words in ipairs(NOT_ASKING) do
		if low:find(words, 1, true) then return nil end
	end
	return segment or false, zone
end

-- Layer-Swap's request: "inv layer <LS 1446 not 123456-0 r3 ...>" -> zone number, the layer it leaves (or nil).
local function ReadSwap(text)
	text = Clean(text)
	if type(text) ~= "string" or not text:lower():find("^inv layer") then return nil end
	local tag = text:match("<LS ([^>]*)>")
	local zone = tag and tonumber(tag:match("^(%d+)"))
	if not zone then return nil end
	local nots = {}
	for id in tag:gmatch("not%s+(%S+)") do nots[#nots + 1] = id end
	return zone, nots
end

-- Sending --------------------------------------------------------------------------------------------------------

local function SendAddon(prefix, text, kind, target)
	if C_ChatInfo and C_ChatInfo.SendAddonMessage then Safe(C_ChatInfo.SendAddonMessage, prefix, text, kind, target) end
end

local function ChannelId(name)
	local id = Clean(Safe(GetChannelName, name))
	return type(id) == "number" and id > 0 and id or nil
end

-- Out of every chat window: never a line of it on the screen.
local function Hide(name)
	for index = 1, (NUM_CHAT_WINDOWS or 10) do
		local frame = _G["ChatFrame" .. index]
		if frame and frame.RemoveChannel then Safe(frame.RemoveChannel, frame, name)
		elseif frame and ChatFrame_RemoveChannel then Safe(ChatFrame_RemoveChannel, frame, name) end
	end
end

-- The channel is left again once Wanderer has no more use for it, only when Wanderer joined it (never yours, or
-- AutoLayer's own).
local ASK_STAY = 120 -- seconds the channel is kept after the line written there for you to send
local joinedTheirs, askedTheirs = false, -math.huge

local function LeaveTheirs()
	if not joinedTheirs or GetTime() - askedTheirs < ASK_STAY then return end
	joinedTheirs = false
	Safe(_G.LeaveChannelByName, THEIR_CHANNEL)
end

local function JoinTheirs()
	if ChannelId(THEIR_CHANNEL) then return end
	joinedTheirs = true
	if JoinTemporaryChannel then Safe(JoinTemporaryChannel, THEIR_CHANNEL) elseif JoinChannelByName then Safe(JoinChannelByName, THEIR_CHANNEL) end
	C_Timer.After(1, function() Hide(THEIR_CHANNEL) end)
end

-- The button ------------------------------------------------------------------------------------------------------

local Place

local function Notice(text, tone, lines)
	ns.Toast(L.LAYER_TITLE, text, { kind = "layer", tone = tone, latest = true, lines = lines })
end

local function ChangedAgo() return L.LAYER_CHANGED_AGO:format(U.Ago(GetTime() - lastMove)) end

local function MovesThisHour()
	local count, now, zone = 0, GetTime(), Zone()
	for _, move in ipairs(moves) do
		if now - move.at < HOUR and move.zone == zone then count = count + 1 end
	end
	return count
end

local function Draw()
	if not button then return end
	button:SetShown(On())
	button.role = hop and (hop.state == "now" and "good" or "gold") or nil
	button:Tint(button.role or "label")
	if not hop then button.glyph:SetRotation(0) end
end

function Place()
	if not (button and Minimap and Minimap:GetWidth()) then return end
	-- Wanderer's band under the map (MinimapLook.lua): on its line, right after the time and the coordinates, in their size.
	local band = _G.WandererMinimapInfo
	if band and band:IsShown() and band.line then
		if button:GetParent() ~= band then button:SetParent(band) end
		button:SetSize(16, 16)
		button.glyph:SetSize(11, 11)
		button.ring:Hide()
		button.disc:Hide()
		button:ClearAllPoints()
		button:SetPoint("LEFT", band.line, "CENTER", (band.line:GetStringWidth() or 0) / 2 + 3, 0)
		return
	end
	if button:GetParent() ~= Minimap then button:SetParent(Minimap) end
	button:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
	button:SetSize(24, 24)
	button.glyph:SetSize(13, 13)
	button.ring:Show()
	button.disc:Show()
	local angle = math.rad(ANGLE)
	local square = U.MinimapShape() == "SQUARE"
	local reach = square and 1 / math.max(math.abs(math.cos(angle)), math.abs(math.sin(angle))) or 1
	-- (on the map's edge, as the day and night: never inside, where it would read as a mark of the map)
	local radius = Minimap:GetWidth() / 2 * reach + OUT
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function Tip(self)
	local C = ns.Skin.SCREEN_COLORS
	local lines = { L.LAYER_TITLE }
	local function Add(text, role) lines[#lines + 1] = { text, C[role][1], C[role][2], C[role][3] } end
	if not hop then Add(L.LAYER_TIP_CLICK, "soft")
	elseif hop.state == "now" then Add(L.LAYER_TIP_NOW, "good")
	elseif hop.state == "joined" or hop.state == "joining" then Add(L.LAYER_TIP_JOINED:format(hop.host or "?"), "soft")
	else
		Add(L.LAYER_TIP_ASKING, "soft")
		if hop.asked > 0 then Add(L.LAYER_TIP_ASKED:format(hop.asked), "muted") end
		Add(L.LAYER_TIP_MORE, "muted")
	end
	if hop then Add(L.LAYER_TIP_CANCEL, "muted") end
	local count = MovesThisHour()
	if count > 0 then Add(L.LAYER_TIP_MOVES:format(count), "muted") end
	-- (when you changed last: here, and on the band's own tooltip, MinimapLook.lua)
	if lastMove then Add(ChangedAgo(), "muted") end
	ns.Skin.ShowTip(self, lines, "ANCHOR_LEFT")
end

local function Tick(self, elapsed)
	-- (the band's words change length with the time and the place: the button follows them)
	self.since = (self.since or 0) + elapsed
	if self.since > 0.5 then
		self.since = 0
		Place()
	end
	if not hop or hop.state == "now" then return end
	self.turn = ((self.turn or 0) - elapsed * 4) % (math.pi * 2)
	self.glyph:SetRotation(self.turn)
end

-- The /who, quietly -----------------------------------------------------------------------------------------------

-- While Wanderer's /who runs, its answer goes to no window and no chat line (put back after).
local whoQuiet
local function WhoQuiet(on)
	if on == (whoQuiet ~= nil) then return end
	if on then
		whoQuiet = {}
		if C_FriendList and C_FriendList.SetWhoToUi then Safe(C_FriendList.SetWhoToUi, true) end
		for _, frame in ipairs({ _G.FriendsFrame, _G.LFGWhoListFrame }) do
			if frame and frame.IsEventRegistered and frame:IsEventRegistered("WHO_LIST_UPDATE") and not frame:IsShown() then
				frame:UnregisterEvent("WHO_LIST_UPDATE")
				whoQuiet[#whoQuiet + 1] = frame
			end
		end
	else
		for _, frame in ipairs(whoQuiet) do frame:RegisterEvent("WHO_LIST_UPDATE") end
		whoQuiet = nil
		if C_FriendList and C_FriendList.SetWhoToUi then Safe(C_FriendList.SetWhoToUi, false) end
	end
end

-- The classes asked in a round: the first round all of them; then all but one, to see past the game's fifty names.
local function WhoFilter(round, zone)
	local filter = { raceIDs = {}, uiMapIDs = { zone } }
	local classes = {}
	if round > 0 then
		local all = C_SpecializationInfo and C_SpecializationInfo.GetAllClassIDs and Safe(C_SpecializationInfo.GetAllClassIDs)
		local keep = type(all) == "table" and all[(round - 1) % #all + 1]
		for _, id in ipairs(type(all) == "table" and all or {}) do
			if id ~= keep then classes[#classes + 1] = id end
		end
	end
	filter.classIDs = classes
	return filter
end

-- Inside the click only (the game refuses a /who otherwise).
local function SendWho()
	if not hop or GetTime() - lastWho < WHO_GAP then return false end
	local zone = Zone()
	local name = ZoneName(zone)
	if not (zone and name and C_FriendList and C_FriendList.SendWho) then return false end
	lastWho = GetTime()
	hop.whoAt, hop.whoWaiting = lastWho, true
	WhoQuiet(true)
	local tag = type(WHO_TAG_ZONE) == "string" and WHO_TAG_ZONE or "z-"
	local origin = Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social
	local sent = pcall(C_FriendList.SendWho, tag .. '"' .. name .. '"', origin, WhoFilter(hop.round, zone))
	Trace("who %s%q round %d zone %s: %s", tag, name, hop.round, tostring(zone), sent and "sent" or "refused")
	hop.round = hop.round + 1
	local id, at = hop.id, lastWho
	C_Timer.After(WHO_WAIT, function()
		-- (this /who only: a second one asked meanwhile is still awaited)
		if hop and hop.id == id and hop.whoAt == at then
			hop.whoWaiting = nil
			WhoQuiet(false)
		end
	end)
	return true
end

-- The change asked --------------------------------------------------------------------------------------------------

local LeaderUnit

local function Leave()
	if not Clean(Safe(IsInGroup)) then return Trace("leave: not in a group") end
	local leave = C_PartyInfo and C_PartyInfo.LeaveParty or LeaveParty
	if not leave then return Trace("leave: the game offers no way out") end
	local ok, problem = pcall(leave)
	Trace("leave asked: %s", ok and "taken" or ("refused, " .. tostring(problem)))
	-- (checked a second later: the game says whether you are out)
	C_Timer.After(1, function()
		Trace("a second after leaving: %s", Clean(Safe(IsInGroup)) and "STILL IN THE GROUP" or "out of the group")
	end)
end

-- After a change made thanks to another player: hosting offered once (off until asked).
local function Offer()
	local social = ns.db and ns.db.social
	if not social or social.layerHost or social.layerHostAsked or InCombatLockdown() then return end
	-- (never in the place of a question you are about to answer: offered another time)
	if ns.Skin.Asking() then return end
	-- (in every profile of this character, its places' too, as the settings do)
	ns.ChangeEverywhere(function() ns.db.social.layerHostAsked = true end)
	ns.Skin.Ask(L.LAYER_HOST_OFFER, function()
		ns.ChangeEverywhere(function() ns.db.social.layerHost = true end)
		ns.RefreshLayer()
	end)
end

-- AutoLayer's players, asked in their words: the line written in the chat for the player's Enter.
local function AskTheirs()
	askedTheirs = GetTime()
	JoinTheirs()
	C_Timer.After(ASK_STAY + 1, function() ns.RefreshLayer() end)
	local id = ChannelId(THEIR_CHANNEL)
	if id and ChatFrame_OpenChat then
		Safe(ChatFrame_OpenChat, "/" .. id .. " " .. TheirLine())
		return
	end
	-- (the channel a moment after joining it)
	C_Timer.After(1, function()
		local later = ChannelId(THEIR_CHANNEL)
		if later and ChatFrame_OpenChat then Safe(ChatFrame_OpenChat, "/" .. later .. " " .. TheirLine()) end
	end)
end

-- The host's group only, left (never another group joined since: a friend's, a dungeon's).
-- (the host found among the group, however big it grew and whoever leads it: other players changing layer join it too)
local function LeaveHost(host, joined)
	if not Clean(Safe(IsInGroup)) then return Trace("group already left") end
	-- (still the group joined for the change, no other since, and not yours to lead: left)
	if joined and joined == joins and not Clean(Safe(UnitIsGroupLeader, "player")) then
		Trace("leaving the group joined for the change (%s's)", tostring(host))
		return Leave()
	end
	if host and (U.InGroup(host) or U.InGroup(Short(host))) then
		Trace("leaving %s's group", host)
		return Leave()
	end
	Trace("%s not in your group any more: the group is yours, kept", tostring(host))
end

local function Finish(how)
	Trace("end: %s", tostring(how or "stopped"))
	local host, same, joined = hop and hop.host, hop and hop.same or 0, hop and hop.joined
	hop = nil
	WhoQuiet(false)
	Draw()
	if how == "moved" then
		Notice(L.LAYER_DONE, "good")
		C_Timer.After(LEAVE_AFTER, function() LeaveHost(host, joined) end)
		C_Timer.After(LEAVE_AFTER + 2, Offer)
	elseif how == "nobody" then
		-- (hosts found, all on your own layer: maybe the only one here)
		Notice(same > 0 and L.LAYER_ALL_SAME:format(same) or L.LAYER_NOBODY, "warn", { { text = L.LAYER_ASK_AUTOLAYER, onClick = AskTheirs } })
	end
end

-- The requests, eight a second, to the players found.
local function Whisper()
	-- (one chain of bursts at a time: never more than eight a second)
	if not hop or hop.state ~= "ask" or hop.pumping then return end
	local zone = Zone()
	-- (your own word, your layer's, then the layers left lately: their hosts pass you by)
	local nots, named = { "not " .. LayerId() }, { [LayerId()] = true }
	local function Not(id)
		if id and #nots < NOTS and not named[id] then nots[#nots + 1], named[id] = "not " .. id, true end
	end
	Not(MyToken())
	for id in pairs(here.ids) do Not(id) end
	for _, one in ipairs(left) do Not(one.id) end
	nots[#nots + 1] = "not " .. Secret()
	local request = zone and ("inv layer <LS " .. zone .. " " .. table.concat(nots, " ") .. " r3>")
	local sent = 0
	while request and sent < BURST and hop.queue[1] do
		local name = table.remove(hop.queue, 1)
		if Short(name) then lastAsked[Short(name)] = GetTime() end
		local result = C_ChatInfo and C_ChatInfo.SendAddonMessage
			and select(2, pcall(C_ChatInfo.SendAddonMessage, PREFIXES[1], request, "WHISPER", name))
		if sent == 0 then Trace("whisper %s (%s): %s", name, request, tostring(result)) end
		hop.asked, sent = hop.asked + 1, sent + 1
	end
	if sent > 0 then Trace("burst of %d, %d asked, %d waiting", sent, hop.asked, #hop.queue) end
	hop.lastSent = GetTime()
	local id = hop.id
	if hop.queue[1] then
		hop.pumping = true
		C_Timer.After(BURST_GAP, function()
			if hop and hop.id == id then
				hop.pumping = nil
				Whisper()
			end
		end)
	else
		C_Timer.After(WAIT_AFTER, function()
			if hop and hop.id == id and hop.state == "ask" and GetTime() - (hop.lastSent or 0) >= WAIT_AFTER - 0.1
				and GetTime() - (hop.whoAt or 0) >= WAIT_AFTER - 0.1 then
				Finish("nobody")
			end
		end)
	end
end

-- The /who's names: every player of the zone not asked yet (your zone first), fifty at most.
local function WhoAnswered()
	-- (our own /who only: another one, the player's or another addon's, is none of ours)
	if not (hop and hop.state == "ask" and hop.whoWaiting) then return end
	hop.whoWaiting = nil
	WhoQuiet(false)
	local count = C_FriendList and C_FriendList.GetNumWhoResults and Clean(Safe(C_FriendList.GetNumWhoResults)) or 0
	Trace("who answered: %s names", tostring(count))
	-- (first the hosts that answered lately from another layer, then those never asked, your zone first; those asked a
	-- moment ago without a word last, the longest ago first; none on your layer, on one left lately, or not hosting)
	local zoneName, me, now = ZoneName(Zone()), Me(), GetTime()
	local hosts, near, far, quiet, why = {}, {}, {}, {}, {}
	for index = 1, math.min(tonumber(count) or 0, 50) do
		local info = Safe(C_FriendList.GetWhoInfo, index)
		local name = type(info) == "table" and Clean(info.fullName)
		local short = Short(name)
		if short and short ~= me and not hop.seen[short] and not hop.passed[short] then
			local skip = Skip(short)
			if skip then
				hop.passed[short] = true
				why[skip] = (why[skip] or 0) + 1
			else
				hop.seen[short] = true
				local one, asked = known[short], lastAsked[short]
				if one and one.flag == "h" then hosts[#hosts + 1] = name
				elseif asked and now - asked < QUIET_FOR and not (one and one.at >= asked) then quiet[#quiet + 1] = name
				elseif Clean(info.area) == zoneName then near[#near + 1] = name
				else far[#far + 1] = name end
			end
		end
	end
	table.sort(quiet, function(a, b) return (lastAsked[Short(a)] or 0) < (lastAsked[Short(b)] or 0) end)
	for _, list in ipairs({ hosts, near, far, quiet }) do
		for _, name in ipairs(list) do
			if #hop.queue < MOST then hop.queue[#hop.queue + 1] = name end
		end
	end
	for skip, many in pairs(why) do Trace("%d not asked: %s", many, skip) end
	Trace("queue: %d hosts known, %d new, %d asked lately", #hosts, #near + #far, #quiet)
	Whisper()
end

local function Accept(name)
	if not hop or hop.state ~= "ask" then return end
	hop.state, hop.host, hop.joinedAt = "joining", name, nil
	Safe(AcceptGroup)
	-- (accepted: the game's question must not decline as it goes)
	local popup = StaticPopup_FindVisible and Safe(StaticPopup_FindVisible, "PARTY_INVITE")
	if popup then popup.inviteAccepted = true end
	if StaticPopup_Hide then Safe(StaticPopup_Hide, "PARTY_INVITE") end
	local id = hop.id
	C_Timer.After(JOIN_WAIT, function()
		if hop and hop.id == id and hop.state == "joining" then
			-- (never taken: back to searching)
			hop.state, hop.late, hop.lateAt, hop.host = "ask", hop.host, GetTime(), nil
			Draw()
			-- (the players still waiting to be asked; nobody left: the search ends in its own time)
			Whisper()
		end
	end)
	Draw()
end

-- The group's leader, as a unit.
function LeaderUnit()
	for index = 1, 4 do
		local unit = "party" .. index
		if Clean(Safe(UnitExists, unit)) and Clean(Safe(UnitIsGroupLeader, unit)) then return unit end
	end
	return nil
end

-- Whether the leader stands on another layer (the game says it as a phase reason).
local function LeaderElsewhere()
	local unit = LeaderUnit()
	local sharding = Enum and Enum.PhaseReason and Enum.PhaseReason.Sharding
	if not (unit and sharding and UnitPhaseReason) then return nil end
	-- (no phase reason: the same layer; kept secret, or the leader gone: not known, never taken for a move)
	local raw = Safe(UnitPhaseReason, unit)
	if raw ~= nil and Clean(raw) == nil then return nil end
	if UnitIsConnected and not Clean(Safe(UnitIsConnected, unit)) then return nil end
	return raw == sharding
end

-- In the host's group: moved (the game says so, or the leader is no longer elsewhere), or the search goes on.
local function Watch(id)
	if not (hop and hop.id == id and (hop.state == "joined" or hop.state == "now")) then return end
	local since = GetTime() - (hop.joinedAt or GetTime())
	if since >= SETTLE and not Clean(Safe(IsInGroup)) then
		-- (the host's group gone before any move: the others are asked on)
		hop.state, hop.host = "ask", nil
		Draw()
		return Whisper()
	end
	if hop.state == "now" and GetTime() - (hop.nowAt or GetTime()) >= NOW_WAIT then
		-- (the move offered and never taken)
		Leave()
		return Finish()
	end
	local elsewhere = LeaderElsewhere()
	if hop.lastElsewhere ~= elsewhere then
		hop.lastElsewhere = elsewhere
		Trace("leader on another layer: %s", tostring(elsewhere))
	end
	if since >= SETTLE and elsewhere == false then return Finish("moved") end
	if since >= LEADER_WAIT and hop.state ~= "now" then
		-- (still apart: this host could not take you; the others are asked on)
		Leave()
		hop.state, hop.host = "ask", nil
		Draw()
		return Whisper()
	end
	C_Timer.After(1, function() Watch(id) end)
end

local function Blocked()
	return InCombatLockdown() or Clean(Safe(UnitIsDeadOrGhost, "player")) or Clean(Safe(UnitOnTaxi, "player"))
		or Clean(Safe(IsInInstance)) or false
end

local function Start()
	serial = serial + 1
	Prune()
	hop = { id = serial, state = "ask", asked = 0, queue = {}, seen = {}, passed = {}, offers = {}, round = 0 }
	Trace("start, layer %s, zone %s", LayerId(), tostring(Zone()))
	local id = serial
	Draw()
	if GetTime() - lastWho < WHO_GAP then
		-- (a /who a moment ago: the game takes the next one a little later)
		hop = nil
		Draw()
		return Notice(L.LAYER_NOT_NOW, "warn")
	end
	if not SendWho() then
		-- (no /who possible: AutoLayer's players asked straight away)
		Finish("nobody")
		return
	end
	C_Timer.After(WAIT_MOST, function()
		if hop and hop.id == id and hop.state == "ask" then Finish("nobody") end
	end)
end

-- A click on the button (a click: the game takes a /who and the move "now" only inside one).
function ns.LayerHop(mouse)
	if not On() then return end
	if mouse == "RightButton" then
		-- (the search stopped; a group already joined is the player's to leave)
		if hop then Finish() end
		return
	end
	if hop then
		if hop.state == "ask" and Blocked() then return Notice(L.LAYER_NOT_NOW, "warn") end
		if hop.state == "now" and C_PlayerInteractionManager and C_PlayerInteractionManager.ShardTransferConfirm then
			Safe(C_PlayerInteractionManager.ShardTransferConfirm)
		elseif hop.state == "ask" then
			SendWho() -- (more players asked)
		end
		return
	end
	if Blocked() then return Notice(L.LAYER_NOT_NOW, "warn") end
	if Clean(Safe(IsInGroup)) then
		ns.Skin.Ask(L.LAYER_LEAVE_GROUP, function()
			-- (answered later: a fight, a flight or a dungeon meanwhile, or a search already on)
			if hop or Blocked() then return Notice(L.LAYER_NOT_NOW, "warn") end
			Leave()
			Start()
		end, { inClick = true })
		return
	end
	Start()
end

-- Hosting -----------------------------------------------------------------------------------------------------------

local function CanHost(name)
	if not Hosting() or hop or Blocked() or Clean(Safe(IsInGroup)) then return false end
	local now = GetTime()
	-- (one guest at a time: the one invited before still on the way or in your group)
	if guest and now - guest.at < STAY then return false end
	for who, at in pairs(hosting.asked) do
		if now - at > SAME_AGAIN then hosting.asked[who] = nil end
	end
	if now - hosting.last < INVITE_GAP then return false end
	if hosting.asked[name] and now - hosting.asked[name] < SAME_AGAIN then return false end
	local recent = {}
	for _, at in ipairs(hosting.times) do
		if now - at < INVITE_SPAN then recent[#recent + 1] = at end
	end
	hosting.times = recent
	return #recent < INVITE_MAX
end

local function Invite(name)
	local short = Short(name)
	local now = GetTime()
	hosting.last, hosting.asked[short] = now, now
	hosting.times[#hosting.times + 1] = now
	local invite = C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
	if invite then Safe(invite, name) end
	guest = { name = name, at = now }
	C_Timer.After(STAY, function()
		if not (guest and guest.at == now) then return end
		guest = nil
		if Clean(Safe(UnitInParty, short)) and Clean(Safe(UnitIsGroupLeader, "player")) then
			local remove = C_PartyInfo and C_PartyInfo.UninviteUnit or UninviteUnit
			if remove then Safe(remove, name) end
		end
	end)
end

-- A Layer-Swap request whispered to you: answered ("heard name|layer|zone|h": I invite; s: same layer; o: not
-- hosting; p: busy), once in ten seconds a player.
local function Named(list, id)
	for _, one in ipairs(type(list) == "table" and list or {}) do if one == id then return true end end
	return false
end

local function AnswerSwap(prefix, name, zone, leaving)
	local short = Short(name)
	if not short or short == Me() or zone ~= Zone() then return end
	-- (your own request come back to you: a /who gives your name with your family name; never asked again)
	if Named(leaving, Secret()) then
		if not selves[short] then Trace("your own request, as %s: never asked again", short) end
		selves[short] = true
		return
	end
	local now = GetTime()
	local flag
	if not Hosting() then flag = "o"
	elseif Named(leaving, LayerId()) then flag = "s"
	elseif CanHost(short) then flag = "h"
	else flag = "p" end
	if flag ~= "h" and hosting.heard[short] and now - hosting.heard[short] < HEARD_AGAIN then return end
	for who, at in pairs(hosting.heard) do
		if now - at >= HEARD_AGAIN then hosting.heard[who] = nil end
	end
	hosting.heard[short] = now
	SendAddon(prefix, "heard " .. short .. "|" .. LayerId() .. "|" .. zone .. "|" .. flag, "WHISPER", name)
	if flag == "h" then Invite(name) end
end

-- Events ------------------------------------------------------------------------------------------------------------

local HANDLERS = {
	CHAT_MSG_ADDON = function(prefix, text, kind, sender)
		prefix = Clean(prefix)
		if prefix ~= PREFIXES[1] and prefix ~= PREFIXES[2] then return end
		if Clean(kind) ~= "WHISPER" then return end
		text, sender = Clean(text), Clean(sender)
		-- (a host's answer to your request: h, it invites you; its invitation awaited)
		local layer, flag
		if type(text) == "string" then layer, flag = text:match("^heard [^|]*|([^|]*)|[^|]*|(%a)$") end
		if flag then
			local short = Short(sender)
			Trace("answer from %s: %s, layer %s", tostring(sender), flag, tostring(layer))
			if layer == "" or layer == "-" then layer = nil end
			if short and layer then
				here.said[short] = layer
				-- (its invitation came first: its layer known as yours now)
				if here.names[short] then here.ids[layer], here.id = true, here.id or layer end
			end
			-- (kept for the next requests: who hosts, from which layer, who does not)
			if short then known[short] = { at = GetTime(), flag = flag:lower(), layer = layer } end
			if hop and flag == "h" and short and not (layer and (here.ids[layer] or LeftLately(layer))) then hop.offers[short] = true end
			return
		end
		local zone, leaving = ReadSwap(text)
		if zone then return AnswerSwap(prefix, sender, zone, leaving) end
	end,
	CHAT_MSG_CHANNEL = function(text, sender, _, _, _, _, _, _, channel, _, _, guid)
		channel = Clean(channel)
		if type(channel) ~= "string" or not Hosting() then return end
		channel = channel:lower()
		if channel ~= THEIR_CHANNEL and not channel:match("^layer%x%x%x%x%x%x%x%x$") then return end
		local segment, code = ReadAsk(text)
		if segment == nil or not code or code ~= Code(Zone()) then return end
		if segment and segment ~= Segment() then return end
		local name = ns.WholeName(sender, guid) or Clean(sender)
		if name and Short(name) ~= Me() and CanHost(Short(name)) then Invite(name) end
	end,
	WHO_LIST_UPDATE = WhoAnswered,
	PARTY_INVITE_REQUEST = function(name, _, _, _, _, crossShard, guid7, guid8)
		local inviter = Clean(guid8)
		if type(inviter) ~= "string" or not inviter:find("^Player%-") then inviter = Clean(guid7) end
		Trace("invitation from %s, other layer: %s, guid %s, searching: %s", tostring(Clean(name)), tostring(Clean(crossShard)),
			tostring(Clean(guid8) or Clean(guid7)), tostring(hop and hop.state))
		if not (hop and hop.state == "ask" and Clean(name)) then return end
		-- (a friend's or a guildmate's: left to Social.lua and to the player)
		if ns.IsKnownPlayer(inviter) then return end
		crossShard = Clean(crossShard)
		-- (from your own layer: no use, declined; from another: accepted; the game not saying: the player's choice)
		if crossShard == false then
			hop.same = (hop.same or 0) + 1
			local same = Short(Clean(name))
			if same then
				here.hidden[same] = GetTime()
				here.names[same] = true
				if here.said[same] then here.ids[here.said[same]], here.id = true, here.id or here.said[same] end
			end
			Safe(DeclineGroup)
			if StaticPopup_Hide then Safe(StaticPopup_Hide, "PARTY_INVITE") end
			return
		end
		local short = Short(Clean(name))
		-- (a host of a layer left lately: it would take you back, declined)
		local one = short and known[short]
		if one and one.layer and LeftLately(one.layer) then
			Trace("invitation from %s declined: layer %s left lately", short, one.layer)
			hop.passed[short], here.hidden[short] = true, GetTime()
			Safe(DeclineGroup)
			if StaticPopup_Hide then Safe(StaticPopup_Hide, "PARTY_INVITE") end
			return
		end
		-- (the game not saying: accepted from a host that said it would invite, or a player you asked)
		if crossShard == true or (crossShard == nil and short and (hop.offers[short] or hop.seen[short])) then
			Accept(Clean(name))
		end
	end,
	GROUP_LEFT = function() Trace("the game: group left") end,
	GROUP_JOINED = function()
		joins = joins + 1
		Trace("group joined, searching: %s", tostring(hop and hop.state))
		-- (the host's group taken a little late: followed all the same)
		if hop and hop.state == "ask" and hop.late and GetTime() - (hop.lateAt or 0) < 30 then
			hop.state, hop.host, hop.late = "joining", hop.late, nil
		end
		if hop and hop.state == "joining" then
			hop.state, hop.joinedAt, hop.joined = "joined", GetTime(), joins
			Draw()
			local id = hop.id
			C_Timer.After(1, function() Watch(id) end)
		end
	end,
	SHARD_TRANSFER_IMMINENT = function()
		Trace("the game: a move to another layer is coming, searching: %s", tostring(hop and hop.state))
		if hop and hop.state == "joined" then
			hop.state, hop.nowAt = "now", GetTime()
			Draw()
		end
	end,
	SHARD_TRANSFER = function()
		Trace("the game moved you")
		lastMove = GetTime()
		moves[#moves + 1] = { at = lastMove, zone = Zone() }
		-- (the layer left, by the networks' words: not gone back to for a while)
		local now = GetTime()
		local function Left(id)
			if not id then return end
			for index = #left, 1, -1 do if left[index].id == id then table.remove(left, index) end end
			table.insert(left, 1, { id = id, at = now })
		end
		for id in pairs(here.ids) do Left(id) end
		Left(here.id)
		while #left > LEFT_MOST do table.remove(left) end
		-- (taken by a host: its layer, as its answer said, is yours now, and it stands on it)
		local host = hop and hop.state ~= "ask" and Short(hop.host)
		local id = host and (here.said[host] or (known[host] and known[host].layer))
		-- (a new layer: a new word for it)
		token, epoch = nil, epoch + 1
		here = { names = {}, ids = {}, said = {}, hidden = {} }
		if host then here.names[host] = true end
		if id then
			here.id, here.ids[id] = id, true
			for index = #left, 1, -1 do if left[index].id == id then table.remove(left, index) end end
			Trace("now on %s's layer, %s", host, id)
		end
		if hop and hop.state ~= "ask" then Finish("moved") end
	end,
	GROUP_ROSTER_UPDATE = function()
		if guest and GetTime() - guest.at > 5 and not Clean(Safe(UnitInParty, Short(guest.name))) then guest = nil end
	end,
}

-- The band's tooltip under the minimap (MinimapLook.lua, its lines gathered): when you changed layer last (the game no longer lets anyone read its number).
function ns.AddLayerLine(tooltip)
	if not (On() and lastMove and tooltip) then return end
	tooltip:AddLine(ChangedAgo(), ns.Skin.RGB("muted"))
end

local settled = false -- (a few seconds after the world is there: the game's own channels keep their numbers)
-- A setting changed: the button shown or not, AutoLayer's channel joined for a host, left otherwise.
function ns.RefreshLayer()
	Draw()
	Place()
	if not Hosting() or Clean(Safe(IsInInstance)) then LeaveTheirs() elseif settled then JoinTheirs() end
end

-- (for the tests)
ns.LayerCode, ns.LayerAskRead, ns.LayerTheirLine, ns.LayerSwapRead = Code, ReadAsk, TheirLine, ReadSwap
function ns.LayerState() return hop and hop.state or nil end
function ns.LayerButton() return button end
function ns.LayerId() return LayerId() end
function ns.LayerForget() -- (tests: a new session)
	left, known, lastAsked, selves, secret = {}, {}, {}, {}, nil
	here = { names = {}, ids = {}, said = {}, hidden = {} }
	token, epoch = nil, epoch + 1
end

-- The game's chat line of an invitation Wanderer declined for you (from your own layer): not shown, the notice at the
-- end counts them.
local function HideDeclined(_, _, text)
	text = Clean(text)
	if type(text) ~= "string" then return false end
	for name, at in pairs(here.hidden) do
		if GetTime() - at < 15 and (text:find("[" .. name .. "]", 1, true) or text:find("[" .. name .. "-", 1, true)) then
			return true
		end
	end
	return false
end

function ns.InitLayer()
	local filter = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
	if filter then pcall(filter, "CHAT_MSG_SYSTEM", HideDeclined) end
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		for _, prefix in ipairs(PREFIXES) do Safe(C_ChatInfo.RegisterAddonMessagePrefix, prefix) end
	end
	local frame = CreateFrame("Frame")
	for event in pairs(HANDLERS) do pcall(frame.RegisterEvent, frame, event) end
	pcall(frame.RegisterEvent, frame, "PLAYER_ENTERING_WORLD")
	frame:SetScript("OnEvent", function(_, event, ...)
		if event == "PLAYER_ENTERING_WORLD" then
			C_Timer.After(6, function()
				settled = true
				ns.RefreshLayer()
			end)
			return Place()
		end
		if not (ns.db and ns.db.enabled) then return end
		HANDLERS[event](...)
	end)
	if Minimap then
		button = ns.Skin.GlyphButton(Minimap, "reload", 13, nil, function(_, mouse) ns.LayerHop(mouse) end, L.LAYER_STOP)
		-- (a round button when it stands on the map's edge: a fine golden ring round a dark disc)
		local ring = button:CreateTexture(nil, "BACKGROUND")
		ring:SetTexture(DISC)
		ring:SetAllPoints()
		ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 0.75))
		button.ring = ring
		local disc = button:CreateTexture(nil, "BORDER")
		disc:SetTexture(DISC)
		disc:SetPoint("TOPLEFT", 2, -2)
		disc:SetPoint("BOTTOMRIGHT", -2, 2)
		disc:SetVertexColor(NIGHT[1], NIGHT[2], NIGHT[3], 0.9)
		button.disc = disc
		button:SetAlpha(REST)
		button:HookScript("OnEnter", function(self)
			self:SetAlpha(NEAR)
			Tip(self)
		end)
		button:HookScript("OnLeave", function(self)
			self:SetAlpha(REST)
			self:Tint(self.role or "label")
			ns.Skin.HideTip(self)
		end)
		button:SetScript("OnUpdate", Tick)
		button.padClick = function(_, mouse) ns.LayerHop(mouse) return true end
		ns.Skin.PadPiece(button)
		if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", function() Place() end) end
		Place()
	end
	Draw()
end
