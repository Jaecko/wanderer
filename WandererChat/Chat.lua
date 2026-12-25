local ADDON, ns = ...
local L = ns.L

-- The Chat module: presence without taking room. The chat stays the one place to read. In the chat, the lines
-- that name you are in gold and the guild and the group stand out a little (Highlight.lua). Alerts, beside the
-- chat (Alerts.lua), come only for you or for something to do: your name said where you could not read it, a
-- greeting to answer (Moments.lua; a group sought or a word of yours when asked for: Channels.lua). The chat keeps its comforts (Comfort.lua), its tabs
-- with what is unread (Tabs.lua) and the private messages in their window (Messages.lua). Here: the settings,
-- what is kept, and every line heard, handed to the others.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

ns.GAME_SIZE = 9 -- the font size slider's lowest step: each window keeps the game's own

ns.DEFAULTS = {
	enabled = true,
	-- The chat's display: "glass" (the game's chat dressed, Glass.lua) or "game" (as the game draws it).
	look = "glass",
	lookReset2 = false, -- (glass made the display of every profile once, in the glass round)
	glassFade = 20, -- in glass, seconds a line stays before it fades (0: always)
	worldBubbles = true, -- the speech bubbles over heads in the world dressed in glass (Bubbles.lua; the game's own in an instance)
	shortChannels = true, -- "[2. Trade - City]" as "[2. Trade]"
	-- The tabs "Create the chat tabs" makes.
	group = true, guild = true, whispers = true, channels = true,
	-- The chat's comforts.
	arrowHistory = true, -- Up and Down bring back your sent messages, kept between sessions
	copyButton = true, -- a discreet copy button in the corner of the chat
	keepLog = true, -- each tab keeps its last lines from one session to the next
	links = true, -- web addresses in the chat become links, ready to copy
	uncensor = true, -- a line the game veils as "may be inappropriate" shown with its words, no link to click
	fontSize = 16, -- every chat window at this size; the lowest step: the game's own (set tab by tab)
	-- Private messages in their own window: asked for.
	messagesWindow = true,
	messagesPopup = true, -- the window opens on a new message (never in a fight)
	messagesHideInChat = true, -- and the chat no longer shows them
	messagesSound = true, -- the game's own whisper sound, which the chat no longer plays for them
	messagesMoved = false, -- (the settings of the window, once read from Wanderer's)
	-- The alerts, beside the chat: your name said where you could not read it (groups
	-- sought and your words: asked for).
	mentionCard = true,
	-- In the chat itself.
	mention = true, -- the lines that name you in gold, their tab marked
	mentionChannels = false, -- and in the public channels (General, Trade...)
	mentionSoundOn = true, -- a sound when your name is said, once a minute at most
	mentionSound = "TELL_MESSAGE", -- its sound (a SOUNDKIT name)
	emphasis = true, -- the guild's and the group's lines a little brighter in the General tab
	lookingFor = false, -- a group sought for a dungeon of your level, in the public channels
	words = "", -- your own words watched in the public channels, separated by commas
	-- People in the chat (Social.lua).
	nameCard = true, -- a card on a player's name under the mouse: who, where, their guild, your note
	replies = true, -- the game's menu of a name in the chat: greet, reply, quote (written, sent by your Enter)
	-- The public channels quieter (Quiet.lua): on for a new character (every way to play turns it on); a saved one keeps its own.
	quietChannels = true, -- the same words again within a minute, and obvious gold selling, kept out
	quietWhispers = true, -- gold selling whispered by a stranger: no sound, no window, kept out with them
	hiddenWords = "", -- your words that keep a line out of the public channels, separated by commas
	otherNames = "", -- your other names (a nickname, your main), in gold and alerting as your own, separated by commas
}

function ns.Settings() return W and W.Settings and W.Settings("chat") or nil end

-- A setting, Wanderer and the chat on (no key: the chat on).
function ns.On(key)
	local settings = ns.Settings()
	if not (settings and settings.enabled) then return false end
	return key == nil or settings[key] and true or false
end

-- What is kept, all this character's: the messages, the lines of each tab, what you sent, the bubbles' colors,
-- the window's size, the alerts' place.
function ns.DB()
	WandererChatDB = type(WandererChatDB) == "table" and WandererChatDB or {}
	return WandererChatDB
end

-- The chat lived in Wanderer before: what it kept comes here once, this character's part when it logs in.
-- What was the account's then (the bubbles' colors, the window's size) is each character's start for a
-- month, kept apart (WandererChatAccountDB); a character made later starts clean.
local MONTH = 30 * 86400
local function MoveIn()
	local db = ns.DB()
	if db.movedIn then return end
	db.movedIn = true
	for name, old in pairs({ history = "chatHistory", log = "chatLog", fontBefore = "chatFontBefore", messages = "messages" }) do
		if db[name] == nil then db[name] = W.MoveOut(old, true) end
	end
	WandererChatAccountDB = type(WandererChatAccountDB) == "table" and WandererChatAccountDB or {}
	local account = WandererChatAccountDB
	if not account.movedIn then
		account.movedIn = true
		account.colors = account.colors or W.MoveOut("messageColors")
		account.size = account.size or W.MoveOut("messagesSize")
	end
	account.sharedUntil = account.sharedUntil or time() + MONTH
	if time() <= account.sharedUntil then
		for _, name in ipairs({ "colors", "size" }) do
			if db[name] == nil then db[name] = U.Copy(account[name]) end
		end
	end
	account.offered = nil
end

-- The window's settings, read once from where Wanderer kept them (each profile when it is used).
local MOVED = { enabled = "messagesWindow", popup = "messagesPopup", hideInChat = "messagesHideInChat", sound = "messagesSound" }
local function MoveSettings()
	local settings, old = ns.Settings(), W.Settings("messages")
	-- (the glass round: glass is the display of every profile once, the panel and the bubbles gone; free to choose after)
	if settings and not settings.lookReset2 then
		settings.lookReset2 = true
		settings.look = "glass"
		settings.panel, settings.bubbles, settings.lookReset, settings.calmFade = nil, nil, nil, nil
		ns.DB().panel = nil -- (the panel's place, kept by the panel)
	end
	if not settings or settings.messagesMoved then return end
	settings.messagesMoved = true
	if type(old) ~= "table" then return end
	for from, to in pairs(MOVED) do
		if type(old[from]) == "boolean" then settings[to] = old[from] end
	end
end

-- People ----------------------------------------------------------------------------------------------------

function ns.Me() return Clean(Safe(UnitName, "player")) end

-- A sender's name as the chat shows it (without the realm, when it is yours).
function ns.Who(sender)
	sender = Clean(sender)
	if type(sender) ~= "string" then return nil end
	return Ambiguate and Clean(Safe(Ambiguate, sender, "none")) or sender:match("^([^%-]+)") or sender
end

-- A name in its class's color, when its class is known.
function ns.Named(name, guid) return U.ClassName(name, U.ClassOfGuid(Clean(guid)), true) end

-- A few words of a message, plain (no links, no colors), cut at a whole letter.
function ns.Excerpt(text, most) return U.Short(U.PlainText(text), most) end

-- Words of a message, upper case and plain, between spaces (" HELLO ALL "): found whole with Has().
function ns.Words(text)
	local words = U.Upper(U.PlainText(text)):gsub("[%.,;:!%?%(%)\"]", " "):gsub("%s+", " ")
	return " " .. words .. " "
end

-- Chinese, Japanese and Korean letters (their first byte): these write without spaces between words, so
-- their words are found within the text.
local CJK = "[\227-\237]"
function ns.IsCJK(text) return type(text) == "string" and text:find(CJK) ~= nil end

function ns.Has(words, phrase)
	if ns.IsCJK(phrase) then return words:find(phrase, 1, true) ~= nil end
	return words:find(" " .. phrase .. " ", 1, true) ~= nil
end

-- A list of words or phrases separated by commas, upper case (a locale's, a setting's).
function ns.List(text)
	local list = {}
	for item in tostring(text or ""):gmatch("[^,]+") do
		item = U.Upper(strtrim(item))
		if item ~= "" then list[#list + 1] = item end
	end
	return list
end

-- The entries of a table of times (key -> when) older than window seconds, gone.
function ns.Prune(list, now, window)
	for key, at in pairs(list) do
		if now - at > window then list[key] = nil end
	end
end

-- The Wanderer tab of the chat (diagnostic mode): its number, looked for again only when the tabs change.
local debugIndex, debugKnown = nil, false
function ns.IsDebugTab(index)
	if index == nil then return false end
	if not debugKnown then
		debugKnown, debugIndex = true, nil
		for i = 1, NUM_CHAT_WINDOWS or 10 do
			if W.IsDebugTab(i) then
				debugIndex = i
				break
			end
		end
	end
	return index == debugIndex
end
local function TabsChanged()
	debugKnown = false
	if ns.TabKeysChanged then ns.TabKeysChanged() end
end

-- Your guild ------------------------------------------------------------------------------------------------

-- short name -> what the roster says (ns.GuildRead fired each time it is read again): { rank, level, className, class, zone, online, away (seconds offline when
-- read), guid }. Read once for a burst of updates: nothing asked of the server beyond what the game asks.
local members = {}
local membersAt = 0 -- when it was read (time())
local guildStale = false -- the roster changed while the chat was off: read when it comes back
local function InGuild(name) return name ~= nil and members[name] ~= nil end

local function ReadGuild()
	guildStale = not ns.On()
	if guildStale then return end
	members, membersAt = {}, time()
	for _, member in ipairs((U.GuildRoster())) do
		local name = ns.Who(member.full)
		if name then
			members[name] = { rank = member.rank ~= "" and member.rank or nil, level = member.level ~= 0 and member.level or nil, className = member.className, class = member.class,
				zone = member.zone, online = member.online, away = (not member.online and member.hours) and member.hours * 3600 or nil, guid = member.guid }
		end
	end
	ns.GuildRead.Fire()
end

-- A member of your guild by name (as the chat shows it): the roster's entry and when it was read, else nil.
function ns.GuildMember(name)
	local entry = name and members[ns.Who(name) or name]
	if entry then return entry, membersAt end
end

-- The roster asked again when it is older than a minute (the game answers with GUILD_ROSTER_UPDATE).
function ns.FreshenGuild()
	if time() - membersAt < 60 or not (IsInGuild and IsInGuild()) then return end
	U.AskGuildRoster()
end

-- Lines heard -------------------------------------------------------------------------------------------------
-- One listener for every line of the chat (events: once each, whatever the tabs), given to the others as
-- { kind, event, text, who, sender, guid, lineID, channel, me, at }. A secret line (the game's, during a fight) is
-- never read.

ns.KINDS = {
	CHAT_MSG_GUILD = "guild", CHAT_MSG_OFFICER = "officer", CHAT_MSG_GUILD_ACHIEVEMENT = "achievement",
	CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party",
	CHAT_MSG_RAID = "raid", CHAT_MSG_RAID_LEADER = "raid", CHAT_MSG_RAID_WARNING = "raid",
	CHAT_MSG_INSTANCE_CHAT = "instance", CHAT_MSG_INSTANCE_CHAT_LEADER = "instance",
	CHAT_MSG_SAY = "near", CHAT_MSG_YELL = "near", CHAT_MSG_EMOTE = "near",
	CHAT_MSG_CHANNEL = "channel", CHAT_MSG_WHISPER = "whisper", CHAT_MSG_SYSTEM = "system",
	CHAT_MSG_BN_WHISPER = "bnwhisper",
}
ns.GUILD = { guild = true, officer = true }
ns.GROUP = { party = true, raid = true, instance = true }
-- (each kind's own chat, for its color and to answer in it)
ns.CHAT_TYPE = { guild = "GUILD", officer = "OFFICER", party = "PARTY", raid = "RAID", instance = "INSTANCE_CHAT",
	near = "SAY", channel = "CHANNEL", whisper = "WHISPER", system = "SYSTEM", achievement = "GUILD_ACHIEVEMENT" }

-- ns.Heard: every line (made in Init, once Wanderer is known to be recent enough: an older one has no signals).
local ONLINE -- the game's line of someone coming online, as a pattern

-- Busy: a fight, a conversation scene, away from the keyboard.
function ns.Busy()
	return (InCombatLockdown and InCombatLockdown()) or Clean(Safe(UnitAffectingCombat, "player")) or W.InScene()
		or Clean(Safe(UnitIsAFK, "player")) or false
end

-- The last one to speak to you or near you, for the key that answers.
ns.last = nil

-- The guild's lines followed, for /wchat dump (a guild line said missing): sent, heard, filtered, added to a window;
-- this session's last few only, written with the dump. Words for a developer: never translated.
local TRACE_MOST = 80
local trace = {}
function ns.Trace(words)
	trace[#trace + 1] = ("%s %.1f %s"):format(date("%H:%M:%S"), GetTime(), words)
	if #trace > TRACE_MOST then table.remove(trace, 1) end
	-- (kept as it goes: written at the next /reload or logout, no command needed)
	if type(WandererChatAccountDB) == "table" then WandererChatAccountDB.guildTrace = trace end
end
function ns.TraceLines() return U.Copy(trace) end

-- Each window looked at a little after a line of yours (sent, or heard back from the game: the look never hangs on
-- the sending being heard), once for the same words.
local lookedAt, lookedWords = -math.huge, nil
function ns.TraceLook(text)
	if not ns.GlassLook or type(text) ~= "string" or U.IsSecret(text) then return end
	if text == lookedWords and GetTime() - lookedAt < 3 then return end
	lookedAt, lookedWords = GetTime(), text
	for _, after in ipairs({ 0.5, 2, 6 }) do
		C_Timer.After(after, function() ns.Trace(("look +%ss: %s"):format(after, ns.GlassLook(text))) end)
	end
end

local function OnEvent(_, event, text, sender, _, channel, _, flags, _, _, baseChannel, _, lineID, guid, bnID)
	local kind = ns.KINDS[event]
	if ns.GUILD[kind] then
		local mine = Clean(guid) ~= nil and Clean(guid) == Clean(Safe(UnitGUID, "player"))
		ns.Trace(("heard %s line %s, on %s, secret %s, yours %s"):format(event, tostring(Clean(lineID)), tostring(ns.On()),
			tostring(U.IsSecret(text)), tostring(mine)))
		if mine then ns.TraceLook(text) end
	end
	if not kind or not ns.On() or U.IsSecret(text) or U.IsSecret(sender) then return end
	-- (gold selling whispered by a stranger: kept out, never heard; Quiet.lua)
	if kind == "whisper" and ns.HushedWhisper and ns.HushedWhisper(text, sender, lineID, guid, flags) then return end
	-- (a public line kept out of the chat, a repeat, gold selling or a hidden word: no card for it either)
	if kind == "channel" and ns.HushedChannel and ns.HushedChannel(text, sender, lineID, guid, Clean(channel) or Clean(baseChannel)) then
		return
	end
	-- A Battle.net whisper: only kept for the key that answers (its id, its name as the game gave it).
	if kind == "bnwhisper" then
		bnID = Clean(bnID)
		if bnID then ns.last = { kind = kind, bnID = bnID, sender = Clean(sender), at = GetTime() } end
		return
	end
	local line = { kind = kind, event = event, text = Clean(text), sender = Clean(sender), who = ns.Who(sender),
		guid = Clean(guid), lineID = Clean(lineID), at = GetTime() }
	if type(line.text) ~= "string" then return end
	if kind == "system" then
		-- Someone of your guild comes online (the game's own line).
		local name = ONLINE and line.text:match(ONLINE)
		name = name and ns.Who(name:match("^([^:]+)"))
		if not (name and InGuild(name)) then return end
		line.kind, line.who, line.arrival = "guild", name, true
	else
		if not line.who then return end
		-- (by the character itself: a name may carry a family name the game's own does not)
		line.me = (line.guid ~= nil and line.guid == Clean(Safe(UnitGUID, "player"))) or line.who == ns.Me()
		if kind == "channel" then line.channel = Clean(baseChannel) or Clean(channel) end
		if not line.me and kind ~= "near" and kind ~= "channel" and kind ~= "achievement" then
			ns.last = line
		end
	end
	ns.Heard.Fire(line)
end

-- Answering --------------------------------------------------------------------------------------------------

-- A private message to someone: in the messages window when it is on, else in the chat.
function ns.Whisper(name)
	if not name then return end
	if ns.On("messagesWindow") then return ns.ToggleMessages(name, true) end
	if U.UsingPad() then return ns.PadWrite("/w " .. name .. " ") end
	U.Whisper(name)
end

-- The same to a Battle.net friend (its id; its name as the game gave it, for the chat).
local function WhisperBattleNet(bnID, name)
	if ns.On("messagesWindow") then return ns.ToggleMessages("BN:" .. bnID, true) end
	if name and ChatFrame_SendBNetTell then ChatFrame_SendBNetTell(name) end
end

-- Each chat's slash (by the game's chat type), to answer where a line was said; the others answer privately.
ns.SLASH = { GUILD = "/g ", OFFICER = "/o ", PARTY = "/p ", PARTY_LEADER = "/p ", RAID = "/raid ", RAID_LEADER = "/raid ",
	RAID_WARNING = "/raid ", INSTANCE_CHAT = "/i ", INSTANCE_CHAT_LEADER = "/i " }

-- Words written in the chat's line (a click on a greeting, a reply): sent only by your own Enter, never by a stray
-- click.
function ns.OpenChatLine(text)
	-- (a controller has no keyboard for the game's line: the words asked for, then sent; Lines.lua)
	if U.UsingPad() and ns.PadWrite(text) then return end
	local open = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
	if open and text and text ~= "" then open(text, SELECTED_DOCK_FRAME or DEFAULT_CHAT_FRAME) end
end

-- The chat's line opened to answer where a line was said (privately for a public channel or the street).
function ns.Answer(line)
	if not line then return end
	if line.kind == "bnwhisper" then return WhisperBattleNet(line.bnID, line.sender) end
	if line.kind == "whisper" or line.kind == "channel" or line.kind == "near" then return ns.Whisper(line.sender) end
	ns.OpenChatLine(ns.SLASH[ns.CHAT_TYPE[line.kind] or ""])
end

-- The chat's plumbing, the same for every file ---------------------------------------------------------------

-- Every chat window: { { index, frame } }, the game's ten, then the whispers it opened apart.
function ns.ChatWindows()
	local list, seen = {}, {}
	for index = 1, NUM_CHAT_WINDOWS or 10 do
		local frame = _G["ChatFrame" .. index]
		if type(frame) == "table" then list[#list + 1], seen[frame] = { index = index, frame = frame }, true end
	end
	for _, name in ipairs(type(CHAT_FRAMES) == "table" and CHAT_FRAMES or {}) do
		local frame = _G[name]
		local index = type(frame) == "table" and not seen[frame] and frame.GetID and frame:GetID()
		if type(index) == "number" then list[#list + 1], seen[frame] = { index = index, frame = frame }, true end
	end
	return list
end

-- Lines as the chat draws them, in a window of ours: its self.list (the wheel scrolls; list:Wheel(delta) for a controller's
-- stick, a window's pad.wheel), and self.empty, what it says without any. most: the lines it holds. Placed by its window.
function ns.LineList(window, most, empty)
	local Skin = W.Skin
	local list = CreateFrame("ScrollingMessageFrame", nil, window)
	list:SetFontObject(Skin.FontFor("ChatFontNormal"))
	list:SetJustifyH("LEFT")
	list:SetFading(false)
	list:SetMaxLines(most)
	function list:Wheel(delta)
		if delta > 0 then self:ScrollUp() else self:ScrollDown() end
		return true
	end
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", list.Wheel)
	window.list = list
	window.empty = Skin.Empty(list, empty)
	return list
end

-- A filter on a chat event (wherever this game keeps the function).
function ns.AddFilter(event, fn)
	local add = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
	if add then pcall(add, event, fn) end
end

-- A click on an addon's link: the game hands them over through its registry, older games through SetItemRef;
-- heard by both, each listener told once.
local linkListeners, lastLink, lastLinkAt = {}, nil, -math.huge
local function HeardLink(link)
	if type(link) ~= "string" or U.IsSecret(link) then return end
	if link == lastLink and GetTime() - lastLinkAt < 0.3 then return end
	lastLink, lastLinkAt = link, GetTime()
	for _, listener in ipairs(linkListeners) do listener(link) end
end
function ns.OnLink(listener)
	if not linkListeners[1] then
		if EventRegistry and EventRegistry.RegisterCallback then
			EventRegistry:RegisterCallback("SetItemRef", function(_, link) HeardLink(link) end, {})
		end
		if SetItemRef then hooksecurefunc("SetItemRef", HeardLink) end
	end
	linkListeners[#linkListeners + 1] = listener
end

-- A link clicked in one of Wanderer's own windows (the messages, the hidden lines). Never the game's SetItemRef from
-- here: called by an addon, the game forbids part of what it does and blames the addon. Shift: in the answer line being written, else the chat's box;
-- Ctrl: tried on; a name: Wanderer's own click (ns.WatchNames); an addon's link: its listeners; an item, a spell,
-- a quest...: the game's link tooltip, a second click on the same one closes it.
local TOOLTIP_LINKS = { item = true, spell = true, quest = true, enchant = true, achievement = true, talent = true,
	currency = true, currencyinfo = true, trade = true, outfit = true }
function ns.ClickLink(link, text, button, owner)
	if type(link) ~= "string" or U.IsSecret(link) then return end
	local kind = link:match("^([^:]+)")
	if kind == "BNplayer" then return end
	if kind == "player" then
		-- (a right click: the game's own menu of a name in the chat, Report included, as on a chat line; a plain
		-- left click whispers, unless ns.WatchNames has opened the messages window on it already)
		local who = ns.ParsePlayerLink and ns.ParsePlayerLink(link)
		if not who then return end
		if button == "RightButton" then
			if _G.FriendsFrame_ShowDropdown then Safe(_G.FriendsFrame_ShowDropdown, who.full, true, who.lineID, who.chatType, owner) end
		elseif button == "LeftButton" and not (IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown())
			and not ns.On("messagesWindow") then
			ns.Whisper(who.full)
		end
		return
	end
	if IsShiftKeyDown() then
		-- (the messages' answer line first, when you are writing in it)
		if ns.MessagesInsert and ns.MessagesInsert(text) then return end
		if type(text) == "string" then U.ChatInsert(text) end
		return
	end
	if IsControlKeyDown() and (kind == "item" or kind == "outfit") then
		local dress = _G.DressUpLink or _G.DressUpItemLink
		if dress then Safe(dress, type(text) == "string" and text or link) end
		return
	end
	if kind == "addon" then return HeardLink(link) end
	-- (what only the game may open, an invitation to a community or a guild...: the line given to the chat's window,
	-- where its click is the game's own)
	if not TOOLTIP_LINKS[kind] then
		local frame = _G.DEFAULT_CHAT_FRAME or _G.ChatFrame1
		if frame and frame.AddMessage and type(text) == "string" then frame:AddMessage(L.LINK_IN_CHAT:format(text)) end
		return
	end
	local tip = _G.ItemRefTooltip
	if not (tip and tip.SetHyperlink) then return end
	if tip:IsShown() and tip.wandererLink == link then
		tip:Hide()
		return
	end
	-- (placed by Wanderer, beside the mouse: the game places this tooltip only through its own SetItemRef)
	tip:SetOwner(UIParent, "ANCHOR_NONE")
	tip:ClearAllPoints()
	local x, y = W.Skin.CursorPoint()
	local scale = UIParent:GetEffectiveScale()
	if x and y and scale and scale > 0 then
		tip:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / scale + 16, y / scale + 16)
	else
		tip:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
	if tip.SetClampedToScreen then tip:SetClampedToScreen(true) end
	if pcall(tip.SetHyperlink, tip, link) then
		tip.wandererLink = link
		tip:Show()
	end
end

-- A chat's color ("GUILD", "CHANNEL2"): r, g, b, nil when the game does not say it.
function ns.ChatColor(chatType)
	local info = type(ChatTypeInfo) == "table" and chatType and ChatTypeInfo[chatType]
	if type(info) ~= "table" then return nil end
	local r, g, b = Clean(info.r), Clean(info.g), Clean(info.b)
	if type(r) ~= "number" then return nil end
	return r, g or 1, b or 1
end

-- Whether a line shown (its color, the id of its chat when the game gives it) is of one of these chats: by the
-- id when both are known, else by the color.
function ns.IsChatType(chatTypes, r, g, b, id)
	local types = type(ChatTypeInfo) == "table" and ChatTypeInfo or {}
	for _, chatType in ipairs(chatTypes) do
		local info = types[chatType]
		if type(info) == "table" then
			if id ~= nil and info.id ~= nil then
				if info.id == id then return true end
			elseif r ~= nil and info.r == r and info.g == g and info.b == b then
				return true
			end
		end
	end
	return false
end

-- The chat's line being written in now (the game's own, wherever this game keeps it), or nil.
function ns.ActiveEditBox()
	local util = ChatFrameUtil
	local box = util and util.GetActiveWindow and Safe(util.GetActiveWindow)
	if not box and ChatEdit_GetActiveWindow then box = Safe(ChatEdit_GetActiveWindow) end
	return type(box) == "table" and box or nil
end

function WandererChat_Reply() if ns.ready then ns.Answer(ns.last) end end
function WandererChat_ToggleMessages() if ns.ready then ns.ToggleMessages() end end

-- Start ------------------------------------------------------------------------------------------------------

function ns.Refresh()
	if not ns.ready then return end
	MoveSettings()
	if guildStale and ns.On() then ReadGuild() end
	ns.RefreshComfort()
	-- (the window or the chat switched off: it closes, its answers would no longer arrive)
	if not ns.On("messagesWindow") then ns.HideMessages() end
	ns.RefreshMessages()
	ns.RefreshChatWhisperButton()
	ns.RefreshTabs()
	ns.RefreshHolder()
	if ns.RefreshGlass then ns.RefreshGlass() end
end

BINDING_HEADER_WANDERERCHAT = "Wanderer: " .. W.ModuleName("chat")
BINDING_NAME_WANDERERCHAT_MESSAGES = L.BINDING_MESSAGES
BINDING_NAME_WANDERERCHAT_REPLY = L.BINDING_REPLY
-- (Wanderer's own name for it, before the chat moved: a key chosen then still opens the messages, hidden from the
-- list; MoveFormerKeys gives that key to the one listed)
BINDING_NAME_WANDERER_MESSAGES = L.BINDING_MESSAGES_FORMER

-- A key still on the former binding: moved to the listed one, out of a fight, so the list shows it once.
local function MoveFormerKeys()
	if not (GetBindingKey and SetBinding and SaveBindings) then return end
	if InCombatLockdown and InCombatLockdown() then return U.AfterFight("chat former keys", MoveFormerKeys) end
	local keys = { Safe(GetBindingKey, "WANDERER_MESSAGES") }
	local moved = false
	for _, key in ipairs(keys) do
		if type(key) == "string" and key ~= "" and Safe(SetBinding, key, "WANDERERCHAT_MESSAGES") then moved = true end
	end
	if moved then Safe(SaveBindings, GetCurrentBindingSet and GetCurrentBindingSet() or 1) end
end

local DUMP_DELAY = 8 -- seconds before /wchat dump looks at everything (the fading followed for 40)

-- At login: everything set up, then every line heard.
local function Start()
	MoveIn()
	MoveSettings()
	MoveFormerKeys()
	SLASH_WANDERERCHAT1 = "/wchat"
	SlashCmdList.WANDERERCHAT = function(words)
		-- (/wchat dump: what is drawn over the chat, written for a look after a /reload)
		-- (taken a few seconds later: the line to write closed, the mouse away, the chat back at rest as it fades)
		if type(words) == "string" and strtrim(words):lower() == "dump" and ns.GlassDump then
			W.Print(L.DUMP_SOON:format(40))
			-- (the guild's lines followed so far: written at once, before anything new comes)
			WandererChatAccountDB = type(WandererChatAccountDB) == "table" and WandererChatAccountDB or {}
			WandererChatAccountDB.guildTrace = ns.TraceLines()
			-- (then a look every 2 seconds for 40 seconds: the lines fading, as they fade)
			local samples = {}
			for at = 0, 40, 2 do
				C_Timer.After(at, function()
					if ns.GlassSample then for _, line in ipairs(ns.GlassSample(at)) do samples[#samples + 1] = line end end
					if at == DUMP_DELAY then ns.GlassDump() end
					if at == 40 then
						WandererChatAccountDB = WandererChatAccountDB or {}
						WandererChatAccountDB.glassSamples = samples
						W.Print(L.DUMP_DONE:format(#samples))
					end
				end)
			end
			return
		end
		-- (/wchat search: the search over the chat in view; the chat off: its page, as /wchat alone)
		if type(words) == "string" and strtrim(words):lower() == "search" and ns.On() then return ns.OpenSearch() end
		ns.ToggleMessages()
	end
	-- (the guild's lines followed for the dump: what you send there, and each window's filters reached; first of ours)
	local function Sent(text, chatType)
		if (chatType == "GUILD" or chatType == "OFFICER") and type(text) == "string" and not U.IsSecret(text) then
			ns.Trace(("sent %s, %d letters"):format(chatType, #text))
			ns.TraceLook(text)
		end
	end
	local modern = C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" and C_ChatInfo.SendChatMessage or nil
	if modern then hooksecurefunc(C_ChatInfo, "SendChatMessage", Sent) end
	if type(_G.SendChatMessage) == "function" and _G.SendChatMessage ~= modern then
		hooksecurefunc("SendChatMessage", Sent)
	end
	for _, event in ipairs({ "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER" }) do
		ns.AddFilter(event, function(frame, _, _, _, ...)
			local name = type(frame) == "table" and frame.GetName and frame:GetName()
			ns.Trace(("filters of %s, line %s"):format(tostring(name), tostring(Clean(select(9, ...)))))
			return false
		end)
	end
	-- (glass first: the lines of before, put back by the comforts, come dressed)
	if ns.InitGlass then ns.InitGlass() end
	if ns.InitBubbles then ns.InitBubbles() end
	ns.InitComfort()
	ns.InitMessages()
	ns.InitTabs()
	ns.InitHighlight()
	ns.InitHolder()
	ns.InitAlerts()
	ns.InitMoments()
	ns.InitChannels()
	ns.InitSocial()
	ns.InitQuiet()
	ns.ready = true
	-- For the other addons (Wanderer's ChatInsert asks first): a link put in the messages' answer line while you
	-- write in it, true when it went there. (Chat off: false, the game's chat box takes it.)
	-- ReadAd(text): a group sought (Channels.lua); Who(name, done): a /who on one name, asked once (Messages.lua);
	-- Heard(fn): every public channel line and whisper the chat kept (fn(line), as Heard fires them), false while the chat is off.
	_G.WandererChat = {
		Insert = function(text) return ns.On() and ns.MessagesInsert(text) or false end,
		ReadAd = function(text) return ns.ReadAd(text) end,
		Who = function(name, done) return ns.On() and ns.AskWho(name, done) or false end,
		Active = function() return ns.On() end,
		-- (your private note on a player, the one of its name card, for the Guilds module's member card: by guid, else by name)
		Note = function(name, guid)
			name = type(name) == "string" and (name:match("^([^%-]+)") or name) or nil
			return ns.PlayerNote({ name = name, guid = guid })
		end,
		SetNote = function(name, guid, text)
			name = type(name) == "string" and (name:match("^([^%-]+)") or name) or nil
			return ns.SetPlayerNote({ name = name, guid = guid }, text)
		end,
		-- (Wanderer's card, with a controller; the chat off: its page, where it is turned on)
		OpenLines = function() if ns.On() then ns.OpenLines() else W.OpenOptions("module:chat") end end,
		Heard = function(fn)
			if type(fn) == "function" then ns.Heard.On(function(line) if line.kind == "channel" or line.kind == "whisper" then fn(line) end end) end
		end,
	}
	-- (the tabs renamed, opened or closed: the Wanderer tab looked for again)
	for _, name in ipairs({ "FCF_OpenNewWindow", "FCF_Close", "FCF_SetWindowName" }) do
		if _G[name] then hooksecurefunc(name, TabsChanged) end
	end
	local readSoon = U.Debounce(1, ReadGuild)
	local events = CreateFrame("Frame")
	events:RegisterEvent("GUILD_ROSTER_UPDATE")
	events:RegisterEvent("PLAYER_GUILD_UPDATE")
	events:RegisterEvent("UPDATE_CHAT_WINDOWS")
	events:SetScript("OnEvent", function(_, event)
		if event == "UPDATE_CHAT_WINDOWS" then return TabsChanged() end
		-- (often, while the guild's window is open: once for a burst)
		readSoon()
	end)
	U.AskGuildRoster()
	ReadGuild()
	local heard = CreateFrame("Frame")
	for chatEvent in pairs(ns.KINDS) do pcall(heard.RegisterEvent, heard, chatEvent) end
	heard:SetScript("OnEvent", OnEvent)
end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	ns.Heard, ns.GuildRead = U.Signal(), U.Signal()
	ONLINE = U.FormatPattern(ERR_FRIEND_ONLINE_SS or "|Hplayer:%s|h[%s]|h has come online.")
	W.RegisterModule({
		key = "chat",
		addon = ADDON,
		slash = "/wchat",
		title = W.ModuleName("chat"),
		news = L.NEWS_LINES,
		defaults = ns.DEFAULTS,
		ranges = { ["chat.fontSize"] = { ns.GAME_SIZE, 24, 1 } },
		launcher = {
			label = function() return ns.MessagesLabel() end,
			open = function() ns.ToggleMessages() end,
			shown = function() return ns.On("messagesWindow") end,
			attention = function() return ns.On("messagesWindow") and ns.UnreadMessages() > 0 end,
		},
		refresh = ns.Refresh,
		options = ns.Options,
	})
	local login = CreateFrame("Frame")
	login:RegisterEvent("PLAYER_LOGIN")
	login:SetScript("OnEvent", function(self)
		self:UnregisterEvent("PLAYER_LOGIN")
		Start()
	end)
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
