local _, ns = ...
local L = ns.L

-- The window of where the money is today (Gold.lua): four tiles, what you can sell, make, buy at a merchant to sell again, and what
-- your runs bring in an hour; the one chosen shows its things to do under them, the best first, each with its gain, where it comes
-- from, how likely it sells and what it risks, and the button that does it.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Gold = ns.Gold

local HOUR = 3600

local TITLES = { sell = L.GOLD_SELL, craft = L.GOLD_CRAFT, goods = L.GOLD_GOODS, runs = L.GOLD_RUNS }
local ABOUT = { sell = L.GOLD_SELL_DESC, craft = L.GOLD_CRAFT_DESC, goods = L.GOLD_GOODS_DESC, runs = L.GOLD_RUNS_DESC }
local NONE = { sell = L.GOLD_SELL_NONE, craft = L.GOLD_CRAFT_NONE, goods = L.GOLD_GOODS_NONE, runs = L.GOLD_RUNS_NONE }
local COUNTS = { sell = { L.GOLD_SELL_ONE, L.GOLD_SELL_MANY }, craft = { L.GOLD_CRAFT_ONE, L.GOLD_CRAFT_MANY }, goods = { L.GOLD_GOODS_ONE, L.GOLD_GOODS_MANY } }
local FROM = { craft = W.ModuleName("professions"), runs = W.ModuleName("adventures") } -- (whose it is)
local RUN_ICON = "Interface\\Icons\\INV_Misc_Coin_01"

local page

-- This character's: the tile chosen (kept), else the first one with something.
local function Chosen()
	local kept, found = ns.Mine().gold, Gold.Found()
	if TITLES[kept or ""] then return kept end
	for _, kind in ipairs(Gold.KINDS) do if found and found[kind] and found[kind][1] then return kind end end
	return "sell"
end

-- Words -----------------------------------------------------------------------------------------------------------------------

local redraw = U and U.Debounce(0.2, function() page:Draw() end)

local function Price(offer)
	local words = U.Coins(offer.value)
	return offer.age > HOUR and L.NEXT_PRICE:format(words, ns.Age(offer.age)) or words
end

local WORDS = {
	sell = function(offer)
		local plan, where, said = offer.plan, {}, Gold.Sales(offer)
		if offer.bags > 0 then where[1] = L.GOLD_IN_BAGS:format(offer.bags) end
		if offer.bank > 0 then where[#where + 1] = L.GOLD_IN_BANK:format(offer.bank) end
		where[#where + 1] = L.PLAN_EACH:format(U.Coins(plan.each))
		if offer.odd then table.insert(said, 1, L.GOLD_ODD:format(U.Coins(offer.odd)))
		elseif plan.when == "now" then table.insert(said, 1, L.GOLD_NOW:format(plan.untilHour))
		elseif plan.when == "wait" then table.insert(said, 1, L.GOLD_WAIT:format(plan.hour, plan.better)) end
		return table.concat(where, U.SEPARATOR), said
	end,
	craft = function(offer)
		local said = Gold.Sales(offer)
		if offer.craft.can > 0 then said[#said + 1] = L.GOLD_CAN:format(offer.craft.can) end
		return offer.craft.trade .. U.SEPARATOR .. L.CRAFT_WORTH:format(U.Coins(offer.cost), U.Coins(ns.Net(offer.value) * offer.craft.made)), said
	end,
	goods = function(offer)
		local said, seller = Gold.Sales(offer), offer.seller
		if offer.few then said[#said + 1] = L.GOLD_FEW end
		-- (a merchant takes it back for less)
		local loss = offer.cost - ns.Vendor(offer.id)
		if loss > 0 then said[#said + 1] = L.GOLD_LOSS:format(U.Coins(loss)) end
		return L.GOLD_SELLER:format(U.MapName(seller[1], seller[2], seller[3]) or "?", U.Coins(offer.cost), Price(offer)), said
	end,
}

local function Words(offer)
	if offer.run then
		local run = offer.run
		return { icon = RUN_ICON, name = run.name, gain = L.GOLD_HOUR:format(U.Coins(run.perHour)), role = "gold",
			from = U.Plural(run.runs, L.GOLD_RUN_ONE, L.GOLD_RUN_MANY) .. U.SEPARATOR .. L.GOLD_RUN_MEAN:format(run.mean),
			note = run.last and L.GOLD_RUN_LAST:format(U.AgoWords(time() - run.last)) or "" }
	end
	local name, link, quality = U.ItemInfo(offer.link or offer.id)
	local from, said = WORDS[offer.kind](offer)
	local gain = "+ " .. U.Coins(offer.gain)
	return { icon = U.ItemIcon(offer.id), quality = quality, name = name or (U.ItemLabel(offer.id, redraw)), link = offer.link or link or "item:" .. offer.id,
		gain = offer.kind == "goods" and L.PLAN_EACH:format(gain) or gain, from = from, note = table.concat(said, " ") }
end

local function Actions(offer)
	if offer.run then return { { text = L.GOLD_BOOK, tip = L.GOLD_BOOK_DESC, run = offer.run.open } } end
	local list, plan, seller = {}, offer.plan, offer.seller
	local link = offer.link or select(2, U.ItemInfo(offer.id)) or offer.id
	if offer.craft then list[1] = { text = L.GOLD_RECIPE, tip = L.GOLD_RECIPE_DESC, run = offer.craft.open } end
	-- (what it takes and your bags lack)
	if offer.craft and offer.craft.can == 0 then
		list[2] = { text = L.NEXT_LIST, tip = L.NEXT_LIST_DESC, run = function() W.Print(L.CRAFT_SHOP_DONE:format(offer.craft.shop())) end }
	end
	if seller then
		list[1] = { text = L.GO_THERE, tip = L.MERCHANT_GO_DESC, run = function()
			if not U.Go(seller[1], seller[2], seller[3], (U.ItemInfo(offer.id))) then W.Print(L.NO_WAY_THERE) end
		end }
	end
	-- (few of them: what this merchant still has, and when he has more, are on that page; the Professions module on)
	local professions = seller and offer.few and U.Sister("WandererProfessions")
	if professions and professions.OpenRare then
		list[2] = { text = L.GOLD_RARE, tip = L.GOLD_RARE_DESC, run = function() professions.OpenRare(offer.id) end }
	end
	if plan and offer.bags > 0 and ns.AtAuction() then list[1] = { text = L.PLAN_PREPARE, tip = L.PLAN_PREPARE_DESC, run = function() ns.PrepareSale(link) end } end
	if plan and plan.when == "wait" then list[#list + 1] = { text = L.PLAN_REMIND:format(plan.hour), run = function() ns.RemindSale(link, plan.hour) end } end
	list[#list + 1] = { text = L.GOLD_SHEET, tip = L.GOLD_SHEET_DESC, run = function() ns.ShowItemSheet(link) end }
	return list
end

-- Drawn -----------------------------------------------------------------------------------------------------------------------

local function Tiles(found)
	local shown = {}
	for _, kind in ipairs(Gold.KINDS) do
		local list, tile = found and found[kind], {}
		local best = list and list[1]
		if found and not list then tile.line = L.GOLD_WITH:format(FROM[kind] or W.ModuleName("auction"))
		elseif best then
			local copper = best.gain
			-- (what is yours: all of it; the others: the best one)
			if kind == "sell" then for index = 2, #list do copper = copper + list[index].gain end end
			tile.value, tile.role = (kind == "runs" and "" or "+ ") .. U.Coins(copper), kind == "runs" and "gold" or "good"
			tile.line = kind == "runs" and L.GOLD_RUNS_LINE:format(best.run.name) or U.Plural(#list, COUNTS[kind][1], COUNTS[kind][2])
		elseif found then tile.line = L.GOLD_NOTHING end
		shown[kind] = tile
	end
	return shown
end

local function Read()
	local found, chosen = Gold.Found(), Chosen()
	local list = found and found[chosen]
	-- (no price at all: said in the place of the cards, here only over the runs)
	local lost = found and not Gold.HasPrices()
	for _, offer in ipairs(list or {}) do offer.kind, offer.actions = chosen, Actions end
	return { ready = found and true or false, chosen = chosen, offers = list, tiles = Tiles(found),
		sub = not found and L.GOLD_LOADING or found.age and L.GOLD_PRICES:format(ns.Age(found.age)) or not lost and L.GOLD_NOTHING_TODAY
			or chosen == "runs" and L.GOLD_NO_PRICES or "",
		none = not list and L.GOLD_WITH:format(FROM[chosen] or W.ModuleName("auction")) or chosen ~= "runs" and lost and L.GOLD_NO_PRICES or NONE[chosen] }
end

function ns.OpenGold()
	if not ns.On() then return ns.SayOff() end
	if not page then
		page = Skin.OffersWindow({ kinds = Gold.KINDS, titles = TITLES, about = ABOUT, loading = L.GOLD_LOADING, read = Read,
			cards = { words = Words, more = L.GOLD_MORE }, choose = function(kind) ns.Mine().gold = kind end,
			onShow = function() Gold.Watch(true) end, onHide = function() Gold.Watch(false) end,
			window = { name = "WandererAuctionGold", title = L.GOLD_TITLE, settings = ns.WindowSettings(), help = L.GOLD_HELP, helpPad = L.GOLD_HELP_PAD,
				save = "auctionGoldPos", key = "auctionGold" } })
		Gold.OnChanged(function() page:Draw() end)
	end
	page:Open()
end
function ns.ToggleGold() if page and page.window:IsShown() then page:Close() else ns.OpenGold() end end
function ns.CloseGold() if page then page:Close() end end

BINDING_NAME_WANDERERAUCTION_GOLD = L.GOLD_TITLE
function WandererAuction_ToggleGold() if ns.started then ns.ToggleGold() end end

ns.GoldWindow = function() return page and page.window, page end -- (tests)
