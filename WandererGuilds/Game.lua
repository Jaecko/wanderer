local _, ns = ...
local L = ns.L

-- The game's guild window, never replaced and never opened by our code (its opening run under our taint could turn
-- the game's own actions against it). Our buttons that open it, change a rank or invite a player each have a secure
-- button of the game's kind laid exactly over them: it clicks the game's guild button (the micro menu's), or runs the
-- game's own command (/gpromote, /gdemote, /ginvite), the game answering in its own clean run: Wanderer's kit
-- (Skin.SecureOver), hidden in a fight, reached and pressed by the controller. In a fight, our own button under them
-- only says to wait.
--
-- Also here: a small button in the game's window, opening Wanderer's; and the game's guild key opening Wanderer's
-- window (setting takeKey, for this session only, as the Adventures module does with the group finder key).

local W = Wanderer
local Skin = W and W.Skin

local function GameWindow() return rawget(_G, "CommunitiesFrame") end
local function GameShown()
	local frame = GameWindow()
	return frame and frame:IsShown() and true or false
end

-- The game's button that opens its guild window; nil while that window is already open.
function ns.GameOpener()
	if GameShown() then return nil end
	return rawget(_G, "GuildMicroButton")
end

-- Secure buttons over ours (the kit's: Skin.SecureOver, on the window's carrier) -------------------------------------

local function Window() return ns.Window and ns.Window() end
function ns.SecureOver(under, name, what, after) return Skin.SecureOver(Window(), under, name, what, after) end
function ns.Carrier() return Skin.SecureCarrier(Window()) end

-- Our button's own click, when no secure button took it (a fight, a controller): what to do instead.
function ns.SecureSaid()
	if InCombatLockdown() then return W.Print(L.AFTER_FIGHT) end
	W.Print(L.USE_MOUSE)
end

-- The game's window --------------------------------------------------------------------------------------------------

-- Our buttons moved under their secure ones: those follow, or go.
function ns.PlaceSecure()
	local carrier = Window() and ns.Carrier()
	if carrier then carrier:Place() end
end

-- Our button that opens the game's guild window (a controller presses the game's own key for it). inSight(): asked for a
-- button in an area that scrolls.
function ns.GameButton(under, name, inSight)
	return ns.SecureOver(under, name, function()
		local target = (not inSight or inSight()) and ns.GameOpener()
		return target and { "click", target } or nil
	end)
end

function ns.OpenGameSaid()
	if InCombatLockdown() then return W.Print(L.AFTER_FIGHT) end
	if GameShown() then return W.Print(L.GAME_ALREADY_OPEN) end
	W.Print(L.GAME_OPEN_YOURSELF)
end

-- A rank changed by the game's own command: one step, for that member.
function ns.RankButton(under, up)
	return ns.SecureOver(under, up and "WandererGuildsPromote" or "WandererGuildsDemote", function()
		local member = ns.CardMember and ns.CardMember()
		if not ns.CanRank(member, up) then return nil end
		return { "macro", (up and "/gpromote " or "/gdemote ") .. member.full }
	end, function() ns.AskAgainSoon() C_Timer.After(1, ns.Ask) end)
end

-- A player invited into the guild by the game's own command, the name taken from a field (two words: Forever has such names).
function ns.InviteButton(under, field)
	return ns.SecureOver(under, "WandererGuildsInvite", function()
		local name = field and strtrim(field:GetText() or "") or ""
		if name == "" or name:find("[%c/]") or not ns.Guild().can.invite or ns.Banned(name) then return nil end
		return { "macro", "/ginvite " .. name }
	end, function()
		field:SetText("")
		field:ClearFocus()
		ns.AskAgainSoon()
		C_Timer.After(2, ns.Ask)
	end)
end

-- What our invite button says when its own click is the one heard (no name, one of your blacklist, a fight, the pad).
function ns.InviteSaid(field)
	local name = field and strtrim(field:GetText() or "") or ""
	if InCombatLockdown() then return W.Print(L.AFTER_FIGHT) end
	if name == "" then return W.Print(L.INVITE_NAME_FIRST) end
	local banned = ns.Banned(name)
	if banned then return W.Print(L.INVITE_BANNED:format(banned.name)) end
	W.Print(L.USE_MOUSE)
end

-- The button in the game's window (the kit's Skin.GameWindowButton) ---------------------------------------------

local inGame
function ns.RefreshGameButton() if inGame then inGame.Refresh() end end
function ns.WatchGameWindow()
	inGame = Skin.GameWindowButton({ frame = GameWindow, text = W.ModuleName("guild"), chevron = true, tip = L.GAME_BUTTON_TIP, onClick = function() ns.Open() end,
		shown = function()
			local settings = ns.Settings()
			return settings ~= nil and settings.enabled and settings.gameButton and true or false
		end })
end

-- The game's guild key (the kit's Skin.TakeGameKeys): it opens Wanderer's window, for this session only; the player's key
-- bindings stay as they are, the guild button of the menu bar still opens the game's window.

local keys
function ns.PlaceKey() if keys then keys.Apply() end end
ns.TakenKeys = function() return keys and keys.Taken() end -- (tests)
function ns.WatchKeys()
	keys = Skin.TakeGameKeys({ key = "guildKey", map = { TOGGLEGUILDTAB = "WANDERERGUILDS_TOGGLE" }, wanted = function()
		local settings = ns.Settings()
		return ns.ready and settings and settings.enabled and settings.takeKey ~= false
	end })
end
