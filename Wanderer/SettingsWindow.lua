local _, ns = ...
local SOLID = 0.97 -- the window's least opacity
local L = ns.L
local U = ns.Util

-- Wanderer's settings window. On the left, a search over every word of the settings and the pages: Wanderer's,
-- each installed module's, then Profiles, Keys, What you changed, Pieces on the screen and News. On the
-- right, the page, its rows drawn from the declarations of Options.lua: a switch, a slider with its value, a
-- list, a button, each with its description under its name. An option under another one is stepped in and
-- greyed while that one is off; one taken by a module is greyed and says who does it. The less used rows
-- (an advanced section) wait at the bottom, folded under "More settings". Values apply at once, through the
-- same setters. Its place is kept for each character, Escape closes it, the size of its
-- words follows Wanderer's.

local WIDTH, HEIGHT = 880, 600
local NAV_ROW = 24
local INDENT = 22
local CONTROL = 190 -- the room of a row's control, at its right
local NARROW_PAGE = 460 -- under it, a small control takes only its own room
local MIN_WORDS = 150 -- the room a row's words keep before its control goes under them
local KEY_CLEAR = 26 -- what the cross that lets an action's keys go takes, at their right
local DROPDOWN_MOST = 300 -- a list's choice may take more of it when the page is wide
local WHEEL = 54 -- scrolled by a notch of the wheel
local FLASH_TIME = 1.6
local MAX_RESULTS = 60
local HEADING_GAP = 18
local NAV_ICON = 16 -- a page's icon in the sidebar
local HEAD_ICON = 34 -- and beside its title
local PANE_WIDTH = 282 -- the live preview's column, at the page's right
local PAGE_MOST = 860 -- the page goes no wider: a control stays near its words, as on the pages with a preview
local PANE_LEAST_PAGE = 420 -- the page keeps this much beside it, else the preview stands beside the window
local TILE_LEAST = 190 -- a tile of the home page, at least this wide
local SEPARATOR = 0.06 -- the line between two rows of a section's card

-- Each page's icon (the game's own pictures): Wanderer's pages here, a module's from its offer, the others none.
local ICONS = "Interface\\Icons\\"
local PAGE_ICONS = {
	home = "INV_Misc_Map02", modules = "INV_Misc_Gear_01", themes = "INV_Misc_Gem_Pearl_04", playstyles = "Ability_Rogue_Sprint",
	names = "INV_Misc_Head_Human_01", label = "INV_Misc_Note_02", tooltips = "INV_Misc_Note_06",
	interface = "Trade_Engineering", image = "Spell_Holy_SurgeOfLight", unitframes = "Spell_Holy_Heal",
	bars = "INV_Sword_04", conversations = "INV_Misc_Book_08", immersion = "INV_Misc_Spyglass_02",
	practical = "INV_Misc_Key_03", group = "Ability_Defend", social = "INV_Misc_GroupLooking",
	profiles = "INV_Misc_Note_01", keys = "INV_Misc_Key_13", changes = "INV_Misc_Rune_01",
	place = "Ability_Marksmanship", news = "INV_Scroll_03",
}

local Skin
local window, navBox, navCanvas, contentBox, search
local previewPane -- the live preview's column (Preview.lua draws in it)
local geometry -- where the page goes in the window: { left, top, width, height, margin }
local views = {}
local navButtons, navCaptions = {}, {}
local navNeed -- the width of the longest page name
local current -- the view shown ("results" while searching)
local lastPage = "home" -- the last page shown
local pageByKey = {}
local EachPage

-- A page's icon (its key), nil when it has none.
function ns.SettingsPageIcon(key)
	if PAGE_ICONS[key] then return ICONS .. PAGE_ICONS[key] end
	local page = pageByKey[key]
	local addon = page and (page.part and page.part.addon or page.addon)
	return addon and U.ModuleIcon(addon) or nil
end

-- Pieces ------------------------------------------------------------------------------------------------------

local function Height(text, fallback)
	if not text:IsShown() or (text:GetText() or "") == "" then return 0 end
	return U.Measure(text, "GetStringHeight", fallback or 14)
end

-- Who does a row's job now (its muted words), nil when nobody.
function ns.SettingsRowNote(row)
	if not (row and row.yield) then return nil end
	return ns.YieldText(row.yield)
end

-- What a row needs and lacks now ("Needs: words"), nil when it has it (or needs nothing).
function ns.SettingsRowNeeds(row)
	local needs = row and row.needs
	if not needs then return nil end
	local ok, on = pcall(needs.isOn)
	if ok and on then return nil end
	return L.NEEDS_PREFIX:format(tostring(needs.words or ""))
end

-- A row can be used: its job not taken by a module, what it needs there, the options it sits under on.
function ns.SettingsRowUsable(row)
	if row.yield and not row.partial and ns.Yields(row.yield) then return false end
	if ns.SettingsRowNeeds(row) then return false end
	if type(row.usable) == "function" then
		local ok, usable = pcall(row.usable)
		if ok and not usable then return false end
	end
	if not row.parent then return true end
	if row.isOn and not row.isOn() then return false end
	return ns.SettingsRowUsable(row.parent)
end

-- How far a row steps in: the options it sits under, among those drawn with it (a folded row under a row
-- shown above the fold starts at the edge).
local function Depth(row)
	local depth, at = 0, row.parent
	while at and depth < 4 do
		if (at.advanced and true or false) == (row.advanced and true or false) then depth = depth + 1 end
		at = at.parent
	end
	return depth
end

-- More settings: a page's rows under an advanced section, folded at its bottom under one quiet row. Unfolded
-- by a click (remembered for this character), or for a while by a search leading there.
local unfoldedNow = {}

function ns.SettingsPageUnfolded(page)
	if not page then return false end
	if unfoldedNow[page.key] then return true end
	-- (a new setting under the fold: not hidden)
	for _, new in ipairs(ns.NewSettings(page)) do if new.row.advanced then return true end end
	local mine = ns.root and ns.Mine()
	return type(mine and mine.settingsMore) == "table" and mine.settingsMore[page.key] == true or false
end

function ns.SetSettingsPageUnfolded(page, on)
	unfoldedNow[page.key] = nil
	local mine = ns.Mine()
	mine.settingsMore = type(mine.settingsMore) == "table" and mine.settingsMore or {}
	mine.settingsMore[page.key] = on and true or nil
end

-- A row found by the search, lit a moment.
local flashing, flashDriver = {}, nil
local function Flash(frame)
	if not frame.flash then return end
	frame.flashLeft = FLASH_TIME
	frame.flash:SetAlpha(1)
	frame.flash:Show()
	flashing[frame] = true
	if not flashDriver then flashDriver = CreateFrame("Frame") end
	flashDriver:SetScript("OnUpdate", function(self, elapsed)
		for each in pairs(flashing) do
			each.flashLeft = each.flashLeft - elapsed
			each.flash:SetAlpha(math.max(0, each.flashLeft / FLASH_TIME))
			if each.flashLeft <= 0 then
				each.flash:Hide()
				flashing[each] = nil
			end
		end
		if not next(flashing) then self:SetScript("OnUpdate", nil) end
	end)
end

-- Views ----------------------------------------------------------------------------------------------------------
-- Each page is a view: a canvas in the scrolled area, built the first time it shows. view:Layout(width) places
-- its pieces and says how tall it is; view:Refresh() reads the values again.

local ShowView, Relayout, BuildNav, FitContent

-- (the game look: a rule drawn as the game's settings divider, as under its pages' titles; Wanderer's gold line else)
local function GameRule(rule)
	if Skin.GameWindows() then Skin.GameAtlas(rule, "Options_HorizontalDivider", true) end
	return rule
end

-- A page's title over its content, a few words under it (intro), a chip beside the title (a version), its icon
-- at their left (icon: a texture, optional).
local function Heading(view, title, intro, icon)
	local canvas = view.canvas
	if icon then
		view.icon = Skin.Icon(canvas, HEAD_ICON)
		view.icon:Set(icon)
	end
	-- (a quiet line under the heading, the page's content below it)
	view.headRule = GameRule(Skin.Rule(canvas, false, 0.1))
	if Skin.GameWindows() then
		-- (the game look: the game's settings page title, large and white, its divider under it)
		view.title = Skin.CreateText(canvas, "GameFontHighlightHuge", ns.Skin.RGB("text"))
		view.divider = canvas:CreateTexture(nil, "ARTWORK")
		if not Skin.GameAtlas(view.divider, "Options_HorizontalDivider", true) then view.divider = nil end
		if view.divider then view.divider:Hide() end
	else
		view.title = Skin.CreateText(canvas, "GameFontNormalLarge", ns.Skin.RGB("gold"))
	end
	view.title:SetText(title or "")
	-- (one line from the start: measured as one line at the first layout)
	if view.title.SetWordWrap then view.title:SetWordWrap(false) end
	view.chip = Skin.Chip(canvas)
	view.intro = Skin.Text(canvas, "GameTooltipText", "soft")
	view.intro:SetText(intro or "")
	view.intro:SetShown(intro ~= nil)
end

-- right: the room kept at the heading's right (a page's main switch, its reset link); least: the heading's least
-- height (what stands at its right may be taller).
local function LayoutHeading(view, width, right, least)
	right = right or 0
	local left = view.icon and HEAD_ICON + 12 or 0
	if view.icon then
		view.icon:ClearAllPoints()
		view.icon:SetPoint("TOPLEFT", view.canvas, "TOPLEFT", 0, -2)
	end
	view.title:ClearAllPoints()
	-- (no words under it: the title level with the middle of its icon)
	local down = view.icon and not view.intro:IsShown() and not view.divider and math.max(0, math.floor((HEAD_ICON - Height(view.title, 18)) / 2)) or 0
	view.title:SetPoint("TOPLEFT", view.canvas, "TOPLEFT", left, -2 - down)
	view.chip:ClearAllPoints()
	view.chip:SetPoint("LEFT", view.title, "LEFT", U.Measure(view.title, "GetStringWidth", 120) + 10, 0)
	local y = 2 + down + Height(view.title, 18)
	-- (the game look: its divider under the title, the intro a little lower for it)
	local below = view.icon and 4 or 8
	if view.divider then
		view.divider:ClearAllPoints()
		view.divider:SetPoint("LEFT", view.canvas, "TOPLEFT", left, -(y + 6))
		view.divider:SetPoint("RIGHT", view.canvas, "TOPLEFT", width - 6 - right, -(y + 6))
		view.divider:Show()
		below = 14
	end
	if view.intro:IsShown() then
		view.intro:SetWidth(math.max(80, width - 10 - left - right))
		view.intro:ClearAllPoints()
		view.intro:SetPoint("TOPLEFT", view.canvas, "TOPLEFT", left, -(y + below))
		y = y + below + Height(view.intro)
	end
	y = math.max(y, view.icon and HEAD_ICON + 2 or 0, least or 0)
	view.headRule:ClearAllPoints()
	view.headRule:SetPoint("TOPLEFT", view.canvas, "TOPLEFT", 0, -(y + 10))
	view.headRule:SetPoint("TOPRIGHT", view.canvas, "TOPLEFT", width - 6, -(y + 10))
	-- (the game look draws its divider under the title already)
	view.headRule:SetShown(not view.divider)
	local bottom = y + HEADING_GAP + (view.divider and 0 or 4)
	-- (where a page's own pieces start, at its left edge: the theme and playstyle grids hold to it)
	if not view.base then
		view.base = view.canvas:CreateTexture(nil, "BACKGROUND")
		view.base:SetSize(1, 1)
		view.base:SetColorTexture(0, 0, 0, 0)
	end
	view.base:ClearAllPoints()
	view.base:SetPoint("TOPLEFT", view.canvas, "TOPLEFT", 0, -(bottom - HEADING_GAP - 1))
	return bottom
end

-- A section's title: in capitals, a thin rule after it.
local function SectionFrame(canvas, text)
	local frame = CreateFrame("Frame", nil, canvas)
	frame.caps = Skin.Caps(frame, text, "kicker")
	frame.caps:SetPoint("LEFT", frame, "LEFT", 0, 0)
	frame.rule = GameRule(Skin.Rule(frame, false, 0.14))
	frame.rule:SetPoint("LEFT", frame.caps, "RIGHT", 10, 0)
	frame.rule:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
	return frame
end

local function PlaceSection(frame, canvas, y, width, first)
	y = y + (first and 0 or 16)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -y)
	frame:SetSize(width, 20)
	frame.top = y
	return y + 26
end

-- A row's frame: its name, its description, who does its job, a hover, a light when found; control: its own.
local function RowFrame(canvas, label, desc)
	local frame = CreateFrame("Button", nil, canvas)
	frame.hover = frame:CreateTexture(nil, "BACKGROUND")
	frame.hover:SetAllPoints()
	Skin.HoverTint(frame.hover)
	frame.hover:Hide()
	frame.flash = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	frame.flash:SetAllPoints()
	frame.flash:SetColorTexture(ns.Skin.RGB("gold", 0.14))
	frame.flash:Hide()
	frame.guide = frame:CreateTexture(nil, "ARTWORK")
	frame.guide:SetColorTexture(ns.Skin.RGB("gold", 0.16))
	frame.guide:SetWidth(1)
	frame.guide:Hide()
	-- (the line over it, in its section's card: hidden for the first row of a card)
	frame.sep = frame:CreateTexture(nil, "BORDER")
	frame.sep:SetColorTexture(1, 1, 1, SEPARATOR)
	frame.sep:SetHeight(1)
	frame.sep:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 8, 0)
	frame.sep:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -8, 0)
	frame.sep:Hide()
	frame.label = Skin.Text(frame, "GameTooltipText", "text")
	frame.label:SetText(label or "")
	frame.desc = Skin.Text(frame, "GameTooltipTextSmall", "muted")
	frame.desc:SetText(desc or "")
	frame.desc:SetShown(desc ~= nil and desc ~= "")
	frame.note = Skin.Chip(frame)
	-- (what it needs and lacks: one muted line under its description)
	frame.needs = Skin.Text(frame, "GameTooltipTextSmall", "warn")
	frame.needs:Hide()
	-- (a job a module of the family does: its words open its page)
	frame.note:SetScript("OnMouseUp", function(self)
		if not self.page then return end
		Skin.Play("click")
		ShowView(self.page)
	end)
	Skin.Tooltip(frame.note, function(self) return self.page and L.SETTINGS_OPEN_PAGE or nil end)
	-- (under the mouse: what it changes lit in the live preview, Preview.lua)
	frame:SetScript("OnEnter", function(self)
		self.hover:Show()
		if ns.PreviewFocus then ns.PreviewFocus(self.row) end
	end)
	frame:SetScript("OnLeave", function(self)
		self.hover:Hide()
		if ns.PreviewFocus then ns.PreviewFocus(nil) end
	end)
	return frame
end

-- A setting changed from its default: a small gold dot before its name, and under the mouse an undo glyph left
-- of its control (back to the default, one click; "What you changed" keeps the undo of it).
local function ChangeMarks(frame)
	frame.changedDot = frame:CreateTexture(nil, "OVERLAY")
	frame.changedDot:SetSize(5, 5)
	frame.changedDot:SetColorTexture(ns.Skin.RGB("gold", 0.9))
	frame.changedDot:SetPoint("TOPRIGHT", frame.label, "TOPLEFT", -4, -5)
	frame.changedDot:Hide()
	frame.reset = Skin.GlyphButton(frame, "undo", 14, function(self)
		local changes = self.changes or {}
		-- (a setting of the game's own, Image.lua: your value of before)
		if changes.back then return { L.IMAGE_BACK, L.IMAGE_WAS:format(changes.was) } end
		local first = changes[1]
		if not first then return nil end
		return { L.SETTINGS_ROW_RESET, L.SETTINGS_ROW_DEFAULT:format(ns.SettingText(first.words, first.default)) }
	end, function(self)
		if self.changes and self.changes.back then
			self.changes.back()
			Skin.Play("confirm")
			ns.RefreshSettingsWindow()
			return
		end
		local paths = {}
		for _, changed in ipairs(self.changes or {}) do
			for _, path in ipairs(changed.paths) do paths[#paths + 1] = path end
		end
		if paths[1] and ns.ResetSettings(paths) then Skin.Play("confirm") end
		ns.RefreshSettingsWindow()
	end)
	frame.reset:SetPoint("RIGHT", frame, "RIGHT", -(10 + CONTROL + 2), 0)
	frame.reset:SetFrameLevel(frame:GetFrameLevel() + 3)
	frame.reset:Hide()
	local function Hover()
		frame.reset:SetShown(frame.changes ~= nil and (U.Hovered(frame) or U.Hovered(frame.reset)))
	end
	frame:HookScript("OnEnter", Hover)
	frame:HookScript("OnLeave", Hover)
	frame.reset:HookScript("OnLeave", Hover)
end

local function PlaceRow(frame, canvas, y, width, depth)
	local indent = depth * INDENT
	if frame.icon then
		frame.icon:ClearAllPoints()
		frame.icon:SetPoint("TOPLEFT", frame, "TOPLEFT", indent + 10, -9)
		indent = indent + 34
	end
	-- (a row of choices too wide for the page: its list instead, its value and state given at once)
	if frame.bar then
		local fits = frame.bar:GetWidth() <= width - indent - 20
		local wanted = fits and frame.bar or frame.list
		if frame.control ~= wanted then
			frame.control:Hide()
			frame.control = wanted
			wanted:Show()
			if wanted.Refresh then wanted:Refresh() elseif wanted.Select then wanted:Select(frame.row.get()) end
			if wanted.SetEnabled then wanted:SetEnabled(frame.usable ~= false) end
			wanted:SetAlpha(frame.usable == false and 0.45 or 1)
		end
	end
	-- (a list's long choice takes more than the usual room, up to under half the page; an action's keys what they need)
	local room = CONTROL
	local control = frame.control
	local segmented = control and control.segmented
	local narrow = width < NARROW_PAGE
	local wanted
	if control and control.Fit and (frame.command or frame.row.kind == "dropdown" or frame.row.kind == "button") then
		control:Fit()
		wanted = control:GetWidth()
		room = math.max(CONTROL, wanted)
	elseif narrow and control and not segmented and (control:GetWidth() or 0) > 0 and control:GetWidth() < 100 then
		-- (a small switch on a narrow page: the words take what it leaves)
		room = control:GetWidth() + 10
	end
	-- (a control with too little room left for the words: under them, as a row of choices is)
	local under = control and not segmented and width - indent - room - 44 < MIN_WORDS
	if under then
		room = 0
		if wanted then
			control:SetWidth(math.min(wanted, width - indent - 30))
			if control.key then control.key:SetWidth(control:GetWidth() - KEY_CLEAR) end
		end
	elseif wanted then
		control:SetWidth(math.min(wanted, room))
	end
	-- (a row of choices stands under its words: they take the width, the undo glyph at the right)
	if segmented then room = 0 end
	if frame.reset then
		frame.reset:ClearAllPoints()
		frame.reset:SetPoint("RIGHT", frame, "RIGHT", -(10 + room + 2), 0)
	end
	-- (room left for the undo glyph, left of the control)
	local textWidth = under and width - indent - 30 or width - indent - room - 44
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -y)
	frame:SetWidth(width)
	frame.label:SetJustifyH("LEFT")
	frame.label:SetWidth(textWidth)
	frame.label:ClearAllPoints()
	frame.label:SetPoint("TOPLEFT", frame, "TOPLEFT", indent + 10, -9)
	frame.desc:SetWidth(textWidth)
	frame.desc:ClearAllPoints()
	frame.desc:SetPoint("TOPLEFT", frame.label, "BOTTOMLEFT", 0, -3)
	frame.note:ClearAllPoints()
	frame.note:SetPoint("LEFT", frame.label, "LEFT", math.min(textWidth, U.Measure(frame.label, "GetStringWidth", 100)) + 8, 0)
	local height = 9 + Height(frame.label) + (frame.desc:IsShown() and 3 + Height(frame.desc, 12) or 0) + 9
	if frame.needs and frame.needs:IsShown() then
		frame.needs:SetWidth(textWidth)
		frame.needs:ClearAllPoints()
		frame.needs:SetPoint("TOPLEFT", frame.desc:IsShown() and frame.desc or frame.label, "BOTTOMLEFT", 0, -3)
		height = height + 3 + Height(frame.needs, 12)
	end
	-- (a row of choices: every choice in view, under its words)
	if segmented or under then
		-- (a control drawn for the room it has: the pictured choices, on as many columns as fit)
		if frame.control.Arrange then frame.control:Arrange(width - indent - 20) end
		frame.control:ClearAllPoints()
		frame.control:SetPoint("TOPLEFT", frame, "TOPLEFT", indent + 10, -height)
		height = height + frame.control:GetHeight() + 10
	end
	height = math.max(height, 38)
	frame:SetHeight(height)
	-- (under another option: a thin line where it steps in)
	frame.guide:SetShown(depth > 0)
	if depth > 0 then
		frame.guide:ClearAllPoints()
		frame.guide:SetPoint("TOPLEFT", frame, "TOPLEFT", indent - 6, -4)
		frame.guide:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", indent - 6, 4)
	end
	if frame.control and not segmented and not under then
		frame.control:ClearAllPoints()
		frame.control:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
	end
	frame.top = y
	return y + height + 2
end

-- A page's main switch (the one turning its feature on) at its heading's right: its words, then the switch.
-- w: the room it takes.
local function PlaceMain(frame, canvas, w)
	frame:ClearAllPoints()
	frame:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -6, 0)
	frame:SetSize(w, 34)
	frame.desc:Hide()
	frame.needs:Hide()
	frame.guide:Hide()
	frame.sep:Hide()
	frame.control:ClearAllPoints()
	frame.control:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
	frame.label:SetJustifyH("RIGHT")
	frame.label:SetWidth(math.ceil(U.Measure(frame.label, "GetStringWidth", 100)) + 2)
	frame.label:ClearAllPoints()
	frame.label:SetPoint("RIGHT", frame.control, "LEFT", -10, 0)
	frame.reset:ClearAllPoints()
	frame.reset:SetPoint("RIGHT", frame.label, "LEFT", -12, 0)
	frame.top = 0
end

-- The rows of a page of Options.lua ------------------------------------------------------------------------------

local function Choices(row)
	local list = {}
	local made = type(row.choices) == "function" and row.choices() or row.choices
	for _, choice in ipairs(made or {}) do list[#list + 1] = { id = choice[1], label = choice[2] } end
	return list
end

-- A list shown as a row of choices, every one in view: asked by its row, or a short list of short words (three
-- choices at most, fixed ones), which fits under its name in any language that keeps them short.
local SHORT_LIST = 34 -- the letters of all its choices, at most
local function ShortList(row)
	if row.segmented then return true end
	if type(row.choices) ~= "table" or #row.choices < 2 or #row.choices > 3 then return false end
	local letters = 0
	-- (letters, not bytes)
	for _, choice in ipairs(row.choices) do letters = letters + select(2, tostring(choice[2]):gsub("[^\128-\191]", "")) end
	return letters <= SHORT_LIST
end

-- The styles of the label and the tooltips as pictures: a small sample in each, its name under it, the chosen one
-- framed in gold. control:Arrange(width) lays them on as many columns as fit, control:Select(style) marks one.
local STYLE_CARD = { least = 118, gap = 8, picture = 40 }
local function StyleCards(frame, row, onPick)
	local holder = CreateFrame("Frame", nil, frame)
	holder.cards = {}
	for index, choice in ipairs(Choices(row)) do
		local card = CreateFrame("Button", nil, holder)
		card.key = choice.id
		Skin.ChoiceCard(card)
		card.picture, card.look = Skin.CreateWindow(nil, nil, card)
		card.look.minOpacity = nil -- (the opacity chosen, as it is)
		card.picture:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -6)
		card.picture:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -6)
		card.picture:SetHeight(STYLE_CARD.picture)
		card.picture:EnableMouse(false)
		local name = Skin.CreateText(card.picture, "GameTooltipTextSmall", Skin.RGB("good"))
		name:SetText(L.THEME_SAMPLE_NAME)
		name:SetPoint("TOPLEFT", card.picture, "TOPLEFT", 7, -6)
		name:SetPoint("RIGHT", card.picture, "RIGHT", -6, 0)
		local detail = Skin.CreateText(card.picture, "GameTooltipTextSmall", Skin.RGB("soft"))
		detail:SetText(L.THEME_SAMPLE_DETAIL)
		detail:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
		detail:SetPoint("RIGHT", card.picture, "RIGHT", -6, 0)
		for _, text in ipairs({ name, detail }) do
			if text.SetWordWrap then text:SetWordWrap(false) end
		end
		card.picture:Show()
		card.label = Skin.Text(card, "GameTooltipTextSmall", "soft")
		card.label:SetText(choice.label)
		card.label:SetPoint("TOPLEFT", card.picture, "BOTTOMLEFT", 0, -5)
		card.label:SetJustifyH("LEFT")
		card:SetScript("OnClick", function(self)
			Skin.Play("click")
			onPick(self.key)
		end)
		Skin.Tooltip(card, function() return { choice.label, row.desc } end)
		holder.cards[index] = card
	end
	function holder:Arrange(width)
		local gap = STYLE_CARD.gap
		-- (larger words: larger cards, their sample whole)
		local scale = math.max(1, Skin.TextScale())
		local columns = Skin.Within(math.floor((width + gap) / (STYLE_CARD.least * scale + gap)), 1, 4)
		-- (its lines even: six cards are three and three, never four and two)
		columns = math.ceil(#self.cards / math.ceil(#self.cards / columns))
		local cardWidth = math.floor((width - (columns - 1) * gap) / columns)
		-- (a long name on two lines: every card as tall as the tallest)
		local words = 0
		for _, card in ipairs(self.cards) do
			card.label:SetWidth(cardWidth - 12)
			words = math.max(words, Height(card.label, 12))
		end
		local picture = math.ceil(STYLE_CARD.picture * scale)
		local cardHeight = 6 + picture + 5 + words + 7
		for index, card in ipairs(self.cards) do
			local column, line = (index - 1) % columns, math.floor((index - 1) / columns)
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", self, "TOPLEFT", column * (cardWidth + gap), -line * (cardHeight + gap))
			card:SetSize(cardWidth, cardHeight)
			card.picture:SetHeight(picture)
		end
		local lines = math.ceil(#self.cards / columns)
		self:SetSize(width, lines * cardHeight + (lines - 1) * gap)
	end
	-- (each picture drawn with its style and the label's opacity of now; the chosen one framed in gold)
	function holder:Select(key)
		self.chosen = key
		local opacity = ns.db and ns.db.label and ns.db.label.bgOpacity
		for _, card in ipairs(self.cards) do
			card.look:SetFixedStyle(card.key, opacity)
			card.look:Layout()
			local on = card.key == key
			card:Choose(on)
			card.label:SetTextColor(ns.Skin.RGB(on and "gold" or "soft"))
		end
	end
	function holder:SetEnabled(on)
		for _, card in ipairs(self.cards) do card:SetEnabled(on) end
	end
	holder:Arrange(CONTROL * 2)
	return holder
end

-- A value changed: the page drawn again (the options under it, their state).
local function Changed()
	ns.RefreshSettingsWindow()
end

-- A list of choices, opened by a click.
local function ListControl(frame, row)
	local control = Skin.Dropdown(frame, function() return Choices(row) end, row.get, function(value)
		row.set(value)
		Changed()
	end, nil, 120, DROPDOWN_MOST)
	control:SetHeight(26)
	return control
end

local function Control(frame, row)
	if row.kind == "check" then
		local function Toggle()
			if not frame.usable then return Skin.Play("refuse") end
			row.set(not row.get())
			Skin.Play("mark")
			Changed()
		end
		frame.control = Skin.Switch(frame, Toggle)
		-- (the row's words switch it too)
		frame:SetScript("OnClick", Toggle)
	elseif row.kind == "slider" then
		frame.control = Skin.Slider(frame, row, function(value)
			row.set(value)
			Changed()
		end)
	elseif row.kind == "dropdown" and row.pictures == "style" then
		frame.control = StyleCards(frame, row, function(value)
			if not frame.usable then return Skin.Play("refuse") end
			row.set(value)
			Changed()
		end)
		frame.control.segmented = true
	elseif row.kind == "dropdown" and ShortList(row) then
		local list = {}
		for _, choice in ipairs(Choices(row)) do list[#list + 1] = { choice.id, choice.label } end
		local bar
		bar = Skin.Choices(frame, list, function(value)
			if not frame.usable then
				bar:Select(row.get())
				return Skin.Play("refuse")
			end
			row.set(value)
			Changed()
		end, 26)
		bar.segmented = true
		-- (the same as a list, for a page too narrow for the whole row: PlaceRow takes the one that fits)
		frame.bar, frame.list = bar, ListControl(frame, row)
		frame.list:Hide()
		frame.control = bar
	elseif row.kind == "dropdown" then
		frame.control = ListControl(frame, row)
	elseif row.kind == "button" then
		frame.control = Skin.Button(frame, type(row.text) == "string" and row.text or "", function(self)
			row.onClick(self)
			Changed()
		end, nil, 100)
	end
end

-- The settings changed from their defaults, by the words of their option: words -> { { path, value, default,
-- words } } (made again at each refresh: one walk of the profile).
local changedIndex = {}
local function IndexChanges()
	changedIndex = {}
	for _, changed in ipairs(ns.ChangedSettings and ns.ChangedSettings() or {}) do
		local list = changedIndex[changed.words] or {}
		list[#list + 1] = changed
		changedIndex[changed.words] = list
	end
end

-- A row's settings changed from their defaults (nil: none, or a row that is no setting of the profile).
local function RowChanges(row)
	if row.shortcut or not row.variable then return nil end
	local words = ns.OPTION_WORDS.variables[row.variable]
	return words and changedIndex[words] or nil
end

-- A page's changed settings: how many rows, and all their paths.
function ns.SettingsPageChanges(page)
	local count, paths = 0, {}
	for _, row in ipairs(page and page.rows or {}) do
		local changes = RowChanges(row)
		if changes then
			count = count + 1
			for _, changed in ipairs(changes) do
				for _, path in ipairs(changed.paths) do paths[#paths + 1] = path end
			end
		end
	end
	return count, paths
end

-- The family's page doing a row's job (its blue words open it).
local function NotePage(row)
	return row.yield and ns.YieldPage and ns.YieldPage(row.yield) or nil
end

-- A page's new settings (News.lua), and the pages shown while they had some: read once the window closes.
local newsRead = {}
local function NewVariables(page)
	local list = {}
	for _, new in ipairs(ns.NewSettings(page)) do list[new.row.variable] = true end
	return list
end

local function RefreshRow(frame)
	local row = frame.row
	if row.kind == "header" then return end
	if row.kind == "block" then return frame:Refresh() end
	local usable = ns.SettingsRowUsable(row)
	frame.usable = usable
	-- (only its name and its control are dimmed: why it is off and who does its job stay readable)
	local dim = usable and 1 or 0.45
	frame.label:SetAlpha(dim)
	frame.desc:SetAlpha(dim)
	local note = ns.SettingsRowNote(row)
	local new = not note and row.variable and not row.shortcut and frame.news and frame.news[row.variable]
	frame.note:Set(note or new and L.MENU_MORE_NEW or nil, new and "gold" or "blue")
	frame.note.page = note and NotePage(row) or nil
	frame.note:EnableMouse(frame.note.page ~= nil)
	local needs = ns.SettingsRowNeeds(row)
	frame.needs:SetText(needs or "")
	frame.needs:SetShown(needs ~= nil)
	local changes = RowChanges(row)
	local was = row.original and row.original()
	if was then changes = { was = was, back = row.revert } end
	frame.changes, frame.reset.changes = changes, changes
	frame.changedDot:SetShown(changes ~= nil)
	if not changes then frame.reset:Hide() end
	if row.kind == "button" and type(row.text) == "function" and frame.control then
		local ok, words = pcall(row.text)
		frame.control:SetText(ok and tostring(words or "") or "")
		if frame.control.Fit then frame.control:Fit() end
	end
	local control = frame.control
	if not control then return end
	if row.kind == "check" then
		control:Set(row.get())
	elseif row.kind == "slider" then
		control:Set(tonumber(row.get()) or row.min)
		control:SetUsable(usable)
	elseif control.segmented then
		control:Select(row.get())
	elseif row.kind == "dropdown" then
		control:Refresh()
	end
	if control.SetEnabled and row.kind ~= "slider" then
		control:SetEnabled(usable)
	end
	control:SetAlpha(dim)
end

-- A page's title (the home page: its general settings; the sidebar names Wanderer over it).
function ns.SettingsPageTitle(page)
	return page.key == "home" and L.SECTION_GENERAL or page.name
end

-- The quiet row folding a page's less used rows: its words, how many, a chevron (down once open).
local function FoldFrame(canvas, count, onClick)
	local frame = CreateFrame("Button", nil, canvas)
	frame.rule = GameRule(Skin.Rule(frame, false, 0.1))
	frame.rule:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	frame.rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	frame.hover = frame:CreateTexture(nil, "BACKGROUND")
	frame.hover:SetAllPoints()
	Skin.HoverTint(frame.hover)
	frame.hover:Hide()
	frame.label = Skin.Text(frame, "GameTooltipText", "soft")
	frame.label:SetText(L.SETTINGS_MORE)
	frame.label:SetPoint("LEFT", frame, "LEFT", 10, 0)
	frame.count = Skin.Chip(frame)
	frame.count:Set(tostring(count), "grey")
	frame.count:SetPoint("LEFT", frame.label, "LEFT", U.Measure(frame.label, "GetStringWidth", 100) + 8, 0)
	frame.sign = Skin.Glyph(frame, "chevron", 10)
	frame.sign:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
	frame:SetScript("OnEnter", function(self) self.hover:Show() end)
	frame:SetScript("OnLeave", function(self) self.hover:Hide() end)
	frame:SetScript("OnClick", onClick)
	return frame
end

-- The home page's tiles: a page each (Wanderer's, then the modules installed), its icon, its name, its state in
-- a few words and how many of its settings you changed; a click opens it. --------------------------------------------

-- A row other rows of its page sit under (they are greyed while it is off).
local function Leads(page, row)
	for _, other in ipairs(page.rows) do
		if other.parent == row then return true end
	end
	return false
end

-- A page's state in a few words (and true when its feature is off): off, else its first choices, else how many of
-- its switches are on.
local function PageSummary(page)
	local first = page.rows[1]
	if first and first.kind == "check" and first.get and not (first.parent or first.shortcut) and Leads(page, first) then
		local ok, on = pcall(first.get)
		if ok and not on then return L.SETTINGS_TILE_OFF, true end
	end
	local words, on, all = {}, 0, 0
	for _, row in ipairs(page.rows) do
		if not (row.advanced or row.shortcut) and row.get then
			if row.kind == "dropdown" and #words < 2 then
				local ok, value = pcall(row.get)
				for _, choice in ipairs(ok and Choices(row) or {}) do
					-- (the same words twice said once)
					if choice.id == value then
						if words[1] ~= tostring(choice.label) then words[#words + 1] = tostring(choice.label) end
						break
					end
				end
			elseif row.kind == "check" then
				local ok, value = pcall(row.get)
				all = all + 1
				if ok and value then on = on + 1 end
			end
		end
	end
	if words[1] then return table.concat(words, " · ") end
	if all > 0 then return L.SETTINGS_TILE_ON:format(on, all) end
	return nil
end

local function Tile(parent)
	local tile = CreateFrame("Button", nil, parent)
	Skin.ChoiceCard(tile)
	tile.icon = Skin.Icon(tile, 28)
	tile.icon:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, -10)
	tile.heading = Skin.Text(tile, "GameTooltipText", "text")
	tile.heading:SetPoint("LEFT", tile.icon, "RIGHT", 8, 0)
	tile.heading:SetJustifyH("LEFT")
	tile.count = Skin.Chip(tile)
	tile.count:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -8, -15)
	tile.summary = Skin.Text(tile, "GameTooltipTextSmall", "muted")
	tile:SetScript("OnClick", function(self)
		Skin.Play("click")
		ShowView(self.key)
	end)
	return tile
end

function ns.SettingsHomeTiles(canvas)
	local block = CreateFrame("Frame", nil, canvas)
	block.tiles = {}
	-- The pages offered now, their words read again.
	function block:Fill()
		local used = 0
		EachPage(function(page)
			if page.key ~= "home" and not page.part and page.rows[1] and page.group ~= "more" then
				used = used + 1
				local tile = self.tiles[used] or Tile(self)
				self.tiles[used] = tile
				tile.key = page.key
				tile.icon:Set(ns.SettingsPageIcon(page.key) or ICONS .. "INV_Misc_QuestionMark")
				tile.heading:SetText(ns.SettingsPageTitle(page))
				local summary, off = PageSummary(page)
				tile.summary:SetText(summary or "")
				tile.summary:SetTextColor(ns.Skin.RGB(off and "bad" or "muted"))
				tile.icon.texture:SetDesaturated(off and true or false)
				local count = ns.SettingsPageChanges(page)
				tile.count:Set(count > 0 and tostring(count) or nil, "gold")
				tile:Show()
			end
		end)
		for index = used + 1, #self.tiles do self.tiles[index]:Hide() end
		self.used = used
	end
	-- As many columns as fit (four at most), each row of tiles as tall as its tallest.
	function block:Layout(width)
		self:Fill()
		local gap = 10
		local columns = Skin.Within(math.floor((width + gap) / (TILE_LEAST + gap)), 1, 4)
		local tileWidth = math.floor((width - (columns - 1) * gap) / columns)
		-- (the words first, for their heights; each line of tiles as tall as its tallest)
		local heights = {}
		for index = 1, self.used do
			local tile = self.tiles[index]
			tile.heading:SetWidth(tileWidth - 10 - 28 - 8 - (tile.count:IsShown() and tile.count:GetWidth() + 12 or 8))
			tile.summary:SetWidth(tileWidth - 20)
			local line = math.floor((index - 1) / columns)
			-- (a long name on two lines beside its icon, the summary under both)
			local head = math.max(28, Height(tile.heading, 14))
			tile.summary:ClearAllPoints()
			tile.summary:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, -(10 + head + 7))
			heights[line] = math.max(heights[line] or 0, 10 + head + 7 + Height(tile.summary, 12) + 10)
		end
		local y = 0
		for index = 1, self.used do
			local tile = self.tiles[index]
			local line, column = math.floor((index - 1) / columns), (index - 1) % columns
			if column == 0 and line > 0 then y = y + heights[line - 1] + gap end
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", self, "TOPLEFT", column * (tileWidth + gap), -y)
			tile:SetSize(tileWidth, heights[line])
		end
		return self.used > 0 and y + heights[math.floor((self.used - 1) / columns)] or 0
	end
	function block:Refresh() self:Fill() end
	return block
end

local function PageView(page)
	local view = { page = page, frames = {}, folded = 0, cards = {} }
	function view:Build()
		-- (the intro: the words of its main switch, when it stands in the heading)
		Heading(self, ns.SettingsPageTitle(page), "", ns.SettingsPageIcon(page.key))
		-- At the title's right: the page back to its defaults (asked first), then its undo for a while.
		self.resetLink = Skin.CreateLink(self.canvas, "", function()
			if self.undoUntil and GetTime() < self.undoUntil and ns.CanUndoReset() then
				self.undoUntil = nil
				ns.UndoReset()
				Skin.Play("confirm")
				return Changed()
			end
			local count, paths = ns.SettingsPageChanges(page)
			if count == 0 then return end
			Skin.Ask(U.Plural(count, L.SETTINGS_PAGE_RESET_ASK_ONE, L.SETTINGS_PAGE_RESET_ASK), function()
				if not ns.ResetSettings(paths) then return end
				self.undoUntil = GetTime() + 10
				Changed()
				C_Timer.After(10.1, Changed)
			end)
		end)
		self.resetLink:Hide()
		for index, row in ipairs(page.rows) do
			local frame
			if row.kind == "header" then
				-- (a first section named as the page: its title says it already)
				if not (index == 1 and row.label == ns.SettingsPageTitle(page)) then frame = SectionFrame(self.canvas, row.label) end
			elseif row.kind == "block" then
				-- (a piece the page draws itself: cards, a card of the game's settings)
				frame = row.build(self.canvas)
			else
				-- (with a controller, its own words when it has them)
				frame = RowFrame(self.canvas, row.label, U.UsingPad() and row.descPad or row.desc)
				-- (over the sections' cards)
				frame:SetFrameLevel(self.canvas:GetFrameLevel() + 3)
				if row.icon then
					frame.icon = Skin.Icon(frame, 24)
					frame.icon:Set(row.icon, 1)
				end
				ChangeMarks(frame)
				Control(frame, row)
				if row.advanced then self.advanced = true end
				-- (the page's first row, a switch under nothing that nobody else does, that other rows sit under (or the home
				-- page's, Wanderer itself): its main switch, in the heading)
				if index == 1 and row.kind == "check" and not (row.parent or row.yield or row.needs or row.shortcut)
					and (page.key == "home" or Leads(page, row)) then self.main = frame end
			end
			if frame then
				frame.row = row
				self.frames[#self.frames + 1] = frame
			end
		end
		-- (the fold exists whenever the page has less used rows; Layout counts the ones offered now)
		if self.advanced then
			self.fold = FoldFrame(self.canvas, 0, function()
				Skin.Play("click")
				ns.SetSettingsPageUnfolded(page, not ns.SettingsPageUnfolded(page))
				Relayout()
			end)
		end
	end
	-- The rows shown first, then the fold, then (unfolded) the rows under it.
	function view:Layout(width)
		local pad = U.UsingPad()
		-- The heading: the icon, the title, the main switch's words under it, the switch at its right and the
		-- page's reset link under the switch. (too narrow for that: the switch is the first row, as before)
		local main = self.main
		local mainWidth = 0
		if main then
			local need = math.ceil(U.Measure(main.label, "GetStringWidth", 100)) + (main.control:GetWidth() or 40) + 44
			main.inHead = width - need - HEAD_ICON - 12 >= 240
			mainWidth = main.inHead and need or 0
			local desc = pad and main.row.descPad or main.row.desc
			self.intro:SetText(main.inHead and desc or "")
		end
		self.intro:SetShown((self.intro:GetText() or "") ~= "")
		local linkWidth = self.resetLink:IsShown() and (self.resetLink:GetWidth() or 0) or 0
		local right = math.max(mainWidth, linkWidth > 0 and linkWidth + 12 or 0)
		local left = HEAD_ICON + 12
		local inHead = main and main.inHead
		-- (a title the link would cut: the link goes under it)
		local under = not inHead and linkWidth > 0 and U.Measure(self.title, "GetStringWidth", 120) > width - 12 - left - right
		local linkTop = inHead and 38 or under and 2 + Height(self.title, 18) + 4 or 2
		local least = inHead and 34 + (linkWidth > 0 and 22 or 0) or under and linkTop + 22 or 0
		local y = LayoutHeading(self, width, right, least)
		local titleRoom = width - 12 - left - (under and 0 or right)
		self.title:SetWidth(math.max(60, titleRoom))
		self.resetLink:ClearAllPoints()
		self.resetLink:SetPoint("TOPRIGHT", self.canvas, "TOPRIGHT", -6, -linkTop)
		if inHead then PlaceMain(main, self.canvas, mainWidth) end
		self.linkWidth = linkWidth
		-- (a title cut there: no version chip after it)
		if self.version then
			self.chip:SetShown(U.Measure(self.title, "GetStringWidth", 120) + 10 + (self.chip:GetWidth() or 0) <= titleRoom)
		end
		-- (the pad can come or go while the window lives: each row's words, and the fold's count, follow it)
		self.folded = 0
		for _, frame in ipairs(self.frames) do
			local row = frame.row
			if row.kind ~= "header" and row.kind ~= "block" and frame.desc then
				local desc = pad and row.descPad or row.desc
				frame.desc:SetText(desc or "")
				frame.desc:SetShown(desc ~= nil and desc ~= "" and not (frame == main and main.inHead))
				if row.advanced and not (row.hidden and row.hidden()) then self.folded = self.folded + 1 end
			end
		end
		-- Each section's rows on one card, a thin line between two of them.
		local cards, card, firstInCard = 0, nil, false
		local canvas = self.canvas
		local function CloseCard()
			if not card then return end
			card:SetHeight(math.max(1, y - 2 - card.top))
			card = nil
		end
		local function OpenCard()
			cards = cards + 1
			card = self.cards[cards]
			if not card then
				card = Skin.Panel(canvas)
				card:SetFrameLevel(canvas:GetFrameLevel() + 1)
				card:EnableMouse(false)
				self.cards[cards] = card
			end
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -y)
			card:SetWidth(width - 6)
			card.top = y
			card:Show()
			firstInCard = true
		end
		local placed = 0
		local function Place(frame)
			if frame.row.kind == "header" then
				CloseCard()
				y = PlaceSection(frame, canvas, y, width, placed == 0)
			elseif frame.row.kind == "block" then
				CloseCard()
				y = y + (placed > 0 and 8 or 0)
				frame:ClearAllPoints()
				frame:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -y)
				local height = frame:Layout(width - 6)
				frame:SetSize(width - 6, height)
				frame.top = y
				y = y + height + 8
			else
				if not card then OpenCard() end
				y = PlaceRow(frame, canvas, y, width - 6, Depth(frame.row))
				frame.sep:SetShown(not firstInCard)
				firstInCard = false
			end
			placed = placed + 1
		end
		for _, frame in ipairs(self.frames) do
			-- (row.hidden(): a row not offered now, the placing under the controller)
			local hidden = frame.row.hidden and frame.row.hidden()
			if frame == main and main.inHead then
				frame:Show()
			elseif not frame.row.advanced then
				frame:SetShown(not hidden)
				if not hidden then Place(frame) end
			end
		end
		CloseCard()
		if self.fold then self.fold:SetShown(self.folded > 0) end
		if self.fold and self.folded == 0 then
			for _, frame in ipairs(self.frames) do
				if frame.row.advanced then frame:Hide() end
			end
		elseif self.fold then
			local open = ns.SettingsPageUnfolded(page)
			self.fold.count:Set(tostring(self.folded), "grey")
			y = y + (placed > 0 and 14 or 0)
			self.fold:ClearAllPoints()
			self.fold:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -y)
			self.fold:SetSize(width - 6, 34)
			Skin.SetGlyph(self.fold.sign, open and "down" or "chevron")
			self.fold.top = y
			y = y + 36
			placed = open and 0 or placed
			for _, frame in ipairs(self.frames) do
				if frame.row.advanced then
					local shown = open and not (frame.row.hidden and frame.row.hidden())
					frame:SetShown(shown)
					if shown then Place(frame) end
				end
			end
			CloseCard()
		end
		for index = cards + 1, #self.cards do self.cards[index]:Hide() end
		return y + 20
	end
	function view:Refresh()
		IndexChanges()
		local news = NewVariables(page)
		for _, frame in ipairs(self.frames) do
			frame.news = news
			RefreshRow(frame)
		end
		if next(news) then newsRead[page.key] = page end
		local count = ns.SettingsPageChanges(page)
		if self.undoUntil and GetTime() < self.undoUntil and ns.CanUndoReset() then
			self.resetLink:SetLabel(L.CHANGES_UNDO)
			self.resetLink:Show()
		else
			self.undoUntil = nil
			self.resetLink:SetLabel(L.SETTINGS_PAGE_RESET:format(count))
			self.resetLink:SetShown(count > 0)
		end
		-- (its words changed what the heading needs: drawn again)
		if self.linkWidth ~= (self.resetLink:IsShown() and self.resetLink:GetWidth() or 0) and views[current] == self then Relayout() end
	end
	function view:FrameOf(row)
		for _, frame in ipairs(self.frames) do
			if frame.row == row then return frame end
		end
	end
	return view
end

-- Predefined styles: the cards of Themes.lua -----------------------------------------------------------------------

local function ThemesView()
	local view = {}
	function view:Build()
		Heading(self, L.PAGE_THEMES, L.THEMES_DESC, ns.SettingsPageIcon("themes"))
		self.custom = Skin.Text(self.canvas, "GameTooltipTextSmall", "muted")
		self.custom:SetText(L.THEMES_CUSTOM)
		self.grid = ns.CreateThemeGrid(self.canvas, {
			onRefresh = function(key) self.custom:SetShown(key == nil) end,
		})
	end
	function view:Layout(width)
		local y = LayoutHeading(self, width)
		self.grid:Layout(self.base, width - 6, HEADING_GAP)
		y = y + self.grid:Height() + 12
		self.custom:ClearAllPoints()
		self.custom:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
		self.custom:SetWidth(width - 10)
		return y + 30
	end
	function view:Refresh() self.grid:Refresh() end
	return view
end

-- Ways to play: the cards of Playstyles.lua ---------------------------------------------------------------------
-- The same grid and panel as the welcome. Here a way is asked first (how many settings change, which ones),
-- and the one taken can be undone for the session.

local ASK_LISTED = 8 -- the settings named in the question, the rest counted

local function PlaystylesView()
	local view = {}
	local function Ask(key)
		if InCombatLockdown() then return Skin.Play("refuse") end
		local changes, done = ns.PlaystyleChanges(key)
		local function Apply()
			if ns.ApplyPlaystyle(key, true) then Skin.Play("confirm") else Skin.Play("refuse") end
			Relayout()
		end
		if not changes[1] then return Apply() end
		-- (the settings named, the first ones; those without words only counted)
		local names = {}
		for _, change in ipairs(changes) do
			if change.words and #names < ASK_LISTED then names[#names + 1] = change.words end
		end
		local named = #names
		local list = table.concat(names, ", ")
		if #changes > named then list = list .. "  " .. L.PLAY_MORE:format(#changes - named) end
		local ask = done > 0 and L.PLAY_APPLY_ASK_DONE:format(#changes, done) or L.PLAY_APPLY_ASK:format(#changes)
		local text = ask .. "\n\n" .. Skin.Colorize(list, "muted")
		if ns.PlaystyleShared() then text = text .. "\n\n" .. Skin.Colorize(L.PLAY_SHARED_WARN, "warn") end
		Skin.Ask(text, Apply)
	end
	function view:Build()
		Heading(self, L.PAGE_PLAYSTYLES, L.PLAYSTYLES_DESC, ns.SettingsPageIcon("playstyles"))
		self.grid = ns.CreatePlaystyleGrid(self.canvas, {
			onPick = Ask,
			onGet = function(offer) if offer then ShowView("module:" .. offer.key) end end,
		})
		self.undo = Skin.Button(self.canvas, L.PLAY_UNDO, function()
			if ns.UndoPlaystyle() then Skin.Play("confirm") else Skin.Play("refuse") end
			Relayout()
		end, nil, 120)
		Skin.Tooltip(self.undo, { L.PLAY_UNDO, L.PLAY_UNDO_DESC })
	end
	function view:Layout(width)
		-- (said otherwise under a controller: no hovering there)
		self.intro:SetText(U.UsingPad() and L.PLAYSTYLES_DESC_PAD or L.PLAYSTYLES_DESC)
		local y = LayoutHeading(self, width)
		y = y + self.grid:Layout(self.base, width - 6, HEADING_GAP)
		self.undo:ClearAllPoints()
		self.undo:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -(y + 12))
		self.undo:SetShown(ns.CanUndoPlaystyle())
		return y + 12 + (self.undo:IsShown() and self.undo:GetHeight() + 20 or 0)
	end
	function view:Refresh()
		local way = ns.CurrentPlaystyle()
		self.chip:Set(ns.PlaystyleWords(way), ns.PLAYSTYLES[way] and "gold" or "grey")
		self.undo:SetShown(ns.CanUndoPlaystyle())
		self.grid:Refresh()
	end
	return view
end

-- Keys ------------------------------------------------------------------------------------------------------------
-- Every key of Wanderer and of its modules, set right here: a click, then the key (with Shift, Ctrl or Alt);
-- Escape keeps the one there was. A key another action uses is asked first. Never in a fight.

local KEYS = { "WANDERER_REVEAL", "WANDERER_MARKERS", "WANDERER_TODO", "WANDERER_PHOTO", "WANDERER_LOOTHISTORY",
	"WANDERER_SPARKLE_IGNORE", "CLICK WandererCampfire:LeftButton", "CLICK WandererFishingButton:LeftButton" }

-- The game's keys of an action: the first, the second.
local function KeysOf(command)
	if not GetBindingKey then return nil end
	local first, second = GetBindingKey(command)
	return type(first) == "string" and first ~= "" and first or nil, type(second) == "string" and second ~= "" and second or nil
end


local function SaveKeys()
	if SaveBindings then pcall(SaveBindings, GetCurrentBindingSet and GetCurrentBindingSet() or 1) end
	if ns.RefreshPadShortcuts then ns.RefreshPadShortcuts() end
end

-- The action on this key, in place of its first key (its second stays); true when set.
function ns.SetKey(command, key)
	if InCombatLockdown() or not SetBinding then return false end
	local first = KeysOf(command)
	if first and first ~= key then pcall(SetBinding, first) end
	local ok, set = pcall(SetBinding, key, command)
	if not ok or set == false then
		if first and first ~= key then pcall(SetBinding, first, command) end
		return false
	end
	SaveKeys()
	return true
end

-- Its keys let go.
function ns.ClearKeys(command)
	if InCombatLockdown() or not SetBinding then return false end
	local first, second = KeysOf(command)
	if first then pcall(SetBinding, first) end
	if second then pcall(SetBinding, second) end
	SaveKeys()
	return true
end

-- The commands of the game's list, in its order.
local function Commands()
	local list = {}
	if not (GetNumBindings and GetBinding) then return list end
	for index = 1, GetNumBindings() do
		local command = GetBinding(index)
		if type(command) == "string" then list[#list + 1] = command end
	end
	return list
end

-- Wanderer's keys, then each module's (its commands are named after its folder: WANDERERCHAT_REPLY...).
local function KeyGroups()
	local groups = { { title = L.ADDON_TITLE, commands = KEYS } }
	local all = Commands()
	for _, module in ipairs(ns.LOADED or {}) do
		if type(module.addon) == "string" then
			local prefix, list = module.addon:upper() .. "_", {}
			for _, command in ipairs(all) do
				if command:sub(1, #prefix) == prefix then list[#list + 1] = command end
			end
			local title, group = ns.ModuleName(module.key) or module.title or module.addon, nil
			-- (a module of two folders: one group)
			for _, known in ipairs(groups) do
				if known.title == title then group = known end
			end
			if group then
				for _, command in ipairs(list) do group.commands[#group.commands + 1] = command end
			elseif list[1] then
				groups[#groups + 1] = { title = title, commands = list }
			end
		end
	end
	return groups
end

-- Every action a key may serve (Pad.lua holds those given a controller's button).
function ns.KeyCommands()
	local list = {}
	for _, group in ipairs(KeyGroups()) do
		for _, command in ipairs(group.commands) do list[#list + 1] = command end
	end
	return list
end

local function KeysView()
	local view = { frames = {} }
	local function Said(text)
		view.status:SetText(text or "")
	end
	-- (its keys changed, or listening: as wide as their words now, the page laid out for them)
	local function Drawn()
		if views[current] == view then Relayout() end
	end
	local function Take(frame, key)
		local command = frame.command
		local function Put()
			if not ns.SetKey(command, key) then return Said(L.NOT_IN_FIGHT) end
			Skin.Play("confirm")
			Drawn()
		end
		-- (a controller's button: never one the game cannot do without; one its bars use too, asked first)
		if ns.Skin.IsPadKey(key) then
			local free, shared = ns.PadKeyFree(key)
			if free ~= true then
				Skin.Play("refuse")
				return Said(free)
			end
			if shared then
				Skin.Ask(L.KEYS_PAD_BARS:format(ns.Skin.KeyText(key), ns.Skin.BindingName(command)), Put)
				return
			end
		end
		local action = GetBindingAction and GetBindingAction(key)
		if type(action) == "string" and action ~= "" and action ~= command then
			-- (another action's key: asked first)
			Skin.Ask(L.SETTINGS_KEY_TAKEN:format(ns.Skin.KeyText(key), ns.Skin.BindingName(action), ns.Skin.BindingName(command)), Put)
			return
		end
		Put()
	end
	local function KeyRow(command)
		local frame = RowFrame(view.canvas, ns.Skin.BindingName(command))
		frame.command = command
		local holder = CreateFrame("Frame", nil, frame)
		holder:SetSize(CONTROL, 26)
		holder.key = Skin.Button(holder, "", function()
			Said(nil)
			local listening = frame.listener:Listening()
			-- (keys are never set in a fight)
			if not listening and InCombatLockdown() then
				Skin.Play("refuse")
				return Said(L.NOT_IN_FIGHT)
			end
			frame.listener:Set(not listening)
		end, nil, 130)
		holder.key:SetPoint("RIGHT", holder, "RIGHT", -KEY_CLEAR, 0)
		function holder:Fit()
			self.key:Fit()
			self:SetWidth(self.key:GetWidth() + KEY_CLEAR)
		end
		-- (the kit's listening: Escape, the modifiers, a fight, one row at a time)
		frame.listener = Skin.KeyListener(holder.key, {
			onChange = function(listening)
				Drawn()
				-- (a controller in use: which of its buttons may be pressed, and the one that gives up)
				if U.UsingPad() then Said(listening and L.KEYS_PAD_PRESS or nil) end
			end,
			onKey = function(full) Take(frame, full) end,
		})
		holder.clear = Skin.GlyphButton(holder, "close", 9, L.SETTINGS_KEY_CLEAR, function()
			if not ns.ClearKeys(command) then
				Skin.Play("refuse")
				return Said(L.NOT_IN_FIGHT)
			end
			Drawn()
		end)
		holder.clear:SetSize(20, 20)
		holder.clear:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
		frame.control = holder
		function frame:Refresh()
			local first, second = KeysOf(command)
			local words = first and ns.Skin.KeyText(first) or L.SETTINGS_KEY_NONE
			if second then words = words .. ", " .. ns.Skin.KeyText(second) end
			local listening = self.listener and self.listener:Listening()
			holder.key:SetText(listening and L.WELCOME_REVEAL_PRESS or words)
			holder.key.caption:SetTextColor(unpack(listening and Skin.COLORS.gold or (first and Skin.COLORS.text or Skin.COLORS.muted)))
			holder.clear:SetShown(first ~= nil and not listening)
		end
		return frame
	end
	function view:Build()
		Heading(self, L.KEYBINDS, L.SETTINGS_KEYS_DESC, ns.SettingsPageIcon("keys"))
		self.status = Skin.Text(self.canvas, "GameTooltipTextSmall", "warn")
		for _, group in ipairs(KeyGroups()) do
			local section = SectionFrame(self.canvas, group.title)
			self.frames[#self.frames + 1] = section
			for _, command in ipairs(group.commands) do self.frames[#self.frames + 1] = KeyRow(command) end
		end
		-- (the page left: what was said goes; the listening stops with its button, or as a fight begins)
		self.canvas:HookScript("OnHide", function() Said(nil) end)
	end
	function view:Layout(width)
		-- (said otherwise under a controller: these keys are a keyboard's)
		self.intro:SetText(U.UsingPad() and L.SETTINGS_KEYS_DESC_PAD or L.SETTINGS_KEYS_DESC)
		local y = LayoutHeading(self, width)
		self.status:ClearAllPoints()
		self.status:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -(y - HEADING_GAP + 6))
		self.status:SetWidth(width)
		for index, frame in ipairs(self.frames) do
			if frame.command then
				-- (its words first: the row is laid out for them)
				frame:Refresh()
				y = PlaceRow(frame, self.canvas, y, width - 6, 0)
			else
				y = PlaceSection(frame, self.canvas, y, width, index == 1)
			end
		end
		return y + 20
	end
	function view:Refresh()
		for _, frame in ipairs(self.frames) do
			if frame.Refresh then frame:Refresh() end
		end
	end
	return view
end

-- What you changed (Changes.lua): a line per setting, its value beside the default, a reset each ---------------------

local function ChangesView()
	local view = { fixed = true }
	local ROWS = 14
	function view:Build()
		Heading(self, L.CHANGES_TITLE, L.CHANGES_DESC, ns.SettingsPageIcon("changes"))
		self.undo = Skin.Button(self.canvas, L.CHANGES_UNDO, function()
			ns.UndoReset()
			Changed()
		end, nil, 80)
		self.undo:SetHeight(Skin.BUTTON.small)
		Skin.Tooltip(self.undo, L.CHANGES_UNDO_DESC)
		self.count = Skin.Text(self.canvas, "GameTooltipTextSmall", "muted")
	end
	function view:Draw()
		local list = self.list
		if not list then return end
		local all = ns.ChangedSettings()
		local offset = list:Clamp(#all)
		for index, row in ipairs(list.rows) do
			local changed = all[offset + index]
			if changed then
				local words = changed.words
				local label = words.label or changed.path
				local value, default = ns.SettingText(words, changed.value), ns.SettingText(words, changed.default)
				-- (a narrow page has no room for the columns: your value beside the name, both values in the tooltip)
				row:Fill({ name = self.columns[1].gone and label .. "  " .. Skin.Colorize(value, "gold") or label, icon = false,
					tip = { label, words.page or "", L.CHANGES_COL_YOURS .. ": " .. value, L.CHANGES_COL_DEFAULT .. ": " .. default, changed.path } },
					false, { value = value, default = default },
					words.page, "grey", L.CHANGES_RESET, function()
						ns.ResetSettings(changed.paths)
						Changed()
					end)
			else
				row:Fill(nil)
			end
		end
		list.empty:SetShown(#all == 0)
		self.count:SetText(#all > 0 and U.Plural(#all, L.CHANGES_COUNT_ONE, L.CHANGES_COUNT) or "")
	end
	function view:Layout(width)
		-- (the undo at the title's right: the title and its words leave it its room)
		-- (or under the title, when it would cut it)
		self.undo:SetShown(ns.CanUndoReset())
		local right = self.undo:IsShown() and self.undo:GetWidth() + 12 or 0
		local titleRoom = width - 12 - HEAD_ICON - 12
		local under = right > 0 and U.Measure(self.title, "GetStringWidth", 120) > titleRoom - right
		local undoTop = under and 2 + Height(self.title, 18) + 4 or 2
		local y = LayoutHeading(self, width, right, right > 0 and undoTop + 26 or 0)
		self.title:SetWidth(math.max(60, titleRoom - (under and 0 or right)))
		if not self.list then
			-- (its columns laid out by the first Resize, for the page's own width)
			self.columns = {
				{ key = "value", title = L.CHANGES_COL_YOURS, width = 120, grow = 1, drop = 1 },
				{ key = "default", title = L.CHANGES_COL_DEFAULT, width = 120, drop = 2 },
			}
			self.list = Skin.Table(self.canvas, {
				width = 100, rows = ROWS, rowHeight = Skin.ROW.rich, icon = false, action = math.floor(70 * math.max(1, Skin.TextScale() / 1.3)), nameTitle = L.CHANGES_COL_OPTION,
				nameLeast = 200, columns = self.columns, onDraw = function() self:Draw() end,
			})
			-- (a setting's whole name and its values, on two lines when they are long)
			self.list:EachRow(function(row)
				for _, text in ipairs({ row.name, row.cells.value, row.cells.default }) do
					text:SetWordWrap(true)
					text:SetMaxLines(2)
				end
			end)
			self.list.empty:SetText(L.CHANGES_NONE)
		end
		self.list:ClearAllPoints()
		self.list:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
		self.list:Resize(width - 6, contentBox:GetHeight() - y - 30)
		self.undo:ClearAllPoints()
		self.undo:SetPoint("TOPRIGHT", self.canvas, "TOPRIGHT", -6, -undoTop)
		self.count:ClearAllPoints()
		self.count:SetPoint("TOPLEFT", self.list, "BOTTOMLEFT", 6, -8)
		return contentBox:GetHeight()
	end
	function view:Refresh() self:Draw() end
	return view
end

-- Pieces on the screen (Place.lua) ------------------------------------------------------------------------------

local function PlaceView()
	local view = {}
	function view:Build()
		Heading(self, L.PLACING_TITLE, L.PLACING_DESC, ns.SettingsPageIcon("place"))
		self.button = Skin.Button(self.canvas, L.PLACING_BUTTON, function()
			ns.CloseSettings()
			ns.PlaceMode()
		end, "main", 160)
	end
	function view:Layout(width)
		self.intro:SetText(U.UsingPad() and L.PLACING_DESC_PAD or L.PLACING_DESC)
		local y = LayoutHeading(self, width)
		self.button:ClearAllPoints()
		self.button:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
		return y + self.button:GetHeight() + 20
	end
	function view:Refresh() end
	return view
end

-- A module turned off (Modules.lua): one card, its icon, what it does, its switch --------------------------------

local function ModuleView(part)
	local view = {}
	function view:Build()
		Heading(self, ns.ModuleName(part), nil, U.ModuleIcon(part.addon))
		self.card = Skin.Panel(self.canvas)
		self.text = Skin.Text(self.card, "GameTooltipText", "text")
		self.text:SetText(L[part.text])
		self.how = Skin.Text(self.card, "GameTooltipTextSmall", "muted")
		self.how:SetText(ns.ModuleOld(part.addon) and L.MODULES_OLD_TEXT:format(ns.ModuleName(part)) or L.MODULES_RELOAD_DESC)
		-- (turned on: the reload is offered at once, and again by the same button)
		self.get = Skin.Button(self.card, L.MODULE_TURN_ON, function()
			if not ns.ModuleOn(part.addon) and not ns.SetModule(part.addon, true) then return Skin.Play("refuse") end
			Skin.Play("confirm")
			Changed()
			ns.OfferReload(true)
		end, "main", 160)
	end
	function view:Layout(width)
		local y = LayoutHeading(self, width)
		local inner = width - 6 - 16 - 16
		self.card:ClearAllPoints()
		self.card:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
		for _, text in ipairs({ self.text, self.how }) do text:SetWidth(inner) end
		self.text:ClearAllPoints()
		self.text:SetPoint("TOPLEFT", self.card, "TOPLEFT", 16, -16)
		self.how:ClearAllPoints()
		self.how:SetPoint("TOPLEFT", self.text, "BOTTOMLEFT", 0, -8)
		self.get:ClearAllPoints()
		self.get:SetPoint("TOPLEFT", self.how, "BOTTOMLEFT", 0, -16)
		local height = 16 + Height(self.text) + 8 + Height(self.how, 12) + 16
			+ self.get:GetHeight() + 16
		self.card:SetSize(width - 6, math.max(height, 72))
		return y + math.max(height, 72) + 20
	end
	function view:Refresh()
		local on = ns.ModuleOn(part.addon)
		self.chip:Set(on and L.MODULE_ON_SOON or L.MODULE_OFF, on and "gold" or "grey")
		self.get:SetText(on and L.RELOAD_NOW or L.MODULE_TURN_ON)
		self.get:SetEnabled(not ns.ModuleOld(part.addon))
	end
	return view
end

-- News (News.lua): every addon's news of its version ------------------------------------------------------------

-- A line leading to a setting: its name, where it is (the search's results, the new settings). go(button.result).
-- (two lines, taller with very large words)
local function ResultHeight() return math.max(42, math.floor(33 * Skin.TextScale())) end
local function ResultButton(canvas, go)
	local button = CreateFrame("Button", nil, canvas)
	button:SetHeight(ResultHeight())
	button.hover = button:CreateTexture(nil, "BACKGROUND")
	button.hover:SetAllPoints()
	Skin.HoverTint(button.hover)
	button.hover:Hide()
	button.label = Skin.Text(button, "GameTooltipText", "text")
	button.label:SetPoint("TOPLEFT", button, "TOPLEFT", 10, -6)
	button.label:SetPoint("RIGHT", button, "RIGHT", -24, 0)
	if button.label.SetWordWrap then button.label:SetWordWrap(false) end
	button.where = Skin.Text(button, "GameTooltipTextSmall", "muted")
	button.where:SetPoint("TOPLEFT", button.label, "BOTTOMLEFT", 0, -3)
	button.where:SetPoint("RIGHT", button, "RIGHT", -24, 0)
	if button.where.SetWordWrap then button.where:SetWordWrap(false) end
	button.more = Skin.Glyph(button, "chevron", 10)
	button.more:SetPoint("RIGHT", button, "RIGHT", -8, 0)
	button:SetScript("OnEnter", function(self) self.hover:Show() end)
	button:SetScript("OnLeave", function(self) self.hover:Hide() end)
	button:SetScript("OnClick", function(self)
		Skin.Play("click")
		go(self.result)
	end)
	return button
end

local function NewsView()
	local view = { blocks = {} }
	function view:Build()
		Heading(self, L.NEWS_SHOW, nil, ns.SettingsPageIcon("news"))
		self.chip:Set(L.NEWS_VERSION:format(U.AddonMeta("Wanderer", "Version") or "?"), "grey")
		-- (read here: seen, as the card closed)
		self.canvas:HookScript("OnShow", ns.NewsSeen)
		-- (the new settings first, each opening its own; they stay here until the window closes)
		self.new = {}
		for index, new in ipairs(ns.NewSettings()) do
			if index == 1 then self.newTitle = Skin.Caps(self.canvas, L.NEWS_SETTINGS, "kicker") end
			local button = ResultButton(self.canvas, function(result) ShowView(result.key, result.row) end)
			button.result = { key = new.page.key, row = new.row }
			button.label:SetText(new.row.label)
			button.where:SetText(new.page.name .. (new.row.section and new.row.section ~= new.page.name and " · " .. new.row.section or ""))
			self.new[index] = button
		end
		for _, section in ipairs(ns.NewsSections(false)) do
			local block = { lines = {} }
			block.name = Skin.CreateText(self.canvas, "GameTooltipHeaderText", ns.Skin.RGB("gold"))
			block.name:SetText(section.name)
			block.rule = GameRule(Skin.Rule(self.canvas, false, 0.14))
			for _, line in ipairs(section.lines) do
				local mark = self.canvas:CreateTexture(nil, "ARTWORK")
				mark:SetSize(5, 5)
				mark:SetColorTexture(ns.Skin.RGB("gold", 0.8))
				local text = Skin.Text(self.canvas, "GameTooltipText", "text")
				text:SetText(line)
				block.lines[#block.lines + 1] = { mark = mark, text = text }
			end
			self.blocks[#self.blocks + 1] = block
		end
	end
	function view:Layout(width)
		local y = LayoutHeading(self, width)
		if self.newTitle then
			self.newTitle:ClearAllPoints()
			self.newTitle:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
			y = y + 22
			-- (two columns when the page is wide enough)
			local columns = width >= 760 and 2 or 1
			local each = math.floor((width - 6) / columns)
			for index, button in ipairs(self.new) do
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", ((index - 1) % columns) * each, -(y + math.floor((index - 1) / columns) * (ResultHeight() + 2)))
				button:SetWidth(each - 4)
			end
			y = y + math.ceil(#self.new / columns) * (ResultHeight() + 2) + 14
		end
		for index, block in ipairs(self.blocks) do
			if index > 1 then y = y + 18 end
			block.name:ClearAllPoints()
			block.name:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
			y = y + Height(block.name, 16) + 6
			block.rule:ClearAllPoints()
			block.rule:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
			block.rule:SetPoint("RIGHT", self.canvas, "RIGHT", -6, 0)
			y = y + 10
			for _, line in ipairs(block.lines) do
				line.text:SetWidth(width - 30)
				line.text:ClearAllPoints()
				line.text:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 16, -y)
				line.mark:ClearAllPoints()
				line.mark:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 3, -(y + 6))
				y = y + Height(line.text) + 9
			end
		end
		return y + 20
	end
	function view:Refresh() end
	return view
end

-- Search ----------------------------------------------------------------------------------------------------------
-- Every row's name and description, its page and section, and who does its job; the pages by their names. Found
-- by their names first. A result opens its page there, the row lit a moment.

local SYSTEM = { { "keys", "KEYBINDS" }, { "changes", "CHANGES_TITLE" }, { "place", "PLACING_TITLE" }, { "news", "NEWS_SHOW" } }

function ns.SearchSettings(query)
	local folded = U.Fold(query or "")
	local named, described, cut = {}, {}, 0
	-- (by name: all kept, they are what was asked for; by description: MAX_RESULTS at most, the rest counted, said by the view)
	local function Add(list, result)
		if list == described and #described >= MAX_RESULTS then
			cut = cut + 1
		else
			list[#list + 1] = result
		end
	end
	for _, page in ipairs(ns.SETTINGS_PAGES) do
		-- (a module turned off: no settings to find there)
		if not page.part and U.Matches(page.name, folded, true) then Add(named, { key = page.key, label = page.name }) end
		for _, row in ipairs(page.rows) do
			-- (a shortcut of the home page: the setting is found on its own page)
			-- (nor a row not offered now, nor one whose twin is found on another page)
			if row.kind ~= "header" and row.kind ~= "block" and not row.shortcut and not (row.twin and row.twin()) and not (row.hidden and row.hidden()) then
				local where = page.name
				if row.section and row.section ~= page.name then where = where .. " · " .. row.section end
				local result = { key = page.key, row = row, label = row.label, where = where }
				if U.Matches(row.label, folded, true) then
					Add(named, result)
				elseif U.Matches(table.concat({ (U.UsingPad() and row.descPad or row.desc) or "", row.section or "", page.name, ns.SettingsRowNote(row) or "" }, " "),
					folded, true) then
					Add(described, result)
				end
			end
		end
	end
	for _, system in ipairs(SYSTEM) do
		if U.Matches(L[system[2]], folded, true) then Add(named, { key = system[1], label = L[system[2]] }) end
	end
	-- (a key by its action's name: the Keys page)
	for _, group in ipairs(KeyGroups()) do
		for _, command in ipairs(group.commands) do
			if U.Matches(ns.Skin.BindingName(command), folded, true) then
				Add(named, { key = "keys", label = ns.Skin.BindingName(command), where = L.KEYBINDS })
			end
		end
	end
	for _, result in ipairs(described) do named[#named + 1] = result end
	return named, cut
end

local function ResultsView()
	local view = { buttons = {}, results = {} }
	function view:Build()
		Heading(self, "")
		self.none = Skin.Empty(self.canvas, L.NOTHING_FOUND)
	end
	local function Go(result)
		search:SetText("")
		search:ClearFocus()
		ShowView(result.key, result.row)
	end
	view.Go = Go
	local function Button(index)
		local button = view.buttons[index]
		if button then return button end
		button = ResultButton(view.canvas, Go)
		view.buttons[index] = button
		return button
	end
	function view:Fill(query)
		local cut
		self.results, cut = ns.SearchSettings(query)
		local count = #self.results
		self.title:SetText(count > 0 and (U.Plural(count, L.SETTINGS_RESULT_ONE, L.SETTINGS_RESULTS)
			.. ((cut or 0) > 0 and "  " .. L.PLAY_MORE:format(cut) or "")) or "")
		self.none:SetShown(count == 0)
		for index, result in ipairs(self.results) do
			local button = Button(index)
			button.result = result
			button.label:SetText(result.label or "")
			button.where:SetText(result.where or L.SETTINGS_PAGE)
			button:Show()
		end
		for index = count + 1, #self.buttons do self.buttons[index]:Hide() end
	end
	function view:Layout(width)
		local y = LayoutHeading(self, width)
		for index = 1, #self.results do
			local button = self.buttons[index]
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -y)
			button:SetWidth(width - 6)
			y = y + ResultHeight() + 2
		end
		return y + 20
	end
	function view:Refresh() end
	return view
end

-- The window -------------------------------------------------------------------------------------------------------

local function MakeView(key)
	local view
	if key == "themes" then view = ThemesView()
	elseif key == "playstyles" then view = PlaystylesView()
	elseif key == "keys" then view = KeysView()
	elseif key == "changes" then view = ChangesView()
	elseif key == "place" then view = PlaceView()
	elseif key == "news" then view = NewsView()
	elseif key == "results" then view = ResultsView()
	elseif pageByKey[key] and pageByKey[key].part then view = ModuleView(pageByKey[key].part)
	elseif pageByKey[key] then view = PageView(pageByKey[key])
	end
	if not view then return nil end
	-- ("What you changed" keeps its old name: /fstack, the tests)
	view.canvas = CreateFrame("Frame", key == "changes" and "WandererChanges" or nil, contentBox)
	view.canvas:SetSize(1, 1)
	view.canvas:Hide()
	view:Build()
	views[key] = view
	return view
end

-- The sidebar by subject, Wanderer's own pages and its modules' together; a module keeps its place turned on or off.
local GROUPS = {
	{ "wanderer", "ADDON_TITLE", { "home", "modules", "themes", "playstyles", "profiles" } },
	{ "screen", "GROUP_SCREEN", { "interface", "unitframes", "bars", "tooltips", "image" } },
	{ "world", "SECTION_IN_WORLD", { "names", "label", "conversations", "immersion", "module:adventures", "module:maps", "module:bestiary" } },
	{ "character", "GROUP_CHARACTER", { "practical", "module:outfits", "module:training", "module:professions" } },
	{ "goods", "GROUP_GOODS", { "module:bags", "module:auction", "module:mail" } },
	{ "people", "GROUP_PEOPLE", { "group", "social", "module:chat", "module:guild" } },
	{ "more", "SETTINGS_GROUP_MORE", {} },
}

-- The pages in the sidebar's order, by subject: fn(page, group) for each.
local KNOWN = {}
for _, group in ipairs(GROUPS) do KNOWN[group[1]] = true end
function EachPage(fn)
	for _, group in ipairs(GROUPS) do
		local rank, pages = {}, {}
		for index, key in ipairs(group[3]) do rank[key] = index end
		for index, page in ipairs(ns.SETTINGS_PAGES) do
			if (KNOWN[page.group] and page.group or "more") == group[1] then pages[#pages + 1] = { page = page, rank = rank[page.key] or 100 + index } end
		end
		table.sort(pages, function(a, b) return a.rank < b.rank end)
		for _, each in ipairs(pages) do fn(each.page, group) end
	end
end

-- { key, name } and the subjects' captions ({ caption }).
local function NavEntries()
	local list, last = {}, nil
	local function Under(group)
		if last ~= group then list[#list + 1] = { caption = L[group[2]] } end
		last = group
	end
	EachPage(function(page, group)
		pageByKey[page.key] = page
		Under(group)
		list[#list + 1] = { key = page.key, name = ns.SettingsPageTitle(page), muted = page.part ~= nil }
	end)
	Under(GROUPS[#GROUPS])
	for _, system in ipairs(SYSTEM) do list[#list + 1] = { key = system[1], name = L[system[2]] } end
	return list
end

-- The page shown brought in view in the sidebar, another one beside it (opened by a tile, a search, a command).
local function NavInView()
	for _, button in ipairs(navButtons) do
		if button:IsShown() and button.key == lastPage then
			local shown = navBox:GetHeight()
			if button.top < navBox.offset then navBox:ScrollTo(button.top - NAV_ROW)
			elseif button.top + NAV_ROW > navBox.offset + shown then navBox:ScrollTo(button.top + 2 * NAV_ROW - shown) end
		end
	end
end

local function SelectNav(key)
	for _, button in ipairs(navButtons) do
		local on = button.key == key
		button.chosen:SetShown(on)
		button.bar:SetShown(on and not Skin.GameWindows())
		-- (a module turned off: muted; the game look: the game's sidebar, gold names, the chosen one white)
		local c = on and Skin.COLORS.gold or (button.muted and Skin.COLORS.muted or Skin.COLORS.soft)
		if Skin.GameWindows() then c = on and Skin.COLORS.text or (button.muted and Skin.COLORS.muted or Skin.COLORS.gold) end
		button.text:SetTextColor(c[1], c[2], c[3])
	end
	NavInView()
end

-- Each page's count of changed settings, quiet at the right of its name in the sidebar.
local function NavCounts()
	IndexChanges()
	for _, button in ipairs(navButtons) do
		local page = button:IsShown() and pageByKey[button.key]
		local count = page and ns.SettingsPageChanges(page) or 0
		button.count:SetText(count > 0 and tostring(count) or "")
		button.new:SetShown(page ~= nil and page ~= false and ns.NewSettings(page)[1] ~= nil)
	end
end

local function NavButton(index)
	local button = navButtons[index]
	if button then return button end
	button = CreateFrame("Button", nil, navCanvas)
	button:SetHeight(NAV_ROW)
	button.chosen = button:CreateTexture(nil, "BACKGROUND")
	button.chosen:SetAllPoints()
	Skin.ChosenTint(button.chosen)
	button.bar = button:CreateTexture(nil, "ARTWORK")
	button.bar:SetColorTexture(ns.Skin.RGB("gold", 1))
	button.bar:SetWidth(2)
	button.bar:SetPoint("TOPLEFT")
	button.bar:SetPoint("BOTTOMLEFT")
	button.hover = button:CreateTexture(nil, "BACKGROUND", nil, 1)
	button.hover:SetAllPoints()
	Skin.HoverTint(button.hover)
	button.hover:Hide()
	-- (its page's icon before its name)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(NAV_ICON, NAV_ICON)
	button.icon:SetPoint("LEFT", button, "LEFT", 10, 0)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.text = Skin.Text(button, Skin.GameWindows() and "GameFontNormal" or "GameTooltipText", "soft")
	button.text:SetPoint("LEFT", button, "LEFT", 12 + NAV_ICON + 6, 0)
	button.text:SetPoint("RIGHT", button, "RIGHT", -28, 0)
	button.count = Skin.Text(button, "GameTooltipTextSmall", "muted")
	button.count:SetPoint("RIGHT", button, "RIGHT", -8, 0)
	button.count:SetJustifyH("RIGHT")
	-- (a new setting there, not seen yet: a gold point)
	button.new = button:CreateTexture(nil, "OVERLAY")
	button.new:SetSize(5, 5)
	button.new:SetColorTexture(Skin.RGB("gold", 1))
	button.new:SetPoint("LEFT", button, "LEFT", 3, 0)
	button.new:Hide()
	if button.text.SetWordWrap then button.text:SetWordWrap(false) end
	button:SetScript("OnEnter", function(self) self.hover:Show() end)
	button:SetScript("OnLeave", function(self) self.hover:Hide() end)
	button:SetScript("OnClick", function(self)
		Skin.Play("click")
		if search:GetText() ~= "" then search:SetText("") end
		search:ClearFocus()
		ShowView(self.key)
	end)
	navButtons[index] = button
	return button
end

-- The sidebar, made again when the pages changed (a module's page added).
local navCount
function BuildNav()
	local entries = NavEntries()
	if navCount == #entries then return end
	navCount = #entries
	local y, used = 0, 0
	for _, caption in ipairs(navCaptions) do
		caption:Hide()
		if caption.ground then caption.ground:Hide() end
	end
	local captions = 0
	for _, entry in ipairs(entries) do
		if entry.caption then
			captions = captions + 1
			local caption = navCaptions[captions]
			if not caption then
				caption = Skin.Caps(navCanvas, "", "muted")
				navCaptions[captions] = caption
				-- (the game look: the game's sidebar group header, its ground and its white words, as written)
				if Skin.GameWindows() then
					caption:SetFontObject("GameFontHighlight")
					caption:SetTextColor(Skin.RGB("text"))
					caption.ground = navCanvas:CreateTexture(nil, "BACKGROUND")
					if not Skin.GameAtlas(caption.ground, "Options_CategoryHeader_1") then caption.ground = nil end
				end
			end
			caption:SetText(Skin.GameWindows() and entry.caption or U.Upper(entry.caption))
			if caption.ground then
				caption.ground:ClearAllPoints()
				caption.ground:SetPoint("LEFT", caption, "LEFT", -12, 0)
				caption.ground:SetPoint("RIGHT", navCanvas, "RIGHT", 0, 0)
				caption.ground:SetHeight(22)
			end
			caption:ClearAllPoints()
			caption:SetPoint("TOPLEFT", navCanvas, "TOPLEFT", 12, -(y + (captions > 1 and 14 or 2)))
			caption:Show()
			if caption.ground then caption.ground:Show() end
			y = y + (captions > 1 and 14 or 2) + 18
		else
			used = used + 1
			local button = NavButton(used)
			button.key, button.muted, button.top = entry.key, entry.muted, y
			button.text:SetText(entry.name)
			local icon = ns.SettingsPageIcon(entry.key)
			button.icon:SetTexture(icon or ICONS .. "INV_Misc_QuestionMark")
			-- (a module turned off: its icon faded, as its name)
			button.icon:SetDesaturated(entry.muted and true or false)
			button.icon:SetAlpha(entry.muted and 0.5 or 1)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", navCanvas, "TOPLEFT", 0, -y)
			button:SetPoint("RIGHT", navCanvas, "RIGHT", 0, 0)
			button:Show()
			y = y + NAV_ROW + 1
		end
	end
	for index = used + 1, #navButtons do navButtons[index]:Hide() end
	navBox:Hold(navCanvas)
	navBox:SetTotal(y + 8, navBox:GetHeight())
	-- (the sidebar made to its names: the window laid out again if they need more room)
	local need = 0
	for index = 1, used do need = math.max(need, math.ceil(U.Measure(navButtons[index].text, "GetStringWidth", 0))) end
	if need ~= navNeed then
		navNeed = need
		if window and window.Adapt then window.Adapt() end
	end
	SelectNav(lastPage)
end

-- The view drawn again in place (its rows' heights may change: a value, the size of the words).
function Relayout()
	local view = views[current]
	if not view then return end
	local offset = contentBox.offset
	contentBox:SetTotal(view:Layout(contentBox:GetWidth()), contentBox:GetHeight())
	contentBox:ScrollTo(view.fixed and 0 or offset)
end

-- A page shown (its key; row: one of its rows, scrolled to and lit).
function ShowView(key, row)
	local view = views[key] or MakeView(key)
	if not view then
		key = "home"
		view = views.home or MakeView("home")
	end
	if key ~= "results" then lastPage = key end
	current = key
	-- (a row under the fold, found by a search: the fold opened for it)
	if row and row.advanced and view.page and not ns.SettingsPageUnfolded(view.page) then unfoldedNow[view.page.key] = true end
	-- (a page with a live preview: its column)
	FitContent()
	contentBox:Hold(view.canvas)
	contentBox:SetTotal(view:Layout(contentBox:GetWidth()), contentBox:GetHeight())
	view:Refresh()
	if key ~= "results" then SelectNav(key) end
	NavCounts()
	if row and view.FrameOf then
		local frame = view:FrameOf(row)
		if frame and frame.top then
			contentBox:ScrollTo(frame.top - 30)
			Flash(frame)
		end
	end
end

local function OnSearch(input)
	local query = (input:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if query == "" then
		if current == "results" then ShowView(lastPage) end
		return
	end
	local view = views.results or MakeView("results")
	view:Fill(query)
	ShowView("results")
end

-- Everything placed for the window's size: the sidebar takes a quarter of it (least and most bounded), the page the rest.
-- (longer words of the pages, a long language or large words: the sidebar takes the room they need, up to two fifths)
local function SideWidth(width)
	local side = Skin.Within(math.floor(width * 0.2386 + 0.5), 200, 260)
	return math.min(math.floor(width * 0.4), math.max(side, (navNeed or 0) + 40 + NAV_ICON + 6 + Skin.SCROLL_WIDTH + 4))
end

-- The page's room: the whole width, or (a page with a live preview, wide enough) the preview's column at its right.
function FitContent()
	if not geometry then return end
	local full = geometry.width - geometry.left - geometry.margin - Skin.SCROLL_WIDTH - 6
	local page = current and pageByKey[current]
	local pane = page and page.preview and full - PANE_WIDTH - 24 >= PANE_LEAST_PAGE or false
	local width = pane and full - PANE_WIDTH - 24 or math.min(full, PAGE_MOST)
	contentBox:SetSize(width, geometry.height - geometry.top - geometry.margin)
	previewPane:SetShown(pane)
	if pane then
		previewPane:ClearAllPoints()
		previewPane:SetPoint("TOPLEFT", window, "TOPLEFT", geometry.left + width + Skin.SCROLL_WIDTH + 6 + 18, -geometry.top)
		previewPane:SetWidth(PANE_WIDTH)
	end
end

local function Arrange(width, height)
	local margin = Skin.Margin() + 8
	local top = margin + 46 + math.floor(30 * math.max(0, Skin.TextScale() - 1.3)) -- (very large words: a taller heading)
	-- (the game look: the heading in the game's title bar, the search and the page just under its edge; the
	-- version and the "?" on the page title's line, at its right)
	if Skin.GameWindows() then top = 10 end
	local side = SideWidth(width)
	search:ClearAllPoints()
	search:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -top)
	search:SetWidth(side)
	navBox:ClearAllPoints()
	navBox:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -(top + 26 + 12))
	navBox:SetSize(side - Skin.SCROLL_WIDTH - 4, height - top - 38 - margin)
	navBox:SetTotal(nil, navBox:GetHeight())
	NavInView()
	window.rule:ClearAllPoints()
	window.rule:SetPoint("TOPLEFT", window, "TOPLEFT", margin + side + 14, -top)
	window.rule:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", margin + side + 14, margin)
	local left = margin + side + 30
	contentBox:ClearAllPoints()
	contentBox:SetPoint("TOPLEFT", window, "TOPLEFT", left, -top)
	geometry = { left = left, top = top, width = width, height = height, margin = margin }
	FitContent()
	-- (the page shown, drawn again for its new width)
	Relayout()
end

local target, targetRow -- the page asked for, and its row

local function Build(self)
	window = self
	-- (a page of words read at length: nearly solid, whatever the opacity chosen for the label)
	local look = Skin.Get(window)
	if look then look.minOpacity = SOLID end
	local margin = window.margin
	window.version = Skin.Text(window, "GameTooltipTextSmall", "muted")
	if Skin.GameWindows() and window.help then
		-- (the game look: the "?" in the window's top corner, the version on its line)
		window.version:SetPoint("RIGHT", window.help, "LEFT", -6, 0)
	else
		window.version:SetPoint("TOPRIGHT", window, "TOPRIGHT", -margin - 44, -margin) -- (left of the help's "?")
	end
	window.version:SetText(U.AddonMeta("Wanderer", "Version") or "")
	window.rule = Skin.Rule(window, true, 0.12)
	-- (the game look: no gold line between the sidebar and the page, as in the game's settings)
	if Skin.GameWindows() then window.rule:SetAlpha(0) end
	search = Skin.CreateInput(window, nil, 40, {
		hint = L.SETTINGS_SEARCH,
		onChange = function(input) OnSearch(input) end,
		onEnter = function(input)
			local results = views.results
			if current == "results" and results and results.results[1] then
				results.Go(results.results[1])
			else
				input:ClearFocus()
			end
		end,
		onEscape = function(input)
			if (input:GetText() or "") ~= "" then input:SetText("") else input:ClearFocus() end
		end,
	})
	search:SetHeight(26)
	navBox = Skin.Scroller(window, { step = WHEEL })
	navCanvas = navBox.canvas
	contentBox = Skin.Scroller(window, { step = WHEEL })
	-- (the live preview's column: a card the preview draws in, as tall as it needs)
	previewPane = Skin.Panel(window)
	previewPane:SetHeight(1)
	previewPane:Hide()
	window:HookScript("OnShow", function()
		BuildNav()
		ShowView(target or lastPage, targetRow)
		target, targetRow = nil, nil
		if ns.WatchPreview then ns.WatchPreview(true) end
	end)
	window:HookScript("OnHide", function()
		if ns.WatchPreview then ns.WatchPreview(false) end
		for key, page in pairs(newsRead) do
			ns.NewSettingsSeen(page)
			newsRead[key] = nil
		end
		if (search:GetText() or "") ~= "" then search:SetText("") end
		search:ClearFocus()
		-- (the settings made: a change waiting for a reload offers it; the welcome open asks at its own end)
		if not ns.WelcomeShown() then ns.OfferReload(false) end
	end)
end

local function Create()
	Skin = ns.Skin
	window = Skin.Window({ name = "WandererSettings", title = L.SETTINGS, kicker = L.ADDON_TITLE, help = L.SETTINGS_HELP,
		point = { "CENTER", UIParent, "CENTER", 0, 20 }, save = "settingsPos", key = "settings",
		width = WIDTH, height = HEIGHT, minWidth = 640, minHeight = 440, maxWidth = 1500, maxHeight = 1000,
		Build = Build, Layout = function(self, width, height) window = self Arrange(width, height) end })
end

-- A setting's row and its page's key, by its variable (a shortcut to it is not it); nil: none, or not offered now.
function ns.SettingRow(variable)
	for _, page in ipairs(ns.SETTINGS_PAGES) do
		for _, row in ipairs(page.rows) do
			if row.variable == variable and not row.shortcut and not (row.hidden and row.hidden()) then return row, page.key end
		end
	end
end

-- The switches a window shows, ticked from its cog (Skin.Header): list = { page, variable, ... }. Then every setting.
function ns.QuickSettings(owner, list, title)
	local rows = {}
	for index = 2, #list do
		local row = ns.SettingRow(list[index])
		if row and row.kind == "check" then rows[#rows + 1] = row end
	end
	local function All() ns.OpenOptions(list[1]) end
	if not rows[1] or U.Menu(owner, function(_, root)
		root:CreateTitle(title ~= "" and title or L.SETTINGS)
		for _, row in ipairs(rows) do
			-- (what it needs and lacks said on its line: the controller's menu leaves out what cannot be chosen)
			local needs = ns.SettingsRowNeeds(row)
			root:CreateCheckbox(needs and (row.label .. " (" .. needs .. ")") or row.label, function() return row.get() and true or false end, function()
				if not ns.SettingsRowUsable(row) then return end
				row.set(not row.get())
				ns.RefreshOptions()
			end):SetEnabled(ns.SettingsRowUsable(row))
		end
		root:CreateButton(L.WELCOME_OPTIONS, All)
	end, true) == false then All() end
end

-- Opens the settings (on a page: its key, else the last one shown; "page#VARIABLE": at that setting, lit a moment).
function ns.OpenOptions(key)
	if not (ns.db and ns.SETTINGS_PAGES[1]) then return end
	local variable, row = type(key) == "string" and key:match("#(.+)$")
	if variable then
		key = key:match("^[^#]+")
		row = ns.SettingRow(variable)
	end
	-- (a part of a module: on its module's page, at its heading when no setting is named)
	local part = type(key) == "string" and ns.ModuleOf(key:match("^module:(.+)$") or "")
	if part and part.within then
		key = "module:" .. part.within
		for _, page in ipairs(ns.SETTINGS_PAGES) do
			if page.key == key and not row then row = page.parts and page.parts[part.key] end
		end
	end
	if not window then Create() end
	if window:IsShown() then
		ShowView(key or lastPage, row)
		-- (asked from another window, a cog: in front of it)
		Skin.Front(window)
	else
		target, targetRow = key, row
		window:Show()
	end
end

-- The crest's right click, as the game's minimap buttons: the settings opened, or closed when open.
function ns.ToggleOptions()
	if window and window:IsShown() then return window:Hide() end
	ns.OpenOptions()
end

function ns.SettingsWindowShown() return window ~= nil and window:IsShown() end

function ns.CloseSettingsWindow()
	if window and window:IsShown() then window:Hide() end
end

-- The values read again (a profile chosen, a change made elsewhere), the page laid out again.
function ns.RefreshSettingsWindow()
	if not (window and window:IsShown() and views[current]) then return end
	views[current]:Refresh()
	Relayout()
	NavCounts()
end

-- The sidebar made again (its pages changed).
function ns.RefreshSettingsNav()
	if window then BuildNav() end
end

-- The window beside which the label's preview stands (Preview.lua): shown on the label's pages.
function ns.SettingsPreviewHost()
	local page = window and window:IsShown() and current and pageByKey[current]
	return page and page.preview and window or nil
end

-- The column of the window the preview stands in, nil when it has none now (it stands beside the window then).
function ns.SettingsPreviewPane()
	return previewPane and previewPane:IsShown() and previewPane or nil
end

-- Which preview stands beside it: "label" (the label's pages) or "unitframes".
function ns.SettingsPreviewKind()
	local page = window and window:IsShown() and current and pageByKey[current]
	-- (page.preview: true for the label's, else the kind's name)
	return page and (type(page.preview) == "string" and page.preview or "label") or nil
end

-- (tests) the view shown and its frame of a row.
function ns.SettingsView() return current, views[current] end
