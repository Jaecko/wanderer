local _, ns = ...
local L = ns.L

-- The monsters engaged with you (a tank's list, off until asked): in a fight only, one line for each enemy that has
-- you on its threat list (the nameplates shown, your target, your focus, the bosses): its name, and where you stand
-- with it, "on you" and your lead over the next, or your share against whoever holds it. A tank sees first what
-- slips away from him, the others first what is on them. Eight lines at most, then "+N". The reading and the
-- colors (and the colour vision) are Threat.lua's. Nothing to click, no sound, never a color on a health bar; movable
-- with the other pieces (Place.lua). A name hidden by the game is handed to the text as it is, never compared.

local U = ns.Util
local Safe, Clean, IsSecret = U.Safe, U.Clean, U.IsSecret

local WIDTH = 270 -- (times the size of the words, as the next one)
local ROW = 16
local PAD = 6
local STATE_WIDTH = 150 -- at most: as wide as the widest of the lines shown, the names take the rest
local MAX_ROWS = 8
local CHECK_EVERY = 0.3
local INK = { 0.035, 0.035, 0.045 }
local CALM = { 0.78, 0.8, 0.84 }
local EXTRA_UNITS = { "target", "focus", "boss1", "boss2", "boss3", "boss4", "boss5" }

local frame, rows, more, listener, ticker

local function Asked()
	local db = ns.db
	return db and db.enabled and db.threat and db.threat.list and true or false
end
-- (put away for a conversation scene, its events still heard)
local function On() return Asked() and not ns.sceneActive end

local function Width() return math.floor(WIDTH * ns.Skin.TextScale() + 0.5) end

-- The units to look at, each once: the plates shown (always different enemies), then the target, the focus and the bosses
-- when none of those already there is the same one. A comparison the game hides counts as "the same one": nothing is said twice.
local function Units()
	local tokens = {}
	for token in pairs(U.ShownPlates) do
		if type(token) == "string" then tokens[#tokens + 1] = token end
	end
	table.sort(tokens)
	local plates = #tokens
	for _, unit in ipairs(EXTRA_UNITS) do tokens[#tokens + 1] = unit end
	local list = {}
	for index, unit in ipairs(tokens) do
		if Clean(Safe(UnitExists, unit)) then
			local same = false
			for _, known in ipairs(index > plates and list or {}) do
				if Clean(Safe(UnitIsUnit, unit, known)) ~= false then same = true break end
			end
			if not same then list[#list + 1] = unit end
		end
	end
	return list
end

-- The units that have you on their list, the ones to see first first: { unit, state, order }.
local function Entries()
	local tank = Clean(Safe(UnitGroupRolesAssigned, "player")) == "TANK"
	local entries = {}
	for index, unit in ipairs(Units()) do
		local state = ns.ThreatReading(unit)
		if state then
			local status = type(state.status) == "number" and state.status or nil
			local percent = type(state.percent) == "number" and not IsSecret(state.percent) and state.percent or 0
			-- (a tank: what is not his yet, the nearest to leave him first; the others: what is on them first)
			local rank = status and (tank and status or -status) or (tank and 2.5 or -2.5)
			entries[#entries + 1] = { unit = unit, state = state, rank = rank, near = tank and -percent or 0, index = index }
		end
	end
	table.sort(entries, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		if a.near ~= b.near then return a.near < b.near end
		return a.index < b.index
	end)
	return entries
end

local function Row(index)
	if rows[index] then return rows[index] end
	local row = {}
	row.name = ns.Skin.CreateText(frame, "GameTooltipTextSmall", 1, 1, 1)
	row.name:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(PAD + (index - 1) * ROW))
	row.name:SetHeight(ROW)
	row.name:SetWordWrap(false)
	row.state = ns.Skin.CreateText(frame, "GameTooltipTextSmall", CALM[1], CALM[2], CALM[3])
	row.state:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -(PAD + (index - 1) * ROW))
	row.state:SetHeight(ROW)
	row.state:SetWordWrap(false)
	row.state:SetJustifyH("RIGHT")
	rows[index] = row
	return row
end

-- Your place with one monster, in words: "On you 128 %", or "62 % of its holder". A hidden number is handed to the
-- text as it is; refused, the line stays empty.
local function Say(row, state)
	local kind = ns.ThreatKind(state)
	local r, g, b = CALM[1], CALM[2], CALM[3]
	if kind then r, g, b = ns.Skin.BarRGB(kind) end
	row.state:SetTextColor(r, g, b)
	local percent = state.percent
	local known = IsSecret(percent) or type(percent) == "number"
	local format = type(state.status) == "number" and state.status >= 2 and L.THREAT_LIST_ON_YOU or L.THREAT_LIST_SHARE
	if not IsSecret(percent) and type(percent) == "number" then percent = math.max(0, percent) end
	if not (known and pcall(row.state.SetFormattedText, row.state, format, percent)) then row.state:SetText("") end
end

local function Hide()
	if frame:IsShown() then frame:Hide() end
	if ticker then ticker:Hide() end
end

local function Update()
	if not frame then return end
	if not On() then return Hide() end
	local entries = Entries()
	if #entries == 0 then return Hide() end
	local shown = math.min(#entries, MAX_ROWS)
	for index = 1, MAX_ROWS do
		local row = rows[index]
		if index <= shown then
			row = Row(index)
			-- (the name as the game gives it, hidden or not)
			local name = Safe(UnitName, entries[index].unit)
			if not pcall(row.name.SetText, row.name, name) then row.name:SetText("") end
			Say(row, entries[index].state)
			row.name:Show()
			row.state:Show()
		elseif row then
			row.name:Hide()
			row.state:Hide()
		end
	end
	-- (a share the game hides has no width to read: the most it may take)
	local width, most, state = Width(), math.floor(STATE_WIDTH * ns.Skin.TextScale() + 0.5), 0
	for index = 1, shown do state = math.max(state, U.Measure(rows[index].state, "GetStringWidth", most)) end
	state = math.min(most, math.ceil(state) + 1)
	for index = 1, shown do
		rows[index].state:SetWidth(state)
		rows[index].name:SetWidth(width - PAD * 2 - state - 6)
	end
	local extra = #entries - shown
	if extra > 0 then
		more:SetText(("+%d"):format(extra))
		more:ClearAllPoints()
		more:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(PAD + shown * ROW))
		more:Show()
	else
		more:Hide()
	end
	frame:SetSize(width, PAD * 2 + (shown + (extra > 0 and 1 or 0)) * ROW)
	if not frame:IsShown() then
		frame:SetScale(ns.Skin.Scale())
		ns.PlaceApply("threatList", frame)
		frame:Show()
	end
	if ticker then ticker:Show() end
end

function ns.RefreshThreatList()
	if not frame then return end
	local on = Asked()
	for _, event in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
		"PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "INSTANCE_ENCOUNTER_ENGAGE_UNIT" }) do
		if on then pcall(listener.RegisterEvent, listener, event) else pcall(listener.UnregisterEvent, listener, event) end
	end
	if frame:IsShown() then
		frame:SetScale(ns.Skin.Scale())
		ns.PlaceApply("threatList", frame)
	end
	Update()
end

function ns.InitThreatList()
	frame = CreateFrame("Frame", "WandererThreatList", UIParent)
	frame:SetFrameStrata("MEDIUM")
	frame:SetSize(WIDTH, PAD * 2 + ROW)
	frame:EnableMouse(false)
	frame:Hide()
	local ground = frame:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(INK[1], INK[2], INK[3], 0.7)
	ns.Skin.Edges(frame, ns.Skin.ScreenRGB("gold", 0.3))
	rows = {}
	more = ns.Skin.CreateText(frame, "GameTooltipTextSmall", CALM[1], CALM[2], CALM[3])
	more:SetHeight(ROW)
	more:Hide()
	ns.Placeable({
		key = "threatList", label = function() return L.PLACING_THREAT_LIST end, frame = frame,
		size = function() return { Width(), PAD * 2 + ROW * 3 } end, live = false,
		scale = function() return ns.db and ns.Skin.Scale() or 1 end, enabled = On,
		default = { "LEFT", "LEFT", 20, -120 },
	})
	ns.Skin.OnColorMode(Update)
	-- (a threat change in a big fight comes in a flood: the list is drawn once a moment after the last)
	local Soon = U.Debounce(0.1, Update)
	listener = CreateFrame("Frame")
	listener:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then return Update() end
		Soon()
	end)
	-- (checked a little while it shows only: a change of list in a fight is not always told)
	ticker = CreateFrame("Frame")
	ticker:Hide()
	local since = 0
	ticker:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < CHECK_EVERY then return end
		since = 0
		Update()
	end)
	ns.RefreshThreatList()
end
