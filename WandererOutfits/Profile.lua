local _, ns = ...
local L = ns.L

-- The pages the character sheet and the inspection share (Sheet.lua, InspectSheet.lua), under the same tabs: the
-- characteristics (yours as the game counts them; another player's added up from their pieces, beside yours), the
-- talents (three branches, their points, a few talents taken; your calculator a click away, or their talents copied
-- into it), the wealth (the game's own statistics of gold: peak, earned, auction house, costs, and where the gold comes
-- from) and a dozen statistics face to face. Another player's figures come from the game's comparison of achievements
-- (Wanderer's CompareStats): read while the sheet is open, never kept once it is closed, no ranking, no list of anyone.
-- Each page scrolls when the window is short; its lines wrap when it is narrow.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local API = ns.API

local BAR_ROOM = 16 -- the scroll bar's room at the right
local ROW = 18 -- a line's least height
local GAP = 12 -- between the values' columns
local VALUE_LEAST = 44 -- a column's least width
local LABEL_LEAST = 120 -- a line's words beside two columns: narrower, they take their own line above the values
local FOOT = 30 -- the buttons' line under a page
local SEARCH = 32 -- the search line above a page
local BRANCH_MOST = 51 -- the points a branch may hold (its bar full)
local TREE_STEP_MOST, TREE_GAP = 46, 22 -- a talent's pitch in the tree, at the most; the room between two branches
local TREE_STEP_WIDE = 64 -- (in its own window, made larger)
local HEAD_MAIN, HEAD_OTHER = 40, 28 -- the branches' icons over the tree: the main one, the others
local SOURCE_HEIGHT, SWATCH = 10, 8 -- the gold's bar; the square of its colour before each name

-- The game's statistics of gold (category 140), grouped as the page shows them.
local WEALTH = {
	{ words = "WEALTH_FORTUNE", ids = { 334, 328, 753 } },
	{ words = "WEALTH_AUCTIONS", ids = { 329, 330, 919, 332, 331 } },
	{ words = "WEALTH_COSTS", ids = { 1146, 1148, 1150, 1147 } },
}
-- Where the gold comes from: looted, quests, merchants, the auction house.
local SOURCES = {
	{ id = 333, words = "SOURCE_LOOT", role = "blue" },
	{ id = 326, words = "SOURCE_QUESTS", role = "good" },
	{ id = 921, words = "SOURCE_VENDORS", role = "muted" },
	{ id = 919, words = "SOURCE_AUCTIONS", role = "gold" },
}
-- A dozen statistics face to face: quests, creatures, deaths, falls, dungeons, honorable kills, fish, flights, hearth,
-- duels, bandages, deaths by other players.
local RECORDS = { 98, 107, 60, 114, 932, 588, 1518, 349, 353, 319, 344, 1501 }
-- An item's attributes first (their order on the game's tooltips), its armor after them.
local FIRST_STATS = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT",
	"ITEM_MOD_SPIRIT_SHORT", "RESISTANCE0_NAME" }

-- Every statistic another player's comparison is asked for.
ns.PROFILE_IDS = {}
do
	local seen = {}
	local function Add(id) if not seen[id] then seen[id], ns.PROFILE_IDS[#ns.PROFILE_IDS + 1] = true, id end end
	for _, group in ipairs(WEALTH) do for _, id in ipairs(group.ids) do Add(id) end end
	for _, source in ipairs(SOURCES) do Add(source.id) end
	for _, id in ipairs(RECORDS) do Add(id) end
end

function ns.ProfileTabs()
	return { { "stats", L.TAB_STATS }, { "talents", L.TALENTS }, { "wealth", L.TAB_WEALTH }, { "records", L.SIDE_TAB_STATS } }
end

-- Figures ---------------------------------------------------------------------------------------------------------


-- A statistic as the game wrote it: shown (money with its coins, a count with its thousands apart, anything else as it
-- is) and its value to compare (nil when there is none).
local function Figure(text)
	text = Clean(text)
	if text == nil then return "--", nil end
	local copper = W.StatCopper(tostring(text))
	if copper then return U.Coins(copper), copper end
	local number = tonumber((tostring(text):gsub("[%s,%.]", "")))
	if number then return U.Thousands(number), number end
	return tostring(text), nil
end
ns.ProfileFigure = Figure -- (tests)

local function StatName(id)
	local _, name = Safe(API("GetAchievementInfo"), id)
	name = Clean(name)
	return type(name) == "string" and name ~= "" and name or nil
end

local function Mine(id) return Clean(Safe(API("GetStatistic"), id)) end

-- The other player's figure (nil when not read), and what to show in its place meanwhile.
local function Theirs(who, id)
	if who.stats then return who.stats[id] end
	return nil
end

-- Words for the other player's figures not read (yet).
local STATE_WORDS = { waiting = "STATE_WAITING", unavailable = "STATE_UNAVAILABLE", fight = "STATE_FIGHT", far = "STATE_FAR",
	gone = "STATE_FAR" }
-- Whether the figures of the other player are still awaited (the game's answer given up on, no more).
local function Waiting(who)
	return who.state == "waiting" and not who.noAnswer
end
local function StateWords(who)
	if who.stats then return nil end
	-- (no answer given up on: said as later, not as waiting)
	if who.noAnswer and (who.state or "waiting") == "waiting" then return L.STATE_LATER end
	return L[STATE_WORDS[who.state or "waiting"] or "STATE_LATER"]
end

-- The heading's facts of a player: their honor rank, their achievement points (yours read live; another player's
-- once their comparison answered). nil where not known.
function ns.ProfileFacts(unit, points)
	local honor
	local rank = Clean(Safe(API("UnitPVPRank"), unit))
	if type(rank) == "number" and rank >= 5 then honor = Clean((Safe(API("GetPVPRankInfo"), rank, unit))) end
	if unit == "player" then points = Clean(Safe(API("GetTotalAchievementPoints"))) end
	return { type(honor) == "string" and honor ~= "" and honor or nil, type(points) == "number" and points > 0 and U.Thousands(points) or nil }
end

-- A page that scrolls ---------------------------------------------------------------------------------------------


-- Its lines: begun again at each drawing, their texts taken from the page's own (none made anew once there).
local function Begin(page)
	page.items, page.used, page.wantLoading = {}, 0, nil
	if page.tree then page.tree:Hide() end
	for _, text in ipairs(page.texts) do text:Hide() end
	page.sources:Hide()
	for _, line in ipairs(page.lines) do line:Hide() end
end

local function Text(page, template, role)
	page.used = page.used + 1
	local text = page.texts[page.used]
	if not text then
		text = Skin.Text(page.child, "GameTooltipText", "text")
		page.texts[page.used] = text
	end
	text:SetFontObject(Skin.FontFor(template))
	local color = Skin.COLORS[role] or Skin.COLORS.text
	text:SetTextColor(color[1], color[2], color[3])
	text:SetJustifyH("LEFT")
	text:SetWordWrap(true)
	text:SetText("")
	text:Show()
	return text
end

-- (as Skin.Caps writes it, with the page's own texts: none made anew at each drawing)
local function Capital(page, words, role)
	local game = Skin.GameWindows()
	local text = Text(page, game and "GameFontNormalSmall" or "GameTooltipTextSmall", role or (game and "label" or "muted"))
	text:SetText(game and words or U.Upper(words))
	return text
end

local function Caps(page, words)
	page.items[#page.items + 1] = { kind = "caps", text = Capital(page, words, "kicker") }
end

-- What the page waits for (the game's answer still on its way): the kit's loading screen in its place, shown by Layout.
local function Loading(page, words) page.wantLoading = words end

local function Note(page, words, role)
	if not words or words == "" then return end
	local text = Text(page, "GameTooltipTextSmall", role or "muted")
	text:SetText(words)
	page.items[#page.items + 1] = { kind = "note", text = text }
end

-- A line: its words at the left (wrapped when narrow), its values in columns at the right ({ words, role }).
local function Row(page, words, values)
	local label = Text(page, "GameTooltipText", "label")
	label:SetText(words)
	local texts = {}
	for index, value in ipairs(values) do
		local text = Text(page, "GameTooltipText", value[2] or "text")
		text:SetText(value[1] or "")
		text:SetJustifyH("RIGHT")
		text:SetWordWrap(false)
		texts[index] = text
	end
	page.items[#page.items + 1] = { kind = "row", label = label, values = texts }
end

-- The columns' names (another player's, yours) over the values.
local function Names(page, who)
	if not who then return end
	local r, g, b = U.ClassColor(who.class)
	local them = Capital(page, who.name or "?")
	if r then them:SetTextColor(r, g, b) end
	local you = Capital(page, L.YOU)
	for _, text in ipairs({ them, you }) do
		text:SetJustifyH("RIGHT")
		text:SetWordWrap(false)
	end
	-- (a long name runs over the empty place of the words, the columns stay as wide as their figures)
	page.items[#page.items + 1] = { kind = "row", head = true, values = { them, you } }
end

-- Where the gold comes from: a bar of its shares, their names under it, each behind a square of its colour.
local function Sources(page, shares)
	page.sources:Show()
	local legend = {}
	for index, share in ipairs(shares) do
		local piece, swatch = page.sources.pieces[index], page.sources.swatches[index]
		piece:SetColorTexture(Skin.RGB(share.role, 0.9))
		swatch:SetColorTexture(Skin.RGB(share.role, 0.9))
		piece.share = share.share
		local text = Text(page, "GameTooltipTextSmall", "soft")
		text:SetText(("%s %d%%"):format(share.words, math.floor(share.share * 100 + 0.5)))
		text:SetWordWrap(false)
		legend[#legend + 1] = text
	end
	page.items[#page.items + 1] = { kind = "sources", legend = legend }
end

-- A talents' branch: its name and points, a bar of them, the talents taken deepest.
local function Branch(page, branch, main)
	local index = #page.items + 1
	local name = Text(page, "GameTooltipText", main and "gold" or "text")
	name:SetText(branch.name)
	local points = Text(page, "GameTooltipText", main and "gold" or "text")
	points:SetText(tostring(branch.points))
	points:SetJustifyH("RIGHT")
	local keys = Text(page, "GameTooltipTextSmall", "soft")
	keys:SetText(table.concat(branch.keys, ", "))
	local used = 0
	for _, item in ipairs(page.items) do if item.kind == "branch" then used = used + 1 end end
	local line = page.lines[used + 1]
	if not line then
		line = Skin.ProgressLine(page.child, 4)
		page.lines[used + 1] = line
	end
	line:Show()
	line:Set(branch.points / BRANCH_MOST)
	page.items[index] = { kind = "branch", name = name, points = points, keys = keys, line = line }
end

-- The whole tree, read only, as the game's talent window draws it: over each branch its icon, name and points (the
-- main one large, in gold), then its talents, those taken in colour with their rank, the others grey. Under the mouse:
-- the talent's own tooltip.
local function TreeView(holder, parent)
	if holder.tree then return holder.tree end
	local tree = CreateFrame("Frame", nil, parent or holder.child)
	tree.heads, tree.buttons = {}, {}
	for index = 1, 3 do
		local head = CreateFrame("Frame", nil, tree)
		head.square = CreateFrame("Frame", nil, head)
		head.icon = head.square:CreateTexture(nil, "ARTWORK")
		head.icon:SetPoint("TOPLEFT", 1, -1)
		head.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		head.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		head.edges = Skin.Edges(head.square, 1, 1, 1, 0.2)
		head.name = Skin.Text(head, "GameTooltipText", "text")
		head.count = Skin.Text(head, "GameTooltipText", "text")
		head.name:SetWordWrap(false)
		tree.heads[index] = head
	end
	holder.tree = tree
	return tree
end

local function TreeButton(tree, index)
	if tree.buttons[index] then return tree.buttons[index] end
	local button = CreateFrame("Button", nil, tree)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", 1, -1)
	button.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	button.edges = Skin.Edges(button, 1, 1, 1, 0.15)
	button.rank = Skin.CreateText(button, "NumberFontNormalSmall")
	button.rank:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 4, -4)
	button:SetScript("OnEnter", function(self)
		-- (the words of the rank taken, as the game's talent window says them; none taken: its first rank)
		local node = self.node
		if node and (node.entry or node.spell) then
			Skin.ShowGameTip(self, { trait = node.entry, rank = math.max(1, node.ranks or 0), spell = node.spell }, "ANCHOR_RIGHT")
		end
	end)
	button:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	tree.buttons[index] = button
	return button
end

-- headsOnly: the branches alone, one under the other (the sheet's narrow page, the whole tree beside it).
local function FillTree(tree, data, headsOnly)
	tree.data, tree.headsOnly = data, headsOnly
	local gold, muted = Skin.COLORS.gold, Skin.COLORS.muted
	for index = 1, 3 do
		local head, main, points = tree.heads[index], index == data.main, data.points[index] or 0
		head.icon:SetTexture(data.icons[index] or 134400)
		head.icon:SetDesaturated(points == 0)
		head.icon:SetAlpha(points == 0 and 0.5 or 1)
		if main then head.edges.Color(gold[1], gold[2], gold[3], 0.95) else head.edges.Color(1, 1, 1, 0.2) end
		head.name:SetFontObject(Skin.FontFor(main and "GameTooltipHeaderText" or "GameTooltipText"))
		head.name:SetText(data.names[index] or tostring(index))
		head.count:SetFontObject(Skin.FontFor(main and "GameTooltipHeaderText" or "GameTooltipText"))
		head.count:SetText(tostring(points))
		local c = main and gold or (points > 0 and Skin.COLORS.text or muted)
		head.name:SetTextColor(c[1], c[2], c[3])
		head.count:SetTextColor(c[1], c[2], c[3])
		head:Show()
	end
	for index, node in ipairs(data.nodes) do
		local button = TreeButton(tree, index)
		button.node = node
		button.icon:SetTexture(node.spell and U.SpellIcon(node.spell) or 134400)
		local have = node.ranks or 0
		button.icon:SetDesaturated(have == 0)
		button.icon:SetAlpha(have > 0 and 1 or 0.35)
		if have > 0 then button.edges.Color(gold[1], gold[2], gold[3], 0.9) else button.edges.Color(1, 1, 1, 0.12) end
		button.rank:SetText(have > 0 and (have .. "/" .. (node.most or have)) or "")
		button.rank:SetTextColor(gold[1], gold[2], gold[3])
		button:SetShown(not headsOnly)
	end
	for index = #data.nodes + 1, #tree.buttons do tree.buttons[index]:Hide() end
	tree:Show()
end

local function Tree(page, data)
	local tree = TreeView(page)
	FillTree(tree, data, true)
	page.items[#page.items + 1] = { kind = "tree", tree = tree }
end

-- The tree for the page's width: the squares as large as the room allows (at most TREE_STEP_MOST); its height. In its
-- own window (height given): larger with it, in the middle.
local function PlaceTree(tree, child, y, width, height)
	local data = tree.data
	local columns, tiers = U.TreeSpan(data.nodes)
	local across = math.max(1, columns[1] + columns[2] + columns[3])
	local headHigh = HEAD_MAIN + 6
	local step = math.min(height and TREE_STEP_WIDE or TREE_STEP_MOST, (width - 2 * TREE_GAP) / across)
	if height then step = math.min(step, (height - headHigh - 8) / math.max(1, tiers)) end
	step = math.floor(step)
	local cell = math.max(16, math.floor(step * 0.82))
	local left = { height and math.max(0, math.floor((width - across * step - 2 * TREE_GAP) / 2)) or 0 }
	for branch = 2, 3 do left[branch] = left[branch - 1] + columns[branch - 1] * step + TREE_GAP end
	-- (the branches alone: one under the other, as wide as the page, the main one first)
	if tree.headsOnly then
		local y0, order = 0, { data.main }
		for branch = 1, 3 do if branch ~= data.main then order[#order + 1] = branch end end
		for _, branch in ipairs(order) do
			local head, size = tree.heads[branch], branch == data.main and HEAD_MAIN or HEAD_OTHER
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", tree, "TOPLEFT", 0, -y0)
			head:SetSize(width, size + 4)
			head.square:ClearAllPoints()
			head.square:SetPoint("LEFT", head, "LEFT", 0, 0)
			head.square:SetSize(size, size)
			head.name:ClearAllPoints()
			head.name:SetPoint("LEFT", head.square, "RIGHT", 10, 0)
			head.name:SetWidth(math.max(20, width - size - 70))
			head.count:ClearAllPoints()
			head.count:SetPoint("RIGHT", head, "RIGHT", 0, 0)
			y0 = y0 + size + 12
		end
		tree:ClearAllPoints()
		tree:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
		tree:SetSize(width, y0)
		return y0
	end
	for branch = 1, 3 do
		local head, size = tree.heads[branch], branch == data.main and HEAD_MAIN or HEAD_OTHER
		local wide = math.max(40, columns[branch] * step + TREE_GAP - 8)
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", tree, "TOPLEFT", left[branch], 0)
		head:SetSize(wide, headHigh)
		head.square:ClearAllPoints()
		head.square:SetPoint("LEFT", head, "LEFT", 0, 0)
		head.square:SetSize(size, size)
		head.name:ClearAllPoints()
		head.name:SetPoint("BOTTOMLEFT", head.square, "RIGHT", 6, 1)
		head.name:SetWidth(math.max(20, wide - size - 6))
		head.count:ClearAllPoints()
		head.count:SetPoint("TOPLEFT", head.square, "RIGHT", 6, -1)
	end
	local top = headHigh + 8
	for _, button in ipairs(tree.buttons) do
		local node = button:IsShown() and button.node
		if node then
			button:SetSize(cell, cell)
			-- (its rank on the corner, as the game draws it, when the squares stand apart enough; else inside it)
			local apart = step - cell >= 10
			button.rank:ClearAllPoints()
			button.rank:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", apart and 4 or -1, apart and -4 or 1)
			-- (squares too small for their rank: the colour says it is taken, its tooltip says how far)
			button.rank:SetShown(cell >= 26 and button.rank:GetText() ~= "")
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", tree, "TOPLEFT", left[node.branch] + (node.column - 1) * step, -(top + (node.tier - 1) * step))
		end
	end
	local high = top + tiers * step
	tree:ClearAllPoints()
	tree:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
	tree:SetSize(width, high)
	return high
end

-- The whole tree in its own window beside the sheet (the window maker's "sheet": beside its owner, as tall as it), at
-- the size of the game's talent window: opened with the Talents page, closed with it. The page keeps the branches. One
-- window for your sheet and the inspection's: it belongs to the page that opened it last (big.page).
local big
local function BigTree()
	if big then return big end
	-- (at first as wide as the tree at the game's size: three branches of four columns; then as you leave it)
	big = Skin.Window({ kind = "sheet", name = "WandererOutfitsTalentTree", title = L.TALENTS, key = "outfitsTalentTree",
		width = 12 * TREE_STEP_MOST + 2 * TREE_GAP + 40, height = 520, minWidth = 460, minHeight = 380,
		maxWidth = 12 * TREE_STEP_WIDE + 2 * TREE_GAP + 40, maxHeight = 1000,
		Build = function(self)
			self.view = CreateFrame("Frame", nil, self)
			self.view:SetPoint("TOPLEFT", self, "TOPLEFT", self.margin, -self.bodyTop)
			self.view:SetSize(10, 10)
			TreeView(self, self.view)
		end,
		Layout = function(self, width, height)
			if self.tree and self.tree.data then PlaceTree(self.tree, self.view, 0, width - self.margin * 2, height - self.bodyTop - self.margin) end
		end })
	return big
end
local function CloseBigTree(page)
	page.bigKey = nil
	if big and big.page == page then big:Hide() end
end
local function ShowBigTree(page, data, who)
	local window = BigTree()
	-- (opened when the page is first shown or the person changes: a tree you closed stays closed on later draws)
	local key = who and who.guid or "player"
	local opens = page.bigKey ~= key
	if opens then page.bigKey, window.page = key, page end
	-- (it stands beside the other sheet now: not this page's to draw)
	if window.page ~= page then return end
	FillTree(window.tree, data, false)
	if window.title then window.title:SetText(who and who.name and L.TALENTS_OF:format(who.name) or L.TALENTS) end
	if opens then window:Open(page:GetParent()) end
	window:Layout(window:GetWidth(), window:GetHeight())
end
ns.TalentTreeWindow = function() return big end -- (tests)

-- Every line placed for the page's width: the values' columns as wide as their widest, the words the rest.
local function Layout(page)
	local width = math.max(60, (page.width or 300) - BAR_ROOM)
	local child = page.child
	local columns, valuesWidth = {}, 0
	for _, item in ipairs(page.items) do
		if item.kind == "row" and not item.head then
			for index, text in ipairs(item.values) do
				columns[index] = math.max(columns[index] or VALUE_LEAST, math.ceil(U.Measure(text, "GetStringWidth", 40)))
			end
		end
	end
	for _, column in ipairs(columns) do valuesWidth = valuesWidth + column + GAP end
	local above = #columns > 1 and width - valuesWidth < LABEL_LEAST
	local y = 0
	local function Place(text, x, wide)
		text:ClearAllPoints()
		text:SetPoint("TOPLEFT", child, "TOPLEFT", x, -y)
		text:SetWidth(wide)
		return math.max(ROW - 4, math.ceil(U.Measure(text, "GetStringHeight", 14)))
	end
	for index, item in ipairs(page.items) do
		if item.kind == "caps" then
			if index > 1 then y = y + 12 end
			y = y + Place(item.text, 0, width) + 6
		elseif item.kind == "note" then
			if index > 1 then y = y + 6 end
			y = y + Place(item.text, 0, width) + 6
		elseif item.kind == "row" then
			local high = 0
			if not item.head then
				high = Place(item.label, 0, above and width or math.max(40, width - valuesWidth))
				if above then y, high = y + high + 2, 0 end
			end
			local right = width
			for column = #item.values, 1, -1 do
				local text, wide = item.values[column], columns[column] or VALUE_LEAST
				text:ClearAllPoints()
				text:SetPoint("TOPRIGHT", child, "TOPLEFT", right, -y)
				text:SetWidth(item.head and math.ceil(U.Measure(text, "GetStringWidth", 40)) + 2 or wide)
				right = right - wide - GAP
			end
			y = y + math.max(ROW, high) + 4
		elseif item.kind == "sources" then
			local bar = page.sources
			y = y + 4
			bar:ClearAllPoints()
			bar:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
			bar:SetSize(width, SOURCE_HEIGHT)
			local x = 0
			for at, piece in ipairs(bar.pieces) do
				local share = at <= #item.legend and piece.share or 0
				piece:ClearAllPoints()
				piece:SetPoint("TOPLEFT", bar, "TOPLEFT", x, 0)
				piece:SetSize(math.max(0.001, width * share), SOURCE_HEIGHT)
				piece:SetShown(share > 0)
				x = x + width * share
			end
			y = y + SOURCE_HEIGHT + 8
			-- (the names under it, side by side, wrapping)
			local x2, lineHigh, before = 0, 0, SWATCH + 6
			for at, swatch in ipairs(bar.swatches) do
				local text = item.legend[at]
				swatch:SetShown(text ~= nil)
				if text then
					local wide = math.ceil(U.Measure(text, "GetStringWidth", 60))
					if x2 > 0 and x2 + before + wide > width then x2, y = 0, y + lineHigh + 4 end
					text:ClearAllPoints()
					text:SetPoint("TOPLEFT", child, "TOPLEFT", x2 + before, -y)
					text:SetWidth(math.min(width - before, wide + 2))
					swatch:ClearAllPoints()
					swatch:SetPoint("RIGHT", text, "LEFT", -6, 0)
					lineHigh = math.max(lineHigh, math.ceil(U.Measure(text, "GetStringHeight", 12)))
					x2 = x2 + before + wide + 16
				end
			end
			y = y + lineHigh + 8
		elseif item.kind == "tree" then
			if index > 1 then y = y + 10 end
			y = y + PlaceTree(item.tree, child, y, width) + 6
		elseif item.kind == "branch" then
			if index > 1 then y = y + 10 end
			local pointsWide = math.max(30, math.ceil(U.Measure(item.points, "GetStringWidth", 20)))
			local high = Place(item.name, 0, width - pointsWide - GAP)
			item.points:ClearAllPoints()
			item.points:SetPoint("TOPRIGHT", child, "TOPLEFT", width, -y)
			item.points:SetWidth(pointsWide)
			y = y + high + 4
			item.line:ClearAllPoints()
			item.line:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
			item.line:SetWidth(width)
			y = y + 8
			if item.keys:GetText() ~= "" then y = y + Place(item.keys, 0, width) + 2 end
		end
	end
	if page.wantLoading then page.loading:Start(page.wantLoading) else page.loading:Stop() end
	page.scroll:SetTotal(y, page.room)
end

-- The page's size (PlaceSheet): its view between its search and its buttons, its lines laid again.
local function Fit(page, width, height)
	page.width = width
	page.scroll:ClearAllPoints()
	page.scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(page.above or 0))
	page.scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, page.below or 0)
	page.room = math.max(1, height - (page.above or 0) - (page.below or 0))
	if page.search then page.search:SetWidth(math.max(80, width - BAR_ROOM)) end
	Layout(page)
end

local function MakeFlow(window, key)
	local page = ns.SheetMakePage(window, key)
	page.scroll = Skin.Scroller(page, { inside = true })
	page.child = page.scroll.canvas
	-- (a controller reaches it: its right stick scrolls it then)
	page.scroll:EnableMouse(true)
	page.scroll.padTip = true
	page.texts, page.lines, page.items, page.used = {}, {}, {}, 0
	page.sources = CreateFrame("Frame", nil, page.child)
	page.sources.pieces, page.sources.swatches = {}, {}
	for index = 1, #SOURCES do
		page.sources.pieces[index] = page.sources:CreateTexture(nil, "ARTWORK")
		page.sources.swatches[index] = page.sources:CreateTexture(nil, "ARTWORK")
		page.sources.swatches[index]:SetSize(SWATCH, SWATCH)
	end
	page.sources:Hide()
	page.loading = Skin.Loading(page)
	page.loading:SetPoint("TOPLEFT", page, "TOPLEFT", 10, -70)
	page.loading:SetPoint("TOPRIGHT", page, "TOPRIGHT", -10, -70)
	page.Fit = Fit
	return page
end

local function Foot(page, onClick)
	page.below = FOOT
	page.button = Skin.SmallButton(page, "", onClick)
	page.button:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
	return page.button
end


-- The pages ---------------------------------------------------------------------------------------------------------

-- The characteristics of another player: those of their pieces added up, beside yours.
local function Sum(gear)
	local out = {}
	for slot = 1, 19 do
		local link = gear and gear[slot]
		if link then
			for key, value in pairs(U.ItemStats(link)) do
				value = Clean(value)
				if type(value) == "number" then out[key] = (out[key] or 0) + value end
			end
		end
	end
	return out
end

local function DrawCompared(page, who)
	Begin(page)
	-- (their pieces not read yet: the game's answer on its way)
	if who and not who.readAt and not who.noAnswer then
		Loading(page, L.LOADING_GEAR)
		return Layout(page)
	end
	-- (none of their pieces: said, never a column of zeros)
	if not next(who.gear or {}) then
		Note(page, who.readAt and L.STATS_NONE or L.STATE_LATER)
		return Layout(page)
	end
	Note(page, L.STATS_NOTE_THEM)
	Names(page, who)
	local theirs, mine = Sum(who.gear), Sum(U.WornLinks("player"))
	local keys, seen = {}, {}
	for _, key in ipairs(FIRST_STATS) do
		if (theirs[key] or mine[key]) and Clean(rawget(_G, key)) then keys[#keys + 1], seen[key] = key, true end
	end
	local rest = {}
	for _, list in ipairs({ theirs, mine }) do
		for key in pairs(list) do
			if not seen[key] and type(rawget(_G, key)) == "string" then rest[#rest + 1], seen[key] = key, true end
		end
	end
	table.sort(rest, function(a, b) return rawget(_G, a) < rawget(_G, b) end)
	for _, key in ipairs(rest) do keys[#keys + 1] = key end
	local function Shown(value, key)
		if not value or value == 0 then return "0" end
		return (key == "RESISTANCE0_NAME" and "" or "+") .. U.Thousands(value)
	end
	for _, key in ipairs(keys) do Row(page, rawget(_G, key), { { Shown(theirs[key], key) }, { Shown(mine[key], key) } }) end
	if not keys[1] then Note(page, L.STATS_NONE) end
	Layout(page)
end

-- The two figures of a statistic (theirs, yours), the greater in gold; yours alone on your own sheet.
local function Pair(who, id)
	local mine, mineValue = Figure(Mine(id))
	if not who then return { { mine } } end
	local theirs, theirsValue = Figure(Theirs(who, id))
	if not who.stats then theirs = Waiting(who) and "..." or "--" end
	local higher = theirsValue and mineValue and theirsValue ~= mineValue
	return { { theirs, higher and theirsValue > mineValue and "gold" or "text" }, { mine, higher and mineValue > theirsValue and "gold" or "text" } }
end

local function DrawWealth(page, who)
	Begin(page)
	if who and not who.stats and Waiting(who) then
		Loading(page, L.LOADING_STATS)
		return Layout(page)
	end
	if who then Note(page, StateWords(who), "soft") end
	Names(page, who)
	for _, group in ipairs(WEALTH) do
		Caps(page, L[group.words])
		for _, id in ipairs(group.ids) do
			local name = StatName(id)
			if name then Row(page, name, Pair(who, id)) end
		end
		-- (your gold on you now: yours only, the game gives no one else's)
		if not who and group.words == "WEALTH_FORTUNE" then Row(page, L.WEALTH_ON_YOU, { { U.Coins(Clean(Safe(GetMoney)) or 0) } }) end
	end
	-- Where the gold comes from, for the player the page is about.
	local shares, total = {}, 0
	for _, source in ipairs(SOURCES) do
		local _, value = Figure(who and Theirs(who, source.id) or (not who and Mine(source.id)) or nil)
		value = value or 0
		if value > 0 then shares[#shares + 1] = { words = L[source.words], role = source.role, value = value } end
		total = total + value
	end
	if total > 0 then
		Caps(page, who and L.WEALTH_SOURCES_THEM or L.WEALTH_SOURCES_YOU)
		local first
		for _, share in ipairs(shares) do
			share.share = share.value / total
			if not first or share.share > first.share then first = share end
		end
		Sources(page, shares)
		Note(page, (who and L.WEALTH_MAIN_THEM or L.WEALTH_MAIN_YOU):format(first.words, math.floor(first.share * 100 + 0.5)), "soft")
	end
	Note(page, who and L.WEALTH_NOTE_THEM or L.WEALTH_NOTE_YOU)
	Layout(page)
end

local function DrawRecords(page, who)
	Begin(page)
	if who and not who.stats and Waiting(who) then
		Loading(page, L.LOADING_STATS)
		return Layout(page)
	end
	if who then Note(page, StateWords(who), "soft") end
	Names(page, who)
	local query = U.Fold(page.search and strtrim(page.search:GetText() or "") or "")
	local shown = 0
	for _, id in ipairs(RECORDS) do
		local name = StatName(id)
		if name and U.Matches(name, query, true) then
			Row(page, name, Pair(who, id))
			shown = shown + 1
		end
	end
	if shown == 0 then Note(page, L.RECORDS_NONE) end
	Layout(page)
end

-- The Training module, there and awake (its own switch; one from before it had none).
local function Calculator()
	local settings = W.Settings("training")
	return settings and settings.enabled ~= false and rawget(_G, "WandererTraining") or nil
end

local function DrawTalents(page, who)
	Begin(page)
	local talents = who and who.talents or (not who and W.UnitTalents("player")) or nil
	-- (the whole tree when it was read: theirs at the inspection, yours now; else the branches' bars)
	local data = who and who.tree or (not who and W.UnitTalentTree("player")) or nil
	-- (nothing of this player's to draw: the tree beside, another's, goes)
	if not data then CloseBigTree(page) end
	if data then
		Tree(page, data)
		if page:IsVisible() then ShowBigTree(page, data, who) end
	elseif talents then
		local main
		for index, branch in ipairs(talents) do
			if branch.points > 0 and (not main or branch.points > talents[main].points) then main = index end
		end
		for index, branch in ipairs(talents) do Branch(page, branch, index == main) end
	elseif who and ((not who.readAt and not who.noAnswer) or who.talentsPending) then
		-- (the game's answer, or their talents after it, still on their way: said, never "none" too soon)
		Loading(page, L.LOADING_TALENTS)
	else
		Note(page, L.TALENTS_NONE)
	end
	-- Your calculator (the Training module): theirs copied into it when of your class, yours shown.
	local training, button = Calculator(), page.button
	if who then
		local can = training and training.CanCopy and who.unit and talents and Clean(Safe(UnitGUID, who.unit)) == who.guid and training.CanCopy(who.unit)
		button:SetLabel(L.TALENTS_COPY)
		button:SetShown(can and true or false)
	else
		button:SetLabel(L.TALENTS_OPEN)
		button:SetShown(training ~= nil and training.OpenTalents ~= nil)
	end
	Layout(page)
end

-- The pages of the window (window.inspect: the inspection's, with the characteristics of their pieces).
function ns.ProfilePages(window)
	if window.inspect then MakeFlow(window, "stats").Draw = DrawCompared end
	local talents = MakeFlow(window, "talents")
	talents.Draw = DrawTalents
	-- (another page, or the sheet closed: the tree beside it goes)
	talents:HookScript("OnHide", CloseBigTree)
	local copy = Foot(talents, function()
		local training = Calculator()
		if not training then return end
		if window.other then
			if not (window.other.unit and training.CopyTalents and training.CopyTalents(window.other.unit)) then ns.SheetSay(window, L.TALENTS_COPY_FAILED) end
		elseif training.OpenTalents then
			training.OpenTalents()
		end
	end)
	Skin.Tooltip(copy, function() return window.other and L.TALENTS_COPY_DESC or L.TALENTS_OPEN_DESC end, "ANCHOR_TOP")
	MakeFlow(window, "wealth").Draw = DrawWealth
	local records = MakeFlow(window, "records")
	records.Draw = DrawRecords
	records.above = SEARCH
	records.search = Skin.CreateInput(records, nil, 40, { hint = L.RECORDS_SEARCH, onChange = function() if records:IsShown() then DrawRecords(records, window.other) end end })
	records.search:SetPoint("TOPLEFT", records, "TOPLEFT", 0, 0)
	-- (yours: every statistic of the game, the drawer's page beside the sheet)
	if not window.inspect then
		Foot(records, function() ns.SideToggle("stats") end):SetLabel(L.RECORDS_ALL)
	end
end

-- The page shown drawn again (its figures read anew).
function ns.ProfileDraw(window)
	for _, page in pairs(window.sidePages) do
		if page.Draw and page:IsShown() then page:Draw(window.other) end
	end
end
