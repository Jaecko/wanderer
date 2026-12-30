local _, ns = ...
local L = ns.L

-- The workbench's other pages, on the rail under your professions: Merchant's Favor, your characters, the camp
-- objects, the Writs, the specializations. One way of drawing them all: a heading saying what it is, what it
-- knows, a few switches, then rows made of an icon, two lines and one action.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

-- (the kit's rich row: as many as the page holds)
local ROW_HEIGHT = Skin.ROW.rich
local LIST_TOP = 72
local ACTION_RIGHT, NOTE_LEFT = 6, 4 + 36 + 9 -- (a row's button from the row's edge; its words after its icon)
local EMPTY = {}
local ICONS = { book = "Interface\\Icons\\INV_Misc_Book_09", favor = "Interface\\Icons\\INV_Misc_Coin_02", people = "Interface\\Icons\\INV_Misc_GroupLooking",
	camp = "Interface\\Icons\\Spell_Fire_Fire", writs = "Interface\\Icons\\INV_Scroll_03", specs = "Interface\\Icons\\INV_Misc_Book_11",
	stock = "Interface\\Icons\\INV_Crate_01", fish = "Interface\\Icons\\Trade_Fishing" } -- (stock, fish: windows of their own, RarePage.lua, FishPage.lua)
ns.PAGE_ICONS = ICONS

local page, widgets
local pageWidth -- (what the workbench gives the page: its sub-title takes the width the search and the switches leave)
local offset = 0
local switches = { favorMine = true, favorAfford = false, writsAll = false }
local query = ""

local function Toggle(key)
	return function()
		switches[key], offset = not switches[key], 0
		ns.Draw()
	end
end

local function ReachesPlace(place, title, words)
	return { label = L.GO_THERE, tip = L.GO_DESC, run = function() ns.GoThere(place.map, place.x, place.y, title, words) end }
end

local function FactionFits(row)
	return not row.f or row.f == (UnitFactionGroup("player") or ""):sub(1, 1)
end

-- What one recipe looks like, known or not (its profession may never have been opened here).
local function Describe(spell)
	local line = ns.LineOf(spell)
	return line and (ns.FindRecipe(line, spell) or ns.DescribeRecipe(line, spell)) or nil
end

local function MyLines()
	local lines = {}
	for _, profession in ipairs(ns.Professions()) do lines[profession.line] = profession end
	return lines
end

-- Merchant's Favor -------------------------------------------------------------------------------------------

local function Reputation(favor)
	if not favor.rep then return nil, true end
	-- (the same recipes on both sides, each with its own faction)
	local factions = (ns.PROF_FAVOR or EMPTY).factions or EMPTY
	local name, standing = U.Faction(factions[(UnitFactionGroup("player") or ""):sub(1, 1)] or favor.rep[1])
	local word = _G["FACTION_STANDING_LABEL" .. favor.rep[2]] or ""
	return L.STANDING_WITH:format(word, name or "?"), (standing or 0) >= favor.rep[2]
end

local function Bound(item)
	local bind = item and (ns.ItemTraits(item))
	return bind and L[bind] or nil
end

local function FavorRow(spell, have, mine, goal)
	local recipe = Describe(spell)
	local favor = ns.FavorOf(spell)
	if not (recipe and favor and favor.cost) then return nil end
	local affordable = have and have >= favor.cost
	if switches.favorMine and not mine[recipe.line] then return nil end
	if switches.favorAfford and not affordable then return nil end
	local reputation, standing = Reputation(favor)
	local isGoal = goal == spell
	return { cost = favor.cost, goal = isGoal, icon = recipe.icon, quality = recipe.item and U.ItemQuality(recipe.item), item = recipe.item,
		title = isGoal and Skin.Colorize(recipe.name, "gold") or recipe.name, note = ns.Joined(mine[recipe.line] and mine[recipe.line].name, reputation and Skin.Colorize(reputation, standing and "soft" or "bad"), Bound(recipe.item)),
		right = Skin.Colorize(tostring(favor.cost), affordable and "good" or "soft"), faded = recipe.learned,
		action = { label = isGoal and L.FAVOR_GOAL_OFF or L.FAVOR_GOAL, tip = L.FAVOR_GOAL_DESC, run = function() ns.SetFavorGoal(not isGoal and spell or nil) end },
		onClick = recipe.learned and function() ns.GoToRecipe(recipe.line, spell) end or nil }
end

local function FavorView()
	local have, goal = ns.FavorAmount(), ns.FavorGoal()
	local mine = MyLines()
	local rows, spells = {}, ns.FavorSpells()
	for _, spell in ipairs(spells) do
		local row = FavorRow(spell, have, mine, goal)
		if row then rows[#rows + 1] = row end
	end
	table.sort(rows, function(a, b)
		if a.goal ~= b.goal then return a.goal end
		if a.cost ~= b.cost then return a.cost < b.cost end
		return a.title < b.title
	end)
	local info = goal and ns.FavorOf(goal)
	local recipe = goal and Describe(goal)
	local place = (ns.PROF_FAVOR or EMPTY).merchants
	for _, merchant in ipairs(place or EMPTY) do
		if FactionFits(merchant) then
			place = merchant
			break
		end
	end
	return { title = L.PAGE_FAVOR, sub = have and L.FAVOR_HAVE:format(have) or L.FAVOR_UNKNOWN,
		sub2 = have and recipe and info and L.FAVOR_GOAL_LINE:format(recipe.name, have, info.cost) or nil,
		share = have and info and info.cost and math.min(have / info.cost, 1) or nil, rows = rows,
		-- (what leaves the page empty: nothing known, else a switch)
		empty = not spells[1] and L.FAVOR_EMPTY or switches.favorAfford and L.FAVOR_EMPTY_AFFORD or switches.favorMine and L.FAVOR_EMPTY_MINE or L.FAVOR_EMPTY,
		go = place and place.map and ReachesPlace(place, L.PAGE_FAVOR, L.FAVOR_MERCHANTS) or nil,
		switches = { { label = L.FAVOR_MINE, on = switches.favorMine, tip = L.FAVOR_MINE_DESC, run = Toggle("favorMine") },
			{ label = L.FAVOR_AFFORD, on = switches.favorAfford, tip = L.FAVOR_AFFORD_DESC, run = Toggle("favorAfford") } } }
end

-- Your characters ------------------------------------------------------------------------------------------

local function PeopleRow(who)
	local crafts = {}
	for _, craft in ipairs(type(who.entry and who.entry.crafts) == "table" and who.entry.crafts or EMPTY) do
		crafts[#crafts + 1] = craft.name .. " " .. craft.rank .. "/" .. craft.max
	end
	local waits, tips = {}, { who.name }
	for _, craft in ipairs(crafts) do tips[#tips + 1] = craft end
	for _, cooldown in ipairs(ns.CooldownsOf(who)) do
		local state = cooldown.left and ns.WaitWords(cooldown.left) or Skin.Colorize(L.READY, "good")
		tips[#tips + 1] = cooldown.name .. " : " .. state
		if #waits < 2 then waits[#waits + 1] = state end
	end
	local r, g, b = U.ClassColor(who.class)
	return { icon = "Interface\\Icons\\ClassIcon_" .. tostring(who.class or "Warrior"), title = who.name, titleColor = r and { r, g, b } or nil,
		note = crafts[1] and table.concat(crafts, U.SEPARATOR) or L.PEOPLE_NO_CRAFT, right = table.concat(waits, U.SEPARATOR), tip = tips[2] and tips or nil }
end

local function PeopleView()
	local rows = {}
	if query ~= "" then
		for _, found in ipairs(ns.WhoKnows(query)) do
			local recipe = Describe(found.id)
			local names = table.concat(found.who, ", ")
			rows[#rows + 1] = { icon = recipe and recipe.icon, item = recipe and recipe.item, title = found.name, names = found.who, tip = { found.name, names },
				onClick = ns.Profession(found.line) and function() ns.GoToRecipe(found.line, found.id) end or nil }
		end
	else
		for _, who in ipairs(W.Characters()) do rows[#rows + 1] = PeopleRow(who) end
	end
	return { title = L.PAGE_PEOPLE, sub = L.PEOPLE_SUB, search = true, rows = rows, empty = L.NOTHING_FOUND }
end

-- Camp objects -----------------------------------------------------------------------------------------------

local function CampView()
	local mine = MyLines()
	local rows = {}
	for spell, camp in pairs(ns.PROF_CAMP or EMPTY) do
		local recipe = Describe(spell)
		local profession = recipe and mine[recipe.line]
		if profession then
			local left = recipe.learned and ns.CooldownLeft(recipe)
			local can = recipe.learned and ns.CanMake(recipe) or 0
			local state
			if not recipe.learned then
				state = Skin.Colorize(L.NOTE_TO_LEARN, "muted")
			elseif left then
				state = ns.WaitWords(left)
			else
				state = Skin.Colorize(can > 0 and L.PROGRESS_CAN:format(can) or L.PROGRESS_SHORT, can > 0 and "good" or "soft")
			end
			local blueprint
			if camp.blueprint then
				local label, known = U.ItemLabel(camp.blueprint, ns.Changed)
				blueprint = known and label or nil
			end
			rows[#rows + 1] = { order = camp.tier * 1000 + camp.skill, icon = recipe.icon, item = recipe.item, title = recipe.name, right = state,
				note = L.CAMP_TIER:format(camp.tier, camp.skill) .. (blueprint and U.SEPARATOR .. L.CAMP_BLUEPRINT:format(blueprint) or ""),
				faded = not recipe.learned, onClick = function() ns.GoToRecipe(recipe.line, spell) end }
		end
	end
	table.sort(rows, function(a, b) return a.order < b.order end)
	return { title = L.PAGE_CAMP, sub = L.CAMP_SUB, rows = rows, empty = L.CAMP_EMPTY }
end

-- Writs ---------------------------------------------------------------------------------------------------------

local function WritRow(item, writ, held, mine)
	local recipe = Describe(writ.spell)
	if not recipe or not (held > 0 or (switches.writsAll and mine[recipe.line])) then return nil end
	local name = U.ItemLabel(item, ns.Changed)
	local product = recipe.item and U.ItemName(recipe.item) or recipe.name
	local can = recipe.learned and ns.CanMake(recipe) or 0
	local state
	if not mine[recipe.line] then
		state = Skin.Colorize(L.WRIT_NOT_YOURS, "muted")
	elseif not recipe.learned then
		state = Skin.Colorize(L.NOTE_TO_LEARN, "muted")
	else
		state = Skin.Colorize(can > 0 and L.PROGRESS_CAN:format(can) or L.PROGRESS_SHORT, can > 0 and "good" or "soft")
	end
	return { order = (held > 0 and 0 or 1), name = name or "", icon = U.ItemIcon(item), item = item, title = name or "", right = state, faded = held == 0,
		note = L.WRIT_ASKS:format(writ.count or 1, product) .. (writ.map and U.SEPARATOR .. (U.MapName(writ.map) or "") or ""),
		action = writ.map and writ.x and writ.y and ReachesPlace(writ, name or "", L.PAGE_WRITS) or nil,
		onClick = recipe.learned and function() ns.GoToRecipe(recipe.line, writ.spell) end or nil }
end

local function WritsView()
	local mine = MyLines()
	local rows = {}
	for item, writ in pairs(ns.PROF_WRITS or EMPTY) do
		local row = WritRow(item, writ, U.ItemCount(item) or 0, mine)
		if row then rows[#rows + 1] = row end
	end
	table.sort(rows, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		return a.name < b.name
	end)
	return { title = L.PAGE_WRITS, sub = L.WRITS_SUB, rows = rows, empty = L.WRITS_EMPTY,
		switches = { { label = L.WRITS_ALL, on = switches.writsAll, tip = L.WRITS_ALL_DESC, run = Toggle("writsAll") } } }
end

-- A page told as a journey (Skin.PictureList, Skin.Story): the book and the specializations ------------------------

local LIST_LEAST, LIST_MOST, FOLIO_GAP, FOLIO_PAD = 250, 330, 12, 14
local MOST_OPENED = 6 -- (recipes shown before "and %d more")

-- The words of the page, its tiles on the left, its story on the right, and a foot under the story that never scrolls.
-- spec: Skin.PictureList's. folio:Draw(entries, chosen, key, footHeight, tell(story)): key says whose story it is (another
-- one: from its top); folio:Empty(words): nothing to show.
function ns.Folio(parent, left, top, spec)
	local folio = { frame = CreateFrame("Frame", nil, parent), width = 0, height = 0 }
	local frame = folio.frame
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", left, -top)
	folio.title = Skin.Text(frame, "GameTooltipHeaderText", "gold")
	folio.title:SetPoint("TOPLEFT", 0, -2)
	folio.sub = Skin.Text(frame, "GameTooltipText", "soft")
	folio.sub:SetPoint("TOPLEFT", folio.title, "BOTTOMLEFT", 0, -4)
	folio.sub:SetJustifyH("LEFT")
	folio.list = Skin.PictureList(frame, spec)
	folio.panel = Skin.Panel(frame)
	folio.area = Skin.Scroller(folio.panel, { inside = true })
	folio.area:EnableMouse(true)
	folio.area.padTip = true
	folio.story = Skin.Story(folio.area, { seal = 30 })
	folio.empty = Skin.Empty(frame)
	frame:HookScript("OnHide", function()
		folio.list:Rest()
		folio.story:Rest()
	end)
	function folio:Size(width, height) self.width, self.height = math.floor(width), math.floor(height) end
	function folio:Lay(foot)
		local width, height = self.width, self.height
		frame:SetSize(width, height)
		-- (the workbench's buttons stand at the right of the title)
		self.sub:SetWidth(math.max(300, width - 198))
		local first = math.floor(2 + U.Measure(self.title, "GetStringHeight", 18) + 4 + U.Measure(self.sub, "GetStringHeight", 14) + 12)
		local tall = math.max(80, height - first)
		self.empty:ClearAllPoints()
		self.empty:SetPoint("TOPLEFT", 20, -first - Skin.EMPTY_TOP)
		self.empty:SetPoint("TOPRIGHT", -20, -first - Skin.EMPTY_TOP)
		local side = self:Side()
		self.list:ClearAllPoints()
		self.list:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -first)
		self.list:SetSize(side, tall)
		self.panel:ClearAllPoints()
		self.panel:SetPoint("TOPLEFT", frame, "TOPLEFT", side + FOLIO_GAP, -first)
		self.panel:SetSize(width - side - FOLIO_GAP, tall)
		self.area:ClearAllPoints()
		self.area:SetPoint("TOPLEFT", self.panel, "TOPLEFT", FOLIO_PAD, -FOLIO_PAD)
		self.area:SetSize(self:Inner(), math.max(40, tall - 2 * FOLIO_PAD - (foot > 0 and foot + 8 or 0)))
	end
	-- (the tiles: a third of the page, wider with large letters)
	function folio:Side()
		local grown = math.max(1, Skin.TextScale())
		return math.floor(math.min(self.width * 0.38, math.max(LIST_LEAST * grown, math.min(LIST_MOST, self.width * 0.3))))
	end
	function folio:Inner() return self.width - self:Side() - FOLIO_GAP - 2 * FOLIO_PAD end
	function folio:Draw(entries, chosen, key, foot, tell)
		self.empty:Hide()
		self.list:Show()
		self.panel:Show()
		self:Lay(foot)
		self.list:Draw(entries, chosen)
		if key ~= self.key then
			self.key = key
			self.area:ScrollTo(0)
			self.list:Seek(chosen)
		end
		self.story:Begin()
		tell(self.story)
		self.story:End()
	end
	function folio:Empty(words)
		self:Lay(0)
		self.list:Hide()
		self.panel:Hide()
		self.empty:SetText(words)
		self.empty:Show()
	end
	return folio
end

-- An icon as the picture of a tile or a banner: its middle, as wide as the place it takes.
function ns.IconArt(icon)
	return function(texture, aspect)
		texture:SetTexture(icon)
		local half = 0.43 / math.max(1, aspect)
		texture:SetTexCoord(0.07, 0.93, 0.5 - half, 0.5 + half)
	end
end

-- Recipes on the road, in the order they open: the first ones, the others behind a click.
function ns.TellRecipes(story, recipes, words, unfolded, unfold)
	if not recipes[1] then return end
	story:Head(words, 18)
	story:Road()
	local shown = (unfolded or #recipes <= MOST_OPENED + 1) and #recipes or MOST_OPENED
	for index = 1, shown do
		local recipe = recipes[index]
		local link = recipe.item and select(2, U.ItemInfo(recipe.item))
		story:Step({ name = recipe.name, kind = recipe.learned and "done" or "open", role = "text", stateRole = recipe.learned and "good" or "soft",
			state = recipe.learned and L.CHIP_READ or recipe.orange and L.COLOR_RED:format(recipe.orange) or nil, link = U.Clean(link),
			face = function(texture) texture:SetTexture(recipe.icon) end,
			run = ns.FindRecipe(recipe.line, recipe.id) and function() ns.GoToRecipe(recipe.line, recipe.id) end or nil })
	end
	if shown < #recipes then
		story:Step({ name = L.BOOK_MORE:format(#recipes - shown), number = "+", kind = "open", state = L.JOURNEY_SHOW, run = unfold })
	end
end

function ns.Level() return U.Clean(U.Safe(UnitLevel, "player")) or 0 end
function ns.Knows(spell) return U.Clean(U.Safe(IsPlayerSpell, spell)) and true or false end

-- Specializations: the ways of a profession, what each opens and asks ----------------------------------------------

local specs, specWidth, specHeight = nil, 818, 512
local pickedSpec, gainsOpen

-- The recipes a specialization opens, in the order they do.
local function Gains(line, spell)
	local list = {}
	for id, row in pairs(ns.PROF_RECIPES and ns.PROF_RECIPES[line] or EMPTY) do
		if row.sp == spell and FactionFits(row) then
			local recipe = ns.FindRecipe(line, id) or ns.DescribeRecipe(line, id)
			if recipe then list[#list + 1] = recipe end
		end
	end
	table.sort(list, function(a, b)
		if (a.orange or 0) ~= (b.orange or 0) then return (a.orange or 0) < (b.orange or 0) end
		return a.name < b.name
	end)
	return list
end

-- The ways of this profession: { header } and { way, name, chosen, open }, the one you follow first.
local function Ways(line)
	local profession, level = ns.Profession(line, true), ns.Level()
	local groups, seen, mine = { {}, {}, {} }, {}, nil
	for _, way in ipairs(ns.PROF_SPECS and ns.PROF_SPECS[line] or EMPTY) do
		-- (each side has its own quest for the same specialization)
		if FactionFits(way) and not seen[way.spell] then
			seen[way.spell] = true
			local entry = { way = way, line = line, name = U.SpellName(way.spell) or "?", chosen = ns.Knows(way.spell), rank = profession and profession.rank or 0, level = level }
			entry.open = entry.rank >= (way.skill or 0) and level >= (way.level or 0)
			if entry.chosen then mine = mine or entry end
			local group = groups[entry.chosen and 1 or entry.open and 2 or 3]
			group[#group + 1] = entry
		end
	end
	local list = {}
	local heads = mine and { L.SPEC_CHOSEN, L.SPEC_OTHERS } or { nil, L.JOURNEY_NOW, L.JOURNEY_LATER }
	for number = 1, 3 do
		if groups[number][1] and heads[number] then list[#list + 1] = { header = heads[number] } end
		if number == 3 and mine and groups[3][1] and not groups[2][1] then list[#list + 1] = { header = L.SPEC_OTHERS } end
		for _, entry in ipairs(groups[number]) do
			entry.taken = mine ~= nil -- (a way is chosen already)
			list[#list + 1] = entry
		end
	end
	return list, mine
end

local function Needs(way) return L.SPEC_NEEDS:format(way.level or 0, way.skill or 0) end

local function WayTile(entry)
	local word, role = Needs(entry.way), "soft"
	if entry.chosen then word, role = L.SPEC_CHOSEN, "good" elseif entry.open and not entry.taken then word, role = L.SPEC_OPEN, "gold" end
	return { name = entry.name, word = word, role = role, art = ns.IconArt(U.SpellIcon(entry.way.spell)), far = not entry.chosen and not entry.open,
		sign = entry.chosen and "check" or nil, signRole = "good" }
end

local function TellWay(story, entry, mine)
	local way = entry.way
	local gains = Gains(entry.line, way.spell)
	local icon = U.SpellIcon(way.spell)
	story:Banner({ art = ns.IconArt(icon), far = not entry.chosen and not entry.open, name = entry.name, story = gains[1] and L.SPEC_OPENS:format(#gains) or nil })
	local go = way.map and { L.GO_THERE, function() ns.GoThere(way.map, way.x, way.y, entry.name, L.PAGE_SPECS) end, L.GO_DESC } or nil
	local place = way.map and U.MapName(way.map, way.x, way.y) or nil
	local function Sign(texture) texture:SetTexture(icon) end
	if entry.chosen then
		story:Now({ caption = L.SPEC_CHOSEN, name = entry.name, where = L.SPEC_YOURS, sign = Skin.GlyphSign("check", "good") })
	elseif mine then
		if go then go.quiet = true end
		story:Now({ caption = L.SPEC_CHOSEN, name = mine.name, where = L.SPEC_WARNING, sign = Sign, buttons = { go } })
	elseif entry.open then
		story:Now({ caption = L.JOURNEY_NEXT, name = L.SPEC_FOLLOW, where = place, sign = Skin.GlyphSign("star", "gold"), bright = true, run = go and go[2], tip = go and go[3], buttons = { go } })
	else
		if go then go.quiet = true end
		local young = entry.level < (way.level or 0)
		story:Now({ caption = L.JOURNEY_LATER, name = young and L.JOURNEY_BACK_AT:format(way.level) or L.SPEC_SKILL:format(way.skill, entry.rank),
			where = L.JOURNEY_WAITS:format(entry.name), sign = Skin.GlyphSign("bell", "soft"), buttons = { go } })
	end
	if not entry.chosen and not mine then story:Words(L.SPEC_WARNING, "GameTooltipText", "warn", 10) end
	-- (what it asks, in order: the first thing missing is the one to do)
	story:Road()
	local found
	local function Ask(words, met, state, number, run)
		local kind = (entry.chosen or met) and "done" or (found or mine) and "far" or "now"
		if kind == "now" then found = true end
		story:Step({ name = words, kind = kind, number = number, sign = kind == "done" and Skin.GlyphSign("check", "good") or nil,
			state = kind ~= "done" and state or nil, run = run, tip = run and L.GO_DESC or nil })
	end
	Ask(L.JOURNEY_LEVEL:format(way.level or 0), entry.level >= (way.level or 0), L.JOURNEY_COUNT:format(entry.level, way.level or 0), "1")
	Ask(L.SPEC_SKILL_STEP:format(way.skill or 0), entry.rank >= (way.skill or 0), L.JOURNEY_COUNT:format(entry.rank, way.skill or 0), "2")
	if way.quest then
		local title = U.Clean(U.Safe(C_QuestLog and C_QuestLog.GetTitleForQuestID, way.quest))
		local done = U.Clean(U.Safe(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, way.quest)) == true
		Ask(title and title ~= "" and L.SPEC_QUEST:format(title) or L.SPEC_QUEST_ANY, done, place, "3", go and go[2])
	end
	ns.TellRecipes(story, gains, L.SPEC_GAINS:format(#gains), gainsOpen == way.spell, function()
		gainsOpen = way.spell
		ns.Draw()
	end)
end

local function DrawSpecs(parent, left, top, shown)
	if not shown then
		if specs then specs.frame:Hide() end
		return
	end
	if not specs then
		specs = ns.Folio(parent, left, top, { tile = WayTile, onClick = function(entry)
			pickedSpec = entry.way.spell
			ns.Draw()
		end })
		specs.title:SetText(L.PAGE_SPECS)
		specs.sub:SetText(L.SPEC_SUB)
	end
	specs:Size(specWidth, specHeight)
	specs.frame:Show()
	local list, mine = Ways(ns.CurrentLine())
	local chosen
	for _, entry in ipairs(list) do
		if entry.way and (not chosen or entry.way.spell == pickedSpec) then chosen = entry end
	end
	if not chosen then return specs:Empty(L.SPECS_EMPTY) end
	specs:Draw(list, chosen, chosen.way.spell, 0, function(story) TellWay(story, chosen, mine) end)
end

function ns.SpecsPage() return specs end -- (tests)
function ns.SpecsSize(width, height) specWidth, specHeight = width, height end

local VIEWS = { favor = FavorView, people = PeopleView, camp = CampView, writs = WritsView }

-- Drawing -------------------------------------------------------------------------------------------------------

local function NewRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_HEIGHT - 3)
	row:RegisterForClicks("LeftButtonUp")
	row.icon = Skin.Icon(row, 36)
	row.icon:SetPoint("LEFT", 4, 0)
	row.title = Skin.Text(row, "GameTooltipText", "text")
	row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 9, -2)
	row.title:SetJustifyH("LEFT")
	row.title:SetWordWrap(false)
	row.note = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.note:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 9, 2)
	row.note:SetJustifyH("LEFT")
	row.note:SetWordWrap(false)
	row.right = Skin.Text(row, "GameTooltipTextSmall", "soft")
	row.right:SetJustifyH("RIGHT")
	row.right:SetWordWrap(false)
	row.action = Skin.SmallButton(row, "", function(self) if self.run then self.run() end end, function() return row.action.tip or "" end)
	row.action:SetPoint("RIGHT", -ACTION_RIGHT, 0)
	row:SetScript("OnEnter", function(self)
		-- (an item's row: the item itself, and under it the names its line had to cut; else what the row has to say)
		local data = self.data
		if not data then return end
		Skin.ShowGameTip(self, data.item, "ANCHOR_RIGHT", (data.item and self.cut and { { data.tip[2], Skin.RGB("soft") } }) or (not data.item and data.tip) or nil)
	end)
	row:SetScript("OnLeave", function(self)
		Skin.HideTip(self)
	end)
	row:SetScript("OnClick", function(self) if self.data and self.data.onClick then self.data.onClick() end end)
	Skin.ChoiceCard(row)
	return row
end

local function FillRow(row, data)
	row.data = data
	row.icon:Set(data.icon, data.quality)
	row.icon.texture:SetDesaturated(data.faded or false)
	row.title:SetText(data.title)
	if data.titleColor then row.title:SetTextColor(data.titleColor[1], data.titleColor[2], data.titleColor[3]) else row.title:SetTextColor(Skin.COLORS.text[1], Skin.COLORS.text[2], Skin.COLORS.text[3]) end
	row.note:SetText(data.note or "")
	row.right:SetText(data.right or "")
	row.action:SetShown(data.action ~= nil)
	if data.action then
		row.action.run, row.action.tip = data.action.run, data.action.tip
		row.action:SetLabel(data.action.label)
	end
end

-- The column at the right, the same for every row of the page: its words left of the widest button (at the row's edge
-- when no row of the page has one), the name and its line up to them.
local function PlaceColumns(view)
	local acts, words = false, 0
	for _, data in ipairs(view.rows) do acts = acts or data.action ~= nil end
	-- (the widest seen on this page: the column keeps its place while the list scrolls)
	if widgets.buttonsOf ~= page then widgets.buttonsOf, widgets.buttons = page, 0 end
	for _, row in ipairs(widgets.rows) do
		if row:IsShown() then
			if row.action:IsShown() then widgets.buttons = math.max(widgets.buttons, row.action:GetWidth() or 0) end
			words = math.max(words, math.ceil(U.Measure(row.right, "GetStringWidth", 0)))
		end
	end
	words = math.min(words, math.floor((pageWidth or 818) / 3))
	local edge = acts and widgets.buttons > 0 and ACTION_RIGHT + widgets.buttons + 10 or 8
	local textEnd = edge + (words > 0 and words + 14 or 0)
	for _, row in ipairs(widgets.rows) do
		row.right:SetPoint("RIGHT", row, "RIGHT", -edge, 0)
		row.right:SetWidth(math.max(1, words + 1))
		row.title:SetPoint("TOPRIGHT", row, "TOPRIGHT", -textEnd, -5)
		row.note:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -textEnd, 5)
		-- (who knows it: as many names as the line holds, the others counted)
		local names = row:IsShown() and row.data.names
		row.cut = names and ns.FitNames(row.note, names, (pageWidth or 818) - Skin.SCROLL_WIDTH - 2 - NOTE_LEFT - textEnd) or false
	end
end

local function Build(parent)
	local w = { rows = {}, switches = {} }
	w.frame = CreateFrame("Frame", nil, parent)
	w.title = Skin.Text(w.frame, "GameTooltipHeaderText", "gold")
	w.title:SetPoint("TOPLEFT", 0, -2)
	w.sub = Skin.Text(w.frame, "GameTooltipText", "soft")
	w.sub:SetPoint("TOPLEFT", w.title, "BOTTOMLEFT", 0, -4)
	w.sub:SetWidth(math.max(200, (pageWidth or 818) - 290))
	w.sub:SetJustifyH("LEFT")
	w.sub2 = Skin.Text(w.frame, "GameTooltipTextSmall", "muted")
	w.sub2:SetPoint("TOPLEFT", w.sub, "BOTTOMLEFT", 0, -3)
	w.bar = Skin.ProgressLine(w.frame, 4)
	w.bar:SetPoint("TOPLEFT", w.sub2, "BOTTOMLEFT", 0, -4)
	w.bar:SetWidth(300)
	w.go = Skin.SmallButton(w.frame, L.GO_THERE, function(self) if self.run then self.run() end end, L.GO_DESC)
	w.go:SetPoint("TOPRIGHT", 0, 0)
	w.search = Skin.CreateInput(w.frame, nil, 40, { hint = L.PEOPLE_SEARCH, onChange = function(input, typed)
		if not typed then return end
		query, offset = input:GetText() or "", 0
		ns.Changed()
	end })
	w.search:SetPoint("TOPRIGHT", 0, -28)
	w.search:SetWidth(260)
	w.list = CreateFrame("Frame", nil, w.frame)
	w.list:SetPoint("TOPLEFT", 0, -LIST_TOP)
	w.list:SetPoint("BOTTOMRIGHT", -Skin.SCROLL_WIDTH - 2, 0)
	w.scroll = Skin.RowScroller(w.list, function(value)
		offset = value
		ns.Draw()
	end, { parent = w.frame, step = 2 })
	w.scroll:SetPoint("TOPLEFT", w.list, "TOPRIGHT", 2, 0)
	w.scroll:SetPoint("BOTTOMLEFT", w.list, "BOTTOMRIGHT", 2, 0)
	w.empty = Skin.Empty(w.list)
	return w
end

local function DrawSwitches(list)
	for index, switch in ipairs(list or EMPTY) do
		local button = widgets.switches[index]
		if not button then
			button = Skin.SmallButton(widgets.frame, "", function(self) if self.run then self.run() end end, function() return widgets.switches[index].tip or "" end)
			if index == 1 then button:SetPoint("TOPRIGHT", 0, -30) else button:SetPoint("RIGHT", widgets.switches[index - 1], "LEFT", -6, 0) end
			widgets.switches[index] = button
		end
		button.run, button.tip = switch.run, switch.tip
		button:SetLabel(Skin.Colorize(switch.label, switch.on and "gold" or "text"))
		button:Show()
	end
	for index = #(list or EMPTY) + 1, #widgets.switches do widgets.switches[index]:Hide() end
end

-- Which pages the rail shows for this profession (a page with nothing behind it is not offered).
function ns.PagesFor(line)
	local list = { "book", "favor", "people" }
	if next(ns.PROF_CAMP or EMPTY) then list[#list + 1] = "camp" end
	if next(ns.PROF_WRITS or EMPTY) then list[#list + 1] = "writs" end
	if ns.PROF_SPECS and ns.PROF_SPECS[line] and ns.PROF_SPECS[line][1] then list[#list + 1] = "specs" end
	return list
end

function ns.PageTitle(key) return L["PAGE_" .. key:upper()] end

-- The workbench's size changed: the page's words take the width they have.
function ns.PageSize(width)
	pageWidth = width
	if widgets then widgets.sub:SetWidth(math.max(200, width - 290)) end
end

function ns.CurrentPage() return page end
function ns.SetPage(key)
	if key ~= page then offset, query = 0, "" end
	page = key
	if widgets and widgets.search:GetText() ~= "" then widgets.search:SetText("") end
end

-- The page in the frame given (made the first time); nil hides it.
function ns.DrawPage(parent, left, top, right, bottom)
	ns.DrawBook(parent, left, top, right, bottom, page == "book")
	DrawSpecs(parent, left, top, page == "specs")
	if not page or page == "book" or page == "specs" then
		if widgets then widgets.frame:Hide() end
		return
	end
	if not widgets then
		widgets = Build(parent)
		widgets.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", left, -top)
		widgets.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -right, bottom)
	end
	widgets.frame:Show()
	local view = VIEWS[page]()
	widgets.title:SetText(view.title)
	widgets.sub:SetText(view.sub or "")
	widgets.sub2:SetText(view.sub2 or "")
	widgets.bar:SetShown(view.share ~= nil)
	if view.share then widgets.bar:Set(view.share) end
	widgets.go:SetShown(view.go ~= nil)
	if view.go then widgets.go.run = view.go.run end
	widgets.search:SetShown(view.search or false)
	DrawSwitches(view.switches)
	-- (the rows begin under the heading's words, which may take another line when the page is narrow)
	local below = 2 + U.Measure(widgets.title, "GetStringHeight", 18) + 4 + U.Measure(widgets.sub, "GetStringHeight", 14)
	if view.sub2 then below = below + 3 + U.Measure(widgets.sub2, "GetStringHeight", 12) end
	if view.share then below = below + 8 end
	local listTop = math.max(LIST_TOP, math.floor(below + 8))
	widgets.list:ClearAllPoints()
	widgets.list:SetPoint("TOPLEFT", 0, -listTop)
	widgets.list:SetPoint("BOTTOMRIGHT", -Skin.SCROLL_WIDTH - 2, 0)
	local fits = math.max(1, math.floor((parent:GetHeight() - top - bottom - listTop) / ROW_HEIGHT))
	offset = math.max(0, math.min(offset, #view.rows - fits))
	for index = 1, fits do
		local data = view.rows[offset + index]
		local row = widgets.rows[index]
		if data and not row then
			row = NewRow(widgets.list)
			row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
			row:SetPoint("TOPRIGHT", 0, -(index - 1) * ROW_HEIGHT)
			widgets.rows[index] = row
		end
		if row then
			row:SetShown(data ~= nil)
			if data then FillRow(row, data) end
		end
	end
	for index = fits + 1, #widgets.rows do widgets.rows[index]:Hide() end
	PlaceColumns(view)
	widgets.scroll:Set(#view.rows, fits, offset)
	widgets.empty:SetShown(#view.rows == 0)
	widgets.empty:SetText(view.empty or "")
end
