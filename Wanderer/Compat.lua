local _, ns = ...
local L = ns.L

-- Who does one of Wanderer's jobs: Wanderer, or a module of the family that takes it over (the Training module's
-- trainer window, the Maps module's flight name, the Quests module's list). Never another addon: since 2026-12-15 Wanderer
-- takes its place whatever else is loaded, and its own options alone turn a thing off.
-- Wanderer also offers its launchers to the addons that show launchers (LibDataBroker), only when one of them
-- brought that library: nothing is shipped for it.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local function Loaded(addon)
	local check = C_AddOns and C_AddOns.IsAddOnLoaded
	return check and Clean(Safe(check, addon)) and true or false
end
ns.IsAddOnLoaded = Loaded

-- Wanderer's jobs a module of the family may do in its place (its spec.takes, see RegisterModule):
-- text, the option's line when only part of the job goes to it.
local FAMILY = { trainerWindow = {}, flightCard = { text = "COMPAT_FLIGHT_CARD_LEFT" }, trackerLook = {} }

-- The module of the family doing a job now (its spec), or nil. Its callback is a settings read, pcalled.
function ns.FamilyTaker(feature)
	for _, module in ipairs(ns.LOADED or {}) do
		local takes = type(module.takes) == "table" and module.takes[feature]
		if type(takes) == "function" then
			local ok, on = pcall(takes)
			if ok and on then return module end
		end
	end
	return nil
end

-- The module doing this job now (its name as shown), or nil: Wanderer's to do.
function ns.Yields(feature)
	local taker = ns.FamilyTaker(feature)
	return taker and (ns.ModuleName(taker.key) or taker.title or taker.addon) or nil
end

-- The muted line of an option whose job a module does, or nil.
function ns.YieldText(feature)
	local name = ns.Yields(feature)
	if not name then return nil end
	return L[FAMILY[feature] and FAMILY[feature].text or "COMPAT_DONE_BY"]:format(name)
end

-- The settings page of the module of the family doing a job now ("module:training"), or nil.
function ns.YieldPage(feature)
	local taker = ns.FamilyTaker(feature)
	return taker and type(taker.key) == "string" and ("module:" .. taker.key) or nil
end

-- Launchers for the bars of other addons ----------------------------------------------------------------------

local published = false

local function Broker()
	local broker = U.Library("LibDataBroker-1.1")
	return broker and broker.NewDataObject and broker or nil
end

local function Publish(broker, name, object)
	pcall(broker.NewDataObject, broker, name, object)
end

-- A launcher's tip through the kit, on the screen's side of its button (a minimap button on the right: the tip on
-- its left). lines: Skin.ShowTip's, or a function giving them.
local function LauncherTip(lines)
	return function(frame)
		local x = frame and frame.GetCenter and frame:GetCenter()
		if x then x = x * frame:GetEffectiveScale() end
		local wide = UIParent and UIParent:GetWidth() * UIParent:GetEffectiveScale() or 0
		ns.Skin.ShowTip(frame, lines, (x and wide > 0 and x > wide / 2) and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
	end
end

local function LauncherLeave(frame) ns.Skin.HideTip(frame) end

-- Wanderer's own launcher: the menu (left click), the options (right click). The one object the minimap button of
-- LibDBIcon (Minimap.lua) and the bars of other addons share; nil without LibDataBroker.
function ns.WandererLauncher()
	local broker = Broker()
	if not broker then return nil end
	local known = broker.GetDataObjectByName and broker:GetDataObjectByName("Wanderer")
	if known then return known end
	return broker:NewDataObject("Wanderer", {
		type = "launcher", label = L.ADDON_TITLE, icon = ns.ICON,
		OnClick = function(frame, button)
			if button == "RightButton" then ns.ToggleOptions() else ns.ShowMenu(frame) end
		end,
		OnEnter = LauncherTip(function()
			local r, g, b = ns.Skin.RGB("muted")
			return { L.ADDON_TITLE, L.MINIMAP_PRESET:format(L["PRESET_" .. ns.db.preset:upper()]), { L.MINIMAP_HINT, r, g, b } }
		end),
		OnLeave = LauncherLeave,
	})
end

-- A module's window by its module's name; a part's (the quests' window) by its own, two never named alike.
local function LauncherName(module)
	local known = ns.ModuleOf(module.key)
	return not (known and known.within) and ns.ModuleName(known) or module.title or module.addon
end

-- Wanderer's menu, and each module's window, as launchers (only once LibDataBroker is there).
function ns.PublishLaunchers()
	local broker = not published and Broker()
	if not broker then return false end
	published = true
	ns.WandererLauncher()
	for _, module in ipairs(ns.LOADED) do
		if type(module.launcher) == "table" and type(module.addon) == "string" then
			Publish(broker, module.addon, {
				type = "launcher", label = "Wanderer: " .. LauncherName(module), icon = U.ModuleIcon(module.addon) or ns.ICON,
				OnClick = function()
					local launcher = ns.LauncherOf(module)
					if launcher then launcher.open() else ns.OpenOptions() end
				end,
				OnEnter = LauncherTip(function()
					local launcher = ns.LauncherOf(module)
					local lines = { LauncherName(module) }
					if not launcher then
						local r, g, b = ns.Skin.RGB("muted")
						lines[2] = { L.COMPAT_LAUNCHER_OFF, r, g, b }
					elseif launcher.label ~= module.title then lines[2] = launcher.label end
					return lines
				end),
				OnLeave = LauncherLeave,
			})
		end
	end
	return true
end

-- Addons known to do visibly the same as a part of Wanderer or of its family: told once, nothing is turned off or
-- greyed. name: how it is called to you; folders: how the game names it; needs: the addon of the family it doubles
-- (none: Wanderer's own).
local DOUBLES = {
	{ name = "ElvUI", folders = { "ElvUI" }, needs = "WandererBags" },
	{ name = "Bagnon", folders = { "Bagnon" }, needs = "WandererBags" },
	{ name = "Baganator", folders = { "Baganator" }, needs = "WandererBags" },
	{ name = "AdiBags", folders = { "AdiBags" }, needs = "WandererBags" },
	{ name = "ArkInventory", folders = { "ArkInventory" }, needs = "WandererBags" },
	{ name = "Prat", folders = { "Prat-3.0" }, needs = "WandererChat" },
	{ name = "Chattynator", folders = { "Chattynator" }, needs = "WandererChat" },
	{ name = "Glass", folders = { "Glass" }, needs = "WandererChat" },
	{ name = "WIM", folders = { "WIM" }, needs = "WandererChat" },
	{ name = "Questie", folders = { "Questie" }, needs = "WandererQuests" },
	{ name = "Kaliel's Tracker", folders = { "!KalielsTracker", "KalielsTracker" }, needs = "WandererQuests" },
	{ name = "TomTom", folders = { "TomTom" }, needs = "WandererMaps" },
	{ name = "Postal", folders = { "Postal" }, needs = "WandererMail" },
	{ name = "Auctionator", folders = { "Auctionator" }, needs = "WandererAuction" },
	{ name = "TradeSkillMaster", folders = { "TradeSkillMaster" }, needs = "WandererAuction" },
	{ name = "DialogueUI", folders = { "DialogueUI" } },
	{ name = "Immersion", folders = { "Immersion" } },
	{ name = "SexyMap", folders = { "SexyMap" } },
	{ name = "Dominos_Progress", folders = { "Dominos_Progress" } },
}
local DOUBLES_DELAY, DOUBLES_RETRY, DOUBLES_TRIES = 8, 20, 6 -- seconds after the login, then between two tries out of a fight

-- An addon of the family there and at work (switched off in Wanderer's settings, it doubles nothing).
local function FamilyOn(addon)
	if not Loaded(addon) then return false end
	for _, module in ipairs(ns.LOADED) do
		local settings = module.addon == addon and ns.db[module.key]
		if type(settings) == "table" then return settings.enabled ~= false end
	end
	return true
end

-- The names of the addons of the list loaded now that this character was not told of yet.
local function NewDoubles()
	local told = ns.Mine().doublesTold
	local names = {}
	for _, known in ipairs(DOUBLES) do
		local loaded = false
		for _, folder in ipairs(known.folders) do
			if Loaded(folder) then loaded = true break end
		end
		if loaded and (not known.needs or FamilyOn(known.needs)) and not (type(told) == "table" and told[known.name]) then
			names[#names + 1] = known.name
		end
	end
	return names
end

-- One notice for the new ones (never again for the same), a line to the settings. Out of a fight only.
function ns.CheckDoubles(tries)
	if not (ns.db and ns.db.enabled and ns.root) then return end
	local names = NewDoubles()
	if #names == 0 then return end
	if InCombatLockdown() then
		if (tries or 0) < DOUBLES_TRIES then C_Timer.After(DOUBLES_RETRY, function() ns.CheckDoubles((tries or 0) + 1) end) end
		return
	end
	local mine = ns.Mine()
	mine.doublesTold = type(mine.doublesTold) == "table" and mine.doublesTold or {}
	for _, name in ipairs(names) do mine.doublesTold[name] = true end
	ns.Toast(L.ADDON_TITLE, L.DOUBLES_TEXT:format(table.concat(names, ", ")), { duration = 14, wait = 300, tone = "gold",
		lines = { { text = L.DOUBLES_OPEN, onClick = function() ns.OpenOptions() end } } })
end

function ns.InitCompat()
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_LOGIN")
	events:RegisterEvent("ADDON_LOADED")
	local loggedIn = false
	events:SetScript("OnEvent", function(self, event)
		-- (an addon loaded later may bring the launchers' library: offered then, every module known by now)
		if event == "ADDON_LOADED" then
			if loggedIn and ns.PublishLaunchers() then self:UnregisterEvent("ADDON_LOADED") end
			return
		end
		loggedIn = true
		if ns.PublishLaunchers() then self:UnregisterEvent("ADDON_LOADED") end
		C_Timer.After(DOUBLES_DELAY, function() ns.CheckDoubles(0) end)
	end)
end
