local _, ns = ...
local L = ns.L

-- Combat numbers, the font. The game draws the floating numbers itself: the ones over your target from the global
-- DAMAGE_TEXT_FONT (read once, when the world is loaded: the choice shows after a return to the character
-- selection, not a /reload), the "text on you" from the font object CombatTextFont (live). Nothing is touched
-- before this character chooses a font. The motion (size, height, spread) is Image.lua's section of the same
-- page. /wanderer ctext dump writes what the game answers an addon about these numbers.

local U = ns.Util
local Safe, IsSecret = U.Safe, U.IsSecret

local function Chosen()
	local mine = ns.root and ns.root.mine and ns.root.mine[ns.CharacterKey()]
	local key = type(mine) == "table" and type(mine.ctext) == "table" and mine.ctext.font
	return type(key) == "string" and key or ""
end

-- File of a font of the kit's list, nil for "the game's own".
local function PathOf(key)
	for _, font in ipairs(ns.FONTS) do
		if font.key == key then return font.path end
	end
end

local originalWorld, originalText, loadedWorld
local ourText -- (the file this one put in CombatTextFont, nil when none)
local ours -- (the font this file put in DAMAGE_TEXT_FONT: any other value there is another addon's)
local settled = false -- (the world is loaded: the font it read stays)

-- Whether the world numbers' font is not the one the game read at loading (waits for the next login).
function ns.CombatFontPending()
	return loadedWorld ~= nil and (PathOf(Chosen()) or originalWorld) ~= loadedWorld
end

-- The choice put in place (at loading, at the login again: ElvUI sets the same font later, and after a choice).
function ns.ApplyCombatFont()
	if not (ns.root and ns.db) then return end
	local path = ns.db and ns.db.enabled and PathOf(Chosen()) or nil
	if _G.DAMAGE_TEXT_FONT ~= ours then originalWorld = _G.DAMAGE_TEXT_FONT or false end
	if path then
		_G.DAMAGE_TEXT_FONT, ours = path, path
	elseif ours then
		_G.DAMAGE_TEXT_FONT, ours = originalWorld or nil, nil
	end
	if not settled then loadedWorld = _G.DAMAGE_TEXT_FONT or false end
	local object = _G.CombatTextFont
	if type(object) == "table" and object.GetFont and object.SetFont then
		-- (a font the object holds that is not the one this file put there is another addon's: taken as the original)
		if not (ourText and Safe(object.GetFont, object) == ourText) then
			originalText = { Safe(object.GetFont, object) }
			ourText = nil
		end
		if path then
			Safe(object.SetFont, object, path, originalText[2], originalText[3])
			ourText = path
		elseif ourText then
			if originalText[1] then Safe(object.SetFont, object, originalText[1], originalText[2], originalText[3]) end
			ourText = nil
		end
	end
end

-- One font chosen ("" : the game's own).
function ns.SetCombatFont(key)
	local mine = ns.Mine()
	mine.ctext = type(mine.ctext) == "table" and mine.ctext or {}
	mine.ctext.font = key ~= "" and PathOf(key) and key or nil
	ns.ApplyCombatFont()
	if ns.CombatFontPending() then ns.Print(L.CTEXT_RELOG) end
end

function ns.CombatFontChoices()
	local list = { { "", L.FONT_DEFAULT } }
	for _, font in ipairs(ns.FONTS) do
		if font.path then list[#list + 1] = { font.key, L["FONT_" .. font.key:upper()] } end
	end
	return list
end

-- Whether ElvUI draws the combat numbers in its own font (it sets the same global, before and after us).
local function ElvUIFont()
	local E = type(_G.ElvUI) == "table" and _G.ElvUI[1]
	local general = type(E) == "table" and type(E.private) == "table" and E.private.general
	return type(general) == "table" and general.replaceCombatFont == true
end

-- The page's rows: the font, then its preview.
function ns.CombatFontRows(Row)
	Row({ kind = "dropdown", label = L.CTEXT_FONT, desc = L.CTEXT_FONT_DESC, choices = ns.CombatFontChoices,
		get = Chosen, set = ns.SetCombatFont,
		original = function() return Chosen() ~= "" and L.FONT_DEFAULT or nil end,
		revert = function() ns.SetCombatFont("") end })
	Row({ kind = "block", build = function(canvas)
		local card = ns.Skin.Panel(canvas)
		card.sample = card:CreateFontString(nil, "OVERLAY")
		card.sample:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
		card.sample:SetTextColor(1, 0.82, 0.25)
		card.note = ns.Skin.ScreenText(card, "GameTooltipTextSmall", "soft")
		card.note:SetJustifyH("LEFT")
		card.note:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 14, 10)
		function card:Layout(width)
			self.note:SetWidth(math.max(80, width - 28))
			return 84
		end
		function card:Refresh()
			local file = PathOf(Chosen()) or _G.DAMAGE_TEXT_FONT or (originalText and originalText[1]) or "Fonts\\FRIZQT__.TTF"
			if not Safe(self.sample.SetFont, self.sample, file, 26, "OUTLINE") then
				Safe(self.sample.SetFont, self.sample, "Fonts\\FRIZQT__.TTF", 26, "OUTLINE")
			end
			self.sample:SetText("1 234   -567   +89")
			local note = ns.CombatFontPending() and L.CTEXT_RELOG or ""
			if ElvUIFont() then note = (note ~= "" and note .. " " or "") .. L.CTEXT_ELVUI end
			self.note:SetText(note)
			self.note:SetShown(note ~= "")
		end
		return card
	end })
end

-- Diagnostic (/wanderer ctext dump, dispatched in Core.lua) ----------------------------------------------------------------------------
-- What the game answers an addon about the floating numbers, written into the account's saved data
-- (WandererDB.ctextDump, replaced each time; read after a /reload): the settings and fonts now, then for 40
-- seconds each COMBAT_TEXT_UPDATE and each UNIT_COMBAT of you or your target with what the formatting functions
-- do with the amount. A hidden value is said "<secret>". Read only; every call guarded.

local DUMP_FOR, MAX_LINES = 40, 400

local function Word(value)
	if IsSecret(value) then return "<secret>" end
	if value == nil then return "nil" end
	if type(value) == "number" then return (("%.3f"):format(value):gsub("%.?0+$", "")) end
	if type(value) == "table" then return "<table>" end
	return tostring(value)
end

local function Joined(...)
	local out = {}
	for index = 1, select("#", ...) do out[#out + 1] = Word((select(index, ...))) end
	return table.concat(out, ", ")
end

local function Call(fn, ...)
	if type(fn) ~= "function" then return "missing" end
	local ok, a = pcall(fn, ...)
	if not ok then return "error: " .. tostring(a):sub(1, 80) end
	return "ok " .. type(a) .. " " .. Word(a)
end

local CVARS = { "enableFloatingCombatText", "classicStyleWorldText", "floatingCombatTextFloatMode_v2", "floatingCombatTextCombatDamage_v2",
	"floatingCombatTextCombatHealing_v2", "WorldTextMinSize", "WorldTextScale_v2", "WorldTextGravity_v2", "WorldTextStartPosRandomness_v2",
	"floatingCombatTextCombatDamageDirectionalScale_v2", "floatingCombatTextCombatDamageDirectionalOffset_v2", "WorldTextScreenY_v2",
	"WorldTextCritScreenY_v2" }

local function Facts(lines)
	local function Line(text) lines[#lines + 1] = text end
	local info = C_CVar and C_CVar.GetCVarInfo or _G.GetCVarInfo
	for _, name in ipairs(CVARS) do
		Line(("cvar %s: value=%s info=%s"):format(name, Word(Safe(C_CVar and C_CVar.GetCVar or _G.GetCVar, name)), Joined(Safe(info, name))))
	end
	local object = _G.CombatTextFont
	Line("DAMAGE_TEXT_FONT=" .. Word(_G.DAMAGE_TEXT_FONT) .. " original=" .. Word(originalWorld) .. " loaded=" .. Word(loadedWorld)
		.. " chosen=" .. Word(Chosen()))
	Line("CombatTextFont=" .. (type(object) == "table" and Joined(Safe(object.GetFont, object)) or "missing")
		.. " original=" .. (originalText and Joined(unpack(originalText)) or "nil"))
	Line("elvui=" .. Word(type(_G.ElvUI) == "table") .. " replaceCombatFont=" .. Word(ElvUIFont()))
	local text = _G.C_CombatText
	Line("C_CombatText=" .. type(text) .. " GetCurrentEventInfo=" .. type(text and text.GetCurrentEventInfo)
		.. " global=" .. type(_G.GetCurrentCombatTextEventInfo) .. " SetActiveUnit=" .. type(text and text.SetActiveUnit))
	Line("apis: AbbreviateNumbers=" .. type(_G.AbbreviateNumbers) .. " BreakUpLargeNumbers=" .. type(_G.BreakUpLargeNumbers)
		.. " TruncateWhenZero=" .. type(_G.C_StringUtil and _G.C_StringUtil.TruncateWhenZero)
		.. " RoundToNearestString=" .. type(_G.C_StringUtil and _G.C_StringUtil.RoundToNearestString))
end

-- What the formatting functions do with an amount (a hidden one in a fight).
local function Amount(amount, fontString)
	return ("abbreviate=%s | breakup=%s | truncateZero=%s | setText=%s | setFormatted=%s"):format(
		Call(_G.AbbreviateNumbers, amount), Call(_G.BreakUpLargeNumbers, amount),
		Call(_G.C_StringUtil and _G.C_StringUtil.TruncateWhenZero, amount),
		Call(fontString.SetText, fontString, amount), Call(fontString.SetFormattedText, fontString, "%s", amount))
end

function ns.DumpCombatText()
	if not ns.root then return false end
	local lines = {}
	ns.root.ctextDump = lines
	local function Line(text)
		if #lines < MAX_LINES then lines[#lines + 1] = text end
	end
	Facts(lines)
	local holder = CreateFrame("Frame")
	local fontString = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	holder:RegisterEvent("COMBAT_TEXT_UPDATE")
	holder:RegisterUnitEvent("UNIT_COMBAT", "player", "target")
	holder:SetScript("OnEvent", function(_, event, ...)
		local ok, problem = pcall(function(...)
			local started = lines.started
			local at = ("%.1f"):format(GetTime() - (started or 0))
			if event == "COMBAT_TEXT_UPDATE" then
				local kind = ...
				local text = _G.C_CombatText
				Line(("[%s] COMBAT_TEXT_UPDATE %s: info=%s | global=%s"):format(at, Word(kind),
					Joined(Safe(text and text.GetCurrentEventInfo)), Joined(Safe(_G.GetCurrentCombatTextEventInfo))))
			else
				local unit, kind, flag, amount, school = ...
				if unit == "player" or unit == "target" then
					Line(("[%s] UNIT_COMBAT %s %s flag=%s school=%s amount=%s (%s) %s"):format(at, Word(unit), Word(kind), Word(flag),
						Word(school), Word(amount), IsSecret(amount) and "secret" or type(amount), Amount(amount, fontString)))
				end
			end
		end, ...)
		if not ok then Line("error: " .. tostring(problem)) end
	end)
	lines.started = GetTime()
	C_Timer.After(DUMP_FOR, function()
		holder:UnregisterAllEvents()
		holder:SetScript("OnEvent", nil)
		lines.started = nil
		ns.Print(L.CTEXT_DUMP_DONE)
	end)
	ns.Print(L.CTEXT_DUMP_START:format(DUMP_FOR))
	return true
end

-- Events ---------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= "Wanderer" then return end
		-- (the saved choice read: the font, before the game loads its world)
		Safe(ns.ApplyCombatFont)
	elseif event == "PLAYER_ENTERING_WORLD" then
		Safe(ns.ApplyCombatFont)
		settled = true
	else
		-- (ElvUI sets the same font at its own login: ours after it)
		Safe(ns.ApplyCombatFont)
		C_Timer.After(0, function() Safe(ns.ApplyCombatFont) end)
	end
end)
