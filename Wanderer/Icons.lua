local _, ns = ...
local L = ns.L
local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

-- Addon icons: the other addons' buttons around the minimap go into one
-- drawer, in Wanderer's look, opened from Wanderer's menu. The buttons
-- themselves move (their clicks, right clicks and tooltips work as before);
-- switched off, each one goes back exactly where it was. Never during a
-- fight, and never a protected button.

local CELL, GAP, COLUMNS = 34, 4, 4
local RESCAN_DELAYS = { 2, 6, 15, 30 } -- addons make their buttons late
-- The game's own buttons and Wanderer's stay where they are.
local KEEP_PREFIXES = { "Minimap", "MiniMap", "GameTime", "TimeManager", "QueueStatus", "Expansion",
	"AddonCompartment", "GarrisonLandingPage", "Wanderer", "LFG", "Calendar",
	"WIM", -- WIM animates its windows toward its button: left where it is
	"LibDBIcon10_Wanderer" } -- Wanderer's own button, registered with LibDBIcon like the others: never in its own drawer

-- Region methods, called directly: the gathered buttons' own are muted.
local SetPoint, ClearAllPoints = UIParent.SetPoint, UIParent.ClearAllPoints
local function Mute() end

local drawer, empty
local saved = {} -- button -> { parent, points, setPoint, clear, level, strata }
local hooked = setmetatable({}, { __mode = "k" }) -- buttons whose showing and hiding lay the drawer out again
local order = {} -- gathered buttons, by name
local told = 0 -- how many the bar was last told

local function Kept(name)
	for _, prefix in ipairs(KEEP_PREFIXES) do
		if name:sub(1, #prefix) == prefix then return true end
	end
	return false
end

-- What an addon's button is. Only those made to be one: registered with LibDBIcon (most addons' buttons), or a
-- clickable button wearing the round frame every minimap button wears. Never what an addon draws ON the map: the
-- nodes and notes of GatherMate2, HandyNotes, Questie... (HereBeDragons' pins) are named buttons of the minimap
-- too, and the map places them again as you move: gathered, they flew out of it.
local BUTTON_RING = 136430 -- InterfaceMinimapMiniMap-TrackingBorder

-- A pin the map draws (HereBeDragons, whichever version the addons carry).
local function MapPin(frame)
	for _, name in ipairs({ "HereBeDragons-Pins-2.0", "HereBeDragons-Pins-1.0" }) do
		local pins = U.Library(name)
		if pins and ((type(pins.minimapPins) == "table" and pins.minimapPins[frame]) or (type(pins.activeMinimapPins) == "table" and pins.activeMinimapPins[frame])) then
			return true
		end
	end
	return false
end

local function Registered(frame)
	local icons = U.Library("LibDBIcon-1.0")
	if not (icons and type(icons.objects) == "table") then return false end
	for _, button in pairs(icons.objects) do
		if button == frame then return true end
	end
	return false
end

-- The round frame of a minimap button, among its pictures.
local function WearsRing(frame)
	for _, region in ipairs({ frame:GetRegions() }) do
		if region.GetTexture and region:IsObjectType("Texture") then
			local file = Clean(Safe(region.GetTexture, region))
			if file == BUTTON_RING or (type(file) == "string" and file:lower():find("minimap%-trackingborder")) then return true end
		end
	end
	return false
end

local function AddonButton(child)
	if MapPin(child) then return false end
	if Registered(child) then return true end
	return child.HasScript ~= nil and child:HasScript("OnClick") and child:GetScript("OnClick") ~= nil and WearsRing(child)
end

-- The buttons of other addons around the minimap.
local function Candidates()
	local list = {}
	-- (by name: one that is not there in this game does not end the list)
	for _, holderName in ipairs({ "Minimap", "MinimapBackdrop", "MinimapCluster" }) do
		local holder = _G[holderName]
		if holder and holder.GetChildren then
			for _, child in ipairs({ holder:GetChildren() }) do
				-- (a frame of the game an addon may not read: none of ours to move)
				local allowed = not (child.IsForbidden and child:IsForbidden())
				local name = allowed and child.GetName and Clean(Safe(child.GetName, child))
				if name and not saved[child] and not Kept(name) and child.IsObjectType and child:IsObjectType("Button")
					and child:IsShown() and not child:IsProtected() and AddonButton(child) then
					list[#list + 1] = child
				end
			end
		end
	end
	return list
end

local function Layout()
	table.sort(order, function(a, b) return (Clean(a:GetName()) or "") < (Clean(b:GetName()) or "") end)
	local margin = ns.Skin.Margin() + 6
	-- (a button its addon has hidden since, LibDBIcon:Hide: no empty cell for it)
	local shown = {}
	for _, button in ipairs(order) do
		if button:IsShown() then shown[#shown + 1] = button end
	end
	for index, button in ipairs(shown) do
		local column, row = (index - 1) % COLUMNS, math.floor((index - 1) / COLUMNS)
		ClearAllPoints(button)
		SetPoint(button, "CENTER", drawer, "TOPLEFT", margin + CELL / 2 + column * (CELL + GAP),
			-(margin + 18 + CELL / 2 + row * (CELL + GAP)))
	end
	local rows = math.max(1, math.ceil(#shown / COLUMNS))
	local columns = math.max(1, math.min(#shown, COLUMNS))
	local width = math.max(margin * 2 + columns * CELL + (columns - 1) * GAP, 120)
	-- (none: as wide as the words saying so)
	if not shown[1] then width = math.max(width, margin * 2 + math.ceil(U.Measure(empty, "GetStringWidth", 160))) end
	drawer:SetSize(width, margin * 2 + 18 + rows * CELL + (rows - 1) * GAP)
	empty:SetShown(not shown[1])
	ns.Skin.Get(drawer):Layout()
	-- (the bar's word and its count follow what is shown)
	if #shown ~= told then
		told = #shown
		ns.RefreshBar()
	end
end

-- (many buttons shown or hidden at once, the drawer opening or closing: one layout, a moment after the last)
local layoutSoon = U.Debounce(0.05, function()
	if not InCombatLockdown() then Layout() end
end)

local function Gather(button)
	local points = {}
	for index = 1, (button:GetNumPoints() or 0) do points[index] = { button:GetPoint(index) } end
	saved[button] = { parent = button:GetParent(), points = points, level = button:GetFrameLevel(),
		strata = button:GetFrameStrata(), setPoint = rawget(button, "SetPoint"), clear = rawget(button, "ClearAllPoints"), padRight = rawget(button, "padRight"),
		fixedStrata = button.IsFixedFrameStrata and button:IsFixedFrameStrata(), fixedLevel = button.IsFixedFrameLevel and button:IsFixedFrameLevel() }
	button:SetParent(drawer)
	-- LibDBIcon fixes its buttons' layer and level (SetFixedFrameStrata/Level: MEDIUM, 8), and a fixed layer ignores
	-- SetFrameStrata: reparented, they stayed on the minimap's layer UNDER the drawer (DIALOG), seen through its
	-- background and never reached by the click. Unfixed while in the drawer (they follow it), fixed again on release.
	if button.SetFixedFrameStrata then button:SetFixedFrameStrata(false) end
	if button.SetFixedFrameLevel then button:SetFixedFrameLevel(false) end
	button:SetFrameStrata(drawer:GetFrameStrata())
	button:SetFrameLevel(drawer:GetFrameLevel() + 5)
	-- (a button its addon shows or hides later, LibDBIcon:Show/Hide: the drawer is laid out again)
	if not hooked[button] and button.HookScript then
		hooked[button] = true
		local function Again() if saved[button] and not InCombatLockdown() then layoutSoon() end end
		button:HookScript("OnShow", Again)
		button:HookScript("OnHide", Again)
	end
	-- The addon may place its button again (dragging, minimap shape): not here.
	button.SetPoint, button.ClearAllPoints = Mute, Mute
	-- (its right click, the addon's own options most often: the controller's top button)
	button.padRight = true
	order[#order + 1] = button
end

local function Release(button)
	local was = saved[button]
	button.SetPoint, button.ClearAllPoints = was.setPoint, was.clear
	button.padRight = was.padRight
	button:SetParent(was.parent)
	if was.strata then button:SetFrameStrata(was.strata) end
	button:SetFrameLevel(was.level or 1)
	if was.fixedStrata and button.SetFixedFrameStrata then button:SetFixedFrameStrata(true) end
	if was.fixedLevel and button.SetFixedFrameLevel then button:SetFixedFrameLevel(true) end
	ClearAllPoints(button)
	for _, point in ipairs(was.points) do SetPoint(button, unpack(point)) end
	saved[button] = nil
end

-- The icons are gathered when asked in the options (the bar's "Other addons" list follows that choice).
function ns.IconsGathered()
	return ns.db.enabled and ns.db.world.gatherIcons or false
end

-- Looks for new buttons (and keeps the drawer in order).
function ns.GatherIcons()
	if not drawer or InCombatLockdown() then return end
	if not ns.IconsGathered() then return end
	-- (one taken before this rule, or made a map's pin since: back where the map wants it)
	for index = #order, 1, -1 do
		local button = order[index]
		if MapPin(button) then
			Release(button)
			table.remove(order, index)
		end
	end
	for _, button in ipairs(Candidates()) do Gather(button) end
	Layout()
end

-- Those the drawer shows (one its addon hid is not counted).
function ns.CountIcons()
	local count = 0
	for _, button in ipairs(order) do if button:IsShown() then count = count + 1 end end
	return count
end

-- A drawer of Wanderer's bar (this one, and "More", BarMore.lua): its small title, closed by Escape, or once the mouse
-- has left it and the word that opened it a moment (never with a controller).
-- drawer:OpenBy(owner, below): under its owner (a word of the bar), else on its left (the minimap).
function ns.BarDrawer(name, title)
	local Skin = ns.Skin
	local made = Skin.CreateWindow(name, "DIALOG")
	made:EnableMouse(true)
	made:SetClampedToScreen(true)
	made.kicker = Skin.CreateKicker(made, title)
	made.kicker:SetPoint("TOPLEFT", made, "TOPLEFT", Skin.Margin() + 6, -(Skin.Margin() + 4))
	if UISpecialFrames then table.insert(UISpecialFrames, name) end
	Skin.PadWindow(made)
	made.away = 0
	made:SetScript("OnUpdate", function(self, elapsed)
		if U.IsMouseOver(self) or (self.owner and U.IsMouseOver(self.owner)) or U.UsingPad() then
			self.away = 0
			return
		end
		self.away = self.away + elapsed
		if self.away > Skin.DRAWER_CLOSE_AFTER then self:Hide() end
	end)
	function made:OpenBy(owner, below)
		-- (the whole screen, or the minimap by default, holds nothing open)
		self.owner, self.away = owner ~= UIParent and owner or nil, 0
		self:SetScale(Skin.Scale())
		self:ClearAllPoints()
		owner = owner or not below and MinimapCluster or UIParent
		if below then self:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", -8, -4) else self:SetPoint("TOPRIGHT", owner, "TOPLEFT", -6, 0) end
		self:Show()
	end
	return made
end

function ns.IconDrawerShown() return drawer ~= nil and drawer:IsShown() end
function ns.HideIconDrawer() if drawer then drawer:Hide() end end

function ns.ToggleIconDrawer(owner, below)
	if not drawer then return end
	if drawer:IsShown() then drawer:Hide() return end
	-- (one list of the bar open at a time: the others close)
	if ns.HideMenu then ns.HideMenu() end
	if ns.HideBarMore then ns.HideBarMore() end
	ns.GatherIcons()
	drawer:OpenBy(owner, below)
	-- (its level may have moved since they came: each button put back over its background)
	local strata, level = drawer:GetFrameStrata(), drawer:GetFrameLevel() + 5
	for _, button in ipairs(order) do
		button:SetFrameStrata(strata)
		button:SetFrameLevel(level)
	end
end

function ns.RefreshIcons()
	if not drawer or InCombatLockdown() then return end
	if ns.IconsGathered() then
		ns.GatherIcons()
	else
		for button in pairs(saved) do Release(button) end
		wipe(order)
		told = 0
		drawer:Hide()
		ns.RefreshBar()
	end
end

function ns.InitIcons()
	drawer = ns.BarDrawer("WandererIconDrawer", L.ICONS_TITLE)
	drawer:SetPoint("TOPRIGHT", MinimapCluster or UIParent, "TOPLEFT", -6, 0)
	drawer:SetSize(120, 60)
	empty = ns.Skin.Text(drawer, "GameTooltipTextSmall", "muted")
	empty:SetPoint("TOPLEFT", drawer.kicker, "BOTTOMLEFT", 0, -8)
	empty:SetText(L.ICONS_EMPTY)
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:RegisterEvent("PLAYER_REGEN_DISABLED")
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" then
			drawer:Hide()
		elseif event == "PLAYER_ENTERING_WORLD" then
			for _, delay in ipairs(RESCAN_DELAYS) do C_Timer.After(delay, ns.GatherIcons) end
		else
			ns.RefreshIcons()
		end
	end)
end
