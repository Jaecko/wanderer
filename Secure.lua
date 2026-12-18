local _, ns = ...

-- RULE: no secure button is ever a child of one of our windows, nor anchored to it. The game locks such a window in a
-- fight (no opening, closing or moving it), when it lets you open its own: every window of ours opens in a fight as out of
-- one. Secure buttons over a window go through its carrier (SecureOver, SecureInside); keys through SecureButton on UIParent.
--
-- The game's own buttons inside our windows (API 32), one way for the whole family. What only the game may do from a
-- real click (open one of its windows without our taint, run /gpromote or /ginvite, cast a spell) is done by a secure
-- button of the game's kind, never by our code.
--
-- Skin.SecureCarrier(window, opts): the frame those buttons hang on. Never a child of our window (a protected child would
-- lock the window in a fight: no showing, hiding or moving it); a frame of its own on the screen, shown while
-- opts.shown() (else while the window is), hidden by the game's state driver as a fight begins and shown again after
-- only if still wanted. Every 0.2 s out of a fight it runs opts.place() and lays the buttons made by Skin.SecureOver
-- again (a window dragged, resized, redrawn). The controller reaches its buttons as the window's own (PadWindow's
-- outside) and presses them by name. carrier:Sync() after the window or what it shows changed.
--
-- Skin.SecureOver(window, under, name, what, after): a secure button laid exactly over our button `under`, doing what():
-- { "click", aGameButton }, { "macro", "/gpromote Name" }, or nil (nothing now: hidden, our own button then answers
-- alone, say why from its click). Its hover is our button's; after() runs once the game acted (our sound is played).
-- Made out of a fight only (else after it).

local Skin, U = ns.Skin, ns.Util

local DRIVER = "[combat] on; off"
local SNIPPET = [[
	if newstate == "on" then self:Hide() elseif self:GetAttribute("wanted") then self:Show() end
]]
Skin.SECURE_DRIVER, Skin.SECURE_SNIPPET = DRIVER, SNIPPET -- (tests)

local carriers = {} -- window -> carrier

local UseKeyDown = U.UseKeyDown

-- What a button does now, as its attributes.
local function Apply(button, what)
	local action = what()
	button:SetAttribute("type", action and action[1] or nil)
	button:SetAttribute("clickbutton", action and action[1] == "click" and action[2] or nil)
	button:SetAttribute("macrotext", action and action[1] == "macro" and action[2] or nil)
	return action ~= nil
end

-- Laid over our button in the screen's own measures, or hidden (our button gone, greyed, or nothing to do).
local function Lay(button)
	local under = button.under
	-- (what it does kept current even while hidden: right as soon as our button shows)
	local acts = Apply(button, button.what)
	if not (acts and under:IsVisible() and not (under.IsEnabled and under:IsEnabled() == false)) then
		button:Hide()
		return
	end
	local left, bottom, width, height = under:GetLeft(), under:GetBottom(), under:GetWidth(), under:GetHeight()
	if not (left and bottom and width and height) then return button:Hide() end
	local scale = under:GetEffectiveScale() / UIParent:GetEffectiveScale()
	button:ClearAllPoints()
	button:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
	button:SetSize(width * scale, height * scale)
	button:SetFrameStrata(under:GetFrameStrata())
	button:SetFrameLevel(math.min(9000, under:GetFrameLevel() + 20))
	button:Show()
end

function Skin.SecureCarrier(window, opts)
	if carriers[window] then return carriers[window] end
	opts = opts or {}
	local carrier = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
	carriers[window] = carrier
	carrier.overs = {}
	carrier:SetFrameStrata(window:GetFrameStrata())
	carrier:Hide()
	carrier:SetAttribute("wanted", false)
	carrier:SetAttribute("_onstate-combat", SNIPPET)
	if rawget(_G, "RegisterStateDriver") then _G.RegisterStateDriver(carrier, "combat", DRIVER) end
	local function Wanted()
		if opts.shown then return opts.shown() and true or false end
		return window:IsVisible() and true or false
	end
	-- Everything laid again where it goes (out of a fight).
	function carrier:Place()
		if InCombatLockdown() or not self:IsShown() then return end
		if opts.place then opts.place() end
		for _, button in ipairs(self.overs) do Lay(button) end
	end
	-- Shown as the window is, out of a fight (in one: at its end, as the window is then).
	function carrier:Sync()
		if InCombatLockdown() then return U.AfterFight(self, function() carrier:Sync() end) end
		local want = Wanted()
		self:SetAttribute("wanted", want)
		self:SetShown(want)
		if want then self:Place() end
	end
	local since = 0
	carrier:SetScript("OnUpdate", function(self, elapsed)
		since = since + elapsed
		if since < 0.2 then return end
		since = 0
		self:Place()
	end)
	window:HookScript("OnShow", function() carrier:Sync() end)
	window:HookScript("OnHide", function() carrier:Sync() end)
	-- (made while the window is already open: shown with it at once)
	carrier:Sync()
	-- (the controller: its buttons are the window's too)
	if Skin.PadWindow then
		Skin.PadWindow(window, { outside = function()
			local pieces = { carrier }
			if opts.outside then for _, piece in ipairs(opts.outside()) do pieces[#pieces + 1] = piece end end
			return pieces
		end })
	end
	return carrier
end

function Skin.SecureOver(window, under, name, what, after, opts)
	if InCombatLockdown() then
		U.AfterFight(name, function() Skin.SecureOver(window, under, name, what, after, opts) end)
		return nil
	end
	opts = opts or {}
	local carrier = Skin.SecureCarrier(window)
	local ok, button = pcall(CreateFrame, "Button", name, carrier, "SecureActionButtonTemplate")
	if not ok or not button then return nil end
	button:RegisterForClicks("AnyUp", "AnyDown")
	button:Hide()
	button.under, button.what = under, what
	button.padTip = under.padTip
	carrier.overs[#carrier.overs + 1] = button
	for _, script in ipairs({ "OnEnter", "OnLeave" }) do
		button:SetScript(script, function()
			local run = under:GetScript(script)
			if run then run(under) end
		end)
	end
	-- (registered for both halves of a press: ours for the one the game acts on, never twice)
	button:SetScript("PostClick", function(_, _, down)
		if down ~= nil and (down and true or false) ~= UseKeyDown() then return end
		if opts.sound ~= false then Skin.Play("click") end
		if after then after() end
	end)
	-- (what it does now, read again: laid again at once out of a fight)
	function button:Refresh() if carrier:IsShown() then Lay(self) end end
	if carrier:IsShown() then Lay(button) end
	return button
end

-- A secure button of the game's kind with what it does now (API 34): Skin.SecureButton(name, parent, what, after, opts).
-- what(): { "click", aGameButton } | { "macro", text } | nil; its attributes set out of a fight (button:Refresh(), and
-- again after a fight; Skin.SecureRefresh() for all), after(button, mouse, down) once the game acted (the half of the
-- press the game acts on only). opts.sound (false: silent).
local buttons = {}
local function SetWhat(button)
	if InCombatLockdown() then return U.AfterFight("secureRefresh", Skin.SecureRefresh) end
	Apply(button, button.what)
end
function Skin.SecureRefresh()
	for button in pairs(buttons) do SetWhat(button) end
end
function Skin.SecureButton(name, parent, what, after, opts)
	opts = opts or {}
	local ok, button = pcall(CreateFrame, "Button", name, parent, "SecureActionButtonTemplate")
	if not ok or not button then return nil end
	button:RegisterForClicks("AnyUp", "AnyDown")
	button.what = what
	buttons[button] = true
	function button:Refresh() SetWhat(self) end
	button:SetScript("PostClick", function(self, mouse, down)
		if down ~= nil and (down and true or false) ~= UseKeyDown() then return end
		if opts.sound ~= false then Skin.Play("click") end
		if after then after(self, mouse, down) end
	end)
	SetWhat(button)
	return button
end

local insides = 0
-- A secure button over one of our buttons inside a window (API 34): Skin.SecureInside(under, name, what, after, opts)
-- (opts.sound = false for a silent one). Never a child of the window (a protected child locks it in a fight: no opening,
-- closing or moving it, when the game itself allows its own windows): the window's carrier lays it over our button
-- (Skin.SecureOver). In a fight our own button answers alone; out of one the game's click is the secure one.
local function WindowOf(frame)
	local top = frame
	while top.GetParent and top:GetParent() and top:GetParent() ~= UIParent do top = top:GetParent() end
	return top
end
function Skin.SecureInside(under, name, what, after, opts)
	insides = insides + 1
	local button = Skin.SecureOver(WindowOf(under), under, name or ("WandererSecureInside" .. insides), what,
		after and function() after() end or nil, opts)
	if button then button.padPrimary = "LeftButton" end
	return button
end
