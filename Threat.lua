local _, ns = ...
local L = ns.L

-- Threat: a bar along the very top of your target's health bar, as wide as it (and one for your focus): its fill and its
-- number say your threat, "Threat  78 %", a fine mark stands at 100. Not on you: your share, against who holds it (the monster turns a little past 100 %, the game's
-- rule); on you: your lead over the next, 128 % and more, never cut at 100. Shown all through a fight as soon as you
-- are on that monster's list, alone (100 %) as in a group; hidden otherwise (out of a fight, a friend, a dead one, no
-- threat, a conversation scene). Only this bar takes a color (calm, about to take it, on you: for a tank the other
-- way round), through the colour vision; never the health bar. Movable with the other pieces (Place.lua).
-- (Before 2026-12-15: the health bar of a monster in a fight in three colors; then the game's own number frame,
-- hidden when you are alone. Both replaced at a player's request.)

local U = ns.Util
local Safe, Clean, IsSecret = U.Safe, U.Clean, U.IsSecret

local HEIGHT = 14
local ALONE_WIDTH = 150 -- moved away by you: no bar to be as wide as
local WORD_FROM = 100 -- narrower (the game's art: the portrait): the number alone
local FULL = 130 -- percent: where a monster surely turns, whoever you are; more is a full bar, the number says it
local FONT, WORD_FONT = 11, 10
local PAD = 5
local INK = { 0.035, 0.035, 0.045 }
local CALM = { 0.52, 0.56, 0.62 } -- no meaning yet: a quiet steel
local FLAT = "Interface\\Buttons\\WHITE8X8"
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
	local holds, status, _, percent = Safe(UnitDetailedThreatSituation, "player", unit)
	-- (not on its list: nothing; a hidden value is there, and never compared, even to nil)
	if not IsSecret(status) and status == nil then return nil end
	-- (on you: your lead over the next, as the game's own number; nobody after you: 100)
	if Clean(holds) == true then
		local lead = Safe(UnitThreatPercentageOfLead, "player", unit)
		local alone = not (Clean(Safe(IsInGroup)) or Clean(Safe(UnitExists, "pet")))
		if not alone and IsSecret(lead) then
			percent = lead
		elseif not alone and type(lead) == "number" and not IsSecret(lead) and lead > 0 then
			percent = lead
		else
			percent = 100
		end
	end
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

-- Where it stands: inside the frame, along the top edge of the health bar (UnitFrames.lua says the spot of each look); a place
-- chosen (Place.lua) wins. False: no frame to stand in.
local function Lay(unit, piece)
	local frame = piece.frame
	local _, _, _, _, chosen = ns.PlaceSpot(piece.key)
	if chosen then
		frame:SetScale(ns.Skin.Scale())
		frame:SetSize(ALONE_WIDTH, HEIGHT)
		piece.word:Show()
		return ns.PlaceApply(piece.key, frame)
	end
	local shown = ns.UnitFrameAnchor(unit)
	if not shown then return false end
	-- (a unit frames addon's: the top of its own frame)
	local region = ns.UnitFramesThreatSpot and ns.UnitFramesThreatSpot(shown) or shown
	frame:ClearAllPoints()
	-- (its size against the bar's own scale: the two edges meet to the pixel)
	local of = region.GetEffectiveScale and region or (region.GetParent and region:GetParent())
	local theirs, whole = of and Clean(Safe(of.GetEffectiveScale, of)), Clean(Safe(UIParent.GetEffectiveScale, UIParent))
	if type(theirs) == "number" and type(whole) == "number" and theirs > 0 and whole > 0 then frame:SetScale(theirs / whole) end
	frame:SetHeight(HEIGHT)
	frame:SetPoint("TOPLEFT", region, "TOPLEFT", 0, 0)
	frame:SetPoint("TOPRIGHT", region, "TOPRIGHT", 0, 0)
	local wide = rawget(region, "wandererWidth") or Clean(Safe(region.GetWidth, region))
	piece.word:SetShown(type(wide) ~= "number" or wide >= WORD_FROM)
	return true
end

local function Hide(piece)
	if piece.frame:IsShown() then piece.frame:Hide() end
	piece.text:SetText("")
	piece.bar:SetValue(0)
end

local function Show(unit, piece, state)
	if not Lay(unit, piece) then return Hide(piece) end
	local r, g, b
	local kind = Kind(state)
	if kind then r, g, b = ns.Skin.BarRGB(kind) else r, g, b = CALM[1], CALM[2], CALM[3] end
	piece.bar:SetStatusBarColor(r, g, b)
	-- (the number and the fill given to the game as they are: a hidden value is shown, never read)
	local percent = state.percent
	local known = IsSecret(percent) or type(percent) == "number"
	if not IsSecret(percent) and type(percent) == "number" then percent = math.max(0, percent) end
	local ok = known and pcall(piece.text.SetFormattedText, piece.text, "%.0f %%", percent)
	-- (refused: the state only, by its color, on a full bar)
	if not ok then piece.text:SetText("") end
	if not (known and pcall(piece.bar.SetValue, piece.bar, percent)) then piece.bar:SetValue(FULL) end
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
	-- (a plain bar, not a window: it lives inside the health bar)
	local frame = CreateFrame("Frame", "WandererThreat" .. (unit == "focus" and "Focus" or "Target"), UIParent)
	frame:SetFrameStrata("MEDIUM")
	frame:Hide()
	frame:EnableMouse(false)
	frame:SetSize(ALONE_WIDTH, HEIGHT)
	local ground = frame:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(INK[1], INK[2], INK[3], 1)
	-- The fill, the last pixel row left to the ink: a clean line between the two bars.
	local bar = CreateFrame("StatusBar", nil, frame)
	bar:SetPoint("TOPLEFT")
	bar:SetPoint("BOTTOMRIGHT", 0, 1)
	bar:SetStatusBarTexture(FLAT)
	bar:SetMinMaxValues(0, FULL)
	bar:SetValue(0)
	bar:EnableMouse(false)
	-- (a soft light along its top, a soft shade along its foot: some depth, no shine)
	local light = bar:CreateTexture(nil, "OVERLAY")
	light:SetPoint("TOPLEFT")
	light:SetPoint("TOPRIGHT")
	light:SetHeight(1)
	light:SetColorTexture(1, 1, 1, 0.16)
	local shade = bar:CreateTexture(nil, "OVERLAY")
	shade:SetPoint("BOTTOMLEFT")
	shade:SetPoint("BOTTOMRIGHT")
	shade:SetHeight(HEIGHT / 2 - 1)
	shade:SetColorTexture(0, 0, 0, 0.18)
	-- The mark at 100: placed by a second bar, unseen, whose fill ends there (no measure of ours needed).
	local ruler = CreateFrame("StatusBar", nil, bar)
	ruler:SetAllPoints()
	ruler:SetStatusBarTexture(FLAT)
	ruler:SetStatusBarColor(0, 0, 0, 0)
	ruler:SetMinMaxValues(0, FULL)
	ruler:SetValue(100)
	ruler:EnableMouse(false)
	local mark = ruler:CreateTexture(nil, "OVERLAY")
	mark:SetWidth(1)
	local edge = ruler:GetStatusBarTexture() or ruler
	mark:SetPoint("TOP", edge, "TOPRIGHT", 0, 0)
	mark:SetPoint("BOTTOM", edge, "BOTTOMRIGHT", 0, 0)
	mark:SetColorTexture(1, 1, 1, 0.55)
	-- The words: what it is on the left, quiet; the number on the right.
	local over = CreateFrame("Frame", nil, ruler)
	over:SetAllPoints()
	local function Words(size, alpha)
		local words = ns.Skin.CreateText(over, "GameTooltipText", 1, 1, 1)
		local file = Safe(words.GetFont, words)
		if file then pcall(words.SetFont, words, file, size, "") end
		words:SetTextColor(1, 1, 1, alpha)
		words:SetShadowColor(0, 0, 0, 1)
		words:SetShadowOffset(1, -1)
		if words.SetWordWrap then words:SetWordWrap(false) end
		return words
	end
	local text, word = Words(FONT, 1), Words(WORD_FONT, 0.85)
	word:SetText(L.THREAT_WORD)
	word:SetPoint("LEFT", PAD, 0)
	word:SetJustifyH("LEFT")
	text:SetPoint("RIGHT", -PAD, 0)
	text:SetJustifyH("RIGHT")
	pieces[unit] = { frame = frame, bar = bar, text = text, word = word, key = Key(unit) }
	ns.Placeable({
		key = Key(unit), label = function() return L[LABELS[unit]] end, frame = frame, size = { ALONE_WIDTH, HEIGHT }, live = false,
		scale = function() return ns.Skin.Scale() end, enabled = On,
		default = function()
			-- (against the screen: where the frame stands now when there is one)
			local shown = ns.UnitFrameAnchor(unit)
			local region = shown and ns.UnitFramesThreatSpot and ns.UnitFramesThreatSpot(shown) or shown
			local top = region and tonumber(Clean(Safe(region.GetTop, region)))
			local middle = region and tonumber(Clean((Safe(region.GetCenter, region))))
			if top and middle then return { "TOP", "BOTTOMLEFT", middle, top } end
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
