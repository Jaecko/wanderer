local _, ns = ...
local L = ns.L

-- Raid markers under the mouse, for whoever may place them (in a group;
-- the leader or an assistant in a raid). Hold the key (Key Bindings >
-- Wanderer) over an enemy: the game's eight symbols open in a wheel around
-- the cursor. Let go over one and it is set on that enemy, without
-- targeting it; over the cross, its symbol is taken off.
--
-- Around them, the ground markers: a click on a color, then on the ground,
-- as the game asks. The game keeps those buttons to itself in a fight: the
-- outer ring only shows out of one (the symbols work in a fight).
--
-- A controller: the key held (one of its buttons, chosen in the settings' Keys page) opens the wheel in the middle of
-- the screen for your target, the right stick points at a symbol, in a fight too. Out of one, Wanderer's card opens both
-- rings to stay, gone through with the cross.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local INNER_RADIUS, INNER_ICON = 50, 26
local OUTER_RADIUS, OUTER_ICON = 92, 22
local PICK = 18 -- pixels from the center before a symbol is chosen
local REACH = INNER_RADIUS + INNER_ICON -- further out: the outer ring, no symbol
local RAID_ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_%d"
local CLEAR_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
local DISC = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
-- The ground markers in the game's order, drawn with the symbol of their color.
local GROUND_SYMBOLS = { 6, 4, 3, 7, 1, 2, 5, 8 }
local FADE = 0.12
local atan2 = math.atan2 or math.atan

local wheel, ground -- the symbols (never protected), the ground markers (the game's buttons)
local icons = {} -- slot -> texture; slots 1 to 8 the symbols, 9 the cross
local unit, unitGUID -- who the symbol goes to
local chosen
local pendingBuild = false

-- Allowed to mark: in a group, and leading or assisting in a raid.
local function CanMark()
	if not (IsInGroup and Safe(IsInGroup)) then return false end
	if IsInRaid and Safe(IsInRaid) then
		return (ns.Util.Clean(Safe(UnitIsGroupLeader, "player")) or ns.Util.Clean(Safe(UnitIsGroupAssistant, "player"))) and true or false
	end
	return true
end

-- With a controller: your target, else who you are turned to.
local function PadUnit()
	for _, token in ipairs({ "target", "softenemy" }) do
		if Clean(Safe(UnitExists, token)) then return token, Clean(Safe(UnitGUID, token)) end
	end
end

-- The hovered enemy as a unit that stays valid while the mouse leaves it:
-- your target, or its nameplate; else the hovered unit itself.
local function MarkedUnit()
	if U.UsingPad() then return PadUnit() end
	local guid = Clean(Safe(UnitGUID, "mouseover"))
	if not guid then
		-- (where the game hides the GUIDs, dungeons: the hovered one still, never your target in its place; with
		-- no plate, nobody: "mouseover" would be whoever is under the cursor once the symbol is picked)
		if Clean(Safe(UnitExists, "mouseover")) then
			if Clean(Safe(UnitIsUnit, "mouseover", "target")) then return "target" end
			local plate = U.NameplateFor("mouseover")
			return plate and U.PlateUnit(plate) or nil
		end
		if Clean(Safe(UnitExists, "target")) then return "target", Clean(Safe(UnitGUID, "target")) end
		return
	end
	if guid == Clean(Safe(UnitGUID, "target")) then return "target", guid end
	for _, plate in ipairs(C_NamePlate and Safe(C_NamePlate.GetNamePlates) or {}) do
		local token = U.PlateUnit(plate)
		if token and Clean(Safe(UnitGUID, token)) == guid then return token, guid end
	end
	return "mouseover", guid
end

local stickX, stickY = 0, 0 -- the controller's right stick, while the wheel is shown
local STICK_PICK = 0.5

-- Clockwise from the top, the cross first, as they are drawn: nine slots of 40 degrees.
local function Toward(dx, dy)
	local slot = math.floor(((math.deg(atan2(dx, dy)) + 360 + 20) % 360) / 40)
	return slot == 0 and 9 or slot
end

-- Slot under the cursor: 1 to 8 around the circle, 9 the cross at the top.
local function Slot()
	if wheel.pad then
		-- (the stick let go: the last symbol stays chosen, the key may be let go after it)
		if stickX * stickX + stickY * stickY < STICK_PICK * STICK_PICK then return chosen end
		return Toward(stickX, stickY)
	end
	local x, y = GetCursorPosition()
	local scale = wheel:GetEffectiveScale()
	local cx, cy = wheel:GetCenter()
	if not (cx and cy) then return end
	local dx, dy = x / scale - cx, y / scale - cy
	local distance = math.sqrt(dx * dx + dy * dy)
	if distance < PICK or distance > REACH then return end
	return Toward(dx, dy)
end

local function Highlight()
	for slot, icon in pairs(icons) do
		local on = slot == chosen
		icon:SetSize(on and INNER_ICON * 1.25 or INNER_ICON, on and INNER_ICON * 1.25 or INNER_ICON)
		icon:SetAlpha(unit and (on and 1 or 0.75) or 0.3)
	end
end

local function Place(frame)
	local x, y = GetCursorPosition()
	-- (a point's offsets are in the frame's own scale: the wheel has one)
	local scale = frame:GetEffectiveScale()
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
end

local BuildGround

local function Open()
	if not CanMark() then
		ns.Tell(L.MARKERS_NOT_ALLOWED, { wait = 1 })
		return
	end
	unit, unitGUID = MarkedUnit()
	chosen = nil
	wheel.pad, stickX, stickY = U.UsingPad(), 0, 0
	wheel:SetScale(ns.Skin.Scale())
	if wheel.pad then
		if not unit then ns.Tell(L.MARKERS_PAD_TARGET, { wait = 1 }) end
		wheel:ClearAllPoints()
		wheel:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	else
		Place(wheel)
	end
	wheel:SetAlpha(0)
	wheel:Show()
	Highlight()
	-- The ground markers: the game's own buttons, never touched in a fight.
	if ground and not wheel.pad and not InCombatLockdown() then
		Place(ground)
		for _, button in ipairs(ground.symbols) do button:Hide() end
		ground.shade:Hide()
		ground:Show()
	end
end

local function Close(apply)
	if not wheel:IsShown() then return end
	if apply and chosen and unit then
		-- The same character still (a unit can change hands): its symbol, or none.
		local guid = Clean(Safe(UnitGUID, unit))
		if (unitGUID and guid == unitGUID) or (not unitGUID and Clean(Safe(UnitExists, unit))) then
			Safe(SetRaidTarget, unit, chosen == 9 and 0 or chosen)
		else
			-- (an enemy with no nameplate, left by the mouse on its way to the symbol: the game needs it targeted)
			ns.Tell(L.MARKERS_PAD_TARGET, { wait = 1 })
		end
	end
	wheel:Hide()
	if ground and ground:IsShown() and not InCombatLockdown() then ground:Hide() end
	unit, unitGUID, chosen = nil, nil, nil
end

function Wanderer_Markers(keystate)
	if not wheel then return end
	if keystate == "down" then Open() else Close(true) end
end

local function OnUpdate(self, elapsed)
	local alpha = self:GetAlpha()
	if alpha < 1 then self:SetAlpha(math.min(1, alpha + elapsed / FADE)) end
	local slot = Slot()
	if slot ~= chosen then
		chosen = slot
		Highlight()
	end
end

-- A disc of shade behind a ring, so the symbols read over any ground.
local function Disc(parent, size, alpha)
	local disc = parent:CreateTexture(nil, "BACKGROUND")
	disc:SetTexture(DISC)
	disc:SetVertexColor(0, 0, 0, alpha)
	disc:SetSize(size, size)
	disc:SetPoint("CENTER")
	return disc
end

local function Around(index, count, radius)
	local angle = math.rad((index - 1) * 360 / count)
	return math.sin(angle) * radius, math.cos(angle) * radius
end

-- The ground markers: the game's secure buttons (set on a click, then the
-- ground), one to clear them all. Made out of a fight only.
function BuildGround()
	if ground then return end
	if InCombatLockdown() then
		pendingBuild = true
		return
	end
	pendingBuild = false
	ground = CreateFrame("Frame", "WandererGroundMarkers", UIParent)
	ground:SetSize(OUTER_RADIUS * 2 + OUTER_ICON, OUTER_RADIUS * 2 + OUTER_ICON)
	ground:SetFrameStrata("DIALOG")
	ground:Hide()
	for index = 1, 9 do
		local button = CreateFrame("Button", "WandererGroundMarker" .. index, ground, "SecureActionButtonTemplate")
		button:SetSize(OUTER_ICON, OUTER_ICON)
		button:RegisterForClicks("AnyUp", "AnyDown")
		button:SetAttribute("type", "worldmarker")
		local texture = button:CreateTexture(nil, "ARTWORK")
		texture:SetAllPoints()
		if index <= 8 then
			button:SetAttribute("marker", index)
			button:SetAttribute("action", "set")
			texture:SetTexture(RAID_ICON:format(GROUND_SYMBOLS[index]))
			texture:SetVertexColor(1, 1, 1, 0.9)
		else
			button:SetAttribute("action", "clear")
			texture:SetTexture(CLEAR_ICON)
		end
		-- The ground ones stand on a small dark plate, apart from the symbols.
		local plate = button:CreateTexture(nil, "BACKGROUND")
		plate:SetTexture(DISC)
		plate:SetVertexColor(0, 0, 0, 0.6)
		plate:SetPoint("CENTER")
		plate:SetSize(OUTER_ICON + 8, OUTER_ICON + 8)
		local x, y = Around(index, 9, OUTER_RADIUS)
		button:SetPoint("CENTER", ground, "CENTER", x, y)
		button:SetScript("OnEnter", function(self)
			ns.Skin.ShowTip(self, index > 8 and L.MARKERS_GROUND_CLEAR or U.UsingPad() and L.MARKERS_GROUND_PAD or L.MARKERS_GROUND, "ANCHOR_RIGHT")
		end)
		button:SetScript("OnLeave", function(self) ns.Skin.HideTip(self) end)
		-- (a controller: the rings go once one is taken, the ground is aimed at then)
		button:HookScript("PostClick", function()
			if not U.UsingPad() then return end
			C_Timer.After(0, function() if not InCombatLockdown() then ground:Hide() end end)
		end)
	end
	-- The symbols as buttons, the inner ring: shown with a controller only (the mouse has the wheel).
	ground.symbols = {}
	for slot = 1, 9 do
		local button = CreateFrame("Button", nil, ground)
		button:SetSize(INNER_ICON, INNER_ICON)
		local texture = button:CreateTexture(nil, "ARTWORK")
		texture:SetAllPoints()
		texture:SetTexture(slot == 9 and CLEAR_ICON or RAID_ICON:format(slot))
		button:SetPoint("CENTER", ground, "CENTER", Around(slot == 9 and 1 or slot + 1, 9, INNER_RADIUS))
		button.padFirst = slot == 8 or nil
		button:SetScript("OnClick", function()
			local token = PadUnit()
			if not token then
				ns.Skin.Play("refuse")
				return ns.Tell(L.MARKERS_PAD_TARGET)
			end
			ns.Skin.Play("click")
			Safe(SetRaidTarget, token, slot == 9 and 0 or slot)
			ground:Hide()
		end)
		button:SetScript("OnEnter", function(self)
			local name = slot < 9 and _G["RAID_TARGET_" .. slot] or L.MARKERS_PAD_NONE
			local token = PadUnit()
			ns.Skin.ShowTip(self, { name or "", token and Clean(Safe(UnitName, token)) or L.MARKERS_PAD_TARGET }, "ANCHOR_RIGHT")
		end)
		button:SetScript("OnLeave", function(self) ns.Skin.HideTip(self) end)
		ground.symbols[slot] = button
	end
	ground.shade = Disc(ground, OUTER_RADIUS * 2 + OUTER_ICON + 16, 0.55)
	ns.Skin.PadWindow(ground, { anySize = true })
end

-- Both rings, to stay, for a controller: from Wanderer's card, out of a fight.
function ns.CanMark() return CanMark() end
function ns.PadMarkers()
	if InCombatLockdown() then return ns.Tell(L.PLACING_COMBAT, { wait = 1 }) end
	if not CanMark() then return ns.Tell(L.MARKERS_NOT_ALLOWED, { wait = 1 }) end
	BuildGround()
	if not ground then return end
	for _, button in ipairs(ground.symbols) do button:Show() end
	ground.shade:Show()
	ground:SetScale(ns.Skin.Scale())
	ground:ClearAllPoints()
	ground:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	ground:Show()
end

function ns.InitMarkers()
	wheel = CreateFrame("Frame", "WandererMarkers", UIParent)
	wheel:SetSize(REACH * 2, REACH * 2)
	wheel:SetFrameStrata("TOOLTIP")
	wheel:EnableMouse(false)
	wheel:Hide()
	Disc(wheel, INNER_RADIUS * 2 + INNER_ICON + 12, 0.55)
	for slot = 1, 9 do
		local icon = wheel:CreateTexture(nil, "ARTWORK")
		icon:SetSize(INNER_ICON, INNER_ICON)
		icon:SetTexture(slot == 9 and CLEAR_ICON or RAID_ICON:format(slot))
		-- The cross on top, the symbols clockwise after it.
		local x, y = Around(slot == 9 and 1 or slot + 1, 9, INNER_RADIUS)
		icon:SetPoint("CENTER", wheel, "CENTER", x, y)
		icons[slot] = icon
	end
	wheel:SetScript("OnUpdate", OnUpdate)
	-- (a controller's right stick, heard only while the wheel is shown; asked for out of a fight, then kept)
	pcall(wheel.SetScript, wheel, "OnGamePadStick", function(_, which, x, y)
		if which ~= "Right" or not wheel.pad then return true end
		stickX, stickY = x or 0, y or 0
		return false
	end)
	local function Listen() if wheel.EnableGamePadStick then wheel:EnableGamePadStick(true) end end
	if InCombatLockdown() then U.AfterFight("markersStick", Listen) else Listen() end
	BuildGround()
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_REGEN_DISABLED")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" then
			-- Still allowed at this very moment: the ground ring goes before the fight locks it.
			if ground and ground:IsShown() then ground:Hide() end
		elseif pendingBuild then
			BuildGround()
		end
	end)
end
