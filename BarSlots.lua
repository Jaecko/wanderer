local _, ns = ...

-- The action bar slots, lighter (options, page Action bars): the frame around
-- each button and the background of its slot, each to its own opacity (0:
-- gone); the icons on them stay exactly as the game shows them. At 100 %
-- nothing is touched at all.
-- Never during a fight: what the game redraws meanwhile is set again after.

local BARS = { -- the game's buttons, by the name of their first one, and how many
	{ "ActionButton", 12 }, { "MultiBarBottomLeftButton", 12 }, { "MultiBarBottomRightButton", 12 },
	{ "MultiBarRightButton", 12 }, { "MultiBarLeftButton", 12 }, { "MultiBar5Button", 12 },
	{ "MultiBar6Button", 12 }, { "MultiBar7Button", 12 }, { "StanceButton", 10 }, { "PetActionButton", 10 },
	{ "MultiCastActionButton", 12 }, -- (a shaman's totem bar)
}
local PARTS = { NormalTexture = "border", SlotBackground = "background", SlotArt = "background" }

local hooked = setmetatable({}, { __mode = "k" })
local applied -- the opacities last set ({ border, background }), nil: the game's own

local function Wanted()
	local db = ns.db
	local bars = db and db.enabled and db.bars
	local function Value(key) return bars and math.max(0, math.min(100, bars[key] or 100)) / 100 or 1 end
	return { border = Value("border"), background = Value("background") }
end

local function Paint(button, alphas)
	for key, kind in pairs(PARTS) do
		local part = button[key]
		if key == "NormalTexture" and button.GetNormalTexture then part = button:GetNormalTexture() or part end
		if part and part.SetAlpha then part:SetAlpha(alphas[kind]) end
	end
end

local function EachButton(fn)
	for _, bar in ipairs(BARS) do
		for i = 1, bar[2] do
			local button = _G[bar[1] .. i]
			if button then fn(button) end
		end
	end
end

function ns.RefreshBarSlots()
	if InCombatLockdown() then return end
	local alphas = Wanted()
	local untouched = alphas.border >= 1 and alphas.background >= 1
	if untouched and applied == nil then return end -- the game's own: untouched
	EachButton(function(button)
		Paint(button, alphas)
		-- The game redraws a button's art now and then: set again right after.
		if not hooked[button] and button.UpdateButtonArt then
			hooked[button] = true
			hooksecurefunc(button, "UpdateButtonArt", function(self)
				if applied and not InCombatLockdown() then Paint(self, applied) end
			end)
		end
	end)
	applied = not untouched and alphas or nil
end

function ns.InitBarSlots()
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
	events:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
	events:RegisterEvent("PET_BAR_UPDATE")
	ns.Util.Hear(events, { "PLAYER_TOTEM_UPDATE", "EDIT_MODE_LAYOUTS_UPDATED" })
	local soon = ns.Util.Debounce(0, function() ns.RefreshBarSlots() end)
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_ENTERING_WORLD" then ns.RefreshTotemBar() end
		if event == "PLAYER_TOTEM_UPDATE" or event == "EDIT_MODE_LAYOUTS_UPDATED" or event == "PLAYER_ENTERING_WORLD" then
			C_Timer.After(0, ns.PlaceTotems)
		end
		if event ~= "PLAYER_ENTERING_WORLD" and event ~= "PLAYER_REGEN_ENABLED" and applied == nil then return end
		-- Out of a fight or a loading screen: at once; slot changes: once for many.
		if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" then return ns.RefreshBarSlots() end
		soon()
	end)
end

-- The shaman's bar of totem shortcuts (the game's MultiCastActionBarFrame) hidden (bars.hideTotems): the game gives
-- no way to (its Edit Mode has no setting for it). Out of a fight only, the bar being protected: put under a hidden
-- frame of ours, given back to its own parent when shown again. The totems down stay in the game's own buttons under your frame (TotemFrame).
local totemHolder, totemParent
function ns.RefreshTotemBar()
	local bar = _G.MultiCastActionBarFrame
	if not (bar and bar.SetParent) then return end
	if InCombatLockdown() then return ns.Util.AfterFight("totemBar", ns.RefreshTotemBar) end
	local hide = ns.db and ns.db.enabled and ns.db.bars and ns.db.bars.hideTotems
	if hide then
		if not totemHolder then
			totemHolder = CreateFrame("Frame")
			totemHolder:Hide()
		end
		if bar:GetParent() ~= totemHolder then
			totemParent = bar:GetParent()
			pcall(bar.SetParent, bar, totemHolder)
		end
	elseif totemHolder and bar:GetParent() == totemHolder then
		pcall(bar.SetParent, bar, totemParent or UIParent)
	end
end

-- The buttons of your totems down (the game's TotemFrame, in its strip under your frame): under your cast bar, never on
-- it. The game lowers its own cast bar under them when it is locked to your frame, and knows nothing of ours, nor of its
-- own put there in Edit Mode: the strip goes under these. Its place given back when none is there. Only the strip
-- is moved, the buttons left alone (a right click on one is the game's own act).
local TOTEM_GAP = 4
local TOTEM_LEFT = 22 -- (the strip's own margin, then a button's, before the first picture)
local CAST_WORDS = 14 -- (the name of the spell, under the game's bar)
local gameSpot, placing, placedUnder

-- The cast bar the strip would cover: ours under your composition, else the game's standing free across your frame's foot.
local function CastOverTotems(player)
	local U = ns.Util
	local Clean, Safe = U.Clean, U.Safe
	if not (ns.db and ns.db.enabled) then return nil end
	local block = ns.UnitFramesPlayerBlock
	if block and block.castRow and ns.UnitFramesLines() then return block.castRow, true end
	local cast = _G.PlayerCastingBarFrame
	if type(cast) ~= "table" or U.EditModeOpen() or Clean(rawget(cast, "attachedToPlayerFrame")) then return nil end
	local function Box(frame)
		local scale, left, bottom, width, height = Clean(Safe(frame.GetEffectiveScale, frame)), Safe(frame.GetRect, frame)
		left, bottom, width, height = Clean(left), Clean(bottom), Clean(width), Clean(height)
		if not (type(scale) == "number" and type(left) == "number" and type(bottom) == "number" and type(width) == "number"
			and type(height) == "number") then return nil end
		return left * scale, bottom * scale, (left + width) * scale, (bottom + height) * scale, scale
	end
	local left, bottom, right, top = Box(cast)
	local frameLeft, foot, frameRight, _, scale = Box(player)
	if not (left and frameLeft) then return nil end
	-- (the strip: from 25 over the frame's foot to 15 under it)
	if right > frameLeft and left < frameRight and top > foot - 15 * scale and bottom < foot + 25 * scale then return cast, false end
	return nil
end

function ns.PlaceTotems()
	local strip, player = _G.PlayerBottomManagedFrameContainer, _G.PlayerFrame
	local _, class = UnitClass("player")
	if class ~= "SHAMAN" or not (_G.TotemFrame and strip and strip.SetPoint and player) then return end
	local under, ours = CastOverTotems(player)
	if under == placedUnder then return end
	if InCombatLockdown() and strip.IsProtected and strip:IsProtected() then return ns.Util.AfterFight("totems", ns.PlaceTotems) end
	if not gameSpot then
		gameSpot = { strip:GetPoint(1) }
		if not gameSpot[1] then gameSpot = { "TOP", player, "BOTTOM", 30, 25 } end
		-- (put back by the game, a vehicle left: kept, and ours again)
		hooksecurefunc(strip, "SetPoint", function(_, ...)
			if placing then return end
			gameSpot, placedUnder = { ... }, false
			ns.PlaceTotems()
		end)
	end
	placing, placedUnder = true, under
	strip:ClearAllPoints()
	if not under then
		strip:SetPoint(unpack(gameSpot))
	elseif ours then
		strip:SetPoint("TOPLEFT", under, "BOTTOMLEFT", -TOTEM_LEFT, -TOTEM_GAP)
	else
		strip:SetPoint("TOP", under, "BOTTOM", 0, -CAST_WORDS)
	end
	placing = false
end

-- Which bars show (2 to 8), as the game's own options page sets them: each character's, kept by the game. What was
-- just chosen is remembered a moment (the game does the same): the server sends the bars back a little later,
-- and a second choice made meanwhile must not undo the first. Never during a fight (the bars are the game's
-- protected frames).
local TOGGLES_FRESH = 10 -- seconds a choice is trusted over what the game says
local toggles, togglesAt = nil, -100

local function Toggles()
	if toggles and GetTime() - togglesAt <= TOGGLES_FRESH then return toggles end
	if not GetActionBarToggles then return {} end
	return { GetActionBarToggles() }
end

-- Bar 2 to 8 shown (index 1 to 7 of the game's list).
function ns.ActionBarShown(index)
	return Toggles()[index] and true or false
end

function ns.SetActionBarShown(index, shown)
	if not SetActionBarToggles then return false end
	if InCombatLockdown() then
		ns.Tell(ns.L.SETTINGS_KEY_COMBAT, { wait = 1 })
		return false
	end
	toggles = Toggles()
	for at = 1, 8 do toggles[at] = toggles[at] and true or false end
	toggles[index] = shown and true or false
	togglesAt = GetTime()
	if not pcall(SetActionBarToggles, unpack(toggles)) then return false end
	-- (the game shows or hides its bars only when it lays them out again, as its own options do after a change:
	-- without it the choice is kept but the bars wait for the next loading screen)
	-- (the bars read the game's settings, PROXY_SHOW_ACTIONBAR_2 to 8: told too when they did not follow)
	local settings = rawget(_G, "Settings")
	local proxy = "PROXY_SHOW_ACTIONBAR_" .. (index + 1)
	if settings and settings.GetValue and settings.SetValue then
		local ok, now = pcall(settings.GetValue, proxy)
		if ok and now ~= nil and (now and true or false) ~= toggles[index] then pcall(settings.SetValue, proxy, toggles[index]) end
	end
	local update = rawget(_G, "MultiActionBar_Update")
	if update then pcall(update) end
	return true
end

-- The game forcing which bars show (some of its rules): nothing to choose then.
function ns.ActionBarsForced()
	local rules = _G.C_GameRules
	return rules and rules.IsMultiActionBarVisibilityForced and ns.Util.Safe(rules.IsMultiActionBarVisibilityForced) and true or false
end
