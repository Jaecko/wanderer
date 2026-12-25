local ADDON, ns = ...
local L = ns.L

-- The window: two tabs, the route (its steps in order, each saying what to do
-- there, the one followed in gold, the ones done ticked, the distance to
-- each) and the notes (every place you kept, with its sign). A click on a row
-- follows it; its "⋯" button and its right click: a step's card (move,
-- remove, keep as a note, open its quest), a note's own card (change, follow,
-- to the route, remove). Below, the nearest inn, flight master, mailbox and
-- trainer of your class, one click to follow; at the foot, the tab's one
-- action: the route cleared, or a note left where you stand. (where you
-- stand is never a step: the arrow would say "arrived" at once)

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local WIDTH, ROWS, MOST_ROWS = 520, 10, 30
local FOOT, NEAREST_GAP = 30, 8 -- (the foot's buttons' height, the room between the nearest places and the list)
local LOOK_EVERY = 2 -- seconds between two distances while shown
local GAME_LINE = 8 -- (the game look: the tabs' frame from the window's top, their art standing a little over it)
local TABS_AT = 35 -- (Wanderer's look: the tabs' rule under the heading, 5 of air over the tabs)

local window, tabs, list, here, clear, nearest, kept, sorter, removeSome, arrowButton, Measure
local tab = "route"
local since = 0

local function Distance(place)
	local tx, ty, instance = ns.WorldOf(place.map, place.x, place.y)
	if not tx then return "" end
	local _, distance = ns.Vector(tx, ty, instance)
	return distance and L.DISTANCE:format(math.floor(distance + 0.5)) or ""
end

-- A step's sign before its words: the game's "!" (to take), "?" (to hand in), a check once done.
local DONE_SIGN = "Interface\\RaidFrame\\ReadyCheck-Ready"
local function StepName(index, step)
	local sign = step.done and DONE_SIGN or (step.kind and ns.STEP_SIGNS[step.kind])
	return (sign and ("|T" .. sign .. ":14:14|t ") or "") .. index .. ". " .. ns.StepWords(step)
end

local function Entries()
	local entries = {}
	local pad = U.UsingPad()
	if tab == "route" then
		local route = ns.Route()
		for index, step in ipairs(route.steps) do
			local current = index == route.current
			-- (its whole words under the mouse: a long one is cut in its row)
			local tip = { ns.StepWords(step), U.MapName(step.map) or "" }
			if step.quest and ns.CanOpenQuest() then tip[#tip + 1] = L.STEP_QUEST_TIP end
			-- (the keys of every place: a mouse's)
			if not pad then tip[#tip + 1] = L.ROW_KEYS_STEP end
			entries[#entries + 1] = { name = StepName(index, step), place = step, index = index, current = current,
				color = current and Skin.COLORS.gold or step.done and Skin.COLORS.muted or nil, tip = tip }
			-- (the way to the step followed: its legs, the one followed in gold)
			if index == route.current and route.legs then
				for at, leg in ipairs(route.legs) do
					entries[#entries + 1] = { name = ns.LegWords(leg), leg = leg, at = at, index = index, indent = 14,
						color = at == (route.leg or 1) and Skin.COLORS.gold or Skin.COLORS.soft, place = step }
				end
			end
		end
	else
		-- (in the order made, or the last used first; one not used for long greyed, never removed by itself)
		for index, note in ipairs(ns.SortedNotes()) do
			entries[#entries + 1] = { name = ns.NoteIconMarkup(note.icon) .. " " .. note.title, place = note, index = index,
				color = ns.NoteOld(note) and Skin.COLORS.muted or nil,
				tip = { note.title, U.MapName(note.map) or "", L[ns.NoteIconSpec(note.icon).word], not pad and L.PLACE_KEYS or nil } }
		end
	end
	return entries
end

-- A row's choices (its "⋯", its right click): a step's card, a note's own card.
local function More(entry, owner)
	if tab == "route" then return ns.StepCard(owner or window, entry.index, entry.leg) end
	local note = entry.place
	ns.NoteCard(note.map, note.x, note.y, note)
end

-- The nearest services: a button for each kind known on your continent, side by side after the label, going to a new
-- line when the width is full (none: a word on them, on two lines in a narrow window). Gives the height taken.
local function PlaceNearest(width)
	local left = U.Measure(nearest.label, "GetStringWidth", 60) + 6
	if nearest.empty:IsShown() then
		nearest.empty:SetWidth(math.max(60, width - left))
		return math.max(Skin.BUTTON.small, 4 + math.ceil(U.Measure(nearest.empty, "GetStringHeight", 12)))
	end
	local line = Skin.Flow(nearest, nearest.list, left, 0, math.max(60, width - left), 4, 8)
	return math.max(Skin.BUTTON.small, line)
end

local function DrawNearest()
	local any = false
	for _, kind in ipairs(ns.NEAREST_ORDER) do
		local button = nearest.buttons[kind]
		button.place, button.distance = ns.NearestService(kind)
		button:SetShown(button.place ~= nil)
		any = any or button.place ~= nil
	end
	nearest.empty:SetShown(not any)
end

-- The foot: its left button and its right ones (what the tab shows) on one line, else the right ones on a line above.
-- Gives how many lines it takes, and puts the right ones there.
local function PlaceFoot(inner)
	local margin = window.margin
	local need = 0
	for _, piece in ipairs({ clear, here, sorter, removeSome, arrowButton, kept }) do
		if piece:IsShown() then need = need + piece:GetWidth() + 8 end
	end
	local lines = need - 8 > inner and 2 or 1
	for _, piece in ipairs({ kept, removeSome }) do
		piece:ClearAllPoints()
		piece:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin, margin + (lines - 1) * (FOOT + 6))
	end
	return lines
end

-- What the layout depends on: the lines of the foot, the height of the nearest places.
function Measure()
	local inner = window:GetWidth() - window.margin * 2
	nearest:SetWidth(inner)
	return PlaceFoot(inner), PlaceNearest(inner)
end

local function Draw()
	if not (window and window:IsShown()) then return end
	DrawNearest()
	local entries = Entries()
	local offset = list:Clamp(#entries)
	for index, row in ipairs(list.rows) do
		local entry = entries[offset + index]
		-- (the "⋯" under the mouse, as every row of Wanderer)
		if not row.menu then row.menu = Skin.RowMore(row, function(owner) if owner.entry then More(owner.entry, owner) end end) end
		if entry and entry.leg then
			row:Fill(entry, false, { place = ns.LegKind(entry.leg), distance = "" })
		elseif entry then
			row:Fill(entry, entry.current, { place = U.MapName(entry.place.map) or "", distance = Distance(entry.place) })
		else
			row:Fill(nil)
		end
	end
	local pad = U.UsingPad()
	if tab == "route" then list.empty:SetText(pad and L.ROUTE_EMPTY_PAD or L.ROUTE_EMPTY)
	else list.empty:SetText(pad and L.NOTES_EMPTY_PAD or L.NOTES_EMPTY) end
	list.empty:SetShown(#entries == 0)
	clear:SetShown(tab == "route" and #entries > 0)
	here:SetShown(tab == "notes")
	kept:SetShown(tab == "route")
	local settings = ns.Settings()
	arrowButton:SetShown(tab == "route" and settings and settings.arrow and true or false)
	sorter:SetLabel(ns.DB().noteSort == "used" and L.SORT_USED or L.SORT_ADDED)
	sorter:SetShown(tab == "notes" and #entries > 1)
	removeSome:SetShown(tab == "notes" and #entries > 0)
	tabs:SetBadge("route", #ns.Route().steps, "gold")
	tabs:SetBadge("notes", #ns.Notes(), "grey")
	-- (more or fewer lines in the foot or the nearest places: the list takes the room, the window is laid out again)
	local lines, near = Measure()
	if lines .. ":" .. near ~= window.laid then window.Adapt() end
end

local function ShowTab(key)
	tab = key
	tabs:Select(key)
	list.offset = 0
	Draw()
end

-- A note where you stand (the notes' tab, the key): the note card there, its name and its sign to choose.
local function NoteHere()
	local map, x, y = U.HereOnMap()
	if not map then return W.Print(L.HERE_UNKNOWN) end
	ns.NoteCard(map, x, y)
end


-- Its first height: the heading, the tabs, ten rows, the nearest places on a line, the foot.
local function FirstHeight()
	local margin = Skin.Margin() + 8
	local head = Skin.GameWindows() and GAME_LINE or TABS_AT
	return margin + head + 30 + 10 + 18 + ROWS * Skin.ROW.normal + NEAREST_GAP + Skin.BUTTON.small + 8 + FOOT + margin
end

local function Build(self)
	local margin = self.margin
	window = self
	tabs = Skin.Tabs(self, { { "route", L.TAB_ROUTE }, { "notes", L.TAB_NOTES } }, ShowTab)
	-- (the game look: the heading in the game's bar, the tabs on the top line standing on the game's divider)
	local game = Skin.GameWindows()
	-- (in Wanderer's look the rule TABS_AT under the heading, the tabs on it: head, their top under the margin)
	self.head = game and GAME_LINE or self.bodyTop - 14 + TABS_AT - 30 - margin
	if game then
		tabs:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -GAME_LINE)
		local base = Skin.Rule(self)
		base:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, 0)
		base:SetPoint("TOPRIGHT", self, "TOPRIGHT", -margin, -(GAME_LINE + 30))
	else
		local base = Skin.Rule(self)
		base:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -TABS_AT)
		base:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
		tabs:SetPoint("BOTTOMLEFT", base, "TOPLEFT", 0, 0)
	end
	tabs:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	list = Skin.Table(self, {
		width = WIDTH - margin * 2, rows = ROWS, most = MOST_ROWS, icon = false, nameTitle = L.COL_PLACE, nameLeast = 120,
		columns = {
			-- (the zone leaves first when the name is short of room, then the distance; the zone takes the room left over)
			{ key = "place", title = L.COL_ZONE, width = 130, justify = "LEFT", drop = 2, grow = 1 },
			{ key = "distance", title = L.COL_DISTANCE, width = 80, drop = 1 },
			-- (room for the "⋯" under the mouse, at the row's end)
			{ key = "pad", title = "", width = Skin.ROW_MORE },
		},
		onClick = function(entry, mouse)
			if mouse == "RightButton" then
				for _, row in ipairs(list.rows) do
					if row.entry == entry then return More(entry, row) end
				end
				return More(entry)
			end
			if entry.leg then return end
			-- (the family's grammar for a place: Shift+click a map link, Ctrl+click to the route; a step is on it already)
			if tab == "notes" then return ns.PlaceClick(entry.place, nil, true) end
			local step = entry.place
			if IsShiftKeyDown() then return ns.ChatLink(step.map, step.x, step.y, step.title) end
			if IsControlKeyDown() then return W.Print(L.STEP_ALREADY) end
			ns.FollowStep(entry.index)
		end,
		onDraw = Draw,
		-- (its right click: the row's choices, the pad's top button)
		padRight = true, padRightWord = "MORE",
	})
	list:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -10)
	-- (the foot: one action for the tab shown, in the same place)
	here = Skin.Button(self, L.HERE, NoteHere)
	here:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin)
	Skin.Tooltip(here, L.HERE_DESC)
	clear = Skin.Button(self, L.CLEAR, function() ns.ClearAsked() end)
	clear:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin)
	-- (on the right of the foot: the routes kept; the notes' order and their removal by sign or zone)
	kept = Skin.Button(self, L.KEPT_TITLE, function(button) ns.KeptRoutesCard(button) end)
	kept:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
	Skin.Tooltip(kept, L.KEPT_DESC)
	-- (the arrow's card, also reached here: the arrow itself takes only a mouse's right click)
	arrowButton = Skin.SmallButton(self, L.ARROW_BUTTON, function() ns.ArrowCard() end, L.ARROW_BUTTON_DESC, kept:GetHeight())
	arrowButton:SetPoint("RIGHT", kept, "LEFT", -8, 0)
	removeSome = Skin.Button(self, L.REMOVE_NOTES, function(button) ns.RemoveNotesCard(button) end)
	removeSome:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
	Skin.Tooltip(removeSome, L.REMOVE_NOTES_DESC)
	sorter = Skin.SmallButton(self, L.SORT_ADDED, function()
		local db = ns.DB()
		db.noteSort = db.noteSort ~= "used" and "used" or nil
		list.offset = 0
		Draw()
	end, L.SORT_TIP, here:GetHeight())
	sorter:SetPoint("RIGHT", removeSome, "LEFT", -8, 0)
	nearest = CreateFrame("Frame", nil, self)
	nearest:SetHeight(Skin.BUTTON.small)
	nearest:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin + here:GetHeight() + 8)
	nearest.label = Skin.Text(nearest, "GameTooltipTextSmall", "muted")
	nearest.label:SetPoint("TOPLEFT", 0, -4)
	nearest.label:SetText(L.NEAREST)
	nearest.empty = Skin.Text(nearest, "GameTooltipTextSmall", "muted")
	nearest.empty:SetPoint("TOPLEFT", nearest.label, "TOPRIGHT", 6, 0)
	nearest.empty:SetText(L.NEAREST_NONE)
	nearest.buttons, nearest.list = {}, {}
	for _, kind in ipairs(ns.NEAREST_ORDER) do
		local spec = ns.SERVICE_KINDS[kind]
		local button = Skin.SmallButton(nearest, "|T" .. spec.file .. ":14:14|t " .. L[spec.word], function(pressed)
			if pressed.place then ns.PlaceClick(pressed.place, nil, true) end
		end, function(shown)
			if not shown.place then return nil end
			return { shown.place.title, (U.MapName(shown.place.map) or "") .. U.SEPARATOR .. L.DISTANCE:format(math.floor(shown.distance + 0.5)),
				ns.TipLine(L.SERVICE_PIN_TIP, "blue") }
		end)
		button:Fit()
		button:Hide()
		nearest.buttons[kind] = button
		nearest.list[#nearest.list + 1] = button
	end
	self:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < LOOK_EVERY then return end
		since = 0
		Draw()
	end)
end

-- Every piece for this size: the list takes the height between the tabs and the nearest places, the foot stays at the foot.
local function Layout(self, width, height)
	local margin = self.margin
	local inner = width - margin * 2
	local lines, near = Measure()
	self.laid = lines .. ":" .. near
	nearest:SetHeight(near)
	local top = margin + self.head + 30 + 10
	local below = margin + lines * FOOT + (lines - 1) * 6 + 8 + near + NEAREST_GAP
	list:Resize(inner, math.max(18 + Skin.ROW.normal, height - top - below))
	-- (the nearest places stand right under the last row of the list)
	nearest:ClearAllPoints()
	nearest:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -NEAREST_GAP)
end

local function Refresh()
	tabs:Layout()
	ShowTab(tab)
end

local function Create()
	local help = L.HELP_TIP .. "\n" .. L.HELP_GPS
	Skin.Window({ name = "WandererMapsWindow", title = L.TITLE, settings = { "module:maps", "MAPS_CAREFUL", "MAPS_BOATS", "MAPS_HEARTH", "MAPS_FLIGHTNOTICE" }, point = { "CENTER", UIParent, "CENTER", 0, 40 }, save = "mapsPos",
		key = "maps", width = WIDTH, height = FirstHeight(), minWidth = 400, minHeight = 440, maxWidth = 900, maxHeight = 1000,
		-- (its foot full of buttons: the "?" in the heading; a controller reads its own keys)
		help = help, helpPad = L.HELP_TIP_PAD .. "\n" .. L.HELP_GPS,
		Build = Build, Layout = Layout, Refresh = Refresh })
end

-- Maps off: said, no window (a route drawn with nothing behind it reads as a bug); an open window can still be closed.
local function Off()
	if ns.On() then return false end
	ns.SayOff()
	return true
end

function ns.Toggle()
	if window and window:IsShown() then return window:Close() end
	if Off() then return end
	if not window then Create() end
	window:Open()
end

function ns.Open()
	if Off() then return end
	if not window then Create() end
	window:Open()
end

-- The atlas asked for by a command or a key, the same: Maps off, said; an open one can still be closed.
function ns.AtlasAsked(view)
	local atlas = ns.AtlasFrame()
	if not (atlas and atlas:IsShown()) and Off() then return end
	ns.AtlasToggle(view)
end

-- Turned on or off (the Maps module, or Wanderer with it): what runs without the window starts or stops, the way is
-- planned from where you stand now, a window open closes.
local function Switched()
	ns.RefreshFlightNotice()
	ns.RefreshFlightLine()
	if ns.On() then return ns.Replan() end
	if window and window:IsShown() then window:Close() end
	ns.Changed()
end

-- Init -----------------------------------------------------------------------------------------------------

BINDING_HEADER_WANDERERMAPS = "Wanderer: " .. W.ModuleName("maps")
BINDING_NAME_WANDERERMAPS_TOGGLE = L.BINDING_TOGGLE
BINDING_NAME_WANDERERMAPS_HERE = L.BINDING_HERE
-- (the keys do nothing until the Maps module is set up: an older Wanderer leaves it asleep)
function WandererMaps_Toggle() if ns.ready then ns.Toggle() end end
-- (the Maps module off: said, no note card)
function WandererMaps_Here() if ns.ready and not Off() then NoteHere() end end

-- A quest taken or handed in (the Quests module's steps): its steps ticked, quietly (Shift held: left as they are).
local function QuestDone(event, ...)
	if U.IsSkipping() then return end
	local first, second = ...
	local id = tonumber(second) or tonumber(first)
	if event == "QUEST_TURNED_IN" then
		ns.TickQuest(tonumber(first), { take = true, objective = true, handin = true })
	elseif id then
		ns.TickQuest(id, { take = true })
	end
end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	-- (Util.MapKind, Util.Library, Skin.WholeTip)
	W.RegisterModule({
		key = "maps",
		addon = ADDON,
		slash = "/wmaps",
		title = W.ModuleName("maps"),
		news = L.NEWS_LINES,
		newSettings = { "MAPS_CAREFUL" }, -- (what the version published before did not have)
		defaults = { enabled = true, followGame = true, gps = true, boats = true, gamePin = true, minimap = true, arrow = true, arrowQuiet = true, careful = true,
			world = true, unexplored = true, explored = true, zoneFacts = true, services = false, flightNotice = false,
			hearth = false, passages = true, travel = "balanced", atlas = true, flightLine = true, corpse = true, noteRadius = 250, atlasOthers = true, gather = true,
			gatherFree = 22, gatherNear = 30, gatherMost = 15, gatherRespawn = 10, gatherEmpty = true },
		ranges = { ["maps.noteRadius"] = { 25, 250, 25 }, ["maps.gatherFree"] = { 0, 60, 2 }, ["maps.gatherNear"] = { 0, 100, 5 },
			["maps.gatherMost"] = { 5, 40, 5 }, ["maps.gatherRespawn"] = { 5, 60, 5 } },
		-- (the flight line names the destination: Wanderer's travel card leaves it the title, keeps the fade and the camera)
		takes = { flightCard = function() return ns.On() and ns.Settings().flightLine and true or false end },
		launcher = { label = L.TITLE, open = function() ns.Toggle() end },
		refresh = Switched,
		-- (the suite's rule: a master switch first where something runs without the window (here the arrow, the
		-- pins, the flight line), then the window's Open; what guides you on the way; the route, the world map, the flights)
		options = function(o)
			local enabled = o.Checkbox("maps", "enabled", L.MODULE_SWITCH:format(W.ModuleName("maps")), L.ENABLE_DESC, Switched)
			local on = o.IsOn("maps", "enabled")
			local function Check(key, label, desc, refresh) return o.Under(o.Checkbox("maps", key, label, desc, refresh), enabled, on) end
			o.Under(o.Button(L.TITLE, L.OPEN, L.OPEN_DESC, function()
				o.CloseSettings()
				ns.Open()
			end), enabled, on)

			o.Header(L.SECTION_GUIDANCE)
			-- (the arrow and what it follows)
			local arrowRow = Check("arrow", L.ARROW_OPTION, L.ARROW_OPTION_DESC, ns.Changed)
			local arrowOn = o.IsOn("maps", "arrow")
			o.Under(o.Checkbox("maps", "arrowQuiet", L.ARROW_QUIET, L.ARROW_QUIET_DESC), arrowRow, arrowOn)
			o.Under(o.Checkbox("maps", "followGame", L.FOLLOW_GAME, L.FOLLOW_GAME_DESC, ns.Changed), arrowRow, arrowOn)
			o.Under(o.Checkbox("maps", "corpse", L.CORPSE_OPTION, L.CORPSE_OPTION_DESC, ns.RefreshArrow), arrowRow, arrowOn)
			Check("gamePin", L.GAME_PIN_OPTION, L.GAME_PIN_OPTION_DESC, ns.Changed)
			local minimapRow = Check("minimap", L.MINIMAP, L.MINIMAP_DESC, ns.Changed)
			o.Under(o.Slider("MAPS_NOTE_RADIUS", L.NOTE_RADIUS, "maps.noteRadius", L.DISTANCE, ns.RefreshMinimap), minimapRow,
				o.IsOn("maps", "minimap"))

			-- (what is too strong for you on the way: on the arrow, and in red on the route's line)
			Check("careful", L.CAREFUL, L.CAREFUL_DESC, function()
				ns.ForgetDanger()
				ns.Changed()
			end)
			-- (boats and the hearthstone only matter to the guided route)
			o.Header(L.SECTION_ROUTE)
			local gps = Check("gps", L.GPS, L.GPS_DESC, ns.Replan)
			local gpsOn = o.IsOn("maps", "gps")
			o.Under(o.Checkbox("maps", "boats", L.BOATS, L.BOATS_DESC, ns.Replan), gps, gpsOn)
			o.Under(o.Checkbox("maps", "hearth", L.HEARTH_OPTION, L.HEARTH_OPTION_DESC, ns.Replan), gps, gpsOn)
			o.Under(o.Checkbox("maps", "passages", L.PASSAGES_OPTION, L.PASSAGES_OPTION_DESC, ns.Replan), gps, gpsOn)
			o.Under(o.Dropdown("MAPS_TRAVEL", L.TRAVEL, L.TRAVEL_DESC, "balanced",
				{ { "fast", L.TRAVEL_FAST }, { "balanced", L.TRAVEL_BALANCED }, { "cheap", L.TRAVEL_CHEAP } },
				function() return ns.Settings() and ns.Settings().travel or "balanced" end,
				function(value) if ns.Settings() then ns.Settings().travel = value; ns.Replan() end end), gps, gpsOn)

			o.Header(L.SECTION_WORLD_MAP)
			Check("atlas", L.ATLAS_OPTION, L.ATLAS_OPTION_DESC, ns.Changed)
			Check("atlasOthers", L.ATLAS_OTHERS_OPTION, L.ATLAS_OTHERS_OPTION_DESC, ns.AtlasRefresh)
			-- (offered only with a gathering trade: asked again each time the page is laid out; the saved value is kept)
			local gatherRow = Check("gather", L.ATLAS_GATHER_OPTION, L.ATLAS_GATHER_OPTION_DESC, ns.GatherChanged)
			local function NoTrade() return not ns.GatherAvailable() end
			gatherRow.hidden = NoTrade
			-- (what the minimap's gathering spots do, under the one switch: nothing to set without a gathering trade)
			local gatherOn = o.IsOn("maps", "gather")
			for _, row in ipairs({
				o.Slider("MAPS_GATHER_FREE", L.GATHER_FREE, "maps.gatherFree", L.GATHER_PIXELS, ns.RefreshMinimap),
				o.Slider("MAPS_GATHER_NEAR", L.GATHER_NEAR, "maps.gatherNear", L.DISTANCE, ns.RefreshMinimap),
				o.Slider("MAPS_GATHER_MOST", L.GATHER_MOST, "maps.gatherMost", "%d", ns.RefreshMinimap),
				o.Slider("MAPS_GATHER_RESPAWN", L.GATHER_RESPAWN, "maps.gatherRespawn", L.GATHER_MINUTES, ns.RefreshMinimap),
				o.Checkbox("maps", "gatherEmpty", L.GATHER_EMPTY_OPTION, L.GATHER_EMPTY_OPTION_DESC),
			}) do
				o.Under(row, gatherRow, gatherOn).hidden = NoTrade
			end
			Check("world", L.WORLD_OPTION, L.WORLD_OPTION_DESC, ns.RefreshWorld)
			Check("unexplored", L.UNEXPLORED_OPTION, L.UNEXPLORED_OPTION_DESC, ns.RefreshWorld)
			Check("explored", L.EXPLORED_OPTION, L.EXPLORED_OPTION_DESC, ns.RefreshWorld)
			Check("zoneFacts", L.ZONE_FACTS_OPTION, L.ZONE_FACTS_OPTION_DESC, ns.RefreshWorld)
			Check("services", L.SERVICES_OPTION, L.SERVICES_OPTION_DESC, ns.RefreshServices)

			o.Header(L.SECTION_FLIGHTS)
			Check("flightLine", L.FLIGHT_LINE_OPTION, L.FLIGHT_LINE_OPTION_DESC, ns.RefreshFlightLine)
			Check("flightNotice", L.FLIGHT_NOTICE_OPTION, L.FLIGHT_NOTICE_OPTION_DESC, ns.RefreshFlightNotice)
		end,
	})
	SLASH_WANDERERMAPS1 = "/wmaps"
	-- (its short word opens the atlas itself)
	_G.SLASH_WANDERERATLAS1 = "/watlas"
	SlashCmdList.WANDERERATLAS = function() ns.AtlasAsked() end
	SlashCmdList.WANDERERMAPS = function(text)
		-- (coordinates keep the name as typed)
		local command, rest = (text or ""):match("^%s*(%a+)%s*(.*)$")
		if command and command:lower() == "way" then return ns.Way(rest) end
		text = (text or ""):lower()
		if text:find("^%s*atlas%s*dump") then
			ns.AtlasDump()
			-- (closed: the shapes are noted while it is open, the dump alone says little)
			local atlas = ns.AtlasFrame()
			if not (atlas and atlas:IsShown()) then W.Print(L.ATLAS_DUMP_CLOSED) end
			return W.Print(L.ATLAS_DUMP_DONE)
		end
		if text:find("^%s*trajet") or text:find("^%s*route") then return ns.RouteDump() end
		if text:find("^%s*atlas") then return ns.AtlasAsked() end
		if text:find("^%s*tour") then return WandererMaps_GatherTour() end
		ns.Toggle()
	end
	ns.OnChanged(Draw)
	ns.InitTransport()
	if ns.InitWay then ns.InitWay() end
	if ns.InitPassages then ns.InitPassages() end
	if ns.InitRouter then ns.InitRouter() end
	ns.InitPins()
	ns.InitServices()
	ns.InitFlights()
	ns.InitFlightLine()
	ns.InitWorld()
	ns.InitArrow()
	ns.InitMinimap()
	ns.InitGather()
	if ns.InitGatherAssist then ns.InitGatherAssist() end
	ns.InitAtlas()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED" }) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", function(_, event, ...) QuestDone(event, ...) end)
	-- For the other addons (the Quests module...): a place to go to (asked first when it would let a route of
	-- several steps go: true all the same), a step more (false and why: "full", "here", "off", each said), a note, a map
	-- link in the chat's box. Each place may say why it goes there: info { kind "take" / "handin" / "objective",
	-- quest, label }.
	-- (the Maps module turned off: no route behind nothing shown; the way is the game's own pin, a step is refused and said)
	-- (the atlas there to show a quest or a habitat: the Maps module on, its atlas on)
	local function AtlasOn() return ns.On() and ns.Settings().atlas and true or false end
	-- (AddNote, Clear, Toggle and Steps serve no addon of the family: kept for the players' macros and for other addons)
	_G.WandererMaps = {
		-- (Wanderer's cinematic view: the seconds left of the flight, and whether they are guessed)
		FlightLeft = function() if ns.FlightLeft then return ns.FlightLeft() end end,
		-- (the Maps module on: its route and notes offered; off, the others offer the game's own pin alone)
		IsOn = ns.On,
		-- (the Professions module: its spots setting or a trade changed)
		GatherChanged = function() if ns.GatherChanged then ns.GatherChanged() end end,
		AtlasOn = AtlasOn,
		Go = function(map, x, y, title, info)
			if not ns.On() then return U.Pin(map, x, y) and true or false end
			return ns.GoTo({ map = map, x = x, y = y, title = title }, info)
		end,
		-- (a place clicked in another addon, the family's one grammar: Shift+click a map link in the chat, Ctrl+click a
		-- step of the route, else followed; switched off: the game's own pin)
		Click = function(map, x, y, title, info)
			if not ns.On() then return U.Pin(map, x, y) and true or false end
			return ns.PlaceClick({ map = map, x = x, y = y, title = title }, info)
		end,
		AddStep = function(map, x, y, title, info)
			if not ns.On() then
				ns.SayOff()
				return false, "off"
			end
			local step, why = ns.AddStep(map, x, y, title, info)
			return step ~= nil, why
		end,
		-- (switched off: no note kept, no link made, no route cleared)
		AddNote = function(map, x, y, title, icon)
			if not ns.On() then return false end
			return ns.AddNote(map, x, y, title, icon) ~= nil
		end,
		ChatLink = function(map, x, y, title)
			if not ns.On() then return nil end
			return ns.ChatLink(map, x, y, title)
		end,
		Clear = function()
			if not ns.On() then return false end
			ns.ClearRoute()
			return true
		end,
		Toggle = function() ns.Toggle() end,
		-- (the Bestiary module: a creature's habitat drawn on the atlas, opened on its map with the most of it)
		ShowHabitat = function(id, title, places)
			if not AtlasOn() then return false end
			-- (a part written wrong by another addon is left out)
			local parts = {}
			for _, part in ipairs(type(places) == "table" and places or {}) do
				if type(part) == "table" and part.map and type(part.points) == "table" then parts[#parts + 1] = part end
			end
			if not parts[1] then return false end
			ns.AtlasShow(parts[1].map)
			ns.AtlasHabitat(id, title, parts)
			return true
		end,
		-- (the Professions module: a zone of its fishing book, on the atlas)
		ShowMap = function(map)
			if not (AtlasOn() and map) then return false end
			ns.AtlasShow(map)
			return true
		end,
		-- (the Adventures module: a dungeon's floors on the atlas, by its instance's number; whether there are any)
		HasPlan = function(instance) return AtlasOn() and ns.Underground.FirstFloor(instance) ~= nil end,
		ShowPlan = function(instance)
			local floor = AtlasOn() and ns.Underground.FirstFloor(instance)
			if not floor then return false end
			ns.AtlasShow(floor)
			return true
		end,
		-- (the Quests module's list: a quest of your log opened on the atlas; false when the atlas is off)
		ShowQuest = function(id, title)
			if not AtlasOn() then return false end
			ns.AtlasShow()
			ns.AtlasOpenQuest(id, title)
			return true
		end,
		-- A whole route from places ({ { map, x, y, title } }), ordered from where you stand, each the nearest
		-- from the last (a sensible tour); a route already there is asked about first. How many steps it made
		-- (-1: asked, or the Maps module off and said).
		-- (the Maps module off: no route made behind nothing shown, said; -1 as when asked)
		Route = function(places)
			if not ns.On() then
				ns.SayOff()
				return -1
			end
			return ns.RouteFrom(places)
		end,
		Steps = function() return ns.On() and #ns.Route().steps or 0 end,
	}
	ns.ready = true
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
