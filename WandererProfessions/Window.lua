local ADDON, ns = ...
local L = ns.L

-- The workbench: the game's profession window stays open out of sight as the source of everything, this one
-- is drawn in its place. A rail of your professions, the recipes (a list or a wall of icons), the stage with
-- the chosen one (big, its skill colors, its reagents as cards), the next crafts worth doing and the queue.
-- Nothing is ever made without a click. Everything of the game is read or asked through its API; its window only
-- gets moved aside (Skin.AsideGameWindow), the "game window" button brings it back.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local WIDTH, HEIGHT = 920, 600 -- (its first size)
-- (the least and the greatest it is drawn to; the least height: TOP, the stage with its cards at their least step on two
-- columns, 502, and a margin of 22: lower, the queue would stand on the window's edge)
local WIDTH_LEAST, HEIGHT_LEAST, WIDTH_MOST, HEIGHT_MOST = 840, 590, 1500, 680
local LIST_LEAST, LIST_MOST = 230, 440 -- (the list's width: a third of what is left, between these)
local TOP = 66 -- (under the heading)
local GAME_TOP = 58 -- (the game look: the heading on the line of the cog, its bar and next rank under it)
local GAME_HEADING = 6 -- (the game look: the heading's top, in the invisible title's place)
local RAIL, RAIL_ROW = 48, 62
local LIST_WIDTH = 270 -- (the list's width at the first size)
local LIST_TOP = 80 -- (the search, the two switches, the skill to look at)
local ROW_HEIGHT, HEADER_HEIGHT = 44, 24
local CELL, MAX_CELLS = 48, 10 -- (a cell of the wall of icons at its least, the width left shared between them; as many to a row as the list's width holds, up to these)
local MAX_PROFESSIONS = 7
local STAGE_GAP = 14
local HERO_HEIGHT, PLATE = 160, 96
local CARD_HEIGHT, MAX_CARDS = 42, 8 -- (a reagent's card, its step down the stage at the first size, and as many as are shown)
local CARD_LEAST, CARD_MOST = 38, 54 -- (that step, down and up)
local MAX_SUGGEST = 3 -- (the crafts that help now, on one line: as many as the model gives)
local TREE_ROW = 21
local TREE_LEAST = 12 -- (a deep tree: its rows drawn closer, down to this height; more rows than that fit go by pages)
local HIGHEST_SKILL = 300
local PAGE_BUTTON, PAGE_BUTTON_LEAST = 46, 34
local READ_MOST = 5 -- seconds a profession just opened may take to give its recipes
local MAX_AMOUNT = 999 -- (what the amount's box holds)
local SKILL_COLORS = ns.SKILL_COLORS
local GOLD = Skin and Skin.COLORS.gold
-- (the game look drawn: the game's own rows, headers and pictures)
local function GameLook() return Skin.GameWindows() end
local function Grown(size) return math.floor(size * math.max(1, Skin.TextScale()) + 0.5) end -- (with the words chosen)
-- (the game look: the name in the game's bar, everything as much higher, the window as much less tall)
local function Top() return GameLook() and GAME_TOP or TOP + Grown(34) - 34 end
local function Height() return HEIGHT - (TOP - Top()) end
local SKILL_WORDS = { red = "COLOR_RED", orange = "COLOR_ORANGE", yellow = "COLOR_YELLOW", green = "COLOR_GREEN", grey = "COLOR_GREY" }
local SKILL_TONES = { red = "red", orange = "gold", yellow = "gold", green = "green", grey = "grey" }
local CONFIDENCE = { read = { "CHIP_READ", "CHIP_READ_DESC", "green" }, data = { "CHIP_DATA", "CHIP_DATA_DESC", "blue" },
	unknown = { "CHIP_UNKNOWN", "CHIP_UNKNOWN_DESC", "grey" } }

local window, ui
local current -- the skill line shown
local openedAt -- (when the profession open in the game was: its recipes may take a moment)
local picked = {} -- skill line -> the recipe chosen
local picker -- (the enchant's item picker, made on first use further down)
local query, onlyCan, asGrid = "", false, false
local amount = 1
local offset = 0
local entries = {}
local atBench = false -- a profession of yours open in the game
local pending -- a profession asked to open, on its way (the game closes the former one first)
local leaving = false -- (the window hidden because the game's closed)
local swap -- (Skin.Swap: the game's window and ours, made in Init)
local modelFailed, modelItem
local showTree = false

-- (the heading's buttons: where every window of the family has its "game window" button, left of the "?" and the cog;
-- level with the cog in the game look)
local function ButtonTop() return GameLook() and -3 or 2 - ui.margin end
local function HeadButtons() return GameLook() and 80 or ui.margin + 54 end

local function Replaces()
	return ns.Settings().replace and true or false
end

local function Paint(text, color)
	if color then text:SetTextColor(color[1], color[2], color[3]) end
end

local function LinkOf(item) return item and select(2, U.ItemInfo(item)) end

-- What a recipe shows under the mouse: the item it makes, else the recipe itself.
local function RecipeThing(recipe)
	return recipe and (recipe.item or (recipe.id and "spell:" .. recipe.id)) or nil
end
local function RecipeTip(self) return RecipeThing(self.recipe) end

-- The game's modified clicks on an item: Shift links it in the chat, Ctrl tries it on; true when done.
local ItemClick = U and U.ItemClick

local function Quality(item) return item and U.ItemQuality(item) end

-- A recipe in the chat: the game's link of the recipe, else what it makes, else its spell (an enchant).
local function RecipeLink(recipe)
	local trade = C_TradeSkillUI
	local link = trade and trade.GetRecipeLink and U.Clean(U.Safe(trade.GetRecipeLink, recipe.id))
	if type(link) == "string" and link ~= "" then return link end
	link = LinkOf(recipe.item)
	if link then return link end
	local spellLink = (C_Spell and C_Spell.GetSpellLink) or _G.GetSpellLink
	link = spellLink and recipe.id and U.Clean(U.Safe(spellLink, recipe.id))
	return type(link) == "string" and link ~= "" and link or nil
end

-- The chosen recipe (first time here: what helps now, or the first one you know).
-- The item chosen to receive each enchant (its GUID), by recipe, for this session.
local targets = {}

local function Selected()
	local recipe = picked[current] and ns.FindRecipe(current, picked[current])
	if recipe then return recipe end
	local top = ns.Suggestions(current)[1]
	recipe = top and top.recipe or (ns.Recipes(current) or {})[1]
	picked[current] = recipe and recipe.id
	return recipe
end

-- The list -----------------------------------------------------------------------------------------------------

local function Passes(recipe)
	if onlyCan and not (recipe.learned and ns.CanMake(recipe) > 0) then return false end
	if query == "" then return true end
	local folded = U.Fold(query)
	if U.Matches(recipe.name, folded, true) then return true end
	for _, reagent in ipairs(recipe.reagents) do
		local name = U.ItemName(reagent.id)
		if name and U.Matches(name, folded, true) then return true end
	end
	return false
end

-- Headers and rows (or rows of cells) as they read, top to bottom. The recipes to learn close the list, folded.
local function Entries()
	local out = {}
	local passing = {}
	local toLearn = 0
	for _, recipe in ipairs(ns.Recipes(current) or {}) do
		if Passes(recipe) then
			passing[#passing + 1] = recipe
			if not recipe.learned then toLearn = toLearn + 1 end
		end
	end
	local closed = query == "" and ns.DB().folded.toLearn ~= false
	local group, row
	for _, recipe in ipairs(passing) do
		local key = recipe.learned and recipe.category or "toLearn"
		if key ~= group then
			group, row = key, nil
			if recipe.learned then
				out[#out + 1] = { header = recipe.category }
			else
				out[#out + 1] = { header = L.GROUP_TO_LEARN:format(toLearn), fold = true, closed = closed }
			end
		end
		if recipe.learned or not closed then
			if asGrid then
				if not row or #row.cells >= (ui.perRow or 5) then
					row = { cells = {} }
					out[#out + 1] = row
				end
				row.cells[#row.cells + 1] = recipe
			else
				out[#out + 1] = { recipe = recipe }
			end
		end
	end
	return out
end

local function ChooseRecipe(recipe, button)
	if button == "LeftButton" and IsShiftKeyDown() then
		local link = RecipeLink(recipe)
		if link then U.ChatInsert(link) end
		return
	end
	picked[current] = recipe.id
	amount = 1
	Skin.Play("click")
	ns.Draw()
end

local function NewHeader(parent)
	local header = CreateFrame("Button", nil, parent)
	header:SetHeight(HEADER_HEIGHT)
	header.chevron = Skin.Glyph(header, "chevron", 10)
	header.chevron:SetPoint("LEFT", 2, 0)
	header.text = Skin.Text(header, "GameTooltipTextSmall", "kicker")
	header.text:SetPoint("LEFT", 4, -1)
	header.text:SetPoint("RIGHT", -4, -1)
	header.text:SetJustifyH("LEFT")
	header.text:SetWordWrap(false)
	Skin.Tooltip(header, function(self) return Skin.WholeTip(self.text, nil, self) end)
	-- (the game look: the game's own list header, its ground and its gold words, as on its skills)
	if GameLook() then
		header.ground = header:CreateTexture(nil, "BACKGROUND")
		header.ground:SetAllPoints()
		header.game = Skin.GameAtlas(header.ground, "common-button-list-collapseExpand")
		header.ground:SetShown(header.game)
		if _G.GameFontNormal then header.text:SetFontObject(Skin.FontFor("GameFontNormal")) end
	end
	header:SetScript("OnClick", function(self)
		if not self.fold then return end
		ns.DB().folded.toLearn = not self.closed
		Skin.Play("click")
		ns.Draw()
	end)
	return header
end

local function NewRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_HEIGHT - 2)
	row:RegisterForClicks("LeftButtonUp")
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	row.icon = Skin.Icon(row, 36)
	row.icon:SetPoint("LEFT", 3, 0)
	row.icon:EnableMouse(false)
	row.count = Skin.Text(row.icon, "NumberFontNormal", "text")
	row.count:SetPoint("BOTTOMRIGHT", -2, 2)
	row.name = Skin.Text(row, "GameTooltipText", "text")
	row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -3)
	row.name:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -6)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.bar = Skin.ProgressLine(row, 3)
	row.bar:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 5)
	row.bar:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -10, 8)
	row.note = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.note:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 2)
	row:SetScript("OnEnter", function(self)
		if not self.chosen then Skin.HoverTint(self.ground) end
	end)
	row:SetScript("OnLeave", function(self) if not self.chosen then self.ground:SetColorTexture(0, 0, 0, 0) end end)
	row:SetScript("OnClick", function(self, button) ChooseRecipe(self.recipe, button) end)
	-- (what it makes, else the recipe itself: the game's own tooltip, as on the wall of icons)
	Skin.ItemTooltip(row, RecipeTip, "ANCHOR_RIGHT")
	return row
end

local function FillRow(row, recipe, chosen, rank)
	row.recipe, row.chosen = recipe, chosen
	if chosen then Skin.ChosenTint(row.ground) else row.ground:SetColorTexture(0, 0, 0, 0) end
	local can = recipe.learned and ns.CanMake(recipe) or 0
	row.icon:Set(recipe.icon, Quality(recipe.item))
	row.icon.texture:SetDesaturated(can == 0)
	row.count:SetText(can > 0 and can or "")
	row.name:SetText(recipe.name)
	local color = recipe.learned and SKILL_COLORS[ns.Color(recipe, rank)]
	Paint(row.name, color or SKILL_COLORS.grey)
	row.bar:SetShown(recipe.learned)
	row.note:SetShown(not recipe.learned)
	if recipe.learned then row.bar:Set(ns.Share(recipe)) else row.note:SetText(L.NOTE_TO_LEARN) end
end

local function NewGrid(parent)
	local grid = CreateFrame("Frame", nil, parent)
	grid.cells = {}
	for index = 1, MAX_CELLS do
		local cell = CreateFrame("Button", nil, grid)
		cell.icon = Skin.Icon(cell, CELL - 3)
		cell.icon:SetAllPoints()
		cell.icon:EnableMouse(false)
		cell.count = Skin.Text(cell.icon, "NumberFontNormal", "text")
		cell.count:SetPoint("BOTTOMRIGHT", -3, 3)
		cell:SetScript("OnClick", function(self, button) ChooseRecipe(self.recipe, button) end)
		-- (what it makes, else the recipe itself: the game's own tooltip, as on the stage)
		Skin.ItemTooltip(cell, RecipeTip, "ANCHOR_RIGHT")
		grid.cells[index] = cell
	end
	return grid
end

local function FillGrid(grid, recipes, chosenId, rank)
	local size = ui.m.cell
	grid:SetHeight(size)
	for index, cell in ipairs(grid.cells) do
		cell:SetSize(size - 3, size - 3)
		cell:SetPoint("TOPLEFT", (index - 1) * size, 0)
		local recipe = recipes[index]
		cell:SetShown(recipe ~= nil)
		if recipe then
			cell.recipe = recipe
			local can = recipe.learned and ns.CanMake(recipe) or 0
			cell.icon:Set(recipe.icon, Quality(recipe.item))
			cell.icon.texture:SetDesaturated(can == 0)
			cell.count:SetText(can > 0 and can or "")
			-- (the edge in the skill's color, as the list's names: the chosen one in gold)
			local color = recipe.learned and SKILL_COLORS[ns.Color(recipe, rank)]
			if recipe.id == chosenId then
				cell.icon.edges.Color(GOLD[1], GOLD[2], GOLD[3], 1)
			elseif color then
				cell.icon.edges.Color(color[1], color[2], color[3], 0.9)
			end
		end
	end
end

local function Pooled(pool, used, make)
	used = used + 1
	local frame = pool[used]
	if not frame then
		frame = make(ui.rows)
		pool[used] = frame
	end
	frame:ClearAllPoints()
	frame:Show()
	return frame, used
end

local function HideFrom(pool, used)
	for index = used + 1, #pool do pool[index]:Hide() end
end

local function LineHeight(entry) return entry.header and HEADER_HEIGHT or entry.cells and ui.m.cell or ROW_HEIGHT end

local function DrawList(recipe)
	entries = Entries()
	local room = ui.rows:GetHeight()
	-- (at the farthest, the last line stands at the foot: counted from the end, by the lines' own heights)
	local most, left = #entries, room
	while most > 0 and left >= LineHeight(entries[most]) do
		left = left - LineHeight(entries[most])
		most = most - 1
	end
	offset = math.max(0, math.min(offset, most))
	local profession = ns.Profession(current, true)
	local rank = profession and profession.rank
	local chosen = recipe and recipe.id
	local headers, rows, grids, shown, y = 0, 0, 0, 0, 0
	-- (what the lines leave of the room goes to the rows, so the list fills down to its foot)
	local used, plain = 0, 0
	for index = offset + 1, #entries do
		local entry = entries[index]
		local height = LineHeight(entry)
		if used + height > room then break end
		used = used + height
		if not (entry.header or entry.cells) then plain = plain + 1 end
	end
	local extra = plain > 0 and math.min(12, math.floor((room - used) / plain)) or 0
	local place = function(frame, height)
		frame:SetPoint("TOPLEFT", ui.rows, "TOPLEFT", 0, -y)
		frame:SetPoint("TOPRIGHT", ui.rows, "TOPRIGHT", 0, -y)
		y = y + height
	end
	for index = offset + 1, #entries do
		local entry = entries[index]
		local height = LineHeight(entry) + (entry.recipe and extra or 0)
		if y + height > room then break end
		shown = shown + 1
		if entry.header then
			local frame
			frame, headers = Pooled(ui.headerPool, headers, NewHeader)
			place(frame, height)
			-- (the game look: its headers written as they are, a plus or a minus for the folded one)
			frame.text:SetText(frame.game and entry.header or U.Upper(entry.header))
			frame.fold, frame.closed = entry.fold, entry.closed
			frame.chevron:SetShown(entry.fold or false)
			-- (the game look: the game's own plus and minus; else Wanderer's chevron)
			if not (frame.game and Skin.FoldSign(frame.chevron, entry.closed)) then
				Skin.SetGlyph(frame.chevron, entry.closed and "chevron" or "down")
			end
			frame.text:SetPoint("LEFT", entry.fold and 16 or 4, -1)
		elseif entry.cells then
			local frame
			frame, grids = Pooled(ui.gridPool, grids, NewGrid)
			place(frame, height)
			FillGrid(frame, entry.cells, chosen, rank)
		else
			local frame
			frame, rows = Pooled(ui.rowPool, rows, NewRow)
			frame:SetHeight(height - 2)
			place(frame, height)
			FillRow(frame, entry.recipe, entry.recipe.id == chosen, rank)
		end
	end
	HideFrom(ui.headerPool, headers)
	HideFrom(ui.rowPool, rows)
	HideFrom(ui.gridPool, grids)
	ui.scroll:Set(#entries, shown, offset)
	ui.nothing:SetShown(#entries == 0 and ns.Recipes(current) ~= nil)
end

-- The rail -----------------------------------------------------------------------------------------------------

-- asked: its button was pressed to open it in the game (what the game refuses in a fight is said then).
local function PickProfession(line, asked)
	ns.SetPage(nil)
	if line ~= current then
		current, offset, amount = line, 0, 1
		ns.SetPreviewRank(nil)
		ns.DB().last = line
		Skin.Play("click")
	end
	if line ~= ns.LiveLine() then
		if ns.OpenProfession(line) then
			pending = line
			C_Timer.After(1, function()
				if pending ~= line then return end
				pending = nil
				ns.Draw()
			end)
		elseif asked and InCombatLockdown() then
			W.Print(L.NOT_IN_FIGHT)
		end
	end
	ns.Draw()
end

ns.PickProfession = PickProfession

-- Forgetting a profession: a card of one row (right click on its icon, or the heading's "..."), then the question.
local function AskForget(known)
	local text = L.FORGET_ASK:format(known.name) .. "\n\n" .. Skin.Colorize(L.FORGET_LOST:format(known.rank or 0), "bad")
	Skin.Ask(text, function()
		if not ns.Forget(known.line) then W.Print(InCombatLockdown() and L.NOT_IN_FIGHT or L.FORGET_REFUSED) end
	end)
end

local function ProfessionCard(owner, known, atCursor)
	if not ns.CanForget(known) then return end
	Skin.ActionCard(owner, { title = known.name, atCursor = atCursor, rows = {
		{ text = L.FORGET, glyph = "close", role = "bad", onClick = function() AskForget(known) end } } })
end

ns.ForgetCard = ProfessionCard

local function RailButton(index)
	local button = ui.rail[index]
	if button then return button end
	button = CreateFrame("Button", nil, window)
	button:SetSize(RAIL, RAIL_ROW - 4)
	button:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin, -Top() - (index - 1) * RAIL_ROW)
	button.icon = Skin.RoundPortrait(button, 40)
	button.icon:SetPoint("TOP", 0, -2)
	button.rank = Skin.Text(button, "GameTooltipTextSmall", "soft")
	button.rank:SetPoint("TOP", button.icon, "BOTTOM", 0, -2)
	button.mark = Skin.Rule(button, true, 1)
	button.mark:SetPoint("TOPLEFT", -4, -4)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnClick", function(self, mouse)
		if mouse == "RightButton" then return ProfessionCard(self, self.profession, true) end
		PickProfession(self.profession.line)
	end)
	Skin.Tooltip(button, function()
		local known = button.profession
		return known and { known.name, L.SKILL:format(known.rank, known.most) } or ""
	end, "ANCHOR_RIGHT")
	ui.rail[index] = button
	return button
end

-- The other pages, from the bottom of the rail up.
local function PageButton(key)
	local button = ui.pageButtons[key]
	if button then return button end
	button = CreateFrame("Button", nil, window)
	button:SetSize(RAIL, PAGE_BUTTON - 4)
	button.icon = Skin.RoundPortrait(button, 36)
	button.icon:SetPoint("CENTER")
	button.icon:SetTexture(ns.PAGE_ICONS[key])
	button.mark = Skin.Rule(button, true, 1)
	button.mark:SetPoint("TOPLEFT", -4, -4)
	button.mark:SetPoint("BOTTOMLEFT", -4, 4)
	button:SetScript("OnClick", function()
		if key == "stock" then return ns.ToggleRare() elseif key == "fish" then return ns.ToggleFish() end
		ns.SetPage(ns.CurrentPage() ~= key and key or nil)
		Skin.Play("click")
		ns.Draw()
	end)
	Skin.Tooltip(button, ns.PageTitle(key), "ANCHOR_RIGHT")
	ui.pageButtons[key] = button
	return button
end

-- The pages of the bench, then the merchants' rare stock and the fishing book (windows of their own).
local function RailPages()
	local list = ns.PagesFor(current)
	list[#list + 1] = "stock"
	list[#list + 1] = "fish"
	return list
end

-- How the rail is shared between your professions and the pages under them: { the pages, a page's step, a profession's step }. The pages
-- come closer first, then the professions, whose ranks need the room more.
local function RailSteps(count)
	local pages = RailPages()
	local rows = math.max(1, math.min(count, MAX_PROFESSIONS))
	local room = (U.Clean(U.Safe(window.GetHeight, window)) or Height()) - Top() - ui.margin - 8
	local step = math.max(PAGE_BUTTON_LEAST, math.min(PAGE_BUTTON, math.floor((room - rows * RAIL_ROW) / #pages)))
	return pages, step, math.max(26, math.min(RAIL_ROW, math.floor((room - #pages * step) / rows)))
end

local function DrawPageButtons(list, step)
	for _, button in pairs(ui.pageButtons) do button:Hide() end
	local shown = ns.CurrentPage()
	local stillThere = false
	for index, key in ipairs(list) do
		local button = PageButton(key)
		local here = key == shown
		if here then stillThere = true end
		button:ClearAllPoints()
		button:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", ui.margin, ui.margin + (#list - index) * step)
		button:SetHeight(step - 4)
		button.icon:SetSize(step - 10, step - 10)
		button.icon.ring:SetSize(step - 7, step - 7)
		button.icon:SetDesaturated(not here)
		button:SetAlpha(here and 1 or 0.7)
		button.mark:SetShown(here)
		button:Show()
	end
	if shown and not stillThere then ns.SetPage(nil) end
end

local function DrawRail(list)
	local pages, step, row = RailSteps(#list)
	DrawPageButtons(pages, step)
	-- (closer still: the ranks go, their tooltips keep them)
	local ranks = row >= 42
	local icon = ranks and math.max(22, math.min(40, row - 22)) or row - 6
	for index = 1, MAX_PROFESSIONS do
		local known = list[index]
		if known or ui.rail[index] then
			local button = RailButton(index)
			button:SetShown(known ~= nil)
			button:SetSize(RAIL, row - 4)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin, -Top() - (index - 1) * row)
			button.icon:SetSize(icon, icon)
			button.icon.ring:SetSize(icon + 3, icon + 3)
			if known then
				local here = known.line == current
				button.profession = known
				button.padRight = ns.CanForget(known) or nil -- (the controller's top button: its card)
				button.icon:SetTexture(known.icon)
				button.icon:SetDesaturated(not here)
				local onBench = here and not ns.CurrentPage()
				button:SetAlpha(onBench and 1 or 0.7)
				button.rank:SetText(known.rank)
				button.rank:SetShown(ranks)
				button.mark:SetPoint("BOTTOMLEFT", -4, ranks and 16 or 4)
				button.mark:SetShown(onBench)
			end
		end
	end
end

-- The stage ----------------------------------------------------------------------------------------------------

local function HasPlace(recipe) return recipe.places and recipe.places[1] end

local function BestPlace(recipe)
	local map = C_Map and C_Map.GetBestMapForUnit and U.Clean(U.Safe(C_Map.GetBestMapForUnit, "player"))
	for _, place in ipairs(recipe.places) do
		if place[1] == map then return place end
	end
	return recipe.places[1]
end

-- Where a recipe comes from, in one line. What the game said comes first, the database after.
local function SourceWords(recipe)
	if recipe.learned then return L.SOURCE_KNOWN end
	if recipe.sourceText then return (recipe.sourceText:gsub("|n", " · ")) end
	local name
	if recipe.teaches then
		local label, known = U.ItemLabel(recipe.teaches, ns.Changed)
		name = known and label or nil
	end
	if recipe.kind == "t" then
		return recipe.cost and L.SOURCE_TRAINER_COST:format(U.Coins(recipe.cost)) or L.SOURCE_TRAINER
	elseif recipe.kind == "v" then
		return L.SOURCE_VENDOR
	elseif recipe.kind == "q" then
		return L.SOURCE_QUEST
	elseif recipe.kind == "d" then
		return name and L.SOURCE_DROP_ITEM:format(name) or L.SOURCE_DROP
	end
	return L.SOURCE_UNKNOWN
end

ns.SourceWords = SourceWords -- (the plan's "to learn" words)

-- In order of what matters; those that no longer fit on the line stay out.
local function PlaceChips(chips)
	local last
	local used = 0
	for _, chip in ipairs(chips) do
		if chip:IsShown() then
			local width = chip:GetWidth() or 0
			if used + width > ui.heroRight then
				chip:Hide()
			else
				chip:ClearAllPoints()
				if last then chip:SetPoint("LEFT", last, "RIGHT", 5, 0) else chip:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -7) end
				used, last = used + width + 5, chip
			end
		end
	end
end

local function SpecNeeded(recipe)
	if not recipe.spec or U.Clean(U.Safe(IsPlayerSpell, recipe.spec)) then return nil end
	return U.SpellName(recipe.spec)
end

local function DrawChips(recipe, color)
	if recipe.learned and color then
		local words = L[SKILL_WORDS[color]]
		ui.chipColor:Set(color == "red" and words:format(recipe.orange or 0) or words, SKILL_TONES[color])
	else
		ui.chipColor:Set(nil)
	end
	-- (what you lack to make it, in red and first on the line: an anvil, a forge, a hammer... the game asks, a
	-- specialization; what the line cannot hold is counted, whole under the mouse)
	local needs = recipe.learned and select(2, ns.Unmet(recipe)) or {}
	needs[#needs + 1] = SpecNeeded(recipe)
	local whole = needs[1] and L.CHIP_NEEDS_SPEC:format(table.concat(needs, ", ")) or nil
	ui.chipTools.text:SetWidth(0)
	ui.chipTools:Set(whole, "red")
	ui.chipTools.full = nil
	if whole and ui.chipTools:GetWidth() > ui.heroRight then
		ns.FitNames(ui.chipTools.text, needs, ui.heroRight - 14, function(names) return L.CHIP_NEEDS_SPEC:format(names) end)
		local width = math.min(ui.heroRight, U.Measure(ui.chipTools.text, "GetStringWidth", 40) + 14)
		ui.chipTools.text:SetWidth(width - 14)
		ui.chipTools:SetWidth(width)
		ui.chipTools.full = whole
	end
	ui.chipTools.padTip = whole and ui.chipTools.full ~= nil or nil
	local left = recipe.learned and ns.CooldownLeft(recipe)
	ui.chipWait:Set(left and L.CHIP_COOLDOWN:format(ns.WaitWords(left)) or nil, "blue")
	local favor = not recipe.learned and ns.FavorOf(recipe.id)
	ui.chipFavor:Set(favor and favor.cost and L.CHIP_FAVOR:format(favor.cost) or nil, "gold")
	local bind, armor
	if recipe.item then bind, armor = ns.ItemTraits(recipe.item) end
	local traits = ns.Joined(bind and L[bind], armor)
	ui.chipBind:Set(traits ~= "" and traits or nil, bind == "BIND_PICKUP" and "gold" or "grey")
	ui.chipMade:Set(recipe.made > 1 and L.MAKES:format(recipe.made) or nil)
	local trust = CONFIDENCE[recipe.confidence]
	ui.chipTrust:Set(L[trust[1]], trust[3])
	ui.chipTrust.tip = L[trust[2]]
	PlaceChips({ ui.chipTools, ui.chipColor, ui.chipWait, ui.chipFavor, ui.chipBind, ui.chipMade, ui.chipTrust })
end

-- Who else can make it: the guild when asked (its answer first), and your other characters; as many names as the line
-- holds, all of them in its tooltip.
local function DrawPeople(recipe)
	local names = {}
	for _, who in ipairs(ns.KnownBy(recipe.line, recipe.id)) do names[#names + 1] = who.name end
	local guild = {}
	local seen = {}
	for name in pairs(ns.GuildAnswers(recipe.id)) do seen[name] = true end
	-- (with the Guilds module: the members who share the recipes they know)
	local shared = rawget(_G, "WandererGuilds")
	if type(shared) == "table" and shared.Crafters then
		for _, name in ipairs(shared.Crafters(recipe.id) or {}) do seen[name] = true end
	end
	for name in pairs(seen) do guild[#guild + 1] = name end
	table.sort(guild)
	local state = ns.GuildState(recipe.id)
	local mine = recipe.learned and L.ALSO_KNOWN or L.KNOWN_BY
	local lines = {}
	if guild[1] then lines[1] = L.GUILD_KNOWN:format(table.concat(guild, ", "))
	elseif state then lines[1] = state == "asking" and L.GUILD_ASKING or L.GUILD_NOBODY end
	local first = lines[1]
	if names[1] then lines[#lines + 1] = mine:format(table.concat(names, ", ")) end
	ui.peopleTip.words = lines[1] and { recipe.name, lines[1], lines[2] } or nil
	ui.peopleTip:SetShown(lines[1] ~= nil)
	local text, room = ui.people, ui.peopleRoom
	if guild[1] then
		for index, name in ipairs(guild) do guild[index] = name:match("^([^%-]+)") or name end -- (the realms in the tooltip)
		-- (your characters after it when the line holds them too, the first named)
		local others = names[1] and U.SEPARATOR .. mine:format(names[1] .. (names[2] and " + " .. #names - 1 or "")) or ""
		ns.FitNames(text, guild, room, function(list) return L.GUILD_KNOWN:format(list) .. others end)
		if others ~= "" and U.Measure(text, "GetStringWidth", 0) > room then
			ns.FitNames(text, guild, room, function(list) return L.GUILD_KNOWN:format(list) end)
		end
	elseif names[1] then
		ns.FitNames(text, names, room, function(list) return ns.Joined(first, mine:format(list)) end)
	else
		text:SetText(first or "")
	end
end

-- Orange, yellow, green, grey on one bar, your skill marked on it.
local function DrawTimeline(recipe, rank)
	local line = ui.timeline
	rank = ns.PreviewRank() or rank
	local from, to = recipe.orange or recipe.yellow, recipe.grey
	line:SetShown(from ~= nil and to ~= nil and to > from)
	if not line:IsShown() then return end
	local width = line:GetWidth()
	if not width or width <= 0 then width = 280 end
	local last = to + math.max(4, math.floor((to - from) * 0.12))
	local function At(value) return (math.min(math.max(value, from), last) - from) / (last - from) * width end
	local marks = { recipe.orange or from, recipe.yellow or from, recipe.green or to, to, last }
	for index, part in ipairs(line.parts) do
		local left, right = At(marks[index]), At(marks[index + 1])
		part:SetShown(right > left)
		part:SetPoint("LEFT", line, "LEFT", left, 0)
		part:SetWidth(math.max(right - left, 1))
		line.numbers[index]:SetShown(right > left)
		line.numbers[index]:SetPoint("TOPLEFT", line, "BOTTOMLEFT", left, -2)
		line.numbers[index]:SetText(marks[index])
	end
	line.pointer:SetShown(rank ~= nil)
	if rank then line.pointer:SetPoint("BOTTOM", line, "BOTTOMLEFT", At(rank), -2) end
end

local function DrawModel(recipe)
	local model = ui.model
	local link = LinkOf(recipe.item)
	local wearable = link and C_Item and C_Item.IsEquippableItem and U.Clean(U.Safe(C_Item.IsEquippableItem, recipe.item))
	if not model or modelFailed or not wearable then
		if model then model:Hide() end
		modelItem = nil
		return
	end
	if modelItem == recipe.item and model:IsShown() then return end
	model:Show()
	local ok = pcall(function()
		model:ShowUnit("player")
		model:Undress()
		model:TryOn(link)
	end)
	modelItem = ok and recipe.item or nil
	if not ok then
		modelFailed = true
		model:Hide()
	end
	ns.DB().model = ok
end

-- A reagent's card in its place: as many columns as the stage's width holds, a step down for each line.
local function PlaceCard(card, index)
	local m = ui.m
	card:SetSize(m.cardW, m.step - 4)
	card:ClearAllPoints()
	card:SetPoint("TOPLEFT", ui.stage, "TOPLEFT", ((index - 1) % m.cols) * (m.cardW + 8), -m.cardsTop - math.floor((index - 1) / m.cols) * m.step)
end

local function NewCard(index)
	local card = CreateFrame("Button", nil, ui.stage)
	PlaceCard(card, index)
	card:RegisterForClicks("LeftButtonUp")
	card.icon = Skin.Icon(card, 34)
	card.icon:SetPoint("LEFT", 3, 0)
	card.icon:EnableMouse(false)
	card.name = Skin.Text(card, "GameTooltipTextSmall", "text")
	card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 8, -2)
	card.name:SetPoint("TOPRIGHT", card, "TOPRIGHT", -62, -5)
	card.name:SetJustifyH("LEFT")
	card.name:SetWordWrap(false)
	card.have = Skin.Text(card, "GameTooltipText", "text")
	card.have:SetPoint("TOPRIGHT", -6, -3)
	card.where = Skin.Text(card, "GameTooltipTextSmall", "muted")
	card.where:SetPoint("BOTTOMLEFT", card.icon, "BOTTOMRIGHT", 8, 2)
	card.where:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -6, 5)
	card.where:SetJustifyH("LEFT")
	card.where:SetWordWrap(false)
	Skin.ItemTooltip(card, function(self) return self.item end)
	card:SetScript("OnClick", function(self)
		if ItemClick(LinkOf(self.item)) then return end
		if self.maker then
			ns.GoToRecipe(self.maker.line, self.maker.id)
		end
	end)
	Skin.ChoiceCard(card)
	ui.cards[index] = card
	return card
end

-- Where the rest is, when the bags do not hold enough: as many of these words as the card holds. What is missing goes
-- first (its count is in red beside the name), then the last ones.
local function FillWhere(card, id, missing, bank, maker)
	local parts = {}
	if missing > 0 then parts[1] = Skin.Colorize(L.MISSING:format(missing), "bad") end
	if maker then parts[#parts + 1] = Skin.Colorize(L.MAKES_ITSELF, "gold") end
	if bank > 0 then parts[#parts + 1] = L.AT_BANK:format(bank) end
	for _, who in ipairs(missing > 0 and ns.Elsewhere(id) or {}) do
		parts[#parts + 1] = who.name .. " " .. (who.bags + who.bank)
		if #parts >= 3 then break end
	end
	local room = ui.m.cardW - 3 - 34 - 8 - 6
	card.where:SetText(table.concat(parts, U.SEPARATOR))
	while #parts > 1 and U.Measure(card.where, "GetStringWidth", 0) > room do
		table.remove(parts, missing > 0 and 1 or #parts)
		missing = 0
		card.where:SetText(table.concat(parts, U.SEPARATOR))
	end
end

-- How many crafts the cards count: those left of the run under way, else those asked.
local function Times(recipe)
	local run = ns.Run()
	if run and run.id == recipe.id then return math.max(run.total - run.done, 1), true end
	return math.max(amount, 1), false
end

local function DrawCards(recipe)
	local times, running = Times(recipe)
	local anyShort = false
	for index = 1, MAX_CARDS do
		local reagent = recipe.reagents[index]
		local card = ui.cards[index] or (reagent and NewCard(index))
		if card then
			card:SetShown(reagent ~= nil and not showTree)
			if reagent then
				local bags, bank = ns.Owned(reagent.id)
				local need = reagent.need * times
				-- (a run under way takes them as it goes: nothing is missing)
				local missing = running and 0 or math.max(need - bags, 0)
				if missing > 0 then anyShort = true end
				local name = U.ItemLabel(reagent.id, ns.Changed)
				local maker = ns.MakerOf(reagent.id)
				card.item, card.maker = reagent.id, maker
				card.icon:Set(U.ItemIcon(reagent.id), Quality(reagent.id))
				card.icon.texture:SetDesaturated(missing > 0)
				card.name:SetText(name or "")
				card.have:SetText(Skin.Colorize(bags .. " / " .. need, missing > 0 and "bad" or "good"))
				FillWhere(card, reagent.id, missing, bank, maker)
			end
		end
	end
	return anyShort
end

local DrawTree
local function TreeRow(index)
	local row = ui.treeRows[index]
	if row then return row end
	row = CreateFrame("Button", nil, ui.stage)
	row:SetHeight(Grown(TREE_ROW) - 1)
	row:SetPoint("TOPLEFT", ui.stage, "TOPLEFT", 0, -ui.m.cardsTop - (index - 1) * TREE_ROW)
	row:SetPoint("TOPRIGHT", ui.stage, "TOPRIGHT", 0, -ui.m.cardsTop - (index - 1) * TREE_ROW)
	row.icon = Skin.Icon(row, 18)
	row.icon:SetPoint("LEFT", 0, 0)
	row.have = Skin.Text(row, "GameTooltipTextSmall", "text")
	row.have:SetPoint("RIGHT", -4, 0)
	-- (the name takes what the count leaves: the tree follows the stage's width)
	row.name = Skin.Text(row, "GameTooltipTextSmall", "text")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.name:SetPoint("RIGHT", row.have, "LEFT", -8, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	Skin.ItemTooltip(row, function(self) return self.item end)
	Skin.Tooltip(row, function(self) return self.more and L.TREE_MORE_TIP or nil end)
	row:SetScript("OnClick", function(self)
		-- (the last row of a tree too long for its room: the next rows, after the last ones the first again)
		if self.more then
			ui.treePage = (ui.treePage or 0) + 1
			if ui.treeRecipe then DrawTree(ui.treeRecipe) end
			return
		end
		if ItemClick(LinkOf(self.item)) then return end
		if self.maker then ns.GoToRecipe(self.maker.line, self.maker.id) end
	end)
	ui.treeRows[index] = row
	return row
end

function DrawTree(recipe)
	local times, running = Times(recipe)
	local rows = showTree and ns.Tree(recipe, times) or {}
	local room = ui.m.cardsRoom
	-- (more rows than the room holds at the least height: a page of them, the last line "+N" to the next page)
	local capacity = math.floor(room / Grown(TREE_LEAST))
	local paged = #rows > capacity
	local per = paged and capacity - 1 or #rows
	if (ui.treeRecipe and ui.treeRecipe.id) ~= recipe.id or not paged or (ui.treePage or 0) * per >= #rows then ui.treePage = 0 end
	ui.treeRecipe = recipe
	local first = (ui.treePage or 0) * per
	local step = math.min(Grown(TREE_ROW), math.floor(room / math.max(1, paged and capacity or #rows)))
	for index = 1, math.max(capacity, #ui.treeRows) do
		local data = rows[first + index]
		local more = paged and index == capacity
		if index > per and not more then data = nil end
		local row = (data or more or ui.treeRows[index]) and TreeRow(index)
		if row then
			row:SetShown(data ~= nil or more)
			row.more = more or nil
			if more then
				local top = -ui.m.cardsTop - (index - 1) * step
				local left = #rows - first - per
				row:SetHeight(step - 1)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", ui.stage, "TOPLEFT", 0, top)
				row:SetPoint("TOPRIGHT", ui.stage, "TOPRIGHT", 0, top)
				row.item, row.maker = nil, nil
				-- (its words under the names of the first level: the place of an icon that is not there)
				row.icon:Hide()
				row.icon:SetSize(math.min(18, step - 3), math.min(18, step - 3))
				row.icon:ClearAllPoints()
				row.icon:SetPoint("LEFT", 0, 0)
				row.name:SetText(Skin.Colorize(left > 0 and "+" .. left or "<", "muted"))
				row.have:SetText("")
			elseif data then
				row.icon:Show()
				local top = -ui.m.cardsTop - (index - 1) * step
				row:SetHeight(step - 1)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", ui.stage, "TOPLEFT", 0, top)
				row:SetPoint("TOPRIGHT", ui.stage, "TOPRIGHT", 0, top)
				row.icon:SetSize(math.min(18, step - 3), math.min(18, step - 3))
				local name = U.ItemLabel(data.id, ns.Changed)
				row.item, row.maker = data.id, data.maker
				row.icon:ClearAllPoints()
				row.icon:SetPoint("LEFT", (data.depth - 1) * 18, 0)
				row.icon:Set(U.ItemIcon(data.id), Quality(data.id))
				local short = data.have < data.need and not running
				row.icon.texture:SetDesaturated(short)
				row.name:SetText(data.maker and Skin.Colorize(name or "", "gold") or (name or ""))
				row.have:SetText(Skin.Colorize(data.have .. " / " .. data.need, short and "bad" or "good"))
			end
		end
	end
end

-- The run under way, in place of the buttons that would start another.
local function DrawRun(run)
	ui.runBand:SetShown(run ~= nil)
	if not run then return end
	ui.runIcon:Set(run.icon)
	ui.runText:SetText(run.name)
	ui.runStop:SetShown(ns.CanStopRun() and run.total > 1 and run.done + 1 < run.total)
end

local function DrawActions(recipe, can)
	local run = ns.Run()
	DrawRun(run)
	local isKnown, isLive = recipe.learned and not run, recipe.line == ns.LiveLine()
	for _, widget in ipairs({ ui.minus, ui.amount, ui.plus, ui.maximum, ui.addQueue, ui.create }) do widget:SetShown(isKnown) end
	ui.actionNote:SetShown(not recipe.learned and not run)
	ui.create.why = nil
	-- (an enchant, its profession open: the item to receive it in place of the amount and the queue)
	local enchant = isKnown and isLive and ns.IsEnchant(recipe)
	ui.target:SetShown(enchant and true or false)
	if enchant then
		for _, widget in ipairs({ ui.minus, ui.amount, ui.plus, ui.maximum, ui.addQueue }) do widget:Hide() end
	end
	if run then return end
	if not isKnown then
		ui.actionNote:SetText(L.NOTE_NOT_YET)
		return
	end
	-- (an enchant is laid on one item: one at a time)
	local single = not recipe.item
	if single then amount = 1 end
	ui.minus:SetEnabled(not single and amount > 1)
	ui.plus:SetEnabled(not single and amount < MAX_AMOUNT)
	ui.maximum:SetEnabled(not single and can > 0)
	if not ui.amount:HasFocus() then ui.amount:SetText(amount) end
	if isLive then
		-- (what will really be made: never more than the bags allow)
		local count = math.max(math.min(amount, can), 1)
		ui.create:SetLabel(count > 1 and L.CREATE_MANY:format(count) or L.CREATE)
		-- (a tool or a place missing: the game would refuse, so the button says why instead)
		local unmet, needs = ns.Unmet(recipe)
		-- (an enchant: the item it goes on chosen first, still there)
		local missing = false
		if enchant then
			local guid = targets[recipe.id]
			local location, name, icon, quality = ns.TargetInfo(guid)
			if not location then targets[recipe.id] = nil end
			ui.target.icon:Set(location and icon or "Interface\\PaperDoll\\UI-Backpack-EmptySlot", location and quality or nil)
			ui.target.name:SetText(location and name or L.ENCHANT_TARGET_PICK)
			if location then ui.target.name:SetTextColor(U.QualityColor(quality or 1)) else ui.target.name:SetTextColor(Skin.RGB("gold")) end
			missing = not location
		end
		ui.create:SetEnabled(can > 0 and not ns.CooldownLeft(recipe) and not unmet and not missing)
		needs[#needs + 1] = SpecNeeded(recipe)
		ui.create.why = (needs[1] and L.CHIP_NEEDS_SPEC:format(table.concat(needs, ", "))) or (missing and L.ENCHANT_TARGET_FIRST) or nil
	else
		ui.create:SetLabel(L.OPEN_PROFESSION)
		ui.create:SetEnabled(true)
	end
end

local function DrawSuggestions(recipe)
	local list = ns.Suggestions(current)
	-- (the plan: while a skill is left to gain, even when no known recipe helps now)
	local trade = ns.Profession(current, true)
	local canPlan = trade ~= nil and trade.rank < trade.most
	ui.progressTitle:SetShown(list[1] ~= nil or canPlan)
	ui.plan:SetShown(canPlan)
	for index, card in ipairs(ui.suggestions) do
		local found = list[index]
		card:SetShown(found ~= nil)
		if found then
			card.recipe = found.recipe
			card.icon:Set(found.recipe.icon, Quality(found.recipe.item))
			card.icon.texture:SetDesaturated(found.can == 0)
			card.name:SetText(found.recipe.name)
			Paint(card.name, SKILL_COLORS[found.color])
			local cost = found.cost < math.huge and U.Coins(found.cost)
			local state = found.can > 0 and L.PROGRESS_CAN:format(found.can) or L.PROGRESS_SHORT
			-- (the cost after the state only where the card is wide enough for both)
			card.note:SetText(cost and state .. U.SEPARATOR .. cost or state)
			if cost and U.Measure(card.note, "GetStringWidth", 100) > card:GetWidth() - 34 - 4 - 7 - 4 then card.note:SetText(state) end
			local isShown = found.recipe.id == (recipe and recipe.id)
			card:Choose(isShown)
		end
	end
end

local function DrawQueue()
	local queue = ns.Queue()
	local need = {}
	for index = 1, ns.MAX_QUEUE do
		local step = queue[index]
		local cell = ui.queue[index]
		cell:SetShown(step ~= nil)
		if step then
			local recipe = ns.FindRecipe(step.line, step.id)
			cell.step, cell.index = step, index
			cell.recipeName = recipe and recipe.name or ""
			cell.icon:Set(recipe and recipe.icon, recipe and Quality(recipe.item))
			cell.count:SetText(step.count)
			for _, reagent in ipairs(recipe and recipe.reagents or {}) do
				need[reagent.id] = (need[reagent.id] or 0) + reagent.need * step.count
			end
		end
	end
	local missing = 0
	for id, count in pairs(need) do
		if count > ns.Owned(id) then missing = missing + 1 end
	end
	ui.queueEmpty:SetShown(queue[1] == nil)
	ui.queueRun:SetShown(queue[1] ~= nil)
	ui.queueMissing:SetShown(missing > 0)
	ui.queueMissing:SetText(L.QUEUE_MISSING:format(missing))
end

-- The words on where it comes from and who knows it: up to the "go there" button when it is shown.
local function FitWords()
	local room = ui.heroRight - (ui.go:IsShown() and (ui.go:GetWidth() or 60) + 16 or 0)
	ui.source:SetWidth(room)
	ui.people:SetWidth(room)
	-- (two lines: less what a name carried to the second one leaves of the first)
	ui.peopleRoom = ui.m.two and room * 2 - 60 or room
end

local function DrawHero(recipe, rank)
	local color = ns.Color(recipe, rank)
	local quality = Quality(recipe.item)
	if recipe.item and not quality then U.LoadItem(recipe.item) end
	ui.plate:Set(recipe.icon, quality)
	ui.plate.texture:SetDesaturated(not recipe.learned)
	-- (the game look: its small gold titles, written as they are)
	local kicker = recipe.learned and recipe.category or L.NOTE_TO_LEARN
	ui.kicker:SetText(GameLook() and kicker or U.Upper(kicker))
	ui.title:SetText(recipe.name)
	if quality then ui.title:SetTextColor(U.QualityColor(quality)) else ui.title:SetTextColor(Skin.COLORS.gold[1], Skin.COLORS.gold[2], Skin.COLORS.gold[3]) end
	DrawChips(recipe, color)
	DrawTimeline(recipe, rank)
	ui.source:SetText(SourceWords(recipe))
	ui.go:SetShown(not recipe.learned and HasPlace(recipe) ~= nil)
	FitWords()
	DrawPeople(recipe)
	DrawModel(recipe)
end

-- The heading as wide as its words, up to the buttons on its right; the count of recipes stays out when it has no room.
local function FitHeading()
	local left = GameLook() and ui.margin or ui.margin + RAIL + 10 + ui.m.listW + STAGE_GAP
	local room = (window:GetWidth() or 0) - left - HeadButtons() - (ui.gameButton:GetWidth() or 0) - 12 - 26
	local words = U.Measure(ui.headName, "GetStringWidth", 80) + 10 + U.Measure(ui.headSkill, "GetStringWidth", 50)
		+ 12 + U.Measure(ui.headKnown, "GetStringWidth", 130)
	local width = math.max(140, math.min(math.max(300, math.ceil(words)), room))
	ui.heading:SetWidth(width)
	ui.headBar:SetWidth(width)
	ui.headKnown:SetShown(words <= width)
end

local function DrawHeading(profession)
	-- (the book page has its own title: no profession's heading over it)
	ui.heading:SetShown(profession ~= nil and ns.CurrentPage() ~= "book")
	if not profession then return end
	local list = ns.Recipes(current) or {}
	local known = 0
	for _, recipe in ipairs(list) do
		if recipe.learned then known = known + 1 end
	end
	ui.headName:SetText(profession.name)
	ui.headSkill:SetText(L.SKILL:format(profession.rank, profession.most))
	ui.headKnown:SetText(ns.Recipes(current) and L.KNOWN:format(known, #list) or "")
	ui.headBar:Set(profession.most > 0 and profession.rank / profession.most or 0)
	local rank = ns.NextRank(profession)
	if rank and rank.ready then
		ui.headNext:SetText(Skin.Colorize(L.NEXT_RANK_READY:format(rank.name), "gold"))
	else
		ui.headNext:SetText(rank and L.NEXT_RANK:format(rank.name, rank.skill, rank.level) or "")
	end
	ui.art:SetTexture(profession.icon)
	ui.gameButton:SetShown(atBench)
	ui.more:ClearAllPoints()
	if atBench then ui.more:SetPoint("RIGHT", ui.gameButton, "LEFT", -6, 0)
	else ui.more:SetPoint("TOPRIGHT", window, "TOPRIGHT", -HeadButtons(), ButtonTop()) end
	ui.more.known = profession
	ui.more:SetShown(ns.CanForget(profession) and ns.CurrentPage() ~= "book")
	FitHeading()
end

-- Nothing to show yet: said once, with the way out; or its recipes on their way, the profession being opened.
local function DrawPrompt(profession)
	local gather = profession and profession.gather
	local reading = profession ~= nil and not gather and ns.Recipes(current) == nil and (pending == current
		or (atBench and current == ns.LiveLine() and GetTime() - (openedAt or 0) < READ_MOST))
	ui.promptTitle:SetText(profession and ((gather or reading) and profession.name or L.NOT_READ_TITLE) or L.NONE_TITLE)
	ui.promptText:SetText(profession and (gather and L.GATHER_TEXT:format(profession.rank or 0, profession.most or 0)
		or L.NOT_READ_TEXT) or L.NONE_TEXT)
	ui.promptText:SetShown(not reading)
	-- (a gathering profession has no window to open: its book is in the heading)
	ui.promptButton:SetShown(profession ~= nil and not gather and not reading)
	if reading then ui.reading:Start(L.READING_RECIPES) else ui.reading:Stop() end
end

-- All of it, from what is known now.
function ns.Draw(sized)
	if not (window and window:IsShown()) then return end
	-- (a size changed only: the counts of the bags as they were)
	if not sized then ns.ForgetCounts() end
	-- (the gathering professions too, after the others: their skill on the rail, what they make if they make any)
	local professions = ns.Professions(true)
	if not ns.Profession(current, true) then
		current = ns.Profession(ns.DB().last, true) and ns.DB().last or (professions[1] and professions[1].line)
	end
	ns.PlanFollow()
	DrawRail(professions)
	local profession = ns.Profession(current, true)
	local seen = ns.PreviewRank()
	ui.whatIf:SetText(seen and Skin.Colorize(L.WHAT_IF:format(seen), "gold") or L.WHAT_IF_OFF)
	ui.whatIfReset:SetShown(seen ~= nil and not ns.CurrentPage())
	if profession then ui.slider:Set(seen or profession.rank) end
	DrawHeading(profession)
	ns.DrawPage(window, ui.margin + RAIL + 10, Top(), ui.margin, ui.margin)
	if ns.CurrentPage() then
		for _, part in ipairs(ui.listParts) do part:Hide() end
		ui.stage:Hide()
		ui.prompt:Hide()
		return
	end
	local read = profession and ns.Recipes(current) ~= nil
	local recipe = read and Selected() or nil
	-- (the enchant's item picker chose for one recipe: another one selected, it closes)
	if picker and picker:IsShown() and not (recipe and recipe.id == picker.recipe) then picker:Hide() end
	for _, part in ipairs(ui.listParts) do part:SetShown(read and true or false) end
	DrawList(recipe)
	ui.prompt:SetShown(not recipe)
	ui.stage:SetShown(recipe ~= nil)
	if not recipe then return DrawPrompt(profession) end
	ui.reading:Stop()
	ns.ReadSource(recipe)
	if ns.lastRun then
		-- (finished: back to one; interrupted: what remains, one click from going on)
		if ns.lastRun.id == recipe.id then
			amount = ns.lastRun.finished and 1 or math.max(ns.lastRun.left, 1)
			if ns.lastRun.finished then Skin.Play("confirm") end
		end
		ns.lastRun = nil
	end
	local can = recipe.learned and ns.CanMake(recipe) or 0
	DrawHero(recipe, profession.rank)
	local short = DrawCards(recipe)
	DrawTree(recipe)
	ui.treeToggle:SetLabel(showTree and L.CARDS or L.TREE)
	ui.guildAsk:SetShown(ns.Settings().guild and ns.ForOthers(recipe.line) and true or false)
	ui.toShopping:SetShown(short and recipe.learned and ns.Auction() ~= nil)
	DrawActions(recipe, can)
	DrawSuggestions(recipe)
	DrawQueue()
end

function ns.CurrentLine() return current end
function ns.Window() return window end -- (the plan's sheet stands beside it; tests)

-- From a page, a card or the tree: to a recipe on the bench.
function ns.GoToRecipe(line, id)
	picked[line], amount = id, 1
	offset = 0
	PickProfession(line)
end

-- Making ---------------------------------------------------------------------------------------------------------

local function Start(recipe, count)
	if recipe.line ~= ns.LiveLine() then
		PickProfession(recipe.line, true)
		return
	end
	local ok, why = ns.Craft(recipe, count, targets[recipe.id])
	if not ok then W.Print(why) end
end

local function RunQueue()
	local step = ns.Queue()[1]
	local recipe = step and ns.FindRecipe(step.line, step.id)
	if not step then return end
	if not recipe then return ns.Unqueue(1) end
	if recipe.line == ns.LiveLine() and ns.CanMake(recipe) == 0 then
		picked[recipe.line] = recipe.id
		W.Print(L.QUEUE_BLOCKED:format(recipe.name))
		return ns.Draw()
	end
	Start(recipe, recipe.item and math.min(step.count, ns.CanMake(recipe)) or 1)
end

local function SetAmount(value)
	amount = math.max(1, math.min(MAX_AMOUNT, value))
	ns.Draw()
end

-- Building it --------------------------------------------------------------------------------------------------

local function BuildList()
	local left = ui.margin + RAIL + 10
	local search = Skin.CreateInput(window, nil, 40, { hint = L.SEARCH, onChange = function(_, typed)
		if not typed then return end
		query, offset = ui.search:GetText() or "", 0
		ns.Draw()
	end })
	search:SetPoint("TOPLEFT", window, "TOPLEFT", left, -Top())
	search:SetWidth(LIST_WIDTH)
	ui.search = search
	local can = Skin.SmallButton(window, L.ONLY_CAN, function(self)
		onlyCan, offset = not onlyCan, 0
		self:SetLabel(Skin.Colorize(L.ONLY_CAN, onlyCan and "gold" or "text"))
		ns.Draw()
	end, L.ONLY_CAN_DESC)
	can:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -5)
	local grid = Skin.SmallButton(window, L.GRID, function(self)
		asGrid, offset = not asGrid, 0
		self:SetLabel(asGrid and L.LIST or L.GRID)
		ns.Draw()
	end, L.GRID_DESC)
	grid:SetPoint("LEFT", can, "RIGHT", 6, 0)
	-- "And at skill 250?"
	local whatIf = Skin.Text(window, "GameTooltipTextSmall", "soft")
	whatIf:SetPoint("TOPLEFT", can, "BOTTOMLEFT", 0, -7)
	whatIf:SetWidth(112)
	whatIf:SetJustifyH("LEFT")
	whatIf:SetText(L.WHAT_IF_OFF)
	ui.whatIf = whatIf
	-- (its steps are counted from its least: from 0, so that the ceilings, 150, 225, are on them)
	local slider = Skin.Slider(window, { min = 0, max = HIGHEST_SKILL, step = 5, get = ns.PreviewRank }, function(value)
		ns.SetPreviewRank(math.max(1, value))
		ns.Changed()
	end)
	slider.slider:SetPoint("LEFT", slider, "LEFT", 0, 0) -- (as wide as its holder, which follows the list)
	Skin.Tooltip(slider.slider, L.WHAT_IF_DESC)
	ui.slider = slider
	local reset = Skin.GlyphButton(window, "undo", 12, L.WHAT_IF_RESET, function()
		ns.SetPreviewRank(nil)
		ns.Draw()
	end)
	reset:SetPoint("LEFT", slider, "RIGHT", 2, 0)
	ui.whatIfReset = reset
	local rows = CreateFrame("Frame", nil, window)
	rows:SetPoint("TOPLEFT", window, "TOPLEFT", left, -Top() - LIST_TOP)
	rows:SetSize(LIST_WIDTH - Skin.SCROLL_WIDTH, HEIGHT - TOP - LIST_TOP - ui.margin)
	ui.rows = rows
	ui.scroll = Skin.RowScroller(rows, function(value)
		offset = value
		ns.Draw()
	end, { parent = window })
	ui.scroll:SetPoint("TOPLEFT", rows, "TOPRIGHT", 2, 0)
	ui.scroll:SetPoint("BOTTOMLEFT", rows, "BOTTOMRIGHT", 2, 0)
	ui.nothing = Skin.Empty(rows, L.NOTHING_FOUND)
	ui.listParts = { search, can, grid, rows, ui.scroll, whatIf, slider }
end

local function BuildHero(stage)
	local hero = CreateFrame("Frame", nil, stage)
	ui.hero = hero
	hero:SetPoint("TOPLEFT")
	hero:SetSize(ui.stageWidth, HERO_HEIGHT)
	-- (the kit's panel, held on the stage just under the piece, so it never covers what the piece shows)
	local panel = Skin.Panel(stage)
	panel:SetAllPoints(hero)
	panel:SetFrameLevel(stage:GetFrameLevel() + 1)
	hero:SetFrameLevel(stage:GetFrameLevel() + 3)
	-- (the profession's emblem, large and faint, behind the piece)
	ui.art = hero:CreateTexture(nil, "BORDER")
	ui.art:SetPoint("TOPRIGHT", -4, -4)
	ui.art:SetSize(HERO_HEIGHT - 8, HERO_HEIGHT - 8)
	ui.art:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	ui.art:SetDesaturated(true)
	ui.art:SetAlpha(0.13)
	local plate = Skin.Icon(hero, PLATE)
	plate:SetPoint("LEFT", 16, 0)
	plate:EnableMouse(true)
	plate.padTip = true -- (a controller stops on it for its tooltip)
	-- (what it makes under the mouse, else the recipe itself)
	Skin.ItemTooltip(plate, function() return RecipeThing(Selected()) end, "ANCHOR_RIGHT")
	-- (Shift: what it makes linked in the chat, as on the game's profession window; Ctrl: tried on)
	plate:SetScript("OnMouseUp", function(_, button)
		local recipe = Selected()
		if button == "LeftButton" and recipe then ItemClick(LinkOf(recipe.item) or RecipeLink(recipe)) end
	end)
	ui.plate = plate
	local right = ui.stageWidth - 16 - PLATE - 14 - 128
	ui.kicker = Skin.Text(hero, GameLook() and "GameFontNormalSmall" or "GameTooltipTextSmall", "kicker")
	ui.kicker:SetPoint("TOPLEFT", plate, "TOPRIGHT", 14, 4)
	ui.kicker:SetWidth(right)
	ui.kicker:SetJustifyH("LEFT")
	ui.kicker:SetWordWrap(false)
	ui.title = Skin.Text(hero, "GameTooltipHeaderText", "gold")
	ui.title:SetPoint("TOPLEFT", ui.kicker, "BOTTOMLEFT", 0, -3)
	ui.title:SetWidth(right)
	ui.title:SetJustifyH("LEFT")
	ui.title:SetWordWrap(false)
	ui.heroRight = right
	ui.chipTrust, ui.chipColor, ui.chipMade = Skin.Chip(hero), Skin.Chip(hero), Skin.Chip(hero)
	ui.chipWait, ui.chipFavor, ui.chipBind = Skin.Chip(hero), Skin.Chip(hero), Skin.Chip(hero)
	ui.chipTools = Skin.Chip(hero, function(chip) return chip.full end)
	ui.chipTools.text:SetWordWrap(false)
	ui.chipTrust:EnableMouse(true)
	ui.chipTrust.padTip = true
	Skin.Tooltip(ui.chipTrust, function() return ui.chipTrust.tip or "" end)
	local timeline = CreateFrame("Frame", nil, hero)
	timeline:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -34)
	timeline:SetSize(right, 5)
	timeline.parts, timeline.numbers = {}, {}
	for index, name in ipairs({ "orange", "yellow", "green", "grey" }) do
		local part = timeline:CreateTexture(nil, "ARTWORK")
		local color = SKILL_COLORS[name]
		part:SetColorTexture(color[1], color[2], color[3], 0.85)
		part:SetHeight(5)
		timeline.parts[index] = part
		timeline.numbers[index] = Skin.Text(timeline, "GameTooltipTextSmall", "muted")
	end
	timeline.pointer = Skin.Glyph(timeline, "down", 10)
	timeline.pointer:SetVertexColor(1, 1, 1)
	ui.timeline = timeline
	ui.source = Skin.Text(hero, "GameTooltipTextSmall", "soft")
	ui.source:SetPoint("BOTTOMLEFT", hero, "BOTTOMLEFT", 16 + PLATE + 14, 26)
	ui.source:SetJustifyH("LEFT")
	ui.source:SetWordWrap(false)
	ui.people = Skin.Text(hero, "GameTooltipTextSmall", "muted")
	ui.people:SetPoint("TOPLEFT", ui.source, "BOTTOMLEFT", 0, -2)
	ui.people:SetJustifyH("LEFT")
	ui.people:SetWordWrap(false)
	ui.peopleTip = CreateFrame("Frame", nil, hero)
	ui.peopleTip:SetAllPoints(ui.people)
	ui.peopleTip:EnableMouse(true)
	ui.peopleTip.padTip = true
	Skin.Tooltip(ui.peopleTip, function(self) return self.words end)
	ui.go = Skin.SmallButton(hero, L.GO_THERE, function()
		local recipe = Selected()
		if not (recipe and HasPlace(recipe)) then return end
		local place = BestPlace(recipe)
		ns.GoThere(place[1], place[2], place[3], recipe.name, SourceWords(recipe))
	end, L.GO_DESC)
	ui.go:SetPoint("BOTTOMRIGHT", hero, "BOTTOMRIGHT", -136, 14)
	-- (a piece that is worn: on you, beside its icon)
	local model = Skin.Model3D(hero, { dress = true })
	model:SetPoint("TOPRIGHT", -2, -2)
	model:SetSize(126, HERO_HEIGHT - 4)
	model:Hide()
	ui.model = model
end

-- The items an enchant may go on, as in the bags: their squares in a frame beside the item's slot, what you wear
-- first on a line of its own (gold-framed), then what your bags hold. A click chooses, its tooltip on hover; a click
-- elsewhere, Escape or the cross close it. A dialog of the one maker: as wide as its columns, as tall as its lines.
local PICK_SIZE, PICK_GAP, PICK_COLUMNS = 36, 4, 8
local function PickerSquare(self, index)
	local square = self.squares[index]
	if square then return square end
	square = CreateFrame("Button", nil, self)
	square:SetSize(PICK_SIZE, PICK_SIZE)
	square.icon = Skin.Icon(square, PICK_SIZE)
	square.icon:SetPoint("CENTER")
	square.glow = square:CreateTexture(nil, "OVERLAY")
	square.glow:SetPoint("TOPLEFT", -2, 2)
	square.glow:SetPoint("BOTTOMRIGHT", 2, -2)
	square.glow:SetColorTexture(Skin.RGB("gold", 0.35))
	square.glow:SetBlendMode("ADD")
	square.glow:Hide()
	local light = square:CreateTexture(nil, "HIGHLIGHT")
	light:SetAllPoints()
	light:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	light:SetBlendMode("ADD")
	square:SetScript("OnEnter", function(this)
		Skin.ShowGameTip(this, function(tip)
			if not tip.SetItemByGUID then return false end
			tip:SetItemByGUID(this.guid)
		end, "ANCHOR_RIGHT")
	end)
	square:SetScript("OnLeave", function(this) Skin.HideTip(this) end)
	square:SetScript("OnClick", function(this)
		Skin.Play("click")
		targets[self.recipe] = this.guid
		self:Hide()
		ns.Draw()
	end)
	self.squares[index] = square
	return square
end

local OpenPicker
local function BuildPicker(self)
	Skin.Closable(self)
	self.squares = {}
	self.worn = Skin.Caps(self, L.ENCHANT_WORN)
	self.bags = Skin.Caps(self, L.ENCHANT_BAGS)
	-- (the bags or what you wear changed while it is open: drawn again a moment later, closed when nothing can
	-- take the enchant any more; heard only while it is open. A chosen item gone is let go at the next draw.)
	local heard = CreateFrame("Frame")
	local soon = 0
	heard:SetScript("OnEvent", function()
		soon = soon + 1
		local mine = soon
		C_Timer.After(0.2, function()
			if mine ~= soon or not self:IsShown() then return end
			local chosen = self.chosenFor
			local found = {}
			for _, guid in ipairs(chosen and ns.EnchantTargets(chosen) or {}) do
				if ns.TargetInfo(guid) then found[#found + 1] = guid end
			end
			if not found[1] then return self:Hide() end
			OpenPicker(self.owner, chosen, found)
		end)
	end)
	self:HookScript("OnShow", function()
		pcall(heard.RegisterEvent, heard, "BAG_UPDATE_DELAYED")
		pcall(heard.RegisterEvent, heard, "PLAYER_EQUIPMENT_CHANGED")
	end)
	self:HookScript("OnHide", function()
		heard:UnregisterAllEvents()
		soon = soon + 1
	end)
end

-- The squares in their places for what is to show: as many columns as the longest line, the size of it all.
local function LayoutPicker(self)
	local worn, carried = self.wornList, self.carriedList
	if not (worn and carried) then return end
	local margin = self.margin
	local columns = math.max(1, math.min(PICK_COLUMNS, math.max(#worn, #carried)))
	local width = columns * PICK_SIZE + (columns - 1) * PICK_GAP
	local y = self.bodyTop
	local used = 0
	local function Section(caption, found)
		caption:SetShown(found[1] ~= nil)
		if not found[1] then return end
		caption:ClearAllPoints()
		caption:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -y)
		y = y + 16
		for index, entry in ipairs(found) do
			used = used + 1
			local square = PickerSquare(self, used)
			local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
			square:ClearAllPoints()
			square:SetPoint("TOPLEFT", self, "TOPLEFT", margin + column * (PICK_SIZE + PICK_GAP), -(y + row * (PICK_SIZE + PICK_GAP)))
			square.guid = entry.guid
			square.icon:Set(entry.icon, entry.quality)
			-- (worn: a gold frame and a light, picked out at a glance)
			square.glow:SetShown(caption == self.worn)
			if caption == self.worn then square.icon.edges.Color(Skin.RGB("gold", 1)) end
			square:Show()
		end
		y = y + math.ceil(#found / columns) * (PICK_SIZE + PICK_GAP) + 6
	end
	Section(self.worn, worn)
	Section(self.bags, carried)
	for index = used + 1, #self.squares do self.squares[index]:Hide() end
	-- (never narrower than its title and its cross)
	self:SetSize(math.max(width, (U.Measure(self.title, "GetStringWidth", 160)) + 40) + margin * 2, y + margin - 6)
end

function OpenPicker(owner, recipe, list)
	if not picker then
		picker = Skin.Window({ name = "WandererProfessionsTargets", kind = "dialog", title = L.ENCHANT_TARGET_PICK,
			Build = BuildPicker, Layout = LayoutPicker })
	end
	picker.owner, picker.recipe, picker.chosenFor = owner, recipe.id, recipe
	-- (what you wear first: the item an enchant is most often for)
	local worn, carried = {}, {}
	for _, guid in ipairs(list) do
		local location, _, icon, quality = ns.TargetInfo(guid)
		if location then
			local entry = { guid = guid, icon = icon, quality = quality }
			local equipped = location.IsEquipmentSlot and U.Safe(location.IsEquipmentSlot, location)
			if equipped then worn[#worn + 1] = entry else carried[#carried + 1] = entry end
		end
	end
	picker.wornList, picker.carriedList = worn, carried
	picker:ClearAllPoints()
	picker:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 8)
	local open = picker:IsShown()
	picker:Open()
	-- (shown already: laid out again for what it holds now)
	if open then picker.Adapt() end
end
ns.OpenPickerForTests = OpenPicker -- (tests)

local function BuildActions(stage)
	local y = -HERO_HEIGHT - 26 - (MAX_CARDS / 2) * CARD_HEIGHT - 2
	ui.minus = Skin.GlyphButton(stage, "minus", 14, L.LESS, function() SetAmount(amount - 1) end)
	ui.minus:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y - 2)
	ui.amount = Skin.CreateInput(stage, nil, 3, { onChange = function(self, typed)
		if not typed then return end
		amount = math.max(1, math.min(MAX_AMOUNT, tonumber(self:GetText()) or 1))
		ns.Changed()
	end, onEnter = function(self)
		self:ClearFocus()
		ns.Draw()
	end })
	ui.amount:SetNumeric(true)
	ui.amount:SetWidth(44)
	ui.amount:SetPoint("LEFT", ui.minus, "RIGHT", 2, 0)
	ui.plus = Skin.GlyphButton(stage, "plus", 14, L.MORE, function() SetAmount(amount + 1) end)
	ui.plus:SetPoint("LEFT", ui.amount, "RIGHT", 2, 0)
	ui.maximum = Skin.SmallButton(stage, L.MAXIMUM, function()
		local recipe = Selected()
		if not recipe then return end
		local can = ns.CanMake(recipe)
		-- (more than one run can hold: said, the most set)
		if can > MAX_AMOUNT then W.Print(L.AMOUNT_CAPPED:format(MAX_AMOUNT, can)) end
		SetAmount(math.max(can, 1))
	end, L.MAXIMUM_DESC)
	ui.maximum:SetPoint("LEFT", ui.plus, "RIGHT", 8, 0)
	ui.create = Skin.Button(stage, L.CREATE, function()
		local recipe = Selected()
		if recipe then Start(recipe, math.max(math.min(amount, ns.CanMake(recipe)), 1)) end
	end, "main")
	ui.create:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, y)
	-- (greyed, it still says why: under the mouse, and chosen by a controller)
	ui.create:SetMotionScriptsWhileDisabled(true)
	ui.create.padTip = true
	Skin.Tooltip(ui.create, function(self) return self.why end)
	function ui.create:SetLabel(text)
		self:SetText(text)
		self:Fit()
	end
	-- An enchant's item: its square and name, a click lists the items it may be laid on (bags and what you wear).
	ui.target = CreateFrame("Button", nil, stage)
	ui.target:SetHeight(30)
	ui.target:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y + 4)
	ui.target:SetPoint("RIGHT", ui.create, "LEFT", -16, 0)
	ui.target.hover = ui.target:CreateTexture(nil, "BACKGROUND")
	ui.target.hover:SetAllPoints()
	Skin.HoverTint(ui.target.hover)
	ui.target.hover:Hide()
	ui.target.icon = Skin.Icon(ui.target, 26)
	ui.target.icon:SetPoint("LEFT", ui.target, "LEFT", 2, 0)
	ui.target.label = Skin.Text(ui.target, "GameTooltipTextSmall", "muted")
	ui.target.label:SetPoint("TOPLEFT", ui.target, "TOPLEFT", 36, -1)
	ui.target.label:SetText(L.ENCHANT_TARGET)
	ui.target.name = Skin.Text(ui.target, "GameTooltipText", "text")
	ui.target.name:SetPoint("BOTTOMLEFT", ui.target, "BOTTOMLEFT", 36, 1)
	ui.target.name:SetPoint("RIGHT", ui.target, "RIGHT", -4, 0)
	ui.target.name:SetJustifyH("LEFT")
	ui.target.name:SetWordWrap(false)
	ui.target:SetScript("OnEnter", function(self)
		self.hover:Show()
		local recipe = Selected()
		local guid = recipe and targets[recipe.id]
		local shown = guid and ns.TargetInfo(guid) and Skin.ShowGameTip(self, function(tip)
			if not tip.SetItemByGUID then return false end
			tip:SetItemByGUID(guid)
		end, "ANCHOR_TOP")
		if not shown then
			Skin.ShowTip(self, { L.ENCHANT_TARGET, L.ENCHANT_TARGET_DESC }, "ANCHOR_TOP")
		end
	end)
	ui.target:SetScript("OnLeave", function(self)
		self.hover:Hide()
		Skin.HideTip(self)
	end)
	ui.target:SetScript("OnClick", function(self)
		local recipe = Selected()
		if not recipe then return end
		Skin.Play("click")
		local list = ns.EnchantTargets(recipe)
		if not list[1] then return W.Print(L.ENCHANT_TARGET_NONE) end
		OpenPicker(self, recipe, list)
	end)
	ui.target:Hide()
	ui.addQueue = Skin.SmallButton(stage, L.ADD_QUEUE, function()
		local recipe = Selected()
		if recipe then ns.Enqueue(recipe, amount) end
	end, L.ADD_QUEUE_DESC)
	ui.addQueue:SetPoint("RIGHT", ui.create, "LEFT", -22, 0)
	-- The run under way: what is being made, how far, how long, a way to stop.
	local band = CreateFrame("Frame", nil, stage)
	band:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y)
	band:SetSize(ui.stageWidth, 36)
	band:Hide()
	band:EnableMouse(true)
	band.padTip = true
	Skin.Tooltip(band, function()
		local run = ns.Run()
		return run and L.RUN_PROGRESS:format(run.name, run.done, run.total) or nil
	end)
	ui.runIcon = Skin.Icon(band, 30)
	ui.runIcon:SetPoint("LEFT", 0, 0)
	-- (the count and the time first, whole; the name takes what they leave)
	ui.runLeft = Skin.Text(band, "GameTooltipTextSmall", "muted")
	ui.runText = Skin.Text(band, "GameTooltipText", "text")
	ui.runText:SetPoint("TOPLEFT", ui.runIcon, "TOPRIGHT", 10, -1)
	ui.runText:SetPoint("TOPRIGHT", ui.runLeft, "TOPLEFT", -10, 2)
	ui.runText:SetJustifyH("LEFT")
	ui.runText:SetWordWrap(false)
	ui.runBar = Skin.ProgressLine(band, 6)
	ui.runBar:SetPoint("BOTTOMLEFT", ui.runIcon, "BOTTOMRIGHT", 10, 2)
	ui.runStop = Skin.SmallButton(band, L.RUN_STOP, function() ns.StopRun() end, L.RUN_STOP_DESC)
	ui.runStop:SetPoint("RIGHT", 0, 0)
	local shownLeft, shownDone, shownTotal -- (written again only when they change, not every frame)
	band:SetScript("OnUpdate", function()
		local share, left = ns.RunProgress()
		ui.runBar:Set(share)
		local run = ns.Run()
		if run and (left ~= shownLeft or run.done ~= shownDone or run.total ~= shownTotal) then
			shownLeft, shownDone, shownTotal = left, run.done, run.total
			ui.runLeft:SetText(L.SKILL:format(run.done, run.total) .. (left and U.SEPARATOR .. L.RUN_LEFT:format(left) or ""))
		end
	end)
	ui.runBand = band
	ui.actionNote = Skin.Text(stage, "GameTooltipText", "soft")
	ui.actionNote:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y - 6)
	ui.actionNote:SetWidth(ui.stageWidth)
	ui.actionNote:SetJustifyH("LEFT")
	return y - 36
end

local function SuggestionCard(stage, index, y, width)
	local card = CreateFrame("Button", nil, stage)
	card:SetSize(width, 42)
	card:SetPoint("TOPLEFT", stage, "TOPLEFT", (index - 1) * (width + 8), y)
	card.icon = Skin.Icon(card, 34)
	card.icon:SetPoint("LEFT", 4, 0)
	card.icon:EnableMouse(false)
	card.name = Skin.Text(card, "GameTooltipTextSmall", "text")
	card.name:SetPoint("TOPLEFT", card, "TOPLEFT", 4 + 34 + 7, -5)
	card.name:SetPoint("TOPRIGHT", card, "TOPRIGHT", -4, -5)
	card.name:SetJustifyH("LEFT")
	card.name:SetWordWrap(false)
	card.note = Skin.Text(card, "GameTooltipTextSmall", "muted")
	card.note:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 4 + 34 + 7, 5)
	card:SetScript("OnClick", function(self) ChooseRecipe(self.recipe, "LeftButton") end)
	Skin.ChoiceCard(card)
	return card
end

local function QueueCell(stage, index, y)
	local cell = CreateFrame("Button", nil, stage)
	cell:SetSize(38, 38)
	cell:SetPoint("TOPLEFT", stage, "TOPLEFT", (index - 1) * 42, y)
	cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	-- (a controller: its top button takes it off the queue, as the right click)
	cell.padRight, cell.padRightWord = true, L.PAD_UNQUEUE
	cell.icon = Skin.Icon(cell, 38)
	cell.icon:SetAllPoints()
	cell.icon:EnableMouse(false)
	cell.count = Skin.Text(cell.icon, "NumberFontNormal", "text")
	cell.count:SetPoint("BOTTOMRIGHT", -3, 3)
	cell:SetScript("OnClick", function(self, button)
		if button == "RightButton" then return ns.Unqueue(self.index) end
		ns.GoToRecipe(self.step.line, self.step.id)
	end)
	Skin.Tooltip(cell, function() return { cell.recipeName or "", U.PadWords(L, "QUEUE_CELL_DESC") } end)
	return cell
end

local function BuildBottom(stage, top)
	local titleProgress = Skin.Caps(stage, L.PROGRESS, "kicker")
	titleProgress:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, top)
	ui.progressTitle = titleProgress
	ui.plan = Skin.SmallButton(stage, L.PLAN, function() ns.OpenPlan() end, L.PLAN_DESC)
	ui.plan:SetPoint("LEFT", titleProgress, "RIGHT", 10, 0)
	local width = (ui.stageWidth - 16) / 3
	-- (placed with the others, for this size: PlaceStage)
	ui.suggestions = {}
	for index = 1, MAX_SUGGEST do ui.suggestions[index] = SuggestionCard(stage, index, top - 16, width) end
	local queueTop = top - 66
	local titleQueue = Skin.Caps(stage, L.QUEUE, "kicker")
	titleQueue:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, queueTop)
	ui.queueTitle = titleQueue
	ui.queueMissing = Skin.Text(stage, "GameTooltipTextSmall", "bad")
	ui.queueMissing:SetPoint("LEFT", titleQueue, "RIGHT", 10, 0)
	ui.queue = {}
	for index = 1, ns.MAX_QUEUE do ui.queue[index] = QueueCell(stage, index, queueTop - 16) end
	ui.queueEmpty = Skin.Text(stage, "GameTooltipTextSmall", "muted")
	ui.queueEmpty:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, queueTop - 26)
	ui.queueEmpty:SetJustifyH("LEFT")
	ui.queueEmpty:SetText(L.QUEUE_EMPTY)
	ui.queueRun = Skin.Button(stage, L.QUEUE_RUN, RunQueue, "main")
	ui.queueRun:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, queueTop - 20)
	Skin.Tooltip(ui.queueRun, L.QUEUE_RUN_DESC)
end

local function BuildPrompt(stage)
	local prompt = CreateFrame("Frame", nil, window)
	prompt:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin + RAIL + 10, -Top())
	prompt:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, 0)
	ui.promptTitle = Skin.Text(prompt, "GameTooltipHeaderText", "gold")
	ui.promptTitle:SetPoint("CENTER", 0, 40)
	ui.promptText = Skin.Text(prompt, "GameTooltipText", "soft")
	ui.promptText:SetPoint("TOP", ui.promptTitle, "BOTTOM", 0, -8)
	ui.promptText:SetWidth(420)
	ui.promptText:SetJustifyH("CENTER")
	ui.reading = Skin.Loading(prompt)
	ui.reading:SetPoint("TOP", ui.promptTitle, "BOTTOM", 0, -8)
	ui.promptButton = Skin.Button(prompt, L.OPEN_PROFESSION, function() if current then PickProfession(current, true) end end, "main")
	ui.promptButton:SetPoint("TOP", ui.promptText, "BOTTOM", 0, -14)
	ui.prompt = prompt
end

local function BuildHeading()
	local left = ui.margin + RAIL + 10 + LIST_WIDTH + STAGE_GAP
	local heading = CreateFrame("Frame", nil, window)
	-- (the game look: in the invisible title's place, the name on the line of the cog)
	if GameLook() then heading:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin, -GAME_HEADING)
	else heading:SetPoint("TOPLEFT", window, "TOPLEFT", left, -ui.margin - 2) end
	heading:SetSize(300, 36)
	ui.headName = Skin.Text(heading, "GameTooltipText", "gold")
	ui.headName:SetPoint("TOPLEFT")
	ui.headSkill = Skin.Text(heading, "GameTooltipText", "text")
	ui.headSkill:SetPoint("LEFT", ui.headName, "RIGHT", 10, 0)
	ui.headKnown = Skin.Text(heading, "GameTooltipTextSmall", "muted")
	ui.headKnown:SetPoint("TOPRIGHT", 0, -2)
	ui.headBar = Skin.ProgressLine(heading, 4)
	ui.headBar:SetPoint("TOPLEFT", ui.headName, "BOTTOMLEFT", 0, -7)
	ui.headNext = Skin.Text(heading, "GameTooltipTextSmall", "muted")
	ui.headNext:SetPoint("TOPLEFT", ui.headBar, "BOTTOMLEFT", 0, -3)
	ui.heading = heading
	ui.gameButton = Skin.SwapButton(window, swap, L.GAME_WINDOW_DESC)
	ui.gameButton:SetPoint("TOPRIGHT", window, "TOPRIGHT", -HeadButtons(), ButtonTop())
	-- The quiet "..." of the profession shown: forgetting it, for those who look there (its icon's right click too).
	ui.more = Skin.RowMore(window, function() ProfessionCard(ui.more, ui.more.known) end, nil, nil,
		{ manual = true, below = true, tip = L.PROFESSION_MORE, tipPad = L.PROFESSION_MORE_PAD })
	ui.more:Hide()
end

-- Sizes -------------------------------------------------------------------------------------------------------

-- What a window of this size makes of each piece: the list's width and the stage's, the columns of cards, the step of
-- each line down the stage; a small window draws its lines closer, a tall one gives them room (each card a little
-- taller).
local function Metrics(width, height)
	local margin = ui.margin
	local m = {}
	local inner = width - margin * 2 - RAIL - 10
	m.listW = math.max(LIST_LEAST, math.min(LIST_MOST, math.floor(inner * 0.33 + 0.5)))
	m.sw = inner - m.listW - STAGE_GAP
	m.sh = height - Top() - margin
	m.perRow = math.max(3, math.floor((m.listW - Skin.SCROLL_WIDTH) / CELL))
	m.cell = math.floor((m.listW - Skin.SCROLL_WIDTH) / m.perRow) -- (the row of icons fills the list's width)
	m.cols = m.sw >= 760 and 3 or 2
	m.cardW = math.floor((m.sw - 8 * (m.cols - 1)) / m.cols)
	local larger = math.max(0, Skin.TextScale() - 1.3) -- (very large words: the timeline and the buttons need more)
	m.hero = HERO_HEIGHT + math.floor((Skin.TextScale() - 1) * 50 + larger * 60) -- (bigger words, a taller piece shown)
	m.cardsTop = m.hero + 26 + math.floor(larger * 24)
	local lines = math.ceil(MAX_CARDS / m.cols)
	-- (the cards, the actions, the crafts that help under their title, the queue)
	local function Natural(step) return m.cardsTop + lines * step + 2 + 36 + 22 + 42 + 8 + 54 end
	m.step = math.max(CARD_LEAST, math.min(CARD_MOST, math.floor((m.sh - Natural(0)) / lines)))
	-- (a tall window: the piece shown takes half of what is left, the parts share the rest)
	m.bonus = math.min(70, math.floor(math.max(0, m.sh - Natural(m.step)) / 2))
	m.hero, m.cardsTop = m.hero + m.bonus, m.cardsTop + m.bonus
	m.cardsRoom = lines * m.step
	m.sugW = math.floor((m.sw - 8 * (MAX_SUGGEST - 1)) / MAX_SUGGEST)
	-- (a tall window: what is left of its height goes between the parts, a little to each)
	local gap = math.min(24, math.floor(math.max(0, m.sh - Natural(m.step)) / 3))
	m.actionsY = m.cardsTop + m.cardsRoom + 2 + gap
	m.progressTop = m.actionsY + 36 + gap
	m.queueTop = m.progressTop + 22 + 42 + 8 + gap
	return m
end

-- The list's pieces for this width and height.
local function PlaceList(m, height)
	ui.search:SetWidth(m.listW)
	-- ("and at skill 250?": its slider beside it when both fit, else under it, and the rows a line lower)
	local keep, words = ui.whatIf:GetText(), 0
	for _, text in ipairs({ L.WHAT_IF_OFF, L.WHAT_IF:format(HIGHEST_SKILL) }) do
		ui.whatIf:SetText(text)
		words = math.max(words, U.Measure(ui.whatIf, "GetStringWidth", 112))
	end
	ui.whatIf:SetText(keep or "")
	local beside = words + 4 + 70 + 30 <= m.listW
	local whatW = beside and math.max(112, math.ceil(words) + 2) or m.listW
	ui.whatIf:SetWidth(whatW)
	ui.slider:ClearAllPoints()
	if beside then
		ui.slider:SetPoint("LEFT", ui.whatIf, "RIGHT", 4, 0)
		ui.slider:SetWidth(math.max(70, m.listW - whatW - 30))
	else
		ui.slider:SetPoint("TOPLEFT", ui.whatIf, "BOTTOMLEFT", 0, -6)
		ui.slider:SetWidth(m.listW - 30)
	end
	local top = LIST_TOP + (beside and 0 or 22)
	ui.rows:ClearAllPoints()
	ui.rows:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin + RAIL + 10, -Top() - top)
	ui.rows:SetSize(m.listW - Skin.SCROLL_WIDTH, math.max(ROW_HEIGHT, height - Top() - top - ui.margin))
end

-- The stage's pieces, from the top: the piece shown, its cards, the actions, the crafts that help, the queue.
local function PlaceStage(m)
	local stage = ui.stage
	stage:ClearAllPoints()
	stage:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin + RAIL + 10 + m.listW + STAGE_GAP, -Top())
	stage:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -ui.margin, ui.margin)
	local sw = m.sw
	ui.hero:SetSize(sw, m.hero)
	ui.art:SetSize(m.hero - 8, m.hero - 8)
	if ui.model then ui.model:SetSize(126, m.hero - 4) end
	ui.materials:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -m.hero - 9)
	ui.toShopping:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, -m.hero - 3)
	-- (the words of the piece: what is left of the width after its icon and the model's room)
	local right = sw - 16 - PLATE - 14 - 128
	ui.heroRight = right
	ui.kicker:SetWidth(right)
	ui.title:SetWidth(right)
	-- (a taller piece: a second line for who knows it, under a source as much higher)
	local second = math.ceil(14 * Skin.TextScale())
	local two = m.bonus >= second
	m.two = two
	FitWords()
	ui.source:SetPoint("BOTTOMLEFT", ui.hero, "BOTTOMLEFT", 16 + PLATE + 14, 26 + (two and second or 0))
	ui.people:SetWordWrap(two)
	ui.people:SetMaxLines(two and 2 or 1)
	ui.timeline:SetWidth(right)
	for index, card in ipairs(ui.cards) do PlaceCard(card, index) end
	local y = -m.actionsY
	ui.minus:ClearAllPoints()
	ui.minus:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y - 2)
	ui.create:ClearAllPoints()
	ui.create:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, y)
	ui.target:ClearAllPoints()
	ui.target:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y + 4)
	ui.target:SetPoint("RIGHT", ui.create, "LEFT", -16, 0)
	-- (its two lines one under the other, at every size of text)
	ui.target:SetHeight(math.max(30, math.ceil(U.Measure(ui.target.label, "GetStringHeight", 12) + U.Measure(ui.target.name, "GetStringHeight", 14) + 2)))
	ui.runBand:ClearAllPoints()
	ui.runBand:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y)
	ui.runBand:SetSize(sw, 36)
	local stop = math.max(90, (ui.runStop:GetWidth() or 0) + 12)
	ui.runLeft:SetPoint("TOPRIGHT", ui.runBand, "TOPRIGHT", -stop, -3)
	ui.runBar:SetWidth(sw - 40 - stop)
	ui.actionNote:ClearAllPoints()
	ui.actionNote:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, y - 6)
	ui.actionNote:SetWidth(sw)
	ui.progressTitle:ClearAllPoints()
	ui.progressTitle:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -m.progressTop)
	for index, card in ipairs(ui.suggestions) do
		card:SetSize(m.sugW, 42)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", stage, "TOPLEFT", (index - 1) * (m.sugW + 8), -(m.progressTop + 22))
	end
	ui.queueTitle:ClearAllPoints()
	ui.queueTitle:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -m.queueTop)
	-- (the cells close up a little before the button goes under them)
	local run = ui.queueRun:GetWidth() or 0
	local cell = math.max(36, math.min(42, math.floor((sw - run - 12) / ns.MAX_QUEUE)))
	for index, button in ipairs(ui.queue) do
		button:SetSize(cell - 4, cell - 4)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", stage, "TOPLEFT", (index - 1) * cell, -(m.queueTop + 16))
	end
	ui.queueEmpty:ClearAllPoints()
	ui.queueEmpty:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -(m.queueTop + 26))
	ui.queueEmpty:SetWidth(math.max(60, sw - run - 12))
	ui.queueRun:ClearAllPoints()
	ui.queueRun:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, -(m.queueTop + 20))
	ui.promptText:SetWidth(math.min(420, sw - 40))
	-- (the heading over the stage, but in the game look: in the bar)
	if not GameLook() then
		ui.heading:ClearAllPoints()
		ui.heading:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin + RAIL + 10 + m.listW + STAGE_GAP, -ui.margin + 6)
	end
	FitHeading()
end

-- Every piece for this size (called at once, at each change of the size, as the window opens).
local function Layout(self, width, height)
	local pageWidth = width - ui.margin * 2 - RAIL - 10
	local m = Metrics(width, height)
	ui.m, ui.stageWidth, ui.perRow = m, m.sw, m.perRow
	PlaceList(m, height)
	PlaceStage(m)
	ns.PageSize(pageWidth)
	ns.BookSize(pageWidth, height - Top() - ui.margin)
	-- (what is drawn from the width, drawn again; the counts of the bags as they were)
	if self:IsShown() then ns.Draw(true) end
	-- (the book's spells follow their rows: out of a fight only, as ns.BookPlace itself holds)
	ns.BookPlace()
end

local function Build(self)
	window = self
	local margin = self.margin
	ui = { margin = margin, rail = {}, cards = {}, treeRows = {}, pageButtons = {}, headerPool = {}, rowPool = {}, gridPool = {} }
	ui.m = Metrics(WIDTH, Height())
	ui.stageWidth, ui.perRow = ui.m.sw, ui.m.perRow
	BuildList()
	local stage = CreateFrame("Frame", nil, window)
	stage:SetPoint("TOPLEFT", window, "TOPLEFT", margin + RAIL + 10 + LIST_WIDTH + STAGE_GAP, -Top())
	stage:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin, margin)
	ui.stage = stage
	BuildHero(stage)
	local materials = Skin.Caps(stage, L.MATERIALS, "kicker")
	ui.materials = materials
	materials:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -HERO_HEIGHT - 9)
	ui.toShopping = Skin.SmallButton(stage, L.TO_SHOPPING, function()
		local recipe = Selected()
		if not recipe then return end
		W.Print(L.TO_SHOPPING_DONE:format(ns.ToShopping(recipe, math.max(amount, 1))))
	end, L.TO_SHOPPING_DESC)
	ui.toShopping:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, -HERO_HEIGHT - 3)
	ui.treeToggle = Skin.SmallButton(stage, L.TREE, function()
		showTree = not showTree
		Skin.Play("click")
		ns.Draw()
	end, L.TREE_DESC)
	ui.treeToggle:SetPoint("LEFT", materials, "RIGHT", 10, 0)
	ui.guildAsk = Skin.SmallButton(stage, L.GUILD_ASK, function()
		local recipe = Selected()
		if recipe then ns.GuildAsk(recipe.id) end
	end, L.GUILD_ASK_DESC)
	ui.guildAsk:SetPoint("LEFT", ui.treeToggle, "RIGHT", 6, 0)
	local bottom = BuildActions(stage)
	BuildBottom(stage, bottom)
	BuildPrompt(stage)
	BuildHeading()
	window:HookScript("OnShow", function() ns.Draw() end)
	window:HookScript("OnHide", function()
		-- (the enchant's item picker goes with the bench: it chose for a recipe no longer on screen)
		if picker then picker:Hide() end
		ns.SetPreviewRank(nil) -- (another skill looked at: for this visit)
		if not leaving and atBench and not swap.game then ns.CloseProfession() end
	end)
	ns.OnChanged(function() ns.Draw() end)
end

local function Create()
	local shorter = TOP - Top() -- (the game look: its heading in the bar, the window as much less tall)
	Skin.Window({ name = "WandererProfessionsWindow", title = L.TITLE, settings = { "module:professions", "PROFESSIONS_GUILD", "PROFESSIONS_GATHERAHEAD", "PROFESSIONS_TRACKSWAP" }, help = L.HELP_TIP,
		point = { "CENTER", UIParent, "CENTER", 0, 30 }, save = "professionsPos", key = "professions",
		width = WIDTH, height = Height(), minWidth = WIDTH_LEAST,
		minHeight = HEIGHT_LEAST - shorter, maxWidth = WIDTH_MOST, maxHeight = HEIGHT_MOST - shorter,
		Build = Build, Layout = Layout })
end


-- With the game's window -------------------------------------------------------------------------------------

local function HookGameWindow()
	-- Kept off-screen, not tucked (the Swap default): the same frame is the profession book (opened with no trade skill, the
	-- swap is then not wanted) and that is only known once TRADE_SKILL_SHOW came, after the game showed it.
	if _G.ProfessionsFrame and swap then swap:Hook() end
end

-- The workbench is shown (Swap calls this when ours is chosen during a visit).
local function ShowWorkbench()
	if not window then Create() end
	if window:IsShown() then ns.Draw() else window:Show() end
end

function ns.UseGameWindow() swap:GameOnce() end

function ns.UseWorkbench() swap:UseWanderer(false) end

local function Arrive()
	if not ns.On() then return end
	HookGameWindow()
	local line = ns.ReadLive()
	local fromBench = pending ~= nil
	pending = nil
	atBench = line ~= nil
	-- (someone else's list, or the guild's: the game's window, as it is)
	if not line then return swap:Place() end
	if line ~= current then ns.SetPreviewRank(nil) end
	current, openedAt = line, GetTime()
	if ns.Recipes(line) == nil then C_Timer.After(READ_MOST + 0.1, ns.Draw) end -- (nothing came: the way out again)
	ns.DB().last = line
	if ns.CurrentPage() == "book" then ns.SetPage(nil) end -- (opened for a trade: its page)
	if not swap.visiting then swap:Start() end
	if not swap.game and (Replaces() or fromBench) then
		ns.UseWorkbench()
	else
		ns.UseGameWindow()
	end
end

local function Leave()
	atBench = false
	ns.ForgetRun()
	ns.ForgetLive()
	if picker then picker:Hide() end
	-- (going from one profession to another: the game closes the first, the window stays)
	if pending then return swap:Place() end
	swap:End()
	if window and window:IsShown() then
		leaving = true
		window:Hide()
		leaving = false
	end
end

function ns.Toggle()
	if not ns.On() then return ns.SayOff() end
	if window and window:IsShown() then return window:Hide() end
	-- (the game's window on screen, asked for: the workbench takes its place again)
	if atBench and swap.game then return ns.UseWorkbench() end
	ns.Open()
end

function ns.Open()
	if not ns.On() then return ns.SayOff() end
	if not window then Create() end
	-- (no trade open: the book of your professions, the page that opens the workbench)
	if not atBench then ns.SetPage("book") end
	if window:IsShown() then ns.Draw() else window:Show() end
end

-- A recipe on the bench, from another addon's window.
function ns.OpenRecipe(line, id)
	ns.Open()
	if ns.On() then ns.GoToRecipe(line, id) end
end

ns.State = function() return { current = current, mode = swap and swap.game and "game" or "wanderer", atBench = atBench, entries = entries, ui = ui } end -- (tests)

-- Init -----------------------------------------------------------------------------------------------------------

BINDING_HEADER_WANDERERPROFESSIONS = "Wanderer: " .. W.ModuleName("professions")
BINDING_NAME_WANDERERPROFESSIONS_TOGGLE = L.TITLE
function WandererProfessions_Toggle() if ns.ready then ns.Toggle() end end -- (nothing before Init has passed Wanderer's check)

local keys -- (Skin.TakeGameKeys: the game's key for the professions opens the workbench; made in Init)

local readSoon = U and U.Debounce(0.1, function()
	if atBench then
		ns.ReadLive()
		ns.Changed()
	end
end)

-- (his list whole a moment after he opens; each purchase or sale sends one more)
local visitSoon = U and U.Debounce(0.3, function() if ns.On() then ns.Rare.Visit() end end)

local function OnEvent(_, event, unit, second, spell)
	-- (always: the game's window must come back even when the addon was switched off meanwhile)
	if event == "TRADE_SKILL_CLOSE" then return Leave() end
	if event == "SKILL_LINES_CHANGED" then
		keys.Apply()
		if ns.On() then ns.SkillsChanged() end
	end
	if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then return ns.ForgetBlocked(unit, second) end
	if not ns.On() then return end
	if event == "UNIT_SPELLCAST_START" then return ns.CraftStarted(U.Clean(spell)) end
	if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then return ns.CraftStopped(U.Clean(spell)) end
	if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
		ns.ReadMerchant()
		return visitSoon()
	end
	if event == "TRADE_SKILL_SHOW" then
		Arrive()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if unit == "player" then ns.CraftDone(U.Clean(spell)) end
	elseif event == "BAG_UPDATE_DELAYED" or event == "GET_ITEM_INFO_RECEIVED" then
		if window and window:IsShown() then ns.Changed() end
	else
		readSoon()
	end
end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	-- (the controller's wheel: the workbench in front of the game's window, when it replaces it)
	Skin.PadStandIn({ micro = _G.ProfessionMicroButton, binding = "TOGGLEPROFESSIONBOOK",
		wanted = function() return ns.On() and Replaces() end,
		game = function()
			local book = _G.ProfessionsBookFrame
			return book and book:IsShown() and book or _G.ProfessionsFrame
		end,
		open = function() ns.Open() end, window = function() return window end })
	-- (switched on or off: the maps too, which draw this addon's gathering spots)
	local function Switched()
		ns.Changed()
		ns.GatherChanged()
	end
	W.RegisterModule({
		key = "professions",
		addon = ADDON,
		slash = "/wprofessions",
		title = W.ModuleName("professions"),
		news = L.NEWS_LINES,
		defaults = { enabled = true, replace = true, takeKey = true, guild = false, gatherAhead = false,
			trackReminder = true, trackSwap = false, trackEvery = 12, recipeTip = true },
		launcher = { label = L.TITLE, open = function() ns.Toggle() end },
		refresh = Switched,
		options = function(o)
			local enabled = o.Checkbox("professions", "enabled", L.MODULE_SWITCH:format(W.ModuleName("professions")), L.ENABLE_DESC, Switched)
			local on = o.IsOn("professions", "enabled")
			o.Under(o.Button(L.TITLE, L.OPEN, L.OPEN_DESC, function()
				o.CloseSettings()
				ns.Open()
			end), enabled, on)
			o.Under(o.Button(L.RARE_TITLE, L.OPEN, L.RARE_OPEN_DESC, function()
				o.CloseSettings()
				ns.OpenRare()
			end), enabled, on)
			o.Under(o.Button(L.FISH_TITLE, L.OPEN, L.FISH_OPEN_DESC, function()
				o.CloseSettings()
				ns.OpenFish()
			end), enabled, on)
			o.Under(o.Checkbox("professions", "replace", L.REPLACE, L.REPLACE_DESC, ns.Changed), enabled, on)
			o.Under(o.Checkbox("professions", "takeKey", L.TAKE_KEY, L.TAKE_KEY_DESC, ns.Changed), enabled, on)
			o.Under(o.Checkbox("professions", "guild", L.GUILD, L.GUILD_DESC, ns.Changed), enabled, on)
			o.Under(o.Checkbox("professions", "recipeTip", L.RECIPE_TIP, L.RECIPE_TIP_DESC), enabled, on)
			-- (greyed without a gathering trade; it needs the layer of the Maps module, which draws the spots)
			local ahead = o.Under(o.Checkbox("professions", "gatherAhead", L.GATHER_AHEAD, L.GATHER_AHEAD_DESC, ns.GatherChanged), enabled, on)
			ahead.usable = function() return ns.GatherJobs()[1] ~= nil end
			o.Needs(ahead, function()
				local maps = _G.WandererMaps ~= nil and W.Settings("maps")
				return maps and maps.enabled and maps.gather ~= false or false
			end, L.MODULE_NEEDED:format(W.ModuleName("maps")))
			-- (the tracking: a notice when it is gone, on; the two taking turns for who has both trades, off)
			local remind = o.Under(o.Checkbox("professions", "trackReminder", L.TRACK_REMINDER, L.TRACK_REMINDER_DESC, ns.TrackingChanged), enabled, on)
			remind.usable = function() return ns.GatherJobs()[1] ~= nil end
			local alternate = o.Under(o.Checkbox("professions", "trackSwap", L.TRACK_SWAP, L.TRACK_SWAP_DESC, ns.TrackingChanged), enabled, on)
			alternate.usable = function() return ns.TrackingBoth() end
			local every = o.Under(o.Dropdown("PROFESSIONS_TRACK_EVERY", L.TRACK_EVERY, L.TRACK_EVERY_DESC, "12",
				{ { "8", L.TRACK_SECONDS:format(8) }, { "12", L.TRACK_SECONDS:format(12) }, { "20", L.TRACK_SECONDS:format(20) },
					{ "30", L.TRACK_SECONDS:format(30) } },
				function() return tostring(tonumber(ns.Settings().trackEvery) or 12) end,
				function(value)
					local settings = W.Settings("professions")
					if settings then settings.trackEvery = tonumber(value) or 12 end
				end), alternate, o.IsOn("professions", "trackSwap"))
			every.usable = function() return ns.TrackingBoth() end
		end,
	})
	SLASH_WANDERERPROFESSIONS1 = "/wprofessions"
	SLASH_WANDERERPROFESSIONS2 = "/wprof"
	SlashCmdList.WANDERERPROFESSIONS = function(text)
		if (text or ""):lower():find("^%s*tracking") then
			for _, line in ipairs(ns.TrackingDump()) do W.Print(line) end
			return
		end
		if (text or ""):lower():find("^%s*stock") then return ns.OpenRare() end
		if (text or ""):lower():find("^%s*fish") then return ns.OpenFish() end
		if (text or ""):lower():find("^%s*dump") then
			ns.Dump()
			return W.Print(L.DUMP_DONE)
		end
		ns.Toggle()
	end
	swap = Skin.Swap({
		frame = function() return _G.ProfessionsFrame end,
		wanted = function() return atBench and ns.On() end,
		choose = function() end, -- (this visit only: the choice is not kept)
		link = L.TITLE, linkTip = L.BACK_TO_BENCH_DESC, point = { "TOPLEFT", "TOPRIGHT", 6, -4 },
		onWanderer = ShowWorkbench,
		onGame = function()
			if window and window:IsShown() then
				leaving = true
				window:Hide()
				leaving = false
			end
		end,
	})
	-- The game's key for the professions opens the workbench.
	keys = Skin.TakeGameKeys({ key = "professionsKey", map = { TOGGLEPROFESSIONBOOK = "WANDERERPROFESSIONS_TOGGLE" },
		wanted = function() return ns.On() and ns.Settings().takeKey and Replaces() end })
	W.WhenLoaded("Blizzard_Professions", HookGameWindow)
	-- (switched off with the workbench open: it goes, and the game's window comes back)
	ns.OnChanged(function()
		keys.Apply()
		swap:Place()
		if window and window:IsShown() and not ns.On() then
			leaving = true
			window:Hide()
			leaving = false
		end
	end)
	ns.InitGearOffers()
	ns.InitGuild()
	ns.InitTracking()
	ns.InitTooltip()
	ns.InitRare()
	ns.InitFish()
	W.OnCharacterForgotten(ns.ForgetCharacter)
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
		"NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "MERCHANT_SHOW", "MERCHANT_UPDATE", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
		pcall(events.RegisterEvent, events, event)
	end
	for _, event in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }) do
		events:RegisterUnitEvent(event, "player")
	end
	events:SetScript("OnEvent", OnEvent)
	ns.ready = true
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
