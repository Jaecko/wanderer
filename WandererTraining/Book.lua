local ADDON, ns = ...
local L = ns.L

-- Where the page is shown: Training's own window, always (Wanderer's look), opened by Wanderer's bar and menu, a
-- key, /wtraining, or the button on the game's spellbook (where its tab was: beside the book's own tabs, as What's
-- Training's; the book itself is never opened nor touched, the game loads it, never this addon). The launcher's
-- word pulses while something that counts can be learned now; a short notice at a new level (an option, off).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local ICON = "Interface\\Icons\\INV_Misc_Book_07"

local launcher, window
local attention = false

local Settings = ns.Settings

-- Drawn again a moment after a change (many come at once); the launcher's word kept in step.
local function Refresh()
	if not ns.class then return end
	-- (turned off: nothing worked out, nothing waits)
	if not Settings() then attention = false return end
	attention = ns.Build().sums.trainer.count > 0
	ns.Draw()
	ns.DrawTrainer()
end
-- (made in Init, once Wanderer is known to be recent enough)
local refresh, redraw
function ns.Changed()
	ns.Invalidate()
	if refresh then refresh() end
end

function ns.Attention() return attention end

-- Under the launcher's word: what waits at your trainer now, then at the next level that brings something.
-- Lines { text, role } (also .text, .role).
local function Line(text, role) return { text, role, text = text, role = role } end
function ns.Summary()
	if not (ns.class and Settings()) then return nil end
	local model = ns.Build()
	local now, lines = model.sums.trainer, {}
	if now.count > 0 then
		lines[1] = Line(L.SUMMARY_NOW:format(now.count, U.Coins(now.price)), "text")
	else
		lines[1] = Line(L.SUMMARY_NOTHING, "muted")
	end
	if model.next and model.sums.next.count > 0 then
		lines[2] = Line(L.SUMMARY_NEXT:format(model.next, model.sums.next.count, U.Coins(model.sums.next.price)), "soft")
	end
	return lines
end

-- The window of its own -------------------------------------------------------------------------------------------

local function Window()
	if window then return window end
	local margin = Skin.Margin() + 8
	local top = Skin.GameWindows() and ns.GAME_TOP or (margin + 44)
	window = Skin.Window({ name = "WandererTrainingWindow", title = L.TITLE, settings = "module:training", help = L.BOOK_HELP,
		point = { "CENTER", UIParent, "CENTER", 0, 20 }, save = "trainingPos",
		key = "training", width = 960, height = 764 - (margin + 44 - top), minWidth = 760, minHeight = 520, maxWidth = 1240, maxHeight = 840,
		Build = function(self)
			-- (the heading: "Wanderer", the window's name as the menu says it, then quietly what your trainers have for you)
			self.sub = Skin.Text(self, "GameFontHighlightSmall", "muted")
			self.sub:SetText(L.HEADING)
			self.content = CreateFrame("Frame", nil, self)
			self:HookScript("OnShow", function()
				if launcher then launcher.active:Show() launcher.normal:Hide() end
			end)
			self:HookScript("OnHide", function()
				if launcher then launcher.active:Hide() launcher.normal:Show() end
			end)
		end,
		Layout = function(self, width, height)
			local spare = ns.PlaceHeading(self)
			ns.PlacePage(self.content, width - 2 * self.margin, height - spare - self.margin)
		end,
		Refresh = function() ns.Draw() end })
	return window
end

-- The spellbook's button ----------------------------------------------------------------------------------------
-- Where the tab was, beside the book's own tabs (and What's Training's): a click opens or closes Training's
-- window; lit while it is open.

local function Book() return PlayerSpellsFrame and PlayerSpellsFrame.SpellBookFrame end

local function PlaceLauncher()
	local book = Book()
	local tabs = book and book.CategoryTabSystem
	if not (launcher and tabs) then return end
	launcher:ClearAllPoints()
	local other = _G.WhatsTrainingLauncher
	if other and other:IsShown() then
		launcher:SetPoint("LEFT", other, "RIGHT", 4, 0)
	else
		launcher:SetPoint("LEFT", tabs, "RIGHT", 8, 0)
	end
end

local function Art(button, atlas)
	local texture = button:CreateTexture(nil, "ARTWORK", nil, 1)
	if not pcall(texture.SetAtlas, texture, atlas, true) or not texture:GetAtlas() then
		local gold = Skin.COLORS.gold
		texture:SetColorTexture(gold[1], gold[2], gold[3], 0)
	end
	texture:SetPoint("BOTTOM", 0, 1)
	return texture
end

local function Attach()
	local book = Book()
	if launcher or not book then return end
	launcher = CreateFrame("Button", "WandererTrainingLauncher", book)
	launcher:SetSize(44, 32)
	launcher:SetFrameLevel(book:GetFrameLevel() + 25)
	launcher.icon = launcher:CreateTexture(nil, "ARTWORK")
	launcher.icon:SetSize(34, 33)
	launcher.icon:SetPoint("BOTTOM", -1, 0)
	launcher.icon:SetTexture(ICON)
	launcher.normal = Art(launcher, "spellbook-Tab-Frame-C60")
	launcher.active = Art(launcher, "spellbook-Tab-Frame-Glow-C60")
	local open = window ~= nil and window:IsShown()
	launcher.active:SetShown(open)
	launcher.normal:SetShown(not open)
	launcher:SetScript("OnClick", function()
		Skin.Play("click")
		ns.Toggle()
	end)
	Skin.Tooltip(launcher, L.TAB_TOOLTIP)
	book:HookScript("OnShow", PlaceLauncher)
	PlaceLauncher()
	ns.RefreshBook()
end

-- The button on the book only while Training is on (off: nothing of it on the game's windows).
function ns.RefreshBook()
	if launcher then launcher:SetShown(Settings() ~= nil) end
end

-- Turned on or off (its own switch, or Wanderer's): its windows closed and its pieces taken off the game's, or all back.
local wasOn
local CLOSE, REFRESH = { "CloseTalents", "ClosePets", "CloseTrainer" }, { "RefreshTalentPanel", "RefreshStats" }
local function Each(names)
	for _, name in ipairs(names) do if ns[name] then ns[name]() end end
end
function ns.Switched()
	ns.RefreshBook()
	local on = Settings() ~= nil
	if on == wasOn then return end
	wasOn = on
	if not on then
		if window then window:Hide() end
		Each(CLOSE)
	end
	Each(REFRESH)
	ns.Changed()
end

-- Opening ---------------------------------------------------------------------------------------------------------

-- (always the window: nothing of the game's to open, so it comes in a fight too)
function ns.Open()
	if not ns.class then return end
	Window():Open()
end

function ns.Toggle()
	if window and window:IsShown() then return window:Hide() end
	-- (Wanderer off: said, nothing opened)
	if not Settings() then return ns.SayOff() end
	ns.Open()
end

-- Init ------------------------------------------------------------------------------------------------------------

BINDING_HEADER_WANDERERTRAINING = "Wanderer: " .. W.ModuleName("training")
BINDING_NAME_WANDERERTRAINING_TOGGLE = L.TITLE
function WandererTraining_Toggle() if ns.ready then ns.Toggle() end end -- (nothing before Init has passed Wanderer's check)

-- Wanderer's card of a new level: what now waits at your trainer (its spells, their cost, the way there),
-- and the talent your plan takes. Nothing to learn, no plan: no part.
local function CardParts()
	W.LevelCardPart(function(level)
		if not (ns.class and Settings()) then return nil end
		local model = ns.Build(level)
		local sum = model.sums.trainer
		if sum.count <= 0 then return nil end
		-- (the same spells as the sum: those of your ways, not set aside, taught by the trainer)
		local icons = {}
		for _, entry in ipairs(model.entries) do
			if entry.kind == "spell" and entry.status == "now" and entry.counts and not entry.quest and not (entry.ignored or entry.offSpec) then
				icons[#icons + 1] = { icon = entry.icon, spell = entry.id }
			end
		end
		return { title = L.CARD_TRAINER_TITLE, icons = icons, text = L.CARD_TRAINER_TEXT:format(sum.count, U.Coins(sum.price)),
			buttons = { { text = L.CARD_TRAINER_WAY, onClick = function() ns.PinClassTrainer() end },
				{ text = L.CARD_TRAINER_LIST, onClick = function() ns.Open() end } } }
	end, "trainer")
	W.LevelCardPart(function(level)
		if not Settings() then return nil end
		local name, icon, rank, branch = ns.PlannedTalent(level)
		if not name then return nil end
		return { title = L.CARD_TALENT_TITLE, icons = { { icon = icon, tip = name } }, text = L.CARD_TALENT_TEXT:format(name, rank, branch),
			buttons = { { text = L.CARD_TALENT_OPEN, onClick = function() ns.ToggleTalents() end } } }
	end, "trainingTalent")
end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	ns.SayOff = W.ModuleKit("training").SayOff
	refresh = U.Debounce(0.2, Refresh)
	redraw = U.Debounce(0.2, function() ns.Draw(true) end)
	W.RegisterModule({
		key = "training",
		addon = ADDON,
		slash = "/wtraining",
		title = W.ModuleName("training"),
		news = L.NEWS_LINES,
		newSettings = { "TRAINING_TALENTSSTATS" }, -- (what the version published before did not have)
		defaults = { enabled = true, trainer = true, talentsReminder = true, spellTips = true,
			talentsPanel = true, talentsMarks = true, talentsGuard = true, talentsStats = true, talentsStatsOpen = false, ranksAuto = true },
		launcher = { label = L.TITLE, open = function() ns.Toggle() end, attention = function() return ns.Attention() end,
			summary = function() return ns.Summary() end },
		-- (Wanderer turned on or off, another profile: its windows and its pieces with it)
		refresh = function() ns.Switched() end,
		-- (the trainers' window replaced: Wanderer's own "Learn all" at the trainer steps aside)
		takes = { trainerWindow = function() local settings = Settings() return settings ~= nil and settings.trainer ~= false end },
		-- (as every page: the essentials, the talent planner, the rest folded)
		options = function(o)
			local enabled = o.Checkbox("training", "enabled", L.MODULE_SWITCH:format(W.ModuleName("training")), L.ENABLE_DESC, ns.Switched)
			local on = o.IsOn("training", "enabled")
			o.Under(o.Button(L.TITLE, L.OPEN, L.OPEN_DESC, function()
				o.CloseSettings()
				ns.Open()
			end), enabled, on)
			o.Under(o.Checkbox("training", "trainer", L.TRAINER_OPTION, L.TRAINER_OPTION_DESC), enabled, on)
			o.Under(o.Checkbox("training", "spellTips", L.SPELL_TIPS, L.SPELL_TIPS_DESC), enabled, on)
			o.Automations(function() o.Under(o.Checkbox("training", "ranksAuto", L.RANKS_AUTO, L.RANKS_AUTO_DESC), enabled, on) end)

			-- (a new level: the talent your plan takes, on Wanderer's card or in a notice)
			o.Header(L.SECTION_AT_LEVEL)
			o.Under(o.Checkbox("training", "talentsReminder", L.PLAN_REMIND, L.PLAN_REMIND_DESC), enabled, on)

			o.Header(L.PLAN_TITLE)
			o.Under(o.Button(L.PLAN_TITLE, L.OPEN, L.PLAN_OPEN_DESC, function()
				o.CloseSettings()
				ns.ToggleTalents()
			end), enabled, on)
			o.Under(o.Checkbox("training", "talentsPanel", L.CALC_OPTION, L.CALC_OPTION_DESC), enabled, on)
			o.Under(o.Checkbox("training", "talentsMarks", L.MARKS_OPTION, L.MARKS_OPTION_DESC), enabled, on)
			o.Under(o.Checkbox("training", "talentsGuard", L.GUARD_OPTION, L.GUARD_OPTION_DESC), enabled, on)
			o.Under(o.Checkbox("training", "talentsStats", L.STATS_OPTION, L.STATS_OPTION_DESC), enabled, on)

			-- (a hunter's pets: their abilities in a window of their own)
			if ns.class == "HUNTER" then
				o.Header(L.PETS_TITLE)
				o.Under(o.Button(L.PETS_TITLE, L.OPEN, L.PETS_OPEN_DESC, function()
					o.CloseSettings()
					ns.TogglePets()
				end), enabled, on)
			end

			o.Header(L.RANKS_KEPT_OPTION, { advanced = true })
			local forget = o.Button(L.RANKS_KEPT_OPTION, L.FORGET, L.RANKS_FORGET_DESC, function() ns.ForgetKeptRanks() end)
			-- (with a controller: the top button keeps a rank)
			o.Under(forget, enabled, on)
			if type(forget) == "table" then forget.descPad = L.RANKS_FORGET_DESC_PAD end
		end,
	})
	SLASH_WANDERERTRAINING1 = "/wtraining"
	SLASH_WANDERERTRAINING2 = "/wtrain"
	SlashCmdList.WANDERERTRAINING = function(text)
		local typed = (text or ""):lower()
		if typed:find("talent", 1, true) and typed:find("dump", 1, true) then return ns.TalentsDump() end
		if typed:find("talent", 1, true) then return ns.ToggleTalents() end
		if typed:find("pet", 1, true) then return ns.TogglePets() end
		ns.Toggle()
	end
	W.OnComparisonChanged(ns.Changed)
	ns.InitTrainer()
	ns.InitRanks()
	ns.InitSpellTips()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_LOGIN", "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_MONEY", "UPDATE_FACTION", "SKILL_LINES_CHANGED",
		"SPELL_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "PET_BAR_UPDATE", "TRAINER_SHOW", "TRAINER_CLOSED", "TRAINER_UPDATE",
		"CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED", "ADDON_LOADED", "INSPECT_READY", "PLAYER_REGEN_ENABLED",
		"PLAYER_REGEN_DISABLED", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event, arg, ...)
		-- (an item's data comes for every item of the game: only the demon tomes matter here)
		if event == "GET_ITEM_INFO_RECEIVED" and not (ns.IsTome(arg) and (...) ~= false) then return end
		if event == "SPELL_DATA_LOAD_RESULT" and not ns.Asked(arg) then return end
		if event == "ADDON_LOADED" then
			if arg == "Blizzard_PlayerSpells" then
				Attach()
				ns.AttachTalents()
			end
			return
		end
		-- (the talents: a player of your class inspected, a fight begun or ended, the other specialization)
		if event == "INSPECT_READY" then
			-- (hidden by the game now and then: Outfits' sheet reads them again when asked)
			local unit = U.UnitOf(U.Clean(arg))
			if unit and Settings() then ns.ReadInspected(unit) end
			return
		end
		if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then return ns.TalentPanelEvent(event) end
		if event == "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
			ns.TalentsChanged()
			ns.SpecChanged()
			return
		end
		-- (your gold changed: the sums drawn again against it, nothing read again)
		if event == "PLAYER_MONEY" then return redraw() end
		if event == "PLAYER_LOGIN" then
			ns.LoadCharacter()
			ns.SeedWays()
			if Book() then
				Attach()
				ns.AttachTalents()
			end
		elseif event == "PET_BAR_UPDATE" or event == "SPELLS_CHANGED" then
			ns.NoteTomes()
			if event == "SPELLS_CHANGED" then ns.TalentPanelEvent(event) end
		elseif event == "PLAYER_LEVEL_UP" then
			C_Timer.After(1, function()
				ns.TalentsAtLevel(tonumber(arg))
			end)
		elseif event == "CHARACTER_POINTS_CHANGED" or event == "TRAIT_CONFIG_UPDATED" then
			ns.TalentsChanged()
		end
		ns.Changed()
	end)
	-- Wanderer's town card: the trainer's line (Town.lua).
	if ns.InitTown then ns.InitTown() end
	-- Wanderer's card of a new level: its parts.
	CardParts()
	-- For the Outfits module's sheet: whether a player's talents can go into your plan (your class, inspected), copying them
	-- there (Undo brings yours back) with your calculator shown, or only showing it.
	WandererTraining = {
		CanCopy = function(unit)
			local _, classFile = U.Safe(UnitClass, unit)
			return Settings() ~= nil and ns.class ~= nil and U.Clean(classFile) == ns.class and not U.Clean(U.Safe(UnitIsUnit, unit, "player")) and true or false
		end,
		CopyTalents = function(unit)
			-- (nothing copied unless the game's last inspection is that very player's)
			if not (Settings() and ns.ReadInspected(unit)) then return false end
			ns.SetPlanSteps(ns.StepsFromRanks(ns.inspected.ranks))
			ns.ShowOwnTalents()
			return true
		end,
		OpenTalents = function() ns.ShowOwnTalents() end,
	}
	ns.ready = true
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
