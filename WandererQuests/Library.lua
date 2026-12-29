local _, ns = ...
local L = ns.L

-- The books of the libraries (LibraryData.lua), for the pages of the book of adventures: each with where it lies and where you
-- stand with it: to find, in your bags (to hand in), handed in, not in the game yet; how many you have handed in and the next
-- reward; those of a map, the nearest from you; your librarian; with the Maps module, a route through the books still to find.
-- A book clicked: followed (the Maps module) or the game's own pin on it, one in your bags to whoever takes it (the librarian,
-- or for some the mage trainer); right click: its menu.

local W = Wanderer
local U = W.Util
local Skin = W.Skin
local Safe, Clean = U.Safe, U.Clean

local ICON = "Interface\\Icons\\INV_Misc_Book_07"

local Library = { ICON = ICON }
ns.Library = Library

local function Side() return Clean(Safe(UnitFactionGroup, "player")) end

local function Done(quest) return Clean(Safe(C_QuestLog.IsQuestFlaggedCompleted, quest)) and true or false end

local function BookName(book)
	local name = U.ItemName(book.item)
	if name then return name end
	ns.AskItem(book.item)
	return Clean(Safe(C_QuestLog.GetTitleForQuestID, book.quest)) or (ns.ItemLabel(book.item))
end

local function MapName(map) return U.MapName(map) or "?" end

-- Where you stand with a book: "done", "carried", "find", "soon".
local function State(book)
	if Done(book.quest) then return "done" end
	if U.ItemCount(book.item, true) > 0 then return "carried" end
	if book.soon then return "soon" end
	return "find"
end

local ORDER = { carried = 1, find = 2, soon = 3, done = 4 }
local CHIPS = { done = { "LIBRARY_DONE", "good" }, carried = { "LIBRARY_CARRIED", "gold" }, soon = { "LIBRARY_SOON", "muted" } }

-- The books your side can take, in the order to see them: in your bags, to find (by level), not yet, handed in.
function Library.Books()
	local side, found = Side(), {}
	for _, book in ipairs(ns.LIBRARY_BOOKS or {}) do
		if not book.side or book.side == side then
			found[#found + 1] = { book = book, state = State(book), name = BookName(book) }
		end
	end
	table.sort(found, function(a, b)
		if a.state ~= b.state then return ORDER[a.state] < ORDER[b.state] end
		if a.book.level ~= b.book.level then return a.book.level < b.book.level end
		return a.name < b.name
	end)
	return found
end

-- A book's place (its first), followed or pinned.
local function Spot(book)
	local at = book.at[1]
	return at[1], at[2], at[3]
end

-- Who takes a book: { name, map, x, y (0 to 100), librarian (your librarian) }; nil when your side has none.
local function HandIn(book)
	local side = Side() or ""
	local npc = book.to == "mage" and ns.LIBRARY_MAGES and ns.LIBRARY_MAGES[side]
	if npc then
		local who = ns.Npc(npc)
		local map = who and ns.MapOf(who.zone)
		return { name = who and who.name or ("#" .. npc), map = map, x = map and who.x, y = map and who.y }
	end
	local at = ns.LIBRARIANS and ns.LIBRARIANS[side]
	return at and { librarian = true, map = at[1], x = at[2], y = at[3] } or nil
end

-- "Hand it to ... (where)".
local function HandText(to)
	local where = to.map and MapName(to.map) or "?"
	if to.librarian then return L.LIBRARY_HAND_LIBRARIAN:format(where) end
	return L.LIBRARY_HAND_TO:format(to.name, where)
end

local function GoHandIn(book)
	local to = HandIn(book) or {}
	ns.GoOrSay(to.map, to.x, to.y, to.librarian and L.LIBRARY_LIBRARIAN or to.name)
end

-- A book clicked: carried, to whoever takes it; else to where it lies.
local function GoTo(entry)
	if entry.state == "carried" then return GoHandIn(entry.book) end
	local map, x, y = Spot(entry.book)
	ns.GoOrSay(map, x, y, entry.name)
end

-- For Wanderer's reader: a library book of your side says who takes it, or that it was handed in (nil: not one).
function ns.BookNote(title, item)
	local side = Side()
	for _, book in ipairs(ns.LIBRARY_BOOKS or {}) do
		if (item and item == book.item) or (title and title ~= "" and title == U.ItemName(book.item)) then
			if book.side and book.side ~= side then return nil end
			if Done(book.quest) then return L.LIBRARY_NOTE_DONE end
			local to = HandIn(book)
			return to and L.LIBRARY_NOTE:format(HandText(to)) or nil
		end
	end
	return nil
end

-- A book's card (its right click, its "..."): to whoever takes it, then each of its places (go there, a step of
-- the route).
local function BookMenu(owner, entry)
	local maps = ns.Maps()
	local choices = {}
	local to = entry.state ~= "done" and HandIn(entry.book)
	if to then choices[#choices + 1] = { text = HandText(to), glyph = "home", onClick = function() GoHandIn(entry.book) end } end
	-- (the step tied to its quest only when Quests can show it: a library's quest is not in its lists, and Wanderer
	-- Maps' "Open the quest" would then only say so; its name says the book)
	local info = ns.PlaceOf(entry.book.quest) and { quest = entry.book.quest } or nil
	-- (several places: each line says which, a wider card for it)
	local several = #entry.book.at > 1
	for _, at in ipairs(entry.book.at) do
		local where = L.WHERE:format(MapName(at[1]), at[2], at[3])
		local right = several and MapName(at[1]) or nil
		choices[#choices + 1] = { text = maps and L.GO_THERE or L.LIBRARY_PIN, glyph = "chevron", hint = where, right = right,
			onClick = function() ns.GoOrSay(at[1], at[2], at[3], entry.name) end }
		if maps and maps.AddStep then
			choices[#choices + 1] = { text = L.TO_ROUTE, glyph = "plus", hint = where, right = right,
				onClick = function() ns.SayToRoute({ map = at[1], x = at[2], y = at[3], name = entry.name }, info) end }
		end
	end
	Skin.ActionCard(owner, { title = entry.name, rows = choices, atCursor = true, width = several and 320 or nil })
end

-- How many are handed in, of how many, and the next reward: { books, level, left (books still to hand in), ready, waits (its level) }.
function Library.Counts(books)
	local done, total, carried, next = 0, 0, 0, nil
	for _, entry in ipairs(books) do
		if entry.state ~= "soon" then total = total + 1 end
		if entry.state == "done" then done = done + 1 elseif entry.state == "carried" then carried = carried + 1 end
	end
	for _, reward in ipairs(ns.LIBRARY_REWARDS or {}) do
		if not Done(reward.quest) then
			local level = reward.level or 1
			next = { books = reward.books, level = level, left = math.max(0, reward.books - done) }
			next.waits = next.left == 0 and ns.YourLevel() < level
			next.ready = next.left == 0 and not next.waits
			break
		end
	end
	return done, total, carried, next
end

-- The next reward in words, and their role.
function Library.RewardWords(next)
	if not next then return nil end
	if next.waits then return L.LIBRARY_REWARD_LEVEL:format(next.books, next.level), "soft" end
	if next.ready then return L.LIBRARY_REWARD_READY:format(next.books), "good" end
	return L.LIBRARY_REWARD_NEXT:format(next.left, next.books), "soft"
end

-- Those still to find on a map (a zone's), those of your level first.
function Library.On(map, books)
	local found = {}
	for _, entry in ipairs(map and (books or Library.Books()) or {}) do
		if entry.state == "find" then
			for _, at in ipairs(entry.book.at) do
				if at[1] == map then
					found[#found + 1] = entry
					break
				end
			end
		end
	end
	return found
end

-- The nearest from you among those to find (its place sure, of your level); nil: none.
function Library.Nearest(books)
	local best, far
	for _, entry in ipairs(books or Library.Books()) do
		if entry.state == "find" and not entry.book.unsure and entry.book.level <= ns.YourLevel() + 3 then
			for _, at in ipairs(entry.book.at) do
				local away = ns.FarFrom(at[1], at[2], at[3])
				if not far or away < far then best, far = entry, away end
			end
		end
	end
	return best
end

-- A book as a line of a page: its place, where you stand with it, the way there.
function Library.Line(entry, rule, place)
	local book = entry.book
	local chip = CHIPS[entry.state]
	local to = entry.state ~= "done" and HandIn(book)
	local where = {}
	if place then
		where[1] = MapName(book.at[1][1]) .. (book.at[2] and " / " .. MapName(book.at[2][1]) or "")
	end
	if entry.state == "carried" then where = { to and HandText(to) or nil }
	elseif entry.state ~= "done" and book.level > 1 then where[#where + 1] = L.LEVEL:format(book.level) end
	if book.unsure and entry.state ~= "done" then where[#where + 1] = L.LIBRARY_UNSURE end
	local button
	if entry.state == "carried" then button = { L.GO_HANDIN, function() GoTo(entry) end }
	elseif entry.state == "find" then button = { L.GO_THERE, function() GoTo(entry) end } end
	return { icon = ICON, name = entry.name, nameRole = entry.state == "done" and "muted" or entry.state == "soon" and "soft" or "text", where = where[1] and table.concat(where, " · ") or nil,
		state = chip and entry.state ~= "carried" and L[chip[1]] or nil, stateRole = chip and chip[2], button = button, rule = rule, padRight = true,
		tip = { entry.name, L.LEVEL:format(book.level), to and HandText(to) or nil }, run = function(_, mouse)
			if mouse == "RightButton" then return BookMenu(nil, entry) end
			if entry.state ~= "done" then GoTo(entry) end
		end }
end

-- The books still to find as stops of a route (map: that one's alone).
function Library.Stops(map)
	local places = {}
	for _, entry in ipairs(Library.Books()) do
		if entry.state == "find" and not entry.book.unsure then
			for _, at in ipairs(entry.book.at) do
				if not map or at[1] == map then
					places[#places + 1] = { map = at[1], x = at[2] / 100, y = at[3] / 100, title = entry.name }
					break
				end
			end
		end
	end
	return places
end

-- The books still to find as a route of the Maps module (each the nearest from the last).
function Library.Route()
	local maps = ns.Maps()
	if not (maps and maps.Route) then return end
	local places = Library.Stops()
	if not places[1] or maps.Route(places) == 0 then W.Print(L.LIBRARY_ROUTE_NONE) end
end

function Library.Librarian()
	local at = ns.LIBRARIANS and ns.LIBRARIANS[Side() or ""]
	if not at then return end
	ns.GoOrSay(at[1], at[2], at[3], L.LIBRARY_LIBRARIAN)
end

-- Every book, on a page of its own (from the tales).
function Library.Draw(story, back)
	local books = Library.Books()
	local done, total, _, next = Library.Counts(books)
	local maps = ns.Maps()
	story:Begin()
	story:Buttons({ { L.BACK_TALES, back, nil, quiet = true } }, 0)
	story:Gap(8)
	story:Banner({ over = L.TALES_BOOKS, name = L.LIBRARY_COUNT:format(done, total), art = ns.BOOKS_ART, story = (Library.RewardWords(next)), buttons = {
		maps and maps.Route and { L.LIBRARY_ROUTE, Library.Route, L.LIBRARY_ROUTE_DESC } or { L.LIBRARY_LIBRARIAN, Library.Librarian, L.LIBRARY_LIBRARIAN_DESC },
		maps and maps.Route and { L.LIBRARY_LIBRARIAN, Library.Librarian, L.LIBRARY_LIBRARIAN_DESC, quiet = true } or nil } })
	local state
	local heads = { carried = L.LIBRARY_CARRIED, find = L.BOOKS_FIND, soon = L.LIBRARY_SOON, done = L.LIBRARY_DONE }
	for _, entry in ipairs(books) do
		if entry.state ~= state then
			state = entry.state
			story:Head(heads[state], 18)
			story:Line(Library.Line(entry, false, true))
		else
			story:Line(Library.Line(entry, true, true))
		end
	end
	if not books[1] then story:Words(L.LIBRARY_NONE, "GameTooltipText", "soft", 16) end
	story:End()
end
