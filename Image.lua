local _, ns = ...
local L = ns.L

-- The "Picture" page: the game's own picture settings, hidden ones included, with four presets.
-- Nothing is written before you touch a setting or a preset. What you choose is this character's only
-- (ns.Mine().image) and is written through Core's holding of the game's settings (ns.HoldCVar): your value of
-- before is kept, given back at logout, with Wanderer off and to a character who did not choose, and your
-- choice is written again at the next login. Never written in a fight.

local GetCVar = (C_CVar and C_CVar.GetCVar) or GetCVar

local LEVELS_EFFECT = { "IMAGE_OFF", "IMAGE_LIGHT", "IMAGE_MEDIUM", "IMAGE_FULL" }
local LEVELS_DETAIL = { "IMAGE_LOW", "IMAGE_MEDIUM", "IMAGE_HIGH", "IMAGE_MAX" }
local PRESETS = { "IMAGE_LOW", "IMAGE_MEDIUM", "IMAGE_HIGH", "IMAGE_EXTRA" }
local LEVELS_SHADE = { "IMAGE_OFF", "IMAGE_LIGHT", "IMAGE_MEDIUM", "IMAGE_FULL", "IMAGE_MAX" }
local KEEPS_YOURS = 3 -- (from this preset up, never under your own value)

-- One setting: the game's name, then its words (IMAGE_<NAME> and IMAGE_<NAME>_DESC) and its control:
-- min/max/step a slider; levels (from 0) or choices a row of choices; else a switch. presets: low to extra.
local function Set(cvar, spec)
	spec = spec or {}
	spec.cvar, spec.words = cvar, spec.words or ("IMAGE_" .. cvar:upper())
	return spec
end

local function Bar(cvar, min, max, step, presets, format)
	return Set(cvar, { min = min, max = max, step = step, presets = presets, format = format or "%d" })
end

local function Levels(cvar, names, last, presets)
	local choices = {}
	for level = 0, last do choices[#choices + 1] = { tostring(level), names[level + 1] } end
	return Set(cvar, { choices = choices, presets = presets })
end

-- (under another switch: greyed while it is off)
local function Below(parent, spec)
	spec.under = parent
	return spec
end

-- The floating combat numbers (the game's own, hidden settings): words CTEXT_<NAME>, then the presets
-- (calm, classic, arc): the values each writes, a setting not named there is yours again.
local function Number(cvar, words, min, max, step, format)
	local spec = Bar(cvar, min, max, step, nil, format)
	spec.words = "CTEXT_" .. words
	return spec
end

local NUMBER_PRESETS = {
	{ "CTEXT_PRESET_CALM", { classicStyleWorldText = "0", WorldTextScale_v2 = "0.9", WorldTextGravity_v2 = "0.3",
		WorldTextStartPosRandomness_v2 = "0.4", floatingCombatTextCombatDamageDirectionalScale_v2 = "0.5" } },
	{ "CTEXT_PRESET_CLASSIC", { classicStyleWorldText = "1" } },
	{ "CTEXT_PRESET_ARC", { classicStyleWorldText = "0", WorldTextScale_v2 = "1.1", WorldTextGravity_v2 = "0.9",
		WorldTextStartPosRandomness_v2 = "1.5", floatingCombatTextCombatDamageDirectionalScale_v2 = "2",
		floatingCombatTextCombatDamageDirectionalOffset_v2 = "2.5" } },
}

-- (three sections in view, the rest under "More settings", as every page)
local SECTIONS = {
	{ "IMAGE_SECTION_VIEW", {
		Bar("farclip", 185, 10000, 5, { 400, 800, 2600, 7000 }),
		Bar("horizonfarclip", 1000, 5000, 1, { 1304, 1704, 2112, 5000 }),
		Bar("cameraDistanceMaxZoomFactor", 1, 4, 0.1, nil, "%.1f"),
		Bar("detailDoodleDensity", 0, 100, 5, { 25, 50, 75, 100 }),
		Bar("groundEffectDensity", 16, 256, 8, { 32, 96, 256, 256 }),
		Bar("groundEffectDist", 0, 500, 10, { 40, 80, 300, 300 }),
	} },
	{ "IMAGE_SECTION_LIGHT", {
		Levels("shadowLevel", LEVELS_DETAIL, 2, { 0, 1, 2, 2 }),
		Set("shadowSoft"),
		Set("shadowTextureSize", { choices = { { "1024", "IMAGE_STANDARD" }, { "2048", "IMAGE_FINE" }, { "4096", "IMAGE_MAX" } },
			presets = { 1024, 1024, 2048, 2048 } }),
		Levels("sunShafts", LEVELS_EFFECT, 2, { 0, 1, 2, 2 }),
		Levels("SSAO", LEVELS_SHADE, 4, { 0, 1, 3, 3 }),
		Set("SSFX"),
		-- (never above 2: 3 crashes the game)
		Levels("waterDetail", LEVELS_DETAIL, 2, { 0, 1, 2, 2 }),
		Levels("skyCloudLod", LEVELS_DETAIL, 3, { 0, 1, 3, 3 }),
		Levels("WeatherDensity", LEVELS_EFFECT, 3, { 0, 1, 3, 3 }),
		Set("volumeFog", { presets = { 0, 0, 1, 1 } }),
		Levels("volumeFogLevel", LEVELS_DETAIL, 3, { 0, 1, 3, 3 }),
	} },
	{ "IMAGE_SECTION_PICTURE", {
		Set("ResampleAlwaysSharpen"),
		-- (the game counts it backwards, 0 the sharpest: shown the right way round, in percent)
		Set("ResampleSharpness", { min = 0, max = 2, step = 0.1, format = "%d %%", sharp = true }),
		Bar("Contrast", 0, 100, 1),
		Bar("Brightness", 0, 100, 1),
		Bar("Gamma", 0.3, 2.8, 0.1, nil, "%.1f"),
		Bar("bloomUserMult", 0, 2, 0.1, nil, "%.1f"),
		Set("ffxDeath"),
		Set("ProjectedTextures"),
	} },
	-- (the font and the presets are CombatText.lua's and below; the fine settings folded)
	{ "CTEXT_SECTION", numbers = true, advanced = true, {} },
	{ "CTEXT_SECTION_FINE", advanced = true, {
		Set("classicStyleWorldText", { words = "CTEXT_CLASSIC" }),
		Number("WorldTextScale_v2", "SCALE", 0.5, 2.5, 0.1, "%.1f"),
		Number("WorldTextGravity_v2", "GRAVITY", 0, 2, 0.05, "%.2f"),
		Number("WorldTextStartPosRandomness_v2", "SPREAD", 0, 3, 0.1, "%.1f"),
		Number("floatingCombatTextCombatDamageDirectionalScale_v2", "ARC", 0, 3, 0.1, "%.1f"),
		Number("floatingCombatTextCombatDamageDirectionalOffset_v2", "ARC_START", 0, 5, 0.1, "%.1f"),
		Number("WorldTextScreenY_v2", "HEIGHT", 0, 0.1, 0.005, "%.3f"),
		Number("WorldTextCritScreenY_v2", "CRIT_HEIGHT", 0, 0.1, 0.005, "%.3f"),
	} },
	{ "IMAGE_SECTION_DETAIL", advanced = true, {
		Levels("reflectionMode", LEVELS_DETAIL, 3),
		Levels("rippleDetail", LEVELS_EFFECT, 2),
		Bar("terrainLodDist", 50, 1000, 10),
		Bar("wmoLodDist", 50, 1000, 10),
		Bar("entityLodDist", 1, 50, 1),
		Bar("horizonStart", 100, 8000, 100),
		Bar("particleMTDensity", 10, 100, 5),
	} },
	{ "IMAGE_SECTION_HDR", advanced = true, {
		Set("HDROutput"),
		Set("useHDRPeakBrightness"),
		Below("useHDRPeakBrightness", Bar("HDRPeakBrightness", 80, 2000, 10)),
		Bar("HDRFactor", 0, 10, 0.1, nil, "%.1f"),
		Set("useHDRBrightness"),
		Below("useHDRBrightness", Bar("HDRBrightness", 80, 1000, 10)),
	} },
}

local ALL, BY_NAME = {}, {}
for _, section in ipairs(SECTIONS) do
	for _, spec in ipairs(section[2]) do
		ALL[#ALL + 1] = spec
		BY_NAME[spec.cvar] = spec
	end
end

function ns.IsImageCVar(cvar) return BY_NAME[cvar] ~= nil end

local function Read(spec) return ns.Util.Safe(GetCVar, spec.cvar) end

local function Exists(spec) return Read(spec) ~= nil end

local function Text(number) return string.format("%.10g", math.floor(number * 1000 + 0.5) / 1000) end

-- A value as it may be written: within the setting's bounds; nil when it is no value of it.
local function Clamp(spec, value)
	local number = tonumber(value)
	if not number then return nil end
	if spec.choices then
		for _, choice in ipairs(spec.choices) do
			if tonumber(choice[1]) == number then return choice[1] end
		end
		local top = tonumber(spec.choices[#spec.choices][1])
		return number > top and tostring(top) or nil
	end
	if not spec.min then return number > 0 and "1" or "0" end
	return Text(math.max(spec.min, math.min(spec.max, number)))
end

-- This character's choices: the game's name -> the value written.
local function Wishes()
	local mine = ns.Mine()
	mine.image = type(mine.image) == "table" and mine.image or {}
	return mine.image
end

local function InFight() return ns.inCombat or InCombatLockdown() end

-- This character's choices written (called by ns.Apply and after each gesture). False when something waits for
-- the end of the fight.
-- (second result: the settings the game refused outside a fight)
function ns.ApplyImage()
	-- (the combat numbers' font follows the same Apply: Wanderer on or off)
	if ns.ApplyCombatFont then ns.ApplyCombatFont() end
	if not (ns.root and ns.db and ns.db.enabled) then return true end
	local wishes, done, refused = Wishes(), true, {}
	local written = type(ns.root.cvarsWritten) == "table" and ns.root.cvarsWritten or {}
	for _, spec in ipairs(ALL) do
		local wish = wishes[spec.cvar]
		if wish ~= nil then wish = Clamp(spec, wish) end
		-- (a value written for another character and not chosen here: given back)
		if (wish ~= nil or written[spec.cvar] ~= nil) and Exists(spec) then
			if InFight() then
				if wish == nil or not ns.Util.SameValue(Read(spec), wish) then done = false end
			elseif not ns.HoldCVar(spec.cvar, wish) then
				done = false
				if wish ~= nil then refused[#refused + 1] = spec end
			end
		end
	end
	return done, refused
end

-- The changes of this session, the last one first to be undone: { at, list = { { spec, before } }, drag }.
local history = {}

-- Values the game would not take this session (cvar -> value): a preset asking for one still counts as in place.
local turnedDown = {}

-- before: cvar -> the wish of before this gesture, put back when the game refuses the new one.
local function Write(before)
	local done, refused = ns.ApplyImage()
	if done then return end
	if InFight() then
		if ns.DeferApply() then ns.Print(L.IMAGE_LATER) end
		return
	end
	local wishes, names = Wishes(), {}
	for _, spec in ipairs(refused or {}) do
		turnedDown[spec.cvar] = Clamp(spec, wishes[spec.cvar])
		wishes[spec.cvar] = before[spec.cvar]
		names[#names + 1] = L[spec.words]
	end
	if #names > 0 then ns.Print(L.IMAGE_REFUSED:format(table.concat(names, ", "))) end
end

-- changes: { { spec, value or nil (yours again) } }.
local function Change(changes)
	local wishes, list, before = Wishes(), {}, {}
	for _, change in ipairs(changes) do
		local spec, value = change[1], change[2]
		list[#list + 1] = { spec, wishes[spec.cvar] }
		before[spec.cvar] = wishes[spec.cvar]
		wishes[spec.cvar] = value
		ns.RetakeCVar(spec.cvar)
	end
	if #list == 0 then return end
	-- (a slider dragged: one change, not one per step)
	local last, now = history[#history], GetTime()
	local drag = #list == 1 and list[1][1].min and changes[1][2] ~= nil and list[1][1]
	if drag and last and last.drag == drag and now - last.at < 1.5 then
		last.at = now
	else
		history[#history + 1] = { at = now, list = list, drag = drag or nil }
		if #history > 20 then table.remove(history, 1) end
	end
	Write(before)
end

function ns.UndoImage()
	local last = table.remove(history)
	if not last then return end
	local wishes = Wishes()
	for _, each in ipairs(last.list) do
		wishes[each[1].cvar] = each[2]
		ns.RetakeCVar(each[1].cvar)
	end
	Write({})
end

-- What the control shows: the game's value, or your choice while it waits for the end of a fight.
local function Current(spec)
	if not InFight() then return Read(spec) end
	local wish = Wishes()[spec.cvar]
	if wish ~= nil then return wish end
	-- (given back once the fight ends: your value already)
	return ns.HeldOriginal(spec.cvar)
end

-- A value of the game's as its control says it, and back.
local function Shown(spec, value)
	local number = tonumber(value)
	if spec.sharp then return number and math.floor((2 - number) * 50 + 0.5) or 0 end
	if spec.choices then return number and Text(number) or "" end
	if spec.min then return number or spec.min end
	return (number or 0) > 0
end

local function Stored(spec, shown)
	if spec.sharp then return Clamp(spec, 2 - shown / 50) end
	if type(shown) == "boolean" then return shown and "1" or "0" end
	return Clamp(spec, shown)
end

local function Choices(spec)
	local list = {}
	for _, choice in ipairs(spec.choices) do list[#list + 1] = { choice[1], L[choice[2]] } end
	return list
end

-- A preset's value of a setting, and whether yours already does as well (High and Extra never lower it).
local function Target(spec, index)
	local value = Clamp(spec, spec.presets[index])
	if index >= KEEPS_YOURS then
		local yours = ns.HeldOriginal(spec.cvar)
		if (tonumber(yours) or 0) >= (tonumber(value) or 0) then return yours, true end
	end
	return value
end

local function SetPreset(index)
	local changes = {}
	for _, spec in ipairs(ALL) do
		if spec.presets and Exists(spec) then
			local value, yours = Target(spec, index)
			if yours then value = nil end
			changes[#changes + 1] = { spec, value }
		end
	end
	Change(changes)
end

local function HasPresets()
	for _, spec in ipairs(ALL) do
		if spec.presets and Exists(spec) then return true end
	end
	return false
end

-- Whether a setting stands at this value: in the game, or asked for and kept within the game's limits.
local function Stands(spec, value)
	local Same, now = ns.Util.SameValue, Current(spec)
	if Same(now, value) then return true end
	local wish = Wishes()[spec.cvar]
	if wish == nil then
		return turnedDown[spec.cvar] ~= nil and Same(turnedDown[spec.cvar], value)
	end
	local written = type(ns.root.cvarsWritten) == "table" and ns.root.cvarsWritten[spec.cvar]
	return written and Same(now, written) and Same(Clamp(spec, wish), value) or false
end

-- The preset the game's values make up now, nil when none.
local function PresetShown()
	if not HasPresets() then return nil end
	for index in ipairs(PRESETS) do
		local same = true
		for _, spec in ipairs(ALL) do
			if spec.presets and Exists(spec) and not Stands(spec, (Target(spec, index))) then
				same = false
				break
			end
		end
		if same then return tostring(index) end
	end
end

local function Restore()
	local changes = {}
	local wishes = Wishes()
	for _, spec in ipairs(ALL) do
		if wishes[spec.cvar] ~= nil then changes[#changes + 1] = { spec } end
	end
	Change(changes)
end

-- The numbers' presets: the settings of this page that the game has.
local function NumberSpecs()
	local list = {}
	for _, section in ipairs(SECTIONS) do
		if section.numbers or section[1] == "CTEXT_SECTION_FINE" then
			for _, spec in ipairs(section[2]) do
				if Exists(spec) then list[#list + 1] = spec end
			end
		end
	end
	return list
end

local function SetNumberPreset(index)
	local values, changes = NUMBER_PRESETS[index][2], {}
	for _, spec in ipairs(NumberSpecs()) do
		local value = values[spec.cvar]
		changes[#changes + 1] = { spec, value ~= nil and Clamp(spec, value) or nil }
	end
	Change(changes)
end

-- The preset the numbers' settings make up now, nil when none.
local function NumberPresetShown()
	local specs, wishes = NumberSpecs(), Wishes()
	if #specs == 0 then return nil end
	for index, preset in ipairs(NUMBER_PRESETS) do
		local same = true
		for _, spec in ipairs(specs) do
			local value = preset[2][spec.cvar]
			if value ~= nil then
				if not Stands(spec, Clamp(spec, value)) then same = false end
			elseif wishes[spec.cvar] ~= nil then
				same = false
			end
		end
		if same then return tostring(index) end
	end
end

-- One setting's row, as the settings window draws it.
local function RowFor(spec)
	local row = { label = L[spec.words], desc = L[spec.words .. "_DESC"] }
	if spec.choices then
		row.kind, row.segmented, row.choices = "dropdown", true, Choices(spec)
	elseif spec.min then
		row.kind, row.min, row.max, row.step = "slider", spec.min, spec.max, spec.step
		if spec.sharp then row.min, row.max, row.step = 0, 100, 5 end
		row.text = function(value) return spec.format:format(value) end
	else
		row.kind = "check"
	end
	row.get = function() return Shown(spec, Current(spec)) end
	row.set = function(value) Change({ { spec, Stored(spec, value) } }) end
	row.hidden = function() return not Exists(spec) end
	-- (the window's dot and undo glyph, for a setting you chose)
	row.original = function()
		if Wishes()[spec.cvar] == nil then return nil end
		local value = Shown(spec, ns.HeldOriginal(spec.cvar))
		return ns.SettingText({ choices = row.choices, format = row.text }, value)
	end
	row.revert = function() Change({ { spec } }) end
	return row
end

-- The welcome's picture step (Welcome.lua): the same presets, rows and gestures as the page.
ns.IMAGE_PRESETS = PRESETS
ns.SetImagePreset = SetPreset
ns.RestoreImage = Restore

-- What the rows and the welcome's step need: Wanderer on.
ns.IMAGE_NEEDS = { isOn = function() return ns.db and ns.db.enabled end, words = L.ADDON_TITLE }

-- One setting's row, nil when the game does not have it.
function ns.ImageRow(cvar)
	local spec = BY_NAME[cvar]
	return spec and Exists(spec) and RowFor(spec) or nil
end

-- What this character has chosen now, to come back to it.
function ns.ImageChoices() return ns.Util.Copy(Wishes()) end

-- The preset shown since these choices: nil while nothing changed, "" when it is none of them.
function ns.ImagePresetSince(before)
	local wishes = Wishes()
	for _, spec in ipairs(ALL) do
		if wishes[spec.cvar] ~= before[spec.cvar] then return PresetShown() or "" end
	end
end

-- The preset this character's choices make up now; nil when it chose nothing (the game as you set it) or none.
function ns.ImagePresetNow()
	if next(Wishes()) then return PresetShown() end
end

-- Choices taken from another character (Welcome's copy, or the copy undone): each written again at once.
function ns.RetakeImage()
	for _, spec in ipairs(ALL) do ns.RetakeCVar(spec.cvar) end
end

-- Back to these choices (one gesture; nothing written when nothing changed).
function ns.ImageBack(before)
	local wishes, changes = Wishes(), {}
	for _, spec in ipairs(ALL) do
		if wishes[spec.cvar] ~= before[spec.cvar] then changes[#changes + 1] = { spec, before[spec.cvar] } end
	end
	Change(changes)
end

-- The page's rows (Options.lua: add puts a row on the page, header starts a section).
function ns.ImageRows(add, header)
	local function Row(row)
		row.needs = ns.IMAGE_NEEDS
		return add(row)
	end

	local presets = {}
	for index, key in ipairs(PRESETS) do presets[index] = { tostring(index), L[key] } end
	Row({ kind = "dropdown", segmented = true, label = L.IMAGE_PRESET, desc = L.IMAGE_PRESET_DESC, choices = presets,
		get = PresetShown, set = function(value) SetPreset(tonumber(value)) end,
		hidden = function() return not HasPresets() end })
	Row({ kind = "button", label = L.IMAGE_UNDO, desc = L.IMAGE_UNDO_DESC, text = L.CHANGES_UNDO, onClick = ns.UndoImage,
		usable = function() return history[1] ~= nil end })
	Row({ kind = "button", label = L.IMAGE_RESTORE, desc = L.IMAGE_RESTORE_DESC, text = L.IMAGE_RESTORE_BUTTON,
		onClick = Restore, usable = function() return next(Wishes()) ~= nil end })

	local rows = {}
	for _, section in ipairs(SECTIONS) do
		local head = header(L[section[1]], { advanced = section.advanced })
		-- (a section or a setting the game does not have: not shown)
		head.hidden = function()
			if section.numbers then return false end
			for _, spec in ipairs(section[2]) do
				if Exists(spec) then return false end
			end
			return true
		end
		if section.numbers then
			-- (the font: CombatText.lua; the presets over the settings the game has)
			if ns.CombatFontRows then ns.CombatFontRows(Row) end
			local named = {}
			for index, preset in ipairs(NUMBER_PRESETS) do named[index] = { tostring(index), L[preset[1]] } end
			Row({ kind = "dropdown", segmented = true, label = L.CTEXT_PRESET, desc = L.CTEXT_PRESET_DESC, choices = named,
				get = NumberPresetShown, set = function(value) SetNumberPreset(tonumber(value)) end,
				hidden = function() return #NumberSpecs() == 0 end })
		end
		for _, spec in ipairs(section[2]) do
			local row = RowFor(spec)
			if spec.under then
				local parent = BY_NAME[spec.under]
				row.parent, row.isOn = rows[parent], function() return Shown(parent, Current(parent)) end
			end
			rows[spec] = Row(row)
		end
	end
end
