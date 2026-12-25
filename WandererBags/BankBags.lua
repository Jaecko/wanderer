local _, ns = ...
local L = ns.L

-- The foot of the bank's window, at the banker: the places for bags the bank has. The bank's own room first, then each
-- place bought (its bag and the room left in it, or a "+" while it holds none), the next one to buy with its price, the
-- later ones locked. A bag dropped on a place goes in it, a click takes it out (empty, as the game asks), a click on a
-- place without a bag offers those you carry; the mouse over a place lights what its bag holds. Under them, the
-- account's gold: deposit and withdraw, with the game's own boxes.
-- Buying is the game's own act: its button made for addons (BankPanelPurchaseButtonScriptTemplate) lies over ours, and the
-- game asks before it takes the gold.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local SQUARE, GAP = 34, 4
local LINE = 22 -- the words' line, the button on its right
local BAG_CLASS, QUIVER_CLASS = 1, 11
local BAG_ICON, BANK_ICON = "Interface\\Icons\\INV_Misc_Bag_08", "Interface\\Icons\\INV_Misc_Bag_10_Blue"
local LOCK = "Interface\\PetBattles\\PetBattle-LockIcon"

local function Ask(name, ...) return C_Bank and Clean(Safe(C_Bank[name], ...)) end

-- What the game says of a bank -----------------------------------------------------------------

-- Its places hold bags (Forever); else each is a tab of the game's own. (The game stops asking with 1.60.2: always bags.)
function ns.BankHoldsBags()
	if C_Bank and not C_Bank.ShouldUsePlayerBagsInBank then return true end
	return Ask("ShouldUsePlayerBagsInBank") and true or false
end

-- Why it is closed to you for now (the game's own words), nil when it is not.
function ns.BankLocked(kind)
	local reason = Ask("FetchBankLockedReason", kind)
	if not reason then return nil end
	local reasons = Enum and Enum.BankLockedReason or {}
	local words = { [reasons.BankConversionFailed or -1] = "BANK_LOCKED_REASON_BANK_CONVERSION_FAILED",
		[reasons.BankDisabled or -2] = "BANK_LOCKED_REASON_BANK_DISABLED",
		[reasons.NoAccountInventoryLock or -3] = "BANK_LOCKED_REASON_NO_ACCOUNT_INVENTORY_LOCK" }
	return words[reason] and rawget(_G, words[reason]) or L.BANK_LOCKED
end

-- The next place to buy: { cost, body (the game's words, a bank not opened yet) }, nil when there is none.
function ns.BankOffer(kind)
	if ns.BankLocked(kind) or Ask("HasMaxBankTabs", kind) then return nil end
	local data = C_Bank and Safe(C_Bank.FetchNextPurchasableBankTabData, kind)
	local cost = type(data) == "table" and Clean(data.tabCost)
	return cost and { cost = cost, body = Clean(data.purchasePromptBody) } or nil
end

-- The bag in a bank's place (index: 2 and up, the first is the bank's own room): { icon, link, quality }, nil without one.
local function Holder(kind)
	local bags, types = Enum and Enum.BagIndex or {}, Enum and Enum.BankType or {}
	return kind == types.Account and bags.Accountbanktab or kind == types.Character and bags.Characterbanktab or nil
end
local function BagAt(kind, index)
	local holder = Holder(kind)
	if not holder then return nil end
	local info = Safe(C_Container.GetContainerItemInfo, holder, index)
	if type(info) == "table" and Clean(info.iconFileID) then
		return { icon = Clean(info.iconFileID), link = Clean(info.hyperlink), quality = Clean(info.quality) }
	end
	-- (told by its place only, as the game's own square reads it)
	local place = ItemLocation and Safe(ItemLocation.CreateFromBagAndSlot, ItemLocation, holder, index)
	if not (place and C_Item and Clean(Safe(C_Item.DoesItemExist, place))) then return nil end
	return { icon = Clean(Safe(C_Item.GetItemIcon, place)), link = Clean(Safe(C_Item.GetItemLink, place)),
		quality = Clean(Safe(C_Item.GetItemQuality, place)) }
end

-- A container of the bank by the bag it is: the bank's own room, else its bag's name (nil: not told).
function ns.BankBagName(kind, index, id)
	if index == 1 then return L.BANK_ROOM end
	local bag = BagAt(kind, index)
	return bag and bag.link and bag.link:match("%[(.-)%]") or Clean(Safe(C_Container.GetBagName, id))
end

-- The places -----------------------------------------------------------------------------------

-- The bags you carry that could go in a place, offered beside it: a click puts one in.
local function OfferBags(square)
	local rows = {}
	U.EachBagItem(function(bag, slot, info)
		local id = Clean(info.itemID)
		local _, _, _, _, _, class = U.ItemInstant(id)
		class = Clean(class)
		if (class ~= BAG_CLASS and class ~= QUIVER_CLASS) or Clean(info.isLocked) then return end
		local link = Clean(info.hyperlink)
		rows[#rows + 1] = { text = U.Colorize(link and link:match("%[(.-)%]") or "?", U.QualityColor(Clean(info.quality) or 1)), glyph = "plus", onClick = function()
			-- (the bags moved while the card was open: the same bag still there, or nothing)
			local now = Safe(C_Container.GetContainerItemInfo, bag, slot)
			if type(now) ~= "table" or Clean(now.itemID) ~= id or GetCursorInfo() then return end
			Safe(C_Container.PickupContainerItem, bag, slot)
			if GetCursorInfo() then Safe(C_Container.PickupContainerItem, square.holder, square.index) end
		end }
	end)
	W.Skin.ActionCard(square, { title = L.BANK_BAG_PUT, rows = rows, foot = not rows[1] and L.BANK_BAG_NONE or nil, followOwner = true })
end

-- A bag in hand: put in this place; the place's own bag: taken in hand; a place without one: the bags you carry.
local function PressPlace(square)
	if square.state ~= "bag" and square.state ~= "free" then return end
	if square.state == "free" and not GetCursorInfo() then return OfferBags(square) end
	Safe(C_Container.PickupContainerItem, square.holder, square.index)
end

local function PlaceTip(square)
	local Skin = W.Skin
	local room = square.slots and L.BANK_BAG_ROOM:format(square.free, square.slots) or nil
	local how = { "", Skin.RGB("soft") }
	if square.state == "bag" then
		how[1] = room and room .. "\n" .. L.BANK_BAG_HOW or L.BANK_BAG_HOW
		return Skin.ShowGameTip(square, function(tip) return tip:SetBagItem(square.holder, square.index) end, "ANCHOR_TOP",
			{ how }) or Skin.ShowTip(square, { L.BANK_BAGS, how }, "ANCHOR_TOP")
	end
	local title = L.BANK_BAG_LATER
	if square.state == "room" then title, how[1] = square.title or L.BANK_ROOM, room or ""
	elseif square.state == "free" then title, how[1] = L.BANK_BAG_FREE, U.PadWords(L, "BANK_BAG_FREE_HOW")
	elseif square.state == "buy" then
		title = L.BANK_BUY:format(U.Coins(square.cost))
		how[1] = square.short and L.BANK_BUY_SHORT:format(U.Coins(square.short)) or square:GetParent().buyWords
	else how[1] = L.BANK_BAG_LATER_DESC end
	Skin.ShowTip(square, how[1] ~= "" and { title, how } or { title }, "ANCHOR_TOP")
end

-- The game's button to buy a place, over one of ours: its click opens the game's question, with the price. (named, its
-- press the game's own key: the controller's button is a real click there)
local function BuyOver(under, name)
	local ok, button = pcall(CreateFrame, "Button", name, under, "BankPanelPurchaseButtonScriptTemplate")
	if not (ok and button) then return nil end
	button:SetAllPoints(under)
	button.padPrimary = "LeftButton"
	for _, script in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		button:SetScript(script, function(_, ...)
			local run = under:GetScript(script)
			if run then run(under, ...) end
		end)
	end
	return button
end

local function Square(band, index)
	local Skin = W.Skin
	local square = CreateFrame("Button", "WandererBankPlace" .. index, band)
	square:SetSize(SQUARE, SQUARE)
	square.index = index
	square:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	square:RegisterForDrag("LeftButton")
	ns.SquareGround(square)
	square.icon = square:CreateTexture(nil, "ARTWORK")
	square.icon:SetPoint("TOPLEFT", 2, -2)
	square.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	square.edges = Skin.Edges(square, 1, 1, 1, 0.2)
	square.plus = Skin.Glyph(square, "plus", 14, "OVERLAY")
	square.plus:SetPoint("CENTER")
	square.lock = square:CreateTexture(nil, "OVERLAY")
	square.lock:SetSize(18, 18)
	square.lock:SetPoint("CENTER")
	square.lock:SetTexture(LOCK)
	square.count = square:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	square.count:SetPoint("BOTTOMRIGHT", -3, 3)
	local over = Skin.IconHover(square:CreateTexture(nil, "HIGHLIGHT"))
	over:SetAllPoints()
	square:SetScript("OnClick", PressPlace)
	square:SetScript("OnReceiveDrag", PressPlace)
	square:SetScript("OnDragStart", function(self) if self.state == "bag" then PressPlace(self) end end)
	square:SetScript("OnEnter", function(self)
		PlaceTip(self)
		if self.slots then ns.Bank.ShowOnly(self.bag) end
	end)
	square:SetScript("OnLeave", function(self)
		W.Skin.HideTip(self)
		if self.slots then ns.Bank.ShowOnly(nil) end
	end)
	return square
end

local function PaintPlace(square, tab, bag)
	local Skin = W.Skin
	local state = square.state
	square.bag, square.slots, square.free = tab and tab.id, nil, nil
	if state == "bag" or state == "room" then
		local slots, free = ns.NumSlots(tab.id), Clean(Safe(C_Container.GetContainerNumFreeSlots, tab.id)) or 0
		square.slots, square.free = slots, free
		square.icon:SetTexture(state == "room" and BANK_ICON or bag and bag.icon or BAG_ICON)
		square.count:SetText(tostring(free))
		-- (full: said in amber, as the bags' own line)
		square.count:SetTextColor(Skin.RGB(free == 0 and "warn" or "text"))
	end
	local held = square.slots ~= nil
	square.icon:SetShown(held)
	square.count:SetShown(held)
	square.plus:SetShown(state == "free")
	square.plus:SetVertexColor(Skin.RGB("gold"))
	square.lock:SetShown(state == "buy" or state == "later")
	square.lock:SetVertexColor(Skin.RGB(state == "buy" and not square.short and "gold" or "muted"))
	square:SetAlpha(state == "later" and 0.45 or 1)
	local quality = bag and bag.quality or 1
	if state == "free" or (state == "buy" and not square.short) then
		local r, g, b = Skin.RGB("gold")
		square.edges.Color(r, g, b, 0.6)
	elseif held and quality >= 2 then
		local r, g, b = U.QualityColor(quality)
		square.edges.Color(r, g, b, 0.85)
	else
		square.edges.Color(1, 1, 1, 0.2)
	end
end

-- The band -------------------------------------------------------------------------------------

-- The account's gold asked for by the game's own boxes; the same button again puts them away.
local function GoldBox(which, other)
	if not StaticPopup_Show then return end
	StaticPopup_Hide(other)
	if StaticPopup_Visible and StaticPopup_Visible(which) then return StaticPopup_Hide(which) end
	StaticPopup_Show(which, nil, nil, { bankType = ns.BankKind() })
end

local function Create(window)
	local Skin = W.Skin
	local band = CreateFrame("Frame", nil, window)
	local rule = Skin.Rule(band, false, 0.14)
	rule:SetPoint("TOPLEFT")
	rule:SetPoint("TOPRIGHT")
	band.words = Skin.Text(band, "GameTooltipText", "label")
	band.words:SetPoint("LEFT", band, "TOPLEFT", 0, -8 - LINE / 2)
	band.squares = {}
	-- (its own click, a client without the game's button: the game's window, to buy there)
	band.buy = Skin.SmallButton(band, "", function() ns.ShowGameBank() end, function(button)
		return button.short and L.BANK_BUY_SHORT:format(U.Coins(button.short)) or band.buyWords
	end, LINE)
	band.buy:SetPoint("TOPRIGHT", band, "TOPRIGHT", 0, -8)
	band.buyOver = BuyOver(band.buy, "WandererBankBuy")
	band.gold = Skin.Text(band, "GameTooltipText", "label")
	band.gold:SetText(L.BANK_GOLD)
	band.withdraw = Skin.SmallButton(band, L.BANK_GOLD_TAKE, function() GoldBox("BANK_MONEY_WITHDRAW", "BANK_MONEY_DEPOSIT") end,
		L.BANK_GOLD_TAKE_DESC, LINE)
	band.deposit = Skin.SmallButton(band, L.BANK_GOLD_PUT, function() GoldBox("BANK_MONEY_DEPOSIT", "BANK_MONEY_WITHDRAW") end,
		L.BANK_GOLD_PUT_DESC, LINE)
	band.deposit:SetPoint("RIGHT", band.withdraw, "LEFT", -6, 0)
	return band
end

-- What it holds now, read once a drawing. Returns the width it needs (0: nothing to say, the band hidden).
local band, most = nil, 0
function ns.PaintBankBand(window, kind)
	if not band then
		if not window then return 0 end
		band = Create(window)
		window.band = band
	end
	most = 0
	if not kind or ns.BankLocked(kind) then
		band:Hide()
		return 0
	end
	local tabs, offer, bags = U.BankTabs(kind), ns.BankOffer(kind), ns.BankHoldsBags()
	most = math.max(#tabs, Ask("FetchMaxNumBankTabs", kind) or 0, offer and #tabs + 1 or 0)
	local gold = Ask("DoesBankTypeSupportMoneyTransfer", kind) and true or false
	band.places, band.money = most > 1 or offer ~= nil, gold
	if not (band.places or gold) then
		band:Hide()
		return 0
	end
	local short = offer and offer.cost - U.Money() or 0
	short = short > 0 and short or nil
	for index = 1, band.places and most or 0 do
		local square = band.squares[index] or Square(band, index)
		band.squares[index] = square
		local tab = tabs[index]
		square.holder, square.cost, square.short = Holder(kind), offer and offer.cost, short
		square.title = not bags and tab and tab.name or nil
		local bag = tab and bags and index > 1 and BagAt(kind, index) or nil
		if tab then
			square.state = (index == 1 or not bags) and "room" or (bag or ns.NumSlots(tab.id) > 0) and "bag" or "free"
		else
			square.state = offer and index == #tabs + 1 and "buy" or "later"
		end
		PaintPlace(square, tab, bag)
		if square.state == "buy" and not square.buyOver then square.buyOver = BuyOver(square, "WandererBankBuyPlace" .. index) end
		if square.buyOver then
			square.buyOver:SetAttribute("overrideBankType", kind)
			square.buyOver:SetShown(square.state == "buy" and not short)
		end
		square:Show()
	end
	for index = (band.places and most or 0) + 1, #band.squares do band.squares[index]:Hide() end
	band.words:SetShown(band.places)
	-- (the bags' places only: the bank's own room is not one)
	local own = bags and 1 or 0
	band.words:SetText(L.BANK_BAGS .. "  " .. W.Skin.Colorize(L.USED_SLOTS:format(math.max(0, #tabs - own), most - own), "muted"))
	band.buy:SetShown(offer ~= nil)
	band.buy.short = short
	-- (the first place opens the bank: the game's own words for it)
	band.buyWords = not tabs[1] and offer and offer.body or L.BANK_BUY_DESC
	if offer then
		band.buy:SetLabel(L.BANK_BUY:format(U.Coins(offer.cost)))
		band.buy:SetEnabled(not short)
		if band.buyOver then
			band.buyOver:SetAttribute("overrideBankType", kind)
			band.buyOver:SetShown(not short)
		end
	end
	for _, piece in ipairs({ band.gold, band.deposit, band.withdraw }) do piece:SetShown(gold) end
	band.deposit:SetEnabled(Ask("CanDepositMoney", kind) and true or false)
	band.withdraw:SetEnabled(Ask("CanWithdrawMoney", kind) and true or false)
	band:Show()
	local first = band.places and U.Measure(band.words, "GetStringWidth", 120) + (offer and band.buy:GetWidth() + 12 or 0) or 0
	local second = gold and U.Measure(band.gold, "GetStringWidth", 80) + band.deposit:GetWidth() + band.withdraw:GetWidth() + 18 or 0
	return math.ceil(math.max(first, second))
end

-- Laid out for the window's width: the squares on as many lines as they need. Returns its height (0: hidden).
function ns.LayoutBankBand(width)
	if not (band and band:IsShown()) then return 0 end
	local y = 8
	if band.places then
		y = y + LINE + 6
		local columns = math.max(1, math.floor((width + GAP) / (SQUARE + GAP)))
		for index = 1, most do
			local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
			band.squares[index]:ClearAllPoints()
			band.squares[index]:SetPoint("TOPLEFT", band, "TOPLEFT", column * (SQUARE + GAP), -(y + row * (SQUARE + GAP)))
		end
		y = y + math.ceil(most / columns) * (SQUARE + GAP) + 4
	end
	if band.money then
		band.withdraw:ClearAllPoints()
		band.withdraw:SetPoint("TOPRIGHT", band, "TOPRIGHT", 0, -y)
		band.gold:ClearAllPoints()
		band.gold:SetPoint("LEFT", band, "TOPLEFT", 0, -y - LINE / 2)
		y = y + LINE + 6
	end
	band:SetSize(width, y)
	return y
end
