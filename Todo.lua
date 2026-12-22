local _, ns = ...
local L = ns.L

-- The reminders: what not to forget on the way. Write a line, Enter notes
-- it; a click ticks it (done ones go greyed to the bottom); the cross under
-- the mouse removes it, one button clears the done ones. Each character has
-- its own, kept between sessions. Opened by its key, /wanderer todo, the
-- options or the minimap menu, under Wanderer's own heading.
--
-- A right click on a line: important (a star, on top), up or down, tied to
-- the place where you stand (back there, a notice says what is left to do;
-- the game's own map pin shows the way), crossed out.
--
-- The other addons may add lines (Wanderer.AddTodo): an item to gather says
-- how many you carry; such a line can go to Wanderer Auction's shopping list.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local WIDTH = 300
local ROW_HEIGHT -- (read as the window is made: it follows the size of the words)
local VISIBLE = 12 -- rows shown at once (until the window is resized: as many as fit); the wheel scrolls the rest
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 240, 170, 700, 900
local MAX_ITEMS = 60

local window, title, input, clearButton, empty
local rows = {}
local offset = 0 -- first item shown (scrolling)
local scrollBar
local sizing = false -- its corner being dragged
local setHeight -- the height the lines gave it last (a different one, shown: the corner moved it)
local HOME_HEIGHT -- its size to go back to: the usual rows and no button (the size kept is then forgotten)

-- The size you gave it (nil: as tall as its lines).
local function Size() return ns.root and ns.Mine().todoSize end

-- Its first width and height (larger words: a larger window, Skin.Flexible).
local function Home()
	local bounds = window and window.padResize and window.padResize.bounds()
	if bounds then return bounds[5], bounds[6] end
	return WIDTH, HOME_HEIGHT
end

-- From the window's top to its title's foot (the game look: the heading in the game's title bar, the
-- invisible title's foot about 20 under the window's top).
local function Head(margin)
	if ns.Skin.GameWindows() then return 20 end
	return margin + 14 + 18
end

-- What is around the lines: heading, the line to write, the button over it.
local function Chrome(margin)
	return Head(margin) + margin + 8 + 10 + 24 + (clearButton:IsShown() and 22 or 0)
end

-- The rows shown at once: those that fit in the height you gave, else the usual number.
local function Visible(margin)
	if not (Size() or sizing) then return VISIBLE end
	return math.max(1, math.floor((window:GetHeight() - Chrome(margin)) / ROW_HEIGHT))
end

-- The list of this character: { { text, done, t }, ... }.
local function Items()
	local root = ns.root
	root.todo = type(root.todo) == "table" and root.todo or {}
	local key = ns.CharacterKey()
	if type(root.todo[key]) ~= "table" then root.todo[key] = {} end
	return root.todo[key]
end

-- Important ones first, then the others to do, in their order; done ones after.
local function Sorted()
	local important, pending, done = {}, {}, {}
	for _, item in ipairs(Items()) do
		if item.done then done[#done + 1] = item
		elseif item.star then important[#important + 1] = item
		else pending[#pending + 1] = item end
	end
	for _, item in ipairs(pending) do important[#important + 1] = item end
	for _, item in ipairs(done) do important[#important + 1] = item end
	return important
end

-- One place up or down among its own kind (important, to do, done).
local function Move(target, step)
	local items = Items()
	local function Kind(item) return item.done and 3 or (item.star and 1 or 2) end
	local from
	for index, item in ipairs(items) do if item == target then from = index end end
	if not from then return end
	local to = from + step
	while items[to] and Kind(items[to]) ~= Kind(target) do to = to + step end
	if items[to] then items[from], items[to] = items[to], items[from] end
end

-- Where you stand: the map and the point, the place's name.
local function Here()
	local map, x, y = U.HereOnMap()
	return { map = map, x = x, y = y, zone = Clean(Safe(GetRealZoneText)), sub = Clean(Safe(GetSubZoneText)) }
end

local function PlaceName(place)
	return place.sub and place.sub ~= place.zone and (place.sub .. ", " .. (place.zone or "")) or place.zone or "?"
end

local function Remove(target)
	local items = Items()
	for index, item in ipairs(items) do
		if item == target then
			table.remove(items, index)
			return
		end
	end
end

local Refresh

-- The menu of a line (right click), the game's own menus.
local OpenMenu = function(row)
	local item = row.item
	U.Menu(row, function(_, root)
		root:CreateButton(item.star and L.TODO_UNSTAR or L.TODO_STAR, function()
			item.star = not item.star or nil
			Refresh()
		end)
		root:CreateButton(L.MOVE_UP, function() Move(item, -1) Refresh() end)
		root:CreateButton(L.MOVE_DOWN, function() Move(item, 1) Refresh() end)
		root:CreateDivider()
		if item.place then
			-- (with Wanderer Maps: followed by its arrow; else the game's own pin)
			root:CreateButton(L.GO_THERE, function() U.Go(item.place.map, item.place.x, item.place.y, item.text) end)
			root:CreateButton(L.TODO_UNPLACE, function() item.place = nil Refresh() end)
		else
			root:CreateButton(L.TODO_PLACE, function() item.place = Here() Refresh() end)
		end
		local auction = _G.WandererAuction
		-- (once on the shopping list, Auction buys it: never offered twice)
		-- (Auction switched off: no list offered; an older Auction without IsOn taken as on)
		if item.item and type(auction) == "table" and auction.AddToShopping
			and (type(auction.IsOn) ~= "function" or auction.IsOn())
			and not (auction.InShopping and auction.InShopping(item.item)) then
			root:CreateDivider()
			root:CreateButton(L.TODO_SHOPPING, function()
				auction.AddToShopping(item.item, item.count or 1, item.text)
			end)
		end
		root:CreateDivider()
		root:CreateButton(ns.Skin.Colorize(L.TODO_REMOVE, "bad"), function() Remove(item) Refresh() end)
	end)
end

local function Row(index)
	local row = rows[index]
	if row then return row end
	row = CreateFrame("Button", nil, window)
	row:SetHeight(ROW_HEIGHT)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp") row.padRight = true
	-- The kit's check box, ticked when done (the whole row answers the clicks).
	row.check = ns.Skin.Check(row, "", function() return row.item and row.item.done end, function() end)
	row.check:EnableMouse(false)
	row.check:SetWidth(row.check.box:GetWidth())
	row.check:SetPoint("LEFT", row, "LEFT", 0, 0)
	-- (the kit's glyph button: its gold under the mouse, its press, its click)
	row.remove = ns.Skin.GlyphButton(row, "close", 10, L.TODO_REMOVE, function()
		Remove(row.item)
		Refresh()
	end)
	row.remove:SetSize(14, 14)
	row.remove:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	-- (seen while the mouse is on the row or on it, whichever it leaves last)
	local function Cross() row.remove:SetShown(U.Hovered(row) or U.Hovered(row.remove)) end
	row.remove:HookScript("OnLeave", Cross)
	-- Important: a small star by the box.
	row.star = row:CreateTexture(nil, "OVERLAY")
	row.star:SetSize(12, 12)
	row.star:SetPoint("CENTER", row.check.box, "TOPRIGHT", -2, -2)
	ns.Skin.GlyphOn(row.star, "star")
	row.star:Hide()
	-- An item to gather: how many you carry, never cut with the words.
	-- (the "⋯" button's own column, left of the cross: never over them)
	row.count = ns.Skin.CreateText(row, "GameTooltipText")
	row.count:SetPoint("RIGHT", row.remove, "LEFT", -(ns.Skin.ROW_MORE + 6), 0)
	row.text = ns.Skin.CreateText(row, "GameTooltipText", ns.Skin.RGB("text"))
	row.text:SetPoint("LEFT", row.check.box, "RIGHT", 6, 0)
	if row.text.SetWordWrap then row.text:SetWordWrap(false) end
	row.highlight = row:CreateTexture(nil, "BACKGROUND")
	row.highlight:SetAllPoints()
	ns.Skin.HoverTint(row.highlight)
	row.highlight:Hide()
	-- A click ticks (or unticks); a right click opens its menu.
	row:SetScript("OnClick", function(self, button)
		if not self.item then return end
		if button == "RightButton" then
			return OpenMenu(self)
		-- (an item to gather: the game's modified clicks first, Shift links it, Ctrl tries it on)
		elseif self.item.item and U.ItemClick(self.item.item) then
			return
		else
			self.item.done = not self.item.done or nil
			U.PlaySound(self.item.done and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		end
		Refresh()
	end)
	row:SetScript("OnEnter", function(self)
		self.highlight:Show()
		self.remove:Show()
		local hint = U.UsingPad() and L.TODO_ROW_HINT_PAD or L.TODO_ROW_HINT
		-- (a reminder cut in its row: written whole first, then its place)
		if self.item and self.text.IsTruncated and self.text:IsTruncated() then
			local lines = { { self.item.text, 1, 1, 1 } }
			if self.item.place then lines[2] = { PlaceName(self.item.place), ns.Skin.RGB("soft") } end
			lines[#lines + 1] = { hint, ns.Skin.RGB("muted") }
			ns.Skin.ShowTip(self, lines, "ANCHOR_LEFT")
		else
			ns.Skin.ShowTip(self, hint, "ANCHOR_LEFT")
		end
	end)
	row:SetScript("OnLeave", function(self)
		ns.Skin.HideTip(self)
		self.highlight:Hide()
		Cross()
	end)
	row.remove:Hide()
	-- (after the row's own hover: its hooks kept)
	row.more = ns.Skin.RowMore(row, function(self) if self.item then OpenMenu(self) end end, row.remove)
	rows[index] = row
	return row
end

Refresh = function()
	if not (window and window:IsShown()) then return end
	local list = Sorted()
	local pending = 0
	for _, item in ipairs(list) do if not item.done then pending = pending + 1 end end
	title:SetText(pending > 0 and L.TODO_TITLE_COUNT:format(pending) or L.TODO_TITLE)
	local margin = ns.Skin.Margin() + 6
	clearButton:SetShown(#list > pending)
	-- The size you gave it first (while you drag, the corner's): the lines that fit follow.
	local size = Size()
	if size and not sizing then window:SetSize(size[1], size[2]) end
	local visible = Visible(margin)
	offset = math.max(0, math.min(offset, #list - visible))
	local shown = math.min(visible, #list)
	-- (the lines stop short of the scroll bar when the list scrolls: never under it)
	local scrolls = #list > visible
	local right = margin + (scrolls and ns.Skin.SCROLL_WIDTH + 4 or 0)
	if scrollBar then
		-- (as high as the lines, beside them)
		if scrolls then
			scrollBar:ClearAllPoints()
			scrollBar:SetPoint("TOPRIGHT", Row(1), "TOPRIGHT", ns.Skin.SCROLL_WIDTH + 4, 0)
			scrollBar:SetHeight(visible * ROW_HEIGHT)
		end
		scrollBar:Set(#list, visible, offset)
	end
	for index = 1, shown do
		local item = list[index + offset]
		local row = Row(index)
		row.item = item
		local words = item.text
		-- An item to gather: how many you carry (green once enough).
		local gather = item.item and item.count and not item.done
		row.count:SetText(gather and U.HaveNeed(U.ItemCount(item.item), item.count) or "")
		row.text:SetPoint("RIGHT", row.count, "LEFT", gather and -6 or 0, 0)
		if item.place then words = words .. "  " .. ns.Skin.Colorize("\194\183 " .. PlaceName(item.place), "muted") end
		row.text:SetText(words)
		row.star:SetShown(item.star and not item.done or false)
		local c = ns.Skin.COLORS[item.done and "muted" or "text"]
		row.text:SetTextColor(c[1], c[2], c[3])
		row.check:Refresh()
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8 - (index - 1) * ROW_HEIGHT)
		row:SetPoint("RIGHT", window, "RIGHT", -right, 0)
		row:Show()
		row.remove:SetShown(U.Hovered(row))
	end
	for index = shown + 1, #rows do
		rows[index].remove:Hide()
		rows[index]:Hide()
		rows[index].item = nil
	end
	empty:SetShown(#list == 0)
	-- Never resized: as tall as its lines.
	if not (size or sizing) then
		local listHeight = math.max(1, shown) * ROW_HEIGHT
		if #list == 0 then listHeight = math.max(listHeight, U.Measure(empty, "GetStringHeight", ROW_HEIGHT) + 6) end
		setHeight = Chrome(margin) + listHeight
		window:SetHeight(setHeight)
	end
	ns.Skin.Get(window):Layout()
end

local function Add()
	local text = strtrim(input:GetText() or "")
	if text == "" then return end
	local items = Items()
	-- (full: said, the line stays in the box)
	if #items >= MAX_ITEMS then return ns.Tell(L.TODO_FULL:format(MAX_ITEMS)) end
	input:SetText("")
	local new = { text = text, t = time() }
	items[#items + 1] = new
	-- The new line in view (over the done ones).
	local visible = Visible(ns.Skin.Margin() + 6)
	for index, item in ipairs(Sorted()) do
		if item == new then offset = math.max(index - visible, math.min(offset, index - 1)) end
	end
	Refresh()
end

local function ClearDone()
	local items = Items()
	for index = #items, 1, -1 do
		if items[index].done then table.remove(items, index) end
	end
	Refresh()
end

local function Build(made)
	window = made
	ROW_HEIGHT = ns.Skin.ROW.compact
	local margin = made.margin
	title = made.title
	empty = ns.Skin.Text(window, "GameTooltipTextSmall", "muted")
	empty:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
	-- Inside the window, over as many lines as it needs.
	empty:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
	if empty.SetWordWrap then empty:SetWordWrap(true) end
	empty:SetJustifyH("LEFT")
	empty:SetText(L.TODO_EMPTY)
	-- The line to write a new one, at the bottom.
	input = ns.Skin.CreateInput(window, "WandererTodoInput", 120, {
		hint = L.TODO_ADD_HINT,
		onEnter = Add,
		onEscape = function(self)
			self:ClearFocus()
			window:Hide()
		end,
	})
	input:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", margin, margin)
	input:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin - 10, margin) -- (the corner's grip beside it)
	-- Clear the done ones, over the line.
	clearButton = ns.Skin.SmallButton(window, L.TODO_CLEAR_DONE, ClearDone, L.TODO_CLEAR_DONE_TIP, 18)
	clearButton:SetPoint("BOTTOMRIGHT", input, "TOPRIGHT", 0, 4)
	HOME_HEIGHT = Head(ns.Skin.Margin() + 6) + ns.Skin.Margin() + 6 + 8 + 10 + 24 + VISIBLE * ROW_HEIGHT
	made.spec.height = HOME_HEIGHT
	-- (shown: the size kept now, or its first width; the lines then give the height)
	window:HookScript("OnShow", function(frame)
		local kept = Size()
		local width, height = Home()
		sizing = false
		if kept then
			frame:SetSize(ns.Skin.Within(tonumber(kept[1]) or width, MIN_WIDTH, MAX_WIDTH), ns.Skin.Within(tonumber(kept[2]) or height, MIN_HEIGHT, MAX_HEIGHT))
		elseif setHeight then
			frame:SetSize(width, setHeight)
		end
	end)
	window:EnableMouseWheel(true)
	window:SetScript("OnMouseWheel", function(_, delta)
		offset = offset - delta
		Refresh()
	end)
	scrollBar = ns.Skin.ScrollBar(window, function(at)
		offset = math.floor(at + 0.5)
		Refresh()
	end)
end

-- Its size is yours once the corner moved it: the lines that fit follow (a corner let go: kept, see below).
local function Layout(self, width, height)
	if self:IsShown() then
		-- (a size that is not the one it has: the corner or the pad moved it)
		local kept = Size()
		local moved
		if kept then
			moved = math.abs(width - kept[1]) > 1 or math.abs(height - kept[2]) > 1
		else
			moved = setHeight and (math.abs(width - (Home())) > 1 or math.abs(height - setHeight) > 1)
		end
		if moved then sizing = true end
	end
	Refresh()
end

local function CreateWindow()
	ns.Skin.Window({ name = "WandererTodo", margin = 6, settings = "practical", point = { "RIGHT", UIParent, "RIGHT", -260, 80 }, save = "todoPos",
		key = "todo", width = WIDTH, height = 370, minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT, maxWidth = MAX_WIDTH, maxHeight = MAX_HEIGHT,
		sounds = { "IG_QUEST_LOG_OPEN", "IG_QUEST_LOG_CLOSE" },
		-- (the size is kept as it was: nothing kept at its first size, the lines deciding the height again)
		size = { get = Size, set = function(width, height)
			local homeWidth, homeHeight = Home()
			ns.Mine().todoSize = not (width == homeWidth and height == homeHeight) and { width, height } or nil
		end },
		-- (a controller's right stick: the window's own wheel is not its to find)
		pad = { wheel = function(delta)
			offset = offset - delta
			Refresh()
			return true
		end },
		Build = Build, Layout = Layout,
		Resized = function()
			sizing = false
			Refresh()
		end })
end

-- Back where a line was tied: what is left to do there.
local function Arrived()
	local zone = Clean(Safe(GetRealZoneText))
	if not (zone and ns.root and ns.db and ns.db.enabled) then return end
	local here = {}
	for _, item in ipairs(Items()) do
		if item.place and not item.done and item.place.zone == zone then here[#here + 1] = item.text end
	end
	if here[1] then ns.Toast(L.TODO_HERE, table.concat(here, "\n"), { duration = 6 }) end
end

-- At login, something left to do: the reminders open by themselves (silently, once the interface is
-- there), unless you said not to (ns.Mine().todoAtLogin false).
local function LoggedIn()
	if not (ns.root and ns.Mine().todoAtLogin ~= false and ns.db and ns.db.enabled) then return end
	C_Timer.After(3, function()
		if ns.TodoPending() == 0 then return end
		if not window then CreateWindow() end
		if window:IsShown() then return end
		-- (silently, and it waits for the controller to come to it)
		window.quiet, window.padWaits = true, true
		window:Show()
	end)
end

function ns.InitTodo()
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("BAG_UPDATE_DELAYED")
	frame:SetScript("OnEvent", function(_, event, isLogin)
		if event == "BAG_UPDATE_DELAYED" then
			-- (what you carry changed: the counts of the lines shown)
			if window and window:IsShown() then Refresh() end
			return
		end
		if event == "PLAYER_ENTERING_WORLD" then
			if isLogin then LoggedIn() end
			return
		end
		Arrived()
	end)
end

-- A line from another addon: text; opts.key (never twice the same), opts.item and opts.count (an item to
-- gather), opts.place ({ map, x, y (0 to 1), zone }). True when added; false and why ("known", "full").
function ns.AddTodo(text, opts)
	if not ns.root or type(text) ~= "string" or strtrim(text) == "" then return false end
	opts = type(opts) == "table" and opts or {}
	local items = Items()
	if opts.key then
		for _, item in ipairs(items) do
			if item.key == opts.key and not item.done then return false, "known" end
		end
	end
	if #items >= MAX_ITEMS then return false, "full" end
	local place = type(opts.place) == "table" and opts.place.map and opts.place or nil
	items[#items + 1] = { text = strtrim(text), t = time(), key = opts.key, item = tonumber(opts.item),
		count = tonumber(opts.count), place = place }
	Refresh()
	return true
end

-- A line from another addon still to do (by its key).
function ns.HasTodo(key)
	if not (ns.root and key) then return false end
	for _, item in ipairs(Items()) do
		if item.key == key and not item.done then return true end
	end
	return false
end

-- A line an extension put here, taken away when its reason is gone (the letters sent): true when one was.
function ns.RemoveTodo(key)
	if not (ns.root and key) then return false end
	local items, removed = Items(), false
	for index = #items, 1, -1 do
		if items[index].key == key and not items[index].done then
			table.remove(items, index)
			removed = true
		end
	end
	if removed then Refresh() end
	return removed
end

function ns.ToggleTodo()
	if not ns.root then return end
	if not window then CreateWindow() end
	window:Toggle()
end

function Wanderer_ToggleTodo() ns.ToggleTodo() end

-- What is left to do (the minimap menu shows it).
function ns.TodoPending()
	if not ns.root then return 0 end
	local count = 0
	for _, item in ipairs(Items()) do if not item.done then count = count + 1 end end
	return count
end

-- The first lines left to do, three at most (the bar's and the card's hover): { { text } }.
function ns.TodoLines()
	local lines = {}
	for _, item in ipairs(Items()) do
		if not item.done and #lines < 3 and type(item.text) == "string" then lines[#lines + 1] = { text = item.text } end
	end
	return lines
end

-- (tests)
ns.TodoItems = Items
