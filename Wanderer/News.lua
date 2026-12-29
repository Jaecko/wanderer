local _, ns = ...
local L = ns.L

-- What's new: after an update that brings something to tell (the words themselves changed: nothing else to keep up to
-- date, a build of mere fixes says nothing), once, a small card tells the few key points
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

local function VersionOf(addon) return U.AddonMeta(addon, "Version") or "?" end -- (one for Wanderer and its modules)
-- What is kept of news once read: a number made of their words (other words, other news).
local function Mark(text)
	local sum = 7
	for index = 1, #text do sum = (sum * 31 + text:byte(index)) % 2147483647 end
	return "n" .. sum
end
ns.NewsMark = Mark

-- The settings that came with the last versions (their variable): marked "new" on their page until it is read, and
-- listed first on the News page, each opening its own. A module gives its own (spec.newSettings). The list is
-- made again at each publication: what the version before did not have.
local NEW_SETTINGS = { "TOOLTIPS_VERDICT", "TOOLTIPS_FRESH", "WORLD_BAGSFULL", "WORLD_ITEMGUARD", "WORLD_LEVELCARD", "SPARKLE_STYLE", "BUFFS_SUPPLIES", "ERRORS_NOTICE" }

local function SeenSettings() return U.Sub(ns.root, "newSeen") end

-- Those not seen yet: { row, page } in the pages' order. With a page: its own only.
function ns.NewSettings(only)
	local wanted, found = {}, {}
	if not ns.root then return found end
	for _, variable in ipairs(NEW_SETTINGS) do wanted[variable] = true end
	for _, module in ipairs(ns.LOADED or {}) do
		for _, variable in ipairs(module.newSettings or {}) do wanted[variable] = true end
	end
	local seen = SeenSettings()
	for _, page in ipairs(ns.SETTINGS_PAGES or {}) do
		for _, row in ipairs((not only or only == page) and page.rows or {}) do
			if row.variable and not row.shortcut and wanted[row.variable] and not seen[row.variable] and not (row.hidden and row.hidden()) then
				found[#found + 1] = { row = row, page = page }
			end
		end
	end
	return found
end

-- Seen: a page's (left after being read), or all of them (a new player: everything is new, nothing is).
function ns.NewSettingsSeen(only)
	local seen = SeenSettings()
	for _, new in ipairs(ns.NewSettings(only)) do seen[new.row.variable] = true end
end

local function Lines(text)
	local lines = {}
	for line in (text or ""):gmatch("[^\n]+") do lines[#lines + 1] = line end
	return lines
end

-- The news of Wanderer, then of each installed module (spec.addon, spec.news): { addon, name, lines,
-- new } (new: not seen yet). onlyNew: those not seen yet only.
function ns.NewsSections(onlyNew)
	local sections = {}
	local byName = {} -- (a module of two folders: one section)
	local function Add(addon, name, text, new)
		local lines = Lines(text)
		if not (lines[1] and (new or not onlyNew)) then return end
		local section = byName[name]
		if section then
			for _, line in ipairs(lines) do section.lines[#section.lines + 1] = line end
			section.new = section.new or new
			return
		end
		byName[name] = { addon = addon, name = name, lines = lines, new = new }
		sections[#sections + 1] = byName[name]
	end
	Add("Wanderer", L.ADDON_TITLE, L.NEWS_LINES, ns.root ~= nil and ns.root.seenVersion ~= Mark(L.NEWS_LINES))
	local seen = ns.root and type(ns.root.seenNews) == "table" and ns.root.seenNews or {}
	for _, module in ipairs(ns.LOADED or {}) do
		if module.addon and module.news then
			Add(module.addon, ns.ModuleName(module.key) or module.title or module.addon, module.news, seen[module.addon] ~= Mark(module.news))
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

-- Seen: Wanderer's news and every installed module's (the card closed, or the News page of the settings read).
local function Seen()
	ns.root.seenVersion = Mark(L.NEWS_LINES)
	ns.root.seenNews = type(ns.root.seenNews) == "table" and ns.root.seenNews or {}
	for _, module in ipairs(ns.LOADED or {}) do
		if module.addon and module.news then ns.root.seenNews[module.addon] = Mark(module.news) end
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

-- The card: the first section told (Wanderer's, else a module's), its key points, the others named.
-- (its words wrap on the width it has; it is as tall as they are)
local function Layout(self, width)
	local Skin = ns.Skin
	if not told then return end
	local margin = Skin.Margin() + 8
	local inner = width - margin * 2
	local first = told[1]
	window.title:SetText(L.NEWS_TITLE:format(VersionOf("Wanderer")))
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
	-- (the other addons with news: named, read with the rest; the first one's own points left out are counted)
	local others = {}
	if #first.lines > POINTS then others[1] = L.PLAY_MORE:format(#first.lines - POINTS) end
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
	-- (the modules are known once loaded: what is new is read a moment after entering the world)
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		-- A character not welcomed yet: the welcome tells everything. The account's first one: this version seen;
		-- another one: the news wait for its next arrival. (read now: the welcome may be closed before the delay ends)
		local arriving = not ns.Welcomed()
		local first = arriving and not next(ns.root.welcomedBy or {})
		ns.SettleModules()
		C_Timer.After(SHOW_DELAY, function()
			if arriving then
				if first then
					Seen()
					ns.NewSettingsSeen()
				end
				return
			end
			-- (the modules the update brought, or the chat kept for one turned off: said once to this character)
			ns.TellModules()
			-- (a module's second folder added for this character: the reload that loads it)
			if ns.joinWaits then ns.OfferReload(false) end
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
