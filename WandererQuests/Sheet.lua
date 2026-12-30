local _, ns = ...
local L = ns.L

-- A quest's sheet, beside the window (a quest clicked). On top, its facts: a
-- chip of where you stand, its levels, its step in its chain as dots, what
-- comes before it, a "Ready?" line (your level, the quests before, what you
-- carry), and one main action that follows where you stand (to the giver, to
-- the objective, to hand it in). Then what it asks, in its own words, the
-- items with how many you carry and who drops them, the creatures and objects;
-- its rewards; who gives it and who takes it back; what comes after; its
-- story. A line with a place is followed by a click (Shift+click: a map link
-- in the chat's box, never sent; Ctrl+click: a step of the Maps module's route);
-- its small actions show under the mouse. Below, quietly: everything to
-- Wanderer's reminders, every item to the Auction module's shopping list. Read
-- ahead: a quest still far off is prepared as well as one in your log.

local W = Wanderer
local U = W.Util
local ItemClick = ns.ItemClick

local WIDTH, MIN_WIDTH, MAX_WIDTH = 420, 340, 720 -- (the sheet's width: yours to drag; its height is its window's)
local GAP = 4 -- from the window
local ICON = 16
local DROPPERS = 3 -- creatures named under an item; the others in its "..."
local DOT, DOT_GAP, DOTS_MOST = 6, 4, 12
local SELLERS = 2 -- the merchants, then the objects, named under an item; the others in its "..."
local ACTION, ACTION_GAP = 22, 4 -- the room kept at a line's right for each of its actions under the mouse

local sheet, scroll, content, owner, voice
local wide = WIDTH -- the words' width
local shown -- the quest shown
local texts, rows, rules = {}, {}, {} -- made once, used again at each drawing
local used = { texts = 0, rows = 0, rules = 0 }
local pending = {} -- the items shown without a name yet (not refused): drawn again when one comes
local UNTAKEN = { available = true, locked = true, level = true, shut = true } -- (not taken yet: its story may wait)
local unfolded = {} -- the stories opened anyway, this session
local hooked = {} -- the windows the sheet follows

local C = W.Skin.COLORS -- (Wanderer's colors, by role)
local READY_YES = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local READY_NO = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t"

-- The Auction module's list, only while Auction is on (off: nothing it would take is offered). evenOff: the
-- addon itself, to have it say it is off.
local function Shopping(evenOff)
	local auction = evenOff and _G.WandererAuction or U.Sister("WandererAuction")
	return auction and auction.AddToShopping and auction or nil
end

-- A place of the data for the reminders: { map, x, y (0 to 1), zone }.
local function TodoPlace(who)
	local map = who and who.zone and who.x and ns.MapOf(who.zone)
	if not map then return nil end
	return { map = map, x = who.x / 100, y = who.y / 100, zone = ns.AreaName(who.zone) }
end

local function Said(added, why)
	if added then
		W.Print(L.ADDED_TODO)
	elseif why == "full" then
		W.Print(L.FULL_TODO)
	else
		W.Print(L.KNOWN_TODO)
	end
end

-- What it asks, to the reminders: an item (how many, you will see how many you carry), a creature or an
-- object; nothing asked: the quest itself, where to go.
local function AddAsk(quest, ask)
	local name = ask.name or (ask.kind == "Item" and (ns.ItemLabel(ask.id))) or ("#" .. ask.id)
	if ask.kind == "Item" then
		return W.AddTodo(L.TODO_LINE:format(name, ns.QuestName(quest)),
			{ key = "wquests:" .. quest.id .. ":i:" .. ask.id, item = ask.id, count = ask.count })
	end
	local text = L.TODO_LINE:format(ask.count > 1 and L.COUNT:format(name, ask.count) or name, ns.QuestName(quest))
	return W.AddTodo(text, { key = "wquests:" .. quest.id .. ":k:" .. ask.id, place = TodoPlace(ask) })
end

local function AddQuest(quest)
	local status = ns.Status(quest)
	local who = status == "active" and ns.Ender(quest) or ns.Giver(quest)
	return W.AddTodo(L.QUEST_NAMED:format(ns.QuestName(quest)), { key = "wquests:" .. quest.id, place = TodoPlace(who) })
end

-- Why a step of the route goes there: { kind, quest, label } (the Maps module says it on the step).
local function Why(quest, kind) return { kind = kind, quest = quest.id, label = ns.QuestName(quest) } end

local function Where(who)
	if who.zone and who.x then return L.WHERE:format(ns.AreaName(who.zone) or "?", who.x, who.y) end
	return who.zone and ns.AreaName(who.zone) or nil
end

-- The actions on a place: follow it, a step of the route, a map link in the chat (each said when it cannot).
local Follow, ToRoute, LinkInChat = ns.Follow, ns.SayToRoute, ns.SayLinkInChat

-- Drawing ----------------------------------------------------------------------------------------
-- Nothing is ever cut: each text as wide as the sheet, on as many lines as it needs.

local y -- where the next line goes, from the top of the content
local function Muted(text) return W.Skin.Colorize(text, "muted") end

local function Text(template, color, gap)
	used.texts = used.texts + 1
	local text = texts[used.texts]
	if not text then
		text = W.Skin.CreateText(content, template)
		text:SetJustifyH("LEFT")
		text:SetWordWrap(true)
		texts[used.texts] = text
	end
	text:SetFontObject(W.Skin.FontFor(template))
	text:SetTextColor(color[1], color[2], color[3])
	text:ClearAllPoints()
	y = y + (gap or 0)
	text:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
	text:SetWidth(wide)
	text:Show()
	return text
end

local function Line(template, color, words, gap)
	local text = Text(template, color, gap)
	text:SetText(words or "")
	y = y + U.Measure(text, "GetStringHeight", 14) + 2
	return text
end

-- A section: its name in small capitals over a thin golden rule.
-- (the game look: its gold section titles, written as they are, over the game's own divider)
local function Section(label)
	local game = W.Skin.GameWindows()
	if game then
		Line("GameFontNormal", C.label, label, 16)
	else
		Line("GameTooltipTextSmall", C.label, U.Upper(label), 16)
	end
	used.rules = used.rules + 1
	local rule = rules[used.rules]
	if not rule then
		rule = W.Skin.Rule(content)
		if game then W.Skin.GameAtlas(rule, "Options_HorizontalDivider") end
		rules[used.rules] = rule
	end
	rule:ClearAllPoints()
	rule:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + 1))
	rule:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	rule:Show()
	y = y + 7
end

-- A line's card ("..." or its right click): what it can go to (reminders, the shopping list, the chat), the
-- other droppers. data.menu: card rows { text, glyph, hint, onClick }.
local function RowMenu(row, atCursor)
	local data = row.data
	if not (data and data.menu and data.menu[1]) then return end
	W.Skin.ActionCard(row.more, { title = data.title or "", rows = data.menu, atCursor = atCursor })
end

-- A small action at a line's right, under the mouse: the kit's glyph button, its one sentence.
local function Action(row, glyph, tip, run)
	local button = W.Skin.GlyphButton(row, glyph, 11, tip, function()
		if row.data and row.data.who then run(row.data.who, row.data.info) end
	end)
	button:HookScript("OnLeave", function() row:Hover() end)
	button:SetFrameLevel(row:GetFrameLevel() + 2)
	button:Hide()
	return button
end

-- What a line can do now, each action at its place from the right (so none leaves a hole); how many.
local ACTIONS = { "more", "route", "go", "beast" }
local function PlaceActions(row)
	local data = row.data
	local placed = data and data.who and data.who.x ~= nil
	local can = { more = data and data.menu and data.menu[1] ~= nil, route = placed and ns.Maps() ~= nil, go = placed,
		beast = data and data.who and ns.Bestiary(data.who) ~= nil }
	local count = 0
	for _, key in ipairs(ACTIONS) do
		if can[key] then
			row[key]:ClearAllPoints()
			row[key]:SetPoint("RIGHT", row, "TOPRIGHT", -2 - count * ACTION, -10)
			count = count + 1
		end
	end
	return can, count
end

-- A line: an icon (an item's) and its words on the whole width; with a place, followed by a click, its small
-- actions under the mouse (follow, to the route, "..."). data: { who, info, title, menu, open, tip }.
local function Row()
	used.rows = used.rows + 1
	local row = rows[used.rows]
	if not row then
		row = CreateFrame("Button", nil, content)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(ICON, ICON)
		row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.text = W.Skin.CreateText(row, "GameTooltipText", C.text[1], C.text[2], C.text[3])
		row.text:SetJustifyH("LEFT")
		row.text:SetWordWrap(true)
		row.hover = row:CreateTexture(nil, "BACKGROUND")
		row.hover:SetPoint("TOPLEFT", row, "TOPLEFT", -4, 2)
		row.hover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 4, -2)
		W.Skin.HoverTint(row.hover)
		row.hover:Hide()
		row.more = W.Skin.RowMore(row, RowMenu)
		row.route = Action(row, "plus", function() return U.UsingPad() and L.ACTION_ROUTE_MENU or L.ACTION_ROUTE end, ToRoute)
		row.go = Action(row, "chevron", L.ACTION_FOLLOW, Follow)
		-- (a creature the Bestiary module knows: its card beside the sheet)
		row.beast = Action(row, "grid", L.ACTION_BESTIARY, function(who)
			local bestiary = ns.Bestiary(who)
			if bestiary then bestiary.Show(who.id, sheet) end
		end)
		function row:Hover()
			local over = U.Hovered(self) or self.go:IsMouseOver() or self.route:IsMouseOver() or self.more:IsMouseOver()
				or self.beast:IsMouseOver()
			local data = self.data
			local active = over and data ~= nil and (data.who ~= nil or data.open ~= nil or data.menu ~= nil)
			self.hover:SetShown(active and true or false)
			local can = PlaceActions(self)
			for _, key in ipairs(ACTIONS) do self[key]:SetShown(active and can[key] or false) end
		end
		row:HookScript("OnEnter", function(self)
			self:Hover()
			local data = self.data
			if self.item or not (data and data.tip) then return end
			local lines = { data.tip[1] }
			for index = 2, #data.tip do lines[index] = ns.TipLine(data.tip[index], "text") end
			ns.ShowTip(self, lines, sheet.onLeft and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
		end)
		row:HookScript("OnLeave", function(self)
			self:Hover()
			if not self.item then W.Skin.HideTip(self) end
		end)
		row.more:HookScript("OnLeave", function() row:Hover() end)
		W.Skin.ItemTooltip(row, function(self) return self.item end)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp") row.padRightWord = "MORE"
		row:SetScript("OnClick", function(self, button)
			-- (an item's line: a modified click the game's way first)
			if button ~= "RightButton" and self.item and ItemClick(self.item) then return end
			local data = self.data
			if not data then return end
			if button == "RightButton" then return RowMenu(self, true) end
			local who = data.who and data.who.x and data.who or nil
			-- (with the Maps module: the map link and the route; without it, a click is a click whatever is held)
			if ns.Maps() and IsShiftKeyDown() then
				if who then LinkInChat(who) end
				return
			end
			if ns.Maps() and IsControlKeyDown() then
				if who then ToRoute(who, data.info) end
				return
			end
			if data.open then
				W.Skin.Play("click")
				return ns.ShowSheet(data.open, owner)
			end
			-- (an item asked: where it comes from, the way to the nearest)
			if data.sourcesOf and ns.SourceCard(data.sourcesOf, self) then return end
			if who then
				W.Skin.Play("click")
				Follow(who, data.info)
			end
		end)
		rows[used.rows] = row
	end
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
	row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	row.item, row.data, row.questsSources = nil, nil, nil
	row.icon:Hide()
	row.text:SetFontObject(W.Skin.FontFor("GameTooltipText"))
	row.text:SetTextColor(C.text[1], C.text[2], C.text[3])
	if row.story then row.story:Hide() end
	row:Hover()
	row:Show()
	return row
end

-- A line's words, as tall as they need; room kept at its right for the actions it can show.
local function Finish(row, indent)
	local left = (row.icon:IsShown() and ICON + 6 or 0) + (indent or 0)
	local can, count = PlaceActions(row)
	row.text:ClearAllPoints()
	row.text:SetPoint("TOPLEFT", row, "TOPLEFT", left, -2)
	row.text:SetWidth(wide - left - (count > 0 and count * ACTION + ACTION_GAP or 0))
	-- (the controller's top button only on a line whose "..." holds something)
	row.padRight = can.more or nil
	local height = math.max(ICON + 2, U.Measure(row.text, "GetStringHeight", 14) + 4)
	row:SetHeight(height)
	y = y + height + 6
end

-- The hover words of a place line: what it is, where, then how its clicks work.
local function PlaceTip(title, who)
	local tip = { title }
	local where = who and Where(who)
	if where then tip[#tip + 1] = where end
	if who and who.x then
		-- (a controller has no Shift or Ctrl: its own words)
		if U.UsingPad() then
			tip[#tip + 1] = ns.Maps() and L.ROW_TIP_PAD or L.ROW_TIP_PLAIN_PAD
		else
			tip[#tip + 1] = ns.Maps() and L.ROW_TIP or L.ROW_TIP_PLAIN
		end
	end
	return tip
end

-- A place line's menu: what it adds (reminders, the shopping list), with the Maps module the route and a map link in
-- the chat.
local function PlaceMenu(who, extra, info)
	local menu = {}
	for _, entry in ipairs(extra or {}) do menu[#menu + 1] = entry end
	local maps = ns.Maps()
	if who and who.x and maps then
		menu[#menu + 1] = { text = L.ACTION_ROUTE_MENU, glyph = "plus", onClick = function() ToRoute(who, info) end }
	end
	-- (a link in the chat; with a controller, who hears it is asked)
	if who and who.x and maps and maps.ChatLink then
		menu[#menu + 1] = { text = L.ACTION_LINK, glyph = "chevron", onClick = function() LinkInChat(who) end }
	end
	return menu
end

-- Someone (an NPC, an object, an item): who, where under it; followed by a click.
local function Someone(label, who, info)
	if not who then return end
	local row = Row()
	-- (an item that starts it, its name not come yet: drawn again when it comes)
	if who.kind == "Item" and not U.ItemName(who.id) and not ns.ItemRefused(who.id) then
		pending[who.id] = true
		ns.AskItem(who.id)
	end
	local where = Where(who)
	local words = label:format(who.name or "?")
	row.text:SetText(words .. (where and ("\n" .. Muted(where)) or ""))
	if who.x then row.data = { who = who, info = info, title = who.name, tip = PlaceTip(words, who), menu = PlaceMenu(who, nil, info) } end
	Finish(row)
end

-- The facts ------------------------------------------------------------------------------------------

-- The chip of where you stand (made once, placed at the top).
local function Chip(quest, status)
	if not sheet.chip then sheet.chip = W.Skin.Chip(content) end
	local words, tone = ns.StatusChip(quest, status)
	if not words then words, tone = ns.StatusText(quest, status), "grey" end
	sheet.chip:Set(words, tone)
	sheet.chip:ClearAllPoints()
	sheet.chip:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
	return sheet.chip
end

-- Its step in its chain as dots (gold: done and this one; muted: to come), its words after them.
local function Dots(step, steps)
	sheet.dots = sheet.dots or {}
	local count = steps <= DOTS_MOST and steps or 0
	for index = 1, count do
		local dot = sheet.dots[index] or W.Skin.Glyph(content, "dot", DOT)
		sheet.dots[index] = dot
		local c = index <= step and C.gold or C.muted
		dot:SetVertexColor(c[1], c[2], c[3])
		dot:ClearAllPoints()
		dot:SetPoint("LEFT", content, "TOPLEFT", (index - 1) * (DOT + DOT_GAP), -(y + 8))
		dot:Show()
	end
	for index = count + 1, #sheet.dots do sheet.dots[index]:Hide() end
	local text = Text("GameTooltipTextSmall", C.label)
	local left = count > 0 and count * (DOT + DOT_GAP) + 6 or 0
	text:ClearAllPoints()
	text:SetPoint("LEFT", content, "TOPLEFT", left, -(y + 8))
	text:SetWidth(wide - left)
	text:SetText(L.CHAIN_STEP:format(step, steps))
	y = y + 18
end

-- "Ready?": your level, the quests before it; in your log, what you carry of the items it asks.
local function Ready(quest, status, asks)
	local parts = {}
	local function Add(ok, words) parts[#parts + 1] = (ok and READY_YES or READY_NO) .. " " .. words end
	if status == "available" or status == "level" or status == "locked" or status == "shut" then
		Add((quest.requiredLevel or 0) <= ns.YourLevel(), L.READY_LEVEL:format(quest.requiredLevel or 1))
		local holds = ns.Missing(quest)
		if holds[1] then
			Add(false, holds[1])
		elseif quest.before[1] then
			local first = ns.Quest(quest.before[1])
			if first then Add(true, ns.QuestName(first)) end
		end
	elseif status == "active" then
		for _, ask in ipairs(asks) do
			if ask.kind == "Item" and #parts < 3 then
				local have = U.ItemCount(ask.id) or 0
				Add(have >= ask.count, ("%d\194\160/\194\160%d %s"):format(math.min(have, ask.count), ask.count, ask.name or "..."))
			end
		end
	end
	if not parts[1] then return end
	if not parts[2] then return Line("GameTooltipTextSmall", C.soft, Muted(L.READY) .. "   " .. parts[1], 6) end
	Line("GameTooltipTextSmall", C.soft, Muted(L.READY), 6)
	for _, part in ipairs(parts) do Line("GameTooltipTextSmall", C.soft, part) end
end

-- The one thing to do now: to the giver (to take), to the objective (in your log), to hand it in (ready);
-- nothing for a quest behind you. Its words, who, why, its sentence.
function ns.MainAction(quest, status, asks)
	if status == "available" then
		local giver = ns.Giver(quest)
		if giver and giver.x then return L.GO_GIVER, giver, Why(quest, "take"), L.GO_GIVER_DESC end
	elseif status == "active" then
		if ns.Ready(quest) then
			local ender = ns.Ender(quest)
			if ender and ender.x then return L.GO_HANDIN, ender, Why(quest, "handin"), L.GO_HANDIN_DESC end
			return nil
		end
		for _, ask in ipairs(asks) do
			if ask.kind ~= "Item" and ask.x then return L.GO_OBJECTIVE, ask, Why(quest, "objective"), L.GO_OBJECTIVE_DESC end
		end
		for _, ask in ipairs(asks) do
			if ask.kind == "Item" then
				local first = ns.DropSources(ask.id)[1]
				if first and first.x then return L.GO_OBJECTIVE, first, Why(quest, "objective"), L.GO_OBJECTIVE_DESC end
			end
		end
	end
	return nil
end

local function Facts(quest, status, asks)
	-- Where you stand (a chip), its levels.
	local chip = Chip(quest, status)
	local levels = Text("GameTooltipTextSmall", C.soft)
	levels:ClearAllPoints()
	levels:SetPoint("LEFT", chip, "RIGHT", 10, 0)
	levels:SetWidth(wide - chip:GetWidth() - 10)
	if quest.seen then
		levels:SetText(quest.questLevel and L.LEVEL:format(quest.questLevel) or "")
	else
		levels:SetText(L.FACTS_LEVELS:format(quest.questLevel or 0, quest.requiredLevel or 0))
	end
	y = y + 22
	if quest.seen then Line("GameTooltipTextSmall", C.soft, L.SEEN_AT:format(quest.seen.name or "?"), 2) end
	-- Its step in its chain.
	local step, steps = ns.ChainStep(quest)
	if step then Dots(step, steps) end
	-- The quests before it: a click opens the first one's sheet.
	local before, first = {}, nil
	for _, id in ipairs(quest.before) do
		local other = ns.Quest(id)
		if ns.ForYou(other) then
			before[#before + 1] = ns.QuestName(other)
			first = first or other
		end
	end
	if first then
		y = y + 2
		local row = Row()
		row.text:SetFontObject(W.Skin.FontFor("GameTooltipTextSmall"))
		row.text:SetTextColor(C.soft[1], C.soft[2], C.soft[3])
		row.text:SetText(L.AFTER:format(table.concat(before, quest.any and " / " or ", ")))
		row.data = { open = first, tip = { ns.QuestName(first), L.OPEN_SHEET_TIP } }
		Finish(row)
		y = y - 4
	end
	Ready(quest, status, asks)
	-- The main action.
	local words, who, info, tip = ns.MainAction(quest, status, asks)
	sheet.main.who, sheet.main.info, sheet.main.tip = who, info, tip
	sheet.main:SetShown(words ~= nil)
	if words then
		sheet.main:SetText(words)
		sheet.main:ClearAllPoints()
		sheet.main:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + 8))
		sheet.main:SetPoint("RIGHT", content, "RIGHT", 0, 0)
		y = y + 8 + W.Skin.BUTTON.main + 4
	end
end

-- A line under an item: who has it, where; followed by a click.
local function SourceRow(quest, who, words)
	local line = Row()
	line.text:SetFontObject(W.Skin.FontFor("GameTooltipTextSmall"))
	line.text:SetTextColor(C.soft[1], C.soft[2], C.soft[3])
	local where = Where(who)
	line.text:SetText(words:format(who.name) .. (where and ("  " .. Muted(where)) or ""))
	if who.x then
		local info = Why(quest, "objective")
		line.data = { who = who, info = info, title = who.name, tip = PlaceTip(who.name, who), menu = PlaceMenu(who, nil, info) }
	end
	Finish(line, ICON + 6)
	y = y - 4
end

-- An item asked: its square, how many you carry; under it, the nearest creatures that drop it, the merchants that sell
-- it, the objects that hold it (each followed by a click), the others in its "...". behind: the quest is done, nothing
-- to gather for it any more.
local function ItemAsk(quest, ask, menu, behind)
	local row = Row()
	row.item = ask.id
	row.icon:SetTexture(U.ItemIcon(ask.id))
	row.icon:Show()
	if not ask.name then
		ns.AskItem(ask.id)
		if not ns.ItemRefused(ask.id) then pending[ask.id] = true end
	end
	local name = ask.name or "..."
	if behind then
		row.text:SetText(ask.count > 1 and L.COUNT:format(name, ask.count) or name)
	else
		row.text:SetText(name .. "   " .. U.HaveNeed(U.ItemCount(ask.id), ask.count))
	end
	local auction = not behind and Shopping()
	if auction then
		menu[#menu + 1] = { text = L.TO_SHOPPING, glyph = "plus",
			onClick = function() auction.AddToShopping(ask.id, ask.count, ns.QuestName(quest)) end }
	end
	local lists = { { L.DROPPED_BY, ns.DropSources(ask.id), DROPPERS, L.DROPPED_ALSO }, { L.SOLD_BY, ns.SoldSources(ask.id), SELLERS },
		{ L.HELD_IN, ns.HeldSources(ask.id), SELLERS } }
	local total, beyond = 0, 0
	for _, list in ipairs(lists) do
		local sources, most = list[2], list[3]
		total = total + #sources
		for index = most + 1, #sources do
			local who = sources[index]
			beyond = beyond + 1
			if who.x then
				menu[#menu + 1] = { text = L.DROPPER_GO:format(who.name, ns.AreaName(who.zone) or "?"), glyph = "chevron",
					onClick = function() Follow(who, Why(quest, "objective")) end }
			end
		end
	end
	row.data = { title = ask.name, menu = menu, sourcesOf = ask.id }
	row.questsSources = true
	Finish(row)
	for _, list in ipairs(lists) do
		for index = 1, math.min(list[3], #list[2]) do
			SourceRow(quest, list[2][index], index > 1 and list[4] or list[1])
		end
	end
	if beyond > 0 then
		local more = Text("GameTooltipTextSmall", C.muted)
		more:ClearAllPoints()
		more:SetPoint("TOPLEFT", content, "TOPLEFT", ICON + 6, -y)
		more:SetWidth(wide - ICON - 6)
		more:SetText(L.DROPPED_MORE:format(beyond))
		y = y + U.Measure(more, "GetStringHeight", 14) + 2
	end
	if total > 0 then y = y + 6 end
end

-- What it asks: items (how many you carry, who drops them), creatures or objects (where).
local function Asks(quest, asks, behind)
	Section(L.ASKS)
	for _, ask in ipairs(asks) do
		local menu = {}
		if not behind then menu[#menu + 1] = { text = L.ADD_TODO, glyph = "bell", onClick = function() Said(AddAsk(quest, ask)) end } end
		if ask.kind == "Item" then
			ItemAsk(quest, ask, menu, behind)
		else
			local row = Row()
			local where = ask.zone and Where(ask)
			local words = L.COUNT:format(ask.name or "?", ask.count)
			row.text:SetText(words .. (where and ("\n" .. Muted(where)) or ""))
			local who = ask.x and ask or nil
			row.data = { who = who, info = Why(quest, "objective"), title = ask.name, tip = PlaceTip(words, ask), menu = PlaceMenu(who, menu, Why(quest, "objective")) }
			Finish(row)
		end
	end
end

local function Rewards(quest, status)
	-- What it gives: one item of a choice, items given, money. Each item says what it is worth to you
	-- (Wanderer's comparison with what you wear, for your branch), or that your class cannot wear it.
	-- (a quest of your log: its rewards read from the game first)
	if status == "active" then ns.LearnLog(quest.id) end
	local rewards = ns.Rewards(quest)
	if not (rewards.choice[1] or rewards.given[1] or rewards.money > 0) then return end
	Section(L.REWARDS)
	if not rewards.seen then Line("GameTooltipTextSmall", C.muted, L.REWARDS_BASE) end
	local function Reward(item)
		local row = Row()
		row.item = item.id
		row.icon:SetTexture(item.icon)
		row.icon:Show()
		if not item.name and not ns.ItemRefused(item.id) then pending[item.id] = true end
		local name = item.name or "..."
		if item.count > 1 then name = L.COUNT:format(name, item.count) end
		local words = U.Colorize(name, U.QualityColor(item.quality or 1))
		local worth = item.link and W.UpgradeLines(item.link)[1]
		if worth then
			words = words .. "\n" .. U.ColorCode(worth[2], worth[3], worth[4]) .. worth[1] .. "|r"
		elseif item.link and W.CanWear(item.link) == false then
			words = Muted(name .. "\n" .. L.NOT_FOR_YOU)
		end
		row.text:SetText(words)
		Finish(row)
	end
	if rewards.choice[1] then
		Line("GameTooltipTextSmall", C.soft, rewards.choice[2] and L.REWARD_CHOICE or L.REWARD_GIVEN, 2)
		y = y + 4
		for _, item in ipairs(rewards.choice) do Reward(item) end
	end
	if rewards.given[1] then
		Line("GameTooltipTextSmall", C.soft, rewards.choice[1] and L.REWARD_ALSO or L.REWARD_GIVEN, 4)
		y = y + 4
		for _, item in ipairs(rewards.given) do Reward(item) end
	end
	if rewards.money > 0 then Line("GameTooltipText", C.text, L.REWARD_MONEY:format(U.Coins(rewards.money)), 4) end
end

-- What comes after it: each quest it opens (a click: its sheet), where you stand with it, what still holds it
-- back, who gives it (its actions under the mouse).
local function After(quest)
	local after = ns.Next(quest)
	if not after[1] then return end
	Section(L.NEXT)
	for _, other in ipairs(after) do
		local row = Row()
		local words = ns.QuestName(other) .. "\n" .. Muted(ns.StatusText(other, ns.Status(other)))
		local holds = ns.Missing(other)
		if holds[1] then words = words .. "\n" .. Muted(L.STILL_NEEDS:format(table.concat(holds, other.any and " / " or ", "))) end
		local from = ns.Giver(other)
		if from and from.name then words = words .. "\n" .. Muted(L["GIVER_" .. from.kind:upper()]:format(from.name)) end
		row.text:SetText(words)
		local who = from and from.x and from or nil
		row.data = { open = other, who = who, info = Why(other, "take"), title = ns.QuestName(other),
			tip = { ns.QuestName(other), L.OPEN_SHEET_TIP }, menu = PlaceMenu(who, nil, Why(other, "take")) }
		Finish(row)
	end
end

local function Draw()
	if not (sheet and shown) then return end
	local quest = shown
	used.texts, used.rows, used.rules, y = 0, 0, 0, 0
	local status = ns.Status(quest)
	sheet.title:SetText(ns.QuestName(quest) .. ns.ForeverMark(quest.id, 16))
	local asks = ns.Asks(quest)
	wipe(pending)
	Facts(quest, status, asks)
	local objective, story = ns.Texts(quest)
	-- (Spoken's speaker stands on the rule of the first words the sheet says, unless the story is kept folded)
	local voiceRule
	local settings = ns.Settings()
	local folded = story and settings and settings.foldStory and UNTAKEN[status] and not unfolded[quest.id]
	if objective then
		Section(L.OBJECTIVE)
		voiceRule = not folded and rules[used.rules] or nil
		Line("GameTooltipText", C.text, objective)
	end
	-- (done for good: nothing to gather or to remember for it; "passed" is only worked out, "closed" may have its twin
	-- in the log)
	local behind = status == "done"
	if asks[1] then Asks(quest, asks, behind) end
	Rewards(quest, status)
	-- Who gives it, who takes it back.
	local giver, ender = ns.Giver(quest), ns.Ender(quest)
	if giver or ender then
		Section(L.PEOPLE)
		if giver then Someone(L["GIVER_" .. giver.kind:upper()], giver, Why(quest, "take")) end
		if ender then Someone(L.ENDER, ender, Why(quest, "handin")) end
	end
	After(quest)
	if story then
		Section(L.STORY)
		voiceRule = voiceRule or (not folded and rules[used.rules]) or nil
		-- (an option: the story of a quest not taken yet kept for its giver, unless asked)
		if folded then
			local row = Row()
			row.text:SetText(Muted(L.STORY_LATER))
			Finish(row)
			row.story = row.story or W.Skin.SmallButton(row, L.STORY_READ, function()
				-- (the quest shown now: this button stays with its row, from one quest to the next)
				if shown then unfolded[shown.id] = true end
				Draw()
			end)
			row.story:ClearAllPoints()
			row.story:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -6)
			row.story:Show()
			row:SetHeight(row:GetHeight() + 28)
			y = y + 28
		else
			Line("GameTooltipText", C.soft, story)
		end
	end
	if not (objective or story) then Line("GameTooltipTextSmall", C.soft, quest.seen and L.SEEN_NOTE or L.NO_TEXT, 12) end
	-- Spoken's speaker: hidden unless Spoken has a voice for this quest
	voice:ClearAllPoints()
	voice:SetPoint("BOTTOMRIGHT", voiceRule or content, "TOPRIGHT", 0, 1)
	if not (voiceRule and voice:Refresh()) then voice:Hide() end
	for index = used.texts + 1, #texts do texts[index]:Hide() end
	for index = used.rows + 1, #rows do
		rows[index]:Hide()
		rows[index].data = nil
	end
	for index = used.rules + 1, #rules do rules[index]:Hide() end
	-- The quiet line under: everything to the reminders, every item to the shopping list (when they apply).
	local items = 0
	for _, ask in ipairs(asks) do if ask.kind == "Item" then items = items + 1 end end
	local todo, shopping = sheet.allTodo, sheet.allShopping
	todo:SetShown(not behind)
	shopping:SetShown(not behind and items > 0 and Shopping() ~= nil)
	local margin = W.Skin.Margin() + 8
	-- (the reminders alone, or both: side by side when the sheet is wide enough, else the reminders over the list)
	local foot = todo:IsShown() and todo:GetHeight() or 0
	todo:ClearAllPoints()
	todo:SetPoint("BOTTOMLEFT", sheet, "BOTTOMLEFT", margin, margin)
	if shopping:IsShown() then
		shopping:ClearAllPoints()
		if todo:GetWidth() + 8 + shopping:GetWidth() <= wide then
			shopping:SetPoint("LEFT", todo, "RIGHT", 8, 0)
		else
			shopping:SetPoint("BOTTOMLEFT", sheet, "BOTTOMLEFT", margin, margin)
			todo:SetPoint("BOTTOMLEFT", sheet, "BOTTOMLEFT", margin, margin + shopping:GetHeight() + 6)
			foot = foot + 6 + shopping:GetHeight()
		end
	end
	scroll:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -margin, margin + (foot > 0 and foot + 10 or 0))
	scroll:SetTotal(y + 8, scroll:GetHeight())
	sheet.asks = asks
	-- (a line under a still mouse: its actions back)
	W.Skin.RefreshHover(sheet)
end

-- The sheet's frame: beside the window, on the side the screen leaves room for (its right first). Room on
-- neither (a 1080p screen, the window in the middle): the window slides aside for this time only (its kept
-- place comes back next time), the sheet on its right. (the kind "sheet" of Wanderer's maker does it, the same
-- for every sheet of the family; the side is kept for the tips)
local function Place()
	-- (closed: its window goes where you put it, no room made for the sheet)
	if sheet and owner and sheet:IsShown() then sheet:Place(owner) end
end

-- Its words laid for a width: the content takes it, the texts wrap again (drawn again only when the width changed).
local function Lay(self, width)
	local before = wide
	wide = math.max(1, math.floor(width - self.margin * 2 + 0.5))
	if wide ~= before and sheet and sheet:IsShown() then Draw() end
end

-- Its pieces, made once (the maker has made the frame and the heading).
local function Build(frame)
	sheet = frame
	local margin = frame.margin
	sheet.title:SetPoint("RIGHT", sheet, "RIGHT", -margin - 18, 0)
	sheet.title:SetWordWrap(true)
	-- The quiet line under (placed as each quest needs it).
	sheet.allTodo = W.Skin.SmallButton(sheet, L.ALL_TODO, function()
		if not shown then return end
		local any, added, why = false, false, nil
		for _, ask in ipairs(sheet.asks or {}) do
			any = true
			local one, reason = AddAsk(shown, ask)
			added, why = one or added, why or reason
		end
		if not any then added, why = AddQuest(shown) end
		Said(added, why)
	end, L.ALL_TODO_DESC)
	sheet.allShopping = W.Skin.SmallButton(sheet, L.ALL_SHOPPING, function()
		local auction = Shopping(true)
		if not (auction and shown) then return end
		-- (each added quietly, one line for all; only those Auction really took counted)
		local count, first = 0, nil
		for _, ask in ipairs(sheet.asks or {}) do
			if ask.kind == "Item" then
				first = first or ask
				if auction.AddToShopping(ask.id, ask.count, ns.QuestName(shown), true) then count = count + 1 end
			end
		end
		if count > 0 then
			W.Print(L.SHOPPING_ADDED:format(count))
		elseif first and not Shopping() then
			-- (Auction turned off since the sheet was drawn: Auction says so, nothing taken, the button gone)
			auction.AddToShopping(first.id, first.count, ns.QuestName(shown))
			Draw()
		end
	end, L.ALL_SHOPPING_DESC)
	-- What it says, scrolled by the wheel. (the bar beside, in the margin: the words keep their width)
	scroll = W.Skin.Scroller(sheet)
	content = scroll.canvas
	-- (the game look: the title unseen, in the bar; the words just under the bar)
	if sheet.gameArt then
		scroll:SetPoint("TOPLEFT", sheet, "TOPLEFT", margin, -10)
	else
		scroll:SetPoint("TOPLEFT", sheet.title, "BOTTOMLEFT", 0, -10)
	end
	scroll:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -margin, margin + 30)
	-- Spoken reads the quest aloud.
	voice = W.Skin.SpokenButton(content, function() return shown and shown.id end, 16)
	sheet.voice = voice
	-- The main action (placed under the facts).
	sheet.main = W.Skin.Button(content, "", function(self)
		if self.who then Follow(self.who, self.info) end
	end, "main")
	sheet.main:SetHeight(W.Skin.BUTTON.main)
	W.Skin.Tooltip(sheet.main, function(self) return self.tip end)
	-- Items the game had not yet: drawn again when they come; what you carry, as it changes.
	local drawSoon = U.Debounce(0.2, function() if sheet:IsShown() then Draw() end end)
	sheet:SetScript("OnEvent", function(_, event, itemID, success)
		if event == "GET_ITEM_INFO_RECEIVED" then
			if not pending[itemID] then return end
			pending[itemID] = nil
			if success == false then return end
		end
		drawSoon()
	end)
	sheet:HookScript("OnShow", function(self)
		self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		self:RegisterEvent("BAG_UPDATE_DELAYED")
	end)
	sheet:HookScript("OnHide", function(self)
		self:UnregisterAllEvents()
		-- (a creature's card beside it goes with it)
		local bestiary = ns.Bestiary()
		if bestiary and bestiary.Hide then bestiary.Hide(self) end
		-- (the givers on the world map: none faded any more)
		ns.RefreshMapPins()
	end)
	sheet:Hide()
end

local function Create()
	W.Skin.Window({ name = "WandererQuestsSheet", kind = "sheet", parent = owner, kicker = L.SHEET, sounds = false, gap = GAP,
		key = "questsSheet", still = "height", width = WIDTH, height = 600, minWidth = MIN_WIDTH, maxWidth = MAX_WIDTH,
		onClose = function() ns.HideSheet() end,
		Build = Build, Layout = Lay, Refresh = Draw,
		-- (beside its window: the side told, the tips follow it)
		Place = function(self, window)
			self.super.Place(self, window)
			self.onLeft = self.side == "left"
		end })
end

-- A quest shown on the sheet, beside a window (on the side the screen leaves room for, again when it moves).
function ns.ShowSheet(quest, window)
	if not quest then return end
	owner = window
	if not sheet then Create() end
	-- (one sheet for every window that asks: Quests' own, the Maps module's atlas; it goes and comes with the one it is beside)
	if owner and sheet:GetParent() ~= owner then
		sheet:SetParent(owner)
		sheet:SetFrameLevel(owner:GetFrameLevel() + 10)
	end
	if owner and not hooked[owner] then
		hooked[owner] = true
		owner:HookScript("OnDragStop", Place)
		owner:HookScript("OnSizeChanged", Place)
	end
	local changed = shown ~= quest
	shown = quest
	if changed then scroll.offset = 0 end -- (from the top, once drawn)
	sheet:Open(owner)
	-- (the givers on the world map: the others step back)
	if changed then ns.RefreshMapPins() end
end

function ns.HideSheet()
	shown = nil
	if sheet then sheet:Hide() end
end

-- The window the sheet is beside now.
function ns.SheetOwner() return owner end
-- (its own frame, for a card placed beside it)
function ns.SheetFrame() return sheet end

function ns.SheetShown() return sheet and sheet:IsShown() and shown ~= nil or false end

-- The quest on the sheet now (nil: none shown).
function ns.SheetQuest() return ns.SheetShown() and shown or nil end

-- Where you stand changed: drawn again.
function ns.RefreshSheet()
	if ns.SheetShown() then Draw() end
end
