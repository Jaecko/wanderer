local ADDON, ns = ...
local L = ns.L

-- The auction house, in Wanderer's window: today's page first (Home.lua), then its tabs (to sell, to buy, your
-- auctions and bids, your shopping list...), each a table on the
-- left and what is chosen on the right, one main button per page, a "Help"
-- word per page at the end of the tabs, keys while the pointer is over the
-- window (the page says which, its buttons show them). It opens and closes with the
-- auction house, the game's own window then out of sight; a link brings the
-- game's back (and one beside it, Wanderer's). Its pieces are Wanderer's own
-- (Wanderer.Skin): the windows of Wanderer and its modules look alike.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

ns.WIDTH, ns.HEIGHT = 1040, 660 -- at first; then as you leave it
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 900, 660, 1700, 780
ns.GAP = 20 -- between a table and what is chosen

-- A row of a table with a chip under its name: the name's line and the chip, as tall as the words in use make them
-- (38 at the usual size).
local probe
function ns.ChipRowHeight()
	probe = probe or Skin.Text(UIParent, "GameTooltipText", "text")
	probe:SetText("0")
	probe:Hide()
	-- (the name's line grows, and the chip under it with the lift the table gives a name: a little more than twice as fast)
	return 38 + math.max(0, math.ceil((U.Measure(probe, "GetStringHeight", 14) - 14) * 2.5))
end

-- A chip is never wider than the room its row's name has: too long for it, it leaves, as a column does (a table made
-- with Skin.Table(parent, spec): its spec given again here, to read which columns are gone).
function ns.CapChips(list, spec)
	list:EachRow(function(row)
		local set = row.chip.Set
		function row.chip:Set(text, tone)
			set(self, text, tone)
			if not text then return end
			local room = (list:GetWidth() or 0) - 10 - (spec.icon == false and 6 or (spec.rowHeight or Skin.ROW.normal) + 6) - (spec.action and spec.action + 10 or 0)
			for _, column in ipairs(spec.columns) do
				if not column.gone then room = room - (column.wide or column.width) - 10 end
			end
			if (self:GetWidth() or 0) > room - 10 then self:Hide() end
		end
	end)
end

-- The game's auction house functions, looked up when used.
-- (a debug session on: each one written down with its answer, see Debug.lua)
ns.AH = setmetatable({}, { __index = function(_, key)
	local fn = C_AuctionHouse and C_AuctionHouse[key]
	if ns.debugging and ns.DebugCall then return ns.DebugCall(key, fn) end
	return fn
end })

-- The auction house takes one query at a time: ready for the next one.
-- (the game never saying it is ready, nor anything of its queue, for a while: taken as ready, never stuck for good)
local STUCK = 15 -- seconds
local busySince, lastWord = nil, -math.huge
function ns.Ready()
	if U.Clean(U.Safe(ns.AH.IsThrottledMessageSystemReady)) then
		busySince = nil
		return true
	end
	local now = GetTime()
	busySince = busySince or now
	return now - math.max(busySince, lastWord) > STUCK
end
-- (called by the throttle's words, below)
function ns.HeardThrottle(ready)
	lastWord = GetTime()
	if ready then busySince = nil end
end

local window, money
local pages, order = {}, {}
local current = "home"
local atAuction = false -- the auction house open
local switching = false -- Wanderer's window hidden to show the game's (the auction house stays open)

function ns.On()
	local settings = ns.Settings()
	return settings and settings.enabled and true or false
end

-- Wanderer's window in place of the game's (an option).
function ns.Replace()
	local settings = ns.Settings()
	if not settings then return false end
	-- (before 1.3.32 it was off with Auctionator or TradeSkillMaster until you chose: not your choice, on again once)
	if settings.replaceChosen == false then settings.replace = true end
	settings.replaceChosen = nil
	return settings.replace and true or false
end

-- The window you switch to by its link: kept for the next visits (as the option would).
local function Choose(replace)
	W.ChangeEverywhere(function()
		local settings = ns.Settings()
		if settings then settings.replace = replace and true or false end
	end)
end

-- A page: its name, its tab's label, how it is built (once), what it does when shown and closed, and a
-- count beside its tab (what waits for you there; nil: none) and that count's tone (red by default).
function ns.AddPage(name, label, build, onShow, onClose, badge, badgeTone)
	pages[name] = { label = label, build = build, onShow = onShow, onClose = onClose, badge = badge, badgeTone = badgeTone }
	order[#order + 1] = name
end

-- What a page says under the heading's "?" (what can be done there, its keys): words, or a function giving them.
-- (padText: the same said for a controller, its buttons instead of the mouse's)
function ns.PageHelp(name, text, padText)
	if pages[name] then pages[name].help, pages[name].helpPad = text, padText end
end

-- The keys a page answers while it is shown and the pointer is over the window: onKey(key) gives true when it
-- took the key (it then goes no further), false to leave it to the game.
function ns.PageKeys(name, onKey) if pages[name] then pages[name].onKey = onKey end end

-- An auction's duration (1 to 3), as the game names it (its own words: the durations are its own).
local DURATION_KEYS = { "ONE", "TWO", "THREE" }
function ns.DurationName(index)
	local name = _G["AUCTION_DURATION_" .. (DURATION_KEYS[index] or "TWO")]
	return type(name) == "string" and name or L.DURATION:format(ns.DURATION_HOURS[index] or 8)
end

function ns.IsShown() return window and window:IsShown() or false end
function ns.CurrentPage() return current end
function ns.AtAuction() return atAuction end

-- The tabs: the page shown underlined in gold; a count beside those where something waits.
function ns.RefreshTabs()
	if not (window and window.tabs) then return end
	window.tabs:Select(current)
	for name, page in pairs(pages) do
		local count = page.badge and page.badge()
		window.tabs:SetBadge(name, count, page.badgeTone or "red")
	end
end

function ns.ShowPage(name)
	-- (a page that is no more, asked by an older call: the first one)
	if not pages[name] then name = order[1] end
	current = name
	if not window then return end
	-- (the small title over "Auction house": the page shown)
	window.kicker:SetText(U.Upper(pages[name].label))
	for key, page in pairs(pages) do
		page.frame:SetShown(key == name)
		if page.helpLink then page.helpLink:SetShown(key == name) end
	end
	ns.RefreshTabs()
	if pages[name].onShow then pages[name].onShow() end
end

-- The switches each window's cog shows; the market's own, for its button. (The market's are left out without its figures.)
local MARKET_SETTINGS = { "module:auction#AUCTION_MARKET", "AUCTION_MARKET", "AUCTION_MARKETHOURS", "AUCTION_MARKETHOUSE" }
function ns.WindowSettings() return { "module:auction", "AUCTION_TOOLTIP", "AUCTION_MARKET", "AUCTION_MARKETHOURS", "AUCTION_MARKETHOUSE" } end

-- One of them changed: what is open is drawn again.
function ns.MarketChanged()
	if window and window:IsShown() and pages[current] and pages[current].onShow then pages[current].onShow() end
	if ns.RedrawItemSheet then ns.RedrawItemSheet() end
end

-- The game's window ----------------------------------------------------------------------------------

-- Out of sight while Wanderer's is used (still open: the auction house with it), back in its place
-- otherwise; the kit's swap holds both sides, the link back and the button in our window.
local swap
local forced = false -- Wanderer's window asked for this visit (a link of ours), whatever the option says

-- An item of your bags right-clicked: chosen to sell, here.
local hooked = false
local function HookPost()
	local frame = _G.AuctionHouseFrame
	if hooked or not frame then return end
	hooked = true
	if frame.SetPostItem then
		hooksecurefunc(frame, "SetPostItem", function(_, location)
			-- (only while Wanderer's window is the one used here: never once Auction is switched off)
			if atAuction and swap:Wanderer() and ns.SellLocation then ns.SellLocation(location) end
		end)
	end
end

local Create

-- The swap, made once the kit is known to be there (Init).
local function MakeSwap()
	-- (the game's window kept off-screen, not tucked: AuctionHouseFrame registers its events in OnShow, the errors, the
	-- post warning and error dialogs, the created and won notices, and sets its display mode there; a tucked one would
	-- never hear them, and the game's own posting would go silent)
	swap = Skin.Swap({
		frame = function() return _G.AuctionHouseFrame end,
		wanted = function() return atAuction and (forced or ns.Replace()) end,
		choose = function(on) Choose(on) end,
		link = L.AUCTION_HOUSE,
		point = { "TOPLEFT", "TOPRIGHT", 6, -4 },
		onGame = function()
			forced = false
			if window and window:IsShown() then
				switching = true
				window:Hide()
				switching = false
			end
		end,
		onWanderer = function() ns.Open() end,
	})
end

-- The game's window, Wanderer's out of sight (the auction house stays open).
function ns.UseGame() swap:GameOnce() end

-- Wanderer's window, the game's out of sight (on a page, else the last one).
function ns.UseWanderer(page)
	if page then current = page end
	forced = true
	swap:UseWanderer()
	-- (outside a visit the swap opens nothing: the window comes up all the same)
	if not swap.visiting then ns.Open() end
end

-- The window ----------------------------------------------------------------------------------------

local function Build(self)
	local margin = self.margin
	-- (a title is one line, whatever the room)
	if self.title.SetWordWrap then self.title:SetWordWrap(false) end
	-- Your money, and the game's own window, on the right (the page's "?", the cog and the cross after them).
	local game = Skin.SwapButton(self, swap, L.GAME_WINDOW_DESC)
	-- (the game look: the heading in the game's bar; the button level with the cog, left of the page's "?" (18)
	-- by it; the tabs under that line, all higher by the title's room)
	local gameLook = Skin.GameWindows()
	local cog = gameLook and self.cog
	if cog then game:SetPoint("RIGHT", cog, "LEFT", -(2 + 18 + 6), 0)
	else game:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(margin + 54), -margin + 2) end
	money = Skin.Text(self, "GameTooltipText", "text")
	money:SetPoint("RIGHT", game, "LEFT", -18, -7)
	-- ("You have", small, over it, as in the mailbox's window)
	Skin.Caps(self, L.YOU_HAVE):SetPoint("BOTTOMRIGHT", money, "TOPRIGHT", 0, 3)
	-- (where the money is today: its own window, open anywhere)
	self.gold = Skin.SmallButton(self, L.GOLD_BUTTON, function() ns.ToggleGold() end, L.GOLD_BUTTON_DESC)
	self.gold:SetPoint("RIGHT", money, "LEFT", -34, 6)
	-- (the market's prices and advice, what to show of them: only while its figures are there, Market.lua)
	self.market = Skin.SmallButton(self, L.MARKET_BUTTON, function() W.QuickSettings(self.market, MARKET_SETTINGS, L.MARKET_BUTTON) end, L.MARKET_OPTION_DESC)
	self.market:SetPoint("RIGHT", self.gold, "LEFT", -10, 0)
	self.market:SetShown(ns.MarketThere and ns.MarketThere() or false)
	self:HookScript("OnShow", function() self.market:SetShown(ns.MarketThere and ns.MarketThere() or false) end)
	-- The tabs, in a row, the one shown underlined.
	local rule = Skin.Rule(self)
	-- (under the title, whatever the size of the words: 35 under it as it stands at the usual size)
	if gameLook then rule:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -(margin + 44))
	else rule:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -35) end
	rule:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	local list = {}
	for _, name in ipairs(order) do list[#list + 1] = { name, pages[name].label } end
	self.tabs = Skin.Tabs(self, list, function(name) ns.ShowPage(name) end)
	self.tabs:SetPoint("BOTTOMLEFT", rule, "TOPLEFT", 0, 0)
	for _, name in ipairs(order) do
		local page = pages[name]
		page.frame = CreateFrame("Frame", nil, self)
		page.frame:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -14)
		page.frame:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
		page.build(page.frame)
		-- What can be done on this page: the heading's "?" (the suite's one place for help), shown with its page.
		if page.help then
			page.helpLink = Skin.Help(self, function()
				local words = U.UsingPad() and page.helpPad or page.help
				if type(words) == "function" then words = words() end
				return words
			end, "HEADING")
			page.helpLink:Hide()
		end
	end
	-- Keys: the page's, while the pointer is over the window (never a key taken from the game by surprise).
	self:SetScript("OnKeyDown", function(shown, key) ns.OnKey(shown, key) end)
	self:HookScript("OnShow", function()
		ns.ShowMoney()
		ns.ShowPage(current)
		ns.Keys(true)
	end)
	-- Closed by hand (its cross, Escape): the auction house with it, as the game's window does (not when
	-- the whole interface is hidden, Alt+Z: it is still shown then).
	self:HookScript("OnHide", function(hidden)
		ns.Keys(false)
		if switching or hidden:IsShown() or not atAuction or not swap:Wanderer() then return end
		U.Safe(ns.AH.CloseAuctionHouse)
	end)
end

-- Each page's tables and panes take the room the window gives (page.frame:Fit(height, width)).
local function Layout(self, width)
	for _, page in pairs(pages) do
		local height = page.frame:GetHeight()
		if page.frame.Fit and height and height > 0 then page.frame:Fit(height, width - 2 * self.margin) end
	end
end

function Create()
	-- (not "WandererAuction": the prices shared with the other addons)
	-- No sound of its own: it opens and closes with the auction house, whose own window (kept shown, aside)
	-- already plays the game's auction sounds; its cross plays none either.
	window = Skin.Window({ name = "WandererAuctionWindow", title = L.AUCTION_HOUSE, titleFont = "GameFontNormalLarge",
		settings = ns.WindowSettings(), point = { "TOPLEFT", UIParent, "TOPLEFT", 24, -110 }, save = "auctionPos", key = "auction", sounds = false,
		-- (the least grows with the words: 0 at the usual size, 10 at the greatest the player may choose)
		width = ns.WIDTH, height = ns.HEIGHT, minWidth = MIN_WIDTH + (ns.ChipRowHeight() - 38) * 5, minHeight = MIN_HEIGHT + (ns.ChipRowHeight() - 38) * 4,
		maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		-- (the size it was left at, kept with the other settings of Auction)
		size = {
			get = function() return ns.Settings() and ns.Settings().size end,
			set = function(width, height) W.ChangeEverywhere(function() if ns.Settings() then ns.Settings().size = { width, height } end end) end,
		},
		Build = Build, Layout = Layout })
end

-- Keys ------------------------------------------------------------------------------------------------------
-- The window hears the keys while it is shown, out of a fight (the game keeps them then): each one goes on to
-- the game unless the page shown takes it, and only while the pointer is over the window (a key pressed to
-- chat, jump or walk never posts anything).

function ns.Keys(on)
	if not window then return end
	on = on and window:IsShown() and not InCombatLockdown()
	if window.EnableKeyboard then pcall(window.EnableKeyboard, window, on and true or false) end
	if on and window.SetPropagateKeyboardInput then pcall(window.SetPropagateKeyboardInput, window, true) end
end

function ns.OnKey(self, key)
	-- (a key that could not be kept from the game does nothing here)
	if InCombatLockdown() then return end
	local page = pages[current]
	local take = false
	if page and page.onKey and self:IsMouseOver() and not Skin.Asking() then
		local ok, taken = pcall(page.onKey, key)
		take = ok and taken and true or false
	end
	if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, not take) end
end

-- A key's word inside a button, at its right (the gesture that also does it). main: the gold button (its words'
-- color, a little softer).
function ns.KeyLabel(button, word, main)
	local label = Skin.Text(button, "GameTooltipTextSmall", main and "onGold" or "text")
	label:SetPoint("RIGHT", button, "RIGHT", -12, 0)
	label:SetAlpha(main and 0.8 or 0.6)
	label:SetText(word or "")
	button.keyLabel = label
	-- (its words on the left, the key on the right: never on top of each other, in either look)
	local caption = button.caption or (button.GetFontString and button:GetFontString())
	-- Room for both, with air between them (no: the key's word is the one to leave).
	function button:KeyFits()
		return type(caption) == "table"
			and U.Measure(caption, "GetStringWidth", 0) + U.Measure(label, "GetStringWidth", 0) + 14 + 12 + 10 <= (self:GetWidth() or 0)
	end
	if type(caption) == "table" and caption.ClearAllPoints then
		local function Place(dx, dy)
			caption:ClearAllPoints()
			caption:SetPoint("LEFT", button, "LEFT", 14 + dx, dy)
		end
		Place(0, 0)
		if caption.SetJustifyH then caption:SetJustifyH("LEFT") end
		-- (Wanderer's button presses its words to the middle: pressed here where they stand; the game's moves them itself)
		if not (Skin.GameWindows()) then
			button:SetScript("OnMouseDown", function(self)
				if not self:IsEnabled() then return end
				Place(1, -1)
				if self.ground then self.ground:SetVertexColor(0.8, 0.8, 0.8) end
			end)
			button:SetScript("OnMouseUp", function(self)
				Place(0, 0)
				if self.ground then self.ground:SetVertexColor(1, 1, 1) end
			end)
		end
	end
	return label
end

-- A price to type ---------------------------------------------------------------------------------------------
-- The kit's three boxes, gold, silver, copper. opts { width, height, big (the large font), onChange(copper) (typed
-- only), tip }. box:Set(copper) (never calls onChange), box:Get(), box.input.
function ns.PriceBox(parent, opts)
	opts = opts or {}
	return Skin.Money(parent, function(copper, typed)
		if typed and opts.onChange then opts.onChange(copper) end
	end, { width = opts.width, height = opts.height, big = opts.big, tip = opts.tip })
end

-- An amount one step up or down (a controller's cross): 1 silver under 1 gold, 10 silver under 10 gold, 1 gold
-- above; never under the floor (nothing by default). times: that many steps at once.
local SILVER, GOLD = 100, 10000
function ns.MoneyStep(now, direction, floor, times)
	now = now or 0
	-- (going down, the step is the one of the amount just under)
	local measure = direction > 0 and now or now - 1
	local size = measure < GOLD and SILVER or measure < 10 * GOLD and 10 * SILVER or GOLD
	return math.max(floor or 0, now + direction * size * (times or 1))
end

-- A price box a controller steps, nothing typed: reached by the pad, the cross's left and right step it, said
-- under it when it stops there. title: the tooltip's first line; floor(): the least it takes (nothing: 0);
-- onStep(copper) once stepped.
function ns.PadSteps(box, title, floor, onStep)
	box.padAdjust = function(self, delta, repeats)
		-- (held: ten at a time after a moment, a hundred after a longer one, as the kit's money boxes)
		repeats = repeats or 0
		local times = repeats >= 25 and 100 or repeats >= 10 and 10 or 1
		local copper = ns.MoneyStep(self:Get(), delta > 0 and 1 or -1, floor and floor() or 0, times)
		if copper == self:Get() then return end
		self:Set(copper)
		onStep(copper)
	end
	Skin.Tooltip(box, function() return U.UsingPad() and { title, L.HIGHEST_STEPS_PAD } or nil end, "ANCHOR_TOP")
end

-- Your money, at the top.
function ns.ShowMoney()
	if money then money:SetText(U.Coins(U.Money())) end
end

function ns.Open(page)
	if page then current = page end
	if not window then Create() end
	if window:IsShown() then ns.ShowPage(current) else window:Show() end
end

function ns.Close()
	atAuction = false
	ns.SetCut(false)
	-- A question left open answers nothing once the auction house is gone.
	Skin.CancelAsk()
	ns.Hear(false)
	ns.browsing = nil
	if window then window:Hide() end
	forced = false
	swap:End()
	for _, page in pairs(pages) do
		if page.onClose then page.onClose() end
	end
	current = order[1]
end

-- An item by its key: name, quality, icon, link (the game may send them a moment later: false then).
function ns.Describe(entry)
	entry.asked = (entry.asked or 0) + 1
	local info = entry.asked <= 4 and U.Safe(ns.AH.GetItemKeyInfo, entry.key) or nil
	if type(info) ~= "table" then
		if (entry.name or "") == "" then
			local name, link, quality = U.ItemInfo(entry.id)
			entry.name = name or U.LinkName(entry.link) or ""
			entry.link = entry.link or link
			entry.quality = quality or entry.quality or 1
			entry.icon = entry.icon or U.ItemIcon(entry.id)
		end
		return false
	end
	entry.name, entry.quality, entry.icon = U.Clean(info.itemName) or "", U.Clean(info.quality) or 1, U.Clean(info.iconFileID)
	entry.commodity = U.Clean(info.isCommodity) and true or false
	entry.described = true
	if not entry.link then
		local _, link = U.ItemInfo(entry.id)
		entry.link = link
	end
	return true
end

-- "Short", "Long"... (the game's words for the time left).
function ns.TimeLeft(band)
	return band and _G["AUCTION_TIME_LEFT" .. (band + 1)] or ""
end

-- Init ------------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
ns.Events = {} -- event -> handlers of the pages (heard only while the auction house is open)
-- The page whose browse query was sent last ("buy", "shopping", "sell"): the results it brings are its own.
ns.browsing = nil
function ns.Listen(event, handler)
	ns.Events[event] = ns.Events[event] or {}
	table.insert(ns.Events[event], handler)
end
for _, event in ipairs({ "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT",
	"AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }) do
	ns.Listen(event, function() ns.HeardThrottle(false) end)
end
ns.Listen("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() ns.HeardThrottle(true) end)

-- The pages' events: heard at the auction house, let go when it closes.
function ns.Hear(on)
	for event in pairs(ns.Events) do
		pcall(on and events.RegisterEvent or events.UnregisterEvent, events, event)
	end
end

events:SetScript("OnEvent", function(_, event, ...)
	if event == "AUCTION_HOUSE_SHOW" then
		if not ns.On() then return end
		atAuction = true
		ns.HeardThrottle(true) -- (a new visit starts clean)
		ns.Hear(true)
		-- (the cut of this auction house: a neutral one takes more)
		ns.SetCut(ns.NeutralHouse())
		forced = false
		-- The game's window comes with this same event: placed now if it is there, else a moment later (the swap).
		HookPost()
		if not swap then return end
		swap:Start()
		C_Timer.After(0, function() if atAuction then HookPost() end end)
		if swap:Wanderer() then ns.Open() end
		-- (what you follow, looked at on arrival: the tabs say what waits)
		if ns.OnArrive then ns.OnArrive() end
		return
	elseif event == "AUCTION_HOUSE_CLOSED" then
		-- (a visit of ours only: Auction off, or a page never shown, has nothing to put away)
		if atAuction or ns.IsShown() then ns.Close() end
		return
	end
	-- (a page's error is reported, the others go on)
	for _, handler in ipairs(ns.Events[event] or {}) do U.Try(handler, ...) end
end)

ns.Listen("PLAYER_MONEY", function() ns.ShowMoney() end)
-- (in a fight the game keeps the keys: given back after)
ns.Listen("PLAYER_REGEN_DISABLED", function() ns.Keys(false) end)
ns.Listen("PLAYER_REGEN_ENABLED", function() ns.Keys(true) end)

function ns.Init()
	if not (W and W.RegisterModule) then return end
	MakeSwap()
	-- A character let go in Wanderer (its characters window): its shopping list, buying and sales book let go here too.
	W.OnCharacterForgotten(function(key)
		local characters = ns.DB().characters
		if type(characters) == "table" then characters[key] = nil end
		if ns.ForgetLedger then ns.ForgetLedger(key) end
	end)
	-- Your shopping list bought here (its purchase on arrival, this character's choice): Wanderer's provisions
	-- leave it to us then; that choice off, they restock it as before.
	W.AddBuyRule(function(id) return ns.On() and ns.AutoBuy() and ns.Shopping()[id] ~= nil end)
	-- What Auction made junk, uncommon or better: never sold at a merchant without your click.
	W.AddJunkRule(ns.JunkRule)
	ns.InitGearOffers()
	-- (Wanderer's verdict on items: what this auction house made junk is worth more at a merchant)
	W.ItemVerdict(function(item)
		if not ns.On() then return end
		-- (no longer junk in the Bags module: its mark here goes with it)
		ns.JunkRule(item.id)
		if ns.MadeJunk(item.id) then return { keep = false, text = L.VERDICT_BETTER_AT_MERCHANT, weight = 35 } end
	end, "auction")
	W.RegisterModule({
		key = "auction",
		addon = ADDON,
		slash = "/wauction",
		title = W.ModuleName("auction"),
		news = L.NEWS_LINES,
		newSettings = { "AUCTION_MARKET" }, -- (what the version published before did not have)
		-- (autoBuy, buyCap: each character's now, kept with its list; read once as its start)
		defaults = { enabled = true, replace = true, duration = "2", tooltip = true,
			autoBuy = false, buyCap = 5, toMerchant = true, market = true, marketHours = true, marketHouse = true },
		-- Wanderer's menu: the shopping list, anywhere.
		launcher = { label = L.SHOPPING, open = function() ns.ToggleList() end },
		refresh = function()
			-- (switched off at the auction house, its window or the game's in use: let go, the link back with it)
			if not ns.On() then
				if ns.IsShown() or atAuction then ns.Close() end
				local sheet = ns.ItemSheetWindow and ns.ItemSheetWindow()
				if sheet then sheet:Hide() end
				if ns.CloseGold then ns.CloseGold() end
			end
			ns.ListFollowsSwitch()
			-- (an open merchant's links and the profession's button follow at once)
			if ns.RefreshMerchant then ns.RefreshMerchant() end
			if ns.RefreshCrafting then ns.RefreshCrafting() end
		end,
		-- (as every page: the switch, the essentials, what is done for you)
		options = function(o)
			local enabled = o.Checkbox("auction", "enabled", L.MODULE_SWITCH:format(W.ModuleName("auction")), L.ENABLE_DESC)
			local on = o.IsOn("auction", "enabled")
			ns.Replace()
			o.Under(o.Checkbox("auction", "replace", L.REPLACE, L.REPLACE_DESC), enabled, on)
			o.Under(o.Dropdown("AUCTION_DURATION", L.DURATION_DEFAULT, L.DURATION_DESC, "2",
				{ { "1", ns.DurationName(1) }, { "2", ns.DurationName(2) }, { "3", ns.DurationName(3) } },
				function() return ns.Settings() and ns.Settings().duration or "2" end,
				function(value) if ns.Settings() then ns.Settings().duration = value end end), enabled, on)

			-- Over items, anywhere: the auction price in the tooltips.
			o.Header(L.SECTION_OVER_ITEMS)
			o.Under(o.Checkbox("auction", "tooltip", L.TOOLTIP, L.TOOLTIP_DESC), enabled, on)

			-- The market of the hour, with its figures only: nothing of it for those without them.
			local function NoMarket() return not (ns.MarketThere and ns.MarketThere()) end
			o.Header(L.SECTION_MARKET).hidden = NoMarket
			local market = o.Under(o.Checkbox("auction", "market", L.MARKET_OPTION, L.MARKET_OPTION_DESC, ns.MarketChanged), enabled, on)
			market.hidden = NoMarket
			local marketOn = o.IsOn("auction", "market")
			o.Under(o.Checkbox("auction", "marketHours", L.MARKET_HOURS, L.MARKET_HOURS_DESC, ns.MarketChanged), market, marketOn).hidden = NoMarket
			o.Under(o.Checkbox("auction", "marketHouse", L.MARKET_HOUSE, L.MARKET_HOUSE_DESC, ns.MarketChanged), market, marketOn).hidden = NoMarket

			o.Header(L.GOLD_TITLE)
			-- Where the money is today: its window (also /wauction gold, a key of yours).
			o.Under(o.Button(L.GOLD_TITLE, L.OPEN, L.GOLD_BUTTON_DESC, function() ns.OpenGold() end), enabled, on)

			-- The shopping list: its window, and what is done for it at merchants and bankers (this character).
			o.Header(L.SHOPPING)
			o.Under(o.Button(L.SHOPPING, L.OPEN_LIST, L.OPEN_LIST_DESC, function() ns.ToggleList() end), enabled, on)
			-- The sales book's totals, written in the chat (also /wauction bilan).
			o.Under(o.Button(L.LEDGER_BUTTON, L.LEDGER_SHOW, L.LEDGER_BUTTON_DESC, function() ns.LedgerReport() end), enabled, on)
			o.Automations(function()
				-- At merchants: what the shopping list lacks, bought on arrival (off), for this character (its cap: in
				-- the shopping list's window).
				local autoBuy = o.Under(o.Toggle("AUCTION_AUTOBUY", L.AUTOBUY .. " " .. L.THIS_CHARACTER, L.AUTOBUY_DESC, false, function() return ns.AutoBuy() end,
					function(value) ns.AutoBuy(value) end), enabled, on)
				-- (its cap, the shopping list's own setting: here too, a click asks the new one)
				o.Under(o.Button(L.AUTOBUY_CAP, function() return U.Coins(ns.BuyCap() * 10000) end, L.LIST_CAP_DESC, function() ns.AskBuyCap() end),
					type(autoBuy) == "table" and autoBuy or enabled, function() return on() and ns.AutoBuy() end)
				-- At the banker: what the list lacks, taken from the bank first (off), for this character.
				o.Under(o.Toggle("AUCTION_FROMBANK", L.FROMBANK .. " " .. L.THIS_CHARACTER, L.FROMBANK_DESC, false, function() return ns.FromBank() end,
					function(value) ns.FromBank(value) end), enabled, on)
				-- (with the Bags module: set aside for the auction house, but more at a merchant: junk, sold at the next one)
				local toMerchant = o.Under(o.Checkbox("auction", "toMerchant", L.TO_MERCHANT, L.TO_MERCHANT_DESC), enabled, on)
				-- (it works through the Bags module's marks: greyed with the reason without it)
				o.Needs(toMerchant, ns.BagsLoaded, L.MODULE_NEEDED:format(W.ModuleName("bags")))
			end)
		end,
	})
	pcall(events.RegisterEvent, events, "AUCTION_HOUSE_SHOW")
	pcall(events.RegisterEvent, events, "AUCTION_HOUSE_CLOSED")
	-- (each file's events, hooks and town line, the table for the other addons: only now)
	ns.Start()
	ns.InitTooltip()
	if ns.InitItemSheet then ns.InitItemSheet() end
	SLASH_WANDERERAUCTION1 = "/wauction"
	-- ("/wauction debug": a debug session on or off, "/wauction debug clear": emptied; see Debug.lua)
	SlashCmdList.WANDERERAUCTION = function(text)
		local word, rest = strtrim(text or ""):match("^(%S*)%s*(.-)$")
		if word and word:lower() == "debug" and ns.DebugCommand then return ns.DebugCommand(rest) end
		if word and word:lower() == "gear" and ns.GearReport then return ns.GearReport() end
		if word and (word:lower() == "bilan" or word:lower() == "sales") then return ns.LedgerReport() end
		if word and (word:lower() == "or" or word:lower() == "gold") then return ns.ToggleGold() end
		-- ("/wauction fiche <item's link>": the item's sheet; Shift+click an item to write its link)
		if word and (word:lower() == "fiche" or word:lower() == "sheet") then
			-- (its colour as a number or a name, "|cnIQ2:": both are written by the game; an item's number: a whole one)
			local number = #rest <= 9 and tonumber(rest:match("^%d+$")) or 0
			local link = rest:match("(|c[^|]*|Hitem:.-|h|r)") or rest:match("|H(item:[^|]+)|h") or (number > 0 and number)
			if link then return ns.ShowItemSheet(link) end
			return W.Print(L.SHEET_HOW)
		end
		-- ("/wauction buy": purchases made from Wanderer or in the game's window; "/wauction buy retry": from Wanderer again)
		if word and (word:lower() == "buy" or word:lower() == "achat") then
			if rest:lower() == "retry" then return ns.BuyRetry() end
			return ns.BuyReport()
		end
		ns.ToggleList()
	end
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
