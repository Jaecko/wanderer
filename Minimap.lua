local _, ns = ...
local L = ns.L

-- Round button on the minimap edge: left click opens Wanderer's card (Card.lua), right
-- click the options, drag moves it around the minimap.
-- It is a LibDBIcon button ("Wanderer", the launcher of Compat.lua) like every addon's, so the drawers of the
-- other addons (ElvUI, MinimapButtonButton...) and the compartment handle it as they do the others, dressed in
-- Wanderer's crest. Without LibDBIcon (libraries missing), the same button is drawn here by hand.

local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local NAME = "Wanderer" -- the launcher's name, LibDBIcon's key (its button: LibDBIcon10_Wanderer)

local button -- the button in use: LibDBIcon's, or the one drawn by hand
local libButton, byHand, proxy

-- This character's: { hide, minimapPos (degrees, LibDBIcon's word), lock }. The angle of the former button is its
-- position.
local function ButtonSettings()
	local mine = ns.Mine()
	mine.minimap = type(mine.minimap) == "table" and mine.minimap or { hide = false }
	local settings = mine.minimap
	if settings.minimapPos == nil then settings.minimapPos = tonumber(settings.angle) or 225 end
	return settings
end

-- What LibDBIcon reads (hide, minimapPos, lock) and writes (minimapPos, when dragged): the saved settings, the
-- bar's presence making the button hidden (the library shows the button again at login by that word alone).
local function LibSettings()
	proxy = proxy or setmetatable({}, {
		__index = function(_, key)
			if key == "hide" then return ButtonSettings().hide or ns.BarActive() end
			return ButtonSettings()[key]
		end,
		-- (hidden or shown by LibDBIcon itself, asked by another addon: that is the setting; the bar still wins)
		__newindex = function(_, key, value)
			if key == "hide" then value = value and true or false end
			ButtonSettings()[key] = value
		end,
	})
	return proxy
end

local function UpdatePosition()
	local angle = math.rad(ButtonSettings().minimapPos)
	local radius = (Minimap:GetWidth() / 2) + 5
	-- (a square map: its edge is farther at the corners)
	if ns.Util.MinimapShape and ns.Util.MinimapShape() == "SQUARE" then
		radius = radius / math.max(math.abs(math.cos(angle)), math.abs(math.sin(angle)))
	end
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate()
	local x, y = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	local cx, cy = Minimap:GetCenter()
	if not cx then return end
	ButtonSettings().minimapPos = math.deg(atan2(y / scale - cy, x / scale - cx))
	UpdatePosition()
end

local function ShowTooltip(self)
	local muted = ns.Skin.SCREEN_COLORS.muted
	ns.Skin.ShowTip(self, { L.ADDON_TITLE, L.MINIMAP_PRESET:format(L["PRESET_" .. ns.db.preset:upper()]),
		{ L.MINIMAP_HINT, muted[1], muted[2], muted[3] } }, "ANCHOR_LEFT")
end

-- LibDBIcon when the libraries are there (Wanderer's own, or another addon's).
local function Library()
	local stub = _G.LibStub
	if type(stub) ~= "table" and type(stub) ~= "function" then return nil end
	local ok, lib = pcall(stub, "LibDBIcon-1.0", true)
	return ok and type(lib) == "table" and lib.Register and lib or nil
end

local function Dot(parent)
	-- A small golden dot: something waits in a window (an extension's count).
	parent.unread = parent:CreateTexture(nil, "OVERLAY", nil, 2)
	parent.unread:SetSize(10, 10)
	parent.unread:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -6, -6)
	parent.unread:SetColorTexture(ns.Skin.ScreenRGB("gold", 1))
	parent.unread:Hide()
end

function ns.RefreshMinimapButton()
	ns.RefreshBar()
	if ns.RefreshCard then ns.RefreshCard() end
	if byHand and libButton then byHand:Hide() end
	if not button then return end
	if libButton then
		-- (Wanderer's bar shown: it takes the button's place; the setting hides it too)
		local lib = Library()
		if lib and lib.Refresh then lib:Refresh(NAME, LibSettings()) end
		libButton:SetShown(not ButtonSettings().hide and not ns.BarActive())
	else
		button:SetShown(not ButtonSettings().hide and not ns.BarActive())
		UpdatePosition()
	end
	button.unread:SetShown(ns.LaunchersWaiting())
end

-- The crest on LibDBIcon's button: the icon cut round over a dark disc, a thin golden ring (brighter under the
-- mouse), the dot of what waits. The library's own border and background are hidden.
local function DressLibraryButton(frame)
	if frame.border then frame.border:Hide() end
	if frame.background then frame.background:Hide() end
	local ground = frame:CreateTexture(nil, "BACKGROUND")
	ground:SetSize(26, 26)
	ground:SetPoint("CENTER")
	ground:SetColorTexture(0.03, 0.03, 0.04, 0.85)
	local icon = frame.icon
	if icon then
		icon:SetSize(22, 22)
		icon:ClearAllPoints()
		icon:SetPoint("CENTER")
	end
	local ring = frame:CreateTexture(nil, "BORDER")
	ring:SetSize(26, 26)
	ring:SetPoint("CENTER")
	ring:SetTexture("Interface\\Buttons\\WHITE8X8")
	ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 0.55))
	if icon then ns.Skin.RoundMask(frame, icon) end
	ns.Skin.RoundMask(frame, ground)
	ring:SetShown(ns.Skin.RoundMask(frame, ring))
	frame.ring = ring
	Dot(frame)
	frame:HookScript("OnEnter", function(self) self.ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 1)) end)
	frame:HookScript("OnLeave", function(self) self.ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 0.55)) end)
end

-- Registers the button with LibDBIcon; false when it cannot (no library, no launcher): the hand-drawn one stays.
local function RegisterWithLibrary()
	if libButton then return true end
	local lib = Library()
	local launcher = lib and ns.WandererLauncher and ns.WandererLauncher()
	if not launcher then return false end
	if not lib:IsRegistered(NAME) then
		if not pcall(lib.Register, lib, NAME, launcher, LibSettings()) then return false end
	end
	local frame = lib:GetMinimapButton(NAME)
	if not frame then return false end
	libButton = frame
	button = frame
	DressLibraryButton(frame)
	-- (what the code asking for "the minimap button" finds: the card's drawer anchor...)
	_G.WandererMinimapButton = frame
	return true
end

local function CreateByHand()
	button = CreateFrame("Button", "WandererMinimapButton", Minimap)
	byHand = button
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("AnyUp")
	button:RegisterForDrag("LeftButton")
	-- The crest: the icon cut round over a dark disc, a thin golden ring (brighter under the mouse).
	local ground = button:CreateTexture(nil, "BACKGROUND")
	ground:SetSize(26, 26)
	ground:SetPoint("CENTER")
	ground:SetColorTexture(0.03, 0.03, 0.04, 0.85)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(ICON)
	icon:SetSize(22, 22)
	icon:SetPoint("CENTER")
	local ring = button:CreateTexture(nil, "BORDER")
	ring:SetSize(26, 26)
	ring:SetPoint("CENTER")
	ring:SetTexture("Interface\\Buttons\\WHITE8X8")
	ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 0.55))
	local round = ns.Skin.RoundMask(button, icon)
	ns.Skin.RoundMask(button, ground)
	ring:SetShown(ns.Skin.RoundMask(button, ring))
	if not round then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	button.ring = ring
	Dot(button)

	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			ns.ToggleOptions()
		else
			ns.ShowMenu(self)
		end
	end)
	button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnDragUpdate) end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	-- (hidden mid-drag, its bar shown meanwhile: no drag stop comes, the follow ends here)
	button:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	button:SetScript("OnEnter", function(self)
		self.ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 1))
		ShowTooltip(self)
	end)
	button:SetScript("OnLeave", function(self)
		self.ring:SetVertexColor(ns.Skin.ScreenRGB("gold", 0.55))
		ns.Skin.HideTip(self)
	end)
end

function ns.InitMinimapButton()
	if not Minimap then return end
	if not RegisterWithLibrary() and not byHand then CreateByHand() end
	ns.RefreshMinimapButton()
end

function ns.SetMinimapButtonShown(shown)
	ButtonSettings().hide = not shown
	ns.RefreshMinimapButton()
end

function ns.IsMinimapButtonShown()
	return not ButtonSettings().hide
end
