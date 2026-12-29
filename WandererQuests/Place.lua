local _, ns = ...

-- A place of the window told as a journey (the core's pieces, Journey.lua). On the left the places on their pictures, by what
-- you can do there now; on the right the one chosen: its banner (a word of its story, what is there for you, its door, the best
-- its quests give you), the one quest to do now, then its chains: a road of seals for each, what is behind you and what is far ahead
-- folded in one line, what waits at its end last. A zone says its secret and its books too; a dungeon or a raid, what the Adventures
-- part knows of it (its levels, the road to its keys and its door, its bosses, its groups: ns.Doors). Drawn only: which place, which filter, what a click does are the window's (Window.lua).

local L = ns.L
local W = Wanderer
local U = W.Util
local Skin = W.Skin

local Page = {}
ns.PlacePage = Page

local FEW = 3 -- (a place is still for you with this many quests near your level to take, or a third of what it has)
local AHEAD = 5 -- (one whose quests are this far above you at most, and whose road can be begun now: for now too)
local FOLD_LEAST = 2 -- (one step alone is never folded: its line would take as much room)
local QUESTING = 116 -- (the game's category of its questing groups: the picture of a place that has none)
local UPGRADE = CreateAtlasMarkup and CreateAtlasMarkup("bags-greenarrow", 12, 12) or "|cff1eff00+|r"
local DONE_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"

local function Behind(status) return status == "done" or status == "passed" or status == "closed" end
local function Doable(status) return status == "available" or status == "active" end

-- The places ----------------------------------------------------------------------------------------------------------

-- The area whose picture a place shows: its own; your class's levels and the secrets, where their next quest is given.
local function AreaOf(place, kind)
	if kind == "dungeons" or kind == "zones" then return place.id end
	local first
	for _, id in ipairs(ns.PlaceQuestIds(place.id, kind)) do
		local quest = ns.Quest(id)
		local giver = ns.ForYou(quest) and ns.Giver(quest)
		if giver and giver.zone then
			first = first or giver.zone
			if not Behind(ns.Status(quest)) then return giver.zone end
		end
	end
	return first
end

local HEADS = { now = "JOURNEY_NOW", doors = "GROUP_DOORS", later = "JOURNEY_LATER", low = "GROUP_LOW", done = "GROUP_DONE" }
local CRAFTING = 16941 -- (the crafting quests' heading in the game's log, no land of its own: last)
local ORDER = { "now", "doors", "later", "low", "done" }
local DOORS_AHEAD = 10 -- (a closed door this far above you at most: a road to begin; farther, for later)

-- A dungeon or a raid with its levels: by them, a door still closed apart.
local function DungeonRank(entry)
	local info, levels, level = entry.info, entry.levels, ns.YourLevel()
	local low, high = info.low or levels.low or 0, info.high or levels.high
	if info.gated then return low <= level + DOORS_AHEAD and "doors" or "later" end
	if levels.log > 0 then return "now" end
	if low > level then return "later" end
	if high and level > high + ns.FAR_BELOW then return "low" end
	return "now"
end

local function RankOf(entry, kind)
	local levels = entry.levels
	if entry.info and (entry.info.low or levels.low) then return DungeonRank(entry) end
	if levels.done >= levels.total then return "done" end
	if levels.log > 0 then return "now" end
	if levels.take > 0 then return (levels.near >= FEW or levels.near * 3 >= levels.take) and "now" or "low" end
	-- (nothing of its own to take: the quests that lead there may be; a zone's are another zone's)
	local level, low = ns.YourLevel(), levels.low or 0
	if kind ~= "zones" and low <= level + AHEAD and low >= level - ns.FAR_BELOW and Page.Current(ns.Tree(entry.dungeon.id, kind)) then return "now" end
	-- (levels long behind you, nothing left to take there)
	if (levels.high or low) < level - ns.FAR_BELOW then return "low" end
	return "later"
end

-- The places as the list takes them: under their headings, the one you are in first.
function Page.Groups(places, kind)
	local here, groups, out = kind == "zones" and ns.Here(kind) or nil, {}, {}
	for _, entry in ipairs(places) do
		entry.rank, entry.here = RankOf(entry, kind), here ~= nil and entry.dungeon.id == here
		if entry.here and entry.rank == "low" then entry.rank = "now" end
		entry.area = AreaOf(entry.dungeon, kind)
		local group = groups[entry.rank] or {}
		groups[entry.rank] = group
		table.insert(group, entry.here and 1 or #group + 1, entry)
	end
	-- (the zones of your level: the ones with the most for you first, yours before them all)
	if kind == "zones" and groups.now then
		table.sort(groups.now, function(a, b)
			if a.here ~= b.here then return a.here end
			if (a.dungeon.id == CRAFTING) ~= (b.dungeon.id == CRAFTING) then return b.dungeon.id == CRAFTING end
			local x, y = a.levels.near + a.levels.log, b.levels.near + b.levels.log
			if x ~= y then return x > y end
			return a.dungeon.name < b.dungeon.name
		end)
	end
	for _, key in ipairs(ORDER) do
		if groups[key] then
			out[#out + 1] = { header = L[HEADS[key]], key = key }
			for _, entry in ipairs(groups[key]) do out[#out + 1] = entry end
		end
	end
	return out
end

local function Range(levels)
	if not levels.low then return nil end
	if not levels.high then return levels.low .. "+" end
	return levels.low == levels.high and tostring(levels.low) or levels.low .. "-" .. levels.high
end
local function Art(entry) return { area = entry.area, category = QUESTING } end
Page.Art = Art
local function Far(entry) return entry.rank == "later" or entry.rank == "doors" end

-- "7 quests, 1 secret, 2 books": what a place holds for you, in words.
local function Holds(entry)
	local levels, words = entry.levels, {}
	local quests = levels.take + levels.log
	if quests > 0 then words[1] = U.Plural(quests, L.HOLDS_QUESTS_ONE, L.HOLDS_QUESTS) end
	if entry.secrets and entry.secrets[1] then words[#words + 1] = U.Plural(#entry.secrets, L.HOLDS_SECRETS_ONE, L.HOLDS_SECRETS) end
	if entry.books and entry.books[1] then words[#words + 1] = U.Plural(#entry.books, L.HOLDS_BOOKS_ONE, L.HOLDS_BOOKS) end
	return words[1] and table.concat(words, ", ") or nil
end

function Page.Tile(entry)
	local levels, words, info = entry.levels, {}, entry.info
	words[1] = entry.here and L.HERE_NOW or Range(info and info.low and info or levels)
	local road = info and info.road
	if road and road.rank ~= "done" then words[#words + 1] = (ns.Doors().RoadWord(road)) end
	words[#words + 1] = Holds(entry)
	local done = entry.rank == "done"
	return { name = entry.dungeon.name, word = table.concat(words, " · "), role = entry.rank == "now" and "gold" or "soft", art = Art(entry), far = Far(entry),
		sign = done and "check" or info and info.run and "star" or nil, signRole = done and "good" or "gold", share = not done and levels.total > 0 and levels.done / levels.total or 0,
		tip = L.PLACE_TIP:format(levels.take, levels.log, levels.done, levels.total) }
end

-- The chains ------------------------------------------------------------------------------------------------------------

-- The tree of a place as its chains, in the order they are drawn: { { key, chains = { { root, nodes, kept, rank } } } }, and every
-- quest the filter keeps, in that order. always: a quest asked for, kept whatever the filter says.
function Page.Sections(tree, filter, hideDone, always)
	local function Kept(node)
		if node.quest.id == always then return true end
		if filter == "take" then return node.status == "available" end
		if filter == "log" then return node.status == "active" end
		return not (hideDone and Behind(node.status))
	end
	local chains, chain = {}, nil
	for _, node in ipairs(tree) do
		if node.depth == 0 or not chain then
			chain = { root = node.quest.id, nodes = {}, kept = {}, rank = "done" }
			chains[#chains + 1] = chain
		end
		chain.nodes[#chain.nodes + 1] = node
		if Kept(node) then chain.kept[#chain.kept + 1] = node end
		if Doable(node.status) then chain.rank = "now" elseif chain.rank == "done" and not Behind(node.status) then chain.rank = "later" end
	end
	local sections, shown = {}, {}
	for _, key in ipairs({ "now", "later", "done" }) do
		local section = { key = key, chains = {} }
		-- (the quests that stand alone first, on one road; then each chain under its name)
		for _, alone in ipairs({ true, false }) do
			for _, one in ipairs(chains) do
				if one.rank == key and one.kept[1] and (#one.nodes == 1) == alone then
					section.chains[#section.chains + 1] = one
					for _, node in ipairs(one.kept) do shown[#shown + 1] = node end
				end
			end
		end
		if section.chains[1] then sections[#sections + 1] = section end
	end
	return sections, shown
end

-- The quest to do now: ready to hand in, else in your log, else to take; the place's own first, the nearest your level.
function Page.Current(tree)
	local best, most
	local level = ns.YourLevel()
	for _, node in ipairs(tree) do
		if Doable(node.status) then
			local score = (node.status == "active" and (ns.Ready(node.quest) and 4000 or 2000) or 0) + (node.dungeon and 1000 or 0)
				- math.abs((node.quest.questLevel or level) - level)
			if not most or score > most then best, most = node, score end
		end
	end
	return best
end

-- The words ----------------------------------------------------------------------------------------------------------------

local function Colored(words, color) return ("|cff%02x%02x%02x%s|r"):format(math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5), math.floor(color[3] * 255 + 0.5), words) end

-- A quest's level in its difficulty's color, as the game's log says it (one of Forever's own: once the game said it).
local function LevelWords(quest)
	if quest.questLevel then return Colored(tostring(quest.questLevel), { W.QuestLevelColor(quest.questLevel) }) end
	return quest.seen and "?" or nil
end

-- Hovered: its whole name, where you stand, its levels, its step in its chain, what holds it back, who was seen giving it.
local function Tip(node, better)
	local quest = node.quest
	local tip = { ns.QuestName(quest), ns.StatusText(quest, node.status) }
	if quest.seen then
		if quest.questLevel then tip[#tip + 1] = L.LEVEL:format(quest.questLevel) end
		tip[#tip + 1] = L.SEEN_AT:format(quest.seen.name or "?")
	else
		tip[#tip + 1] = L.LEVELS_LINE:format(quest.questLevel or 0, quest.requiredLevel or 0)
	end
	local step, steps = ns.ChainStep(quest)
	if step then tip[#tip + 1] = L.CHAIN_STEP:format(step, steps) end
	if node.status == "locked" or node.status == "shut" then
		local holds = ns.Missing(quest)
		if holds[1] then tip[#tip + 1] = L.STILL_NEEDS:format(table.concat(holds, quest.any and " / " or ", ")) end
	end
	if ns.IsForever(quest.id) then tip[#tip + 1] = L.FOREVER_WORDS end
	if better then tip[#tip + 1] = L.HAS_UPGRADE end
	if node.place then tip[#tip + 1] = node.place end
	return tip
end

local function Sign(file, size) return ("|T%s:%d:%d|t"):format(file, size or 14, size or 14) end

-- What a place holds for you: its own quests to take, in your log, done, of how many.
local function Counts(tree)
	local take, log, done, total = 0, 0, 0, 0
	for _, node in ipairs(tree) do
		if node.dungeon then
			total = total + 1
			if node.status == "available" then take = take + 1
			elseif node.status == "active" then log = log + 1
			elseif node.status == "done" or node.status == "passed" then done = done + 1 end
		end
	end
	return take, log, done, total
end

-- The drawing ---------------------------------------------------------------------------------------------------------------

-- view: { story, entry (the place), kind, tree, sections, shown, title (a search: its words; entry nil then), empty (what is said
-- when nothing is kept), chosen (the node chosen), opened (what is unfolded, by its key), choose(node, mouse, row), redraw(),
-- entrance (the door), Go() (the way to it), route (the way through the quests, a function) }. Returns the rows by quest.
local function DrawBanner(view)
	local entry, tree = view.entry, view.tree
	-- (its bosses looked at: its name only, theirs are the pictures)
	if entry.info and view.page == "bosses" then
		return view.story:Banner({ art = Art(entry), far = Far(entry), name = entry.dungeon.name })
	end
	local take, log, done, total = Counts(tree)
	local lines = { Skin.PlaceStory(entry.dungeon.id), nil }
	if lines[1] then lines[2] = "" end
	local facts = {}
	if take > 0 then facts[#facts + 1] = Sign(ns.AVAILABLE_ICON) .. " " .. L.COUNT_TAKE:format(take) end
	if log > 0 then facts[#facts + 1] = Sign("Interface\\GossipFrame\\ActiveQuestIcon") .. " " .. L.COUNT_LOG:format(log) end
	facts[#facts + 1] = Sign(DONE_ICON, 12) .. " " .. L.COUNT_DONE:format(("%d / %d"):format(done, total))
	lines[#lines + 1] = table.concat(facts, "   ")
	if view.entrance then
		lines[#lines + 1] = Skin.Colorize(L.ENTRANCE:format(L.WHERE:format(ns.AreaName(view.entrance.area or entry.dungeon.zone) or "?", view.entrance.x, view.entrance.y)), "soft")
	end
	-- (its doors and levels, as the game's group finder says them)
	local info, buttons, note, noteRole = entry.info, {}, nil, nil
	-- (a run of it under way: how far it went)
	if info and info.runWords then note, noteRole = info.runWords, "gold"
	elseif info and info.gated then note, noteRole = info.raid and L.DOOR_CLOSED_RAID or L.DOOR_CLOSED, "warn"
	elseif info and info.low and info.high and info.size then note = L.DUNGEON_LINE:format(info.low, info.high, info.size) end
	if view.route then
		buttons[1] = { L.PLACE_ROUTE, view.route, L.QUEST_ROUTE_DESC }
		local holds = Holds(entry)
		if view.kind == "zones" and holds then note, noteRole = L.ROUTE_HOLDS:format(holds), "good" end
	end
	if view.entrance then buttons[#buttons + 1] = { L.GO_THERE, view.Go, L.PIN_DESC, quiet = buttons[1] ~= nil } end
	-- The best its quests give you (two at most), else what a chain of secrets ends on.
	local best, rewards = {}, {}
	for _, node in ipairs(tree) do
		local reward = node.dungeon and not Behind(node.status) and ns.BestReward(node.quest)
		if reward then best[#best + 1] = { reward = reward, node = node } end
	end
	table.sort(best, function(a, b)
		if a.reward.gain ~= b.reward.gain then return a.reward.gain > b.reward.gain end
		return a.node.quest.id < b.node.quest.id
	end)
	local had = {}
	for _, one in ipairs(best) do
		local item = one.reward.item
		if #rewards < 2 and not had[item.id] then
			had[item.id] = true
			rewards[#rewards + 1] = { icon = item.icon, quality = item.quality, item = item.link, name = item.name, words = ns.QuestName(one.node.quest),
				run = function() view.choose(one.node) end }
		end
	end
	local caption = L.PLACE_REWARDS
	if not rewards[1] and entry.dungeon.reward then
		local name, ready = U.ItemLabel(entry.dungeon.reward, view.redraw)
		caption = L.JOURNEY_REWARD
		rewards[1] = { icon = U.ItemIcon(entry.dungeon.reward), item = entry.dungeon.reward, name = name, pending = not ready }
	end
	view.story:Banner({ art = Art(entry), far = Far(entry), name = entry.dungeon.raid and entry.dungeon.name .. "  " .. Skin.Colorize(L.RAID, "muted") or entry.dungeon.name,
		story = table.concat(lines, "\n"), caption = rewards[1] and caption or nil, rewards = rewards, buttons = buttons[1] and buttons or nil, note = note, noteRole = noteRole })
end

-- The one quest to do now, its button first.
local function DrawNow(view)
	local buttons, node = {}, view.current
	local spec
	if node then
		local quest = node.quest
		local words, who, info, tip = ns.MainAction(quest, node.status, ns.Asks(quest))
		if words then buttons[1] = { words, function() ns.Follow(who, info) end, tip } end
		local zone = who and who.zone and ns.AreaName(who.zone)
		spec = { caption = node.status == "available" and L.JOURNEY_NEXT or ns.Ready(quest) and L.CHIP_READY or L.JOURNEY_ACTIVE, name = ns.QuestName(quest),
			where = who and who.name and (zone and who.name .. ", " .. zone or who.name) or nil, bright = true,
			sign = function(texture) ns.SetSign(texture, quest, node.status) end, run = function() view.choose(node) end, tip = Tip(node) }
	else
		-- (nothing to do yet: the level to come back at, else what the first one waits for; all behind you: said)
		local soonest, waiting
		for _, other in ipairs(view.tree) do
			if other.status == "level" and (not soonest or other.quest.requiredLevel < soonest.quest.requiredLevel) then soonest = other end
			if not waiting and (other.status == "locked" or other.status == "shut") then waiting = other end
		end
		local next = soonest or waiting
		if next then
			local holds = not soonest and ns.Missing(next.quest) or {}
			spec = { caption = L.JOURNEY_NEXT, name = soonest and L.JOURNEY_BACK_AT:format(next.quest.requiredLevel) or ns.QuestName(next.quest),
				where = soonest and L.JOURNEY_WAITS:format(ns.QuestName(next.quest)) or holds[1] and L.STILL_NEEDS:format(table.concat(holds, next.quest.any and " / " or ", ")) or nil,
				sign = Skin.GlyphSign("dot", "muted"), run = function() view.choose(next) end, tip = Tip(next) }
		else
			spec = { caption = L.GROUP_DONE, name = L.ALL_BEHIND, sign = Skin.GlyphSign("check", "good") }
		end
	end
	spec.buttons = buttons
	view.story:Now(spec)
end

local function DrawQuest(view, node, number)
	local quest, status = node.quest, node.status
	local better = not Behind(status) and ns.BestReward(quest) ~= nil
	local name = ns.QuestName(quest) .. ns.ForeverMark(quest.id, 13)
	if better then name = name .. "  " .. UPGRADE end
	-- (a search: from every tab, so where it is, too)
	if node.place then name = name .. "  " .. Skin.Colorize(node.place, "muted") end
	local chip, tone = ns.StatusChip(quest, status)
	local level = LevelWords(quest)
	local state = chip and Skin.Colorize(chip, tone == "green" and "good" or tone == "red" and "bad" or tone == "gold" and "gold" or "text") or nil
	if level then state = state and state .. " · " .. level or level end
	local waits = status == "locked" or status == "level" or status == "shut"
	local current = node == view.current
	local row = view.story:Step({ name = name, state = state, stateRole = "muted", chosen = node == view.chosen, padRight = true,
		role = not (current or waits or Behind(status)) and (node.dungeon and "text" or "soft") or nil,
		number = number, sign = not (waits and number) and function(texture) ns.SetSign(texture, quest, status) end or nil,
		kind = current and "now" or Doable(status) and "open" or (status == "done" or status == "passed") and "done" or "far",
		run = function(self, mouse) view.choose(node, mouse, self) end, tip = Tip(node, better) })
	row.entry, row.padRightWord = node, "MORE"
	view.rows[quest.id] = row
end

-- A line that hides others: opened, or closed again, by a click.
local function DrawFold(view, key, spec)
	local open = view.opened[key]
	spec.state = open and L.JOURNEY_HIDE or L.JOURNEY_SHOW
	spec.run = function()
		view.opened[key] = not open or nil
		view.redraw()
	end
	view.story:Step(spec).entry = nil
end

-- What waits at the end of a chain: what its last quest gives, the best for you of a choice.
local function DrawTreasure(view, chain)
	local last
	for _, node in ipairs(chain.nodes) do
		if node.status ~= "closed" and (not last or node.depth >= last.depth) and ns.RewardIds(node.quest)[1] then last = node end
	end
	if not last or Behind(last.status) then return end
	local rewards, best = ns.Rewards(last.quest), ns.BestReward(last.quest)
	local item = best and best.item or rewards.choice[1] or rewards.given[1]
	-- (one of several, none better for you: how many there are to choose from)
	local several = not best and #rewards.choice > 1
	local name, ready = U.ItemLabel(item.id, view.redraw)
	local row = view.story:Step({ name = several and L.PICK_ONE:format(name, #rewards.choice) or best and name .. "  " .. UPGRADE or name, state = L.JOURNEY_REWARD,
		kind = "open", role = "label", face = function(texture) texture:SetTexture(U.ItemIcon(item.id)) end, link = item.link or ready and "item:" .. item.id or nil,
		run = function(self, mouse) view.choose(last, mouse, self) end })
	row.entry = nil
end

local function DrawChain(view, chain)
	local alone = #chain.nodes == 1
	if alone then return DrawQuest(view, chain.nodes[1]) end
	local number, done = {}, 0
	for index, node in ipairs(chain.nodes) do
		number[node] = index
		if Behind(node.status) then done = done + 1 end
	end
	view.story:Road()
	view.story:Stage(("%s  %s"):format(ns.QuestName(chain.nodes[#chain.nodes].quest), Skin.Colorize(L.JOURNEY_COUNT:format(done, #chain.nodes), "muted")), chain.rank == "now" and "gold" or "kicker")
	if not view.whole then
		for _, node in ipairs(chain.kept) do DrawQuest(view, node, number[node]) end
		return
	end
	-- What is behind you, in one line (the done ones hidden), then as far as the last one you can do, or the first that waits.
	local kept = {}
	for _, node in ipairs(chain.kept) do kept[node] = true end
	local past, ahead = chain.root .. ":past", chain.root .. ":ahead"
	local behind, reach = 0, 0
	for index, node in ipairs(chain.nodes) do
		if not kept[node] then behind = behind + 1 end
		if Doable(node.status) or node == view.chosen then reach = index end
	end
	if reach == 0 then
		for index, node in ipairs(chain.nodes) do
			if reach == 0 and not Behind(node.status) then reach = index end
		end
		if reach == 0 then reach = #chain.nodes end
	end
	if behind > 0 then DrawFold(view, past, { name = U.Plural(behind, L.JOURNEY_PASSED_ONE, L.JOURNEY_PASSED), sign = Skin.GlyphSign("check", "good"), kind = "done" }) end
	local left = 0
	for index = reach + 1, #chain.nodes do if kept[chain.nodes[index]] then left = left + 1 end end
	local folds = left >= FOLD_LEAST
	for index, node in ipairs(chain.nodes) do
		if index == reach + 1 and folds then DrawFold(view, ahead, { name = L.STEPS_AHEAD:format(left), number = "+", kind = "far" }) end
		if (kept[node] or view.opened[past]) and (index <= reach or not folds or view.opened[ahead]) then DrawQuest(view, node, number[node]) end
	end
	DrawTreasure(view, chain)
end

-- The secret and the books of an area, side by side (nothing when it has none).
local function DrawFinds(view, area, title)
	local secret = ns.Tales.In(area, view.secrets)[1]
	local books, columns = ns.Library.On(ns.MapOf(area)), {}
	if secret then columns[1] = ns.Tales.Column(secret, function(one) view.open("secrets", one.place.id) end) end
	if books[1] then columns[#columns + 1] = ns.Tales.BooksColumn(books, function() view.open("books") end) end
	if not columns[1] then return end
	if title then
		view.story:Head(title, 18)
		view.story:Gap(-10)
	end
	view.story:Columns(columns, 300)
end

-- What waits behind a door still closed: its bosses, the pieces better for you.
local function DrawBehind(view, info)
	if info.bosses == 0 then return end
	local better = view.doors.Better(info.map)
	view.story:Head(L.BEHIND_DOOR, 18)
	view.story:Line({ icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", name = U.Plural(info.bosses, L.BEHIND_BOSSES_ONE, L.BEHIND_BOSSES), where = better > 0 and U.Plural(better, L.PLACE_BETTER_ONE, L.PLACE_BETTER) or nil,
		whereRole = "good", button = { L.BEHIND_SEE, view.bosses, L.BEHIND_SEE_DESC }, run = view.bosses })
end

local function DrawQuests(view, own)
	-- (a place of no quest for you: nothing to filter)
	if not view.tree[1] then return end
	if own then view.story:Head(L.QUESTS, 18) else view.story:Gap(14) end
	view.story:Place(view.filter)
	for _, section in ipairs(view.sections) do
		view.story:Head(L[HEADS[section.key]], 14)
		-- (the ones that stand alone share a road)
		if #section.chains[1].nodes == 1 then view.story:Road() end
		for _, chain in ipairs(section.chains) do DrawChain(view, chain) end
	end
	if not view.shown[1] then view.story:Words(view.empty, "GameTooltipText", "soft", 16) end
end

-- A dungeon or a raid told with its doors: the next step is the door's while it is closed, else the quests'.
local function DrawDungeon(view, info)
	local story, road = view.story, info.road
	local open = not road or road.rank == "done"
	local now = not open and view.doors.Now(road, view.roads) or nil
	if view.current and not (info.gated and now and now.bright) then DrawNow(view)
	elseif now then story:Now(now)
	elseif view.tree[1] then DrawNow(view) end
	if not open then
		story:Head(info.gated and L.ROAD_DOOR or L.ROAD_KEYS, 18)
		view.doors.DrawRoads(story, road, view.roads)
	end
	if info.gated then DrawBehind(view, info) end
	DrawQuests(view, true)
	if road and open then
		story:Head(L.ROAD_KEYS, 18)
		view.doors.DrawRoads(story, road, view.roads)
	end
end

-- (view, more of it: page ("quests" or "bosses", a dungeon's), views (their buttons, a frame), filter (the quests' filter, a frame), doors
-- (ns.Doors()), roads (its view: { sheet, boss, redraw }), secrets (Tales.Secrets), open(kind, id), bosses() (that page shown), back)
function Page.Draw(view)
	local story = view.story
	view.rows = {}
	story:Begin()
	if view.entry then
		local info = view.entry.info
		view.current = Page.Current(view.tree)
		if view.back then
			story:Buttons({ { L.BACK_TALES, view.back, nil, quiet = true } }, 0)
			story:Gap(8)
		end
		DrawBanner(view)
		if info then story:Place(view.views, 8) end
		if info and view.page == "bosses" then
			view.doors.DrawBosses(story, info.map, view.loot)
			story:End()
			return view.rows
		end
		if info then DrawDungeon(view, info) else DrawNow(view) end
		if view.kind == "zones" then DrawFinds(view, view.entry.dungeon.id) end
		if not info then DrawQuests(view, view.kind == "zones") end
		if view.kind == "dungeons" then
			local zone = view.entrance and view.entrance.area or view.entry.dungeon.zone
			if zone then DrawFinds(view, zone, L.PLACE_AROUND) end
		end
	else
		story:Words(view.title, "GameFontNormalLarge", "gold")
		if view.shown[1] then story:Road() end
		for _, node in ipairs(view.shown) do DrawQuest(view, node) end
	end
	if not view.entry and not view.shown[1] then story:Words(view.empty, "GameTooltipText", "soft", 16) end
	story:End()
	return view.rows
end
