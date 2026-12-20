local _, ns = ...
local L = ns.L

-- Live preview: while the settings show the label's pages, a sample label follows every change at once (style,
-- font, opacity, spacing, size, what it says). It stands in the settings window, in a column at the page's right
-- (SettingsWindow.lua), else beside the window when there is room for it. Who it shows can be chosen (a friend,
-- an enemy, an elite), and seen as in a fight; a setting under the mouse lights what it changes.

local U = ns.Util

local CHECK_EVERY = 0.2
local GAP = 16
local BASE_WIDTH = 230
-- The sample's lines: the styles' sample (Skin.lua), then a quest's line, said only by "all".
local LINES = {}
for index, line in ipairs(ns.Skin.SAMPLE_LINES) do LINES[index] = line end
LINES[#LINES + 1] = { "PREVIEW_QUEST", 11, 1, 0.82, 0 }
local INSET = 12 -- inside the window's column

local holder, preview, skin, kicker, watcher, unitFrames, choices, fight, fightWords, hint, hidden, bar, edges
local texts, lights = {}, {}
local since, signature = 0, nil
local sample = "friend" -- who the sample is: "friend", "enemy" or "elite"
local inFight = false -- seen as in a fight
local focus -- what the setting under the mouse changes: "whole", "lines" or "fight"

-- The settings' rows and what each changes in the sample (their variables, Options.lua).
local FOCUS = {
	LABEL_CONTENT = "lines", LABEL_COMBATLIGHT = "fight", LABEL_HIDEINCOMBAT = "fight", LABEL_STYLE = "whole",
	LABEL_FONT = "whole", LABEL_SCALE = "whole", LABEL_PADDING = "whole", LABEL_BG_OPACITY = "whole",
	LABEL_ANCHOR = "whole", LABEL_ENABLED = "whole",
}

-- In the settings window's column when it has one; else beside the settings window (panel): on the right, else
-- on the left; false without room.
local function Place(panel, width)
	local pane = ns.SettingsPreviewPane and ns.SettingsPreviewPane()
	if pane then
		if holder:GetParent() ~= pane then
			holder:SetParent(pane)
			holder:SetFrameStrata(pane:GetFrameStrata())
		end
		holder:SetFrameLevel(pane:GetFrameLevel() + 2)
		holder:ClearAllPoints()
		holder:SetPoint("TOPLEFT", pane, "TOPLEFT", INSET, -INSET)
		pane:SetHeight(holder:GetHeight() + INSET * 2)
		return true
	end
	if holder:GetParent() ~= UIParent then
		holder:SetParent(UIParent)
		holder:SetFrameStrata("FULLSCREEN_DIALOG")
	end
	local right, left, top = panel:GetRight(), panel:GetLeft(), panel:GetTop()
	local screen = UIParent:GetRight() or 0
	if not (right and left and top) then return false end
	-- (the window drawn at its own scale: its sides on the screen's)
	local ratio = (panel:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	right, left = right * ratio, left * ratio
	holder:ClearAllPoints()
	if right + GAP + width <= screen then
		holder:SetPoint("TOPLEFT", panel, "TOPRIGHT", GAP, -40)
	elseif left - GAP - width >= 0 then
		holder:SetPoint("TOPRIGHT", panel, "TOPLEFT", -GAP, -40)
	else
		return false
	end
	return true
end

-- What the label says now: "essential", "complete" or "all" (in a fight with "the essentials only": essential).
local function Level(db)
	local level = db.content == "custom" and "all" or db.content or "complete"
	if (inFight or focus == "fight") and db.combatLight then level = "essential" end
	return level
end

-- The sample label drawn with the current settings: its name in the color of who it is, the lines its level of
-- words keeps, a health bar for a foe.
local function Draw()
	local db = ns.db.label
	local scale = db.scale or 1
	local margin = 6 + math.floor((db.padding or 8) / 2)
	local font = ns.Skin.FontPath(db.font)
	local level = Level(db)
	local foe = sample ~= "friend"
	local fighting = inFight or focus == "fight"
	local gone = fighting and db.hideInCombat
	local width, height, previous = 0, 0, nil
	for index, line in ipairs(LINES) do
		local text = texts[index]
		if font then text:SetFont(font, math.floor(line[2] * scale + 0.5), "") end
		local words = L[line[1]]
		-- (the second line, a title, is said from "complete" on; the last one, a quest, only by "all")
		local shown = not (index == 2 and level == "essential") and not (index == #LINES and level ~= "all")
		if index == 1 then
			text:SetTextColor(ns.Skin.ScreenRGB(foe and "bad" or "good"))
		elseif line[1] == "THEME_SAMPLE_DETAIL" and sample == "elite" then
			words = words .. "  ·  " .. (rawget(_G, "ELITE") or "Elite")
		end
		text:SetText(words)
		text:SetShown(shown)
		lights[index]:SetShown(shown and focus == "lines" and index > 1 and line[1] ~= "THEME_SAMPLE_DETAIL")
		if shown then
			text:ClearAllPoints()
			if previous then text:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
			else text:SetPoint("TOPLEFT", preview, "TOPLEFT", margin, -margin) end
			width = math.max(width, U.Measure(text, "GetStringWidth", 100))
			height = height + U.Measure(text, "GetStringHeight", line[2]) + (previous and 2 or 0)
			previous = text
		end
	end
	-- (a foe: its health under its name's lines)
	bar:SetShown(foe)
	if foe then
		bar:ClearAllPoints()
		bar:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -4)
		bar:SetHeight(math.floor(5 * scale + 0.5))
		height = height + 4 + bar:GetHeight()
	end
	width = math.min(width, 400)
	preview:SetSize(width + margin * 2, height + margin * 2)
	bar:SetWidth(width)
	for _, text in ipairs(texts) do text:SetWidth(width) end
	skin:SetFixedStyle(db.style, db.bgOpacity)
	skin:Layout()
	preview:SetShown(not gone)
	hidden:SetShown(gone and true or false)
	edges.Color(ns.Skin.RGB("gold", focus == "whole" and 0.9 or 0))
	-- (under it: who it is, as in a fight, what the mouse lights)
	local below = gone and hidden or preview
	fight:ClearAllPoints()
	fight:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -14)
	fightWords:SetWidth(BASE_WIDTH - fight:GetWidth() - 8)
	hint:SetWidth(BASE_WIDTH)
	local total = U.Measure(kicker, "GetStringHeight", 12) + 6 + choices:GetHeight() + 10 + (gone and 30 or preview:GetHeight()) + 14
		+ fight:GetHeight() + 10 + U.Measure(hint, "GetStringHeight", 24)
	holder:SetSize(math.max(preview:GetWidth(), BASE_WIDTH), total)
end

local function Signature()
	local db = ns.db.label
	return table.concat({ tostring(db.style), tostring(db.font), tostring(db.bgOpacity), tostring(db.padding),
		tostring(db.scale), tostring(db.content), tostring(db.combatLight), tostring(db.hideInCombat), sample,
		tostring(inFight), tostring(focus) }, "|")
end

-- The unit frames' page: their samples instead of the label (UnitFrames.lua draws them with the same engine).
local function DrawUnitFrames()
	if not unitFrames then
		unitFrames = ns.UnitFramesPreview(holder)
		unitFrames:SetPoint("TOPLEFT", kicker, "BOTTOMLEFT", 0, -6)
	end
	unitFrames:Draw()
	holder:SetSize(math.max(unitFrames:GetWidth(), BASE_WIDTH), unitFrames:GetHeight() + 20)
end

local function OnUpdate(_, elapsed)
	since = since + elapsed
	if since < CHECK_EVERY then return end
	since = 0
	local host = ns.db and ns.SettingsPreviewHost and ns.SettingsPreviewHost()
	-- (a question asked: the preview, above every window, steps aside for it)
	if not host or ns.Skin.Asking() then
		holder:Hide()
		signature = nil
		return
	end
	local kind = ns.SettingsPreviewKind and ns.SettingsPreviewKind() or "label"
	local units = kind == "unitframes" and ns.UnitFramesPreview ~= nil
	local now = units and ("units|" .. (unitFrames and unitFrames:Signature() or "")) or Signature()
	if now ~= signature then
		signature = now
		for _, piece in ipairs({ preview, choices, fight, fightWords, hint }) do piece:SetShown(not units) end
		if units then hidden:Hide() end
		if unitFrames then unitFrames:SetShown(units) end
		if units then DrawUnitFrames() else Draw() end
	end
	holder:SetShown(Place(host, holder:GetWidth()))
end

-- Drawn again at the next look (a choice made in it, a row under the mouse).
local function Soon()
	since, signature = CHECK_EVERY, nil
end

-- The row under the mouse in the settings (nil: none): what it changes lit in the sample.
function ns.PreviewFocus(row)
	local now = row and row.variable and FOCUS[row.variable] or nil
	if now == focus then return end
	focus = now
	Soon()
end

function ns.InitPreview()
	holder = CreateFrame("Frame", "WandererPreview", UIParent)
	holder:SetFrameStrata("FULLSCREEN_DIALOG")
	holder:Hide()
	kicker = ns.Skin.CreateKicker(holder, L.PREVIEW_TITLE)
	kicker:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
	-- Who the sample is.
	choices = ns.Skin.Choices(holder, { { "friend", L.PREVIEW_FRIEND }, { "enemy", L.PREVIEW_ENEMY },
		{ "elite", rawget(_G, "ELITE") or L.PREVIEW_ENEMY } }, function(value)
		sample = value
		Soon()
	end, 22, { tabs = true })
	choices:SetPoint("TOPLEFT", kicker, "BOTTOMLEFT", 0, -6)
	if choices.Select then choices:Select(sample) end
	preview, skin = ns.Skin.CreateWindow(nil, nil, holder)
	skin.minOpacity = nil -- (the opacity chosen, as it is: the label's look)
	preview:SetPoint("TOPLEFT", choices, "BOTTOMLEFT", 0, -10)
	preview:EnableMouse(false)
	-- (a gold frame around it: a setting of its whole look under the mouse)
	local around = CreateFrame("Frame", nil, holder)
	around:SetPoint("TOPLEFT", preview, "TOPLEFT", -4, 4)
	around:SetPoint("BOTTOMRIGHT", preview, "BOTTOMRIGHT", 4, -4)
	around:SetFrameLevel(preview:GetFrameLevel() + 5)
	edges = ns.Skin.Edges(around, 1, 1, 1, 0)
	for index, line in ipairs(LINES) do
		local text = ns.Skin.CreateText(preview, "GameTooltipText", line[3], line[4], line[5])
		if text.SetWordWrap then text:SetWordWrap(false) end
		texts[index] = text
		-- (a line the setting under the mouse adds or takes away: lit)
		local light = preview:CreateTexture(nil, "ARTWORK")
		light:SetPoint("TOPLEFT", text, "TOPLEFT", -3, 1)
		light:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", 3, -1)
		light:SetColorTexture(ns.Skin.RGB("gold", 0.16))
		light:Hide()
		lights[index] = light
	end
	-- (a foe's health)
	bar = CreateFrame("StatusBar", nil, preview)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.25, 0.75, 0.3)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0.72)
	local barGround = bar:CreateTexture(nil, "BACKGROUND")
	barGround:SetAllPoints()
	barGround:SetColorTexture(0, 0, 0, 0.6)
	preview:Show()
	hidden = ns.Skin.Text(holder, "GameTooltipTextSmall", "muted")
	hidden:SetText(L.PREVIEW_HIDDEN)
	hidden:SetPoint("TOPLEFT", choices, "BOTTOMLEFT", 0, -16)
	hidden:Hide()
	-- As in a fight: what the fight's settings change.
	fight = ns.Skin.Switch(holder, function(self)
		inFight = not inFight
		self:Set(inFight)
		ns.Skin.Play("mark")
		Soon()
	end, "small")
	fightWords = ns.Skin.Text(holder, "GameTooltipText", "text")
	fightWords:SetText(L.PREVIEW_FIGHT)
	fightWords:SetPoint("LEFT", fight, "RIGHT", 8, 0)
	hint = ns.Skin.Text(holder, "GameTooltipTextSmall", "muted")
	hint:SetText(L.PREVIEW_HINT)
	hint:SetPoint("TOPLEFT", fight, "BOTTOMLEFT", 0, -10)
	-- Watches only while the settings window is open (SettingsWindow.lua).
	watcher = CreateFrame("Frame", nil, UIParent)
	watcher:SetScript("OnUpdate", OnUpdate)
	watcher:Hide()
end

function ns.WatchPreview(on)
	if not watcher then return end
	since, signature, focus = CHECK_EVERY, nil, nil
	watcher:SetShown(on and true or false)
	if not on then holder:Hide() end
end
