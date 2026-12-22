local _, ns = ...
local L = ns.L

-- The level card: at each new level, a card in the manner of the role-playing games tells what the level brought.
-- At its head the character's portrait in its ring, the new level in large numerals, its name and class; then what
-- grew (each characteristic from its old value to the new one, the health, the mana, the talent points, as the game
-- says them); then the parts the extensions add (Wanderer Training: what waits at your trainer, the talent your plan
-- takes); at its foot the time the past level took, in played time.
-- Never in a fight: it waits for the end of it, and levels gained meanwhile are one card. It never takes the
-- controller, never plays a sound of its own (the game's fanfare is enough) and paints nothing over the world: a
-- breath to come, a breath to go. Left alone, it goes after a while; once the mouse or the controller has been in it, it stays until
-- closed (its cross, a right click, Escape). Dragged, it keeps its place. Option world.levelCard, on by default.
-- The played time: asked once at arrival, the game's answer kept out of the chat (only that one), then counted here.

local U = ns.Util

local WIDTH = 380
local DOWN = 210 -- its first place, from the top of the screen: under the notices' (Place.lua, toastTop)
local PORTRAIT = 64
local NUMERAL = 40
local ICON = 30
local ROW = 18
local SHOW_DELAY = 1.5 -- (the game's numbers settled after the level)
local STAY = 25 -- seconds on screen when never looked at
local GO = 1.2 -- its fade when it goes by itself
local ASK_DELAY = 4
local ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"
local STATS = { -- the game's own names (UnitStat's order)
	{ "ITEM_MOD_STRENGTH_SHORT", "SPELL_STAT1_NAME" }, { "ITEM_MOD_AGILITY_SHORT", "SPELL_STAT2_NAME" },
	{ "ITEM_MOD_STAMINA_SHORT", "SPELL_STAT3_NAME" }, { "ITEM_MOD_INTELLECT_SHORT", "SPELL_STAT4_NAME" },
	{ "ITEM_MOD_SPIRIT_SHORT", "SPELL_STAT5_NAME" },
}

local providers = {}
local window
local told -- what the card tells: { level, from, stats, health, power, powerName, talents, spent, parts, preview }
local last -- the last level told on this character (this session)
local waiting -- levels gained, not told yet (the same shape)
local before = {} -- the characteristics as they were before the level (their base: no buff, no item)
local played -- { level, seconds (on that level), at (GetTime then) }
local deafened -- the chat frames kept from hearing our question's answer
local rows, parts = {}, {}

local function Settings() return ns.db and ns.db.enabled and ns.db.world and ns.db.world.levelCard ~= false end
function ns.LevelCardOn() return Settings() and true or false end

-- fn(level, from) -> { title, text, icons = { { icon, spell | link | item, tip } }, buttons = { { text, onClick } } }
-- or nil: a part of the card, under what grew; key: one part of that kind (a new provider takes its place).
function ns.LevelCardPart(fn, key) U.Provide(providers, fn, key) end

local function StatName(index)
	for _, key in ipairs(STATS[index]) do
		if type(_G[key]) == "string" and _G[key] ~= "" then return _G[key] end
	end
	return "?"
end

-- The base of each characteristic now (nil: the game said nothing).
local function Bases()
	local bases = {}
	for index = 1, #STATS do
		local ok, base = pcall(UnitStat, "player", index)
		bases[index] = ok and U.Clean(base) or nil
	end
	return bases
end

local function Seen() before = Bases() end

-- Played time --------------------------------------------------------------------------------------------------------

local function Hear()
	for _, frame in ipairs(deafened or {}) do pcall(frame.RegisterEvent, frame, "TIME_PLAYED_MSG") end
	deafened = nil
	local chattynator = _G.Chattynator
	if chattynator and chattynator.API and chattynator.API.FilterTimePlayed then pcall(chattynator.API.FilterTimePlayed, false) end
end

-- The game asked for the played time, its answer heard here only (the chat frames that would print it deafened to
-- it the moment of this question, usually under a second; a /played typed in that moment would go unprinted).
local function AskPlayed()
	if deafened or not _G.RequestTimePlayed then return end
	deafened = {}
	for index = 1, (tonumber(NUM_CHAT_WINDOWS) or 10) do
		local frame = _G["ChatFrame" .. index]
		if frame and frame.IsEventRegistered and U.Safe(frame.IsEventRegistered, frame, "TIME_PLAYED_MSG") then
			frame:UnregisterEvent("TIME_PLAYED_MSG")
			deafened[#deafened + 1] = frame
		end
	end
	local chattynator = _G.Chattynator
	if chattynator and chattynator.API and chattynator.API.FilterTimePlayed then pcall(chattynator.API.FilterTimePlayed, true) end
	if not pcall(_G.RequestTimePlayed) then return Hear() end
	-- (no answer: the chat hears again anyway)
	C_Timer.After(10, function() if deafened then Hear() end end)
end

local function Played(_, thisLevel)
	thisLevel = tonumber(thisLevel)
	if thisLevel then played = { level = UnitLevel("player"), seconds = thisLevel, at = GetTime() } end
	-- (after this answer has gone round every frame)
	if deafened then C_Timer.After(0, Hear) end
end

-- "1 h 05 min", "12 min".
function ns.LevelCardDuration(seconds)
	local minutes = math.max(1, math.floor((tonumber(seconds) or 0) / 60 + 0.5))
	if minutes < 60 then return L.LEVEL_CARD_MINUTES:format(minutes) end
	return L.LEVEL_CARD_HOURS:format(math.floor(minutes / 60), minutes % 60)
end

-- The card ---------------------------------------------------------------------------------------------------------

local function Close() if window then window:Hide() end end

local function Row(index)
	if rows[index] then return rows[index] end
	local Skin = ns.Skin
	local row = {}
	row.name = Skin.Text(window, "GameTooltipText", "text")
	row.old = Skin.Text(window, "GameTooltipText", "muted")
	row.old:SetJustifyH("RIGHT")
	row.arrow = window:CreateTexture(nil, "ARTWORK")
	row.arrow:SetTexture(ARROW)
	row.arrow:SetSize(10, 10)
	row.arrow:SetVertexColor(Skin.RGB("muted"))
	row.new = Skin.Text(window, "GameTooltipText", "gold")
	row.new:SetJustifyH("RIGHT")
	row.gain = Skin.Text(window, "GameTooltipText", "good")
	row.gain:SetJustifyH("RIGHT")
	rows[index] = row
	return row
end

-- A part's pieces (pooled: a card again reuses them).
local function Part(index)
	if parts[index] then return parts[index] end
	local Skin = ns.Skin
	local part = { icons = {}, buttons = {} }
	part.rule = window:CreateTexture(nil, "ARTWORK")
	part.title = Skin.Caps(window, "", "kicker")
	part.more = Skin.Text(window, "GameTooltipHeaderText", "muted")
	part.text = Skin.Text(window, "GameTooltipText", "text")
	if part.text.SetMaxLines then part.text:SetMaxLines(3) end
	parts[index] = part
	return part
end

local function PartIcon(part, index)
	if part.icons[index] then return part.icons[index] end
	local Skin = ns.Skin
	local icon = Skin.Icon(window, ICON)
	icon:EnableMouse(true)
	icon:SetScript("OnEnter", function(self)
		local what = self.what or {}
		Skin.ShowGameTip(self, what.spell and { spell = what.spell } or what.link or what.item, "ANCHOR_BOTTOM", what.tip)
	end)
	icon:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	part.icons[index] = icon
	return icon
end

local function PartButton(part, index)
	if part.buttons[index] then return part.buttons[index] end
	local button = ns.Skin.SmallButton(window, "", function(self) if self.run then self.run() end end)
	part.buttons[index] = button
	return button
end

local function HideFrom(list, first)
	for index = first, #list do
		local piece = list[index]
		for _, region in pairs(piece) do
			if type(region) == "table" and region.Hide then region:Hide() end
		end
		for _, icon in ipairs(piece.icons or {}) do icon:Hide() end
		for _, button in ipairs(piece.buttons or {}) do button:Hide() end
	end
end

local function Text(value) return not U.IsSecret(value) and type(value) == "string" and value or nil end

-- What the extensions add for this level (one failing: left out; a piece of the wrong kind too, never the card).
local function Parts(level, from)
	local found = {}
	for _, provider in ipairs(providers) do
		local ok, given = pcall(provider.fn, level, from)
		if ok and type(given) == "table" then
			local part = { title = Text(given.title), text = Text(given.text), icons = {}, buttons = {} }
			for _, icon in ipairs(type(given.icons) == "table" and given.icons or {}) do
				if type(icon) == "table" then part.icons[#part.icons + 1] = icon end
			end
			for _, button in ipairs(type(given.buttons) == "table" and given.buttons or {}) do
				if type(button) == "table" and Text(button.text) and type(button.onClick) == "function" then part.buttons[#part.buttons + 1] = button end
			end
			if (part.text and part.text ~= "") or part.icons[1] then found[#found + 1] = part end
		end
	end
	return found
end

-- A golden rule fading out on both sides from the middle, a small gem at its heart (one per place: index).
local function Ornament(self, index, y, inner)
	local Skin = ns.Skin
	self.ornaments = self.ornaments or {}
	local ornament = self.ornaments[index]
	if not ornament then
		ornament = { left = self:CreateTexture(nil, "ARTWORK"), right = self:CreateTexture(nil, "ARTWORK"),
			gem = self:CreateTexture(nil, "OVERLAY") }
		ornament.gem:SetSize(5, 5)
		ornament.gem:SetColorTexture(Skin.RGB("gold", 0.8))
		if ornament.gem.SetRotation then ornament.gem:SetRotation(math.pi / 4) end
		Skin.FadingRule(ornament.left, 0.55, true)
		Skin.FadingRule(ornament.right, 0.55)
		self.ornaments[index] = ornament
	end
	local half, center = math.floor(inner * 0.42), self:GetWidth() / 2
	ornament.left:ClearAllPoints()
	ornament.left:SetPoint("TOPRIGHT", self, "TOPLEFT", center - 6, -y)
	ornament.left:SetSize(half, 1)
	ornament.right:ClearAllPoints()
	ornament.right:SetPoint("TOPLEFT", self, "TOPLEFT", center + 6, -y)
	ornament.right:SetSize(half, 1)
	ornament.gem:ClearAllPoints()
	ornament.gem:SetPoint("CENTER", self, "TOPLEFT", center, -y)
	for _, piece in pairs(ornament) do piece:Show() end
end

local function NoOrnament(self, index)
	for _, piece in pairs(self.ornaments and self.ornaments[index] or {}) do piece:Hide() end
end

local function Layout(self)
	local Skin = ns.Skin
	if not told then return end
	local width = WIDTH
	self:SetWidth(width)
	local margin = Skin.Margin() + 10
	local inner = width - margin * 2
	local y = margin + 2
	-- The kicker, in the middle.
	self.kicker:SetText(U.Upper(told.preview and L.LEVEL_CARD_PREVIEW or L.LEVEL_CARD_KICKER))
	self.kicker:ClearAllPoints()
	self.kicker:SetPoint("TOP", self, "TOP", 0, -y)
	y = y + U.Measure(self.kicker, "GetStringHeight", 10) + 10
	-- The medallion: the portrait in its ring, the level, the name and class.
	ns.SetPortrait(self.portrait, "player", "label")
	self.levelWord:SetText(U.Upper(type(LEVEL) == "string" and LEVEL or L.LEVEL_CARD_LEVEL))
	self.numeral:SetText(told.level)
	local name = U.Clean(U.Safe(UnitName, "player")) or ""
	local className, class = U.Safe(UnitClass, "player")
	className = U.Clean(className)
	self.who:SetText(U.ClassName(name, U.Clean(class)) .. (type(className) == "string" and ("  \194\183  " .. className) or ""))
	if told.from and told.level - told.from > 1 then
		self.more:SetText(L.LEVEL_CARD_LEVELS:format(told.level - told.from))
		self.more:Show()
	else
		self.more:Hide()
	end
	local right = math.max(U.Measure(self.numeral, "GetStringWidth", 40), U.Measure(self.who, "GetStringWidth", 80),
		U.Measure(self.levelWord, "GetStringWidth", 40), self.more:IsShown() and U.Measure(self.more, "GetStringWidth", 40) or 0)
	local group = PORTRAIT + 16 + math.min(right, inner - PORTRAIT - 16)
	local left = math.floor((width - group) / 2)
	self.portrait:ClearAllPoints()
	self.portrait:SetPoint("TOPLEFT", self, "TOPLEFT", left, -y)
	self.levelWord:ClearAllPoints()
	self.levelWord:SetPoint("TOPLEFT", self.portrait, "TOPRIGHT", 16, 2)
	self.numeral:ClearAllPoints()
	self.numeral:SetPoint("TOPLEFT", self.levelWord, "BOTTOMLEFT", -2, 0)
	self.who:ClearAllPoints()
	self.who:SetPoint("TOPLEFT", self.numeral, "BOTTOMLEFT", 2, -2)
	self.who:SetWidth(width - margin - left - PORTRAIT - 16)
	self.more:ClearAllPoints()
	self.more:SetPoint("TOPLEFT", self.who, "BOTTOMLEFT", 0, -2)
	local words = U.Measure(self.levelWord, "GetStringHeight", 10) + U.Measure(self.numeral, "GetStringHeight", NUMERAL)
		+ U.Measure(self.who, "GetStringHeight", 12) + 2 + (self.more:IsShown() and U.Measure(self.more, "GetStringHeight", 10) + 2 or 0)
	y = y + math.max(PORTRAIT, words) + 14
	Ornament(self, 1, y, inner)
	y = y + 12
	-- What grew: each characteristic, old to new, then what the game gives as gains.
	self.statsTitle:SetText(U.Upper(L.LEVEL_CARD_GROWTH))
	self.statsTitle:ClearAllPoints()
	self.statsTitle:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -y)
	y = y + U.Measure(self.statsTitle, "GetStringHeight", 10) + 6
	local lines = {}
	for index, stat in ipairs(told.stats or {}) do
		if stat.gain and stat.gain > 0 then lines[#lines + 1] = { name = StatName(index), old = stat.old, new = stat.new, gain = stat.gain } end
	end
	if (told.health or 0) > 0 then lines[#lines + 1] = { name = type(_G.HEALTH) == "string" and _G.HEALTH or L.LEVEL_CARD_HEALTH, gain = told.health } end
	if (told.power or 0) > 0 and told.powerName then lines[#lines + 1] = { name = told.powerName, gain = told.power } end
	if (told.talents or 0) > 0 then lines[#lines + 1] = { name = L.LEVEL_CARD_TALENTS, gain = told.talents } end
	if not lines[1] then lines[1] = { name = L.LEVEL_CARD_NOTHING } end
	local gainX, newX, oldX = width - margin, width - margin - 44, width - margin - 44 - 40 - 18
	for index, line in ipairs(lines) do
		local row = Row(index)
		row.name:SetText(line.name)
		row.name:ClearAllPoints()
		row.name:SetPoint("TOPLEFT", self, "TOPLEFT", margin + 6, -y)
		row.name:SetWidth(oldX - 40 - margin - 6)
		row.name:Show()
		local both = line.old ~= nil and line.new ~= nil
		row.old:SetText(both and line.old or "")
		row.old:ClearAllPoints()
		row.old:SetPoint("TOPRIGHT", self, "TOPLEFT", oldX, -y)
		row.old:SetShown(both)
		row.arrow:ClearAllPoints()
		row.arrow:SetPoint("LEFT", row.old, "RIGHT", 5, 0) -- (on the figures' middle, whatever the size of the words)
		row.arrow:SetShown(both)
		row.new:SetText(both and line.new or "")
		row.new:ClearAllPoints()
		row.new:SetPoint("TOPRIGHT", self, "TOPLEFT", newX, -y)
		row.new:SetShown(both)
		row.gain:SetText(line.gain and ("+" .. line.gain) or "")
		row.gain:ClearAllPoints()
		row.gain:SetPoint("TOPRIGHT", self, "TOPLEFT", gainX, -y)
		row.gain:SetShown(line.gain ~= nil)
		y = y + math.max(ROW, U.Measure(row.name, "GetStringHeight", 12) + 4)
	end
	HideFrom(rows, #lines + 1)
	-- The extensions' parts.
	local found = told.parts or {}
	for index, data in ipairs(found) do
		local part = Part(index)
		y = y + 8
		part.rule:ClearAllPoints()
		part.rule:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -y)
		part.rule:SetSize(inner, 1)
		Skin.FadingRule(part.rule, 0.3)
		part.rule:Show()
		y = y + 10
		part.title:SetText(U.Upper(data.title or ""))
		part.title:ClearAllPoints()
		part.title:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -y)
		part.title:SetShown(data.title ~= nil)
		if data.title then y = y + U.Measure(part.title, "GetStringHeight", 10) + 6 end
		-- (its icons on one line, as many as the width holds; more than that: the last square says how many more)
		local all = data.icons or {}
		local room = math.max(1, math.floor((width - margin - (margin + 6) + 6) / (ICON + 6)))
		local fits = #all <= room and #all or room - 1
		local shown, x = 0, margin + 6
		for iconIndex, what in ipairs(all) do
			if iconIndex > fits then break end
			local icon = PartIcon(part, iconIndex)
			icon.what = what
			icon.texture:SetTexture(what.icon or 134400)
			icon:ClearAllPoints()
			icon:SetPoint("TOPLEFT", self, "TOPLEFT", x, -y)
			icon:Show()
			x, shown = x + ICON + 6, iconIndex
		end
		for iconIndex = shown + 1, #part.icons do part.icons[iconIndex]:Hide() end
		part.more:SetShown(#all > fits)
		if #all > fits then
			part.more:SetText("+" .. (#all - fits))
			part.more:ClearAllPoints()
			part.more:SetPoint("CENTER", self, "TOPLEFT", x + ICON / 2, -(y + ICON / 2))
		end
		if #all > 0 then y = y + ICON + 8 end
		part.text:SetText(data.text or "")
		part.text:SetWidth(inner - 6)
		part.text:ClearAllPoints()
		part.text:SetPoint("TOPLEFT", self, "TOPLEFT", margin + 6, -y)
		part.text:SetShown(data.text ~= nil)
		if data.text then y = y + U.Measure(part.text, "GetStringHeight", 12) + 6 end
		-- (its buttons side by side, from the left)
		local bx, used = margin + 6, 0
		for buttonIndex, spec in ipairs(data.buttons or {}) do
			local button = PartButton(part, buttonIndex)
			button.run = spec.onClick
			button:SetLabel(spec.text)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", self, "TOPLEFT", bx, -(y + 2))
			button:Show()
			bx, used = bx + button:GetWidth() + 6, buttonIndex
		end
		for buttonIndex = used + 1, #part.buttons do part.buttons[buttonIndex]:Hide() end
		if used > 0 then y = y + 22 + 8 end
	end
	HideFrom(parts, #found + 1)
	-- The time the past level took.
	if told.spent then
		y = y + 6
		Ornament(self, 2, y, inner)
		y = y + 12
		self.time:SetText(told.level - (told.from or told.level - 1) > 1 and L.LEVEL_CARD_TIME_SEVERAL:format(ns.LevelCardDuration(told.spent))
			or L.LEVEL_CARD_TIME:format(told.level - 1, ns.LevelCardDuration(told.spent)))
		self.time:SetWidth(inner)
		self.time:ClearAllPoints()
		self.time:SetPoint("TOP", self, "TOP", 0, -y)
		self.time:Show()
		y = y + U.Measure(self.time, "GetStringHeight", 12) + 2
	else
		self.time:Hide()
		NoOrnament(self, 2)
	end
	self:SetHeight(y + margin)
end

local function Build(self)
	local Skin = ns.Skin
	window = self
	self.kicker = Skin.CreateKicker(self)
	self.kicker:SetJustifyH("CENTER")
	self.portrait = self:CreateTexture(nil, "ARTWORK")
	self.portrait:SetSize(PORTRAIT, PORTRAIT)
	local round = Skin.RoundMask(self, self.portrait)
	self.ring = self:CreateTexture(nil, "OVERLAY")
	self.ring:SetTexture(ns.PORTRAIT_RING)
	self.ring:SetPoint("TOPLEFT", self.portrait, "TOPLEFT", -3, 3)
	self.ring:SetPoint("BOTTOMRIGHT", self.portrait, "BOTTOMRIGHT", 3, -3)
	self.ring:SetVertexColor(unpack(ns.PORTRAIT_GOLD))
	self.ring:SetShown(round ~= false)
	self.levelWord = Skin.Caps(self, "", "kicker")
	self.numeral = Skin.CreateText(self, "GameFontNormalHuge", Skin.RGB("gold"))
	-- (the numerals of the old books: the game's own Morpheus, digits only, every language has them)
	local path = Skin.FontPath("morpheus")
	if path then pcall(self.numeral.SetFont, self.numeral, path, NUMERAL, "") end
	self.who = Skin.Text(self, "GameTooltipText", "text")
	if self.who.SetWordWrap then self.who:SetWordWrap(false) end
	self.more = Skin.Text(self, "GameTooltipTextSmall", "muted")
	self.statsTitle = Skin.Caps(self, "", "kicker")
	self.time = Skin.Text(self, "GameTooltipTextSmall", "muted")
	self.time:SetJustifyH("CENTER")
	-- A right click closes it; the mouse over it keeps it.
	self:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then Close() end end)
	self.padWaits, self.quiet = true, true
	self:HookScript("OnShow", function(frame)
		frame.shownFor, frame.kept, frame.going = 0, false, false
		frame:SetScript("OnUpdate", function(card, elapsed)
			if U.IsMouseOver(card) or ns.Skin.PadHolds(card) then card.kept = true end
			if card.kept then
				if card.going then card.going = false card:SetAlpha(1) end
				return card:SetScript("OnUpdate", nil)
			end
			card.shownFor = card.shownFor + elapsed
			if card.shownFor < STAY then return end
			card.going = true
			local alpha = 1 - (card.shownFor - STAY) / GO
			if alpha <= 0 then return card:Hide() end
			card:SetAlpha(alpha)
		end)
	end)
	self:HookScript("OnHide", function(frame) frame:SetScript("OnUpdate", nil) end)
end

local function CreateWindow()
	ns.Skin.Window({ name = "WandererLevelCard", point = { "TOP", UIParent, "TOP", 0, -DOWN }, save = "levelCard",
		head = false, sounds = false, Build = Build, Layout = Layout })
end

-- Shows what is told. Come by itself: once the fight is over; asked for (asked): at once, in a fight too (a plain
-- frame, nothing protected).
local function Show(asked)
	if not told then return end
	if not asked and InCombatLockdown() then return U.AfterFight("levelCard", Show) end
	if not window then CreateWindow() end
	window:Hide()
	window:Show()
	window.Adapt()
end

-- The card of the levels gained, the characteristics read now (their base: the gains, not the buffs).
local function Tell()
	local gained = waiting
	if not gained then return end
	if InCombatLockdown() then return U.AfterFight("levelCardTell", Tell) end
	waiting = nil
	local now = Bases()
	for index, stat in pairs(gained.stats) do
		-- (the game's own gain when it gave one, else what the base grew by since the last level)
		local base = now[index]
		local gain = stat.gain
		if gain == nil and base and stat.before then gain = base - stat.before end
		stat.gain = gain
		if base and gain then stat.new, stat.old = base, base - gain end
	end
	gained.parts = Parts(gained.level, gained.from)
	before = now
	told, last = gained, gained
	if Settings() then Show() end
end

local function LevelUp(level, health, power, talents, ...)
	level = tonumber(level)
	if not level then return end
	local now = GetTime()
	-- (the time on the level just left: the game's answer at arrival, counted on since)
	local spent = played and played.level == level - 1 and played.seconds + (now - played.at) or nil
	played = { level = level, seconds = 0, at = now }
	local deltas = { ... } -- strength, agility, stamina, intellect (and spirit, when the game gives it)
	local gained = waiting
	if not gained then
		gained = { from = level - 1, stats = {}, health = 0, power = 0, talents = 0, spent = 0 }
		for index = 1, #STATS do gained.stats[index] = { before = before[index] } end
	end
	gained.level = level
	gained.health = gained.health + (tonumber(health) or 0)
	gained.power = gained.power + (tonumber(power) or 0)
	gained.talents = gained.talents + (tonumber(talents) or 0)
	gained.spent = spent and gained.spent and gained.spent + spent or nil
	-- (the numbers after numNewPvpTalentSlots)
	for index = 1, #STATS do
		local delta = tonumber(deltas[index + 1])
		if delta then gained.stats[index].gain = (gained.stats[index].gain or 0) + delta end
	end
	local _, token = U.Safe(UnitPowerType, "player")
	token = U.Clean(token)
	gained.powerName = token and type(_G[token]) == "string" and _G[token] or nil
	waiting = gained
	C_Timer.After(SHOW_DELAY, Tell)
end

-- The last card again (/wanderer niveau); none yet on this character: a preview, its numbers made up.
function ns.ShowLevelCard(preview)
	told = not preview and last or nil
	if not told then
		local level = math.max(2, UnitLevel("player") or 1)
		local bases = Bases()
		local stats = {}
		for index = 1, #STATS do
			local gain = index == 3 and 2 or 1
			stats[index] = bases[index] and { new = bases[index], old = bases[index] - gain, gain = gain } or {}
		end
		local _, token = U.Safe(UnitPowerType, "player")
		token = U.Clean(token)
		told = { preview = true, level = level, from = level - 1, stats = stats, health = 18,
			power = token == "MANA" and 25 or 0, powerName = token and _G[token], talents = level >= 10 and 1 or 0,
			spent = 47 * 60 + 12, parts = Parts(level, level - 1) }
	end
	Show(true)
end

-- (tests) what the card tells, its window.
function ns.LevelCardTold() return told, window end

function ns.RefreshLevelCard()
	if window and not Settings() then window:Hide() end
end

function ns.InitLevelCard()
	-- (placed with the other pieces of the screen too, Place.lua: the same place as when it is dragged)
	ns.Placeable({ key = "levelCard", spot = "levelCard", label = function() return L.PLACING_LEVEL_CARD end,
		frame = function() return window end, size = { 420, 300 }, default = { "TOP", "TOP", 0, -DOWN },
		enabled = Settings })
	local events = CreateFrame("Frame")
	ns.levelCardEvents = events -- (tests: its events told to it alone)
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "TIME_PLAYED_MSG", "PLAYER_EQUIPMENT_CHANGED" }) do
		events:RegisterEvent(event)
	end
	events:SetScript("OnEvent", function(_, event, ...)
		if event == "PLAYER_LEVEL_UP" then
			if Settings() then LevelUp(...) end
		elseif event == "TIME_PLAYED_MSG" then
			Played(...)
		elseif event == "PLAYER_EQUIPMENT_CHANGED" then
			-- (an item changed between two levels: what it gives is not the level's; a level waiting keeps its start)
			if not waiting then Seen() end
		else
			local login, reload = ...
			if not (login or reload) then return end
			Seen()
			-- (at the last level, nothing to count; switched off, nothing asked)
			local top = GetMaxPlayerLevel and U.Clean(U.Safe(GetMaxPlayerLevel))
			if Settings() and not (top and (UnitLevel("player") or 0) >= top) then C_Timer.After(ASK_DELAY, AskPlayed) end
		end
	end)
end
