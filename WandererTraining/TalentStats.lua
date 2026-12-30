local _, ns = ...
local L = ns.L

-- Your characteristics beside the game's talent window: each one as the game gives it, and under a talent of the tree
-- what that talent would make of them (its next rank; Shift: every rank). The talent's words at each rank come from the
-- game (TalentEffects.lua); the numbers that move and the words around them say which characteristic changes, by how
-- much and whether always or only in some case (a form, a weapon, after a blow, for a few seconds: told, never added).
-- What follows from a main characteristic (attack power, armor, health, mana...) comes from the family's classic rules
-- (Wanderer's StatsDerived); what they do not know is not shown. Nothing is read or calculated in a fight.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local Settings = ns.Settings

local MANA = 0
local CAT_FORM = 1
local SCHOOLS = { 2, 3, 4, 5, 6, 7 } -- (holy to arcane: the spells' own critical strike and power)
local SCHOOL_WORDS = { "STRING_SCHOOL_HOLY", "STRING_SCHOOL_FIRE", "STRING_SCHOOL_NATURE", "STRING_SCHOOL_FROST",
	"STRING_SCHOOL_SHADOW", "STRING_SCHOOL_ARCANE" }
local VALUE_WIDTH = 58

-- The characteristics shown, in this order: { key, words, kind ("points": a percent of chance; "rate": per second) }.
local STATS = {
	{ "str", "STATS_L_STR" }, { "agi", "STATS_L_AGI" }, { "sta", "STATS_L_STA" }, { "int", "STATS_L_INT" }, { "spi", "STATS_L_SPI" },
	{ "health", "STATS_L_HEALTH" }, { "mana", "STATS_L_MANA" }, { "regen", "STATS_L_REGEN", "rate" }, { "armor", "STATS_L_ARMOR" },
	{ "ap", "STATS_L_AP" }, { "rap", "STATS_L_RAP" }, { "crit", "STATS_L_CRIT", "points" }, { "rangedCrit", "STATS_L_RCRIT", "points" },
	{ "spellCrit", "STATS_L_SCRIT", "points" }, { "hit", "STATS_L_HIT", "points" }, { "spellHit", "STATS_L_SHIT", "points" },
	{ "dodge", "STATS_L_DODGE", "points" }, { "parry", "STATS_L_PARRY", "points" }, { "block", "STATS_L_BLOCK", "points" },
	{ "spellPower", "STATS_L_POWER" }, { "healing", "STATS_L_HEALING" },
}
local KIND, WORDS = {}, {}
for _, stat in ipairs(STATS) do KIND[stat[1]], WORDS[stat[1]] = stat[3], stat[2] end
local MAIN = { str = true, agi = true, sta = true, int = true, spi = true }

-- The talent's words naming a characteristic (L.STATS_W_*), the more precise first.
local FAMILIES = { { "health", "STATS_W_HEALTH" }, { "mana", "STATS_W_MANA" }, { "ap", "STATS_W_AP" }, { "armor", "STATS_W_ARMOR" },
	{ "crit", "STATS_W_CRIT" }, { "hit", "STATS_W_HIT" }, { "dodge", "STATS_W_DODGE" }, { "block", "STATS_W_BLOCK" }, { "parry", "STATS_W_PARRY" },
	{ "str", "STATS_W_STR" }, { "agi", "STATS_W_AGI" }, { "sta", "STATS_W_STA" },
	{ "int", "STATS_W_INT" }, { "spi", "STATS_W_SPI" } }
-- The cases a bonus holds only in (L.STATS_C_*: the words; L.STATS_COND_*: what is said).
local CASES = { { "FORM" }, { "TWOHAND" }, { "WEAPON" }, { "PET" }, { "AFTER" }, { "WHILE" } }

local sheet, view, button
local frame -- the game's talent window
local hovered
local last = {} -- the characteristics as last read (kept for a fight)

local function InFight() return InCombatLockdown and InCombatLockdown() end
local function On()
	local settings = Settings()
	return settings ~= nil and settings.talentsStats ~= false
end
local function Has(lower, key) return ns.WordsHave(lower, key) end
local function Number(value) return tonumber(Clean(value)) end

-- A function of the game called when this client has it (nil otherwise: the characteristic is left out).
local function Call(name, ...)
	local fn = rawget(_G, name)
	if type(fn) ~= "function" then return nil end
	return Safe(fn, ...)
end

-- Reading ---------------------------------------------------------------------------------------------------------

-- Your characteristics now, as the game gives them: key -> value; armorBase and form beside them. Nil in a fight.
function ns.StatsNow()
	if InFight() then return nil end
	local now = {}
	local function Put(key, value, positive)
		value = Number(value)
		if value and (not positive or value > 0) then now[key] = value end
	end
	for index, key in ipairs({ "str", "agi", "sta", "int", "spi" }) do Put(key, (select(2, Call("UnitStat", "player", index)))) end
	Put("health", Call("UnitHealthMax", "player"), true)
	Put("mana", Call("UnitPowerMax", "player", MANA), true)
	local armorBase, armor = Call("UnitArmor", "player")
	Put("armor", armor)
	now.armorBase = Number(armorBase)
	local function Power(name)
		local base, plus, minus = Call(name, "player")
		if not Number(base) then return nil end
		return Number(base) + (Number(plus) or 0) + (Number(minus) or 0)
	end
	Put("ap", Power("UnitAttackPower"))
	Put("rap", Power("UnitRangedAttackPower"), true)
	Put("crit", Call("GetCritChance"))
	if now.rap then Put("rangedCrit", Call("GetRangedCritChance")) end
	Put("hit", Call("GetHitModifier"))
	Put("dodge", Call("GetDodgeChance"))
	Put("parry", Call("GetParryChance"), true)
	Put("block", Call("GetBlockChance"), true)
	if now.mana then
		local crit, power
		for _, school in ipairs(SCHOOLS) do
			local value = Number(Call("GetSpellCritChance", school))
			if value then crit = math.min(crit or value, value) end
			value = Number(Call("GetSpellBonusDamage", school))
			if value then power = math.max(power or value, value) end
		end
		Put("spellCrit", crit)
		Put("spellPower", power, true)
		Put("healing", Call("GetSpellBonusHealing"), true)
		Put("spellHit", Call("GetSpellHitModifier"))
		Put("regen", (Call("GetManaRegen")), true)
	end
	now.cat = Number(Call("GetShapeshiftFormID")) == CAT_FORM
	return now
end

-- A talent's words read -----------------------------------------------------------------------------------------------

-- Where a number stands: the words since the number or the sentence before it, up to the next one, and its sentence.
local function Around(lower, numbers, index)
	local number = numbers[index]
	local start, finish = 1, #lower
	for at = number.from - 1, 1, -1 do
		local char = lower:sub(at, at + 1)
		if char == ". " or lower:sub(at, at) == "\n" then start = at + 1 break end
	end
	local after = lower:find("%.%s", number.to + 1) or lower:find("\n", number.to + 1, true)
	if after then finish = after end
	local previous = numbers[index - 1]
	local nextOne = numbers[index + 1]
	local before = lower:sub(math.max(start, previous and previous.to + 1 or 1), number.from - 1)
	local following = lower:sub(number.to + 1, math.min(finish, nextOne and nextOne.from - 1 or finish))
	return before, following, lower:sub(start, finish)
end

local function Case(sentence)
	for _, case in ipairs(CASES) do
		if Has(sentence, "STATS_C_" .. case[1]) then return case[1] end
	end
	-- (for a few seconds: a number of seconds in its sentence)
	local seconds = (L.UNIT_SEC or "sec"):lower()
	if sentence:find("%d+[%.,]?%d*%s?" .. seconds:gsub("%p", "%%%0")) then return "TIME" end
	return nil
end

local function NamesSpell(text, spells)
	for _, name in ipairs(spells) do
		if text:find(name, 1, true) then return true end
	end
	return false
end

local function NamesSchool(text)
	for _, key in ipairs(SCHOOL_WORDS) do
		local word = rawget(_G, key)
		if type(word) == "string" and #word > 2 and text:find(word:lower(), 1, true) then return true end
	end
	return false
end

-- What a number that moves is about: { keys, percent, from, to, down, case }, or nil (not a characteristic of yours).
local function Classify(lower, numbers, move, spells)
	local index
	for at, number in ipairs(numbers) do
		if number.from == move.at then index = at end
	end
	if not index then return nil end
	local before, following, sentence = Around(lower, numbers, index)
	-- (a number of seconds: how long a bonus lasts, never a figure of its own)
	local seconds = (L.UNIT_SEC or "sec"):lower()
	if following:sub(1, #seconds + 1):find(seconds, 1, true) then return false end
	-- (a spell of yours named, a target's or an ability's figure: the calculator's Effects, not a characteristic)
	if NamesSpell(before, spells) or NamesSpell(following, spells) or Has(before, "STATS_W_TARGET") then return nil end
	local family, near
	for _, piece in ipairs({ before, following }) do
		for _, entry in ipairs(FAMILIES) do
			if Has(piece, entry[2]) then family, near = entry[1], piece break end
		end
		if family then break end
	end
	if not family then return nil end
	local percent = move.unit == "%"
	local keys
	local spell, ranged, melee = Has(near, "STATS_W_SPELL"), Has(near, "STATS_W_RANGED"), Has(near, "STATS_W_MELEE")
	if family == "crit" then
		if spell then
			-- (one school of spells: a figure of those spells, the calculator's Effects)
			if NamesSchool(sentence) then return nil end
			keys = { "spellCrit" }
		elseif ranged and not melee then keys = { "rangedCrit" }
		elseif melee and not ranged then keys = { "crit" }
		else keys = { "crit", "rangedCrit" } end
	elseif family == "hit" then
		keys = { spell and "spellHit" or "hit" }
	elseif family == "ap" then
		keys = { ranged and not melee and "rap" or "ap" }
	elseif family == "armor" then
		keys = { Has(near, "STATS_W_ITEMS") and "armorItems" or "armor" }
	else
		keys = { family }
	end
	-- (a chance is always a percent: another figure there is not one we can tell)
	if KIND[keys[1]] == "points" and not percent then return nil end
	return { keys = keys, percent = percent, from = move.from, to = move.to, down = Has(before, "STATS_W_DOWN") or Has(following, "STATS_W_DOWN_AFTER"), case = Case(sentence) }
end

-- How much a characteristic moves for that number (nil: unknown on this character).
local function Delta(key, found, now)
	local sign = found.down and -1 or 1
	if KIND[key] == "points" then
		if now[key] == nil then return nil end
		return sign * (found.to - found.from)
	end
	local value = now[key]
	if key == "armorItems" then
		-- (the armor of what you wear: the base without what agility gives)
		if not (now.armorBase and now.agi) then return nil end
		value = math.max(0, now.armorBase - 2 * now.agi)
	end
	if value == nil then return nil end
	if not found.percent then return sign * (found.to - found.from) end
	local before = 1 + sign * found.from / 100
	if before <= 0 then return nil end
	return value * (1 + sign * found.to / 100) / before - value
end

-- A talent from a rank to a higher one against your characteristics now: { deltas (key -> how much), cases
-- ({ key, value, percent, case }), spells (it changes spells too), partial (some left out for the level), none }.
-- Nil in a fight or when the game says nothing of the talent yet.
function ns.TalentStats(node, fromRank, toRank, now)
	if InFight() or not (node and now) or toRank <= fromRank then return nil end
	local change = ns.TalentChange(node, fromRank, toRank)
	if not change then return nil end
	local lower = change.words:lower()
	local numbers = ns.TextNumbers(change.words)
	local spells = {}
	for _, spell in ipairs(ns.SpellsTouched(node)) do spells[#spells + 1] = (spell.name or ""):lower() end
	local result = { deltas = {}, cases = {}, spells = false, partial = false }
	local main, known = {}, false
	local function Add(key, value)
		if key == "armorItems" then key = "armor" end
		result.deltas[key] = (result.deltas[key] or 0) + value
	end
	for _, move in ipairs(change.moves) do
		local found = Classify(lower, numbers, move, spells)
		if found then known = true end
		-- (false: a duration, said with its bonus)
		if found == nil then
			result.spells = true
		elseif found and found.case then
			local sign = found.down and -1 or 1
			result.cases[#result.cases + 1] = { key = found.keys[1] == "armorItems" and "armor" or found.keys[1], value = sign * (found.to - found.from),
				percent = found.percent, case = found.case }
		elseif found then
			for _, key in ipairs(found.keys) do
				local delta = Delta(key, found, now)
				if delta and delta ~= 0 then
					Add(key, delta)
					if MAIN[key] then main[key] = (main[key] or 0) + delta end
				end
			end
		end
	end
	-- What follows from the main characteristics, by the classic rules (only what you have).
	if next(main) then
		local derived, partial = W.StatsDerived(ns.class, now, main, { level = Number(Safe(UnitLevel, "player")) or 0, cat = now.cat, mana = now.mana ~= nil })
		for key, value in pairs(derived or {}) do
			if now[key] ~= nil then Add(key, value) end
		end
		result.partial = partial and true or false
	end
	-- (none: no characteristic named at all; one named but not given by this client says nothing)
	result.none = not known
	return result
end

-- Drawing ---------------------------------------------------------------------------------------------------------

local function Figure(key, value, signed)
	local text
	if KIND[key] == "points" then text = signed and string.format("%.2f", value) or string.format("%.2f %%", value)
	elseif KIND[key] == "rate" then text = string.format("%.1f", value)
	-- (whole points as the game shows them; a change under one point keeps its tenth)
	elseif math.abs(value) >= 0.95 or math.abs(value - math.floor(value + 0.5)) < 0.05 then text = tostring(math.floor(value + 0.5))
	else text = string.format("%.1f", value) end
	if signed and value > 0 then text = "+" .. text end
	return text
end

local function Row(index)
	local row = view.rows[index]
	if row then return row end
	row = {}
	row.label = Skin.Text(view.content, "GameFontHighlightSmall", "text")
	row.label:SetJustifyH("LEFT")
	row.label:SetJustifyV("MIDDLE")
	row.now = Skin.Text(view.content, "GameFontHighlightSmall", "text")
	row.now:SetJustifyH("RIGHT")
	row.change = Skin.Text(view.content, "GameFontHighlightSmall", "good")
	row.change:SetJustifyH("LEFT")
	row.change:SetJustifyV("MIDDLE")
	view.rows[index] = row
	return row
end

-- The talent under the mouse: its next rank (Shift: every rank), against your characteristics as last read.
local function Hovered()
	if not hovered then return nil end
	local ranks, most = hovered.ranks or 0, hovered.most or 1
	local name = ns.TalentSpell(hovered) or "?"
	if ranks >= most then return { title = L.STATS_TALENT_MAX:format(name) } end
	local to = (IsShiftKeyDown and IsShiftKeyDown()) and most or ranks + 1
	local title = to == most and to > ranks + 1 and L.STATS_TALENT_ALL:format(name, most) or L.STATS_TALENT_NEXT:format(name, to, most)
	return { title = title, effect = ns.TalentStats(hovered, ranks, to, last) }
end

local function Draw()
	if not (sheet and sheet:IsShown() and view) then return end
	local fight = InFight()
	local about = not fight and Hovered() or nil
	local effect = about and about.effect
	local deltas = effect and effect.deltas or {}
	-- What the talent is, or what to do.
	if fight then view.focus:SetText(Skin.Colorize(L.STATS_FIGHT, "warn"))
	elseif about then view.focus:SetText(Skin.Colorize(about.title, "gold"))
	else view.focus:SetText(L.STATS_HINT) end
	view.withTitle:SetShown(next(deltas) ~= nil)
	local shown = 0
	for _, stat in ipairs(STATS) do
		local key = stat[1]
		local value = last[key]
		if value ~= nil then
			shown = shown + 1
			local row = Row(shown)
			row.label:SetText(L[WORDS[key]])
			row.now:SetText(Figure(key, value))
			local delta = deltas[key]
			if delta and math.abs(delta) >= 0.005 then
				row.change:SetText(Skin.Colorize(L.STATS_AFTER:format(Figure(key, value + delta), Figure(key, delta, true)), delta > 0 and "good" or "bad"))
				row.label:SetTextColor(Skin.COLORS.gold[1], Skin.COLORS.gold[2], Skin.COLORS.gold[3])
			else
				row.change:SetText("")
				row.label:SetTextColor(Skin.COLORS.text[1], Skin.COLORS.text[2], Skin.COLORS.text[3])
			end
			row.label:Show()
			row.now:Show()
			row.change:Show()
		end
	end
	for index = shown + 1, #view.rows do
		local row = view.rows[index]
		row.label:Hide()
		row.now:Hide()
		row.change:Hide()
	end
	view.shown = shown
	-- Under the list: the cases, the spells, what was left out.
	local notes = {}
	if shown == 0 then notes[#notes + 1] = L.STATS_NOTHING end
	if effect then
		if #effect.cases > 0 then
			notes[#notes + 1] = Skin.Colorize(L.STATS_CASES, "gold")
			for _, case in ipairs(effect.cases) do
				local value = (case.value > 0 and "+" or "") .. Figure("x", case.value) .. ((case.percent or KIND[case.key] == "points") and " %" or "")
				notes[#notes + 1] = L.STATS_CASE_LINE:format(L[WORDS[case.key]] or "?", value, L["STATS_COND_" .. case.case] or "")
			end
		end
		if effect.none then notes[#notes + 1] = L.STATS_ONLY_SPELLS
		elseif effect.spells then notes[#notes + 1] = L.STATS_ALSO_SPELLS end
		if effect.partial then notes[#notes + 1] = Skin.Colorize(L.STATS_PARTIAL, "muted") end
	elseif about and not about.effect and hovered and (hovered.ranks or 0) < (hovered.most or 1) then
		notes[#notes + 1] = L.STATS_NOT_YET
	end
	view.notes:SetText(table.concat(notes, "\n"))
	sheet.Adapt()
end

-- Read again (out of a fight) and drawn.
local function Refresh()
	local now = ns.StatsNow()
	if now then last = now end
	Draw()
end

function ns.StatsHover(node)
	hovered = node
	if sheet and sheet:IsShown() then Draw() end
end

-- The sheet -----------------------------------------------------------------------------------------------------------

-- Beside the game's window, on the other side from the calculator, else beyond it.
local function Place(self)
	local owner = _G.PlayerSpellsFrame
	if not owner then return end
	self.owner = owner
	local calc = _G.WandererTrainingTalentPanel
	local open = calc and calc:IsShown()
	local width, gap = self:GetWidth(), 6
	if open and calc.side ~= "left" then
		self.side = Skin.Beside(self, calc, width, gap, nil, { still = true, holder = owner })
	else
		self.side = Skin.Beside(self, owner, width, gap, nil, { still = true })
		if open and self.side == "left" then
			self:ClearAllPoints()
			self:SetPoint("TOPRIGHT", calc, "TOPLEFT", -gap, 0)
			self:SetPoint("BOTTOMRIGHT", calc, "BOTTOMLEFT", -gap, 0)
		elseif self.side ~= "center" then
			ns.LevelWithTalents(self)
		end
	end
	if self.grip then self.grip:Corner(self:Corner()) end
	return self.side
end

local function MakeSheet()
	sheet = Skin.Window({ name = "WandererTrainingTalentStats", kind = "sheet", parent = _G.PlayerSpellsFrame, title = L.STATS_TITLE,
		settings = "module:training#TRAINING_TALENTSSTATS", help = L.STATS_HELP, sounds = false, gap = 6,
		key = "talentStats", still = "height", width = 360, height = 600, minWidth = 320, maxWidth = 520,
		onClose = function(self)
			ns.KeepSetting("talentsStatsOpen", false)
			self:Hide()
		end,
		Place = Place,
		Resized = function(self)
			self:SetScale(1)
			self.super.Resized(self)
		end,
		Refresh = function() Refresh() end,
		Build = function(self)
			local margin = self.margin
			view = { rows = {} }
			view.focus = Skin.Text(self, "GameFontHighlight", "text")
			view.focus:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -self.bodyTop)
			view.focus:SetJustifyH("LEFT")
			view.focus:SetJustifyV("TOP")
			view.nowTitle = Skin.Caps(self, L.STATS_NOW)
			view.nowTitle:SetJustifyH("RIGHT")
			view.withTitle = Skin.Caps(self, L.STATS_WITH)
			view.withTitle:SetJustifyH("LEFT")
			view.honesty = Skin.Text(self, "GameTooltipTextSmall", "muted")
			view.honesty:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin)
			view.honesty:SetJustifyH("LEFT")
			view.honesty:SetText(L.STATS_SOURCE)
			view.scroll = Skin.Scroller(self)
			view.content = view.scroll.canvas
			view.notes = Skin.Text(view.content, "GameFontHighlightSmall", "text")
			view.notes:SetJustifyH("LEFT")
			view.notes:SetJustifyV("TOP")
			view.notes:SetSpacing(3)
			-- (Shift over a talent: every rank; your gear or a form changed: read again)
			for _, event in ipairs({ "MODIFIER_STATE_CHANGED", "UNIT_STATS", "UNIT_MAXHEALTH", "UNIT_MAXPOWER", "PLAYER_EQUIPMENT_CHANGED",
				"UPDATE_SHAPESHIFT_FORM", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
				pcall(self.RegisterEvent, self, event)
			end
			-- (a piece put on tells several at once: read once)
			local refreshSoon = U.Debounce(0.2, function() if self:IsShown() then Refresh() end end)
			self:SetScript("OnEvent", function(_, event, unit)
				if not self:IsShown() then return end
				if event == "MODIFIER_STATE_CHANGED" then return hovered and Draw() end
				-- (the gear's event names a slot, not a unit)
				if event:find("^UNIT_") and unit ~= "player" then return end
				refreshSoon()
			end)
		end,
		Layout = function(self, width)
			if not view then return end
			local margin = self.margin
			local inner = width - margin * 2
			local row = math.floor(18 * math.max(1, Skin.TextScale()) + 0.5)
			local changeWidth = math.max(100, math.min(160, math.floor(inner * 0.34)))
			local labelWidth = inner - changeWidth - VALUE_WIDTH - 8
			view.focus:SetWidth(inner)
			local focusHeight = math.max(14, U.Measure(view.focus, "GetStringHeight", 14))
			view.focus:SetHeight(focusHeight)
			local top = self.bodyTop + focusHeight + 10
			view.nowTitle:ClearAllPoints()
			view.nowTitle:SetPoint("TOPRIGHT", self, "TOPLEFT", margin + labelWidth + VALUE_WIDTH, -top)
			view.nowTitle:SetWidth(VALUE_WIDTH + labelWidth)
			view.withTitle:ClearAllPoints()
			view.withTitle:SetPoint("TOPLEFT", self, "TOPLEFT", margin + labelWidth + VALUE_WIDTH + 8, -top)
			view.withTitle:SetWidth(changeWidth)
			view.honesty:SetWidth(inner)
			local honestyHeight = math.max(12, U.Measure(view.honesty, "GetStringHeight", 12))
			view.honesty:SetHeight(honestyHeight)
			view.scroll:ClearAllPoints()
			view.scroll:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -(top + math.max(row, math.ceil(U.Measure(view.withTitle, "GetStringHeight", 12)) + 4)))
			view.scroll:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin + honestyHeight + 8)
			-- (a long name on two lines rather than cut: its row grows)
			local y = 0
			for index, line in ipairs(view.rows) do
				line.label:ClearAllPoints()
				line.label:SetPoint("TOPLEFT", view.content, "TOPLEFT", 0, -y)
				line.label:SetWidth(labelWidth)
				line.label:SetHeight(0)
				line.change:SetWidth(changeWidth)
				line.change:SetHeight(0)
				local tall = math.max(row, math.ceil(math.max(U.Measure(line.label, "GetStringHeight", row),
					U.Measure(line.change, "GetStringHeight", row))) + 4)
				line.label:SetHeight(tall)
				line.now:ClearAllPoints()
				line.now:SetPoint("TOPLEFT", view.content, "TOPLEFT", labelWidth, -y)
				line.now:SetSize(VALUE_WIDTH, tall)
				line.change:ClearAllPoints()
				line.change:SetPoint("TOPLEFT", view.content, "TOPLEFT", labelWidth + VALUE_WIDTH + 8, -y)
				line.change:SetSize(changeWidth, tall)
				if index <= (view.shown or 0) then y = y + tall end
			end
			local listHeight = y
			view.notes:ClearAllPoints()
			view.notes:SetPoint("TOPLEFT", view.content, "TOPLEFT", 0, -(listHeight + 10))
			view.notes:SetWidth(inner)
			local notesHeight = (view.notes:GetText() or "") ~= "" and math.max(12, U.Measure(view.notes, "GetStringHeight", 12)) or 1
			view.notes:SetHeight(notesHeight)
			view.scroll:SetTotal(listHeight + 10 + notesHeight)
		end })
	sheet:HookScript("OnShow", function(self) self:SetScale(1) end)
end

local function OpenSheet()
	if not sheet then return end
	ns.KeepSetting("talentsStatsOpen", true)
	if sheet:IsShown() then return Skin.Front(sheet) end
	sheet:Open()
end

local refreshStats
function ns.RefreshStats() if refreshStats then refreshStats() end end

-- Attached with the calculator (TalentPanel.lua), once the game's talent window exists.
function ns.AttachStats(talents)
	if button or not talents then return end
	frame = talents
	MakeSheet()
	button = Skin.GameButton(frame, nil, L.STATS_BUTTON, OpenSheet, L.STATS_BUTTON_DESC)
	if frame.wandererCalc then
		button:SetPoint("RIGHT", frame.wandererCalc, "LEFT", -6, 0)
	else
		button:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -20)
	end
	button:SetFrameLevel(frame.wandererCalc and frame.wandererCalc:GetFrameLevel() or frame:GetFrameLevel() + 1)
	local function Shown()
		button:SetShown(On())
		local settings = Settings()
		if On() and settings.talentsStatsOpen then OpenSheet() else sheet:Hide() end
	end
	frame:HookScript("OnShow", Shown)
	refreshStats = function() if frame:IsShown() then Shown() end end
	frame:HookScript("OnHide", function()
		hovered = nil
		sheet:Hide()
	end)
	-- (the calculator opened or closed: this sheet goes beside it, or back against the game's window)
	local calc = _G.WandererTrainingTalentPanel
	if calc then
		local function Again() if sheet:IsShown() then Place(sheet) end end
		calc:HookScript("OnShow", Again)
		calc:HookScript("OnHide", Again)
	end
	if frame:IsShown() then Shown() end
end
