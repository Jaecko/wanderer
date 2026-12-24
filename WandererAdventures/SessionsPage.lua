local _, ns = ...
local L = ns.L

-- The play sessions' view in the carnet (2026-12-22): three great tiles (the session going on, the last seven days, what
-- brings in the most), then every session on the left, the one going on first, and the one chosen on the right: what
-- it left you with, what came in line by line with where it is from, what was spent, the loot still to be sold (an estimate,
-- apart) and the places in their order. Placed by the carnet (Carnet.lua), which decides when it is seen.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Money = U and U.Coins

local GAP, PAD, HEAD = 12, 14, 74
local LIST_LEAST, LIST_MOST = 250, 340
local LEAST_LIST = 260 -- (the height the list and the details keep before the tiles leave)
local ROWS, MOST = 6, 24
local LOOT_SHOWN = 8 -- (the dearest pieces of loot, a line each; the rest on one line)
local BLUE, GREY = "blue", "soft"
local ROLE = { coins = "gold", quest = "gold", merchant = GREY, auction = BLUE, other = "muted" }
local GOT = { coins = "PART_COINS", quest = "PART_QUEST", merchant = "GOT_MERCHANT", auction = "GOT_AUCTION", other = "SESSION_OTHER" }
local PAID = { repair = "PAID_REPAIR", buy = "PAID_BUY", deposit = "PAID_DEPOSIT", flight = "PAID_FLIGHT", trainer = "PAID_TRAINER",
	postage = "PAID_POSTAGE", other = "SESSION_OTHER" }

local Page = {}
ns.SessionsPage = Page

local page, list, panel, area, forget
local tiles, lines, used = {}, {}, 0
local sessions, picked = {}, nil -- (as last gathered; the one clicked)
local rowH, laid = 38, {}

-- Words -------------------------------------------------------------------------------------------------------------

local function Signed(copper) return copper < 0 and Skin.Colorize(Money(copper), "bad") or Money(copper) end

-- The name of a place or of what was gathered ("place:Uldaman", "skin").
local function Origin(key) return key:match("^place:(.+)$") or L["GATHER_" .. key] end

local function GotName(key) return GOT[key] and L[GOT[key]] or Origin(key) end

local function Hours(session)
	if session == ns.Sessions.Current() then return L.SESSION_SINCE:format(U.Hour(session.start)) end
	return L.SESSION_HOURS:format(U.Hour(session.start), U.Hour(session.last))
end

local function Day(session)
	if session == ns.Sessions.Current() then return L.SESSION_NOW end
	return ns.When(session)
end

-- A map's lines, the greatest first ("other" always last).
local function Sorted(map)
	local keys = {}
	for key in pairs(map) do keys[#keys + 1] = key end
	table.sort(keys, function(a, b)
		if (a == "other") ~= (b == "other") then return b == "other" end
		if map[a] ~= map[b] then return map[a] > map[b] end
		return a < b
	end)
	return keys
end

-- Under a line of what came in: how many quests, sales or visits, and the dungeons or the gathering it is from.
local function Under(session, key)
	local said, n = {}, session.n
	if key == "quest" and n.quest then said[1] = U.Plural(n.quest, L.SESSION_QUEST_ONE, L.SESSION_QUESTS) end
	if key == "auction" and n.auction then said[1] = U.Plural(n.auction, L.SESSION_SALE_ONE, L.SESSION_SALES) end
	local place = key:match("^place:(.+)$")
	if place then
		local visits = 0
		for _, one in ipairs(session.places) do if one.dungeon and one.name == place then visits = visits + 1 end end
		if visits > 0 then said[1] = U.Plural(visits, L.SESSION_VISIT_ONE, L.SESSION_VISITS) end
	end
	local from = session.from[key]
	if from then
		for _, origin in ipairs(Sorted(from)) do said[#said + 1] = L.SESSION_FROM:format(Money(from[origin]), Origin(origin)) end
	end
	return table.concat(said, "\n")
end

local function ItemWords(entry)
	return U.ItemName(entry.id) or (entry.link and entry.link:match("%[(.-)%]")) or L.ITEM_UNKNOWN
end

-- The details -------------------------------------------------------------------------------------------------------

-- A line: its words, its amount, a bar under them (what came in), small words under it.
local function Line()
	used = used + 1
	local line = lines[used]
	if line then return line end
	line = CreateFrame("Frame", nil, area.canvas)
	line.label = Skin.Text(line, "GameTooltipText", "soft")
	line.label:SetPoint("TOPLEFT", line, "TOPLEFT", 0, 0)
	line.label:SetJustifyH("LEFT")
	line.label:SetWordWrap(true)
	line.amount = Skin.Text(line, "GameTooltipText", "text")
	line.amount:SetPoint("TOPRIGHT", line, "TOPRIGHT", 0, 0)
	line.amount:SetJustifyH("RIGHT")
	line.track = line:CreateTexture(nil, "BACKGROUND")
	line.track:SetColorTexture(1, 1, 1, 0.07)
	line.track:SetHeight(6)
	line.fill = line:CreateTexture(nil, "ARTWORK")
	line.fill:SetHeight(6)
	line.fill:SetPoint("LEFT", line.track, "LEFT", 0, 0)
	line.under = Skin.Text(line, "GameTooltipTextSmall", "muted")
	line.under:SetJustifyH("LEFT")
	line.under:SetWordWrap(true)
	line.head = Skin.Caps(line, "", "kicker")
	line.head:SetPoint("TOPLEFT", line, "TOPLEFT", 0, 0)
	line.head:SetJustifyH("LEFT")
	lines[used] = line
	return line
end

-- A column being filled, from the top: its place, its width, how far down it is.
local function Column(x, width) return { x = x, width = width, y = 0 } end

local function Put(column, height, after)
	local line = lines[used]
	line:ClearAllPoints()
	line:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", column.x, -column.y)
	line:SetSize(column.width, height)
	line:Show()
	column.y = column.y + height + after
end

local function Head(column, words)
	if column.y > 0 then column.y = column.y + 10 end
	local line = Line()
	line.label:SetText("")
	line.amount:SetText("")
	line.under:SetText("")
	line.track:Hide()
	line.fill:Hide()
	line.head:SetWidth(column.width)
	line.head:SetText(Skin.GameWindows() and words or U.Upper(words))
	line.head:Show()
	Put(column, math.ceil(U.Measure(line.head, "GetStringHeight", 16)), 8)
end

-- spec: { label, amount, under, role (the bar's), part (its length, 0 to 1), tone (the words') }.
local function Row(column, spec)
	local line = Line()
	line.head:Hide()
	line.amount:SetText(spec.amount or "")
	line.amount:SetTextColor(Skin.RGB(spec.tone or "text"))
	local amountW = spec.amount and math.ceil(U.Measure(line.amount, "GetStringWidth", 60)) + 10 or 0
	line.label:SetWidth(math.max(60, column.width - amountW))
	line.label:SetText(spec.label)
	line.label:SetTextColor(Skin.RGB(spec.tone or "soft"))
	local height = math.ceil(math.max(U.Measure(line.label, "GetStringHeight", 14), spec.amount and U.Measure(line.amount, "GetStringHeight", 14) or 0))
	line.track:SetShown(spec.part ~= nil)
	line.fill:SetShown(spec.part ~= nil and spec.part > 0)
	if spec.part then
		line.track:ClearAllPoints()
		line.track:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -(height + 4))
		line.track:SetWidth(column.width)
		line.fill:SetWidth(math.max(1, column.width * math.min(1, spec.part)))
		line.fill:SetColorTexture(Skin.RGB(spec.role or "good", 1))
		height = height + 10
	end
	line.under:SetText(spec.under or "")
	if spec.under and spec.under ~= "" then
		line.under:ClearAllPoints()
		line.under:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -(height + 3))
		line.under:SetWidth(column.width)
		height = height + 3 + math.ceil(U.Measure(line.under, "GetStringHeight", 12))
	end
	Put(column, height, spec.part and 10 or 6)
end

local function DrawGot(column, session)
	Head(column, L.SESSION_GOT)
	local keys = Sorted(session.got)
	if not keys[1] then return Row(column, { label = L.SESSION_GOT_NONE, tone = "muted" }) end
	local most = 1
	for _, key in ipairs(keys) do most = math.max(most, session.got[key]) end
	for _, key in ipairs(keys) do
		Row(column, { label = GotName(key), amount = Money(session.got[key]), part = session.got[key] / most, role = ROLE[key], under = Under(session, key) })
	end
end

local function DrawPaid(column, session)
	Head(column, L.SESSION_PAID)
	local keys = Sorted(session.paid)
	if not keys[1] then Row(column, { label = L.SESSION_PAID_NONE, tone = "muted" }) end
	for _, key in ipairs(keys) do
		local lessons = key == "trainer" and session.n.trainer
		Row(column, { label = L[PAID[key]], amount = Skin.Colorize("-" .. Money(session.paid[key]), "bad"),
			under = lessons and U.Plural(lessons, L.SESSION_LESSON_ONE, L.SESSION_LESSONS) or nil })
	end
	if (session.moved or 0) ~= 0 then
		Row(column, { label = L.SESSION_MOVED, amount = Money(session.moved), under = L.SESSION_MOVED_SUB, tone = "muted" })
	end
end

local function DrawLeft(column, session)
	local rows, sum = ns.Sessions.Left(session)
	if not rows[1] then return end
	Head(column, L.SESSION_LEFT)
	Row(column, { label = L.SESSION_LEFT_SUM, amount = Money(sum), under = L.SESSION_LEFT_SUB })
	-- (one more than the lines shown: said itself rather than "1 more")
	local shown = #rows <= LOOT_SHOWN + 1 and #rows or LOOT_SHOWN
	local rest = 0
	for index, row in ipairs(rows) do
		if index <= shown then
			local name = Skin.Colorize(ItemWords(row.entry), "soft")
			Row(column, { label = row.count > 1 and name .. " ×" .. row.count or name, amount = Money(row.copper),
				under = row.entry.from and Origin(row.entry.from) or nil })
		else
			rest = rest + row.copper
		end
	end
	if #rows > shown then Row(column, { label = L.SESSION_MORE:format(#rows - shown), amount = Money(rest), tone = "muted" }) end
end

local function DrawPlaces(column, session)
	if not session.places[1] then return end
	Head(column, L.SESSION_PLACES)
	for _, place in ipairs(session.places) do
		Row(column, { label = Skin.Colorize(U.Hour(place.at) .. "  ", "muted") .. place.name, amount = U.Duration(ns.Sessions.PlaceSecs(session, place)) })
	end
end

local function DrawDetails(session)
	local S = ns.Sessions
	local net, secs = S.Net(session), S.Secs(session)
	local live = session == S.Current()
	local heading = Day(session) .. ", " .. Hours(session)
	panel.title:SetText(Skin.GameWindows() and heading or U.Upper(heading))
	panel.title:SetTextColor(Skin.RGB(live and "good" or "kicker"))
	panel.net:SetText(Signed(net))
	local said = { L.TILE_PER_HOUR:format(Money(secs > 0 and net / secs * 3600 or 0)), L.SESSION_PLAYED:format(U.Duration(secs)) }
	if (session.away or 0) >= 60 then said[#said + 1] = L.SESSION_AWAY:format(U.Duration(session.away)) end
	panel.sub:SetText(table.concat(said, " · "))
	forget:SetShown(not live)
	forget.session = session
	used = 0
	-- (two columns when each has the room of its words, else one under the other)
	local width = laid.inner - Skin.SCROLL_WIDTH - 6
	local two = width >= 500 * math.max(1, Skin.TextScale())
	local half = two and math.floor((width - 28) / 2) or width
	local one = Column(0, half)
	DrawGot(one, session)
	local other = two and Column(half + 28, half) or one
	DrawPaid(other, session)
	DrawLeft(other, session)
	DrawPlaces(other, session)
	for index = used + 1, #lines do lines[index]:Hide() end
	area:SetTotal(math.max(one.y, other.y))
end

-- The page ----------------------------------------------------------------------------------------------------------

local function Chosen()
	for _, session in ipairs(sessions) do if session == picked then return session end end
	return sessions[1]
end

function Page.Build(parent)
	page = CreateFrame("Frame", nil, parent)
	page:SetSize(600, 400)
	page:Hide()
	for index = 1, 3 do tiles[index] = Skin.StatBox(page) end
	rowH = math.max(38, 2 * Skin.LineHeight(Skin.FontFor("GameTooltipText")) + 8)
	list = Skin.Table(page, { width = 300, rows = ROWS, most = MOST, rowHeight = rowH, titles = false, icon = false, nameLeast = 90,
		columns = { { key = "net", width = 116 } },
		onClick = function(entry)
			picked = entry.session
			area:ScrollTo(0)
			Page.Paint()
		end,
		onDraw = function() Page.Paint() end })
	panel = Skin.Panel(page)
	panel.title = Skin.Caps(panel, "", "kicker")
	panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -12)
	panel.title:SetJustifyH("LEFT")
	panel.title:SetWordWrap(false)
	panel.net = Skin.Text(panel, "GameFontHighlightLarge", "text")
	panel.net:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -6)
	panel.sub = Skin.Text(panel, "GameTooltipTextSmall", "muted")
	panel.sub:SetPoint("TOPLEFT", panel.net, "BOTTOMLEFT", 0, -4)
	panel.sub:SetJustifyH("LEFT")
	panel.sub:SetWordWrap(true)
	forget = Skin.GlyphButton(panel, "close", 10, L.REMOVE_SESSION, function(self)
		local session = self.session
		Skin.Ask(L.REMOVE_SESSION_ASK:format(ns.When(session), Hours(session)), function() ns.Sessions.Forget(session) end)
	end)
	forget:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -10)
	panel.title:SetPoint("RIGHT", forget, "LEFT", -8, 0)
	panel.rule = Skin.Rule(panel, false, 0.14)
	area = Skin.Scroller(panel, { inside = true })
	area:EnableMouse(true)
	area.padTip = true
	return page
end

-- (the tiles only when the list and the details keep their room)
function Page.Layout(width, height)
	if not page then return end
	width, height = math.floor(width), math.floor(height)
	laid.width, laid.height = width, height
	page:SetSize(width, height)
	local tileW = math.floor((width - 2 * GAP) / 3)
	local tileH = Skin.StatRow(tiles, tileW)
	local tall = height - tileH - GAP >= LEAST_LIST
	for index, tile in ipairs(tiles) do
		tile:ClearAllPoints()
		tile:SetPoint("TOPLEFT", page, "TOPLEFT", (index - 1) * (tileW + GAP), 0)
		tile:SetShown(tall)
	end
	local top = tall and tileH + GAP or 0
	local left = math.max(LIST_LEAST, math.min(LIST_MOST, math.floor(width * 0.3)))
	laid.inner, laid.quiet = width - left - GAP - 2 * PAD, true
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -top)
	list:Resize(left, height - top)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", page, "TOPLEFT", left + GAP, -top)
	panel:SetSize(width - left - GAP, height - top)
	panel.sub:SetWidth(laid.inner)
	local head = math.max(HEAD, math.ceil(12 + U.Measure(panel.title, "GetStringHeight", 16) + 6 + U.Measure(panel.net, "GetStringHeight", 18) + 4
		+ U.Measure(panel.sub, "GetStringHeight", 12) + 10))
	panel.rule:ClearAllPoints()
	panel.rule:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -head)
	panel.rule:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	area:ClearAllPoints()
	area:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -(head + 10))
	area:SetSize(laid.inner, math.max(40, height - top - head - 20))
	laid.quiet = false
end

local function DrawTiles()
	local S = ns.Sessions
	local now, week = S.Current(), S.Lately(7)
	if now then
		tiles[1]:Set(L.SESSION_TILE_NOW, Signed(S.Net(now)), L.SESSION_PLAYED:format(U.Duration(S.Secs(now))), "gold")
	else
		tiles[1]:Set(L.SESSION_TILE_NOW, L.NOTHING, "")
	end
	tiles[2]:Set(L.SESSION_TILE_WEEK, Signed(week.net), U.Plural(week.count, L.SESSION_COUNT_ONE, L.SESSION_COUNT) .. " · "
		.. L.SESSION_PLAYED:format(U.Duration(week.secs)))
	tiles[3]:Set(L.SESSION_TILE_BEST, week.best and GotName(week.best) or L.NOTHING, week.best and Money(week.bestCopper) or "")
end

-- The rows and the details, from what Page.Draw last gathered.
function Page.Paint()
	local session = Chosen()
	if not session or laid.quiet or not laid.inner then return end
	local offset = list:Clamp(#sessions)
	for index, row in ipairs(list.rows) do
		local one = sessions[offset + index]
		if not one then
			row:Fill(nil)
		else
			local live = one == ns.Sessions.Current()
			row:Fill({ session = one, name = Day(one), color = { Skin.RGB(live and "good" or "text") } }, one == session,
				{ net = Signed(ns.Sessions.Net(one)) }, Hours(one) .. " · " .. U.Duration(ns.Sessions.Secs(one)), live and "green" or "grey")
		end
	end
	DrawDetails(session)
end

-- Drawn again; false when there is no session to show.
function Page.Draw()
	sessions = ns.Sessions.List()
	if not sessions[1] then return false end
	DrawTiles()
	if laid.width then Page.Layout(laid.width, laid.height) end
	Page.Paint()
	return true
end

function Page.SetShown(shown) page:SetShown(shown) end
function Page.Place(y)
	page:ClearAllPoints()
	page:SetPoint("TOPLEFT", page:GetParent(), "TOPLEFT", 0, -y)
end

-- (tests)
function Page.Frames() return { page = page, list = list, panel = panel, area = area, tiles = tiles, forget = forget, lines = lines, used = used } end
function Page.Pick(session) picked = session Page.Paint() end
