local _, ns = ...
local L = ns.L

-- Changing layer (option, on): a small round button on the minimap's edge. A click asks the players of the
-- zone for an invitation; joining a group carries you to its leader's layer, and the group is left as soon as
-- the game has moved you. Wanderer's players are asked first (an addon message on a hidden channel); when none
-- answers within a few seconds, the players of AutoLayer, the most used layer addon, are asked in their own
-- words ("<AZ> <ALZACDQ> inv layer ": the zone written in letters, any layer). When the game keeps addons from speaking
-- (often on Forever), that line is written in the chat for the player's Enter, and both networks' hosts read it. An
-- invitation that comes within the seconds after the request answers it and is accepted for you.
-- Hosting (Social page, off until asked): alone, out of a fight, out of an instance, on the ground, Wanderer
-- invites who asks in the same zone (at most 6 every 10 minutes, never the same player twice in 5 minutes) and
-- lets the guest go after a minute. Since November 2026 the game no longer lets an addon tell one layer from
-- another: a layer is never asked by its number, and the zone's tooltip only says when you changed last.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local PREFIX = "WandererLayer" -- Wanderer's addon messages
local OUR_CHANNEL = "WandererLayer" -- the hidden channel where Wanderer's players ask
local THEIR_CHANNEL = "layer" -- AutoLayer's (the first of its channels, the one every version joins)
local WAIT_OURS = 5 -- seconds a Wanderer player has to answer before AutoLayer's are asked
local WAIT_ALL = 25 -- seconds in all before saying that nobody answered
local WAIT_MOVE = 40 -- seconds in the host's group for the game to move you
local STAY = 60 -- host: seconds a guest may stay in your group
local INVITE_GAP, INVITE_MAX, INVITE_SPAN, SAME_AGAIN = 2, 6, 600, 300
local HOUR = 3600
-- (said to a stranger who may play in any language: in English, as AutoLayer says it)
local WHISPER = "[Wanderer] Inviting you to change layer. Please leave the group once moved."
local ANGLE, OUT = 315, 4 -- the button: degrees from the right, counterclockwise; units outside the edge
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

local hop -- the change asked now: { id, state ("ask", "joining", "joined", "now"), at, host }
local serial = 0
local moves = {} -- { at, zone } of the changes made (this session)
local lastMove -- when the game moved you last
local hosting = { times = {}, asked = {}, last = -math.huge } -- the invitations given as a host
local guest -- { name, at }: the player in your group to change layer
local button

local function On() return ns.db and ns.db.enabled and ns.db.world.layer and true or false end
local function Hosting() return ns.db and ns.db.enabled and ns.db.social.layerHost and true or false end
local function Short(name) name = Clean(name) return type(name) == "string" and (name:match("^[^%-]+") or name) or nil end
local function Me() return Short(Safe(UnitName, "player")) end

-- Where you stand, as AutoLayer writes it ---------------------------------------------------------------

-- The zone's map (a small place inside a zone: its zone), or nil.
local function Zone()
	local map = C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	if not map then return nil end
	if ZONE_OVERRIDES[map] then return ZONE_OVERRIDES[map] end
	local info = Safe(C_Map.GetMapInfo, map)
	if type(info) ~= "table" then return nil end
	if info.mapType == 3 then return map end
	if info.mapType == 5 then return Clean(info.parentMapID) end
	return nil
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

-- A map's number in four letters (A is nought, the first letter weighs most): 1446 -> "ACDQ".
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

-- The request in AutoLayer's words, any layer: "<AZ> <ALZACDQ> inv layer ".
local function TheirLine()
	local segment, code = Segment(), Code(Zone())
	local line = segment and ("<" .. segment .. "> ") or ""
	if segment and code then line = line .. "<ALZ" .. code .. "> " end
	return line .. "inv layer "
end

-- A request read in a channel: its part of the world (false: none said) and its zone; nil: not a request for any layer.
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

-- The hidden channels ----------------------------------------------------------------------------------------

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

local function Join(name)
	if ChannelId(name) then return end
	if JoinTemporaryChannel then Safe(JoinTemporaryChannel, name) elseif JoinChannelByName then Safe(JoinChannelByName, name) end
	if C_Timer then C_Timer.After(1, function() Hide(name) end) end
end

local function JoinBoth()
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then Safe(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
	Join(OUR_CHANNEL)
	Join(THEIR_CHANNEL)
end

local function Restricted()
	return C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
		and Clean(Safe(C_ChatInfo.AreOutgoingAddonChatMessagesRestricted)) and true or false
end

local function SendAddon(text, kind, target)
	if C_ChatInfo and C_ChatInfo.SendAddonMessage then Safe(C_ChatInfo.SendAddonMessage, PREFIX, text, kind, target) end
end

-- The button ------------------------------------------------------------------------------------------------

local function Notice(text, tone)
	if ns.Toast then ns.Toast(L.LAYER_TITLE, text, { kind = "layer", tone = tone, latest = true }) end
end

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

local function Place()
	if not (button and Minimap and Minimap:GetWidth()) then return end
	-- Wanderer's band under the map (MinimapLook.lua): on its line, right after the time and the coordinates, in their size.
	local band = _G.WandererMinimapInfo
	if band and band:IsShown() and band.line then
		if button:GetParent() ~= band then button:SetParent(band) end
		button:SetSize(16, 16)
		button.glyph:SetSize(11, 11)
		button.ring:Hide()
		button.disc:Hide()
		local width = (band.line:GetStringWidth() or 0)
		button:ClearAllPoints()
		button:SetPoint("LEFT", band.line, "CENTER", width / 2 + 3, 0)
		return
	end
	if button:GetParent() ~= Minimap then button:SetParent(Minimap) end
	button:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
	button:SetSize(24, 24)
	button.glyph:SetSize(13, 13)
	button.ring:Show()
	button.disc:Show()
	local angle = math.rad(ANGLE)
	local square = U.MinimapShape and U.MinimapShape() == "SQUARE"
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
	else Add(L.LAYER_TIP_ASKING, "soft") end
	local count = MovesThisHour()
	if count > 0 then Add(L.LAYER_TIP_MOVES:format(count), "muted") end
	ns.Skin.ShowTip(self, lines, "ANCHOR_LEFT")
end

local function Spin(self, elapsed)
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

-- The change asked ------------------------------------------------------------------------------------------

local function Leave()
	if not Clean(Safe(IsInGroup)) then return end
	local leave = C_PartyInfo and C_PartyInfo.LeaveParty or LeaveParty
	if leave then Safe(leave) end
end

-- After a change made thanks to another player: hosting offered once (off until asked).
local function Offer()
	local social = ns.db and ns.db.social
	if not social or social.layerHost or social.layerHostAsked or InCombatLockdown() then return end
	social.layerHostAsked = true
	ns.Skin.Ask(L.LAYER_HOST_OFFER, function()
		social.layerHost = true
		ns.RefreshLayer()
	end)
end

local function Finish(how)
	hop = nil
	Draw()
	if how == "moved" then
		Notice(L.LAYER_DONE, "good")
		if C_Timer then
			C_Timer.After(1.5, Leave)
			C_Timer.After(4, Offer)
		end
	elseif how == "nobody" then
		Notice(L.LAYER_NOBODY, "warn")
	elseif how == "same" then
		Leave()
		Notice(L.LAYER_SAME, "warn")
	end
end

local function Accept(name)
	if not hop or hop.state ~= "ask" then return end
	hop.state, hop.host = "joining", name
	Safe(AcceptGroup)
	-- (accepted: the game's question must not decline as it goes)
	local popup = StaticPopup_FindVisible and Safe(StaticPopup_FindVisible, "PARTY_INVITE")
	if popup then popup.inviteAccepted = true end
	if StaticPopup_Hide then Safe(StaticPopup_Hide, "PARTY_INVITE") end
	local id = hop.id
	if C_Timer then
		C_Timer.After(WAIT_MOVE, function()
			if hop and hop.id == id and hop.state ~= "ask" then Finish("same") end
		end)
	end
	Draw()
end

-- AutoLayer's players, asked in their words (the line written for the player's Enter when the game keeps an addon
-- from speaking).
local function AskTheirs()
	if not hop or hop.state ~= "ask" then return end
	local id, line = ChannelId(THEIR_CHANNEL), TheirLine()
	if not id then return end
	if Restricted() then
		if ChatFrame_OpenChat then
			Safe(ChatFrame_OpenChat, "/" .. id .. " " .. line)
			Notice(L.LAYER_PRESS_ENTER)
		end
		return
	end
	Safe(SendChatMessage, line, "CHANNEL", nil, id)
end

local function Start()
	serial = serial + 1
	hop = { id = serial, state = "ask", at = GetTime() }
	local id = serial
	JoinBoth()
	Draw()
	if not C_Timer then return end
	-- (the channels are ours a moment after joining them)
	C_Timer.After(1, function()
		if not (hop and hop.id == id) then return end
		local channel, code = ChannelId(OUR_CHANNEL), Code(Zone())
		if channel and code and not Restricted() then
			SendAddon("ASK:" .. (Segment() or "") .. ":" .. code, "CHANNEL", channel)
			C_Timer.After(WAIT_OURS, function()
				if hop and hop.id == id then AskTheirs() end
			end)
		else
			AskTheirs()
		end
	end)
	C_Timer.After(WAIT_ALL, function()
		if hop and hop.id == id and hop.state == "ask" then Finish("nobody") end
	end)
end

local function Blocked()
	return InCombatLockdown() or Clean(Safe(UnitIsDeadOrGhost, "player")) or Clean(Safe(UnitOnTaxi, "player"))
		or Clean(Safe(IsInInstance)) or false
end

-- A click on the button (a click: the game takes the move "now" only inside one).
function ns.LayerHop()
	if not On() then return end
	if hop then
		if hop.state == "now" and C_PlayerInteractionManager and C_PlayerInteractionManager.ShardTransferConfirm then
			Safe(C_PlayerInteractionManager.ShardTransferConfirm)
		end
		return
	end
	if Blocked() then return Notice(L.LAYER_NOT_NOW, "warn") end
	if Clean(Safe(IsInGroup)) then
		ns.Skin.Ask(L.LAYER_LEAVE_GROUP, function()
			Leave()
			Start()
		end)
		return
	end
	Start()
end

-- Hosting -----------------------------------------------------------------------------------------------------

local function CanHost(name)
	if not Hosting() or hop or Blocked() or Clean(Safe(IsInGroup)) then return false end
	local now = GetTime()
	if now - hosting.last < INVITE_GAP then return false end
	if hosting.asked[name] and now - hosting.asked[name] < SAME_AGAIN then return false end
	local recent = {}
	for _, at in ipairs(hosting.times) do
		if now - at < INVITE_SPAN then recent[#recent + 1] = at end
	end
	hosting.times = recent
	return #recent < INVITE_MAX
end

local function Host(name, inTheirWords)
	local short = Short(name)
	if not short or short == Me() or not CanHost(short) then return end
	local now = GetTime()
	hosting.last, hosting.asked[short] = now, now
	hosting.times[#hosting.times + 1] = now
	if inTheirWords then Safe(SendChatMessage, WHISPER, "WHISPER", nil, name) end
	local invite = C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
	if invite then Safe(invite, name) end
	guest = { name = name, at = now }
	if C_Timer then
		C_Timer.After(STAY, function()
			if not (guest and guest.at == now) then return end
			guest = nil
			if Clean(Safe(UnitInParty, short)) and Clean(Safe(UnitIsGroupLeader, "player")) then
				local remove = C_PartyInfo and C_PartyInfo.UninviteUnit or UninviteUnit
				if remove then Safe(remove, name) end
			end
		end)
	end
end

-- Events ------------------------------------------------------------------------------------------------------

local HANDLERS = {
	CHAT_MSG_ADDON = function(prefix, text, _, sender)
		if Clean(prefix) ~= PREFIX then return end
		text = Clean(text)
		local segment, code = nil, nil
		if type(text) == "string" then segment, code = text:match("^ASK:(%u*):(%u%u%u%u)$") end
		if not code or code ~= Code(Zone()) or (segment ~= "" and segment ~= (Segment() or "")) then return end
		Host(Clean(sender))
	end,
	CHAT_MSG_CHANNEL = function(text, sender, _, _, _, _, _, _, channel, _, _, guid)
		channel = Clean(channel)
		if type(channel) ~= "string" or not Hosting() then return end
		channel = channel:lower()
		if channel ~= THEIR_CHANNEL and not channel:match("^layer%x%x%x%x%x%x%x%x$") then return end
		local segment, code = ReadAsk(text)
		if segment == nil or not code or code ~= Code(Zone()) then return end
		if segment and segment ~= Segment() then return end
		Host(ns.WholeName and ns.WholeName(sender, guid) or Clean(sender), true)
	end,
	PARTY_INVITE_REQUEST = function(name)
		name = Short(name)
		if not (hop and hop.state == "ask" and name) then return end
		-- (an invitation within the seconds after your request answers it: the game often keeps hosts from saying so)
		Accept(name)
	end,
	GROUP_JOINED = function()
		if hop and hop.state == "joining" then
			hop.state = "joined"
			Draw()
		end
	end,
	SHARD_TRANSFER_IMMINENT = function()
		if hop and hop.state == "joined" then
			hop.state = "now"
			Draw()
		end
	end,
	SHARD_TRANSFER = function()
		lastMove = GetTime()
		moves[#moves + 1] = { at = lastMove, zone = Zone() }
		if hop and hop.state ~= "ask" then Finish("moved") end
	end,
	GROUP_ROSTER_UPDATE = function()
		if guest and GetTime() - guest.at > 5 and not Clean(Safe(UnitInParty, Short(guest.name))) then guest = nil end
	end,
}

-- The zone's tooltip: when you changed layer last (the game no longer lets anyone read its number).
function ns.AddLayerLine(tooltip)
	if not (On() and lastMove and tooltip) then return end
	tooltip:AddLine(L.LAYER_CHANGED_AGO:format(math.max(1, math.floor((GetTime() - lastMove) / 60 + 0.5))),
		ns.Skin.RGB("muted"))
end

-- A setting changed: the button shown or not, the channels joined for a host.
function ns.RefreshLayer()
	Draw()
	Place()
	if Hosting() and not Clean(Safe(IsInInstance)) then JoinBoth() end
end

-- (for the tests)
ns.LayerCode, ns.LayerAskRead, ns.LayerTheirLine = Code, ReadAsk, TheirLine
function ns.LayerState() return hop and hop.state or nil end
function ns.LayerButton() return button end

function ns.InitLayer()
	local frame = CreateFrame("Frame")
	for event in pairs(HANDLERS) do pcall(frame.RegisterEvent, frame, event) end
	pcall(frame.RegisterEvent, frame, "PLAYER_ENTERING_WORLD")
	frame:SetScript("OnEvent", function(_, event, ...)
		if event == "PLAYER_ENTERING_WORLD" then
			if C_Timer then C_Timer.After(6, ns.RefreshLayer) end
			return Place()
		end
		if not (ns.db and ns.db.enabled) then return end
		HANDLERS[event](...)
	end)
	if Minimap then
		button = ns.Skin.GlyphButton(Minimap, "reload", 13, nil, function() ns.LayerHop() end)
		button:SetSize(24, 24)
		-- (a round button: a fine golden ring round a dark disc)
		local ring = button:CreateTexture(nil, "BACKGROUND")
		ring:SetTexture(DISC)
		ring:SetAllPoints()
		ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 0.75))
		button.ring = ring
		local disc = button:CreateTexture(nil, "BORDER")
		disc:SetTexture(DISC)
		disc:SetPoint("TOPLEFT", 2, -2)
		disc:SetPoint("BOTTOMRIGHT", -2, 2)
		disc:SetVertexColor(0.04, 0.04, 0.06, 0.9)
		button.disc = disc
		button:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
		button:SetAlpha(REST)
		button:HookScript("OnEnter", function(self)
			self:SetAlpha(NEAR)
			Tip(self)
		end)
		button:HookScript("OnLeave", function(self)
			self:SetAlpha(REST)
			self:Tint(self.role or "label")
			GameTooltip:Hide()
		end)
		button:SetScript("OnUpdate", Spin)
		button.padClick = function() ns.LayerHop() return true end
		if ns.Skin.PadPiece then ns.Skin.PadPiece(button) end
		if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", Place) end
		Place()
	end
	Draw()
	-- The game's own zone name by the minimap (Wanderer's band says it itself, MinimapLook.lua).
	local zone = (MinimapCluster and MinimapCluster.ZoneTextButton) or _G.MinimapZoneTextButton
	if type(zone) == "table" and zone.HookScript then
		zone:HookScript("OnEnter", function(self)
			if not (lastMove and On() and GameTooltip:IsOwned(self)) then return end
			ns.AddLayerLine(GameTooltip)
			GameTooltip:Show()
		end)
	end
end
