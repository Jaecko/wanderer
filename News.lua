local _, ns = ...
local L = ns.L

-- What's new: after an update (a new release, not every build), once, a small card tells the few key points
-- of the new version (in the player's language), with a button to read everything (the News page of the
-- settings window). Never on the very first launch: the welcome screen comes then. Never in a fight, never
-- over the welcome or another addon's first window.

local U = ns.Util

local WIDTH, MIN_WIDTH, MAX_WIDTH = 440, 340, 720
local POINTS = 4 -- the key points told on the card
local SHOW_DELAY = 3
local ICON = "Interface\\Icons\\INV_Misc_Note_06"
local MIN_LEAD = 12 -- (a lead shorter than this says too little: the whole line instead)

local window, told -- (the sections the card tells)
local points = {}

-- An installed addon's version and release: 0.33.12 and 0.33.13 are both "0.33" (its news show once per
-- release, never at every build).
local function VersionOf(addon) return U.AddonMeta(addon, "Version") or "?" end
local function ReleaseOf(addon) return VersionOf(addon):match("^(%d+%.%d+)") or VersionOf(addon) end
local function Release() return ReleaseOf("Wanderer") end

local function Lines(text)
	local lines = {}
	for line in (text or ""):gmatch("[^\n]+") do lines[#lines + 1] = line end
	return lines
end

-- The news of Wanderer, then of each installed extension (spec.addon, spec.news): { addon, name, version,
-- lines, new } (new: not seen yet). onlyNew: those not seen yet only.
function ns.NewsSections(onlyNew)
	local sections = {}
	local function Add(addon, name, text, new)
		local lines = Lines(text)
		if lines[1] and (new or not onlyNew) then
			sections[#sections + 1] = { addon = addon, name = name, version = VersionOf(addon), lines = lines, new = new }
		end
	end
	Add("Wanderer", L.ADDON_TITLE, L.NEWS_LINES, ns.root ~= nil and ns.root.seenVersion ~= Release())
	local seen = ns.root and type(ns.root.seenNews) == "table" and ns.root.seenNews or {}
	for _, extension in ipairs(ns.EXTENSIONS or {}) do
		if extension.addon and extension.news then
			local name = U.AddonMeta(extension.addon, "Title") or extension.title or extension.addon
			Add(extension.addon, name, extension.news, seen[extension.addon] ~= ReleaseOf(extension.addon))
		end
	end
	return sections
end

-- A line's key point: its words before the first colon (what it is about), else the whole line.
local COLONS = { ": ", " :", "\239\188\154" } -- (and the full width colon of Chinese)
function ns.NewsLead(line)
	local cut
	for _, colon in ipairs(COLONS) do
		local at = line:find(colon, 1, true)
		if at and (not cut or at < cut) then cut = at end
	end
	if not cut then return line end
	local lead = line:sub(1, cut - 1):gsub("[%s\194\160]+$", "")
	return #lead >= MIN_LEAD and lead or line
end

-- Seen: Wanderer's release and every installed extension's (the card closed, or the News page of the settings read).
local function Seen()
	ns.root.seenVersion = Release()
	ns.root.seenNews = type(ns.root.seenNews) == "table" and ns.root.seenNews or {}
	for _, extension in ipairs(ns.EXTENSIONS or {}) do
		if extension.addon then ns.root.seenNews[extension.addon] = ReleaseOf(extension.addon) end
	end
end
ns.NewsSeen = Seen

-- (seen once hidden: the OnHide hook below)
local function Close() window:Hide() end

local function Point(index)
	if points[index] then return points[index] end
	local point = {}
	point.mark = window:CreateTexture(nil, "ARTWORK")
	point.mark:SetSize(5, 5)
	point.mark:SetColorTexture(ns.Skin.RGB("gold", 0.8))
	point.text = ns.Skin.Text(window, "GameTooltipText", "text")
	if point.text.SetMaxLines then point.text:SetMaxLines(4) end -- (more when the card is narrow)
	points[index] = point
	return point
end

-- The card: the first section told (Wanderer's, else an extension's), its key points, the others named.
-- (its words wrap on the width it has; it is as tall as they are)
local function Layout(self, width)
	local Skin = ns.Skin
	if not told then return end
	local margin = Skin.Margin() + 8
	local inner = width - margin * 2
	local first = told[1]
	window.title:SetText(first.addon == "Wanderer" and L.NEWS_TITLE:format(first.version)
		or L.NEWS_TITLE_OF:format(first.name, first.version))
	local y = margin + 36 + 14
	for index = 1, POINTS do
		local line = first.lines[index]
		local point = line and Point(index) or points[index]
		if point then
			point.text:SetShown(line ~= nil)
			point.mark:SetShown(line ~= nil)
		end
		if line then
			point.text:SetWidth(inner - 14)
			point.text:SetText(ns.NewsLead(line))
			point.text:ClearAllPoints()
			point.text:SetPoint("TOPLEFT", window, "TOPLEFT", margin + 14, -y)
			point.mark:ClearAllPoints()
			point.mark:SetPoint("TOPLEFT", window, "TOPLEFT", margin + 2, -(y + 6))
			y = y + U.Measure(point.text, "GetStringHeight", 14) + 10
		end
	end
	-- (the other addons with news: named, read with the rest)
	local others = {}
	for index = 2, #told do others[#others + 1] = told[index].name end
	window.also:SetShown(others[1] ~= nil)
	if others[1] then
		window.also:SetWidth(inner)
		window.also:SetText(L.NEWS_ALSO:format(table.concat(others, ", ")))
		window.also:ClearAllPoints()
		window.also:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -(y + 2))
		y = y + 2 + U.Measure(window.also, "GetStringHeight", 12) + 10
	end
	self:SetHeight(y + 8 + self.ok:GetHeight() + margin)
end

local function Build(self)
	local Skin = ns.Skin
	window = self
	local margin = Skin.Margin() + 8
	local icon = window:CreateTexture(nil, "ARTWORK")
	icon:SetSize(36, 36)
	icon:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -margin)
	icon:SetTexture(ICON)
	Skin.RoundMask(window, icon)
	window.title = Skin.CreateText(window, "GameTooltipHeaderText", ns.Skin.RGB("gold"))
	window.title:SetPoint("LEFT", icon, "RIGHT", 12, 0)
	window.title:SetPoint("RIGHT", window, "TOPRIGHT", -40, -(margin + 18)) -- (the icon's line: the window's height changes)
	if window.title.SetWordWrap then window.title:SetWordWrap(false) end
	window.also = Skin.Text(window, "GameTooltipTextSmall", "muted")
	if window.also.SetMaxLines then window.also:SetMaxLines(3) end
	local ok = Skin.Button(window, L.NEWS_OK, Close, "main", 110)
	ok:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin, margin)
	-- Everything, every addon: the News page of the settings.
	local all = Skin.Button(window, L.NEWS_READ_ALL, function()
		Close()
		ns.OpenOptions("news")
	end, nil, 110)
	all:SetHeight(ok:GetHeight()) -- (beside the main one, as tall)
	window.ok = ok
	all:SetPoint("RIGHT", ok, "LEFT", -8, 0)
	window:HookScript("OnHide", Seen)
end

local function CreateWindow()
	ns.Skin.Window({ name = "WandererNews", kind = "dialog", key = "news", point = { "CENTER", UIParent, "CENTER", 0, 60 }, onClose = Close,
		width = WIDTH, height = 200, minWidth = MIN_WIDTH, maxWidth = MAX_WIDTH, still = "height",
		-- (its own heading: the icon and the title of the version, no kicker)
		head = false, Build = Build, Layout = Layout })
end

-- The card, with what was not seen yet (after an update); nothing without any.
function ns.ShowNews()
	if not ns.root or InCombatLockdown() then return end
	local found = ns.NewsSections(true)
	if not found[1] then return end
	told = found
	if not window then CreateWindow() end
	-- (came by itself after an update: it never takes the controller away, it waits to be chosen)
	window.quiet, window.padWaits = true, true
	window:Show()
	window.Adapt()
end

function ns.InitNews()
	-- First launch: the welcome screen tells everything, this version is seen.
	-- (the extensions are known once loaded: what is new is read a moment after entering the world)
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		-- A character not welcomed yet: the welcome tells everything. The account's first one: this version seen;
		-- another one: the news wait for its next arrival. (read now: the welcome may be closed before the delay ends)
		local arriving = not ns.Welcomed()
		local first = arriving and not next(ns.root.welcomedBy or {})
		C_Timer.After(SHOW_DELAY, function()
			if arriving then
				if first then Seen() end
				return
			end
			-- (the chat Wanderer kept, waiting for Wanderer Chat: said once to this character)
			ns.TellChatWaiting()
			if not ns.NewsSections(true)[1] then return end
			if InCombatLockdown() then
				self:RegisterEvent("PLAYER_REGEN_ENABLED")
			else
				-- (never over another addon's first window: after it)
				ns.AfterOtherWelcome(function() ns.ShowNews() end)
			end
		end)
	end)
end
