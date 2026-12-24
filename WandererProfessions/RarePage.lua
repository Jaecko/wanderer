local _, ns = ...
local L = ns.L

-- The window of the merchants' rare stock (Rare.lua): four tiles, the recipes you can still learn, what sells again for more, the
-- shelves you saw empty with the moment they are full again, and all of it; under them the cards of the one chosen, each with its
-- merchant, what you last saw there, the way to him and a reminder.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Rare = ns.Rare

local EMPTY = {}
local EVERY = 30 -- (seconds: the times written follow the clock)
local BOUND = 1
local TITLES = { learn = L.RARE_LEARN, sell = L.RARE_SELL, empty = L.RARE_EMPTY, all = L.RARE_ALL }
local ABOUT = { learn = L.RARE_LEARN_DESC, sell = L.RARE_SELL_DESC, empty = L.RARE_EMPTY_DESC, all = L.RARE_ALL_DESC }
local NONE = { learn = L.RARE_LEARN_NONE, sell = L.RARE_SELL_NONE, empty = L.RARE_EMPTY_NONE, all = L.RARE_NOT_FOUND }

local page, found, ticker

local function Zone(offer) return U.MapName(offer.place[1], offer.place[2], offer.place[3]) or "?" end
local search = W and U.Debounce and ns.CardSearch(function() return page end, L.RARE_SEARCH, function(offer) return { offer.name or "", Zone(offer) } end)
local function Name(offer) return (U.ItemLabel(offer.id, search.redraw)) end

-- The reminder: at the moment the shelf is full again, a notice; a click opens the window on it. This character's own.
Rare.reminders = U and U.Reminders and U.Reminders({
	store = function() return U.Sub(ns.Mine(), "rare") end,
	on = function() return ns.On() end,
	tell = function(key, one)
		W.Toast(L.RARE_TITLE, L.RARE_REMIND_TEXT:format((U.ItemLabel(one.item)), one.zone or "?"), { onClick = function() ns.OpenRare(one.item) end,
			hint = L.RARE_REMIND_HINT, id = "professionsRare" .. key })
	end,
})

-- Words -----------------------------------------------------------------------------------------------------------------------

local function Seen(offer)
	local state = offer.state
	if not state then return L.RARE_NEVER end
	if state.full then return Skin.Colorize(L.RARE_SEEN:format(U.AgoWords(time() - state.at)), "good") end
	local gone = L.RARE_GONE:format(U.AgoWords(time() - state.at))
	if not state.back then return gone end
	if state.back <= time() then return gone .. " " .. Skin.Colorize(L.RARE_BACK, "good") end
	return gone .. " " .. Skin.Colorize(L.RARE_WAIT:format(U.Ago(state.back - time())), "warn")
end

-- Who can learn it: you, now or in some points; else your other characters.
local function Learner(offer)
	local learn = offer.learn
	local trade = (U.LineName(learn.line) or "") .. " " .. learn.skill
	local said = { trade .. (learn.me and U.SEPARATOR .. (learn.me == 0 and L.RARE_CAN or U.Plural(learn.me, L.RARE_SHORT_ONE, L.RARE_SHORT)) or "") .. "." }
	local names = {}
	for _, one in ipairs(learn.others) do
		names[#names + 1] = U.ClassName(one.name, one.class) .. (one.short > 0 and " (" .. L.TIP_IN_POINTS:format(one.short) .. ")" or "")
	end
	if names[1] then
		said[2] = (U.ItemBind(offer.id) == BOUND and L.RARE_FOR_BOUND or L.RARE_FOR):format(table.concat(names, ", "))
	end
	if U.ItemCount(offer.id, true) > 0 then said[#said + 1] = L.RARE_HELD end
	return table.concat(said, " ")
end

local function Words(offer)
	local name, link, quality = U.ItemInfo(offer.id)
	local kind, state = page.kind, offer.state
	local note, gain, role = {}, U.Coins(offer.price), "gold"
	if kind == "sell" and offer.resale then
		gain, role = L.RARE_EACH:format("+ " .. U.Coins(offer.resale.gain)), "good"
		note[1] = L.RARE_RESALE:format(U.Coins(offer.price), U.Coins(offer.resale.value)) .. " " .. offer.resale.said
	elseif kind == "empty" then
		gain, role = "", "muted"
		if state.back then
			gain, role = state.back > time() and L.RARE_WITHIN:format(U.Ago(state.back - time())) or L.RARE_BACK_SHORT, state.back > time() and "gold" or "good"
		end
	end
	if offer.learn then note[#note + 1] = Learner(offer) end
	note[#note + 1] = Seen(offer)
	local from = (offer.name or L.RARE_MERCHANT) .. ", " .. Zone(offer)
	if kind == "empty" then from = from .. U.SEPARATOR .. U.Coins(offer.price) end
	return { icon = U.ItemIcon(offer.id), quality = quality, name = name or Name(offer), link = link or "item:" .. offer.id,
		gain = gain, role = role, from = from, note = table.concat(note, " ") }
end

local function Actions(offer)
	local place, state, learn = offer.place, offer.state, offer.learn
	local list = { { text = L.GO_THERE, tip = L.MERCHANT_GO_DESC, run = function()
		if not U.Go(place[1], place[2], place[3], (Name(offer))) then W.Print(L.NO_WAY_THERE) end
	end } }
	if state and state.back and state.back > time() then
		local key = offer.npc .. ":" .. offer.id
		local set = Rare.reminders:Has(key)
		list[2] = { text = set and L.RARE_REMIND_OFF or L.RARE_REMIND, tip = L.RARE_REMIND_DESC, run = function()
			if set then Rare.reminders:Drop(key) else Rare.reminders:Set(key, { at = state.back, item = offer.id, zone = Zone(offer) }) end
			page:Draw()
		end }
	end
	if learn then list[#list + 1] = { text = L.RARE_RECIPE, tip = L.RARE_RECIPE_DESC, run = function() ns.OpenRecipe(learn.line, learn.spell) end } end
	local auction = Rare.Auction()
	if auction then list[#list + 1] = { text = L.RARE_SHEET, tip = L.RARE_SHEET_DESC, run = function() auction.ShowItemSheet(offer.id) end } end
	return list
end

-- Drawn -----------------------------------------------------------------------------------------------------------------------

local function Tiles()
	local auction = Rare.Auction()
	local learn, sell, empty = #found.learn, found.sell, found.empty
	local best, first = sell and sell[1], empty[1]
	local back = first and first.state.back
	return {
		learn = { value = learn > 0 and tostring(learn) or "-", line = learn > 0 and U.Plural(learn, L.RARE_LEARN_ONE, L.RARE_LEARN_MANY) or L.RARE_NOTHING,
			role = learn > 0 and "gold" or "muted" },
		sell = { value = best and "+ " .. U.Coins(best.resale.gain) or "-", role = best and "good" or "muted",
			line = best and U.Plural(#sell, L.RARE_SELL_ONE, L.RARE_SELL_MANY) or not auction and L.RARE_WITH:format(W.ModuleName("auction")) or L.RARE_NOTHING },
		empty = { value = back and (back > time() and L.RARE_WITHIN:format(U.Ago(back - time())) or L.RARE_BACK_SHORT) or first and tostring(#empty) or "-",
			line = first and U.Plural(#empty, L.RARE_EMPTY_ONE, L.RARE_EMPTY_MANY) or L.RARE_NOTHING, role = first and "gold" or "muted" },
		all = { value = tostring(#found.all), line = L.RARE_ALL_LINE, role = "text" },
	}
end

local function Chosen()
	local kept = ns.Mine().rareKind
	if TITLES[kept or ""] then return kept end
	for _, kind in ipairs(Rare.KINDS) do if found[kind] and found[kind][1] then return kind end end
	return "all"
end

local function Read()
	found = found or Rare.Gather()
	local kind = Chosen()
	page.kind = kind
	local list, ready = search:Keep(found[kind] or EMPTY)
	for _, offer in ipairs(list) do offer.actions = Actions end
	local auction = Rare.Auction()
	local none = kind == "sell" and (not auction and L.RARE_WITH:format(W.ModuleName("auction")) or not auction.HasPrices() and L.RARE_NO_PRICES) or search.active() and L.RARE_NOT_FOUND or NONE[kind]
	return { ready = ready, chosen = kind, offers = list, none = none, tiles = Tiles(),
		sub = found.visits > 0 and U.Plural(found.visits, L.RARE_VISIT_ONE, L.RARE_VISITS) or L.RARE_NO_VISIT }
end

local gatherSoon = U and U.Debounce(0.3, function()
	if not (page and page.window and page.window:IsShown()) then return end
	found = nil
	page:Draw()
end)

-- The window (item: opened on it, among all of them).
function ns.OpenRare(item)
	if not ns.On() then return ns.SayOff() end
	if not page then
		page = Skin.OffersWindow({ kinds = Rare.KINDS, titles = TITLES, about = ABOUT, loading = L.RARE_LOADING, read = Read,
			tool = function(panel) return search:Tool(panel) end,
			cards = { words = Words, more = L.RARE_MORE }, choose = function(kind) ns.Mine().rareKind = kind end,
			onShow = function()
				found = nil
				ticker = ticker or C_Timer.NewTicker(EVERY, function() page:Draw() end)
			end,
			onHide = function()
				if ticker then ticker:Cancel() end
				ticker = nil
			end,
			window = { name = "WandererProfessionsRare", title = L.RARE_TITLE, settings = "module:professions", help = L.RARE_HELP, helpPad = L.RARE_HELP_PAD,
				save = "professionsRarePos", key = "professionsRare" } })
	end
	page:Open()
	if not item then return end
	page.panel.tool:SetText("")
	for _, kind in ipairs({ "empty", "all" }) do
		for index, offer in ipairs(found and found[kind] or EMPTY) do
			if offer.id == item then
				ns.Mine().rareKind = kind
				-- (at the top, so that it is among the first cards)
				table.insert(found[kind], 1, table.remove(found[kind], index))
				page:Reset()
				return page:Draw()
			end
		end
	end
end
function ns.ToggleRare() if page and page.window:IsShown() then page:Close() else ns.OpenRare() end end
function ns.RareShown() return page ~= nil and page.window:IsShown() or false end -- (tests)

function ns.InitRare()
	W.AddMerchants(ns.RARE, ns.RARE_SELLERS)
	ns.OnChanged(function()
		if page and not ns.On() then page:Close() end
		gatherSoon()
	end)
	Rare.reminders:Watch()
end

BINDING_NAME_WANDERERPROFESSIONS_RARE = L.RARE_TITLE
function WandererProfessions_ToggleRare() if ns.ready then ns.ToggleRare() end end

ns.RareWindow = function() return page and page.window, page end -- (tests)
