local _, ns = ...

-- Threat: the game's own little frame over the target (and the focus) that says your share of its threat, in
-- percent; when you hold it, your lead over the next. The game has it (threatNumericIndicator) behind a setting it
-- does not offer in its options (the console variable threatShowNumeric): Wanderer asks for it from its own setting
-- (per character) and dresses the frame sober, in its look, when the unit frames are Wanderer's.
-- (Before 2026-12-15: the health bar of a monster in a fight in three colors, on the plates, the label and the
-- target's frame. Replaced at a player's request by this number, the way other addons give it.)

local U = ns.Util
local Safe = U.Safe

local WHITE = "Interface\\Buttons\\WHITE8X8"
-- By the game's threat status (UnitThreatSituation), as the meaning the bar says: about to take it "warn",
-- losing it or holding it "bad". Used only in colour vision modes (Skin.BarRGB: the family's own set for them).
local KINDS = { [1] = "warn", [2] = "bad", [3] = "bad" }

local FRAMES = { "TargetFrame", "FocusFrame" }

local function On()
	local db = ns.db
	return db and db.enabled and db.threat and db.threat.number and true or false
end

-- The console variable follows the setting (the player's own game setting otherwise: not touched when Wanderer is off).
local function WriteSetting()
	if not (ns.db and ns.db.enabled and ns.db.threat) then return end
	ns.WriteCVar("threatShowNumeric", ns.db.threat.number and "1" or "0")
end

-- The look -----------------------------------------------------------------------------------------------------

local dressed = setmetatable({}, { __mode = "k" }) -- a numeric frame -> what the game had on it before

local function Borders(numeric)
	local list = {}
	for _, region in ipairs({ Safe(numeric.GetRegions, numeric) }) do
		if region ~= numeric.bg and region.GetObjectType and region:GetObjectType() == "Texture" then list[#list + 1] = region end
	end
	return list
end

local function Dress(numeric)
	local saved = dressed[numeric]
	if not saved then
		local text, bg = numeric.text, numeric.bg
		if type(text) ~= "table" or type(bg) ~= "table" then return nil end
		local file, size, flags = Safe(text.GetFont, text)
		saved = { borders = {}, bg = Safe(bg.GetTexture, bg), font = file, size = size, flags = flags,
			object = Safe(text.GetFontObject, text) }
		for _, border in ipairs(Borders(numeric)) do saved.borders[#saved.borders + 1] = { border, border:GetAlpha() } end
		dressed[numeric] = saved
	end
	for _, entry in ipairs(saved.borders) do entry[1]:SetAlpha(0) end
	numeric.bg:SetTexture(WHITE)
	local path = ns.Skin.FontPath(ns.db.label.font)
	if path then pcall(numeric.text.SetFont, numeric.text, path, saved.size or 12, saved.flags or "") end
	return saved
end

local function Undress(numeric)
	local saved = dressed[numeric]
	if not saved then return end
	dressed[numeric] = nil
	for _, entry in ipairs(saved.borders) do entry[1]:SetAlpha(entry[2]) end
	if saved.bg then numeric.bg:SetTexture(saved.bg) end
	if saved.object and numeric.text.SetFontObject then
		pcall(numeric.text.SetFontObject, numeric.text, saved.object)
	elseif saved.font then
		pcall(numeric.text.SetFont, numeric.text, saved.font, saved.size or 12, saved.flags or "")
	end
end

-- After the game laid its own on the frame: ours over it, or given back.
local function Update(indicator, numeric)
	if type(numeric) ~= "table" or not numeric.bg or (numeric.IsForbidden and numeric:IsForbidden()) then return end
	if not (numeric:IsShown() and On() and ns.UnitFramesOn and ns.UnitFramesOn()) then
		Undress(numeric)
		return
	end
	if not Dress(numeric) then return end
	-- (the colour vision modes: the plate in the family's colors; normal vision keeps the game's own)
	if ns.Skin.ColorMode() == "normal" then return end
	local unit = type(indicator) == "table" and indicator.unit
	if type(unit) ~= "string" then return end
	local status = Safe(UnitThreatSituation, "player", unit)
	-- (hidden by the game in a fight: nothing guessed, its color stays)
	if U.IsSecret(status) then return end
	local kind = KINDS[status]
	if not kind then return end
	local r, g, b = ns.Skin.BarRGB(kind)
	numeric.bg:SetVertexColor(r, g, b)
end

-- The setting written and the frames laid again (a click, a profile, the colour vision).
function ns.RefreshThreat()
	WriteSetting()
	local update = rawget(_G, "UnitFrame_UpdateThreatIndicator")
	if type(update) ~= "function" then return end
	for _, name in ipairs(FRAMES) do
		local frame = _G[name]
		if type(frame) == "table" and frame.threatIndicator then
			pcall(update, frame.threatIndicator, frame.threatNumericIndicator)
		end
	end
end

function ns.InitThreat()
	WriteSetting()
	ns.Skin.OnColorMode(ns.RefreshThreat)
	if type(rawget(_G, "UnitFrame_UpdateThreatIndicator")) == "function" then
		hooksecurefunc("UnitFrame_UpdateThreatIndicator", Update)
	end
end
