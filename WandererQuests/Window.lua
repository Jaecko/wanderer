local ADDON, ns = ...
local L = ns.L

-- The window: the places of a tab on the left (your class's levels, the
-- dungeons, the zones, the secrets) on their pictures; the one chosen on the
-- right, told as a journey (Place.lua draws both), under a filter; a quest
-- clicked opens its sheet beside the window. The books and the gear take the
-- whole width. Here: which place, which filter, the search, the clicks. Its
-- pieces are Wanderer's own (Wanderer.Skin).

local W = Wanderer
local U = W.Util
local Skin = W.Skin

local WIDTH, HEIGHT = 900, 610 -- at first; then as you leave it
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 720, 610, 1600, 1100
local LEFT_WIDTH = 290
local LEFT_MAX = 400 -- (the places' column widens a little with the window, never narrower than at first)
local GAP = 14
local TABS_AT, UNDER_TABS = 35, 10 -- the rule under the heading (the tabs stand on it, 5 of air above them), then the lists
-- (the game look: the heading in the game's bar; the tabs, the search, the "?" and the cog on one top line, the
-- game's divider under it, the lists under that)
local GAME_LINE = 8 -- the tabs' frame from the window's top (their art standing a little over it)
local GAME_RULE = 38 -- the divider, where the tabs stand
local GAME_TOP = 46 -- the lists
local GAME_SEARCH_RIGHT = 52 -- the search's right end from the window's (the "?" and the cog right of it)
local SEARCH_WIDTH, SEARCH_LEAST = 200, 140
local FILTER, FILTER_SECOND = 32, 28 -- the filter above the place chosen, its second line when its words are long
local PAD = 14 -- (the journey's air inside its panel)

-- The game's own signs: a quest to take, a quest in your log.
local AVAILABLE_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local ACTIVE_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
local INCOMPLETE_ICON = "Interface\\GossipFrame\\IncompleteQuestIcon" -- (held, not finished yet: the game's grey "?")
ns.AVAILABLE_ICON = AVAILABLE_ICON

-- A quest behind you (done, passed, another of its choice taken), in a color.
local C = Skin.COLORS
local STATUS = { closed = C.done }
ns.STATUS_COLORS = STATUS -- (the quest sheet's too)
local window, list, header, panel, area, story, gearView, libraryView
local wantedQuest -- a quest asked from the game's log: chosen when its place is drawn
local places, tree, sections, shown = {}, {}, {}, {} -- shown: the tree as the filter leaves it, in the order it is drawn
local rows, opened = {}, {} -- (the rows drawn, by quest; the folded lines opened, by their key)
local searching -- the words searched, while some are
local searchTitle -- (what the page says of them)
local chosenDungeon, chosenQuest = nil, nil
local shownPlace -- the place drawn last ("kind:id")
local kind -- the tab shown: "class", "dungeons" or "zones" (the last one shown, kept)
local chosenBy = {} -- each tab: the place chosen (its id)
local tabs = {}
local TABS = { { "class", "CLASS" }, { "dungeons", "DUNGEONS" }, { "zones", "TAB_ZONES" }, { "secrets", "SECRETS" }, { "books", "BOOKS" }, { "gear", "GEAR" } }

-- A tab's name: the class one says your class.
local function TabName(tab)
	if tab[1] == "class" then
		local name = UnitClass and UnitClass("player")
		if type(name) == "string" and name ~= "" then return name end
	end
	return L[tab[2]]
end

-- The window's own state (its tab, its size, its filter): this character's, kept here and not in a profile
-- (written from the window, it held in the profile shown only: another came back in town or on the road).
-- The values an older save kept in the profile are read once.
local FILTERS = { all = true, take = true, log = true }
function ns.WindowState()
	WandererQuestsDB = type(WandererQuestsDB) == "table" and WandererQuestsDB or {}
	local all = type(WandererQuestsDB.view) == "table" and WandererQuestsDB.view or {}
	WandererQuestsDB.view = all
	local key = W.CharacterKey()
	local mine = all[key]
	if type(mine) ~= "table" then
		local old = ns.Settings() or {}
		mine = { tab = old.tab, filter = old.filter, hideDone = old.hideDone, size = old.size }
		all[key] = mine
	end
	if type(mine.tab) ~= "string" then mine.tab = nil end
	if not FILTERS[mine.filter] then mine.filter = nil end
	if type(mine.hideDone) ~= "boolean" then mine.hideDone = nil end
	local size = mine.size
	if not (type(size) == "table" and tonumber(size[1]) and tonumber(size[2])) then mine.size = nil end
	return mine
end
local State = ns.WindowState

-- Wanderer or Quests off: said, no window.
local function Off()
	if ns.Settings() then return false end
	ns.SayOff()
	return true
end

-- Where you stand with a quest, in words (the sheet's too).
function ns.StatusText(quest, status)
	if status == "level" then return L.LEVEL:format(quest.requiredLevel or 0) end
	return L["STATUS_" .. status:upper()]
end

-- Where you stand, as a chip: its words and its tone (nil: no chip, the sign says enough).
function ns.StatusChip(quest, status)
	if status == "available" then return L.CHIP_TAKE, "gold" end
	if status == "active" then
		if ns.Ready(quest) then return L.CHIP_READY, "green" end
		return L.CHIP_LOG, "blue"
	end
	if status == "level" then return L.CHIP_LEVEL:format(quest.requiredLevel or 0), "red" end
	return nil
end

-- A quest's sign, the game's own: "!" to take, "?" in your log (yellow when ready to hand in, grey before), a check when
-- done, a dot when it waits (another quest before it, a level, a profession, a standing), nothing when another one was chosen.
function ns.SetSign(texture, quest, status)
	texture:SetAlpha(1)
	texture:SetTexCoord(0, 1, 0, 1)
	texture:SetVertexColor(1, 1, 1)
	if status == "available" then
		texture:SetTexture(AVAILABLE_ICON)
	elseif status == "active" then
		texture:SetTexture(ns.Ready(quest) and ACTIVE_ICON or INCOMPLETE_ICON)
	elseif status == "done" or status == "passed" then
		Skin.GlyphOn(texture, "check")
		texture:SetVertexColor(C.good[1], C.good[2], C.good[3])
	elseif status == "locked" or status == "level" or status == "shut" then
		Skin.GlyphOn(texture, "dot")
		texture:SetVertexColor(C.muted[1], C.muted[2], C.muted[3])
	else
		return texture:Hide()
	end
	texture:Show()
end

-- The quests -----------------------------------------------------------------------------------------

-- The filter: all, to take, in your log; done ones hidden or not (kept for each character).
local function Filter()
	local state = State()
	return state.filter or "all", state.hideDone ~= false
end

-- The page of the place chosen (or of the search) drawn as it stands; where it was scrolled to stays.
local DrawQuests
function DrawQuests()
	if not story then return end
	local entry = not searching and chosenDungeon or nil
	if not (entry or searching) then return end
	local maps = ns.Maps()
	local entrance = entry and kind == "dungeons" and ns.Entrance(entry.dungeon) or nil
	local filter = Filter()
	rows = ns.PlacePage.Draw({ story = story, entry = entry, kind = kind, tree = tree, sections = sections, shown = shown, whole = filter == "all",
		title = searchTitle, empty = searching and L.SEARCH_NONE or L.FILTER_EMPTY, chosen = chosenQuest, opened = opened,
		choose = ns.ChooseQuest, redraw = DrawQuests, entrance = entrance,
		Go = function() ns.GoOrSay(entrance.map, entrance.x, entrance.y, entry.dungeon.name) end,
		route = maps and maps.Route and ns.QuestRoute or nil })
end

-- A quest's card (its right click, the pad's top button): the same actions as on the list of quests followed.
local function QuestCard(node, row)
	local quest = node.quest
	local actions = ns.QuestActions({ id = quest.id, title = ns.QuestName(quest), level = quest.questLevel }, "window")
	if not actions[1] then return end
	local beside = row ~= nil and U.UsingPad()
	Skin.ActionCard(beside and row or nil, { atCursor = not beside, title = ns.QuestName(quest), rows = actions })
end

function ns.ChooseQuest(node, mouse, row)
	if mouse == "RightButton" then return QuestCard(node, row) end
	-- (Shift, as in the game's log: its link while you write in the chat, else followed or no longer)
	if IsShiftKeyDown() then
		if ns.Writing() then return ns.LinkQuest(node.quest) end
		if ns.ToggleWatch(node.quest.id) then return end
	end
	-- (the quest chosen clicked again, its sheet open: the sheet goes, as a creature's card does; again: it comes back)
	if node == chosenQuest and ns.SheetOwner() == window and ns.SheetQuest() == node.quest then
		Skin.Play("click")
		return ns.HideSheet()
	end
	chosenQuest = node
	-- Its sheet beside the window: all it says and asks.
	ns.ShowSheet(node.quest, window)
	DrawQuests()
end

-- The place chosen: its quests. The same one drawn again (a quest taken or given back): the page stays where it was, the
-- quest chosen with it while it is there.
local function ShowDungeon()
	local entry = chosenDungeon
	header:SetShown(entry ~= nil)
	panel:SetShown(entry ~= nil)
	window.pick:SetShown(entry == nil)
	if not entry then
		shownPlace, wantedQuest = nil, nil
		return
	end
	local place = kind .. ":" .. entry.dungeon.id
	local same, before = place == shownPlace, chosenQuest and chosenQuest.quest.id
	shownPlace = place
	tree = ns.Tree(entry.dungeon.id, kind)
	-- (a quest asked from elsewhere is shown whatever the filter says)
	local filter, hideDone = Filter()
	sections, shown = ns.PlacePage.Sections(tree, filter, hideDone, wantedQuest)
	header.filter:Select(filter)
	header.hideDone:Refresh()
	header.hideDone:SetEnabled(filter == "all")
	header.hideDone:SetAlpha(filter == "all" and 1 or 0.4)
	local wanted = wantedQuest
	chosenQuest, wantedQuest = nil, nil
	local target = wanted or same and before
	for _, node in ipairs(shown) do
		if node.quest.id == target then chosenQuest = node end
	end
	if not same then area:ScrollTo(0) end
	DrawQuests()
	-- (the quest asked: in sight, its sheet opened)
	if wanted and chosenQuest then
		local row = rows[wanted]
		if row then area:Reveal(row.top, row:GetHeight()) end
		ns.ShowSheet(chosenQuest.quest, window)
	else
		ns.RefreshSheet()
	end
end

-- The places -----------------------------------------------------------------------------------------

-- (a search: its quests come from everywhere, no place is the one shown)
local function DrawPlaces()
	if list then list:Draw(ns.PlacePage.Groups(places, kind), not searching and chosenDungeon or nil) end
end

local SearchQuests

local function ChooseDungeon(entry)
	-- (a place clicked: the search let go, its quests shown)
	if searching then
		searching = nil
		window.search:SetText("")
	end
	chosenDungeon = entry
	chosenBy[kind] = entry.dungeon.id
	DrawPlaces()
	ShowDungeon()
end

-- The tabs' links: the one shown in gold.
local TopLine
local function DrawTabs()
	for _, tab in ipairs(TABS) do tabs:SetLabel(tab[1], TabName(tab)) end
	tabs:Select(kind)
	TopLine()
end

-- Every place of the tab with quests for you, by level (where you stand as last read: ns.ReadYou).
local function Fill()
	if searching then return SearchQuests(searching) end
	kind = kind or State().tab or "class"
	DrawTabs()
	-- The gear tab: two character sheets in place of the places and their quests; the books' tab: the books.
	local gear, books = kind == "gear", kind == "books"
	window.left:SetShown(not (gear or books))
	window.right:SetShown(not (gear or books))
	gearView:SetShown(gear)
	libraryView:SetShown(books)
	-- (a sheet open from either: where you stand with its quest, drawn again too)
	if gear or books then ns.RefreshSheet() end
	if gear then return ns.DrawGear() end
	if books then return ns.DrawLibrary() end
	places = {}
	for _, dungeon in ipairs(ns.Places(kind)) do
		-- (its summary only: the tree is made for the place chosen)
		local levels = ns.Summary(dungeon.id, kind)
		if levels.total > 0 then places[#places + 1] = { dungeon = dungeon, levels = levels } end
	end
	-- (the places by level)
	table.sort(places, function(a, b)
		if a.levels.low ~= b.levels.low then return (a.levels.low or 0) < (b.levels.low or 0) end
		return a.dungeon.name < b.dungeon.name
	end)
	-- The one chosen kept; else (a zone) the one you are in; else the first one near your level.
	local keep
	local wanted = chosenBy[kind] or (kind == "zones" and ns.Here(kind)) or nil
	for _, entry in ipairs(places) do
		if wanted and entry.dungeon.id == wanted then keep = entry end
	end
	if not keep then
		local level = ns.YourLevel()
		for _, entry in ipairs(places) do
			if not keep and (entry.levels.high or 0) >= level and entry.levels.done < entry.levels.total then keep = entry end
		end
	end
	chosenDungeon = keep or places[1]
	chosenBy[kind] = chosenDungeon and chosenDungeon.dungeon.id or nil
	DrawPlaces()
	if chosenDungeon and kind .. ":" .. chosenDungeon.dungeon.id ~= shownPlace then list:Seek(chosenDungeon) end
	ShowDungeon()
end

-- The place's quests as a route of the Maps module: who gives the ones you may take, who takes back the ones
-- you carry; ordered from where you stand. Each step says why (to take, to hand in) and which quest.
function ns.QuestRoute()
	local maps = ns.Maps()
	if not (maps and maps.Route and tree) then return end
	local stops, seen = {}, {}
	local function Add(who, title, step, quest)
		if not (who and who.x and who.y and who.zone) then return end
		local map = ns.MapOf(who.zone)
		if not map then return end
		local key = map .. ":" .. who.x .. ":" .. who.y
		if seen[key] then return end
		seen[key] = true
		stops[#stops + 1] = { map = map, x = who.x / 100, y = who.y / 100, title = title, kind = step, quest = quest.id,
			label = ns.QuestName(quest) }
	end
	for _, node in ipairs(tree) do
		if node.status == "available" then
			local giver = ns.Giver(node.quest)
			Add(giver, giver and giver.name or ns.QuestName(node.quest), "take", node.quest)
		elseif node.status == "active" then
			local ender = ns.Ender(node.quest)
			Add(ender, ender and ender.name or ns.QuestName(node.quest), "handin", node.quest)
		end
	end
	-- (the Maps module says the route made, or asks first when one of several steps would go)
	if not stops[1] or maps.Route(stops) == 0 then return W.Print(L.QUEST_ROUTE_NONE) end
end

-- The quests whose name holds the words, from every place of every tab (the first eighty), listed in the
-- right part, each with its place; nothing searched: the tab as it was.
local SEARCH_MOST = 80
function SearchQuests(text)
	text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #text < 2 then
		if searching then
			searching = nil
			Fill()
		end
		return
	end
	-- (from the gear or the books: the places of the dungeons on the left, as the results are theirs)
	if kind == "gear" or kind == "books" then
		searching = nil
		kind = "dungeons"
		Fill()
	end
	-- (the same words again, a quest taken meanwhile: the list stays where it was)
	local again = searching == text
	searching = text
	DrawPlaces()
	-- (accents and capitals aside: "foret" finds "Forêt"; each place's own quests only, no tree built)
	-- (one more asked: more found than shown is said, never cut silently)
	tree = ns.Search(U.Fold(text), SEARCH_MOST + 1)
	local more = #tree > SEARCH_MOST
	if more then tree[#tree] = nil end
	sections, shown = {}, tree
	searchTitle = more and L.SEARCH_MORE:format(SEARCH_MOST) or L.SEARCH_RESULTS:format(#tree)
	-- (a search: every quest found, whatever the filter; the place shown again after it from its top)
	shownPlace = nil
	gearView:Hide()
	libraryView:Hide()
	header:Hide()
	window.pick:Hide()
	window.left:Show()
	window.right:Show()
	panel:Show()
	-- (the same words again: the quest chosen found again in the new list)
	local before = again and chosenQuest and chosenQuest.quest.id
	chosenQuest = nil
	for _, node in ipairs(tree) do
		if node.quest.id == before then chosenQuest = node end
	end
	if not again then area:ScrollTo(0) end
	DrawQuests()
	ns.RefreshSheet()
end

-- A tab shown: its places, the one chosen there.
local function ShowTab(name)
	local cleared = false
	if window and (window.search:GetText() or "") ~= "" then
		cleared = searching ~= nil
		searching = nil
		window.search:SetText("")
	end
	if name == kind then
		if cleared then Fill() end
		return
	end
	kind = name
	State().tab = name
	list:ScrollTo(0)
	Fill()
end

-- The window ------------------------------------------------------------------------------------------

-- The tabs and the search share a line: the tabs narrower rather than under the search, the search shorter (never
-- below its least) rather than over the tabs.
function TopLine()
	if not (window and window.search) then return end
	local margin = Skin.Margin() + 8
	local room = (window:GetWidth() or 0) - margin - (Skin.GameWindows() and GAME_SEARCH_RIGHT or margin) - 8
	tabs.fit = room - SEARCH_LEAST
	tabs:Layout()
	window.search:SetWidth(math.max(SEARCH_LEAST, math.min(SEARCH_WIDTH, room - (tabs:GetWidth() or 0))))
end

-- Shown: where you stand read again, the lists. (the rewards of your log are read when the window opens, not at
-- each quest taken or given back)
local function Shown()
	if not ns.HasData() then return end
	ns.ReadYou()
	-- (your gear, role or weights may have changed meanwhile)
	ns.ForgetGear()
	Fill()
end

-- The filter changed: kept for this character, the list drawn again.
local function SetFilter(key, value)
	State()[key] = value
	area:ScrollTo(0)
	ShowDungeon()
end

-- The filter, above the place chosen.
local function MakeHeader(right)
	header = CreateFrame("Frame", nil, right)
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:SetHeight(FILTER)
	header:Hide()
	-- The filter: all, to take, in your log; the done ones hidden (with all).
	header.filter = Skin.Choices(header, { { "all", L.FILTER_ALL }, { "take", L.FILTER_TAKE }, { "log", L.FILTER_LOG } },
		function(key) SetFilter("filter", key) end, 24)
	header.filter:SetPoint("TOPLEFT")
	header.hideDone = Skin.Check(header, L.HIDE_DONE, function() return State().hideDone ~= false end,
		function(value) SetFilter("hideDone", value and true or false) end, L.HIDE_DONE_DESC)
	header.hideDone:SetPoint("LEFT", header.filter, "RIGHT", 16, 0)
end

-- Where the window's pieces go for a size: the places on the left take a little more room as the window widens, the
-- place chosen the rest; the lists hold as many rows as fit.
local function PlaceAll(self, width, height)
	if not (list and libraryView) then return end
	local margin = Skin.Margin() + 8
	-- (larger text: the places as much wider as the kit makes the window)
	local grow = 1 + math.max(0, Skin.TextScale() - 1) / 2
	local least, most = math.floor(LEFT_WIDTH * grow + 0.5), math.floor(LEFT_MAX * grow + 0.5)
	local left = Skin.Within(math.floor(least + (width - WIDTH * grow) * 0.2 + 0.5), least, most)
	-- (what the heading and the tabs take: the heading grows with the text)
	local top = Skin.GameWindows() and GAME_TOP or self.bodyTop - 14 + TABS_AT + UNDER_TABS
	local room = height - top - margin
	local right = width - left - GAP - margin * 2
	-- (the filter and its check on one line; on two when the words are long or the place chosen narrow)
	local two = header.filter:GetWidth() + 16 + header.hideDone:GetWidth() > right
	header.hideDone:ClearAllPoints()
	if two then
		header.hideDone:SetPoint("TOPLEFT", header.filter, "BOTTOMLEFT", 0, -4)
	else
		header.hideDone:SetPoint("LEFT", header.filter, "RIGHT", 16, 0)
	end
	list:SetSize(left, room)
	local above = FILTER + (two and FILTER_SECOND or 0)
	header:SetHeight(above)
	panel:SetPoint("TOPLEFT", window and window.right or self.right, "TOPLEFT", 0, -above)
	area:SetSize(right - 2 * PAD, room - above - 2 * PAD)
	if self:IsShown() and (searching or chosenDungeon) and kind ~= "gear" and kind ~= "books" then
		DrawPlaces()
		DrawQuests()
	end
	libraryView:Resize(width - margin * 2, room)
	gearView:Resize(width - margin * 2, room)
	TopLine()
end

-- Its pieces, made once (Skin.Window has made the frame, the heading and the "?").
local function BuildAll(self)
	local margin, title = self.margin, self.title
	local named = {}
	for _, tab in ipairs(TABS) do named[#named + 1] = { tab[1], TabName(tab) } end
	tabs = Skin.Tabs(self, named, ShowTab)
	local game = Skin.GameWindows()
	local base = Skin.Rule(self)
	if game then
		tabs:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -GAME_LINE)
		base:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -GAME_RULE)
	else
		base:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -TABS_AT)
		tabs:SetPoint("BOTTOMLEFT", base, "TOPLEFT", 0, 0)
	end
	base:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	local under = game and GAME_RULE + 1 - GAME_TOP or -UNDER_TABS
	-- A quest by its name, from every tab.
	local searchSoon = U.Debounce(0.3, function() SearchQuests(self.search:GetText()) end)
	self.search = Skin.CreateInput(self, nil, 60, { hint = L.QUEST_SEARCH, onChange = function() searchSoon() end })
	self.search:SetSize(SEARCH_WIDTH, 24)
	if game then
		-- (level with the cog and the "?": its middle about 14 under the top)
		self.search:SetPoint("TOPRIGHT", self, "TOPRIGHT", -GAME_SEARCH_RIGHT, -3)
	else
		self.search:SetPoint("BOTTOMRIGHT", base, "TOPRIGHT", 0, 3)
	end
	-- Left: the places, on their pictures. Right: the filter, then the place chosen.
	-- (in a frame of their own: their scroll bar comes and goes with them)
	self.left = CreateFrame("Frame", nil, self)
	self.left:SetAllPoints()
	list = Skin.PictureList(self.left, { tile = ns.PlacePage.Tile, onClick = ChooseDungeon })
	list:SetPoint("TOPLEFT", base, "BOTTOMLEFT", 0, under)
	list:SetSize(LEFT_WIDTH, HEIGHT / 2)
	local right = CreateFrame("Frame", nil, self)
	self.right = right
	right:SetPoint("TOPLEFT", list, "TOPRIGHT", GAP, 0)
	right:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
	self.pick = Skin.Empty(right, L.NO_PLACE)
	MakeHeader(right)
	panel = Skin.Panel(right)
	panel:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -FILTER)
	panel:SetPoint("BOTTOMRIGHT")
	area = Skin.Scroller(panel, { inside = true })
	area:SetPoint("TOPLEFT", PAD, -PAD)
	area:SetSize(WIDTH - LEFT_WIDTH - GAP - margin * 2 - 2 * PAD, HEIGHT / 2)
	area:EnableMouse(true)
	area.padTip = true
	story = Skin.Story(area)
	-- The gear tab's sheets, then the books' tab, across the window.
	gearView = ns.GearView(self, WIDTH - margin * 2)
	gearView:SetPoint("TOPLEFT", base, "BOTTOMLEFT", 0, under)
	gearView:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
	libraryView = ns.LibraryView(self, WIDTH - margin * 2)
	libraryView:SetPoint("TOPLEFT", base, "BOTTOMLEFT", 0, under)
	libraryView:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
	-- Each time it shows: where you stand (its scale and its layout are the maker's).
	self:HookScript("OnShow", function()
		ns.HearItems(true)
		ns.LearnAllLog()
		Shown()
	end)
	self:HookScript("OnHide", function()
		ns.HearItems(false)
		list:Rest()
		story:Rest()
	end)
end

local function Create()
	-- (never taller than the screen: its foot always in reach)
	-- (the 5 of air over the tabs, in Wanderer's look)
	local more = Skin.GameWindows() and 0 or 5
	local maxHeight = math.max(MIN_HEIGHT + more, math.min(MAX_HEIGHT, (UIParent:GetHeight() or MAX_HEIGHT) - 48))
	window = Skin.Window({ name = "WandererQuestsWindow", title = L.QUESTS, settings = { "module:quests", "QUESTS_MAPLOW", "QUESTS_REMIND" }, help = L.HELP_TIP, helpPad = L.HELP_TIP_PAD,
		point = { "CENTER", UIParent, "CENTER", 0, 40 }, save = "questsPos",
		-- (the game's quest log sounds, as Wanderer's own reminders)
		sounds = { "IG_QUEST_LOG_OPEN", "IG_QUEST_LOG_CLOSE" },
		-- (its size is this character's, kept in the window's own state)
		key = "quests", size = { get = function() return State().size end, set = function(width, height) State().size = { width, height } end },
		width = WIDTH, height = HEIGHT + more, minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT + more, maxWidth = MAX_WIDTH, maxHeight = maxHeight,
		Build = BuildAll, Layout = PlaceAll })
end

function ns.Window() return window end
function ns.ShownQuests() return shown end -- (tests: the list as the filter leaves it)

function ns.Toggle()
	if window and window:IsShown() then return window:Hide() end
	if Off() then return end
	if not window then Create() end
	window:Show()
end

-- Shown, or in front of the others when it is already there.
local function Present()
	if not window:IsShown() then return window:Show() end
	Skin.Front(window)
	Shown()
end

function ns.Open()
	if Off() then return end
	if not window then Create() end
	Present()
end

-- A place shown here: its tab, it chosen (a search going on let go, the place shown instead).
function ns.RevealPlace(tab, place)
	if not ns.HasData() or Off() then return end
	if not window then Create() end
	if searching then
		searching = nil
		window.search:SetText("")
	end
	kind = tab
	State().tab = tab
	chosenBy[tab] = place
	Present()
end

-- A quest of your log shown here: its tab, its place, it chosen, its sheet open (said when no list has it).
function ns.Reveal(questID)
	questID = tonumber(questID)
	if not (questID and ns.HasData()) or Off() then return end
	ns.ReadYou()
	local tab, place = ns.PlaceOf(questID)
	if not tab then
		return W.Print(L.NOT_LISTED)
	end
	wantedQuest = questID
	ns.RevealPlace(tab, place)
end

-- The game's quest log ----------------------------------------------------------------------------------

-- Beside a quest's details (the map's log, and its window apart), a small button; in the right-click menus of
-- the log and the tracker, a line: the quest opened here. The data is read only when it is asked.
local function LogButton(parent, place, questOf)
	local button = Skin.Button(parent, L.SHOW_HERE, function() ns.Reveal(questOf()) end)
	place(button)
	button:SetFrameLevel(parent:GetFrameLevel() + 10)
	Skin.Tooltip(button, L.SHOW_HERE_DESC, "ANCHOR_TOP")
	-- (Wanderer or Quests off: none on the game's windows)
	button:SetShown(ns.Settings() ~= nil)
	parent:HookScript("OnShow", function() button:SetShown(ns.Settings() ~= nil) end)
	return button
end

local attached = {}
-- Wanderer or Quests turned off or on again: the buttons on the game's windows with it.
local function LogButtonsShown()
	for _, which in ipairs({ "map", "popup" }) do
		if attached[which] then attached[which]:SetShown(ns.Settings() ~= nil) end
	end
end
local function Attach()
	local Safe, Clean = U.Safe, U.Clean
	local details = QuestMapFrame and QuestMapFrame.DetailsFrame
	if details and not attached.map then
		attached.map = LogButton(details, function(button)
			local back = details.BackFrame and details.BackFrame.BackButton or details.BackButton
			if back then button:SetPoint("LEFT", back, "RIGHT", 8, 0) else button:SetPoint("TOPRIGHT", details, "TOPRIGHT", -8, -6) end
		end, function()
			return Clean(Safe(QuestMapFrame_GetDetailQuestID)) or details.questID or Clean(Safe(C_QuestLog.GetSelectedQuest))
		end)
	end
	local popup = QuestLogPopupDetailFrame
	if popup and not attached.popup then
		attached.popup = LogButton(popup, function(button)
			if popup.ShowMapButton then
				button:SetPoint("RIGHT", popup.ShowMapButton, "LEFT", -6, 0)
			else
				button:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -40, -30)
			end
		end, function() return popup.questID end)
	end
	if Menu and Menu.ModifyMenu and not attached.menus then
		attached.menus = true
		local function AddLine(owner, root)
			if not ns.Settings() then return end
			local id = type(owner) == "table" and Clean(owner.questID or owner.id)
			if type(id) ~= "number" or not (root and root.CreateButton) then return end
			if root.CreateDivider then root:CreateDivider() end
			root:CreateButton(L.SHOW_HERE, function() ns.Reveal(id) end)
		end
		pcall(Menu.ModifyMenu, "MENU_QUEST_MAP_LOG_TITLE", function(owner, root) AddLine(owner, root) end)
		pcall(Menu.ModifyMenu, "MENU_QUEST_OBJECTIVE_TRACKER", function(owner, root) AddLine(owner, root) end)
	end
	return attached.map and attached.popup and attached.menus
end

-- Init --------------------------------------------------------------------------------------------------

-- fn run once, a moment after the last call (made at the first call, never at loading: an older Wanderer
-- loads the Quests module too, which then stays asleep).
local function Later(delay, fn)
	local run
	return function()
		run = run or U.Debounce(delay, fn)
		run()
	end
end

-- A quest taken, given back, a level gained: where you stand, drawn again (once, a moment after).
local Again = Later(0.5, function()
	if window and window:IsShown() then Shown() end
end)
-- An item the game was fetching (a reward): the quests drawn again, their arrows with them.
local Redraw = Later(0.3, function()
	if window and window:IsShown() then DrawQuests() end
end)

-- A reward arrived on the gear tab: the gear read again, only it (once, a moment after).
local GearAgain = Later(0.5, function()
	if window and window:IsShown() and kind == "gear" then Fill() end
end)

-- A book's name arrived, a book picked up: the books drawn again (once, a moment after).
local BooksAgain = Later(0.3, function()
	if window and window:IsShown() and kind == "books" then ns.DrawLibrary() end
end)

-- Near a dungeon (in the zone of its entrance), at its levels, with quests of it to take: said once a
-- session, quietly (an option, off).
local told = {}
local function NearDungeon()
	local settings = ns.Settings()
	if not (settings and settings.remind and ns.HasData()) then return end
	local here = U.Clean(U.Safe(GetRealZoneText))
	if not here then return end
	here = ns.Plain(here)
	ns.ReadYou()
	local level = ns.YourLevel()
	for _, dungeon in ipairs(ns.Dungeons()) do
		local zone = ns.AreaName(dungeon.zone)
		if not told[dungeon.id] and zone and ns.Plain(zone) == here then
			local count, levels = ns.Waiting(dungeon)
			if count > 0 and levels.low and level >= levels.low - 5 and level <= (levels.high or 60) + 2 then
				told[dungeon.id] = true
				local id = dungeon.id
				W.Toast(dungeon.name, L.REMIND_TEXT:format(count), { kicker = L.QUESTS, duration = 6, corner = true,
					kind = "questsDungeon", kindName = L.REMIND, onClick = function() ns.RevealPlace("dungeons", id) end })
			end
		end
	end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
	if event == "ZONE_CHANGED_NEW_AREA" then return NearDungeon() end
	if event == "BAG_UPDATE_DELAYED" then return BooksAgain() end -- (heard only while the window is shown, as the next one)
	-- (the game's quest windows loaded later: the buttons put there then)
	if event == "ADDON_LOADED" then
		if Attach() then events:UnregisterEvent("ADDON_LOADED") end
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" then
		-- (a reward arrived: the gear tab read again, only it; an item the server could not send: only no longer waited for)
		local itemID, success = ...
		if not ns.Awaited(itemID, success) then
			if success == false and kind == "gear" then GearAgain() end
			return
		end
		ns.ForgetGear()
		ns.ForgetSecrets()
		if kind == "gear" then
			GearAgain()
		elseif kind == "books" then
			BooksAgain()
		elseif kind == "secrets" and not searching then
			Fill()
		else
			Redraw()
		end
		return
	end
	if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" or event == "QUEST_TURNED_IN" then ns.ForgetGear() end
	-- (the givers on the world map: one quest less or more to take)
	if event ~= "PLAYER_EQUIPMENT_CHANGED" then ns.MapPinsSoon() end
	if window and window:IsShown() then Again() end
end)

-- The names and rewards the game sends, your bags (often, everywhere): heard only while the window is shown.
function ns.HearItems(on)
	for _, event in ipairs({ "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED" }) do
		if on then events:RegisterEvent(event) else events:UnregisterEvent(event) end
	end
	if not on then ns.ForgetAwaited() end
end

-- Wanderer or Quests turned off or on, another profile: the list on the screen, the givers on the map, the buttons on
-- the game's windows as it says now; off: its window and its sheet put away.
local function Refresh()
	if not ns.Settings() then
		if window then window:Hide() end
		ns.HideSheet()
	end
	ns.RefreshTracker()
	ns.RefreshMapPins()
	LogButtonsShown()
end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	-- (a weight, what you play, your talents changed: the gear judged again, at once when shown)
	W.OnComparisonChanged(function()
		ns.ForgetGear()
		if window and window:IsShown() then Shown() end
	end)
	W.RegisterModule({
		key = "quests",
		slash = "/wquests",
		addon = ADDON,
		title = L.QUESTS,
		news = L.NEWS_LINES,
		defaults = { enabled = true, remind = false, foldStory = true, mapGivers = true, mapLow = false, foreverSign = true,
			-- The quests followed on the screen, in the game's list's place.
			tracker = true, trackerGroup = true, trackerHere = false, trackerCompact = false, trackerRest = true, trackerCombat = true,
			trackerHeight = 420, trackerScale = 1, trackerBackground = false },
		ranges = { ["quests.trackerHeight"] = { 200, 800, 20 }, ["quests.trackerScale"] = { 0.8, 1.6, 0.05 } },
		-- (its list in the game's place: Wanderer's own look of the game's list has nothing to dress then)
		takes = { trackerLook = function() return ns.TrackerOn() end },
		launcher = { label = L.QUESTS, open = function() ns.Toggle() end },
		refresh = Refresh,
		-- (the window on top; then the world map, the quest sheet, the notices)
		options = function(o)
			local enabled = o.Checkbox("quests", "enabled", L.MODULE_SWITCH:format(W.ModuleName("quests")), L.ENABLE_DESC, Refresh)
			local on = o.IsOn("quests", "enabled")
			o.Under(o.Button(L.QUESTS, L.OPEN, L.OPEN_DESC, function()
				o.CloseSettings()
				ns.Open()
			end), enabled, on)
			-- The quests followed on the screen.
			o.Header(L.SECTION_TRACKER)
			local function RedrawTracker() ns.RefreshTracker() end
			local tracker = o.Under(o.Checkbox("quests", "tracker", L.TRACKER, L.TRACKER_DESC, RedrawTracker), enabled, on)
			local trackerOn = o.IsOn("quests", "tracker")
			for _, key in ipairs({ "trackerGroup", "trackerHere", "trackerCompact", "trackerRest", "trackerCombat", "trackerBackground" }) do
				local upper = key:gsub("^tracker", "TRACKER_"):upper()
				local row = o.Checkbox("quests", key, L[upper], L[upper .. "_DESC"], RedrawTracker)
				o.Under(row, tracker, trackerOn)
			end
			o.Under(o.Slider("QUESTS_TRACKER_HEIGHT", L.TRACKER_HEIGHT, "quests.trackerHeight", "%d", RedrawTracker), tracker, trackerOn)
			o.Under(o.Slider("QUESTS_TRACKER_SCALE", L.TRACKER_SCALE, "quests.trackerScale", function(value)
				return ("%d %%"):format(math.floor(value * 100 + 0.5))
			end, RedrawTracker), tracker, trackerOn)
			o.Under(o.Button(L.TRACKER_PLACE, L.TRACKER_PLACE_BUTTON, L.TRACKER_PLACE_DESC, function()
				o.CloseSettings()
				W.PlaceMode()
			end), tracker, trackerOn)
			o.Header(L.SECTION_WORLD_MAP)
			-- (the givers on the world map: a display, on; the lower quests a choice under it)
			local givers = o.Under(o.Checkbox("quests", "mapGivers", L.MAP_GIVERS, L.MAP_GIVERS_DESC, function() ns.RefreshMapPins() end), enabled, on)
			o.Under(o.Checkbox("quests", "mapLow", L.MAP_LOW, L.MAP_LOW_DESC, function() ns.RefreshMapPins() end), givers,
				o.IsOn("quests", "mapGivers"))
			o.Header(L.SECTION_SHEET)
			o.Under(o.Checkbox("quests", "foreverSign", L.FOREVER_SIGN, L.FOREVER_SIGN_DESC, function()
				ns.RefreshTracker()
				ns.RefreshSheet()
			end), enabled, on)
			o.Under(o.Checkbox("quests", "foldStory", L.FOLD_STORY, L.FOLD_STORY_DESC, function() ns.RefreshSheet() end), enabled, on)
			o.Header(L.SECTION_NOTICES)
			o.Under(o.Checkbox("quests", "remind", L.REMIND, L.REMIND_DESC), enabled, on)
		end,
	})
	ns.InitGearOffers()
	-- (where the items asked come from: under their tooltips, a card on a click)
	if ns.InitSources then ns.InitSources() end
	-- For the other addons (the Maps module): a quest shown here, its sheet open.
	-- (Wanderer or Quests off: each answers nothing, quietly: no sheet, no quest, empty lists)
	local function Live() return ns.Settings() ~= nil end
	-- (what another addon gives may be anything: only a number is a quest's)
	local function Known(id) return Live() and type(id) == "number" and ns.HasData() and ns.Quest(id) or nil end
	_G.WandererQuests = { Reveal = function(id) if Live() then ns.Reveal(id) end end,
		IsOn = Live, -- (turned off: nobody offers to open a quest here)
		-- (a quest the old world did not have, the sign wanted; its sign after a title, "" for the others; its words)
		IsForever = function(id) return Live() and ns.IsForever(id) end,
		-- (the dungeon quests of your log, by the dungeon's area: the Guilds module shares them with your guild)
		DungeonQuests = function() return Live() and ns.DungeonQuests() or {} end,
		-- (the Adventures module: a dungeon's own quests for you, by its area, the lowest first: { id, name, level, finished, words (where you
		-- stand), chip, tone (the chip's, nil: none), Sign(texture) })
		PlaceQuests = function(dungeon)
			local out = {}
			if not (Live() and type(dungeon) == "number" and ns.HasData()) then return out end
			ns.ReadYou()
			for _, node in ipairs(ns.Tree(dungeon, "dungeons")) do
				if node.dungeon then
					local quest, status = node.quest, node.status
					local chip, tone = ns.StatusChip(quest, status)
					out[#out + 1] = { id = quest.id, name = ns.QuestName(quest), level = quest.questLevel, finished = status == "done" or status == "passed" or status == "closed",
						words = ns.StatusText(quest, status), chip = chip, tone = tone, Sign = function(texture) ns.SetSign(texture, quest, status) end }
				end
			end
			return out
		end,
		ForeverMark = function(id, size) return Live() and ns.ForeverMark(id, size) or "" end,
		FOREVER_WORDS = L.FOREVER_WORDS,
		-- (the Maps module's atlas: the dungeon doors { name, map, x, y, raid } and the givers on a map { name, x, y, quests })
		Front = function(id) if Live() then ns.PutInFront(id) end end,
		-- (the quest in front of the list, the one you pinned: nil when none)
		InFront = function() return Live() and ns.InFront() or nil end,
		-- (a quest's actions, the same as on the list followed and in this window: { text, glyph, onClick }; where:
		-- "atlas" leaves out showing it there)
		Actions = function(id, title, where)
			if not (Live() and type(id) == "number") then return {} end
			return ns.QuestActions({ id = id, title = title }, where)
		end,
		-- (a quest's sheet beside another addon's window, the atlas: false when this addon does not know the quest)
		Sheet = function(id, beside)
			local quest = Known(id)
			if not (quest and type(beside) == "table" and beside.GetFrameLevel) then return false end
			ns.ShowSheet(quest, beside)
			return true
		end,
		-- (the Adventures module's page of the ways in: the road to a quest, itself last, nil when unknown: { id, name, level
		-- (its required one), state ("done", "active", "available", "level", "later"), Sign(texture) })
		Steps = function(id)
			local final = Known(id)
			if not final then return nil end
			ns.ReadYou()
			local out = {}
			for _, step in ipairs(ns.ChainTo(final)) do
				local quest = step.quest
				out[#out + 1] = { id = quest.id, name = ns.QuestName(quest), level = quest.requiredLevel or 0, state = step.state,
					Sign = function(texture) ns.SetSign(texture, quest, step.state == "done" and "done" or ns.Status(quest)) end }
			end
			return out
		end,
		-- (the sheet's one thing to do now for a quest: its words, what runs it, its sentence, who and in which zone; nil: none)
		StepAction = function(id)
			local quest = Known(id)
			if not quest then return nil end
			local words, who, info, tip = ns.MainAction(quest, ns.Status(quest), ns.Asks(quest))
			if not words then return nil end
			return words, function() ns.Follow(who, info) end, tip, who.name, who.zone and ns.AreaName(who.zone) or nil
		end,
		-- (the road followed in the Adventures module changed: its line on the screen)
		RefreshTracker = function() ns.RefreshTracker() end,
		HideSheet = function(beside) if ns.SheetOwner() == beside then ns.HideSheet() end end,
		-- (the quest on the sheet beside that window now: nil when closed or beside another)
		SheetQuest = function(beside)
			local quest = Live() and ns.SheetOwner() == beside and ns.SheetQuest()
			return quest and quest.id or nil
		end,
		-- (the map a quest of your log belongs on, when the game does not say)
		QuestMap = function(id)
			local quest = Known(id)
			return quest and quest.zone and ns.MapOf(quest.zone) or nil
		end,
		-- (the Bags module: what an item is of use to, see ns.ItemUse: nil when no quest is known for it)
		ItemUse = function(item) return Live() and ns.ItemUse(item) or nil end,
		Entrances = function() return Live() and ns.EntranceList() or {} end,
		-- (where the creatures your quests ask for stand, who takes a finished one back, on a map)
		Objectives = function(map) return Live() and ns.ObjectivesOn(map) or {} end,
		Givers = function(map)
			local out, settings = {}, ns.Settings()
			if not settings then return out end
			ns.ReadYou()
			for _, giver in ipairs(ns.GiversOn(map, settings.mapLow)) do
				local titles, ids = {}, {}
				for index, quest in ipairs(giver.quests) do titles[index], ids[index] = ns.QuestName(quest), quest.id end
				out[#out + 1] = { name = giver.who.name or "?", x = giver.x, y = giver.y, count = #giver.quests, titles = titles, ids = ids, quest = giver.quests[1].id }
			end
			return out
		end }
	-- Wanderer's reader, when it has one: a library book says who takes it, or that it was handed in.
	-- (the reading window gives what it knows of the text: its title, the item when read from the bags)
	W.ReaderNote(function(info) return Live() and ns.BookNote(info.title, info.item) or nil end)
	-- Wanderer's label, when it can: a creature dropping an item one of your quests asks for is one of its objectives.
	W.QuestUnitDrops(function(npc) return Live() and ns.UnitDrops(npc) or nil end)
	ns.InitLearn()
	ns.InitGivers()
	ns.InitMapPins()
	ns.InitTracker()
	SLASH_WANDERERQUESTS1 = "/wquests"
	SlashCmdList.WANDERERQUESTS = function() ns.Toggle() end
	ns.ready = true
	for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA",
		"PLAYER_EQUIPMENT_CHANGED" }) do
		pcall(events.RegisterEvent, events, event)
	end
	if not Attach() then events:RegisterEvent("ADDON_LOADED") end
end

-- Wanderer's key binding (the game's key options, W.ModuleName("quests"); none set by default).
BINDING_HEADER_WANDERERQUESTS = "Wanderer: " .. W.ModuleName("quests")
BINDING_NAME_WANDERERQUESTS_TOGGLE = L.QUESTS
-- (the key does nothing until the Quests module is set up)
function WandererQuests_Toggle() if ns.ready then ns.Toggle() end end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
