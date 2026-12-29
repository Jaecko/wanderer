local _, ns = ...
local L = ns.L

-- The other pages of the window.
-- Journal: "since your last visit" in a line at the top, then every entry kept by Wanderer, newest first, a kind
--   to narrow it; a click on an entry about a member opens that member.
-- The guild: who is there now, its next event of the calendar, the hours it plays; beside them its members counted, its ranks,
--   its information whole (a web address in it: copied in one click), the message of the day when it is cut above the pages.
-- Officers (only with a rank that does something): the players gone for a while, all their characters counted
--   together, how long ago the most recent was seen; and the field to invite a player into the guild.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local logPage, logList, kindBox
local guildPage, officersPage, idleList
local kindChosen = ""
local BADGED = Skin and Skin.ROW.normal + 4 or 38 -- a row with a chip, or words, under its name

-- Web addresses -------------------------------------------------------------------------------------------------------

-- The first web address of a text (the kit's U.FindAddresses), or nil.
function ns.Address(text) return U.FindAddresses(text)[1] end

function ns.CopyAddress(text)
	local address = ns.Address(text)
	if address then Skin.ShowCopy(L.COPY_LINK, address) return true end
	return false
end

-- Journal ----------------------------------------------------------------------------------------------------------------

local function When(t)
	local ago = math.max(0, (time and time() or 0) - (t or 0))
	return ago < 86400 * 2 and U.DayWord(t or 0) or U.AgoWords(ago)
end

local logEntries = {}
local PlaceLog
local function DrawLog()
	if not logList then return end
	wipe(logEntries)
	local log = ns.Log()
	for at = #log, 1, -1 do
		local entry = log[at]
		if kindChosen == "" or entry.kind == kindChosen then logEntries[#logEntries + 1] = entry end
	end
	local offset = logList:Clamp(#logEntries)
	for index, row in ipairs(logList.rows) do
		local entry = logEntries[offset + index]
		if entry then
			local kind = ns.KINDS[entry.kind] or ns.KINDS.motd
			row:Fill({ name = ns.Sentence(entry), color = Skin.COLORS.text, entry = entry,
				tip = entry.kind == "motd" and entry.text or nil },
				false, { when = Skin.Colorize(When(entry.t), "muted") }, L[kind.word], kind.tone)
		else
			row:Fill(nil)
		end
	end
	logList.empty:SetText(ns.Settings() and ns.Settings().log == false and L.LOG_OFF or L.LOG_EMPTY)
	-- (nothing yet while the roster or the game's log is on its way: the loading screen, never "empty" too soon)
	local waiting = logEntries[1] == nil and (ns.RosterWaiting() or (ns.GameLogWaiting and ns.GameLogWaiting()))
	logList.empty:SetShown(logEntries[1] == nil and not waiting)
	if waiting then logList.loading:Start(L.LOADING_LOG) else logList.loading:Stop() end
	-- Since your last visit.
	local since, at = ns.Since()
	local words
	if not at then
		words = L.SINCE_FIRST
	elseif not since[1] then
		words = L.SINCE_NOTHING:format(When(at))
	else
		local parts = {}
		for index = #since, math.max(1, #since - 5), -1 do parts[#parts + 1] = ns.Sentence(since[index]) end
		words = L.SINCE_SOME:format(When(at)) .. " " .. table.concat(parts, U.SEPARATOR)
		if #since > 6 then words = words .. "  " .. Skin.Colorize(L.AND_MORE:format(#since - 6), "muted") end
	end
	logPage.since.text:SetText(words)
	logPage.since:SetHeight(logPage.since.text:GetStringHeight() + 16)
	PlaceLog()
end

-- The list under what changed since your last visit: again as that grows, or as the page does (page:Fit).
local placedAt
function PlaceLog()
	local top = math.max(logPage.since:GetHeight() or 40, kindBox:GetHeight() or 30) + 12
	if top == placedAt then return end
	placedAt = top
	logList:ClearAllPoints()
	logList:SetPoint("TOPLEFT", logPage, "TOPLEFT", 0, -top)
	logList:Resize(logPage:GetWidth() or 600, (logPage:GetHeight() or 400) - top)
end

local function BuildLog(page)
	logPage = page
	page.since = Skin.Panel(page)
	page.since:EnableMouse(true)
	-- (cut short in a low window, the journal's rows first: whole under the mouse)
	Skin.Tooltip(page.since, function(self)
		local text = self.text
		return text.IsTruncated and text:IsTruncated() and { L.TAB_LOG, { text:GetText(), Skin.RGB("text") } } or nil
	end, "ANCHOR_BOTTOM")
	page.since.text = Skin.Text(page.since, "GameTooltipText", "text")
	page.since.text:SetJustifyH("LEFT")
	page.since.text:SetPoint("TOPLEFT", page.since, "TOPLEFT", 10, -8)
	page.since.text:SetPoint("RIGHT", page.since, "RIGHT", -10, 0)
	kindBox = Skin.Dropdown(page, function()
		local choices = { { id = "", label = L.KIND_ALL } }
		for _, kind in ipairs({ "join", "leave", "rank", "level", "motd" }) do choices[#choices + 1] = { id = kind, label = L[ns.KINDS[kind].word] } end
		return choices
	end, function() return kindChosen end, function(id)
		kindChosen = id
		logList.offset = 0
		DrawLog()
	end, L.KIND_ALL, 140, 200)
	kindBox:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
	page.since:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.since:SetPoint("RIGHT", kindBox, "LEFT", -10, 0)
	logList = Skin.Table(page, {
		width = 600, rows = 12, most = 40, icon = false, nameTitle = L.COL_EVENT, rowHeight = BADGED,
		columns = { { key = "when", title = L.COL_WHEN, width = 120 } },
		onClick = function(entry)
			local item = entry.entry
			if item.kind == "motd" then return ns.CopyAddress(item.text) end
			if item.who and ns.Member(item.who) then ns.Choose(ns.Member(item.who).full) end
		end,
		onDraw = DrawLog,
	})
	logList.loading = Skin.Loading(logList)
	logList.loading:SetPoint("TOP", logList, "TOP", 0, -50)
	function page:Fit()
		local low = (self:GetHeight() or 400) < 400
		page.since.text:SetMaxLines(low and 2 or 8)
		page.since.padTip = low
		placedAt = nil
		DrawLog()
	end
end

-- The guild ------------------------------------------------------------------------------------------------------------

-- The next events of the guild's calendar, { at, when (said), title } (as the game has them; the calendar asked once).
local askedCalendar = false
local function Events()
	local out = {}
	local calendar = rawget(_G, "C_Calendar")
	if not (calendar and calendar.GetNumGuildEvents) then return out end
	if not askedCalendar and calendar.OpenCalendar then
		askedCalendar = true
		pcall(calendar.OpenCalendar)
	end
	local count = tonumber(Clean(Safe(calendar.GetNumGuildEvents))) or 0
	for index = 1, math.min(count, 6) do
		local info = Safe(calendar.GetGuildEventInfo, index)
		if type(info) == "table" then
			local title, year, month, day = Clean(info.title), tonumber(Clean(info.year)), tonumber(Clean(info.month)), tonumber(Clean(info.monthDay))
			if title and month and day and time and date then
				local at = time({ year = year or tonumber(date("%Y")), month = month, day = day,
					hour = tonumber(Clean(info.hour)) or 0, min = tonumber(Clean(info.minute)) or 0 })
				out[#out + 1] = { at = at, when = date(L.EVENT_DATE, at), title = title }
			end
		end
	end
	return out
end

local function Counts()
	local players, online, byRank, onlineByRank = 0, 0, {}, {}
	for _, member in ipairs(ns.Members()) do
		if not member.main then players = players + 1 end
		if member.online then online = online + 1 end
		byRank[member.rankIndex] = (byRank[member.rankIndex] or 0) + 1
		if member.online then onlineByRank[member.rankIndex] = (onlineByRank[member.rankIndex] or 0) + 1 end
	end
	return players, online, byRank, onlineByRank
end

-- The crafters the Professions module found in the guild this session: "Recipe: names" lines; nil without Professions, or
-- while its "Guild?" is off (its settings).
local function Crafters()
	local professions, settings = rawget(_G, "WandererProfessions"), W.Settings("professions")
	if type(professions) ~= "table" or type(professions.GuildAnswers) ~= "function" then return nil end
	if not (settings and settings.enabled and settings.guild) then return nil end
	local lines = {}
	for spell, names in pairs(professions.GuildAnswers() or {}) do
		local who = {}
		for name in pairs(names) do who[#who + 1] = name end
		if who[1] then
			table.sort(who)
			lines[#lines + 1] = L.CRAFTERS_LINE:format(Skin.Colorize(U.SpellName(spell) or tostring(spell), "gold"), table.concat(who, ", "))
		end
	end
	table.sort(lines)
	return lines[1] and table.concat(lines, "\n") or Skin.Colorize(L.CRAFTERS_NONE, "muted")
end

-- The left column: who is there now (those in your zone, then those of your level, first; a click opens the member), what the
-- guild's calendar brings next, the hours it plays. The right one: the members counted, the ranks, the guild's texts, the
-- dungeons asked for, the crafters found.
local TILE_WIDTH, TILE_ROWS, TILE_GAP = 185, 4, 6

local function Tall(text) return math.ceil(text:GetStringHeight() or 13) end

-- The members online but you, the nearest first.
local function Present()
	local me, out = ns.Member(ns.MyFull() or "") or {}, {}
	for _, member in ipairs(ns.Members()) do
		if member.online and member ~= me then out[#out + 1] = member end
	end
	local zone, level = me.zone, tonumber(me.level) or 0
	local function Far(member) return math.abs((tonumber(member.level) or 0) - level) end
	table.sort(out, function(a, b)
		local here, there = zone ~= nil and a.zone == zone, zone ~= nil and b.zone == zone
		if here ~= there then return here end
		if Far(a) ~= Far(b) then return Far(a) < Far(b) end
		return a.full < b.full
	end)
	return out, zone
end

local function MemberTile(index)
	local tile = guildPage.tiles[index]
	if tile then return tile end
	tile = CreateFrame("Button", nil, guildPage.body.canvas)
	local ground, hover = tile:CreateTexture(nil, "BACKGROUND"), tile:CreateTexture(nil, "HIGHLIGHT")
	ground:SetAllPoints()
	ground:SetColorTexture(Skin.RGB("text", 0.04))
	hover:SetAllPoints()
	Skin.HoverTint(hover)
	tile.crest = tile:CreateTexture(nil, "ARTWORK")
	tile.crest:SetSize(24, 24)
	tile.crest:SetPoint("LEFT", tile, "LEFT", 7, 0)
	tile.name = Skin.Text(tile, "GameTooltipText", "text")
	tile.name:SetPoint("BOTTOMLEFT", tile, "LEFT", 38, 0)
	tile.level = Skin.Text(tile, "GameTooltipTextSmall", "muted")
	tile.level:SetPoint("BOTTOMRIGHT", tile, "RIGHT", -8, 1)
	tile.name:SetPoint("RIGHT", tile.level, "LEFT", -5, 0)
	tile.where = Skin.Text(tile, "GameTooltipTextSmall", "soft")
	tile.where:SetPoint("TOPLEFT", tile, "LEFT", 38, -2)
	tile.where:SetPoint("RIGHT", tile, "RIGHT", -6, 0)
	for _, text in ipairs({ tile.name, tile.where }) do
		text:SetJustifyH("LEFT")
		text:SetWordWrap(false)
	end
	tile:SetScript("OnClick", function(self)
		Skin.Play("click")
		ns.Choose(self.member.full)
	end)
	Skin.Tooltip(tile, function(self)
		local member = self.member
		local tip = { member.name, { L.LEVEL_CLASS:format(member.level or 0, member.className or ""), Skin.RGB("text") } }
		for _, words in ipairs({ member.zone or "", member.rank or "", member.note or "" }) do
			if words ~= "" then tip[#tip + 1] = { words, Skin.RGB("soft") } end
		end
		return tip
	end)
	guildPage.tiles[index] = tile
	return tile
end

-- A column's pieces laid from its top down.
local function Column(x, width)
	local column = { y = 0, x = x, width = width }
	function column:Put(piece, gap, wide)
		self.y = self.y + (gap or 0)
		piece:Show()
		piece:ClearAllPoints()
		piece:SetPoint("TOPLEFT", guildPage.body.canvas, "TOPLEFT", self.x, -self.y)
		if wide then piece:SetWidth(self.width) end
	end
	function column:Words(text, gap, wide)
		self:Put(text, gap, wide)
		self.y = self.y + Tall(text)
	end
	return column
end

local function DrawPresent(column)
	local page = guildPage
	local present, zone = Present()
	column:Words(page.heads.now)
	page.now:SetShown(present[1] == nil)
	if not present[1] then
		page.now:SetText(Skin.Colorize(L.NOBODY_ELSE, "soft"))
		column:Words(page.now, 6, true)
	else column.y = column.y + 7 end
	local scale = 1 + (math.max(1, Skin.TextScale()) - 1) * 0.8
	local tall = math.floor(38 * scale + 0.5)
	local across = math.max(1, math.floor((column.width + TILE_GAP) / (TILE_WIDTH * scale + TILE_GAP)))
	local wide, shown = math.floor((column.width - (across - 1) * TILE_GAP) / across), math.min(#present, across * TILE_ROWS)
	for index = 1, shown do
		local tile, member = MemberTile(index), present[index]
		tile.member = member
		Skin.ClassIcon(tile.crest, member.class)
		tile.name:SetText(member.name)
		tile.name:SetTextColor(U.ClassRGB(member.class))
		local near = zone ~= nil and member.zone == zone
		tile.level:SetText(tostring(member.level or ""))
		tile.where:SetText(member.zone or "")
		tile.where:SetTextColor(Skin.RGB(near and "good" or "soft"))
		tile:SetSize(wide, tall)
		tile:ClearAllPoints()
		tile:SetPoint("TOPLEFT", page.body.canvas, "TOPLEFT", column.x + ((index - 1) % across) * (wide + TILE_GAP),
			-(column.y + math.floor((index - 1) / across) * (tall + TILE_GAP)))
		tile:Show()
	end
	for index = shown + 1, #page.tiles do page.tiles[index]:Hide() end
	column.y = column.y + math.ceil(shown / across) * (tall + TILE_GAP)
	page.others:SetShown(#present > shown)
	if #present > shown then
		page.others:SetLabel(L.AND_MORE:format(#present - shown))
		column:Put(page.others, 2)
		column.y = column.y + page.others:GetHeight()
	end
end

local function DrawEvents(column)
	local page, events = guildPage, Events()
	column:Words(page.heads.events, 16)
	local first, card = events[1], page.event
	card:SetShown(first ~= nil)
	page.events:SetShown(first == nil or events[2] ~= nil)
	if not first then
		page.events:SetText(Skin.Colorize(L.NO_EVENTS, "muted"))
		return column:Words(page.events, 6, true)
	end
	-- (the next one in its card, how long before it; the others under it)
	card.name:SetWidth(column.width - 28)
	card.name:SetText(first.title)
	card.when:SetWidth(column.width - 28)
	local left = first.at - time()
	card.when:SetText(first.when .. (left > 0 and "   " .. L.EVENT_IN:format(U.Ago(left)) or ""))
	column:Put(card, 7, true)
	card:SetHeight(10 + Tall(card.name) + 3 + Tall(card.when) + 10)
	column.y = column.y + card:GetHeight()
	if events[2] then
		local lines = {}
		for index = 2, #events do lines[#lines + 1] = L.EVENT_LINE:format(events[index].when, events[index].title) end
		page.events:SetText(table.concat(lines, "\n"))
		column:Words(page.events, 8, true)
	end
end

-- The guild's hours, as seen while you played: a bar for each hour, the busiest the tallest and in gold, the hour it is in
-- plain light; 0 h, 6 h, 12 h, 18 h written under.
local function DrawHours(column)
	local page = guildPage
	local hours, best, most = ns.Hours()
	column:Words(page.heads.hours, 16)
	page.hours:SetText(best and L.HOURS_BEST:format(best, math.floor(most + 0.5)) or Skin.Colorize(L.HOURS_NONE, "muted"))
	column:Words(page.hours, 6, true)
	for _, bar in ipairs(page.bars) do bar:SetShown(best ~= nil) end
	for _, label in ipairs(page.hourLabels) do label:SetShown(best ~= nil) end
	if not best then return end
	local HEIGHT, now = 48, tonumber(date("%H"))
	local wide, foot = math.max(3, math.floor((column.width - 23 * 2) / 24)), column.y + 10 + 48
	for hour = 0, 23 do
		local bar, value = page.bars[hour + 1], hours[hour]
		bar:ClearAllPoints()
		bar:SetPoint("BOTTOMLEFT", page.body.canvas, "TOPLEFT", column.x + hour * (wide + 2), -foot)
		bar:SetSize(wide, math.max(1, value and most > 0 and math.floor(HEIGHT * value / most) or 1))
		bar:SetColorTexture(Skin.RGB(hour == best and "gold" or hour == now and "text" or "label", value and 0.85 or 0.2))
	end
	for index, label in ipairs(page.hourLabels) do
		label:ClearAllPoints()
		label:SetPoint("TOPLEFT", page.body.canvas, "TOPLEFT", column.x + (index - 1) * 6 * (wide + 2), -(foot + 3))
	end
	column.y = foot + 3 + Tall(page.hourLabels[1])
end

-- The members counted, the ranks with how many in each.
local function DrawRanks(column)
	local panel, y = guildPage.ranks, 8
	local players, online, byRank, onlineByRank = Counts()
	column:Put(panel, 0, true)
	panel.count:SetWidth(column.width - 16)
	panel.count:SetText(L.COUNT_LINE:format(#ns.Members(), players, online))
	y = y + Tall(panel.count) + 10
	panel.title:ClearAllPoints()
	panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -y)
	y = y + Tall(panel.title) + 2
	local ranks = ns.Guild().ranks
	for at = 0, ns.LowestRank() do
		if ranks[at] then
			local line = panel.lines[at] or Skin.SummaryLine(panel, nil, "")
			panel.lines[at] = line
			line.label:SetText(ranks[at])
			line.value:SetText((byRank[at] or 0) .. ((onlineByRank[at] or 0) > 0 and ("  " .. Skin.Colorize(L.RANK_ONLINE:format(onlineByRank[at]), "good")) or ""))
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -(y + 2))
			line:SetWidth(column.width - 16)
			line:SetHeight(math.max(16, Tall(line.label) + 3))
			line:Show()
			y = y + 2 + line:GetHeight()
		end
	end
	panel:SetHeight(y + 8)
	column.y = column.y + y + 8
end

local function DrawTexts(column, waiting)
	local page, guild = guildPage, ns.Guild()
	local texts = page.texts
	local function Box(box, words, more)
		column.y = column.y + (column.y > 0 and 10 or 0)
		box:Show()
		column.y = column.y + box:Put(words, column.x, -column.y, column.width, more)
	end
	-- (the message of the day stands above the pages: here only when it is cut there, whole then)
	local motd = guild.motd or ""
	texts.motd:SetShown(motd ~= "" and ns.MotdCut())
	if texts.motd:IsShown() then
		texts.motd.copy:SetShown(ns.Address(motd) ~= nil)
		Box(texts.motd, motd, texts.motd.copy:IsShown() and 24)
	end
	local info = guild.info or ""
	-- (the roster not read yet: the information is on its way with it, said so)
	if info == "" and waiting then
		Skin.Waiting(texts.info.text, Skin.Colorize(L.LOADING_ROSTER, "muted"))
	else
		Skin.Waiting(texts.info.text)
		texts.info.text:SetText(info ~= "" and info or Skin.Colorize(L.NOTHING_WRITTEN, "muted"))
	end
	texts.info.copy:SetShown(ns.Address(info) ~= nil)
	Box(texts.info, nil, texts.info.copy:IsShown() and 24)
	texts.edit:SetShown(guild.can.motd or guild.can.info or false)
	if texts.edit:IsShown() then
		column:Put(texts.edit, 6)
		column.y = column.y + texts.edit:GetHeight()
	end
	-- The dungeons members have quests in (shared with the guild): the most wanted first.
	local places, wanted = {}, {}
	for area, count in pairs(ns.QuestPlaces()) do places[#places + 1] = { name = U.AreaName(area) or "?", count = count } end
	table.sort(places, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
	for at = 1, math.min(8, #places) do wanted[#wanted + 1] = L.WANTED_LINE:format(places[at].name, places[at].count) end
	texts.wanted:SetShown(ns.Sharing() or places[1] ~= nil)
	if texts.wanted:IsShown() then Box(texts.wanted, wanted[1] and table.concat(wanted, "\n") or Skin.Colorize(L.WANTED_NONE, "muted")) end
	-- The guild's crafters found with the Professions module this session (its "Guild?" on a recipe).
	local crafters = Crafters()
	texts.crafters:SetShown(crafters ~= nil)
	if crafters then Box(texts.crafters, crafters) end
end

local function DrawGuild()
	if not guildPage then return end
	local page = guildPage
	local width, waiting = (page:GetWidth() or 600) - Skin.SCROLL_WIDTH - 4, ns.RosterWaiting()
	local wide = math.floor((width - 24) * 0.6)
	local left, right = Column(0, wide), Column(wide + 24, width - wide - 24)
	Skin.Waiting(page.now)
	-- (nobody read yet: said, no zeros)
	if waiting then
		for _, set in ipairs({ page.heads, page.tiles, page.bars, page.hourLabels, { page.others, page.event, page.events, page.hours, page.ranks } }) do
			for _, piece in pairs(set) do piece:Hide() end
		end
		Skin.Waiting(page.now, Skin.Colorize(L.LOADING_ROSTER, "muted"))
		left:Words(page.now, 0, true)
	else
		for _, line in pairs(page.ranks.lines) do line:Hide() end
		DrawPresent(left)
		DrawEvents(left)
		DrawHours(left)
		DrawRanks(right)
	end
	DrawTexts(right, waiting)
	page.body:SetTotal(math.max(left.y, right.y) + 4, page:GetHeight() or 400)
end

-- A text of the guild, with the button that copies the web address in it.
local function LinkedBox(parent, label, copyOf)
	local box = ns.TextBox(parent, label)
	box.copy = Skin.SmallButton(box, L.COPY_LINK_BUTTON, function() ns.CopyAddress(copyOf()) end, L.COPY_LINK_TIP, 20)
	box.copy:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 8, 6)
	return box
end

local function BuildGuild(page)
	guildPage = page
	page.body = Skin.Scroller(page, { inside = true, onScroll = ns.PlaceSecure })
	page.body:SetAllPoints(page)
	page.body:EnableMouse(true)
	page.body.padTip = true
	local body = page.body.canvas
	local function Words(role)
		local text = Skin.Text(body, "GameTooltipText", role or "text")
		text:SetJustifyH("LEFT")
		text:SetJustifyV("TOP")
		return text
	end
	page.heads = { now = Skin.Caps(body, L.SECTION_NOW, "kicker"), events = Skin.Caps(body, L.SECTION_EVENTS, "kicker"), hours = Skin.Caps(body, L.SECTION_HOURS, "kicker") }
	page.now, page.events, page.hours, page.tiles, page.bars, page.hourLabels = Words(), Words(), Words(), {}, {}, {}
	page.others = Skin.SmallButton(body, "", function() ns.ShowTab("members") end)
	page.event = Skin.Panel(body)
	page.event.ground:SetColorTexture(Skin.RGB("gold", 0.1))
	page.event.edges.Color(Skin.RGB("gold", 0.5))
	page.event.name = Skin.Text(page.event, "GameFontNormalLarge", "gold")
	page.event.name:SetPoint("TOPLEFT", page.event, "TOPLEFT", 14, -10)
	page.event.when = Skin.Text(page.event, "GameTooltipText", "text")
	page.event.when:SetPoint("TOPLEFT", page.event.name, "BOTTOMLEFT", 0, -3)
	for _, text in ipairs({ page.event.name, page.event.when }) do text:SetJustifyH("LEFT") end
	for hour = 1, 24 do page.bars[hour] = body:CreateTexture(nil, "ARTWORK") end
	for index, hour in ipairs({ 0, 6, 12, 18 }) do
		local label = Skin.Text(body, "GameTooltipTextSmall", "muted")
		label:SetText(L.HOUR_SHORT:format(hour))
		page.hourLabels[index] = label
	end
	local ranks = Skin.Panel(body)
	page.ranks = ranks
	ranks.count = Skin.Text(ranks, "GameTooltipText", "text")
	ranks.count:SetPoint("TOPLEFT", ranks, "TOPLEFT", 8, -8)
	ranks.count:SetJustifyH("LEFT")
	ranks.title, ranks.lines = Skin.Caps(ranks, L.SECTION_RANKS, "kicker"), {}
	page.texts = {
		motd = LinkedBox(body, L.MOTD, function() return ns.Guild().motd end),
		info = LinkedBox(body, L.GUILD_INFO, function() return ns.Guild().info end),
		wanted = ns.TextBox(body, L.SECTION_WANTED),
		crafters = ns.TextBox(body, L.SECTION_CRAFTERS),
	}
	for key, tip in pairs({ wanted = L.WANTED_TIP, crafters = L.CRAFTERS_TIP }) do
		page.texts[key]:EnableMouse(true)
		page.texts[key].padTip = true
		Skin.Tooltip(page.texts[key], tip)
	end
	local edit = Skin.SmallButton(body, L.EDIT_TEXTS, function() ns.OpenGameSaid() end, L.EDIT_TEXTS_TIP)
	page.texts.edit = edit
	-- (scrolled out of sight, its secure button would still be there)
	ns.GameButton(edit, "WandererGuildsGameTexts", function()
		local top, bottom, most, least = edit:GetTop(), edit:GetBottom(), page.body:GetTop(), page.body:GetBottom()
		return not (top and bottom and most and least) or (top <= most + 1 and bottom >= least - 1)
	end)
	function page:Fit() DrawGuild() end
end

-- Officers -------------------------------------------------------------------------------------------------------------
-- One list at a time, chosen in a menu: the players away (all their characters counted together), those waiting at the
-- lowest rank since they arrived (as Wanderer saw it), your blacklist. Each can be copied as text. Nothing is done on
-- its own: a click opens the member's card, ranks and departures stay your choice.

local mode = "idle"
local officerEntries = {}

local function Days(key, default)
	local settings = ns.Settings()
	return tonumber(settings and settings[key]) or default
end
local function IdleDays() return Days("idleDays", 30) end
local function PromoteDays() return Days("promoteDays", 14) end

-- The players gone for at least that long: each main once, with its characters and its most recent sight.
function ns.Idle(days)
	local out = {}
	local limit = (days or IdleDays()) * 24
	for _, member in ipairs(ns.Members()) do
		if not member.main then
			local hours = ns.PlayerHours(member)
			if hours and hours >= limit then out[#out + 1] = { member = member, hours = hours } end
		end
	end
	table.sort(out, function(a, b)
		if a.hours ~= b.hours then return a.hours > b.hours end
		return a.member.full < b.member.full
	end)
	return out
end

-- Those at the lowest rank who arrived at least that many days ago (an arrival Wanderer saw: the others are not known).
function ns.ToPromote(days)
	local lowest = ns.LowestRank()
	local out, known = {}, ns.GuildData().known
	local limit = (time and time() or 0) - (days or PromoteDays()) * 86400
	for _, member in ipairs(ns.Members()) do
		local seen = known[member.full]
		if member.rankIndex == lowest and lowest > 0 and seen and seen.joined and seen.joined <= limit then
			out[#out + 1] = { member = member, joined = seen.joined }
		end
	end
	table.sort(out, function(a, b) return a.joined < b.joined end)
	return out
end

local function Gather()
	if mode == "promote" then return ns.ToPromote() end
	if mode == "banned" then
		local out = {}
		for _, item in ipairs(ns.BannedList()) do out[#out + 1] = { banned = item } end
		return out
	end
	return ns.Idle()
end

local function Count()
	local count = #officerEntries
	if mode == "banned" then return U.Plural(count, L.BANNED_COUNT_ONE, L.BANNED_COUNT) end
	if mode == "promote" then return (count == 1 and L.PROMOTE_COUNT_ONE or L.PROMOTE_COUNT):format(count, PromoteDays()) end
	return (count == 1 and L.IDLE_COUNT_ONE or L.IDLE_COUNT):format(count, IdleDays())
end

local function DrawOfficers()
	if not idleList then return end
	officerEntries = Gather()
	local offset = idleList:Clamp(#officerEntries)
	local now = time and time() or 0
	for index, row in ipairs(idleList.rows) do
		local item = officerEntries[offset + index]
		if item and item.banned then
			local banned = item.banned
			row:Fill({ name = banned.name, color = Skin.COLORS.bad, banned = banned, tip = { banned.name, { banned.reason ~= "" and banned.reason or L.NO_REASON, Skin.RGB("soft") },
				{ L.BANNED_ROW_KEYS, Skin.RGB("muted") } } }, false,
				{ seen = Skin.Colorize(U.AgoWords(math.max(60, now - (banned.t or now))), "muted"), rank = "" })
		elseif item then
			local member = item.member
			local chars = 1 + #(member.alts or {})
			local when = item.hours and Skin.Colorize(U.AgoWords(item.hours * 3600), item.hours >= 24 * 60 and "bad" or "warn")
				or Skin.Colorize(U.AgoWords(math.max(60, now - item.joined)), "soft")
			row:Fill({ name = member.name, color = { U.ClassRGB(member.class) }, member = member, tip = { member.name, { member.note, Skin.RGB("soft") } } }, false,
				{ seen = when, rank = Skin.Colorize(member.rank, "label") }, chars > 1 and L.CHARS_COUNT:format(chars) or nil, "grey")
		else
			row:Fill(nil)
		end
		-- (your reason under the name, not in the rank's narrow column; whole in the row's tooltip)
		ns.RowNote(row, item and item.banned and item.banned.reason or "")
	end
	local Caps = Skin.GameWindows() and tostring or U.Upper
	idleList.titles[1]:SetText(Caps(mode == "promote" and L.COL_ARRIVED or mode == "banned" and L.COL_ADDED or L.COL_SEEN))
	idleList.titles[2]:SetText(mode == "banned" and "" or Caps(L.COL_RANK))
	idleList.empty:SetText(mode == "banned" and L.BANNED_NONE or not ns.Members()[1] and L.ROSTER_LATE
		or mode == "promote" and L.PROMOTE_NONE:format(PromoteDays()) or L.IDLE_NONE:format(IdleDays()))
	local waiting = officerEntries[1] == nil and mode ~= "banned" and ns.RosterWaiting()
	idleList.empty:SetShown(officerEntries[1] == nil and not waiting)
	if waiting then idleList.loading:Start(L.LOADING_ROSTER) else idleList.loading:Stop() end
	local page = officersPage
	page.count:SetText(Count())
	page.days:SetShown(mode ~= "banned")
	-- (the menus' words as the list now is: a mode chosen elsewhere, the days of that mode)
	page.mode:Refresh()
	page.days:Refresh()
	page.copy:SetShown(officerEntries[1] ~= nil)
	local can = ns.Guild().can
	page.inviteTitle:SetShown(can.invite)
	page.inviteField:SetShown(can.invite)
	page.invite:SetShown(can.invite)
	-- (no right to invite: the blacklist's button at the top of the column)
	page.ban:ClearAllPoints()
	if can.invite then page.ban:SetPoint("TOPLEFT", page.invite, "BOTTOMLEFT", 0, -16)
	else page.ban:SetPoint("TOPLEFT", page.inviteTitle, "TOPLEFT", 0, 0) end
	page.hint:SetText(mode == "banned" and L.BANNED_HINT or mode == "promote" and L.PROMOTE_HINT or L.OFFICERS_HINT)
end

-- The list shown, as lines to paste.
local function CopyOfficers()
	local lines = {}
	for _, item in ipairs(officerEntries) do
		if item.banned then
			lines[#lines + 1] = item.banned.name .. "\t" .. (item.banned.reason or "")
		else
			local member = item.member
			lines[#lines + 1] = table.concat({ member.name, member.level, member.className, member.rank,
				item.hours and U.AgoWords(item.hours * 3600) or (date and date(L.DATE_FORMAT, item.joined) or ""), 1 + #(member.alts or {}) }, "\t")
		end
	end
	Skin.ShowCopy(L.COPY_LIST_PROMPT:format(#lines), table.concat(lines, "\n"))
end

-- A player added to the blacklist: a name, then your reason.
function ns.AskBan(name)
	local function Reason(who)
		who = strtrim(who or "")
		if who == "" then return end
		Skin.AskText(L.BAN_REASON_ASK:format(U.ShortName(who)), "", function(reason) ns.Ban(who, reason) end, 120, true)
	end
	if name then return Reason(name) end
	Skin.AskText(L.BAN_NAME_ASK, "", Reason, 48)
end

local function BuildOfficers(page)
	officersPage = page
	page.mode = Skin.Dropdown(page, function()
		return { { id = "idle", label = L.MODE_IDLE }, { id = "promote", label = L.MODE_PROMOTE }, { id = "banned", label = L.MODE_BANNED } }
	end, function() return mode end, function(id)
		mode = id
		idleList.offset = 0
		DrawOfficers()
	end, L.MODE_IDLE, 170, 240)
	page.mode:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.days = Skin.Dropdown(page, function()
		local choices = {}
		for _, days in ipairs(mode == "promote" and { 7, 14, 30, 60 } or { 14, 30, 60, 90 }) do choices[#choices + 1] = { id = days, label = L.IDLE_DAYS:format(days) } end
		return choices
	end, function() return mode == "promote" and PromoteDays() or IdleDays() end, function(id)
		local key = mode == "promote" and "promoteDays" or "idleDays"
		W.ChangeEverywhere(function() if ns.Settings() then ns.Settings()[key] = id end end)
		DrawOfficers()
	end, L.IDLE_DAYS:format(30), 150, 200)
	page.days:SetPoint("LEFT", page.mode, "RIGHT", 8, 0)
	page.count = Skin.Text(page, "GameTooltipTextSmall", "muted")
	page.count:SetPoint("TOPLEFT", page.mode, "BOTTOMLEFT", 2, -8)
	idleList = Skin.Table(page, {
		width = 480, rows = 10, most = 40, icon = false, nameTitle = L.COL_PLAYER, rowHeight = BADGED,
		columns = { { key = "seen", title = L.COL_SEEN, width = 120 }, { key = "rank", title = L.COL_RANK, width = 110, drop = 1 } },
		onClick = function(entry)
			if entry.banned then
				return Skin.Ask(L.UNBAN_ASK:format(entry.banned.name), function() ns.Unban(entry.banned.name) end)
			end
			if entry.member then ns.Choose(entry.member.full) end
		end,
		onDraw = DrawOfficers,
	})
	idleList:EachRow(ns.DressRow)
	idleList.loading = Skin.Loading(idleList)
	idleList.loading:SetPoint("TOP", idleList, "TOP", 0, -50)
	idleList:SetPoint("TOPLEFT", page.count, "BOTTOMLEFT", -2, -10)
	page.copy = Skin.SmallButton(page, L.COPY_LIST, CopyOfficers, L.COPY_LIST_TIP)
	page.copy:SetPoint("TOPRIGHT", idleList, "BOTTOMRIGHT", 0, -2)
	-- Inviting into the guild (the game's own command, on a secure button: Game.lua).
	page.inviteTitle = Skin.Caps(page, L.SECTION_INVITE, "kicker")
	page.inviteField = Skin.CreateInput(page, nil, 48, { hint = L.INVITE_HINT })
	page.invite = Skin.Button(page, L.INVITE_GUILD, function() ns.InviteSaid(page.inviteField) end, "main")
	Skin.Tooltip(page.invite, L.INVITE_GUILD_TIP)
	page.invite:Fit()
	ns.InviteButton(page.invite, page.inviteField)
	ns.InviteField = function() return page.inviteField end -- (tests, the layout scenes)
	page.ban = Skin.SmallButton(page, L.BAN_ADD, function() ns.AskBan() end, L.BAN_ADD_TIP)
	page.hint = Skin.Text(page, "GameTooltipTextSmall", "muted")
	page.hint:SetJustifyH("LEFT")
	function page:Fit()
		local width, height = self:GetWidth() or 600, self:GetHeight() or 400
		local listWidth = math.floor(width * 0.6)
		idleList:Resize(listWidth, height - 24 - 8 - 14 - 10 - 26) -- (the copy button under it, as the members' list has)
		local x = listWidth + 20
		local side = width - x
		page.inviteTitle:ClearAllPoints()
		page.inviteTitle:SetPoint("TOPLEFT", page, "TOPLEFT", x, 0)
		page.inviteField:ClearAllPoints()
		page.inviteField:SetPoint("TOPLEFT", page.inviteTitle, "BOTTOMLEFT", 0, -8)
		page.inviteField:SetWidth(side)
		page.invite:ClearAllPoints()
		page.invite:SetPoint("TOPLEFT", page.inviteField, "BOTTOMLEFT", 0, -8)
		page.hint:ClearAllPoints()
		page.hint:SetPoint("TOPLEFT", page.ban, "BOTTOMLEFT", 0, -14)
		page.hint:SetWidth(side)
		DrawOfficers()
	end
end
function ns.OfficersMode(name) mode = name if officersPage then DrawOfficers() end end -- (tests, the layout scenes)

-- Init -------------------------------------------------------------------------------------------------------------------

function ns.BuildPages(pages)
	BuildLog(pages.log)
	BuildGuild(pages.guild)
	BuildOfficers(pages.officers)
end

function ns.DrawPage(name)
	if name == "log" then DrawLog()
	elseif name == "guild" then DrawGuild()
	elseif name == "officers" then DrawOfficers()
	elseif name == "raids" then ns.DrawRaids()
	elseif name == "bank" then ns.DrawBank() end
end
