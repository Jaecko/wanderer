local _, ns = ...
local L = ns.L

-- Your shopping list anywhere, in a small Wanderer window: what you carry against what you want, what for.
-- A click opens its card (ShoppingCard.lua, as on the auction house's page: taken off there), a Shift+click on
-- an item adds it (how many asked). At the auction house, a button searches them all there. Opened from the
-- bags' heading (the Bags module), a tab on the merchant's window, Wanderer's menu, a key of yours or /wauction.
-- Under it, "Usual rebuys": what Wanderer learned you buy again and again at merchants (its provisions),
-- to read, forget, or add to the list (then bought on arrival, as any line of it). Nothing more is bought.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local WIDTH, HEIGHT = 560, 420

local window, list, rows = nil, nil, {}
local tab -- the merchant's side tab

local Carried = U.ItemCount

-- What Wanderer learned for this character.
local function Provisions()
	local ok, found = pcall(W.Provisions)
	return ok and type(found) == "table" and found or {}
end

-- How many items the list still lacks (those you carry enough of are leaving it).
function ns.ShoppingLack()
	local count = 0
	for id in pairs(ns.Shopping()) do
		if ns.Lacking(id) > 0 then count = count + 1 end
	end
	return count
end

local function Draw()
	if not (list and window and window:IsShown()) then return end
	local offset = list:Clamp(#rows)
	for index, row in ipairs(list.rows) do
		local entry = rows[index + offset]
		local values
		if entry and entry.provision then
			values = { what = L.PROV_WHAT, have = ns.HaveWant(entry.have, entry.want) }
		elseif entry and not entry.header then
			values = {
				what = ns.ShoppingWhat(entry),
				have = ns.HaveWant(entry.have, entry.want),
			}
		end
		-- (always on you: its chip, gold; sold by a merchant: his price beside it)
		local chip = entry and entry.keep and L.CHIP_KEEP or nil
		local merchant = entry and not entry.provision and not entry.header and ns.MerchantPrice and ns.MerchantPrice(entry.id)
		if entry and entry.provision then chip = entry.onList and L.PROV_ON_LIST or nil end
		if merchant then
			local words = L.CHIP_AT_MERCHANT:format(U.Coins(merchant))
			chip = chip and (chip .. U.SEPARATOR .. words) or words
		end
		row:Fill(entry, false, values, chip, "gold")
	end
	list.empty:SetShown(#rows == 0)
end

-- The list's rows, then (when Wanderer learned some) its "Usual rebuys" section: title, then one line each.
local function Gather()
	rows = ns.ShoppingRows()
	local learned = Provisions()
	if learned[1] then
		local wanted = ns.Shopping()
		rows[#rows + 1] = { header = L.PROV_HEADER }
		for _, item in ipairs(learned) do
			rows[#rows + 1] = { id = item.id, name = item.name, provision = true, want = item.usual, have = item.have,
				quality = U.ItemQuality(item.id) or 1, icon = U.ItemIcon(item.id), onList = wanted[item.id] ~= nil,
				tip = L.PROV_TIP }
		end
	end
	-- (the short explanation under the table only while the section is there: Layout)
	if window and window.provLearned ~= (learned[1] ~= nil) then
		window.provLearned = learned[1] ~= nil
		window.Adapt()
	end
	Draw()
end

-- A usual rebuy, clicked: forget it, or add it to the list (its usual count, always on you: bought on arrival
-- when that is on, as the player chose; never otherwise).
local function ProvisionMenu(owner, entry)
	U.Menu(owner, function(_, root)
		root:CreateTitle(entry.name)
		if not entry.onList then
			root:CreateButton(L.PROV_ADD:format(entry.want), function()
				ns.SetShopping(entry.id, entry.want, nil, true)
				Gather()
			end)
		end
		root:CreateButton(L.PROV_FORGET:format(entry.name), function()
			if pcall(W.ForgetProvision, entry.id) then Gather() end
		end)
	end)
end

-- A name the game was fetching (heard only while the window is shown): drawn again.
local names = CreateFrame("Frame")
names:SetScript("OnEvent", U.Debounce(0.3, function() if window and window:IsShown() then Gather() end end))

-- How many you want to carry, asked (a click on its row, an item Shift+clicked, the Bags module's menu): what the
-- list wants already, else a stack. keep: always on you (true), once (false), as it is (nil).
local function Ask(id, keep)
	if not id then return end
	local entry = ns.Shopping()[id]
	local stack = U.ItemMaxStack(id)
	local default = entry and entry.count or (stack > 1 and stack or Carried(id) + 1)
	local prompt = keep and L.LIST_KEEP_HOW_MANY or L.LIST_HOW_MANY
	Skin.AskText(prompt:format((U.ItemLabel(id))), tostring(default), function(text)
		local count = tonumber(text)
		if count and count > 0 then ns.SetShopping(id, math.floor(count), nil, keep) end
	end, 5)
end

-- The most a visit to a merchant may cost, asked (this character's; its button here says it).
local function ShowCap() if window then window.cap:SetLabel(L.LIST_CAP:format(U.Coins(ns.BuyCap() * 10000))) end end
function ns.AskBuyCap()
	Skin.AskText(L.LIST_CAP_ASK, tostring(ns.BuyCap()), function(text)
		local gold = tonumber(text)
		if not (gold and gold >= 1) then return end
		ns.BuyCap(gold)
		ShowCap()
	end, 3)
end

local function Build(self)
	local margin = self.margin
	local intro = Skin.Text(self, "GameTooltipTextSmall", "muted")
	-- (the game look: the title in the game's bar, the intro in its place, left of the cog)
	local gameLook = Skin.GameWindows()
	if gameLook then
		intro:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -8)
	else
		intro:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -6)
	end
	intro:SetJustifyH("LEFT")
	intro:SetText(ns.ShoppingWords("LIST_INTRO"))
	self.intro = intro
	local spec = {
		nameTitle = L.COL_ITEM, rowHeight = ns.ChipRowHeight(), width = WIDTH - margin * 2, rows = 8, most = 40, nameLeast = 120,
		-- A click (left or right): its card beside its row (how many, always on you, your highest price, off it).
		onClick = function(entry)
			local owner
			for _, row in ipairs(list.rows) do if row.entry == entry then owner = row end end
			if entry.provision then return ProvisionMenu(owner, entry) end
			ns.OpenShoppingCard(owner, entry.id)
		end, onDraw = Draw,
		-- (what it is for leaves when the room is short)
		columns = {
			{ key = "what", title = L.COL_FOR, width = 130, justify = "LEFT", drop = 1, grow = 1 },
			{ key = "have", title = L.COL_CARRIED, width = 70 },
		},
	}
	list = Skin.Table(self, spec)
	ns.CapChips(list, spec)
	list:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -10)
	-- (the usual rebuys' explanation, above the two switches; shown with the section)
	self.provNote = Skin.Text(self, "GameTooltipTextSmall", "muted")
	self.provNote:SetJustifyH("LEFT")
	self.provNote:SetText(L.PROV_NOTE)
	self.provNote:Hide()
	-- At the auction house: all of them searched there (its own page).
	self.search = Skin.Button(self, L.SEARCH_ALL, function()
		-- (the auction house closed meanwhile: nothing to search there)
		if not ns.AtAuction() then return self.search:Hide() end
		self:Hide()
		ns.UseWanderer("shopping")
	end, "main")
	self.search:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
	-- Buying on arrival at merchants, for this character (the option of Wanderer's settings, here too), and
	-- its cap: a click changes it.
	self.autoBuy = Skin.Check(self, L.LIST_AUTOBUY, function() return ns.AutoBuy() end, function(value)
		ns.AutoBuy(value)
		self.cap:SetShown(value)
	end, L.AUTOBUY_DESC)
	self.autoBuy:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin + 6 + 22 + 4)
	self.provNote:SetPoint("BOTTOMLEFT", self.autoBuy, "TOPLEFT", 0, 6)
	-- Taking from the bank first, at the banker, for this character.
	self.fromBank = Skin.Check(self, L.LIST_FROMBANK, function() return ns.FromBank() end, function(value) ns.FromBank(value) end,
		L.FROMBANK_DESC)
	self.fromBank:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin + 6)
	self.cap = Skin.SmallButton(self, "", function() ns.AskBuyCap() end, L.LIST_CAP_DESC)
	self.cap:SetPoint("LEFT", self.autoBuy, "RIGHT", 6, 0)
	self:HookScript("OnHide", function() names:UnregisterEvent("GET_ITEM_INFO_RECEIVED") end)
	self:HookScript("OnShow", function()
		names:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		self.intro:SetText(ns.ShoppingWords("LIST_INTRO"))
		list.empty:SetText(ns.ShoppingWords("LIST_EMPTY"))
		self.autoBuy:Refresh()
		self.fromBank:Refresh()
		ShowCap()
		self.cap:SetShown(ns.AutoBuy())
		self.search:SetShown(ns.AtAuction())
		list.offset = 0
		Gather()
	end)
end

-- The list from under the intro (as many lines as its words take) to over the note and the switches; the rows fitted.
local function Layout(self, width, height)
	local margin = self.margin
	local wide = width - margin * 2
	self.intro:SetWidth(wide - (Skin.GameWindows() and 20 or 0))
	self.provNote:SetWidth(wide)
	local top = self:GetTop() and self.intro:GetBottom() and (self:GetTop() - self.intro:GetBottom() + 10) or (margin + 74)
	-- (the usual rebuys' note gives way when it would leave less than three lines, the titles' 18 aside)
	local room = height - top - (margin + 64)
	local note = self.provLearned and room - 34 - 18 >= 3 * ns.ChipRowHeight() or false
	self.provNote:SetShown(note)
	list:Resize(wide, room - (note and 34 or 0))
end

local function Create()
	window = Skin.Window({ name = "WandererAuctionShoppingList", title = L.SHOPPING, settings = "module:auction#AUCTION_AUTOBUY",
		point = { "CENTER", UIParent, "CENTER", 260, 60 }, save = "auctionShoppingPos",
		-- (the least grows with the words: 0 at the usual size)
		key = "shoppingList", width = WIDTH, height = HEIGHT, maxWidth = 900, maxHeight = 1000,
		minWidth = 440 + (ns.ChipRowHeight() - 38) * 8, minHeight = 340 + (ns.ChipRowHeight() - 38) * 6,
		Build = Build, Layout = Layout })
end

function ns.ToggleList()
	-- (off means off: said, nothing opened)
	if not ns.On() then
		if window then window:Hide() end
		return ns.SayOff()
	end
	if not window then Create() end
	window:SetShown(not window:IsShown())
end

-- The merchant's side tab and the bags' link say how many items are still missing.
local function Badges()
	local lack = ns.ShoppingLack()
	if tab then
		tab.count:SetText(lack > 0 and lack or "")
	end
	local marks = ns.Marks()
	if marks.Refresh then marks.Refresh() end
end

-- Auction turned off or on: the merchant's tab with it, the list closed when off.
function ns.ListFollowsSwitch()
	if tab then tab:SetShown(ns.On()) end
	if window and window:IsShown() and not ns.On() then window:Hide() end
end

-- The list changed: this window drawn again, the counts with it.
function ns.RefreshList()
	if window and window:IsShown() then Gather() end
	Badges()
end

-- The merchant's window on the screen: Wanderer's when it stands in place of the game's, then kept out of sight with all
-- it holds, else the game's. A piece of ours beside him stands against that one.
local followers = {}
local function Follow()
	for _, place in ipairs(followers) do place() end
end
function ns.MerchantHost()
	local mine = rawget(_G, "WandererMerchantWindow")
	return mine and mine:IsShown() and mine or MerchantFrame
end

-- place(): puts a piece against ns.MerchantHost(), called at each visit and when the player goes from one window to the other.
function ns.FollowMerchant(place)
	followers[#followers + 1] = place
end

local watched
local function FollowSoon()
	local mine = rawget(_G, "WandererMerchantWindow")
	if mine and watched ~= mine then
		watched = mine
		mine:HookScript("OnShow", FollowSoon)
		mine:HookScript("OnHide", FollowSoon)
	end
	-- (a moment later: both windows have had their say)
	C_Timer.After(0, Follow)
end

-- On the merchant's window, a side tab (as the spellbook's): the list beside him.
local function MerchantTab()
	if tab or not MerchantFrame then return end
	tab = CreateFrame("Button", "WandererAuctionShoppingTab", MerchantFrame)
	tab:SetSize(32, 32)
	tab.padOutside = true
	local function Place()
		local host = ns.MerchantHost()
		if not host then return end
		tab:SetParent(host)
		tab:ClearAllPoints()
		tab:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -48)
	end
	Place()
	ns.FollowMerchant(Place)
	local ground = tab:CreateTexture(nil, "BACKGROUND")
	ground:SetSize(64, 64)
	ground:SetPoint("TOPLEFT", -3, 11)
	ground:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
	local icon = tab:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
	tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	tab.count = tab:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	tab.count:SetPoint("BOTTOMRIGHT", -2, 2)
	tab:SetScript("OnClick", function() ns.ToggleList() end)
	Skin.Tooltip(tab, function()
		local lack = ns.ShoppingLack()
		return L.SHOPPING .. "\n" .. (lack > 0 and L.LIST_LACK:format(lack) or L.LIST_NOTHING)
	end, "ANCHOR_RIGHT")
	Badges()
end

-- For the other addons (the Bags module's heading): the window, how many items it still lacks.
ns.public.ToggleList = function() ns.ToggleList() end
ns.public.ShoppingLack = function() return ns.On() and ns.ShoppingLack() or 0 end -- (off: no count to show)
ns.public.AskShopping = function(id, keep) if ns.TellOff() then Ask(tonumber(id), keep) end end
ns.AskShopping = Ask -- (a result's card, Buy.lua)

-- Wanderer's key binding (the game's key options, W.ModuleName("auction")).
BINDING_HEADER_WANDERERAUCTION = "Wanderer: " .. W.ModuleName("auction")
BINDING_NAME_WANDERERAUCTION_LIST = L.SHOPPING
BINDING_NAME_WANDERERAUCTION_POST_NEXT = L.SELL_ALL_KEY
function WandererAuction_ToggleList() if ns.started then ns.ToggleList() end end

ns.AtStart(function()
	local events = CreateFrame("Frame")
	pcall(events.RegisterEvent, events, "MERCHANT_SHOW")
	pcall(events.RegisterEvent, events, "BAG_UPDATE_DELAYED")
	pcall(events.RegisterEvent, events, "AUCTION_HOUSE_SHOW")
	pcall(events.RegisterEvent, events, "AUCTION_HOUSE_CLOSED")
	events:SetScript("OnEvent", function(_, event)
		if event == "MERCHANT_SHOW" then
			MerchantTab()
			FollowSoon()
			if tab then tab:SetShown(ns.On()) end
			Badges()
		elseif event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
			-- (the button in step with the auction house: read from the event, Window.lua may hear it after)
			if window then window.search:SetShown(event == "AUCTION_HOUSE_SHOW" and ns.On() or false) end
		elseif window and window:IsShown() then
			Gather()
		end
	end)
end)

-- A Shift+click on an item (your bags, a link) while this window is shown, anywhere: added, how many asked (heard
-- by Buy.lua: not while you write in the chat, and the game's stack splitter put away).
ns.OnShiftItem(function(link)
	if not (window and window:IsShown()) or ns.ShoppingPageShown() then return false end
	Ask(U.ItemID(link))
	return true
end, true)
