local _, ns = ...

-- What ties our windows to the game's (API 34), one engine for the whole family.
--
-- Skin.Swap(spec), Skin.SwapButton(window, swap, tip): a game window and ours in its place (see Swap.lua): the game's
--   kept open out of sight while ours shows, a button in ours brings it back, a link above it comes back to ours.
--
-- Skin.TakeGameKeys(spec): the keys the player gave a game action open ours instead, for this session: replacement
--   bindings on a frame of ours, set out of a fight, set again when the keys change; the player's own bindings stay as
--   they are. spec: { key (a name for the fight's wait), map = { GAME_ACTION = "OUR_BINDING" | "CLICK Button:LeftButton" },
--   wanted() (the keys taken now) }. Returns { Apply() (call when wanted() may have changed), Taken() }.
--
-- Skin.GameWindowButton(spec): a small button of ours inside a game window (made once that window exists, the game
--   loading it late), shown with it while spec.shown(). spec: { frame() (the game's window or nil), text (words, or
--   function), tip, onClick, point { point, relativePoint, x, y } (against the game's window, or anchor(frame): a piece
--   of it), level (above that piece: 20 unless said), height, shown(), chevron (true: the "go to" glyph before the
--   words) }. Returns { Refresh(), Button() }.

local Skin, U = ns.Skin, ns.Util
local Safe, Clean = U.Safe, U.Clean

Skin.Swap = function(spec) return ns.Swap(spec) end
Skin.SwapButton = function(window, swap, tip, remember) return ns.SwapButton(window, swap, tip, remember) end

function Skin.TakeGameKeys(spec)
	local owner = CreateFrame("Frame")
	local taken
	local keys = {}
	local function Apply()
		if InCombatLockdown() then return U.AfterFight(spec.key or owner, Apply) end
		local wanted = {}
		if not spec.wanted or spec.wanted() then
			for action, ours in pairs(spec.map) do
				for _, key in ipairs({ Safe(GetBindingKey, action) }) do
					key = Clean(key)
					if type(key) == "string" and key ~= "" then wanted[#wanted + 1] = { key, ours } end
				end
			end
		end
		table.sort(wanted, function(a, b) return a[1] < b[1] end)
		local words = {}
		for _, pair in ipairs(wanted) do words[#words + 1] = pair[1] .. "=" .. pair[2] end
		local now = table.concat(words, ",")
		-- (only when they changed: setting them makes the game tell UPDATE_BINDINGS again)
		if now == (taken or "") then return end
		taken = now
		Safe(ClearOverrideBindings, owner)
		wipe(keys)
		for _, pair in ipairs(wanted) do
			local key, ours = pair[1], pair[2]
			local button, mouse = ours:match("^CLICK ([^:]+):?(.*)$")
			if button then Safe(SetOverrideBindingClick, owner, false, key, button, mouse ~= "" and mouse or "LeftButton")
			else Safe(SetOverrideBinding, owner, false, key, ours) end
			keys[key] = ours
		end
	end
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "UPDATE_BINDINGS", "PLAYER_ENTERING_WORLD" }) do events:RegisterEvent(event) end
	events:SetScript("OnEvent", Apply)
	Apply()
	return { Apply = Apply, Taken = function() return taken end, Keys = function() return keys end }
end

function Skin.GameWindowButton(spec)
	local button
	local handle = {}
	local function Words() return type(spec.text) == "function" and spec.text() or spec.text or "" end
	local function Make()
		if button then return true end
		local frame = spec.frame()
		if not frame then return false end
		local words = Words()
		button = Skin.SmallButton(frame, spec.chevron and (Skin.GlyphText("chevron", "label") .. " " .. words) or words, function()
			if spec.onClick then spec.onClick() end
		end, spec.tip, spec.height or 20)
		local point = spec.point or { "BOTTOMRIGHT", "TOPRIGHT", -4, 4 }
		local anchor = spec.anchor and spec.anchor(frame) or frame
		button:SetPoint(point[1], anchor, point[2], point[3], point[4])
		button:SetFrameStrata(frame:GetFrameStrata())
		button:SetFrameLevel(math.min(9000, (anchor:GetFrameLevel() or 1) + (spec.level or 20)))
		handle.Refresh()
		return true
	end
	function handle.Refresh()
		if not button then return end
		button:SetShown(not spec.shown or spec.shown() and true or false)
		if type(spec.text) == "function" then
			local words = Words()
			button:SetLabel(spec.chevron and (Skin.GlyphText("chevron", "label") .. " " .. words) or words)
		end
	end
	function handle.Button() return button end
	if not Make() then
		local events = CreateFrame("Frame")
		events:RegisterEvent("ADDON_LOADED")
		events:SetScript("OnEvent", function(self) if Make() then self:UnregisterEvent("ADDON_LOADED") end end)
	end
	return handle
end
