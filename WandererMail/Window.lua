local _, ns = ...
local L = ns.L

-- Wanderer's mailbox: one window in place of the game's while you stand at a mailbox. A heading (how many letters
-- wait, your money; what they hold is the four tiles of the inbox, Inbox.lua), two tabs
-- (the letters received, the letter you write), the game's own window kept open out of sight: a link brings it
-- back for this visit (every feature of the game's mailbox stays there), a link beside it comes back here.
-- Escape, or the cross, ends the visit as the game's window does.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe = U and U.Safe

local WIDTH, HEIGHT = 1100, 760 -- at first (the tiles, the list and a letter at ease); then as you leave it
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 780, 620, 1500, 1100 -- (lower: a letter read through a slit)

local window, swap, endHooked
local atMailbox = false -- a mailbox open
local current = "inbox" -- the tab shown: "inbox" or "write"
local pages = {}

local Settings, On = ns.Settings, ns.On -- (Mail.lua)

-- Wanderer's mailbox wanted (an option).
function ns.WindowWanted()
	local settings = Settings()
	if type(settings) ~= "table" then return false end
	-- (before 1.3.14 it was off with Postal or TradeSkillMaster until you chose: not your choice, on again once)
	if settings.windowChosen == false then settings.window = true end
	settings.windowChosen = nil
	return settings.window ~= false
end

-- The link back to Wanderer's mailbox, above the game's window: not when you turned Wanderer's mailbox off (the
-- game's window then, as before).
local function LinkWanted()
	local settings = Settings()
	return On() and settings.window ~= false
end

-- Wanderer's mailbox is the one used at this mailbox now.
function ns.WindowInUse() return atMailbox and swap ~= nil and swap:Wanderer() end
function ns.Window() return window end
function ns.CurrentTab() return current end

-- The letters shown, the letter read, the letter written: drawn again (once, a moment after many changes).
local function Draw()
	if not (window and window:IsShown()) then return end
	ns.DrawHeading()
	if current == "inbox" then ns.DrawInbox() end
	if current == "write" then ns.DrawSend() end
end
ns.DrawWindow = Draw
local drawSoon -- (made at Init: Util.Debounce)
function ns.DrawSoon() if drawSoon then drawSoon() else Draw() end end
-- (a take moving on: its buttons and words at once)
ns.TakeChanged = Draw

-- The game's window --------------------------------------------------------------------------------------------

-- (the game puts its window away when the mailbox is out of reach, you walking off: the visit ends with it)
local function HookVisitEnd()
	if endHooked or not MailFrame then return end
	endHooked = true
	MailFrame:HookScript("OnHide", function() ns.VisitEnded() end)
end

-- The game's own tab behind ours: its letter to write shown while ours is (an item right-clicked in the bags
-- goes into the letter, the game's way), its inbox otherwise. Never with a controller: the game's tabs then move
-- its own controller's focus.
local function GameTab(tab)
	if not ns.WindowInUse() then return end
	if not U.UsingPad() and rawget(_G, "MailFrameTab_OnClick") then Safe(_G.MailFrameTab_OnClick, nil, tab) end
	Safe(rawget(_G, "SetSendMailShowing"), tab == 2)
	-- (the game's own fields, out of sight, never keep the keys: they would swallow what you type here)
	for _, name in ipairs({ "SendMailNameEditBox", "SendMailSubjectEditBox", "SendMailBodyEditBox" }) do
		local box = rawget(_G, name)
		if box and box.HasFocus and box:HasFocus() then box:ClearFocus() end
	end
end

-- The game's tab behind not the one ours shows (changed in the game's window, then back here): set again.
local function GameTabWrong(name)
	local send = rawget(_G, "SendMailFrame")
	return not (send and send.IsShown) or (send:IsShown() and true or false) ~= (name == "write")
end

-- The game's window, Wanderer's out of sight (the mailbox stays open). What you were writing goes with it.
function ns.UseGame() swap:GameOnce() end

-- The window ----------------------------------------------------------------------------------------------------

function ns.ShowTab(name)
	if not pages[name] then name = "inbox" end
	local changed = name ~= current
	current = name
	if not window then return end
	for key, page in pairs(pages) do page:SetShown(key == name) end
	window.tabs:Select(name)
	if changed or GameTabWrong(name) then GameTab(name == "write" and 2 or 1) end
	Draw()
end

-- Its pieces, made once by Skin.Window (the frame, heading, sounds and size are the maker's).
local function Build(self)
	window = self
	local margin = self.margin
	-- (opened silently at the mailbox, yet by the player: the controller comes to it, Wanderer's Pad.lua)
	self.padTakes = true
	-- (one line, in a box as tall as the line; its width: DrawHeading)
	self.title:SetSize(320, 20)
	self.title:SetWordWrap(false)
	-- The game's own window, and your money, on the right (the cog and the cross after them).
	self.game = Skin.SwapButton(self, swap, L.GAME_WINDOW_DESC, false)
	-- (the game look: the title in the game's bar; the button level with the cog, the tabs under them: all higher by
	-- the title's room)
	local gameLook = Skin.GameWindows()
	self.gameLook = gameLook
	self.game:SetPoint("RIGHT", self.help, "LEFT", -6, 0)
	self.money = Skin.Text(self, "GameTooltipText", "text")
	-- ("You have", small, over your money; the game look has one line only there: before it)
	self.moneyCaps = Skin.Caps(self, L.YOU_HAVE)
	if gameLook then
		self.money:SetPoint("RIGHT", self.game, "LEFT", -18, 0)
		self.moneyCaps:SetPoint("RIGHT", self.money, "LEFT", -6, 0)
	else
		self.moneyCaps:SetPoint("TOPRIGHT", self.game, "TOPLEFT", -18, 0)
		self.money:SetPoint("TOPRIGHT", self.moneyCaps, "BOTTOMRIGHT", 0, -3)
	end
	-- The tabs, over a thin rule (the page's top: the inbox's tiles come right under it).
	self.ruleOffset = gameLook and 43 or 76
	local rule = Skin.Rule(self)
	rule:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -(margin + self.ruleOffset))
	rule:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	self.tabs = Skin.Tabs(self, { { "inbox", L.TAB_RECEIVED }, { "write", L.TAB_WRITE } }, function(name) ns.ShowTab(name) end)
	self.tabs:SetPoint("BOTTOMLEFT", rule, "TOPLEFT", 0, 0)
	for _, name in ipairs({ "inbox", "write" }) do
		local page = CreateFrame("Frame", nil, self)
		page:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -12)
		page:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
		page:Hide()
		pages[name] = page
	end
	ns.BuildInbox(pages.inbox)
	ns.BuildSend(pages.write)
	-- Closed by hand (its cross, Escape): the visit ends with it, as the game's window does (not when the whole
	-- interface is hidden, Alt+Z: it is still shown then).
	self:HookScript("OnHide", function(shown)
		if shown:IsShown() or not atMailbox or not swap:Wanderer() then return end
		Skin.CancelAsk()
		Safe(rawget(_G, "CloseMail"))
	end)
end

-- At every size (dragged by its corner): the pages laid again, what they show drawn again.
local function Lay()
	for _, page in pairs(pages) do
		if page.Fit then page:Fit() end
	end
	Draw()
end

local function Create()
	Skin.Window({ name = "WandererMailWindow", kicker = L.KICKER, title = "", titleFont = "GameFontNormalLarge", settings = { "module:mail", "MAIL_SOONESTFIRST" },
		help = L.HINT_INBOX .. "\n" .. L.ATTACH_HINT, helpPad = L.HINT_INBOX_PAD .. "\n" .. L.ATTACH_HINT_PAD,
		point = { "TOPLEFT", UIParent, "TOPLEFT", 24, -110 }, save = "mailPos", key = "mail",
		-- (the game's own sounds of the mailbox; quiet when the visit itself opens or ends: the game's window plays them)
		sounds = { "IG_CHARACTER_INFO_OPEN", "IG_CHARACTER_INFO_CLOSE" },
		width = WIDTH, height = HEIGHT, minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		-- (kept in the mail's own settings)
		size = {
			get = function() local settings = Settings() return settings and settings.size end,
			set = function(width, height) W.ChangeEverywhere(function() if Settings() then Settings().size = { width, height } end end) end,
		},
		Build = Build,
		Layout = Lay,
		-- (shown by the player or the visit: the tab asked for, once laid out)
		Fit = function(self, spec)
			self.super.Fit(self, spec)
			self:HookScript("OnShow", function() ns.ShowTab(current) end)
		end,
	})
end

function ns.OpenWindow(tab)
	if tab then current = tab end
	if not window then Create() end
	if window:IsShown() then ns.ShowTab(current) else window:Show() end
end

-- The heading: how many letters wait; your money.
function ns.DrawHeading()
	if not window then return end
	local _, total = ns.Letters()
	if total > 0 then
		window.title:SetText(U.Plural(total, L.TITLE_ONE, L.TITLE_MANY))
	else
		-- (never "none" before the game has answered)
		window.title:SetText(ns.inboxRead == false and L.LOADING_INBOX or L.TITLE_EMPTY)
	end
	window.money:SetText(U.Coins(U.Money()))
	-- (the title up to your money; in the game look it stands in the bar above)
	if not window.gameLook then
		local taken = math.max(U.Measure(window.money, "GetStringWidth", 60), U.Measure(window.moneyCaps, "GetStringWidth", 60))
		window.title:SetWidth(math.max(160, window:GetWidth() - 2 * window.margin - 68 - window.game:GetWidth() - 18 - taken - 16))
	end
	window.tabs:SetBadge("inbox", total > 0 and total or nil, "gold")
end

-- Init ----------------------------------------------------------------------------------------------------------

-- The visit over (the mailbox closed): everything put away.
local function Close()
	atMailbox = false
	Skin.CancelAsk()
	if window and window:IsShown() then
		-- (the game's window plays its own sound as it closes)
		window.quiet = true
		window:Hide()
	end
	swap:End()
	ns.LetterClosed()
	ns.SendClosed()
end

local AT_MAILBOX = { "MAIL_INBOX_UPDATE", "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED", "PLAYER_MONEY",
	"BAG_UPDATE_DELAYED", "UI_ERROR_MESSAGE", "CLOSE_INBOX_ITEM" }

-- (Init only, once Wanderer's check has passed)
function ns.InitWindow()
	drawSoon = U.Debounce(0.1, Draw)
	-- (the game's window kept off-screen, not tucked: Mail.lua reads InboxFrame/SendMailFrame:IsVisible() and polls
	-- SendMailFrame's OnUpdate (the guard line, the chips, the letters' marks), none of which exists under a hidden parent;
	-- the take buttons would vanish)
	swap = Skin.Swap({
		frame = function() return MailFrame end,
		wanted = function() return atMailbox and On() and ns.WindowWanted() end,
		link = L.WINDOW_LINK, linkTip = L.WINDOW_LINK_DESC, linkWanted = LinkWanted,
		-- (what you were writing goes with the game's window, and comes back with ours)
		onGame = function()
			ns.HandDraft(true)
			if window and window:IsShown() then window:Hide() end
			ns.Refresh()
		end,
		onWanderer = function(tab)
			ns.HandDraft(false)
			ns.Refresh()
			ns.OpenWindow(tab)
		end,
	})
	-- the Mail module's own refresh (a setting changed, Wanderer switched off): the window follows it; switched off at
	-- a mailbox, the game's window comes back.
	local refresh = ns.Refresh
	function ns.Refresh()
		refresh()
		if atMailbox and not swap.game and not On() then return swap:GameOnce() end
		if atMailbox and swap.game then swap:Place() end
		ns.DrawSoon()
	end
	local events = CreateFrame("Frame")
	-- The visit over, however the game says it (its event, its window put away, its interaction ended): once.
	local function Ended()
		if not atMailbox then return end
		U.Hear(events, AT_MAILBOX, false)
		Close()
	end
	function ns.VisitEnded()
		C_Timer.After(0, function()
			if atMailbox and not (MailFrame and MailFrame:IsShown()) then Ended() end
		end)
	end
	events:SetScript("OnEvent", function(_, event, ...)
		if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
			local mailbox = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo
			if mailbox and ... == mailbox then Ended() end
			return
		end
		if event == "MAIL_SHOW" then
			if not On() then return end
			atMailbox = true
			U.Hear(events, AT_MAILBOX)
			-- (the box is read when the game answers, MAIL_INBOX_UPDATE; a safety if it never does)
			ns.inboxRead = false
			C_Timer.After(5, function()
				if atMailbox and ns.inboxRead == false then
					ns.inboxRead = true
					ns.DrawSoon()
				end
			end)
			-- The game's window comes with this same event: placed now if it is there, else a moment later (the swap).
			swap:Start()
			HookVisitEnd()
			C_Timer.After(0, function() if atMailbox then HookVisitEnd() end end)
			if swap:Wanderer() then
				current = "inbox"
				ns.LetterOpened()
				if not window then Create() end
				-- (the game's window plays its own sound as the visit begins)
				window.quiet = not window:IsShown()
				ns.OpenWindow("inbox")
				window.quiet = nil
			end
			ns.Refresh()
			return
		elseif event == "MAIL_CLOSED" then
			return Ended()
		end
		if event == "MAIL_INBOX_UPDATE" then ns.inboxRead = true end
		ns.OnSendEvent(event, ...)
		ns.OnLetterEvent(event)
		if event == "UI_ERROR_MESSAGE" then return end
		ns.DrawSoon()
	end)
	U.Hear(events, { "MAIL_SHOW", "MAIL_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" })
end

-- The settings' row changed while at a mailbox: the window chosen now is the one shown.
function ns.WindowSettingChanged()
	if not atMailbox then return end
	if ns.WindowWanted() then
		if swap.game or not (window and window:IsShown()) then swap:UseWanderer(false) end
	elseif not swap.game then
		swap:GameOnce()
	end
end
