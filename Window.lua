local _, ns = ...

-- One maker for every window of the family, core and extensions (API 31): Skin.Window(spec). The same frame, the same
-- heading, cross, "?", cog, sounds, controller, kept place and kept size for all; a window only says what is its own:
--   Build(self)            makes its pieces, once
--   Layout(self, w, h)     puts every piece where it goes for that size (called at once, at each change, as it opens)
--   Refresh(self)          draws what it shows (called as it opens; by its owner when the content changes)
-- Those are methods: each kind of window inherits the ones of the kind it comes from and changes what differs, and a
-- window may change any of them in turn, its kind's version staying at hand (self.super.Open(self)).
--
-- Kinds (Skin.Kinds): "window" (kept where you put it, at the size you gave it), "dialog" (passing: centered, its place
-- not kept), "sheet" (stands beside another window, follows it, as tall as it).
--
-- spec: { name (its global name), kind, title, kicker ("Wanderer" unless said), settings (its page, the cog), help, helpPad
-- (the heading's "?", its words with a controller), head (false: no heading), clamp (false: may leave the screen), margin, titleFont, point, save (its place kept under that name), key
-- (its size kept under that name; nil: not resizable, a passing dialog made to its words), width, height, minWidth,
-- minHeight, maxWidth, maxHeight, still, size { get(), set(w, h) } (a size kept elsewhere), sounds (false: silent; { open,
-- close }), strata, parent, pad (Skin.PadWindow's options), onClose(self) (the cross, instead of hiding), and its methods }.

local Skin, U = ns.Skin, ns.Util

local Kinds = {}
Skin.Kinds = Kinds

-- A kind coming from another: what it does not say is its parent's.
local function Kind(name, parent, own)
	own.super = parent
	Kinds[name] = setmetatable(own, parent and { __index = parent } or nil)
	return own
end

-- The window kind ------------------------------------------------------------------------------------------------------

local Window = Kind("window", nil, { strata = "MEDIUM" })

function Window:Frame(spec)
	Skin.Dress(self, spec.point, spec.save, spec.onClose and function() spec.onClose(self) end or nil)
end

function Window:Head(spec)
	if spec.head == false then
		self.margin = Skin.Margin() + (spec.margin or 8)
		self.bodyTop = self.margin
		return
	end
	local kicker, title, margin = Skin.Header(self, spec.kicker or "Wanderer", spec.title, { margin = spec.margin, settings = spec.settings }, spec.titleFont)
	self.kicker, self.title, self.margin = kicker, title, margin
	-- (where the content may begin, under the heading; in the game's look the heading is in the bar above)
	self.bodyTop = Skin.GameWindows() and margin + 14 or margin + 10 + math.floor(34 * math.max(1, Skin.TextScale()) + 0.5)
	if not (spec.help and Skin.Help) then return end
	local help = Skin.Help(self, spec.help, "HEADING")
	if help and spec.helpPad then
		help:HookScript("OnEnter", function(frame)
			if U.UsingPad() then Skin.ShowTip(frame, spec.helpPad, "ANCHOR_BOTTOM") end
		end)
	end
end

function Window:Fit(spec)
	if not spec.key then
		-- (made to its words: laid once, then each time it opens)
		function self.Adapt()
			self:Layout(self:GetWidth(), self:GetHeight())
			Skin.Get(self):Layout()
		end
		self:HookScript("OnShow", function(window)
			window:SetScale(Skin.FitScale(window))
			window.Adapt()
		end)
		return self.Adapt()
	end
	Skin.Flexible(self, { key = spec.key, width = spec.width, height = spec.height, minWidth = spec.minWidth, minHeight = spec.minHeight,
		maxWidth = spec.maxWidth, maxHeight = spec.maxHeight, still = spec.still, size = spec.size, corner = self.Corner and function() return self:Corner() end or nil,
		layout = function(window, width, height) window:Layout(width, height) end, resized = function(window) window:Resized() end })
end

-- What a window does not say: nothing.
function Window:Build() end
function Window:Layout() end
function Window:Refresh() end
function Window:Resized() end -- (its grip let go)

function Window:Open()
	if self:IsShown() then
		local parent = self:GetParent()
		if Skin.Front and (parent == nil or parent == UIParent) then Skin.Front(self) end
	else
		self:Show()
	end
	self:Refresh()
end
function Window:Close() self:Hide() end
function Window:Toggle() if self:IsShown() then self:Close() else self:Open() end end

-- The dialog: passing, over the windows, its place not kept --------------------------------------------------------------

local Dialog = Kind("dialog", Window, { strata = "DIALOG" })

function Dialog:Frame(spec)
	Skin.Dress(self, spec.point, nil, spec.onClose and function() spec.onClose(self) end or nil)
end

-- The sheet: beside its owner, as tall as it -----------------------------------------------------------------------------

local Sheet = Kind("sheet", Window, { strata = "MEDIUM" })

function Sheet:Frame(spec)
	self:EnableMouse(true)
	self:SetClampedToScreen(spec.clamp ~= false)
	-- (the game look: the game's frame as its window's, the title in its bar)
	if Skin.GameLook() then Skin.GameFrame(self) end
	Skin.CloseButton(self, spec.onClose and function() spec.onClose(self) end or function() self:Close() end)
	if Skin.PadWindow then
		local pad = { side = true }
		for key, value in pairs(spec.pad or {}) do pad[key] = value end
		Skin.PadWindow(self, pad)
	end
end

-- Put beside that window (kept: the same again). spec.gap, spec.tall (its own height), spec.beside (Skin.Beside's opts).
function Sheet:Place(owner)
	local spec = self.spec
	self.owner = owner or self.owner
	if not self.owner then return end
	local opts = {}
	for key, value in pairs(spec.beside or {}) do opts[key] = value end
	self.side = Skin.Beside(self, self.owner, self:GetWidth(), spec.gap, spec.tall, opts)
	if self.grip then self.grip:Corner(self:Corner()) end
	return self.side
end
-- (dragged by its outer edge: away from its owner)
function Sheet:Corner() return self.side == "left" and "BOTTOMLEFT" or "BOTTOMRIGHT" end
function Sheet:Resized() self:Place() end

function Sheet:Open(owner)
	self:Place(owner)
	Window.Open(self)
end

-- The maker ------------------------------------------------------------------------------------------------------------

-- The methods of a kind and of those it comes from, the nearest last (a frame of the game cannot inherit by itself).
local function Inherit(window, kind)
	if kind.super then Inherit(window, kind.super) end
	for name, method in pairs(kind) do
		if type(method) == "function" then window[name] = method end
	end
end

function Skin.Window(spec)
	local kind = Kinds[spec.kind or "window"]
	local window = Skin.CreateWindow(spec.name, spec.strata or kind.strata, spec.parent)
	Inherit(window, kind)
	for name, method in pairs(spec) do
		-- (its own methods begin with a capital, as every function)
		if type(method) == "function" and name:find("^%u") then window[name] = method end
	end
	window.spec, window.kind, window.super = spec, spec.kind or "window", kind
	window:SetSize(spec.width or 300, spec.height or 200)
	if spec.sounds == false then
		window.wandererSounds = true
	else
		Skin.Sounds(window, spec.sounds and spec.sounds[1] or Skin.SOUNDS.open, spec.sounds and spec.sounds[2] or Skin.SOUNDS.close)
	end
	window:Frame(spec)
	if spec.pad and window.kind ~= "sheet" and Skin.PadWindow then Skin.PadWindow(window, spec.pad) end
	window:Head(spec)
	window:Build()
	window:Fit(spec)
	return window
end

-- A kind of an extension's own, coming from one of these: Skin.WindowKind("ledger", "window", { Open = ... }).
function Skin.WindowKind(name, parent, own) return Kind(name, Kinds[parent or "window"], own) end
