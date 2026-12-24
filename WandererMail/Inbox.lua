local _, ns = ...
local L = ns.L

-- Wanderer's mailbox, the letters received. Under the heading, four tiles say what waits (the gold, the items, what
-- is to pay on delivery, what is about to be lost): each one a filter of the list. On the left, quick filters, then
-- every letter in one list (no pages), grouped (the auction house's, the players', the others: the game's own),
-- each group with a quiet "Take"; on the right, the letter chosen, read in place (Letter.lua); at the foot, the
-- shortcuts said, "Only the gold" and the one "Take all" (how far while they take, what was taken after), and
-- going on past the 50 letters shown.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local MAX_ATTACHMENTS = ATTACHMENTS_MAX_RECEIVE or 16
local LIST_SHARE = 0.46 -- of the page's width, for the list
local GAP = 20 -- between the list and the letter
local FOOT = 52 -- the foot's height
local TILE_GAP = 10
local ROWS_MADE = 30
local AVATAR = 34 -- a row's round picture

local page, list
local filter -- the letters shown: nil (all), "auction", "players", "gold", "cod", "items" or "soon"

-- What the inbox holds ---------------------------------------------------------------------------------------

local COD_ICON = "Interface\\Icons\\INV_Misc_Note_02"
local COIN_ICON = "Interface\\Icons\\INV_Misc_Coin_01"
local LETTER_ICON = "Interface\\Icons\\INV_Letter_15"
local AUCTION_ICON = "Interface\\Icons\\INV_Hammer_20"
local SOLD_ICON = "Interface\\Icons\\INV_Misc_Coin_02"

-- One letter as the window reads it (its words, what it holds, what it is), without opening it.
function ns.ReadLetter(index)
	local packageIcon, stationery, sender, subject, money, cod, days, _, wasRead, wasReturned, textCreated, canReply, isGM =
		Safe(GetInboxHeaderInfo, index)
	local letter = {
		index = index, sender = Clean(sender), subject = Clean(subject) or "", money = Clean(money) or 0, cod = Clean(cod) or 0,
		days = tonumber(Clean(days)), read = Clean(wasRead) and true or false, returned = Clean(wasReturned) and true or false,
		textCreated = Clean(textCreated) and true or false, canReply = Clean(canReply) and true or false, gm = Clean(isGM) and true or false,
		items = {},
	}
	for slot = 1, MAX_ATTACHMENTS do
		local name, id, icon, count, quality = Safe(GetInboxItem, index, slot)
		name = Clean(name)
		if name then
			id = tonumber(Clean(id))
			letter.items[#letter.items + 1] = { slot = slot, name = name, id = id, icon = Clean(icon) or (id and U.ItemIcon(id)),
				count = tonumber(Clean(count)) or 1, quality = tonumber(Clean(quality)),
				link = Clean(Safe(rawget(_G, "GetInboxItemLink"), index, slot)) }
		end
	end
	letter.kind = ns.LetterKind(index)
	letter.group = ns.LetterGroup(index, letter.kind)
	letter.canDelete = Clean(Safe(InboxItemCanDelete, index)) and true or false
	-- (who a player is to you: your character, a friend, of your guild...; his class when a list gives it)
	if letter.group == "players" then letter.how, letter.class = ns.SenderInfo(letter.sender) end
	-- (gold from a name you do not know: left whole by a take of many, marked in the list; left too, but not marked, while
	-- your lists are still to come)
	local stranger = ns.StrangerOf(index, letter.kind)
	letter.stranger, letter.left = stranger == "stranger" and stranger or nil, stranger ~= nil
	-- Its icon: to pay on delivery (a receipt), its first item, its gold, a package, its paper.
	local first = letter.items[1]
	if letter.cod > 0 then
		letter.icon = COD_ICON
	elseif first then
		letter.icon, letter.quality = first.icon, first.quality
	elseif letter.money > 0 then
		letter.icon = COIN_ICON
	else
		letter.icon = Clean(packageIcon) or Clean(stationery) or LETTER_ICON
	end
	-- What it is called in the list: the sender, or for the auction house what happened ("Sold: Linen ×20").
	letter.title = letter.sender or (UNKNOWN or "?")
	local words = ({ sold = L.ROW_SOLD, won = L.ROW_WON, back = L.ROW_BACK, outbid = L.ROW_OUTBID, pending = L.ROW_PENDING })[letter.kind]
	if words then
		local _, item, who, _, _, _, _, _, _, _, count = Safe(rawget(_G, "GetInboxInvoiceInfo"), index)
		item, count, who = Clean(item), tonumber(Clean(count)), Clean(who)
		item = item or ns.SubjectItem(letter.subject) or (first and first.name)
		-- (its picture: the item itself, held or known by its name; else what happened: coins for a sale, the hammer)
		local id = first and first.id or U.ItemIDByName(item)
		letter.picture = first and first.icon or (id and U.ItemIcon(id)) or nil
		letter.pictureQuality = first and first.quality or (id and U.ItemQuality(id)) or nil
		if not letter.picture then letter.picture = (letter.kind == "sold" or letter.kind == "pending") and SOLD_ICON or AUCTION_ICON end
		if item and count and count > 1 then item = item .. " ×" .. count end
		if item then letter.title = words:format(item) end
		-- (the other side of the sale, said under it)
		if type(who) == "string" and who ~= "" then
			if letter.kind == "won" then letter.counterpart = L.ROW_SELLER:format(who)
			elseif letter.kind == "sold" or letter.kind == "pending" then letter.counterpart = L.ROW_BUYER:format(who) end
		end
	end
	return letter
end

-- Every letter shown in the inbox.
function ns.InboxLetters()
	local letters = {}
	for index = 1, (ns.Letters()) do letters[index] = ns.ReadLetter(index) end
	return letters
end

-- A letter holds something (gold or items).
local function Holds(letter) return letter.money > 0 or letter.items[1] ~= nil end

-- Letters about to leave with something inside.
local function Soon(letter) return Holds(letter) and ns.LeavesSoon(letter.days) end

-- What the inbox holds, for the tiles: gold, items, the amounts to pay on delivery (and in how many letters), the
-- letters with something inside about to leave, the next of them ({ days, who }).
function ns.Holdings(letters)
	local held = { gold = 0, items = 0, cod = 0, goldLetters = 0, codLetters = 0, soon = 0 }
	for _, letter in ipairs(letters or ns.InboxLetters()) do
		held.gold = held.gold + letter.money
		held.items = held.items + #letter.items
		held.cod = held.cod + letter.cod
		if letter.money > 0 then held.goldLetters = held.goldLetters + 1 end
		if letter.cod > 0 then held.codLetters = held.codLetters + 1 end
		if Soon(letter) then
			held.soon = held.soon + 1
			if not held.leaving or letter.days < held.leaving.days then
				held.leaving = { days = letter.days, who = letter.title }
			end
		end
	end
	return held
end

-- What a take brings (gold, items), as Mail.lua's take picks the letters: never one to pay on delivery, a game master's,
-- nor one with a stranger's gold. group: only the letters of that group.
local function Takes(letters, group)
	local gold, items = 0, 0
	for _, letter in ipairs(letters) do
		if letter.cod == 0 and not letter.gm and not letter.left and (not group or letter.group == group) then
			gold = gold + letter.money
			items = items + #letter.items
		end
	end
	return gold, items
end

-- "3 gold 95 silver, 15 items" (what is there).
local function Worth(gold, items)
	local parts = {}
	if gold > 0 then parts[#parts + 1] = U.Coins(gold) end
	if items > 0 then parts[#parts + 1] = U.Plural(items, L.MSG_ITEM_ONE, L.MSG_ITEMS) end
	return table.concat(parts, ", ")
end

-- What a player is to you, in words ("guild", "friend", "your character"); nil: no word.
function ns.RelationOf(letter)
	local how = letter.how
	if how == "mine" then return L.REL_MINE end
	if how == "guild" then return L.REL_GUILD end
	if how == "friend" then return L.REL_FRIEND end
	if how == "group" then return L.REL_GROUP end
	return nil
end

-- A round picture in a thin ring: the item an auction house's letter is about (the ring in its quality's colour), the
-- post's paper, or a player's initial in his class's colour.
-- av:Set(letter).
function ns.Avatar(parent, size)
	local av = CreateFrame("Frame", nil, parent)
	av:SetSize(size, size)
	av.ground = av:CreateTexture(nil, "BACKGROUND")
	av.ground:SetAllPoints()
	-- (cut round when the game can; else a square)
	Skin.RoundMask(av, av.ground)
	av.icon = Skin.RoundPortrait(av, size - 3)
	av.icon:SetPoint("CENTER")
	av.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	av.initial = Skin.Text(av, size >= 40 and "GameFontNormalLarge" or size < 24 and "GameTooltipTextSmall" or "GameTooltipHeaderText", "text")
	av.initial:SetPoint("CENTER")
	function av:Set(letter)
		local group = letter and letter.group
		self.icon:SetShown(group ~= "players")
		self.icon.ring:SetShown(group ~= "players" and self.icon.ringShown)
		self.icon.ring:SetVertexColor(Skin.RGB("gold", 0.5))
		self.ground:SetShown(group == "players")
		self.initial:SetShown(group == "players")
		if group == "auction" then
			self.icon:SetTexture(letter.picture or AUCTION_ICON)
			local quality = letter.pictureQuality
			if quality and quality > 1 then self.icon.ring:SetVertexColor(U.QualityColor(quality)) end
		elseif group == "players" then
			self.initial:SetText(U.Initial(letter.sender))
			if letter.class and U.ClassColor(letter.class) then
				local r, g, b = U.ClassRGB(letter.class)
				self.ground:SetColorTexture(r * 0.3, g * 0.3, b * 0.3, 1)
				self.initial:SetTextColor(r, g, b)
			else
				self.ground:SetColorTexture(1, 1, 1, 0.09)
				self.initial:SetTextColor(Skin.RGB("soft"))
			end
		else
			self.icon:SetTexture(LETTER_ICON)
		end
	end
	return av
end

-- What every square of an item has on its icon, a letter's and the one you write: its count, and its light under the
-- mouse (on the icon: a frame of its own, above what the square draws).
function ns.DressSquare(square)
	square.count = Skin.GameWindows() and square.icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal") or Skin.Text(square.icon, "GameTooltipTextSmall", "text")
	square.count:SetPoint("BOTTOMRIGHT", square.icon, "BOTTOMRIGHT", -3, 3)
	square.hover = Skin.IconHover(square.icon:CreateTexture(nil, "OVERLAY"))
	square.hover:SetAllPoints()
	square.hover:Hide()
end

-- The groups, in order: their title and the take that empties them.
local GROUPS = {
	{ key = "auction", mode = "auction", title = function() return L.AUCTION_HOUSE end },
	{ key = "players", mode = "people", title = function() return L.PLAYERS end },
	{ key = "others", mode = "others", title = function() return L.GROUP_OTHERS end },
}

-- The quick filters, and what a tile filters by (a letter passes or not).
local FILTERS = {
	auction = function(letter) return letter.group == "auction" end,
	players = function(letter) return letter.group == "players" end,
	gold = function(letter) return letter.money > 0 end,
	cod = function(letter) return letter.cod > 0 end,
	items = function(letter) return letter.items[1] ~= nil end,
	soon = Soon,
}
local PILLS = { "all", "auction", "players", "gold", "cod" }

-- The list's lines: each group's heading, then its letters (the game's order: the newest first), those passing the
-- filter chosen.
local function Entries(letters)
	local byGroup = { auction = {}, players = {}, others = {} }
	local pass = filter and FILTERS[filter]
	for _, letter in ipairs(letters or ns.InboxLetters()) do
		if not pass or pass(letter) then
			local group = byGroup[letter.group] or byGroup.players
			group[#group + 1] = letter
		end
	end
	local entries = {}
	for _, group in ipairs(GROUPS) do
		local found = byGroup[group.key]
		if found[1] then
			entries[#entries + 1] = { header = group.title() .. "  \194\183  " .. #found, group = group.key, mode = group.mode }
			for _, letter in ipairs(found) do
				local c = Skin.COLORS[letter.read and "soft" or "text"]
				entries[#entries + 1] = { name = letter.title, icon = letter.icon, quality = letter.quality, color = c, letter = letter }
			end
		end
	end
	return entries
end
ns.InboxEntries = Entries -- (tests)

-- A letter's tooltip: who, what, what it holds, when it leaves.
local function LetterTip(letter)
	local lines = { letter.title }
	if letter.subject ~= "" then lines[#lines + 1] = { letter.subject, Skin.RGB("text") } end
	if letter.items[1] then
		lines[#lines + 1] = { L.TIP_ATTACHED, Skin.RGB("label") }
		for _, item in ipairs(letter.items) do
			local r, g, b = U.QualityColor(item.quality or 1)
			lines[#lines + 1] = { item.count > 1 and (item.name .. " ×" .. item.count) or item.name, r, g, b }
		end
	end
	if letter.money > 0 then lines[#lines + 1] = { L.TIP_GOLD:format(U.Coins(letter.money)), Skin.RGB("good") } end
	if letter.stranger then lines[#lines + 1] = { L.TIP_STRANGER, Skin.RGB("warn") } end
	if letter.cod > 0 then lines[#lines + 1] = { L.TIP_COD:format(U.Coins(letter.cod)), Skin.RGB("bad") } end
	local fate = ns.LetterFate(letter.index, true)
	if fate then lines[#lines + 1] = { fate, Skin.RGB("muted") } end
	return lines
end

-- The list ------------------------------------------------------------------------------------------------------

-- A take's button: "Stop 12 / 40" while it takes, its words otherwise; waiting while another one takes.
local function ShowTake(button, mode, words)
	local running = ns.Running()
	if running == mode then
		button:SetText(L.MAIL_STOP_COUNT:format(ns.Progress()))
	else
		button:SetText(words)
	end
	if button.Fit then button:Fit() end
	button:SetEnabled(not running or running == mode)
end

-- A row's own pieces beside the table's: the round picture, the unread mark, the subject under the name, the chips
-- of what it holds, its days, a group's "Take".
local function Dress(row)
	if row.subject then return end
	row.avatar = ns.Avatar(row, AVATAR)
	row.avatar:SetPoint("LEFT", row, "LEFT", 8, 0)
	row.dot = Skin.Glyph(row, "dot", 10, "OVERLAY")
	row.dot:SetVertexColor(Skin.RGB("gold"))
	row.dot:SetPoint("TOPLEFT", row.avatar, "TOPLEFT", -4, 4)
	row.subject = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.subject:SetJustifyH("LEFT")
	if row.subject.SetWordWrap then row.subject:SetWordWrap(false) end
	row.stranger = Skin.Chip(row)
	row.chipGold, row.chipItems, row.chipCod = Skin.Chip(row), Skin.Chip(row), Skin.Chip(row)
	row.soon = Skin.Chip(row)
	row.when = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.when:SetJustifyH("RIGHT")
	if row.when.SetWordWrap then row.when:SetWordWrap(false) end
	row.take = Skin.SmallButton(row, "", function(self)
		if self.mode then ns.StartTaking(self.mode) end
	end, function(self)
		return ({ auction = L.TAKE_AUCTION_DESC, people = L.TAKE_PEOPLE_DESC, others = L.TAKE_OTHERS_DESC })[self.mode]
	end, 20)
	-- (on the line of the group's words, at the row's bottom)
	row.take:SetPoint("RIGHT", row, "BOTTOMRIGHT", -8, math.max(11, 4 + U.Measure(row.header, "GetStringHeight", 11) / 2))
	-- Hovered: the letter's tooltip (who, what it holds, when it leaves).
	row:SetScript("OnEnter", function(self)
		local entry = self.entry
		if not entry or entry.header then return end
		self.hover:SetShown(not self.chosen:IsShown())
		Skin.ShowTip(self, LetterTip(entry.letter), "ANCHOR_RIGHT")
	end)
end

local letters = {} -- the letters read at the last draw (the rows' headings read their takes from them)

local function DrawRow(row, entry)
	Dress(row)
	local letter = entry and entry.letter
	row.avatar:SetShown(letter ~= nil)
	row.dot:SetShown(letter ~= nil and not letter.read)
	row.subject:SetShown(letter ~= nil)
	row.when:SetShown(letter ~= nil)
	if not letter then
		row.stranger:Set(nil)
		for _, chip in ipairs({ row.chipGold, row.chipItems, row.chipCod, row.soon }) do chip:Set(nil) end
	end
	-- A group's heading: its own "Take", while something there can be taken (or while it takes): not under a filter
	-- that shows other letters than its own.
	local mode = entry and entry.header and entry.mode
	row.take.mode = mode or nil
	local running = ns.Running()
	local takes = mode and (filter == nil or filter == entry.group) and (running == mode or ns.Pieces(mode) > 0)
	row.take:SetShown(takes and true or false)
	if takes then
		local gold, items = Takes(letters, entry.group)
		local worth = Worth(gold, items)
		ShowTake(row.take, mode, worth ~= "" and L.TAKE_OF:format(worth) or L.TAKE_GROUP)
	end
	if not letter then return end
	row.avatar:Set(letter)
	-- What it holds, from the right: items, gold, what is to pay (the red one).
	row.chipCod:Set(letter.cod > 0 and L.ROW_COD:format(U.Coins(letter.cod)) or nil, "red")
	row.chipGold:Set(letter.money > 0 and U.Coins(letter.money) or nil, "gold")
	local count = #letter.items
	row.chipItems:Set(count > 0 and U.Plural(count, L.MSG_ITEM_ONE, L.MSG_ITEMS) or nil, "grey")
	local previous
	for _, chip in ipairs({ row.chipItems, row.chipGold, row.chipCod }) do
		chip:ClearAllPoints()
		if chip:IsShown() then
			if previous then chip:SetPoint("RIGHT", previous, "LEFT", -4, 0) else chip:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -7) end
			previous = chip
		end
	end
	-- Its days: quiet, in the warning colour (a chip) when the letter leaves soon.
	local soon = ns.LeavesSoon(letter.days)
	local days = letter.days and U.Ago(math.floor(letter.days * 86400)) or ""
	row.when:SetText(soon and "" or Skin.Colorize(days, "muted"))
	row.when:ClearAllPoints()
	row.when:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 8)
	row.soon:ClearAllPoints()
	row.soon:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 5)
	row.soon:Set(soon and days or nil, "warn")
	-- (the name over the subject; the name stops before its chips, the subject before its days)
	local relation = ns.RelationOf(letter)
	row.name:SetText(letter.title .. (relation and (U.SEPARATOR .. Skin.Colorize(relation, "muted")) or ""))
	row.name:ClearAllPoints()
	row.name:SetPoint("TOPLEFT", row.avatar, "TOPRIGHT", 10, 2)
	if previous then row.name:SetPoint("TOPRIGHT", previous, "TOPLEFT", -8, 2) else row.name:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -8) end
	row.stranger:ClearAllPoints()
	row.stranger:SetPoint("BOTTOMLEFT", row.avatar, "BOTTOMRIGHT", 10, -2)
	row.stranger:Set(letter.stranger and L.CHIP_STRANGER or nil, "gold")
	row.subject:ClearAllPoints()
	if letter.stranger then
		row.subject:SetPoint("BOTTOMLEFT", row.stranger, "BOTTOMRIGHT", 6, 2)
	else
		row.subject:SetPoint("BOTTOMLEFT", row.avatar, "BOTTOMRIGHT", 10, -1)
	end
	row.subject:SetPoint("BOTTOMRIGHT", soon and row.soon or row.when, "BOTTOMLEFT", -8, soon and 3 or 0)
	-- (the auction house's: who bought or sold under what happened; else the subject)
	row.subject:SetText((letter.group == "auction" and (letter.counterpart or letter.sender or letter.subject)) or letter.subject or "")
end

local entries = {}
local function DrawList()
	if not list then return end
	local offset = list:Clamp(#entries)
	local chosen = ns.ChosenIndex()
	for index, row in ipairs(list.rows) do
		local entry = entries[offset + index]
		row:Fill(entry, entry ~= nil and entry.letter ~= nil and entry.letter.index == chosen)
		if entry and index <= list.count then DrawRow(row, entry) end
	end
	-- (the box not read yet this visit: the loading screen, never "empty" before the game has answered)
	local waiting = entries[1] == nil and ns.inboxRead == false
	list.empty:SetText(filter and L.FILTER_EMPTY or L.INBOX_EMPTY)
	list.empty:SetShown(entries[1] == nil and not waiting)
	if waiting then list.loading:Start(L.LOADING_INBOX) else list.loading:Stop() end
end

-- A click on a letter: Shift takes it, Ctrl sends a player's back (asked first), else it is read on the right.
local function Clicked(entry)
	local letter = entry and entry.letter
	if not letter then return end
	if Clean(Safe(IsShiftKeyDown)) then
		if not ns.Running() then ns.TakeLetter(letter.index) end
		return
	end
	if Clean(Safe(IsControlKeyDown)) then
		if not ns.Running() then ns.AskReturn(letter.index) end
		return
	end
	ns.ChooseLetter(letter.index)
end

-- The tiles and the quick filters ----------------------------------------------------------------------------------

local TILES = { "gold", "items", "cod", "soon" }

-- A filter chosen; chosen again: all the letters.
local function SetFilter(key)
	filter = (key ~= nil and filter ~= key) and key or nil
	if list then list.offset = 0 end
	ns.DrawInbox()
end
function ns.InboxFilter() return filter end -- (tests)
function ns.InboxTiles() return page and page.tiles end -- (tests)
function ns.SetInboxFilter(key) -- (tests)
	filter = key
	if list then list.offset = 0 end
	ns.DrawInbox()
end

local function DrawTiles(held, free, waiting)
	local tiles = page.tiles
	local function Value(text, role) return waiting and "\226\128\166" or text, waiting and "muted" or role end
	local value, role = Value(U.Coins(held.gold), held.gold > 0 and "gold" or "muted")
	tiles.gold:Set(L.TILE_GOLD, value, not waiting and (held.goldLetters > 0 and U.Plural(held.goldLetters, L.TILE_IN_ONE, L.TILE_IN_MANY) or L.TILE_NONE) or "", role)
	value, role = Value(tostring(held.items), held.items > 0 and "text" or "muted")
	local line = free and L.TILE_FREE:format(free) or ""
	if free and free < held.items then line = Skin.Colorize(line, "warn") end
	tiles.items:Set(L.TILE_ITEMS, value, not waiting and line or "", role)
	value, role = Value(U.Coins(held.cod), held.cod > 0 and "bad" or "muted")
	tiles.cod:Set(L.TILE_COD, value, not waiting and (held.codLetters > 0 and U.Plural(held.codLetters, L.TILE_COD_ONE, L.TILE_COD_MANY) or L.TILE_COD_NONE) or "", role)
	value, role = Value(tostring(held.soon), held.soon > 0 and "warn" or "muted")
	tiles.soon:Set(L.TILE_SOON, value, not waiting and L.TILE_SOON_LINE:format(ns.SOON_DAYS) or "", role)
	for _, key in ipairs(TILES) do tiles[key]:SetChosen(filter == key) end
	tiles.gold.tileTitle, tiles.items.tileTitle, tiles.cod.tileTitle, tiles.soon.tileTitle = L.TILE_GOLD, L.TILE_ITEMS, L.TILE_COD, L.TILE_SOON
	tiles.soon.leaving = held.leaving
	-- (as tall as the tallest: its words may wrap at a narrow width)
	local row = {}
	for index, key in ipairs(TILES) do row[index] = tiles[key] end
	return Skin.StatRow(row)
end

-- A pill's look: chosen in gold, else quiet.
local function PillChosen(button, on)
	button.ground:SetColorTexture(Skin.RGB("gold", on and 0.2 or 0.04))
	button.caption:SetTextColor(Skin.RGB(on and "gold" or "label"))
end

local function DrawPills(counts)
	for _, pill in ipairs(page.pills) do
		local count = counts[pill.key]
		pill.button:SetText(pill.label() .. " \194\183 " .. count)
		-- (as wide as its words and a little air: a pill, not a button)
		pill.button:SetWidth(math.ceil(U.Measure(pill.button.caption, "GetStringWidth", 40)) + 22)
		PillChosen(pill.button, (filter or "all") == pill.key)
	end
end

-- The pills side by side, a second line when they do not fit: the height they take.
local function PlacePills()
	local buttons = {}
	for index, pill in ipairs(page.pills) do buttons[index] = pill.button end
	return Skin.Flow(page, buttons, 0, (page.tileHeight or 64) + TILE_GAP, page.listWidth or 300, 6, 6)
end

-- The foot ------------------------------------------------------------------------------------------------------

local function DrawFoot()
	local foot = page.foot
	local gold, items = Takes(letters)
	local worth = Worth(gold, items)
	ShowTake(foot.all, "all", worth ~= "" and L.TAKE_ALL_OF:format(worth) or L.MAIL_TAKE_ALL)
	ShowTake(foot.gold, "gold", L.GOLD_ONLY)
	local offer = ns.GoOnOffered()
	foot.goOn:SetShown(offer)
	-- (the words on the left, up to the buttons shown)
	foot.hint:ClearAllPoints()
	foot.hint:SetPoint("LEFT", foot, "LEFT", 0, -2)
	foot.hint:SetPoint("RIGHT", offer and foot.goOn or foot.gold, "LEFT", -12, 0)
	-- (what a take did, for a while; else the letters the post keeps beyond those shown; else the shortcuts on them)
	local shown, total = ns.Letters()
	local said = ns.saidText or total > shown and U.Plural(total - shown, L.SUM_MORE_ONE, L.SUM_MORE)
	if said then
		foot.hint:SetText(said)
		foot.hint:SetTextColor(Skin.RGB("soft"))
	else
		foot.hint:SetText(U.UsingPad() and L.HINT_INBOX_PAD or L.HINT_INBOX)
		foot.hint:SetTextColor(Skin.RGB("muted"))
	end
	-- How far, under the button taking.
	local running = ns.Running()
	local under = running == "all" and foot.all or running == "gold" and foot.gold or nil
	foot.bar:SetShown(under ~= nil)
	if under then
		local done, all = ns.Progress()
		foot.bar:ClearAllPoints()
		foot.bar:SetPoint("TOPLEFT", under, "BOTTOMLEFT", 0, -3)
		foot.bar:SetPoint("TOPRIGHT", under, "BOTTOMRIGHT", 0, -3)
		foot.bar:Set(all > 0 and done / all or 0)
	end
	-- (nothing to take: the buttons wait)
	if not running and ns.Pieces("all") == 0 then foot.all:SetEnabled(false) end
	if not running and ns.Pieces("gold") == 0 then foot.gold:SetEnabled(false) end
end

function ns.BuildInbox(frame)
	page = frame
	-- The tiles: what waits, each one a filter.
	page.tiles = {}
	for _, key in ipairs(TILES) do
		local tile = Skin.StatBox(page, function() SetFilter(key) end)
		local tip = ({ gold = L.CHIP_GOLD_TIP, items = L.CHIP_ITEMS_TIP, cod = L.CHIP_COD_TIP })[key]
		Skin.Tooltip(tile.button, function()
			local lines = { tile.tileTitle or "" }
			if tip then
				lines[#lines + 1] = { tip, Skin.RGB("text") }
			elseif tile.leaving then
				lines[#lines + 1] = { L.CHIP_LEAVING_TIP:format(tile.leaving.who or "?"), Skin.RGB("text") }
			end
			lines[#lines + 1] = { L.TILE_HINT, Skin.RGB("muted") }
			return lines
		end, "ANCHOR_BOTTOM")
		tile.button.padTip = true
		page.tiles[key] = tile
	end
	-- The quick filters, in pills (a button each: a controller reaches them).
	page.pills = {}
	for _, key in ipairs(PILLS) do
		local pill = { key = key }
		pill.label = ({ all = function() return L.FILTER_ALL end, auction = function() return L.AUCTION_HOUSE end,
			players = function() return L.PLAYERS end, gold = function() return L.FILTER_GOLD end,
			cod = function() return L.FILTER_COD end })[key]
		pill.button = Skin.SmallButton(page, "", function() if key == "all" then SetFilter(nil) else SetFilter(key) end end, nil, 22)
		page.pills[#page.pills + 1] = pill
	end
	list = Skin.Table(page, {
		width = 420, rows = ROWS_MADE, rowHeight = math.floor(Skin.ROW.rich * 0.86 + 0.5), titles = false, icon = false, columns = {},
		onClick = function(entry) Clicked(entry) end,
		onDraw = DrawList,
	})
	list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -100)
	list.empty:SetText(L.INBOX_EMPTY)
	list.loading = Skin.Loading(list)
	list.loading:SetPoint("TOP", list, "TOP", 0, -50)
	for _, row in ipairs(list.rows) do Dress(row) end
	-- The letter read, on the right.
	page.letter = CreateFrame("Frame", nil, page)
	ns.BuildLetter(page.letter)
	-- The foot: the shortcuts said, the gold alone, everything (the only "Take all" of the view).
	local foot = CreateFrame("Frame", nil, page)
	foot:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
	foot:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	foot:SetHeight(FOOT)
	page.foot = foot
	local rule = Skin.Rule(foot)
	rule:SetPoint("TOPLEFT")
	rule:SetPoint("TOPRIGHT")
	foot.all = Skin.Button(foot, L.MAIL_TAKE_ALL, function() ns.StartTaking("all") end, "main", 130)
	foot.all:SetPoint("BOTTOMRIGHT", foot, "BOTTOMRIGHT", 0, 4)
	Skin.Tooltip(foot.all, L.MAIL_TAKE_ALL_DESC, "ANCHOR_TOP")
	foot.gold = Skin.Button(foot, L.GOLD_ONLY, function() ns.StartTaking("gold") end, nil, 120)
	foot.gold:SetHeight(foot.all:GetHeight())
	foot.gold:SetPoint("RIGHT", foot.all, "LEFT", -8, 0)
	Skin.Tooltip(foot.gold, L.MAIL_TAKE_GOLD_DESC, "ANCHOR_TOP")
	foot.goOn = Skin.Button(foot, L.GO_ON, function() ns.GoOn() end, "main")
	foot.goOn:SetPoint("RIGHT", foot.gold, "LEFT", -8, 0)
	Skin.Tooltip(foot.goOn, L.GO_ON_DESC, "ANCHOR_TOP")
	foot.goOn:Hide()
	foot.bar = Skin.ProgressLine(foot, 3)
	foot.bar:Hide()
	foot.hint = Skin.Text(foot, "GameTooltipTextSmall", "muted")
	foot.hint:SetJustifyH("LEFT")
	-- Its size: the tiles across the top, the list (under its pills) as tall as what is left above the foot, the
	-- letter beside it.
	function page:Fit()
		local window = ns.Window()
		local margin = window.margin or 20
		local width = (window:GetWidth() or 0) - margin * 2
		local height = (window:GetHeight() or 0) - margin * 2 - (window.ruleOffset or 76) - 12
		local tileHeight = page.tileHeight or 64
		local tileWidth = math.floor((width - 3 * TILE_GAP) / 4)
		for position, key in ipairs(TILES) do
			local tile = page.tiles[key]
			tile:SetSize(tileWidth, tileHeight)
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", page, "TOPLEFT", (position - 1) * (tileWidth + TILE_GAP), 0)
		end
		local top = tileHeight + TILE_GAP
		local body = height - top - FOOT - 8
		local listWidth = math.floor(width * LIST_SHARE)
		page.listWidth = listWidth
		local pills = PlacePills()
		page.pillsHeight = pills
		list:ClearAllPoints()
		list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(top + pills + 8))
		list:SetWidth(listWidth)
		list.empty:SetWidth(listWidth - 40)
		list:Fit(body - pills - 8)
		page.letter:ClearAllPoints()
		page.letter:SetPoint("TOPLEFT", page, "TOPLEFT", listWidth + GAP, -top)
		page.letter:SetSize(width - listWidth - GAP, body)
		page.letter:Fit()
	end
end

function ns.DrawInbox()
	if not page then return end
	ns.ResolveChosen()
	letters = ns.InboxLetters()
	entries = Entries(letters)
	-- The tiles and the pills first (their words decide their heights), the page laid again when those changed.
	local held = ns.Holdings(letters)
	local counts = { all = #letters, auction = 0, players = 0, gold = 0, cod = 0 }
	for _, letter in ipairs(letters) do
		if letter.group == "auction" then counts.auction = counts.auction + 1 elseif letter.group == "players" then counts.players = counts.players + 1 end
		if letter.money > 0 then counts.gold = counts.gold + 1 end
		if letter.cod > 0 then counts.cod = counts.cod + 1 end
	end
	local tileHeight = DrawTiles(held, ns.FreeSlots(), ns.inboxRead == false and #letters == 0)
	DrawPills(counts)
	if tileHeight ~= page.tileHeight or PlacePills() ~= page.pillsHeight then
		page.tileHeight = tileHeight
		page:Fit()
	end
	DrawList()
	DrawFoot()
	ns.DrawLetter(letters[ns.ChosenIndex() or 0])
end
