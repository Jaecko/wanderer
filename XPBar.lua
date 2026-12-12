local _, ns = ...
local L = ns.L

-- The experience bar in Wanderer's look (option, on by default): one thin bar in the game's place of the status
-- bar, in three readable parts: your experience, the rest bonus waiting after it, and, in gold, what the quests
-- you can hand in now will give. The mouse says it in a few words. While it is on, the game's experience bar is
-- made invisible (its alpha, never hidden or moved: the game's layout and Edit Mode keep their frames); the
-- reputation and the other bars stay the game's. At the last level, with the experience gain turned off, in Edit
-- Mode or switched off, the game's bar is as it was. Heard, never looked at on a timer: the experience, the rest,
-- the quests and the levels. Placed with the other pieces (ns.Placeable), faded with the interface (Cinema.lua).

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local HEIGHT = 10
local FALLBACK_WIDTH = 480
local TEXTURE = "Interface\\AddOns\\Wanderer\\Media\\Bar"
local COLORS = {
	xp = { 0.6, 0.36, 0.86 },
	rested = { 0.26, 0.5, 0.92, 0.85 },
	quests = { 1, 0.82, 0.3, 0.95 },
}
local SOON = 0.15 -- a burst of events: one look

local bar, rested, quests, xp, ground, ticks
local ready = false
local gameHidden = {} -- the game's frames made invisible: frame -> true
local reading = { shown = false }

local function On()
	return ns.db and ns.db.enabled and ns.db.world.xpBar and true or false
end

-- Digits in groups ("1 200"), the game's own grouping when it has one.
local function Num(value)
	value = math.floor(tonumber(value) or 0)
	local grouped = _G.BreakUpLargeNumbers and Safe(_G.BreakUpLargeNumbers, value)
	if type(grouped) == "string" then return grouped end
	local text = tostring(value)
	while true do
		local done
		text, done = text:gsub("^(-?%d+)(%d%d%d)", "%1 %2")
		if done == 0 then break end
	end
	return text
end
ns.XPBarNumber = Num

-- The experience bars of the game: each of the two containers (Main, Secondary) of the status tracking manager
-- holds all its bars in `container.bars`, the experience one flagged isExpBar. Both are returned, so the one
-- that shows is covered wherever the game puts it; the reputation and the other bars stay.
local function GameBars()
	local list, seen = {}, {}
	local function Add(frame, container)
		if type(frame) == "table" and not seen[frame] and frame.SetAlpha and frame.isExpBar == true then
			seen[frame] = true
			list[#list + 1] = { bar = frame, container = container }
		end
	end
	local containers = {}
	local manager = _G.StatusTrackingBarManager
	for _, container in ipairs(U.Part(manager, "barContainers") or {}) do containers[#containers + 1] = container end
	for _, name in ipairs({ "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }) do
		containers[#containers + 1] = _G[name]
	end
	for _, container in ipairs(containers) do
		for _, frame in pairs(U.Part(container, "bars") or {}) do Add(frame, container) end
	end
	return list
end

local function EditMode()
	local manager = _G.EditModeManagerFrame
	return type(manager) == "table" and Clean(Safe(manager.IsShown, manager)) and true or false
end

-- What the game's bar shows, given back (never touched in a way the game must undo itself).
local function GiveBack()
	for frame in pairs(gameHidden) do pcall(frame.SetAlpha, frame, 1) end
	wipe(gameHidden)
end

-- The experience bars, and where a container shows one, its frame art and its dividers (pooled frames the game
-- reuses for other bars: given back and read again at each look). The reputation container is never touched.
local function HideGame()
	GiveBack()
	local function Fade(frame)
		if type(frame) == "table" and frame.SetAlpha then
			gameHidden[frame] = true
			pcall(frame.SetAlpha, frame, 0)
		end
	end
	for _, entry in ipairs(GameBars()) do
		Fade(entry.bar)
		local container = entry.container
		if container and (container.shownBarIndex == entry.bar.barIndex or Clean(Safe(entry.bar.IsShown, entry.bar))) then
			Fade(U.Part(container, "BarFrameTexture"))
			for divider in pairs(U.Part(U.Part(container, "HorizontalDividersPool"), "activeObjects") or {}) do Fade(divider) end
		end
	end
end

-- Your experience, the rest and the quests to hand in; nil when there is no experience to gain, and a second result
-- true when the game hides the numbers (secret in combat): then nothing is known, and the display stays as it is.
local function Read()
	-- (a global of the game, also kept by its rules table)
	local atMax = _G.IsPlayerAtEffectiveMaxLevel or _G.GameRulesUtil and _G.GameRulesUtil.IsPlayerAtEffectiveMaxLevel
	local maxed, disabled = Safe(atMax), Safe(_G.IsXPUserDisabled)
	local rawCurrent, rawMaximum, rawLevel = Safe(UnitXP, "player"), Safe(UnitXPMax, "player"), Safe(UnitLevel, "player")
	if U.IsSecret(maxed) or U.IsSecret(disabled) or U.IsSecret(rawCurrent) or U.IsSecret(rawMaximum) or U.IsSecret(rawLevel) then
		return nil, true
	end
	if maxed or disabled then return end
	local current, maximum = Clean(rawCurrent), Clean(rawMaximum)
	if type(current) ~= "number" or type(maximum) ~= "number" or maximum <= 0 then return end
	local level = Clean(rawLevel) or 1
	local last = Clean(Safe(GetMaxPlayerLevel))
	if type(last) == "number" and level >= last then return end
	local rest = Clean(Safe(GetXPExhaustion))
	local count, reward = 0, 0
	local log = C_QuestLog
	-- (the reward is a global of the game taking the quest's id, as its own tooltips call it: total experience first,
	-- the base one after, no selecting of quests; the log table only as a fallback)
	local rewardXP = _G.GetQuestLogRewardXP or log and log.GetQuestLogRewardXP
	local entries = log and Clean(Safe(log.GetNumQuestLogEntries)) or 0
	for index = 1, tonumber(entries) or 0 do
		local info = Safe(log.GetInfo, index)
		local id = type(info) == "table" and Clean(info.questID)
		if id and not info.isHeader and Clean(Safe(log.IsComplete, id)) then
			count = count + 1
			reward = reward + (tonumber(Clean((Safe(rewardXP, id)))) or 0)
		end
	end
	return { level = level, current = current, maximum = maximum, rested = tonumber(rest) or 0, count = count, quests = reward }
end

-- (its place: the game's bar's own, else the bottom of the screen) The container that holds the experience bar now
-- (it may be the secondary one), else the main one.
local function Container()
	for _, entry in ipairs(GameBars()) do
		local container = entry.container
		if container and (container.shownBarIndex == entry.bar.barIndex or Clean(Safe(entry.bar.IsShown, entry.bar))) then
			return container
		end
	end
	local frame = _G.MainStatusTrackingBarContainer
	return type(frame) == "table" and frame or nil
end

local function Width()
	local container = Container()
	local width = container and tonumber(Clean(Safe(container.GetWidth, container)))
	return width and width >= 200 and width <= 1400 and width or FALLBACK_WIDTH
end

local laidWidth
local function Layout(width)
	laidWidth = width
	bar:SetSize(width, HEIGHT)
	for index, tick in ipairs(ticks) do
		tick:ClearAllPoints()
		tick:SetPoint("TOPLEFT", bar, "TOPLEFT", math.floor(width * index / #ticks), 0)
		tick:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", math.floor(width * index / #ticks), 0)
	end
end

local function Fill(piece, value, maximum)
	piece:SetMinMaxValues(0, maximum)
	piece:SetValue(math.min(math.max(value, 0), maximum))
end

local function Update()
	if not ready then return end
	local state, secret
	if On() and not EditMode() then state, secret = Read() end
	if secret then return end -- (hidden numbers: the last look stays)
	reading = state or { shown = false }
	if not state then
		bar:Hide()
		GiveBack()
		return
	end
	Fill(xp, state.current, state.maximum)
	Fill(quests, state.current + state.quests, state.maximum)
	Fill(rested, state.current + state.rested, state.maximum)
	quests:SetShown(state.quests > 0)
	rested:SetShown(state.rested > 0)
	-- (the width follows the game's bar, once it is measured; only when it changed)
	local width = Width()
	if width ~= laidWidth then Layout(width) end
	ns.PlaceApply("xpBar", bar)
	bar:Show()
	HideGame()
end

-- What the mouse learns: a few words, the rest and the quests in the family's way of saying.
local function Words()
	local state = reading
	if not state.maximum then return end
	local lines = {}
	local percent = math.floor(state.current / state.maximum * 100)
	lines[#lines + 1] = L.XPBAR_PROGRESS:format(Num(state.current), Num(state.maximum), percent)
	local left = state.maximum - state.current
	if state.count > 0 and state.quests > 0 then
		lines[#lines + 1] = L.XPBAR_TURNIN:format(state.count, Num(state.quests))
		local after = left - state.quests
		if after <= 0 then
			lines[#lines + 1] = L.XPBAR_ENOUGH:format(state.level + 1)
		else
			lines[#lines + 1] = L.XPBAR_AFTER:format(Num(after), state.level + 1)
		end
	else
		lines[#lines + 1] = L.XPBAR_LEFT:format(Num(left), state.level + 1)
	end
	if state.rested > 0 then lines[#lines + 1] = L.XPBAR_RESTED:format(Num(state.rested)) end
	return table.concat(lines, "\n")
end
ns.XPBarWords = Words

local soon

function ns.RefreshXPBar()
	if not ready then return end
	Update()
end

function ns.InitXPBar()
	bar = CreateFrame("Frame", "WandererXPBar", UIParent)
	bar:SetFrameStrata("MEDIUM")
	bar:SetFrameLevel(5)
	bar:EnableMouse(true)
	local edge = bar:CreateTexture(nil, "BACKGROUND", nil, -2)
	edge:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
	edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
	edge:SetColorTexture(0, 0, 0, 0.9)
	ground = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
	ground:SetAllPoints()
	ground:SetColorTexture(0.05, 0.045, 0.04, 0.9)
	local function Piece(color, offset)
		local piece = CreateFrame("StatusBar", nil, bar)
		piece:SetAllPoints()
		piece:SetFrameLevel(bar:GetFrameLevel() + offset)
		piece:SetStatusBarTexture(TEXTURE)
		piece:SetStatusBarColor(color[1], color[2], color[3], color[4] or 1)
		piece:SetMinMaxValues(0, 1)
		piece:SetValue(0)
		return piece
	end
	rested, quests, xp = Piece(COLORS.rested, 1), Piece(COLORS.quests, 2), Piece(COLORS.xp, 3)
	-- Ten faint marks, as the game's bar has them: where a tenth of the level stands.
	ticks = {}
	local marks = CreateFrame("Frame", nil, bar)
	marks:SetAllPoints()
	marks:SetFrameLevel(bar:GetFrameLevel() + 4)
	for index = 1, 9 do
		local tick = marks:CreateTexture(nil, "OVERLAY")
		tick:SetWidth(1)
		tick:SetColorTexture(0, 0, 0, 0.4)
		ticks[index] = tick
	end
	bar.wandererHeight = HEIGHT

	ns.Placeable({
		key = "xpBar", label = function() return L.PLACING_XPBAR end, frame = function() return bar end,
		size = function() return { Width(), HEIGHT } end, live = false, enabled = On,
		default = function()
			local container = Container()
			local x = container and Clean(Safe(container.GetCenter, container))
			local bottom = container and tonumber(Clean(Safe(container.GetBottom, container)))
			if x and bottom then return { "BOTTOM", "BOTTOMLEFT", x, bottom } end
			return { "BOTTOM", "BOTTOM", 0, 2 }
		end,
	})
	Layout(Width())
	bar:SetScript("OnEnter", function(self)
		self.wandererHelpTitle = L.XPBAR_LEVEL:format(reading.level or 1)
		ns.Skin.ShowTip(self, Words, "ANCHOR_TOP")
	end)
	bar:SetScript("OnLeave", function(self) ns.Skin.HideTip(self, true) end)
	bar:Hide()

	soon = U.Debounce(SOON, Update)
	-- (a container takes another bar: its art is looked at again)
	for _, name in ipairs({ "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }) do
		local container = _G[name]
		if type(container) == "table" and type(container.ApplyPendingBarToShow) == "function" then
			pcall(hooksecurefunc, container, "ApplyPendingBarToShow", function() soon() end)
		end
	end
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "UPDATE_FACTION", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD",
		"ENABLE_XP_GAIN", "DISABLE_XP_GAIN", "PLAYER_UPDATE_RESTING" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function() soon() end)
	-- (Edit Mode open: the game's bar for its selection boxes; closed: ours again)
	local manager = _G.EditModeManagerFrame
	if type(manager) == "table" and manager.HookScript then
		manager:HookScript("OnShow", Update)
		manager:HookScript("OnHide", Update)
	end
	ready = true
	Layout(Width())
	Update()
end
