local _, ns = ...

-- A character in 3D inside our windows (API 33), one piece for the whole family: Skin.Model3D(parent, opts).
-- Dragged: turned; the wheel: a little closer or further (never a close-up); a controller: the cross's left and right
-- turn it, the right stick brings it closer. A soft warm light from the front, the armor modelled.
-- opts: { facing (at first), turnStep (a controller's press), zoomLeast, zoomMost, zoomStep, rotate (true: SetRotation, a creature's; else SetFacing),
--   tip, tipPad (its words under the mouse, with a controller), onDrop() (something dropped on it: true when taken),
--   dress (true: a model that can wear what it is given, for another player rebuilt) }.
-- model:ShowUnit(unit): a character the game sees (yourself, your target, your group). model:ShowDressed(race, sex,
-- items): a character rebuilt from its race (number), sex (2 male, 3 female) and items worn (links or "item:..."):
-- the game gives no other player's face or hair, those are its race's own. model:Clear().

local Skin, U = ns.Skin, ns.Util


local function Light(model)
	if not model.SetLight then return end
	local vector, color = rawget(_G, "CreateVector3D"), rawget(_G, "CreateColor")
	if vector and color and pcall(model.SetLight, model, true, { omnidirectional = false, point = vector(-0.5, 0.5, -0.7),
		ambientIntensity = 0.75, ambientColor = color(1, 0.97, 0.92), diffuseIntensity = 0.8, diffuseColor = color(1, 0.96, 0.9) }) then
		return
	end
	pcall(model.SetLight, model, true, false, -0.5, 0.5, -0.7, 0.75, 1, 0.97, 0.92, 0.8, 1, 0.96, 0.9)
end

function Skin.Model3D(parent, opts)
	opts = opts or {}
	local ok, model = pcall(CreateFrame, opts.dress and "DressUpModel" or "PlayerModel", nil, parent)
	if not ok then ok, model = pcall(CreateFrame, "PlayerModel", nil, parent) end
	if not ok then model = CreateFrame("Frame", nil, parent) end
	model:EnableMouse(true)
	model:EnableMouseWheel(true)
	local least, most, step = opts.zoomLeast or 0.8, opts.zoomMost or 1.2, opts.zoomStep or 0.08
	model.facing, model.zoom = opts.facing or 0.35, 1
	local function Turn(self)
		local set = opts.rotate and self.SetRotation or self.SetFacing
		if set then pcall(set, self, self.facing) end
	end
	function model:Frame()
		if self.SetPortraitZoom then pcall(self.SetPortraitZoom, self, 0) end
		if self.SetCamDistanceScale then pcall(self.SetCamDistanceScale, self, self.zoom) end
		Turn(self)
		Light(self)
	end
	function model:ShowUnit(unit)
		if self.SetUnit then pcall(self.SetUnit, self, unit) end
		self:Frame()
	end
	function model:ShowDressed(race, sex, items)
		if not (race and self.SetCustomRace) then return false end
		pcall(self.SetCustomRace, self, race, (sex == 3) and 1 or 0)
		if self.Undress then pcall(self.Undress, self) end
		for _, item in ipairs(items or {}) do
			if self.TryOn then pcall(self.TryOn, self, item) end
		end
		self:Frame()
		return true
	end
	function model:Clear()
		if self.ClearModel then pcall(self.ClearModel, self) end
	end
	model.Light = Light
	local function Stop(self) self.from = nil end
	model:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" or (opts.onDrop and opts.onDrop()) then return end
		self.from = GetCursorPosition()
	end)
	model:SetScript("OnMouseUp", Stop)
	model:SetScript("OnHide", Stop)
	if opts.onDrop then model:SetScript("OnReceiveDrag", function() opts.onDrop() end) end
	model:SetScript("OnUpdate", function(self)
		if not self.from then return end
		if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then return Stop(self) end
		local at = GetCursorPosition()
		self.facing = self.facing + (at - self.from) * 0.012
		self.from = at
		Turn(self)
	end)
	model:SetScript("OnMouseWheel", function(self, delta)
		self.zoom = Skin.Within(self.zoom - delta * step, least, most)
		if self.SetCamDistanceScale then pcall(self.SetCamDistanceScale, self, self.zoom) end
	end)
	model.padAdjust = function(self, delta)
		self.facing = self.facing + delta * (opts.turnStep or 0.25)
		Turn(self)
	end
	model.padWheel = true
	model.padTip = true
	if opts.tip or opts.tipPad then
		Skin.Tooltip(model, function()
			if not (U.UsingPad and U.UsingPad()) then return opts.tip end
			return Skin.PadKeys and Skin.PadKeys({ { "PADDLEFT PADDRIGHT", "TURN" }, { "PADRSTICKAXIS", "ZOOM" } }) or opts.tipPad or opts.tip
		end)
	end
	return model
end
