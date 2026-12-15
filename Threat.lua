local _, ns = ...
local L = ns.L

-- Threat: a small frame of Wanderer's on the left of your target's block (and one for your focus) that says your
-- share of its threat, "Threat 78 %": 100 % is a monster on you or about to be. Shown all through a fight as soon as
-- you are on that monster's list, alone as in a group; hidden otherwise (out of a fight, a friend, a dead one, no
-- threat, a conversation scene). Only the text takes a color (calm, about to take it, on you: for a tank the
-- other way round), through the colour vision; never the health bar.
-- The left of the block, because the rest is taken: the name and the buffs over it, the cast and the target's
-- target under it. Movable with the other pieces (Place.lua).
-- (Before 2026-12-15: the health bar of a monster in a fight in three colors; then the game's own number frame,
-- hidden when you are alone. Both replaced at a player's request.)

local U = ns.Util
local Safe, Clean, IsSecret = U.Safe, U.Clean, U.IsSecret

local WIDTH, HEIGHT = 124, 26 -- fixed: a hidden (secret) number cannot be measured
local MIN_FONT = 12
local CHECK_EVERY = 0.3
local WARN_FROM = 70 -- percent: about to take it
local UNITS = { "target", "focus" }
local LABELS = { target = "PLACING_THREAT", focus = "PLACING_THREAT_FOCUS" }

local pieces = {} -- unit -> { frame, skin, text, key }
local ticker, listener

local function On()
	local db = ns.db
	return db and db.enabled and db.threat and db.threat.number and true or false
end

local function Key(unit) return unit == "focus" and "threatFocus" or "threatTarget" end

-- The state of a unit's threat: nil (nothing to show), else { status = 0..3 or nil (hidden), percent = a number, a
-- hidden value or nil }.
local function Read(unit)
	if not (On() and not ns.sceneActive) then return nil end
	if not (InCombatLockdown() or Clean(Safe(UnitAffectingCombat, "player"))) then return nil end
	if not Clean(Safe(UnitExists, unit)) then return nil end
	if Clean(Safe(UnitCanAttack, "player", unit)) ~= true or Clean(Safe(UnitIsDeadOrGhost, unit)) then return nil end
	local _, status, percent = Safe(UnitDetailedThreatSituation, "player", unit)
	-- (not on its list: nothing; a hidden value is there, and never compared, even to nil)
	if not IsSecret(status) and status == nil then return nil end
	return { status = Clean(status), percent = percent }
end

-- The color of the text by what it says: nil keeps the calm one. Hidden status: neutral. Counted from a plain
-- percent only; a hidden one is never compared.
local function Kind(state)
	local status, percent = state.status, state.percent
	if type(status) ~= "number" then return nil end
	if Clean(Safe(UnitGroupRolesAssigned, "player")) == "TANK" then
		if status >= 2 then return "good" end
		return status == 1 and "warn" or "bad"
	end
	if status >= 2 then return "bad" end
	if status == 1 then return "warn" end
	if type(percent) == "number" and not IsSecret(percent) and percent >= WARN_FROM then return "warn" end
	return nil
end

-- Where it stands: the left of the target's block, its middle at the block's (the game's frame or the Wanderer
-- block, UnitFrames.lua); a place chosen (Place.lua) wins. False: no frame to stand by.
local function Lay(unit, piece)
	local frame = piece.frame
	local _, _, _, _, chosen = ns.PlaceSpot(piece.key)
	if chosen then return ns.PlaceApply(piece.key, frame) end
	local shown = ns.UnitFrameAnchor(unit)
	if not shown then return false end
	local region, gap, down
	if ns.UnitFramesLeftOf then region, gap, down = ns.UnitFramesLeftOf(shown) end
	frame:ClearAllPoints()
	if region then
		frame:SetPoint("RIGHT", region, "LEFT", -gap, down or 0)
	else
		-- (a unit frames addon's: against its left edge)
		frame:SetPoint("RIGHT", shown, "LEFT", -4, 0)
	end
	return true
end

local function Hide(piece)
	if piece.frame:IsShown() then piece.frame:Hide() end
	piece.text:SetText("")
end

local function Show(unit, piece, state)
	if not Lay(unit, piece) then return Hide(piece) end
	local r, g, b
	local kind = Kind(state)
	if kind then r, g, b = ns.Skin.BarRGB(kind) else r, g, b = ns.Skin.RGB("text") end
	piece.text:SetTextColor(r, g, b)
	-- (the number written by the game's own text method: a hidden value is shown, never read)
	local percent = state.percent
	if type(percent) == "number" and not IsSecret(percent) then percent = math.max(0, math.min(100, percent)) end
	local ok = (IsSecret(percent) or percent ~= nil) and pcall(piece.text.SetFormattedText, piece.text, L.THREAT_WORD .. " %.0f %%", percent)
	-- (refused: the state only, by its color)
	if not ok then piece.text:SetText(L.THREAT_WORD) end
	piece.frame:SetScale(ns.Skin.Scale())
	if not piece.frame:IsShown() then piece.frame:Show() end
end

local function Anyone()
	for _, unit in ipairs(UNITS) do
		local piece = pieces[unit]
		if piece and piece.frame:IsShown() then return true end
	end
	return false
end

local function Update(unit)
	local piece = pieces[unit]
	if not piece then return end
	local state = Read(unit)
	local was = piece.frame:IsShown()
	if state then Show(unit, piece, state) else Hide(piece) end
	if was ~= piece.frame:IsShown() and unit == "target" and ns.RefreshTargetInfo then ns.RefreshTargetInfo() end
	if ticker then ticker:SetShown(Anyone()) end
end

local function UpdateAll()
	for _, unit in ipairs(UNITS) do Update(unit) end
end

-- A new target or focus: nothing of the one before stays (hidden and its words wiped first).
local function Changed(unit)
	local piece = pieces[unit]
	if piece then Hide(piece) end
	Update(unit)
end

-- Your threat frames laid again (a click, a profile, the colour vision, a place chosen).
function ns.RefreshThreat()
	if listener then UpdateAll() end
end

local function Make(unit)
	local frame, skin = ns.Skin.CreateWindow("WandererThreat" .. (unit == "focus" and "Focus" or "Target"), "MEDIUM", nil, true)
	frame:EnableMouse(false)
	frame:SetSize(WIDTH, HEIGHT)
	local text = ns.Skin.CreateText(frame, "GameTooltipText", ns.Skin.RGB("text"))
	local file, size, flags = Safe(text.GetFont, text)
	size = Clean(size)
	if file and type(size) == "number" and size < MIN_FONT then pcall(text.SetFont, text, file, MIN_FONT, flags or "") end
	text:SetPoint("CENTER")
	text:SetJustifyH("CENTER")
	if text.SetWordWrap then text:SetWordWrap(false) end
	skin:Layout()
	pieces[unit] = { frame = frame, skin = skin, text = text, key = Key(unit) }
	ns.Placeable({
		key = Key(unit), label = function() return L[LABELS[unit]] end, frame = frame, size = { WIDTH, HEIGHT }, live = false,
		scale = function() return ns.Skin.Scale() end, enabled = On,
		default = function()
			-- (against the screen: where the frame stands now when there is one)
			local shown = ns.UnitFrameAnchor(unit)
			local region = shown and ns.UnitFramesLeftOf and ns.UnitFramesLeftOf(shown) or shown
			local left = region and tonumber(Clean(Safe(region.GetLeft, region)))
			local middle = region and tonumber(Clean(select(2, Safe(region.GetCenter, region))))
			if left and middle then return { "RIGHT", "BOTTOMLEFT", left - 4, middle } end
			return { "LEFT", "LEFT", 20, unit == "focus" and -40 or 0 }
		end,
	})
end

function ns.InitThreat()
	for _, unit in ipairs(UNITS) do Make(unit) end
	ns.Skin.OnColorMode(ns.RefreshThreat)
	listener = CreateFrame("Frame")
	for _, event in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED",
		"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
		listener:RegisterEvent(event)
	end
	listener:SetScript("OnEvent", function(_, event, unit)
		if event == "PLAYER_TARGET_CHANGED" then return Changed("target") end
		if event == "PLAYER_FOCUS_CHANGED" then return Changed("focus") end
		-- (a threat event of another unit, a plate or a party member: not ours)
		if unit ~= nil and unit ~= "target" and unit ~= "focus" and unit ~= "player"
			and (event == "UNIT_THREAT_LIST_UPDATE" or event == "UNIT_THREAT_SITUATION_UPDATE") then return end
		UpdateAll()
	end)
	-- (checked a little while it shows only: a change of list in a fight is not always told)
	ticker = CreateFrame("Frame")
	ticker:Hide()
	local since = 0
	ticker:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < CHECK_EVERY then return end
		since = 0
		UpdateAll()
	end)
end
