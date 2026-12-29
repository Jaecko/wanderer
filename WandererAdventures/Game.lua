local _, ns = ...
local L = ns.L

-- The game's group window, never replaced and never opened by our code. Whatever our code would call to open it
-- (ShowUIPanel, its toggles) would run the game's opening under our taint, and its own posting could then be
-- refused. So a click on our buttons that open it is taken by a secure button of the kit laid over them: it clicks the
-- game's own group finder button (the micro menu's), the game answering in its own clean run. In a fight secure
-- buttons cannot be shown: the button then only says so.
--
-- Also here: a small button in the game's window, opening the Adventures module (the game's window stays as it is).

local W = Wanderer
local Skin = W and W.Skin


-- The game's button that opens its group window; nil while that window is already open (nothing to click then).
local function Target()
	local frame = rawget(_G, "LFGParentFrame")
	if frame and frame:IsShown() then return nil end
	return rawget(_G, "LFDMicroButton")
end

-- Our button opening the game's group window: the kit's secure button over it (Skin.SecureOver, on our window's
-- carrier: hidden in a fight, reached and pressed by the controller). Its own click (a fight, the window already open,
-- a game without that button) only says what to do.
function ns.GameOpener(under, name, window)
	return Skin.SecureOver(window, under, name, function()
		local target = Target()
		return target and { "click", target } or nil
	end)
end

-- What our button says when its click is its own.
function ns.OpenGameSaid()
	if InCombatLockdown() then return W.Print(L.GAME_AFTER_FIGHT) end
	local frame = rawget(_G, "LFGParentFrame")
	if frame and frame:IsShown() then return W.Print(L.GAME_ALREADY_OPEN) end
	W.Print(L.GAME_OPEN_YOURSELF)
end

-- The button in the game's window (the kit's Skin.GameWindowButton) ---------------------------------------------
-- Under the art of the window, on the right (its lower part is the game's empty margin), the candidates waiting told on it.

local inGame
function ns.RefreshGameButton() if inGame then inGame.Refresh() end end
function ns.WatchGameWindow()
	inGame = Skin.GameWindowButton({ frame = function() return rawget(_G, "LFGParentFrame") end, tip = L.GAME_BUTTON_DESC,
		point = { "BOTTOMRIGHT", "BOTTOMRIGHT", -34, 48 }, onClick = function() ns.Open() end,
		text = function()
			local count = ns.CandidateCount()
			return count > 0 and (L.HEAD_FIND .. " · " .. count) or L.HEAD_FIND
		end,
		shown = function()
			local settings = ns.Settings()
			return settings ~= nil and ns.FinderOn() and settings.gameButton and true or false
		end })
end

-- The game's group finder key (the kit's Skin.TakeGameKeys): it opens the Adventures module (setting takeKey, on unless
-- turned off), for this session only; the player's key bindings stay as they are. The game's button in the menu bar still
-- opens the game's window, and so do our buttons that open it.

local keys
function ns.PlaceKey() if keys then keys.Apply() end end
ns.TakenKeys = function() return keys and keys.Taken() end -- (tests)
function ns.WatchKeys()
	keys = Skin.TakeGameKeys({ key = "adventuresKey", map = { TOGGLEGROUPFINDER = "WANDERERADVENTURES_TOGGLE", TOGGLELFGPARENT = "WANDERERADVENTURES_TOGGLE" },
		wanted = function()
			local settings = ns.Settings()
			return ns.ready and settings and ns.FinderOn() and settings.takeKey ~= false
		end })
end
