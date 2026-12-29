local _, ns = ...
local L = ns.L

-- The window of the merchants' rare stock (Rare.lua): how many recipes wait for you, its four lists; each offer with its zone on its
-- picture, what you last saw on the shelf, the way there and a reminder. The recipes are told by what you can do: now, soon, for your
-- other characters.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Rare = ns.Rare

local EMPTY = {}
local EVERY = 30 -- (seconds: the times written follow the clock)
local BOUND = 1
local FIRST, ICON, BUTTON = 8, 36, 110 -- (offers shown before the others are asked for; an item's square; a button)
local TITLES = { learn = L.RARE_LEARN, sell = L.RARE_SELL, empty = L.RARE_EMPTY, all = L.RARE_ALL }
local ABOUT = { learn = L.RARE_LEARN_DESC, sell = L.RARE_SELL_DESC, empty = L.RARE_EMPTY_DESC, all = L.RARE_ALL_DESC }
local NONE = { learn = L.RARE_LEARN_NONE, sell = L.RARE_SELL_NONE, empty = L.RARE_EMPTY_NONE, all = L.RARE_NOT_FOUND }

local page, found, ticker
local chosen, all -- (the offer whose other buttons show; every offer asked for)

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

-- Drawn -----------------------------------------------------------------------------------------------------------------------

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
	-- (the two others only for the one chosen)
	if offer == chosen then
		if learn then list[#list + 1] = { text = L.RARE_RECIPE, tip = L.RARE_RECIPE_DESC, run = function() ns.OpenRecipe(learn.line, learn.spell) end } end
		local auction = Rare.Auction()
		if auction then list[#list + 1] = { text = L.RARE_SHEET, tip = L.RARE_SHEET_DESC, run = function() auction.ShowItemSheet(offer.id) end } end
	end
	return list
end

local function MakeRow(canvas)
	local row = CreateFrame("Button", nil, canvas)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	row.ground:SetColorTexture(1, 1, 1, 0.035)
	row.edges = Skin.Edges(row, 1, 1, 1, 0.12)
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	row.pic = CreateFrame("Frame", nil, row)
	row.pic:SetPoint("TOPLEFT", 1, -1)
	row.pic:SetPoint("BOTTOMLEFT", 1, 1)
	Skin.Picture(row.pic)
	row.zone = Skin.Text(row.pic, "GameFontNormal", "text")
	row.zone:SetPoint("TOPLEFT", 10, -10)
	row.word = Skin.Text(row.pic, "GameTooltipTextSmall", "soft")
	row.word:SetPoint("TOPLEFT", row.zone, "BOTTOMLEFT", 0, -3)
	row.icon = Skin.Icon(row, ICON)
	row.icon:EnableMouse(false)
	row.name = Skin.Text(row, "GameFontNormal", "text")
	row.from = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.note = Skin.Text(row, "GameTooltipTextSmall", "soft")
	row.state = Skin.Text(row, "GameTooltipTextSmall", "soft")
	for _, text in ipairs({ row.zone, row.word, row.name, row.from, row.note, row.state }) do
		text:SetJustifyH("LEFT")
		text:SetWordWrap(true)
	end
	row.from:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
	row.note:SetPoint("TOPLEFT", row.from, "BOTTOMLEFT", 0, -3)
	row.state:SetPoint("TOPLEFT", row.note, "BOTTOMLEFT", 0, -3)
	row.acts = {}
	local function Run(self) self.act.run() end
	local function Tip(self) return self.act and { self.act.text, self.act.tip } or nil end
	row.gold = Skin.Button(row, "", Run, "main", BUTTON)
	Skin.Tooltip(row.gold, Tip)
	for index = 1, 4 do
		row.acts[index] = Skin.SmallButton(row, "", Run, Tip)
	end
	row:SetScript("OnClick", function(self)
		if U.ItemClick(self.link) then return end
		Skin.Play("click")
		chosen = self.offer
		page:Draw()
	end)
	Skin.ItemTooltip(row, function(self) return self.link end, "ANCHOR_RIGHT")
	return row
end

-- One offer: the zone on its picture, the item, its merchant and price, who can learn it, the shelf, what to do.
local function Row(story, offer, main)
	local row = page:Piece("row", MakeRow)
	local name, link, quality = U.ItemInfo(offer.id)
	local state, wide = offer.state, story.wide
	row.offer, row.link = offer, link or "item:" .. offer.id
	local pic = math.floor(math.min(170, math.max(110, wide * 0.22)))
	local zone = Zone(offer)
	local word = state and not state.full and not (state.back and state.back <= time()) and L.RARE_SHELF_EMPTY
		or offer.learn and not offer.learn.me and U.ItemBind(offer.id) == BOUND and L.RARE_BOUND_SHORT or ""

	local acts = Actions(offer)
	local buttons, across = {}, BUTTON
	row.gold:SetShown(main)
	for index = 1, 4 do
		local act = acts[index]
		local button = index == 1 and main and row.gold or row.acts[index]
		if index == 1 then row.acts[1]:SetShown(not main and act ~= nil) end
		if index > 1 then button:SetShown(act ~= nil) end
		if act then
			button.act = act
			button:SetText(act.text)
			button:Fit()
			across = math.max(across, button:GetWidth())
			buttons[#buttons + 1] = button
		end
	end
	-- (acts[1] is always the way there: the tests and a controller read it)
	row.first = buttons[1]

	local left = pic + 12 + ICON + 10
	local room = math.max(120, wide - left - across - 24)
	row.zone:SetWidth(pic - 16)
	row.zone:SetText(zone)
	row.word:SetWidth(pic - 16)
	row.word:SetText(word)
	row.icon:Set(U.ItemIcon(offer.id), quality)
	row.icon:ClearAllPoints()
	row.icon:SetPoint("TOPLEFT", pic + 12, -12)
	row.name:ClearAllPoints()
	row.name:SetPoint("TOPLEFT", left, -12)
	for _, text in ipairs({ row.name, row.from, row.note, row.state }) do text:SetWidth(room) end
	row.name:SetText(name or Name(offer))
	Skin.Quality(row.name, quality)
	local from = (offer.name or L.RARE_MERCHANT) .. U.SEPARATOR .. U.Coins(offer.price)
	local note = {}
	if page.kind == "sell" and offer.resale then
		from = from .. U.SEPARATOR .. Skin.Colorize(L.RARE_EACH:format("+ " .. U.Coins(offer.resale.gain)), "good")
		note[1] = L.RARE_RESALE:format(U.Coins(offer.price), U.Coins(offer.resale.value)) .. " " .. offer.resale.said
	end
	if offer.learn then note[#note + 1] = Learner(offer) end
	row.from:SetText(from)
	row.note:SetText(table.concat(note, " "))
	row.state:SetText(Seen(offer))

	local words = 12 + U.Measure(row.name, "GetStringHeight", 14) + 3 + U.Measure(row.from, "GetStringHeight", 12) + 3
		+ (note[1] and U.Measure(row.note, "GetStringHeight", 12) + 3 or 0) + U.Measure(row.state, "GetStringHeight", 12) + 12
	local stack = 12
	for _, button in ipairs(buttons) do
		button:SetWidth(across)
		button:ClearAllPoints()
		button:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -stack)
		stack = stack + button:GetHeight() + 6
	end
	local height = math.ceil(math.max(72, words, stack + 6, U.Measure(row.zone, "GetStringHeight", 14) + U.Measure(row.word, "GetStringHeight", 12) + 30))
	row.pic:SetWidth(pic)
	row.pic:Paint({ zone = offer.place[1] }, pic - 2, height - 2)
	row.edges.Color(Skin.RGB(main and "gold" or "text", (main or offer == chosen) and 0.55 or 0.12))
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", page.area.canvas, "TOPLEFT", story.x, -story.y)
	row:SetSize(wide, height)
	story:Gap(height + 8)
end

local function Ready(offer)
	return not offer.state or offer.state.full or (offer.state.back and offer.state.back <= time()) or false
end
-- The recipes by what you can do: take them now, soon (points missing or the shelf empty), for your other characters.
local function Groups(list)
	local now, soon, others = {}, {}, {}
	for _, offer in ipairs(list) do
		local learn = offer.learn
		local into = not learn.me and others or learn.me == 0 and Ready(offer) and now or soon
		into[#into + 1] = offer
	end
	return { { L.RARE_NOW, now }, { L.RARE_SOON, soon }, { L.RARE_OTHERS, others } }, #now
end

local function Draw(story, kind, list, none)
	story:Words(ABOUT[kind], "GameTooltipText", "soft")
	story:Gap(8)
	if not list[1] then
		story:Words(none, "GameTooltipText", "muted", 20)
		return
	end
	local there = false
	for _, offer in ipairs(list) do there = there or offer == chosen end
	if not there then chosen = list[1] end
	-- (one more than the first ones: shown, rather than a button for it alone)
	local most = (all or #list <= FIRST + 1) and #list or FIRST
	local shown = 0
	local function Rows(rows, takeable)
		for _, offer in ipairs(rows) do
			if shown >= most then return end
			shown = shown + 1
			Row(story, offer, takeable and shown == 1 and Ready(offer) or false)
		end
	end
	if kind == "learn" then
		for index, group in ipairs((Groups(list))) do
			if group[2][1] and shown < most then
				story:Head(group[1], 6)
				Rows(group[2], index == 1)
			end
		end
	else Rows(list, kind ~= "empty") end
	if shown < #list then
		local more = page:Piece("more", function(canvas)
			return Skin.SmallButton(canvas, "", function()
				all = true
				page:Draw()
			end)
		end)
		more:SetLabel(L.RARE_MORE:format(#list - shown))
		more:ClearAllPoints()
		more:SetPoint("TOPLEFT", page.area.canvas, "TOPLEFT", story.x, -story.y)
		story:Gap(more:GetHeight() + 6)
	end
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
	local auction = Rare.Auction()
	local none = kind == "sell" and (not auction and L.RARE_WITH:format(W.ModuleName("auction")) or not auction.HasPrices() and L.RARE_NO_PRICES) or search.active() and L.RARE_NOT_FOUND or NONE[kind]
	local tabs = {}
	for index, key in ipairs(Rare.KINDS) do
		local count = key ~= "all" and found[key] and #found[key] or 0
		tabs[index] = { key, TITLES[key] .. (count > 0 and U.SEPARATOR .. count or "") }
	end
	local _, waiting = Groups(found.learn)
	return { head = waiting > 0 and U.Plural(waiting, L.RARE_WAITING_ONE, L.RARE_WAITING) or L.RARE_WAITING_NONE, tabs = tabs, chosen = kind,
		foot = found.visits > 0 and U.Plural(found.visits, L.RARE_VISIT_ONE, L.RARE_VISITS) or L.RARE_NO_VISIT,
		draw = function(story)
			if ready == false then return story:Words(L.RARE_LOADING, "GameTooltipText", "soft", 20) end
			Draw(story, kind, list, none)
		end }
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
		page = ns.Journey({ read = Read, tool = function(window) return search:Tool(window) end,
			choose = function(kind) ns.Mine().rareKind, all, chosen = kind, nil, nil end,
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
	page.tool:SetText("")
	for _, kind in ipairs({ "empty", "all" }) do
		for index, offer in ipairs(found and found[kind] or EMPTY) do
			if offer.id == item then
				ns.Mine().rareKind = kind
				-- (at the top, so that it is among the first ones)
				table.insert(found[kind], 1, table.remove(found[kind], index))
				chosen, all = offer, nil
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
