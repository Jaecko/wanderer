local _, ns = ...
local L = ns.L

-- The tales of the book of adventures: your class's own story, the world's secrets (chains nobody gives: a note, a plank, a
-- figurine starts them) and the libraries' books. Read here for the other pages too: a zone's secret, the nearest one, what
-- your class still has to tell you.

local W = Wanderer
local U = W.Util
local Skin = W.Skin

local Tales = {}
ns.Tales = Tales

local NOTE_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local QUESTING = 116 -- (the game's category of its questing groups: the picture of a tale that has no place)
local SHOWN = 4 -- (the secrets of the page; the others behind their button)
ns.BOOKS_ART = { category = QUESTING }
Tales.ICON = NOTE_ICON

-- Your class's story -----------------------------------------------------------------------------------------------------

-- { done, total, node (its next quest: to do now, else the first that waits for a level), level (that level, nil: now), band (where it is read) }
function Tales.Class()
	local done, total, now, waits = 0, 0, nil, nil
	for _, band in ipairs(ns.Places("class")) do
		local levels = ns.Summary(band.id, "class")
		if levels.total > 0 then
			done, total = done + levels.done, total + levels.total
			if not now and levels.done < levels.total then
				local tree = ns.Tree(band.id, "class")
				local current = ns.PlacePage.Current(tree)
				if current then now = { node = current, band = band.id } end
				for _, node in ipairs(tree) do
					if node.dungeon and node.status == "level" and (not waits or node.quest.requiredLevel < waits.level) then
						waits = { node = node, band = band.id, level = node.quest.requiredLevel }
					end
				end
			end
		end
	end
	local next = now or waits or {}
	return { done = done, total = total, node = next.node, level = next.level, band = next.band }
end

function Tales.ClassWords(story)
	if story.level then return L.CLASS_NEXT_LEVEL:format(story.level) end
	if story.node then return L.CLASS_NEXT_NOW:format(ns.QuestName(story.node.quest)) end
	return story.done >= story.total and L.CLASS_ALL_DONE or L.CLASS_WAITS
end

-- The secrets -----------------------------------------------------------------------------------------------------------------

-- Every secret for you: { place, levels (ns.Summary), area (where its next step is), state ("log", "take", "later", "done"), left (its quests
-- still to do), far (from you) }, the ones under way first, then the nearest.
function Tales.Secrets()
	local list = {}
	for _, place in ipairs(ns.Places("secrets")) do
		local levels = ns.Summary(place.id, "secrets")
		if levels.total > 0 then
			local state = levels.done >= levels.total and "done" or levels.log > 0 and "log" or levels.take > 0 and "take" or "later"
			local one = { place = place, levels = levels, state = state, left = levels.total - levels.done, far = math.huge }
			for _, id in ipairs(ns.PlaceQuestIds(place.id, "secrets")) do
				local quest = ns.Quest(id)
				local status = quest and ns.ForYou(quest) and ns.Status(quest)
				if status and status ~= "closed" and (state == "done" or status ~= "done" and status ~= "passed") then
					local giver = ns.Giver(quest)
					if giver and giver.zone then
						one.area = one.area or giver.zone
						if giver.x and one.far == math.huge then one.far = ns.FarFrom(ns.MapOf(giver.zone), giver.x, giver.y) end
					end
					one.next = one.next or { quest = quest, status = status }
					if status == "active" or status == "available" then
						one.next = { quest = quest, status = status }
						break
					end
				end
			end
			list[#list + 1] = one
		end
	end
	local order = { log = 1, take = 2, later = 3, done = 4 }
	table.sort(list, function(a, b)
		if a.state ~= b.state then return order[a.state] < order[b.state] end
		if a.far ~= b.far then return a.far < b.far end
		if (a.levels.low or 0) ~= (b.levels.low or 0) then return (a.levels.low or 0) < (b.levels.low or 0) end
		return a.place.id < b.place.id
	end)
	return list
end

-- Those of a zone, still to be told.
function Tales.In(area, secrets)
	local found = {}
	for _, one in ipairs(secrets or Tales.Secrets()) do if one.area == area and one.state ~= "done" then found[#found + 1] = one end end
	return found
end

-- The nearest you can begin or go on with now (nil: none).
function Tales.Nearest(secrets)
	for _, one in ipairs(secrets or Tales.Secrets()) do
		if one.state == "log" or one.state == "take" and (one.levels.low or 0) <= ns.YourLevel() + 3 then return one end
	end
end

-- What waits at its end: its words and their role (a piece better for you said so).
function Tales.EndWords(one)
	local reward = one.place.reward
	if not reward then return nil end
	local _, link = U.ItemInfo(reward)
	if link and W.UpgradeGain(link) then return L.SECRET_END_BETTER, "good" end
	return L.SECRET_END:format((U.ItemLabel(reward))), "soft"
end

-- The button that goes to its next step, nil when nothing is to be done now.
function Tales.Button(one)
	local next = one.next
	local words, who, info, tip = nil, nil, nil, nil
	if next and one.state ~= "done" then words, who, info, tip = ns.MainAction(next.quest, next.status, ns.Asks(next.quest)) end
	if not words then return nil end
	return { one.state == "log" and L.TRIP_CONTINUE or L.SECRET_SEARCH, function() ns.Follow(who, info) end, tip }
end

local WORDS = { log = "SECRET_UNDER_WAY", later = "JOURNEY_LATER", done = "SECRET_DONE" }
-- A secret as a line of a page. The name is what waits at its end; open(one): its page.
function Tales.Line(one, rule, open)
	local zone, low = one.area and ns.AreaName(one.area), one.levels.low
	local where = {}
	if zone then where[1] = zone end
	if one.state == "log" then where[#where + 1] = L.JOURNEY_COUNT:format(one.levels.done, one.levels.total)
	elseif one.state ~= "done" and low then where[#where + 1] = L.LEVEL:format(low) end
	local button = Tales.Button(one)
	return { icon = one.place.reward and U.ItemIcon(one.place.reward) or NOTE_ICON, item = one.place.reward, name = one.place.name, nameRole = one.state == "done" and "muted" or "text",
		where = table.concat(where, " · "), state = WORDS[one.state] and L[WORDS[one.state]] or nil, stateRole = one.state == "done" and "good" or one.state == "log" and "gold" or "muted",
		button = button, rule = rule, run = function() open(one) end }
end

-- The panel of a zone's secret (one: the first of them).
function Tales.Column(one, open)
	return { role = "violet", title = L.SECRET_HERE, titleRole = "violet", draw = function(story)
		story:Line({ icon = NOTE_ICON, name = L.SECRET_START, where = U.Plural(one.left, L.SECRET_QUESTS_ONE, L.SECRET_QUESTS), run = function() open(one) end, tip = { L.SECRET_START, L.SECRET_OPEN } })
		local words, role = Tales.EndWords(one)
		if words then story:Words(words, "GameTooltipText", role, 6) end
		local button = Tales.Button(one)
		if button then
			button.quiet = true
			story:Buttons({ button }, 10)
		elseif one.levels.low and one.levels.low > ns.YourLevel() then story:Words(L.JOURNEY_BACK_AT:format(one.levels.low), "GameTooltipText", "soft", 6) end
	end }
end

-- The panel of the books to find: entries (Library.On's), three at most.
function Tales.BooksColumn(entries, more)
	return { role = "blue", title = L.BOOKS_HERE, titleRole = "blue", count = #entries > 3 and tostring(#entries) or nil, draw = function(story)
		for index = 1, math.min(3, #entries) do story:Line(ns.Library.Line(entries[index], index > 1)) end
		if #entries > 3 then story:Buttons({ { L.BOOKS_ALL, more, nil, quiet = true } }, 6) end
	end }
end

-- The page ----------------------------------------------------------------------------------------------------------------------

-- view: { story, open(kind, id) (a page of the tales: "class" and a band, "secrets" and a secret, "books") }
function Tales.Draw(view)
	local story = view.story
	story:Begin()
	local class = Tales.Class()
	if class.total > 0 then
		local _, file = UnitClass("player")
		local crest = "Interface\\Icons\\ClassIcon_" .. tostring(file)
		story:Banner({ over = L.CLASS_STORY, name = (UnitClass("player")) or L.CLASS, art = function(texture, aspect)
			-- (the class's crest, wide: its middle, faded into the dark)
			local keep = 0.4 / math.max(1, aspect or 1)
			texture:SetTexture(crest)
			texture:SetTexCoord(0.1, 0.9, 0.5 - keep, 0.5 + keep)
		end, story = Tales.ClassWords(class), buttons = { { L.CLASS_READ, function() view.open("class", class.band) end, L.CLASS_READ_DESC } },
			note = L.CLASS_CHAPTERS:format(class.done, class.total), noteRole = "good" })
	end
	local secrets, books = Tales.Secrets(), ns.Library.Books()
	local pierced = 0
	for _, one in ipairs(secrets) do if one.state == "done" then pierced = pierced + 1 end end
	local columns = {}
	if secrets[1] then
		columns[1] = { role = "violet", title = L.TALES_SECRETS, titleRole = "violet", count = L.SECRETS_COUNT:format(pierced, #secrets), draw = function()
			for index = 1, math.min(SHOWN, #secrets) do story:Line(Tales.Line(secrets[index], index > 1, function(one) view.open("secrets", one.place.id) end)) end
			if #secrets > SHOWN then story:Buttons({ { L.SECRETS_ALL:format(#secrets), function() view.open("secrets") end, nil, quiet = true } }) end
		end }
	end
	if books[1] then
		local done, _, carried, next = ns.Library.Counts(books)
		columns[#columns + 1] = { role = "blue", title = L.TALES_BOOKS, titleRole = "blue", count = L.BOOKS_GIVEN:format(done), draw = function()
			-- (the rewards as a road, the next one lit)
			local steps, level = {}, ns.YourLevel()
			for index, reward in ipairs(ns.LIBRARY_REWARDS or {}) do
				local behind = done >= reward.books
				steps[index] = { name = L.BOOKS_STEP:format(reward.books), number = tostring(reward.books), sign = behind and Skin.GlyphSign("check", "good") or nil,
					kind = behind and "done" or next and next.books == reward.books and "now" or "far", state = level < (reward.level or 1) and L.LEVEL:format(reward.level) or nil }
			end
			if steps[1] then story:Path({ key = "books", steps = steps, redraw = view.redraw }) end
			local words, role = ns.Library.RewardWords(next)
			if words then story:Words(words, "GameTooltipText", role, 2) end
			local near, lines = ns.Library.Nearest(books), 0
			for _, entry in ipairs(books) do
				if entry.state == "carried" and lines < 2 then
					lines = lines + 1
					story:Line(ns.Library.Line(entry, lines > 1))
				end
			end
			if near then story:Line(ns.Library.Line(near, carried > 0, true)) end
			local maps = ns.Maps()
			local buttons = { { L.BOOKS_ALL, function() view.open("books") end, nil, quiet = true } }
			if near and maps and maps.Route then table.insert(buttons, 1, { L.LIBRARY_ROUTE, ns.Library.Route, L.LIBRARY_ROUTE_DESC, quiet = true }) end
			story:Buttons(buttons)
		end }
	end
	if columns[1] then story:Columns(columns, 300) end
	story:End()
end
