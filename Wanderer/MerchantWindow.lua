local _, ns = ...
local L = ns.L

-- Wanderer's merchant window (option, on): at a merchant, one window in place of the game's. His goods in one
-- list (no pages): each with its square, its name in its quality's color, its lot, what is left when he has
-- few, its price in gold or in the tokens and items he asks; marked when you cannot use it (red), when you know
-- it already, when it is better for you than what you wear, when your shopping list lacks it (Wanderer
-- Auction). A search, the class filter of the game. A click on a row: how many you want, each choice with its
-- price (no arithmetic); its right click or its Buy button: one lot, as the game's right click. Every purchase
-- goes through the game's own confirmations (tokens, items that cannot be returned, an expensive item). The
-- buy back page; repairs (yours, the guild's, one item) with their cost; the junk sold on a click; the
-- provisions running low with their Fill up. The game's window stays open out of sight (tucked under a hidden
-- parent before it opens: still shown for the game, never drawn, no click, nothing of its own set-up; see
-- U.GameWindowAway): a right click on an item of your bags still sells it, and its button brings it back (a link
-- above it comes back here).

local U = ns.Util
local Skin = ns.Skin
local Safe, Clean = U.Safe, U.Clean
local function G(name) return rawget(_G, name) end

local WIDTH, HEIGHT = 640, 660
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 460, 420, 1000, 1100
local ROW = 40
local MADE_ROWS = 30 -- rows made; as many shown as the window holds
local HIGH_PRICE = 1500000 -- the game's own line for an expensive purchase (MERCHANT_HIGH_PRICE_COST)
local MAX_COSTS = 3 -- tokens and items a price may ask (MAX_ITEM_COST)
local RECIPE, MISC = 9, 15 -- item classes whose tooltip may say "Already known"

local window, swap, list, proxy
local open = false -- at a merchant
local switching = false -- Wanderer's window hidden to show the game's (the merchant stays open)
local page = "goods" -- "goods" or "buyback"
local query = ""
local entries = {}
local columns -- the list's shape (Skin.Table's spec)
local asked -- the question open about one of his goods (Skin.Ask's), put away with the visit
local known = {} -- this visit: "index:id" -> known (read once from its tooltip)

-- Reading the merchant ------------------------------------------------------------------------------------------

-- An item he sells: U.MerchantInfo's (name, icon, price, lot, available, purchasable, usable, extended, quest) with
-- { index, id, link, quality, maxStack, refundable, costs = { { icon, value, link, currency } }, afford }; or nil.
local function Offer(index)
	local o = U.MerchantInfo(index)
	if not o.name then return nil end
	o.index, o.price = index, o.price or 0
	o.id = Clean(Safe(GetMerchantItemID, index))
	o.link = Clean(Safe(G("GetMerchantItemLink"), index))
	o.quality = o.id and U.ItemQuality(o.id) or nil
	o.maxStack = math.max(o.lot, Clean(Safe(GetMerchantItemMaxStack, index)) or o.lot)
	local refundable = C_MerchantFrame and C_MerchantFrame.IsMerchantItemRefundable
	o.refundable = not refundable or Clean(Safe(refundable, index)) ~= false
	o.costs = {}
	if o.extended and (Clean(Safe(GetMerchantItemCostInfo, index)) or 0) > 0 then
		for cost = 1, MAX_COSTS do
			local icon, value, link, currency = Safe(GetMerchantItemCostItem, index, cost)
			icon = Clean(icon)
			if icon then
				o.costs[#o.costs + 1] = { icon = icon, value = Clean(value) or 0, link = Clean(link), currency = Clean(currency) }
			end
		end
	end
	local afford = G("CanAffordMerchantItem")
	if afford then
		o.afford = Clean(Safe(afford, index)) ~= false
	else
		o.afford = U.Money() >= o.price
	end
	return o
end
ns.MerchantOfferInfo = Offer -- (tests)

-- What one costs for count items (whole lots): its gold and what else he asks.
local function Lots(o, count) return math.max(1, math.ceil((count or o.lot) / o.lot)) end
local function PriceText(o, count, colored)
	local lots = Lots(o, count)
	local parts = {}
	if o.price > 0 then
		parts[#parts + 1] = U.Coins(o.price * lots, colored and not o.afford and Skin.COLORS.bad or nil)
	end
	for _, cost in ipairs(o.costs) do
		parts[#parts + 1] = ("%d|T%s:0:0:2:0|t"):format(cost.value * lots, tostring(cost.icon))
	end
	return table.concat(parts, "  ")
end

-- A recipe (or a pet, a mount) its tooltip says you know already (read once a visit).
local KNOWN_WORDS = G("ITEM_SPELL_KNOWN")
local function Known(o)
	if not (o.id and KNOWN_WORDS) then return false end
	local key = o.index .. ":" .. o.id
	if known[key] ~= nil then return known[key] end
	local class = select(6, U.ItemInstant(o.id))
	local found, told = false, true
	if (class == RECIPE or class == MISC) and C_TooltipInfo and C_TooltipInfo.GetMerchantItem then
		local data = Safe(C_TooltipInfo.GetMerchantItem, o.index)
		local lines = U.TooltipLines(type(data) == "table" and data.lines or nil)
		for _, line in ipairs(lines) do
			if line.text == KNOWN_WORDS then found = true end
		end
		told = lines[1] ~= nil
	end
	-- (a tooltip not told yet: read again at the next drawing)
	if told then known[key] = found end
	return found
end

-- How many your shopping list (the Auction module) still lacks of it (your bags alone counted, as the list does), or nil.
local function ShoppingLack(id)
	local auction = rawget(_G, "WandererAuction")
	if not (id and type(auction) == "table" and auction.Lacking) then return nil end
	local lack = tonumber((select(2, pcall(auction.Lacking, id))))
	return lack and lack > 0 and lack or nil
end

-- The mark under its name (one, the most useful): words and a tone.
local function Mark(o)
	if not o.usable then return L.MERCHANT_CANNOT_USE, "red" end
	if not o.purchasable then return L.MERCHANT_NOT_YET, "red" end
	if Known(o) then return L.MERCHANT_KNOWN, "grey" end
	if o.available == 0 then return L.MERCHANT_SOLD_OUT, "grey" end
	local gain = o.link and ns.UpgradeGain(o.link)
	if gain then return L.ITEM_BETTER:format(gain), "green" end
	local lack = ShoppingLack(o.id)
	if lack then return L.MERCHANT_SHOPPING:format(lack), "blue" end
	if o.quest then return L.MERCHANT_QUEST, "gold" end
	return nil
end
ns.MerchantMark = Mark -- (tests)

-- Buying --------------------------------------------------------------------------------------------------------

-- The merchant still there, still selling this item at this place.
local function Still(o)
	return open and Clean(Safe(GetMerchantItemID, o.index)) == o.id
end

-- The game's own item button, as its window would hand it to its confirmations (never one of its own: ours,
-- unseen). Its confirmations then ask exactly as they ask in the game's window.
local function Proxy(o)
	if not proxy then
		proxy = CreateFrame("Button")
		proxy:Hide()
	end
	proxy:SetID(o.index)
	proxy.price = o.price
	proxy.extendedCost = o.extended or nil
	proxy.showNonrefundablePrompt = not o.refundable or nil
	proxy.link, proxy.name, proxy.texture, proxy.count = o.link, o.name, o.icon, o.lot
	return proxy
end

-- Asked here first, then bought.
local function AskBuy(o, quantity)
	asked = Skin.Ask(L.MERCHANT_ASK_BUY:format(quantity, o.name, PriceText(o, quantity)), function()
		if Still(o) then Safe(G("BuyMerchantItem"), o.index, quantity) end
	end)
end

-- count of it bought (whole lots), the game's way: what costs tokens or cannot be returned through its
-- confirmation, an expensive lot through its own; a larger amount above the expensive line asked here first.
-- Nothing bought when the merchant changed meanwhile.
local function Buy(o, count)
	if not (o and Still(o)) then return end
	local buy = G("BuyMerchantItem")
	local confirmExtended, confirmHigh = G("MerchantFrame_ConfirmExtendedItemCost"), G("MerchantFrame_ConfirmHighCostItem")
	local quantity = Lots(o, count) * o.lot
	local single = quantity == o.lot
	if o.extended or not o.refundable then
		if confirmExtended then return Safe(confirmExtended, Proxy(o), not single and quantity or nil) end
		return AskBuy(o, quantity)
	end
	if o.price * Lots(o, quantity) >= HIGH_PRICE then
		if single and confirmHigh then return Safe(confirmHigh, Proxy(o)) end
		return AskBuy(o, quantity)
	end
	if single then Safe(buy, o.index) else Safe(buy, o.index, quantity) end
end
ns.MerchantBuy = Buy -- (tests)

-- The most of it one purchase may take: a stack (as the game's split), what he has left, what you can pay; true when
-- your purse is what stops it.
local function Most(o)
	local most, poor = o.maxStack, false
	if o.available and o.available >= 0 then most = math.min(most, o.available * o.lot) end
	local function Pay(lots) if lots * o.lot < most then most, poor = lots * o.lot, true end end
	if o.price > 0 then Pay(math.floor(U.Money() / o.price)) end
	for _, cost in ipairs(o.costs) do
		if cost.link and not cost.currency and cost.value > 0 then
			Pay(math.floor(U.ItemCount(U.ItemID(cost.link) or 0) / cost.value))
		end
	end
	return math.max(0, most), poor
end

-- How many: a card of choices beside the row, each with its price.
local function HowMany(owner, o)
	local most, poor = Most(o)
	local rows = {}
	local function Add(count, words)
		count = Lots(o, count) * o.lot
		for _, row in ipairs(rows) do if row.count == count then return end end
		rows[#rows + 1] = { text = words:format(count), right = PriceText(o, count), count = count, glyph = "plus",
			onClick = function() Buy(o, count) end }
	end
	if o.available ~= 0 then Add(o.lot, L.MERCHANT_BUY_COUNT) end
	if o.maxStack > o.lot and most >= o.maxStack then Add(o.maxStack, L.MERCHANT_BUY_STACK) end
	if most > o.lot and most < o.maxStack then Add(most, poor and L.MERCHANT_BUY_AFFORD or L.MERCHANT_BUY_COUNT) end
	if o.maxStack > o.lot and most > o.lot then
		rows[#rows + 1] = { text = L.MERCHANT_BUY_OTHER, glyph = "pencil", onClick = function()
			asked = Skin.AskText(L.MERCHANT_ASK_COUNT:format(o.name, most), "", function(text)
				local count = tonumber(text)
				if count and count > 0 then Buy(o, math.min(count, most)) end
			end, 5)
		end }
	end
	local foot = o.available == 0 and L.MERCHANT_SOLD_OUT or most < o.lot and L.MERCHANT_CANNOT_AFFORD or nil
	Skin.ActionCard(owner, { title = o.name, rows = rows, foot = foot, width = 300, atCursor = true })
end

-- Drawing -------------------------------------------------------------------------------------------------------

local function Buyback()
	local found = {}
	for index = 1, Clean(Safe(G("GetNumBuybackItems"))) or 0 do
		local name, icon, price, count = Safe(G("GetBuybackItemInfo"), index)
		name = Clean(name)
		if name then
			local link = Clean(Safe(G("GetBuybackItemLink"), index))
			local id = U.ItemID(link)
			found[#found + 1] = { index = index, name = name, icon = Clean(icon), price = Clean(price) or 0, count = Clean(count) or 1,
				link = link, quality = id and U.ItemQuality(id) or nil, buyback = true }
		end
	end
	return found
end

-- How many, in the corner of an item's square (a merchant's lot, a stack looted, an item rolled for): said whole whatever
-- the room of its name. One or none: nothing.
function ns.IconCount(icon, count)
	if not icon.count then
		icon.count = Skin.Text(icon, "NumberFontNormal", "text")
		icon.count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 2)
	end
	icon.count:SetText((count or 1) > 1 and count or "")
end

-- A row's name goes as far as the words of its value (right-justified in a column wider than most of them). beside: the
-- value stays on the name's line when a chip lifts it (nothing then stands beside the chip, however long its words).
function ns.NameUpTo(row, cell, beside)
	local lift = select(5, row.name:GetPoint(1)) or 0
	if beside then
		cell:SetPoint("RIGHT", row, "RIGHT", select(4, cell:GetPoint(1)) or 0, lift)
		lift = 0
	end
	local used = cell:GetText() ~= "" and math.min(cell:GetWidth(), math.ceil(U.Measure(cell, "GetStringWidth", 0))) + 10 or 0
	row.name:SetPoint("RIGHT", cell, "RIGHT", -used, lift)
end

-- A window's title cut for want of room: whole under the mouse (its clicks left to the window: it is dragged there too).
function ns.WholeTitle(owner)
	local over = CreateFrame("Frame", nil, owner)
	over:SetAllPoints(owner.title)
	over:EnableMouse(true)
	over.padHeading = true
	if over.SetMouseClickEnabled then over:SetMouseClickEnabled(false) end
	Skin.Tooltip(over, function() return Skin.WholeTip(owner.title) end, "ANCHOR_BOTTOM")
	-- (its width set: a controller stops on it only when there is more to read)
	function owner:TitleRoom(width)
		self.title:SetWidth(math.max(60, width))
		over.padTip = self.title:IsTruncated() or nil
	end
end

local function Gather()
	wipe(entries)
	local folded = U.Fold(query)
	if page == "buyback" then
		for _, entry in ipairs(Buyback()) do
			if U.Matches(entry.name, folded, true) then entries[#entries + 1] = entry end
		end
		return
	end
	for index = 1, Clean(Safe(GetMerchantNumItems)) or 0 do
		local o = Offer(index)
		if o and U.Matches(o.name, folded, true) then entries[#entries + 1] = o end
	end
end

local function Draw()
	if not (window and window:IsShown() and list) then return end
	Gather()
	local offset = list:Clamp(#entries)
	for index, row in ipairs(list.rows) do
		local entry = entries[offset + index]
		if not entry then
			row:Fill(nil)
		elseif entry.buyback then
			row:Fill({ name = entry.name, icon = entry.icon, quality = entry.quality, link = entry.link, offer = entry }, false,
				{ stock = "", price = U.Coins(entry.price) }, nil, nil, L.MERCHANT_BUYBACK_DO, function() Safe(G("BuybackItem"), entry.index) end)
			row.icon.texture:SetVertexColor(1, 1, 1)
			ns.NameUpTo(row, row.cells.price)
			ns.IconCount(row.icon, entry.count)
			ns.MarkUpgrade(row.icon, nil)
			ns.Skin.FreshMark(row.icon, nil)
		else
			local o = entry
			local chip, tone = Mark(o)
			-- (what he has left; none: said once, by its mark, or here when another mark took its place)
			local stock = ""
			if o.available == 0 then stock = chip ~= L.MERCHANT_SOLD_OUT and L.MERCHANT_SOLD_OUT or ""
			elseif o.available and o.available > 0 then stock = U.Plural(o.available, L.MERCHANT_LEFT_ONE, L.MERCHANT_LEFT) end
			row:Fill({ name = o.name, icon = o.icon, quality = o.quality, link = o.link, offer = o }, false,
				{ stock = stock, price = PriceText(o, o.lot, true) }, chip, tone, L.BUY, function() Buy(o) end)
			-- (the game's tint: red what you cannot use, grey what is sold out)
			local red = not o.usable or not o.purchasable
			if red then row.icon.texture:SetVertexColor(Skin.BarRGB("bad"))
			elseif o.available == 0 then row.icon.texture:SetVertexColor(0.5, 0.5, 0.5)
			else row.icon.texture:SetVertexColor(1, 1, 1) end
			if stock == "" or not row.cells.stock:IsShown() then ns.NameUpTo(row, row.cells.price) end
			ns.IconCount(row.icon, o.lot)
			ns.MarkUpgrade(row.icon, o.link)
			ns.Skin.FreshMark(row.icon, o.link)
		end
	end
	list.empty:SetShown(not entries[1])
	if query ~= "" then
		list.empty:SetText(L.NOTHING_FOUND)
	else
		list.empty:SetText(page == "buyback" and L.MERCHANT_BUYBACK_EMPTY or L.MERCHANT_EMPTY)
	end
	ns.DrawMerchantFoot()
end

-- The heading, the tabs' counts, the provisions, the foot.
local function DrawAll()
	if not (window and window:IsShown()) then return end
	window.title:SetText(Clean(Safe(UnitName, "npc")) or L.MERCHANT)
	window.money:SetText(U.Coins(U.Money()))
	local buyback = Clean(Safe(G("GetNumBuybackItems"))) or 0
	window.tabs:SetBadge("buyback", buyback > 0 and buyback or nil, "grey")
	if window.filter then window.filter:Refresh() end
	ns.DrawMerchantProvisions()
	Draw()
end
ns.DrawMerchantWindow = DrawAll -- (the layout's scenes)
local drawSoon
function ns.DrawMerchantSoon() if drawSoon and window and window:IsShown() then drawSoon() end end

-- The provisions running low (Provisions.lua): a band over the list, its Fill up.
function ns.DrawMerchantProvisions()
	if not window then return end
	local band = window.band
	local state = page == "goods" and ns.ProvisionsState() or nil
	local shown = state and state.list[1] ~= nil
	band:SetShown(shown and true or false)
	if shown then
		local parts = {}
		for _, item in ipairs(state.list) do parts[#parts + 1] = L.PROVISIONS_ITEM:format(item.name, item.have, item.usual) end
		band.text:SetText(L.PROVISIONS_LINE:format(table.concat(parts, U.SEPARATOR)))
		band.fill:SetLabel(L.PROVISIONS_FILL:format(U.Coins(state.cost)))
		band.fill:SetEnabled(state.ready)
	end
	window:Layout()
end

-- The foot: the junk to sell, the repairs.
function ns.DrawMerchantFoot()
	if not window then return end
	local foot = window.foot
	local junk = ns.FindJunk()
	local worth, count = 0, 0
	for _, item in ipairs(junk) do
		local info = Safe(C_Container and C_Container.GetContainerItemInfo, item.bag, item.slot)
		local stack = type(info) == "table" and Clean(info.stackCount) or 1
		worth = worth + (U.SellPrice(type(info) == "table" and Clean(info.hyperlink) or nil) or 0) * stack
		count = count + stack
	end
	foot.junk:SetLabel(L.MERCHANT_SELL_JUNK_FOR:format(U.Coins(worth)))
	foot.junk.count, foot.junk.worth = count, worth
	foot.junk:SetShown(count > 0 and ns.MerchantBuys())
	foot.junk:SetEnabled(not ns.IsSellingJunk())
	local repairs = Clean(Safe(CanMerchantRepair)) and true or false
	local cost, canRepair = Safe(GetRepairAllCost)
	cost = Clean(cost) or 0
	local needed = repairs and Clean(canRepair) and cost > 0
	foot.repair:SetShown(repairs)
	-- (one item: the game's hammer on the mouse; with a controller, the list of what is worn and damaged)
	foot.one:SetShown(repairs and G("ShowRepairCursor") ~= nil and G("InRepairMode") ~= nil)
	foot.repair:SetLabel(needed and L.MERCHANT_REPAIR_ALL:format(U.Coins(cost)) or L.MERCHANT_REPAIR_NONE)
	foot.repair:SetEnabled(needed and U.Money() >= cost)
	local guild = repairs and Clean(Safe(CanGuildBankRepair)) and true or false
	foot.guild:SetShown(guild)
	-- (-1: no limit; an allowance under the cost would repair nothing)
	local allowance = guild and Clean(Safe(GetGuildBankWithdrawMoney)) or 0
	foot.guild:SetEnabled(needed and (allowance == -1 or allowance >= cost) and true or false)
	foot.guild.cost = cost
	-- (side by side from the right, those shown)
	local previous
	for _, button in ipairs({ foot.repair, foot.guild, foot.one }) do
		button:ClearAllPoints()
		if button:IsShown() then
			if previous then button:SetPoint("RIGHT", previous, "LEFT", -8, 0) else button:SetPoint("RIGHT", foot, "RIGHT", 0, 0) end
			previous = button
		end
	end
end

-- One piece worn repaired: the game's hammer put on it, then away. (Never a piece taken off: nothing is done without it.)
local function RepairWorn(slot)
	Safe(G("ShowRepairCursor"))
	if not Clean(Safe(G("InRepairMode"))) then return end
	Safe(G("PickupInventoryItem"), slot)
	Safe(G("HideRepairCursor"))
	C_Timer.After(0.5, ns.DrawMerchantSoon)
end

-- With a controller: the pieces worn and damaged, the worst first, one repaired by its line.
local LAST_WORN = 18
local function RepairCard(owner)
	local rows = {}
	for slot = 1, LAST_WORN do
		local now, most = Safe(G("GetInventoryItemDurability"), slot)
		now, most = tonumber(Clean(now)), tonumber(Clean(most))
		local link = now and most and now < most and Clean(Safe(G("GetInventoryItemLink"), "player", slot))
		if link then
			rows[#rows + 1] = { text = U.LinkName(link) or "?", right = ("%d %%"):format(now / most * 100), share = now / most,
				onClick = function() RepairWorn(slot) end }
		end
	end
	if not rows[1] then return ns.Tell(L.MERCHANT_REPAIR_NONE) end
	table.sort(rows, function(a, b) return a.share < b.share end)
	Skin.ActionCard(owner, { title = L.MERCHANT_REPAIR_ONE, rows = rows, width = 280, followOwner = true })
end
ns.RepairWorn = RepairWorn -- (tests)

-- A repair asked by its button (your gold, or the guild's): paid and said by Merchant.lua.
local function Repair(guild)
	ns.RepairNow(guild)
	C_Timer.After(0.5, ns.DrawMerchantSoon)
end

-- The window -----------------------------------------------------------------------------------------------------

function ns.ShowMerchantPage(name)
	page = name == "buyback" and "buyback" or "goods"
	if not window then return end
	window.tabs:Select(page)
	list.offset = 0
	Skin.ActionCard(nil)
	DrawAll()
end

local function Clicked(entry, mouse)
	local o = entry.offer
	if not o then return end
	if o.buyback then return Safe(G("BuybackItem"), o.index) end
	if mouse == "RightButton" then return Buy(o) end
	-- (a left click, or Shift as the game's split: how many)
	local owner = window
	for _, row in ipairs(list.rows) do if row.entry == entry then owner = row end end
	HowMany(owner, o)
end

-- Selling by dropping an item from the bags on the window (the game's window does it too).
local function DropSell()
	if not (open and Clean(Safe(G("CursorHasItem")))) then return end
	local sell = G("SellCursorItem")
	if sell then Safe(sell) else Safe(G("PickupMerchantItem"), 0) end
end

-- Put away while the visit goes on (the game's window takes its place): the visit does not end with it.
local function HideWindow()
	if not (window and window:IsShown()) then return end
	switching = true
	window:Hide()
	switching = false
end

local function Build(made)
	window = made
	-- (opened silently at a merchant, yet by the player: the controller comes to it)
	window.padTakes = true
	local margin = window.margin
	-- (the game look: the heading in the game's bar, its actions on one line level with the cog, the tabs under it)
	local game = Skin.GameWindows()
	local ruleTop = game and margin + 44 or margin + 68 + math.ceil(24 * (ns.Skin.TextScale() - 1))
	window.game = ns.SwapButton(window, swap)
	if game then window.game:SetPoint("TOPRIGHT", window, "TOPRIGHT", -32, -3)
	else window.game:SetPoint("TOPRIGHT", window, "TOPRIGHT", -(margin + 54), -margin + 2) end
	window.money = Skin.Text(window, "GameTooltipText", "soft")
	window.money:SetPoint("RIGHT", window.game, "LEFT", -18, 0)
	if not game then
		window.title:SetJustifyH("LEFT")
		if window.title.SetWordWrap then window.title:SetWordWrap(false) end
		ns.WholeTitle(window)
	end
	-- The tabs, over a thin rule.
	local rule = Skin.Rule(window)
	-- (the game look: the game's own divider, from its options' list)
	if game then Skin.GameAtlas(rule, "Options_HorizontalDivider") end
	rule:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -ruleTop)
	rule:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
	window.tabs = Skin.Tabs(window, { { "goods", L.MERCHANT_TAB_GOODS }, { "buyback", L.MERCHANT_TAB_BUYBACK } },
		function(name) ns.ShowMerchantPage(name) end)
	window.tabs:SetPoint("BOTTOMLEFT", rule, "TOPLEFT", 0, 0)
	-- The search, and the game's filter on the right.
	local search = Skin.CreateInput(window, nil, 40, { hint = L.MERCHANT_SEARCH, onChange = function(self)
		query = (self:GetText() or ""):match("^%s*(.-)%s*$")
		list.offset = 0
		Draw()
	end })
	search:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -10)
	search:SetWidth(220)
	window.search = search
	if G("GetMerchantFilter") and G("SetMerchantFilter") and G("LE_LOOT_FILTER_ALL") then
		window.filter = Skin.Dropdown(window, function()
			local choices = {}
			local class = Clean(Safe(UnitClass, "player"))
			if G("LE_LOOT_FILTER_CLASS") then choices[#choices + 1] = { id = G("LE_LOOT_FILTER_CLASS"), label = class or (G("ALL_SPECS") or "") } end
			if G("LE_LOOT_FILTER_SPEC1") and G("GetNumSpecializations") and G("GetSpecializationInfo") then
				for index = 1, Clean(Safe(G("GetNumSpecializations"))) or 0 do
					local _, name = Safe(G("GetSpecializationInfo"), index)
					if Clean(name) then choices[#choices + 1] = { id = G("LE_LOOT_FILTER_SPEC1") + index - 1, label = Clean(name) } end
				end
			end
			if G("LE_LOOT_FILTER_BOE") then choices[#choices + 1] = { id = G("LE_LOOT_FILTER_BOE"), label = G("ITEM_BIND_ON_EQUIP") or "" } end
			choices[#choices + 1] = { id = G("LE_LOOT_FILTER_ALL"), label = G("ALL") or "" }
			return choices
		end, function() return Clean(Safe(G("GetMerchantFilter"))) end, function(value)
			Safe(G("SetMerchantFilter"), value)
			list.offset = 0
			C_Timer.After(0.2, ns.DrawMerchantSoon)
		end, nil, 140, 200, L.MERCHANT_FILTER_TIP)
		window.filter:SetPoint("TOPRIGHT", rule, "BOTTOMRIGHT", 0, -8)
	end
	-- The provisions running low: a band over the list.
	local band = Skin.Panel(window)
	band:SetHeight(44)
	band:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -10)
	band:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
	band:EnableMouse(true)
	band.fill = Skin.SmallButton(band, "", function() ns.ProvisionsFill() end, L.PROVISIONS_FILL_DESC)
	band.fill:SetPoint("RIGHT", band, "RIGHT", -10, 0)
	band.text = Skin.Text(band, "GameTooltipTextSmall", "text")
	band.text:SetPoint("LEFT", band, "LEFT", 12, 0)
	band.text:SetJustifyH("LEFT")
	band:SetScript("OnMouseUp", function(self) ns.ProvisionsMenu(self) end)
	band.padTip = true
	Skin.Tooltip(band, L.PROVISIONS_TIP, "ANCHOR_TOP")
	band:Hide()
	window.band = band
	-- The list.
	columns = {
		width = WIDTH - margin * 2, rows = MADE_ROWS, rowHeight = ROW, action = math.ceil(84 * math.max(1, Skin.TextScale())),
		-- (a narrow window drops what is left in stock; a wide one gives the price the room)
		columns = { { key = "stock", title = L.MERCHANT_COL_STOCK, width = math.ceil(70 * ns.Skin.TextScale()), drop = 1 }, { key = "price", title = L.COL_PRICE, width = 150, grow = 1 } },
		onDraw = Draw, onClick = Clicked, padRight = true, padRightWord = L.BUY,
	}
	list = Skin.Table(window, columns)
	-- (the controller starts on the first of his goods, not on the tabs above them)
	if list.rows[1] then list.rows[1].padFirst = true end
	for _, row in ipairs(list.rows) do
		-- Hovered: the game's own tooltip of the merchant's item (its price, what you wear beside it).
		row:HookScript("OnEnter", function(self)
			local o = self.entry and self.entry.offer
			if not o then return end
			Skin.ShowGameTip(self, function(tip)
				if o.buyback and tip.SetBuybackItem then
					Safe(tip.SetBuybackItem, tip, o.index)
				elseif tip.SetMerchantItem then
					Safe(tip.SetMerchantItem, tip, o.index)
					Safe(G("GameTooltip_ShowCompareItem"), tip)
				elseif o.link then
					tip:SetHyperlink(o.link)
				else
					return false
				end
			end, "ANCHOR_LEFT")
		end)
		row:SetScript("OnReceiveDrag", DropSell)
		if row.action then
			row.action:RegisterForClicks("LeftButtonUp")
			Skin.Tooltip(row.action, function(self)
				local o = self:GetParent().entry and self:GetParent().entry.offer
				return o and (o.buyback and L.MERCHANT_BUYBACK_TIP or L.MERCHANT_BUY_TIP) or nil
			end)
		end
	end
	window.list = list
	-- The foot: the junk, the repairs; a line of what clicks do.
	local foot = CreateFrame("Frame", nil, window)
	foot:SetHeight(Skin.BUTTON.small)
	foot:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", margin, margin + 16)
	foot:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
	foot.junk = Skin.SmallButton(foot, "", function(self)
		-- (what the question counts, not what came into the bags since)
		local junk = ns.FindJunk()
		asked = Skin.Ask(L.MERCHANT_SELL_JUNK_ASK:format(self.count or 0, U.Coins(self.worth or 0)), function()
			ns.SellItems(ns.StillJunk(junk))
			C_Timer.After(0.3, ns.DrawMerchantSoon)
		end)
	end, L.MERCHANT_SELL_JUNK_TIP)
	foot.junk:SetPoint("LEFT", foot, "LEFT", 0, 0)
	foot.repair = Skin.SmallButton(foot, "", function() Repair(false) end, L.MERCHANT_REPAIR_ALL_TIP)
	foot.guild = Skin.SmallButton(foot, L.MERCHANT_REPAIR_GUILD, function() Repair(true) end, function()
		local allowance = Clean(Safe(GetGuildBankWithdrawMoney)) or 0
		return L.MERCHANT_REPAIR_GUILD_TIP:format(allowance == -1 and L.MERCHANT_NO_LIMIT or U.Coins(allowance))
	end)
	-- (a second click puts the hammer away, as the game's button does)
	foot.one = Skin.SmallButton(foot, L.MERCHANT_REPAIR_ONE, function(self)
		if U.UsingPad() then return RepairCard(self) end
		if G("InRepairMode") and Clean(Safe(G("InRepairMode"))) then Safe(G("HideRepairCursor")) else Safe(G("ShowRepairCursor")) end
	end, function() return U.UsingPad() and L.MERCHANT_REPAIR_ONE_TIP_PAD or L.MERCHANT_REPAIR_ONE_TIP end)
	window.foot = foot
	window.hint = Skin.Text(window, "GameTooltipTextSmall", "muted")
	window.hint:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", margin, margin - 2)
	window.hint:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -(margin + 16), margin - 2)
	window.hint:SetJustifyH("LEFT")
	window.hint:SetJustifyV("BOTTOM")
	-- An item of the bags dropped on the window: sold.
	window:SetScript("OnReceiveDrag", DropSell)
	window:HookScript("OnMouseUp", DropSell)
	-- Shown: its page chosen, everything drawn.
	window:HookScript("OnShow", function(self)
		self.tabs:Select(page)
		DrawAll()
	end)
	-- Closed by hand (its cross, Escape): the visit ends with it, as the game's window does.
	window:HookScript("OnHide", function(self)
		Skin.ActionCard(nil)
		if switching or self:IsShown() or not (open and swap:Wanderer()) then return end
		if asked then Skin.CancelAsk(asked) end
		Safe(G("CloseMerchant"))
	end)
	window.ruleTop = ruleTop
end

-- The places, after a change of size or of the provisions' band: the list takes the room that is left.
local function Layout(self, width, height)
	width, height = width or self:GetWidth(), height or self:GetHeight()
	local margin, band = self.margin, self.band
	-- (the hint at the foot may take a second line when the window is narrow: the foot and the list rise for it)
	self.hint:SetText(U.UsingPad() and L.MERCHANT_HINT_PAD or L.MERCHANT_HINT)
	self.hint:SetWidth(width - 2 * margin - 16)
	local hint = math.max(12, math.ceil(U.Measure(self.hint, "GetStringHeight", 12)))
	self.foot:ClearAllPoints()
	self.foot:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin + hint + 4)
	self.foot:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	-- (your gold and the button beside it first: the title has what they leave)
	if not Skin.GameWindows() then
		self:TitleRoom(width - 2 * margin - 54 - self.game:GetWidth() - 18 - U.Measure(self.money, "GetStringWidth", 60) - 12)
	end
	-- (the band as tall as its words: many provisions take several lines)
	if band:IsShown() then
		band.text:SetWidth(width - 2 * margin - 12 - 12 - band.fill:GetWidth() - 10)
		band:SetHeight(math.max(44, math.ceil(U.Measure(band.text, "GetStringHeight", 12)) + 16))
	end
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", band:IsShown() and band or self.search, "BOTTOMLEFT", 0, -12)
	local top = self.ruleTop + 10 + 24 + 12 + (band:IsShown() and band:GetHeight() + 12 or 0)
	-- (bought back: no stock to say, its column gives its room to the names)
	columns.nameLeast = page == "buyback" and math.huge or nil
	list:Resize(width - margin * 2, height - top - (margin + hint + 4 + self.foot:GetHeight() + 10))
end

local function Create()
	Skin.Window({ name = "WandererMerchantWindow", title = "", kicker = L.MERCHANT, settings = { "practical", "MERCHANT_SELLJUNK", "MERCHANT_REPAIR", "MERCHANT_PROVISIONS" },
		point = { "TOPLEFT", UIParent, "TOPLEFT", 24, -110 }, save = "merchantPos", key = "merchant", sounds = { "IG_CHARACTER_INFO_OPEN", "IG_CHARACTER_INFO_CLOSE" },
		width = WIDTH, height = HEIGHT, minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		Build = Build, Layout = Layout })
end

local function Open()
	if not window then Create() end
	if window:IsShown() then DrawAll() else window:Show() end
end

-- Init ----------------------------------------------------------------------------------------------------------

-- (the game's window opens the bags as it shows and closes them as it hides: a tucked one never shows, so here.
-- Opened for no window in particular and closed one by one: given a window, the game keeps its name under ours, reads
-- it again at the banker, and then refuses to buy a bank tab. So the choice of closed bags is looked at here too)
local bagsOurs = false -- opened here: closed with the visit; bags you had open stay
local function BagsFor(opened)
	if opened then
		if not (G("MerchantFrame") and swap:Tucked()) then return end
		if ns.db.hands.bagsClosed and not ns.Pad.On() or U.GameBagsOpen() then return end
		bagsOurs = true
		Safe(G("OpenAllBags"))
	elseif bagsOurs then
		bagsOurs = false
		U.CloseGameBags()
	end
end

local function Visit(on)
	open = on
	if on then
		wipe(known)
		page, query = "goods", ""
		if window and window.search then window.search:SetText("") end
		-- (another merchant's goods: from the first one, not where the last visit was scrolled)
		if list then list.offset = 0 end
		swap:Start()
		if swap:Wanderer() then
			BagsFor(true)
			if not window then Create() end
			-- (the game's window plays its own sound as the visit begins and ends)
			window.quiet = not window:IsShown()
			Open()
			window.quiet = nil
		end
	else
		Skin.ActionCard(nil)
		-- (a question left open would buy at the next merchant, or answer nothing)
		if asked then Skin.CancelAsk(asked) end
		asked = nil
		BagsFor(false)
		swap:End()
		if window and window:IsShown() then
			window.quiet = true
			window:Hide()
		end
	end
end

-- The settings' row changed (or Wanderer switched off) while at a merchant: the window chosen now is the one shown.
function ns.RefreshMerchantWindow()
	if not swap then return end
	-- (the provisions' line under the game's window: gone with Wanderer)
	ns.RefreshProvisions()
	-- (out of a visit: only the game's window kept aside, or given back)
	if not open then return swap:Place() end
	swap.game = false
	swap:Place()
	if swap:Wanderer() then
		Open()
	else
		HideWindow()
	end
end

-- The game's own purchase questions put away with the visit: its OnHide does it, and never runs while the window is tucked (a question left
-- open would buy the item at the same place from the next merchant).
local PURCHASE_ASKS = { "CONFIRM_PURCHASE_TOKEN_ITEM", "CONFIRM_PURCHASE_NONREFUNDABLE_ITEM", "CONFIRM_HIGH_COST_ITEM", "CONFIRM_PURCHASE_ITEM_DELAYED",
	"CONFIRM_REFUND_TOKEN_ITEM", "CONFIRM_REFUND_MAX_HONOR", "CONFIRM_REFUND_MAX_ARENA_POINTS" }
local function HidePurchaseAsks()
	local hide = G("StaticPopup_Hide")
	if not hide then return end
	for _, name in ipairs(PURCHASE_ASKS) do Safe(hide, name) end
end

function ns.InitMerchantWindow()
	swap = ns.Swap({
		frame = function() return G("MerchantFrame") end,
		wanted = function() return ns.db.merchant.window end,
		choose = function(on) ns.KeepChoice("merchant", "window", on) end,
		-- Tucked: the game tests MerchantFrame:IsShown() (its own show, the bags' sell click) and closes the merchant
		-- when it is not, IsVisible is never asked. The sell click also reads MerchantFrame.selectedTab, set to 1 by
		-- the frame's OnLoad and OnShow only: a tab left on buy back by a visit in the game's window would stop the
		-- right click selling, so that visit keeps it off-screen (its OnShow puts the tab right).
		method = function(frame)
			local tab = frame.selectedTab
			if tab ~= nil and tab ~= 1 then return "offscreen" end
			return "tuck"
		end,
		close = function() HidePurchaseAsks(); Safe(G("CloseMerchant")) end,
		link = L.MERCHANT_WINDOW, linkTip = L.SWAP_BACK_DESC,
		onGame = function()
			Skin.ActionCard(nil)
			HideWindow()
		end,
		onWanderer = Open,
	})
	ns.merchantSwap = swap
	drawSoon = U.Debounce(0.1, DrawAll)
	-- (a weight, a scale, what you play, the comparison switched off: "better for you" judged again)
	ns.OnComparisonChanged(ns.DrawMerchantSoon)
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE", "MERCHANT_FILTER_ITEM_UPDATE", "PLAYER_MONEY",
		"BAG_UPDATE_DELAYED", "UPDATE_INVENTORY_DURABILITY", "GUILDBANK_UPDATE_MONEY", "GET_ITEM_INFO_RECEIVED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event, kind)
		if event == "MERCHANT_SHOW" then
			if not open then Visit(true) end
		elseif event == "MERCHANT_CLOSED" then
			HidePurchaseAsks()
			if open then Visit(false) end
		elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
			local merchant = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Merchant
			if open and merchant and kind == merchant then Visit(false) end
		elseif open then
			ns.DrawMerchantSoon()
		end
	end)
	-- (the game's window put away by itself, the merchant out of reach: the visit ends with it)
	local frame = G("MerchantFrame")
	if frame then
		swap:Hook()
		frame:HookScript("OnHide", function()
			C_Timer.After(0, function() if open and not frame:IsShown() then Visit(false) end end)
		end)
	end
end
