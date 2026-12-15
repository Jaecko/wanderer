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

-- Its thickness, chosen in the options (world.xpBarHeight): a thread, fine (by default), or a plain bar. The mouse finds it
-- a little beyond its edges, however thin.
local HEIGHTS = { thread = 2, fine = 4, normal = 8 }
local REACH = 6
local FALLBACK_WIDTH = 480
local TEXTURE = "Interface\\AddOns\\Wanderer\\Media\\Bar"
-- Your experience; the rest, the same color in light (the experience it doubles comes after yours); the quests, gold.
local COLORS = {
	xp = { 0.6, 0.36, 0.86 },
	rested = { 0.6, 0.36, 0.86, 0.35 },
	quests = { 1, 0.82, 0.3, 0.95 },
}
local SOON = 0.15 -- a burst of events: one look

local bar, rested, quests, xp, ground
local ready = false
local gameHidden = {} -- the game's frames made invisible: frame -> true
local reading = { shown = false }

local function On()
	return ns.db and ns.db.enabled and ns.db.world.xpBar and true or false
end

local function Height()
	return HEIGHTS[ns.db and ns.db.world.xpBarHeight] or HEIGHTS.fine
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

-- The game's frames made deaf to the mouse while out of sight (its tooltip no longer answers under ours): frame -> true.
local gameDeaf = {}

-- What the game's bar shows, given back (never touched in a way the game must undo itself: no move, no size, the
-- game lays its bars out by itself and Edit Mode keeps them).
local function GiveBack()
	for frame in pairs(gameHidden) do pcall(frame.SetAlpha, frame, 1) end
	wipe(gameHidden)
	for frame in pairs(gameDeaf) do pcall(frame.EnableMouse, frame, true) end
	wipe(gameDeaf)
end

-- A frame and the frames in it (its rest pip, its bar) no longer hear the mouse; given back by GiveBack.
local function Deafen(frame, depth)
	if type(frame) ~= "table" or not frame.IsMouseEnabled then return end
	if Clean(Safe(frame.IsMouseEnabled, frame)) then
		gameDeaf[frame] = true
		pcall(frame.EnableMouse, frame, false)
	end
	if (depth or 0) < 2 and frame.GetChildren then
		for _, child in ipairs({ frame:GetChildren() }) do Deafen(child, (depth or 0) + 1) end
	end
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
		Deafen(entry.bar)
		local container = entry.container
		-- (a container shows one bar at a time: showing the experience one, all it draws goes, its frame and the
		-- game's tenth marks over it included; its own alpha stays the game's, which fades it on its own)
		if container and (container.shownBarIndex == entry.bar.barIndex or Clean(Safe(entry.bar.IsShown, entry.bar))) then
			for _, region in ipairs({ container:GetRegions() }) do Fade(region) end
			-- (its other bars, reputation first, never: the game shows them there in turn)
			local others = {}
			for _, other in pairs(U.Part(container, "bars") or {}) do
				if type(other) == "table" and other.isExpBar ~= true then others[other] = true end
			end
			for _, child in ipairs({ container:GetChildren() }) do
				if not others[child] then Fade(child) end
			end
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
	-- (the numbers not there yet, at the very start: ours is coming, the game's stays out of sight meanwhile)
	if type(current) ~= "number" or type(maximum) ~= "number" or maximum <= 0 then return nil, false, true end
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

local laidWidth, laidHeight
local function Layout(width)
	laidWidth, laidHeight = width, Height()
	bar:SetSize(width, laidHeight)
	bar.wandererHeight = laidHeight
	bar:SetHitRectInsets(0, 0, -REACH, -REACH)
end

local function Fill(piece, value, maximum)
	piece:SetMinMaxValues(0, maximum)
	piece:SetValue(math.min(math.max(value, 0), maximum))
end

-- The game's experience bars and their containers, hooked once each, whenever they come (the game may make them
-- after Wanderer starts): shown, the bar is made invisible the same moment, ours wanted; a container taking
-- another bar is looked at again at once.
local hookedBars = setmetatable({}, { __mode = "k" })
local Update, soon
local function HookBars()
	for _, entry in ipairs(GameBars()) do
		local frame, container = entry.bar, entry.container
		if not hookedBars[frame] and frame.HookScript then
			hookedBars[frame] = true
			frame:HookScript("OnShow", function(self)
				if ready and On() and not EditMode() and (reading.maximum or not reading.done) then
					gameHidden[self] = true
					pcall(self.SetAlpha, self, 0)
					Deafen(self)
				end
				if soon then soon() end
			end)
		end
		if container and not hookedBars[container] and type(container.ApplyPendingBarToShow) == "function" then
			hookedBars[container] = true
			pcall(hooksecurefunc, container, "ApplyPendingBarToShow", function() Update() end)
		end
	end
end

function Update()
	if not ready then return end
	HookBars()
	local state, secret, pending
	if On() and not EditMode() then state, secret, pending = Read() end
	-- (hidden numbers: the last look stays; nothing read yet, the game's bar stays out of sight meanwhile)
	if secret then
		if reading.maximum or not reading.done then HideGame() end
		return
	end
	if pending then
		HideGame()
		return
	end
	reading = state or { shown = false, done = true }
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
	if width ~= laidWidth or Height() ~= laidHeight then Layout(width) end
	ns.PlaceApply("xpBar", bar)
	bar:Show()
	HideGame()
end

-- A small square of a part's color, before its line (a light part shown as it looks over the dark ground).
local function Swatch(color)
	local alpha = color[4] or 1
	local function Byte(c) return math.floor((0.05 + (c - 0.05) * alpha) * 255 + 0.5) end
	return ("|TInterface\\Buttons\\WHITE8X8:10:10:0:0:8:8:0:8:0:8:%d:%d:%d|t "):format(Byte(color[1]), Byte(color[2]), Byte(color[3]))
end

-- What the mouse learns: a few words, the rest and the quests in the family's way of saying.
local function Words()
	local state = reading
	if not state.maximum then return end
	-- (each part of the bar said with its own color square, as it is drawn)
	local lines = {}
	local percent = math.floor(state.current / state.maximum * 100)
	lines[#lines + 1] = Swatch(COLORS.xp) .. L.XPBAR_PROGRESS:format(Num(state.current), Num(state.maximum), percent)
	if state.rested > 0 then lines[#lines + 1] = Swatch(COLORS.rested) .. L.XPBAR_RESTED:format(Num(state.rested)) end
	local left = state.maximum - state.current
	if state.count > 0 and state.quests > 0 then
		lines[#lines + 1] = Swatch(COLORS.quests) .. L.XPBAR_TURNIN:format(state.count, Num(state.quests))
		local after = left - state.quests
		if after <= 0 then
			lines[#lines + 1] = L.XPBAR_ENOUGH:format(state.level + 1)
		else
			lines[#lines + 1] = L.XPBAR_AFTER:format(Num(after), state.level + 1)
		end
	else
		lines[#lines + 1] = L.XPBAR_LEFT:format(Num(left), state.level + 1)
	end
	return table.concat(lines, "\n")
end
ns.XPBarWords = Words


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

	ns.Placeable({
		key = "xpBar", label = function() return L.PLACING_XPBAR end, frame = function() return bar end,
		size = function() return { Width(), Height() } end, live = false, enabled = On,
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
	bar.padTip = true
	ns.Skin.PadPiece(bar)
	bar:Hide()

	soon = U.Debounce(SOON, Update)
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "UPDATE_FACTION", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD",
		"ENABLE_XP_GAIN", "DISABLE_XP_GAIN", "PLAYER_UPDATE_RESTING" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event)
		-- (a new world: looked at at once, then again when the game has laid its bars out)
		if event == "PLAYER_ENTERING_WORLD" then
			Update()
			C_Timer.After(1, Update)
			C_Timer.After(3, Update)
		end
		soon()
	end)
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
