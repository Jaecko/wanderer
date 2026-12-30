local ADDON, ns = ...
local L = ns.L

-- Wanderer's guild window (/wguild, the game's guild key, Wanderer's menu): the guild's name, how many are online,
-- your rank, what changed since your last visit; the message of the day under it (a web address in it: a click copies
-- it); four pages: Members, Journal, The guild, Officers (only with a rank that does something). The game's own window
-- stays one click away ("Game window"), and a button in it comes back here. Not in a guild: said, with the game's
-- window to find one.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local WIDTH, HEIGHT = 980, 640
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 760, 480, 1500, 1100
local MOTD_ROOM = 28 -- the message of the day's line, between the chips and the tabs

local window
local current = "members"
local pages = {}
local TABS = { "members", "log", "guild", "raids", "bank", "officers" }

-- (the family's common start: settings, the switch, "turned off" said as every addon says it)
local kit = W.ModuleKit and W.ModuleKit("guild") or {}
ns.Settings, ns.On = kit.Settings or function() return nil end, kit.On or function() return false end
local SayOff = kit.SayOff or function() end

function ns.Window() return window end
function ns.WindowShown() return window ~= nil and window:IsShown() end
function ns.CurrentTab() return current end

local function Officer() return ns.Guild().can.officer end

local function Draw()
	if not (window and window:IsShown()) then return end
	ns.DrawHeading()
	local inGuild = ns.InGuild()
	window.none:SetShown(not inGuild)
	window.find:SetShown(not inGuild)
	window.tabs:SetShown(inGuild)
	window.rule:SetShown(inGuild)
	for key, page in pairs(pages) do page:SetShown(inGuild and key == current) end
	if not inGuild then return end
	if current == "members" then ns.DrawMembers() else ns.DrawPage(current) end
end
ns.DrawWindow = Draw
local drawSoon
function ns.DrawSoon() if drawSoon then drawSoon() else Draw() end end
function ns.LogChanged() ns.DrawSoon() end

function ns.ShowTab(name)
	if not pages[name] or (name == "officers" and not Officer()) then name = "members" end
	current = name
	if not window then return end
	for key, page in pairs(pages) do page:SetShown(key == name) end
	window.tabs:Select(name)
	if pages[name].Fit then pages[name]:Fit() end
	Draw()
end

-- The message of the day does not fit on its line above the pages.
function ns.MotdCut()
	local text = window and window.motd and window.motd.text
	return text and text.IsTruncated and U.Clean(text:IsTruncated()) and true or false
end

-- The tabs as your rank wants them (Officers only with a rank that does something).
local function Tabs()
	local list = { { "members", L.TAB_MEMBERS }, { "log", L.TAB_LOG }, { "guild", L.TAB_GUILD } }
	list[#list + 1] = { "raids", L.TAB_RAIDS }
	list[#list + 1] = { "bank", L.TAB_BANK }
	if Officer() then list[#list + 1] = { "officers", L.TAB_OFFICERS } end
	return list
end
local tabsFor
local function SetTabs()
	local wanted = Officer() and "o" or "m"
	if tabsFor == wanted then return end
	tabsFor = wanted
	window.tabs:SetList(Tabs())
	window.tabs:Select(current)
	if current == "officers" and wanted ~= "o" then ns.ShowTab("members") end
end

-- The heading ----------------------------------------------------------------------------------------------------------

-- The rule under the tabs (the pages hang from it), under the message of the day's line when there is one.
local function PlaceRule(room)
	window.motdRoom = room
	window.rule:ClearAllPoints()
	window.rule:SetPoint("TOPLEFT", window, "TOPLEFT", window.margin, -(window.top + room + 34))
	window.rule:SetPoint("RIGHT", window, "RIGHT", -window.margin, 0)
end

function ns.DrawHeading()
	if not window then return end
	local guild = ns.Guild()
	window.title:SetText(guild.name or L.NO_GUILD_TITLE)
	local chips = window.chips
	if guild.name then
		-- (nobody read yet: no zeros)
		chips.online:Set(ns.Members()[1] and L.CHIP_ONLINE:format(guild.online or 0, guild.total or 0) or nil, "green")
		chips.rank:Set(guild.rank and L.CHIP_RANK:format(guild.rank) or nil, "gold")
		local since, at = ns.Since()
		chips.news:Set(at and since[1] and U.Plural(#since, L.CHIP_NEWS_ONE, L.CHIP_NEWS) or nil, "blue")
		window.tabs:SetBadge("log", since[1] and #since or nil, "blue")
	else
		for _, chip in pairs(chips) do chip:Set(nil) end
	end
	local previous
	for _, key in ipairs({ "online", "rank", "news" }) do
		local chip = chips[key]
		chip:ClearAllPoints()
		if chip:IsShown() then
			if previous then chip:SetPoint("LEFT", previous, "RIGHT", 6, 0)
			elseif window.gameLook then chip:SetPoint("TOPLEFT", window, "TOPLEFT", window.margin, -31)
			else chip:SetPoint("TOPLEFT", window.title, "BOTTOMLEFT", 0, -10) end
			previous = chip
		end
	end
	-- The message of the day, one line (whole under the mouse; a web address in it copied by a click).
	local motd = guild.name and guild.motd or ""
	window.motd:SetShown(motd ~= "")
	window.motd.text:SetText(motd)
	window.motd.address = ns.Address(motd)
	-- (its room kept while the guild is still being read: the pages move once at most)
	local room = (motd ~= "" or ns.RosterWaiting()) and MOTD_ROOM or 0
	if room ~= window.motdRoom then
		PlaceRule(room)
		if pages[current] and pages[current].Fit and pages[current]:IsShown() then pages[current]:Fit() end
	end
	SetTabs()
end

-- The window -------------------------------------------------------------------------------------------------------------

local function Build(self)
	window = self
	local margin = self.margin
	self.title:SetSize(420, 20)
	self.title:SetWordWrap(false)
	local gameLook = Skin.GameWindows()
	self.gameLook = gameLook
	-- The game's own window, on the right (the cog and the cross after it).
	self.game = Skin.SmallButton(self, Skin.GlyphText("move", "label") .. " " .. L.GAME_WINDOW, function() ns.OpenGameSaid() end, L.GAME_WINDOW_TIP)
	if gameLook and (self.help or self.cog) then self.game:SetPoint("RIGHT", self.help or self.cog, "LEFT", -6, 0)
	else self.game:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(margin + 54), -margin + 2) end
	ns.GameButton(self.game, "WandererGuildsGameOpener")
	self.chips = {
		online = Skin.Chip(self, L.CHIP_ONLINE_TIP, function() ns.ShowTab("members") end),
		rank = Skin.Chip(self, L.CHIP_RANK_TIP),
		news = Skin.Chip(self, L.CHIP_NEWS_TIP, function() ns.ShowTab("log") end),
	}
	-- The message of the day, ten under the chips (DrawHeading places those).
	local top = gameLook and 58 or margin + 72
	self.top = top
	local motd = CreateFrame("Button", nil, self)
	motd:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -top)
	motd:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	motd:SetHeight(22)
	-- (the kit's card under the words, which are its own: they stand over its ground)
	local band = Skin.Panel(motd)
	band:SetAllPoints()
	motd.ground = band.ground
	motd.bar = band:CreateTexture(nil, "ARTWORK")
	motd.bar:SetPoint("TOPLEFT")
	motd.bar:SetPoint("BOTTOMLEFT")
	motd.bar:SetWidth(2)
	motd.bar:SetColorTexture(Skin.RGB("gold", 0.8))
	motd.label = Skin.Caps(band, L.MOTD, "kicker")
	motd.label:SetPoint("LEFT", motd, "LEFT", 10, 0)
	motd.text = Skin.Text(band, "GameTooltipText", "text")
	motd.text:SetJustifyH("LEFT")
	motd.text:SetWordWrap(false)
	motd.text:SetPoint("LEFT", motd.label, "RIGHT", 10, 0)
	motd.text:SetPoint("RIGHT", motd, "RIGHT", -8, 0)
	motd:SetScript("OnClick", function(button)
		if button.address then
			Skin.Play("click")
			ns.CopyAddress(button.address)
		end
	end)
	Skin.Tooltip(motd, function(button)
		local text = ns.Guild().motd or ""
		if button.address then return { L.MOTD, { text, Skin.RGB("text") }, { L.MOTD_COPY, Skin.RGB("muted") } } end
		return { L.MOTD, { text, Skin.RGB("text") } }
	end, "ANCHOR_BOTTOM")
	self.motd = motd
	-- The tabs, over a thin rule.
	local rule = Skin.Rule(self)
	self.rule = rule
	PlaceRule(MOTD_ROOM)
	self.tabs = Skin.Tabs(self, Tabs(), function(name) ns.ShowTab(name) end)
	self.tabs:SetPoint("BOTTOMLEFT", rule, "TOPLEFT", 0, 0)
	for _, name in ipairs(TABS) do
		local page = CreateFrame("Frame", nil, self)
		page:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -12)
		page:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
		page:Hide()
		pages[name] = page
	end
	ns.BuildMembers(pages.members)
	ns.BuildPages(pages)
	ns.BuildRaids(pages.raids)
	ns.BuildBank(pages.bank)
	-- Not in a guild.
	self.none = Skin.Empty(self, L.NO_GUILD)
	self.none:ClearAllPoints()
	self.none:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -((self.bodyTop or margin + 44) + Skin.EMPTY_TOP))
	self.none:SetPoint("TOPRIGHT", self, "TOPRIGHT", -margin, -((self.bodyTop or margin + 44) + Skin.EMPTY_TOP))
	self.find = Skin.Button(self, L.FIND_GUILD, function() ns.OpenGameSaid() end, "main")
	self.find:Fit()
	self.find:SetPoint("TOP", self.none, "BOTTOM", 0, -14)
	ns.GameButton(self.find, "WandererGuildsGameFind")
	self:HookScript("OnShow", function()
		ns.Ask()
		ns.AskGameLog()
		ns.ShowTab(current)
	end)
	self:HookScript("OnHide", function()
		ns.VisitDone()
		Skin.CancelAsk()
		ns.CloseSheet()
	end)
end

local function Lay()
	for _, page in pairs(pages) do
		if page.Fit and page:IsShown() then page:Fit() end
	end
	Draw()
end

local function Create()
	Skin.Window({ name = "WandererGuildsWindow", kicker = L.GUILD, title = "", titleFont = "GameFontNormalLarge", settings = "module:guild",
		help = L.HELP_TIP, helpPad = L.HELP_TIP_PAD, point = { "TOPLEFT", UIParent, "TOPLEFT", 60, -110 }, save = "guildPos", key = "guild",
		sounds = { "IG_CHARACTER_INFO_OPEN", "IG_CHARACTER_INFO_CLOSE" },
		width = WIDTH, height = HEIGHT, minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		Build = Build,
		Layout = Lay,
	})
end

function ns.Toggle()
	if not ns.On() then return SayOff() end
	if not window then Create() end
	window:Toggle()
end

function ns.Open(tab)
	if not ns.On() then return SayOff() end
	if tab then current = tab end
	if not window then Create() end
	window:Open()
	ns.ShowTab(current)
end

-- Init -------------------------------------------------------------------------------------------------------------------

BINDING_HEADER_WANDERERGUILDS = "Wanderer: " .. W.ModuleName("guild")
BINDING_NAME_WANDERERGUILDS_TOGGLE = L.GUILD
-- (the key does nothing before Init has passed Wanderer's API check)
function WandererGuilds_Toggle() if ns.ready then ns.Toggle() end end

-- The addon turned on or off (from the settings' own box too).
local function Refresh()
	if not ns.On() and window then window:Hide() end
	-- (turned on again: the guild read at last, Roster.lua reads nothing while it is off)
	if ns.On() and ns.ReadSoon and not ns.Members()[1] then
		ns.Ask()
		ns.ReadSoon()
	end
	ns.RefreshGameButton()
	ns.PlaceKey()
	Draw()
end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	drawSoon = U.Debounce(0.1, Draw)
	W.RegisterModule({
		key = "guild",
		addon = ADDON,
		slash = "/wguild",
		title = W.ModuleName("guild"),
		news = L.NEWS_LINES,
		defaults = { enabled = true, takeKey = true, gameButton = true, log = true, showOffline = true, idleDays = 30, promoteDays = 14,
			-- (sharing with the guild: off until the player turns it on; then each part, all on; raids off)
			share = false, shareMain = true, shareGear = true, shareSheet = true, shareKeys = true, shareQuests = true, shareRecipes = true, shareBank = true,
			raid = false, roles = "", grid = ("0"):rep(42) },
		launcher = {
			label = L.GUILD,
			open = function() ns.Toggle() end,
			count = function() local guild = ns.Guild() return guild.name and guild.online or nil end,
		},
		refresh = Refresh,
		options = function(o)
			local enabled = o.Checkbox("guild", "enabled", L.MODULE_SWITCH:format(W.ModuleName("guild")), L.ENABLE_DESC, Refresh)
			local on = o.IsOn("guild", "enabled")
			o.Under(o.Button(L.GUILD, L.OPEN, L.OPEN_DESC, function()
				o.CloseSettings()
				ns.Open()
			end), enabled, on)
			o.Under(o.Checkbox("guild", "takeKey", L.TAKE_KEY, L.TAKE_KEY_DESC, function() ns.PlaceKey() end), enabled, on)
			o.Under(o.Checkbox("guild", "gameButton", L.GAME_BUTTON, L.GAME_BUTTON_DESC, function() ns.RefreshGameButton() end), enabled, on)
			o.Under(o.Checkbox("guild", "log", L.LOG_OPTION, L.LOG_OPTION_DESC, function() ns.DrawSoon() end), enabled, on)
			-- Sharing with the guild, and each of its parts.
			o.Header(L.SECTION_SHARE)
			local share = o.Checkbox("guild", "share", L.SHARE, L.SHARE_DESC, function() ns.Hello(true) ns.DrawSoon() end)
			o.Under(share, enabled, on)
			local sharing = on and o.IsOn("guild", "share")
			-- (two of them are another addon's to know: greyed without it, said why)
			local needs = { shareQuests = { "quests", "WandererQuests", L.MODULE_NEEDED:format(W.ModuleName("quests")) }, shareRecipes = { "professions", "WandererProfessions", L.MODULE_NEEDED:format(W.ModuleName("professions")) } }
			for _, part in ipairs({ "shareMain", "shareGear", "shareSheet", "shareKeys", "shareQuests", "shareRecipes", "shareBank" }) do
				local key = part:upper():gsub("SHARE", "SHARE_")
				local row = o.Under(o.Checkbox("guild", part, L[key], L[key .. "_DESC"], function() ns.CardChanged() end), share, sharing)
				local need = needs[part]
				if need then
					o.Needs(row, function()
						local settings = W.Settings(need[1])
						return rawget(_G, need[2]) ~= nil and settings and settings.enabled and true or false
					end, need[3])
				end
			end
		end,
	})
	SLASH_WANDERERGUILDS1 = "/wguild"
	SlashCmdList.WANDERERGUILDS = function() ns.Toggle() end
	ns.Changed.On(function() ns.DrawSoon() if ns.DrawSheet then ns.DrawSheet() end end)
	ns.InitRoster()
	ns.InitShare()
	local gameLog = CreateFrame("Frame")
	pcall(gameLog.RegisterEvent, gameLog, "GUILD_EVENT_LOG_UPDATE")
	gameLog:SetScript("OnEvent", function() ns.ReadGameLog() end)
	-- (the calendar's events, asked by the guild's page: they come a moment later)
	local calendar = CreateFrame("Frame")
	pcall(calendar.RegisterEvent, calendar, "CALENDAR_UPDATE_EVENT_LIST")
	pcall(calendar.RegisterEvent, calendar, "CALENDAR_UPDATE_GUILD_EVENTS")
	calendar:SetScript("OnEvent", function() ns.DrawSoon() end)
	-- (one of your blacklist whispering you: said)
	local whispers = CreateFrame("Frame")
	pcall(whispers.RegisterEvent, whispers, "CHAT_MSG_WHISPER")
	whispers:SetScript("OnEvent", function(_, _, _, sender)
		sender = U.Clean(sender)
		if ns.On() and type(sender) == "string" then ns.BannedSeen(sender, "BANNED_WHISPER") end
	end)
	-- For the other addons of the family: a character's main ("Alt of Kaelis"), the members online between two levels, the
	-- members page narrowed to them. Nothing when Guild is off.
	_G.WandererGuilds = {
		MainLine = function(name) return ns.On() and ns.MainLine(name) or nil end,

		CountBetween = function(low, high) return ns.On() and ns.CountBetween(low, high) or nil end,
		-- (the members who know a recipe, by its spell id; who has quests in a dungeon, by its name)
		Crafters = function(spell) return ns.On() and ns.Crafters(spell) or {} end,
		-- (the piece a member who shares their gear wears there: "item:..." or nil; the Adventures module's loot page)
		GearOf = function(name, slot)
			local member = ns.On() and ns.Member(name)
			local card = member and ns.Card(member.full)
			local item = card and card.gear and card.gear[slot]
			return item and ("item:" .. item) or nil
		end,
		QuestCountByName = function(name) return ns.On() and ns.QuestCountByName(name) or 0 end,
		ShowLevels = function(low, high) if ns.On() then ns.ShowLevels(low, high) end end,
	}
	ns.WatchGameWindow()
	ns.ready = true
	ns.WatchKeys()
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
