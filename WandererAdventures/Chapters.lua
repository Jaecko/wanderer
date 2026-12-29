local _, ns = ...

-- What this module writes in the book of adventures (the window itself: WandererQuests/Window.lua): what is known of a dungeon or a
-- raid (its levels, its closed doors, your run under way, its groups), the roads to its keys and its door, its bosses as a road with
-- what each leaves, the run book's page. Drawn on the page it is handed (the core's Skin.Story); the book says when.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local L = ns.L
local Roads, Loot, Access = ns.Roads, ns.Loot, ns.Access

local Book = {}
ns.Chapters = Book
_G.WandererAdventures.Book = Book
Book.Carnet = ns.Carnet

local FINISH = "Interface\\Icons\\INV_Misc_Key_13" -- (the end of a road that gives no item: the door opened)
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local passedOpen = {} -- map -> the quests behind you unfolded
local picked = {} -- map -> the boss chosen
local Glyph = Skin.GlyphSign

local function Addon(name) return U.Sister(name) end

function Book.On() return ns.ready and ns.On() and true or false end
function Book.FinderOn() return ns.FinderOn() end

-- The places ----------------------------------------------------------------------------------------------------------

local mapOf -- area -> its instance
function Book.Map(area)
	if not mapOf then
		mapOf = {}
		for map, place in pairs(ns.BOSSES) do if place.area then mapOf[place.area] = map end end
	end
	return area and mapOf[area] or nil
end

-- Every place whose bosses are known, by its area (a list).
function Book.Areas()
	Book.Map(0)
	local list = {}
	for area in pairs(mapOf) do list[#list + 1] = area end
	table.sort(list)
	return list
end

-- (the wings of one place are several lines of the game's list: read together)
local function Activities(map)
	local found = {}
	for _, key in ipairs({ "dungeons", "raids" }) do
		for _, activity in ipairs(ns.Activities(ns.CATEGORIES[key])) do
			if activity.map == map then found[#found + 1] = { activity = activity, key = key } end
		end
	end
	return found
end

-- What is known of a place: { map, low, high, size, raid, road (Roads.Place), gated (its door is closed to you still), run (your run
-- under way), bosses (how many), searched (the game lists groups for it) }; nil: nothing.
function Book.Place(area)
	local map = Book.Map(area)
	if not map then return nil end
	local access, info = ns.ACCESS[map], { map = map, bosses = #ns.BOSSES[map] }
	for _, one in ipairs(Activities(map)) do
		local activity = one.activity
		info.searched, info.raid = true, one.key == "raids"
		if activity.low > 0 then info.low = math.min(info.low or activity.low, activity.low) end
		if activity.high > 0 then info.high = math.max(info.high or activity.high, activity.high) end
		if activity.size > 0 then info.size = activity.size end
	end
	info.low = info.low or access and access.level or nil
	info.road = Roads.Place(map)
	info.gated = info.road ~= nil and (access.quest or access.item) ~= nil and info.road.rank ~= "done"
	info.run = Access.Run({ map = map })
	info.runWords = info.run and Access.RunWords(info.run) or nil
	return info
end

-- The groups of the last search for a place, and those with a free place for your role; nil: not searched.
function Book.Groups(map)
	if not ns.FinderOn() then return nil end
	local count, need, seen
	for _, one in ipairs(Activities(map)) do
		local snapshot = ns.Snapshot(ns.CATEGORIES[one.key])
		if ns.Age(snapshot, one.activity.id) then
			count, need, seen = count or 0, need or 0, seen or {}
			local role = ns.Role()
			for _, group in ipairs(snapshot.byActivity[one.activity.id] and snapshot.byActivity[one.activity.id].groups or {}) do
				if not seen[group.id] then
					seen[group.id], count = true, count + 1
					if group.free and (group.free[role] or 0) > 0 then need = need + 1 end
				end
			end
		end
	end
	return count, need
end

-- The search window on a place (without one: as it was).
function Book.Search(map)
	local one = map and Activities(map)[1]
	if one then return ns.OpenPlace(one.key, one.activity.id, "groups") end
	ns.Open()
end

-- The pieces of a place that are better for you: how many.
function Book.Better(map)
	local count, seen = 0, {}
	for _, boss in ipairs(Loot.Bosses(map)) do
		for _, one in ipairs((Loot.Items(boss))) do
			if one.judged.better and not seen[one.item.id] then
				seen[one.item.id] = true
				count = count + 1
			end
		end
	end
	return count
end

-- The map of the road you follow on the screen (nil: none).
function Book.Road() return ns.DB().road end

-- A place's road in a few words, and their role.
Book.RoadWord = Roads.Word
Book.Area = Loot.Area

-- What changed here (a group found, an item judged, a boss down): told to the book.
local heard
function Book.Hear(fn) heard = fn end
function Book.Changed() if heard then heard() end end

-- The roads -------------------------------------------------------------------------------------------------------------

-- Every key and door of yours, the nearest first: { area, name, pending, icon, item, where, state, stateRole, role, share, done, followed }.
function Book.Accesses()
	local list = {}
	for _, group in ipairs(Roads.All()) do
		for _, entry in ipairs(group.places) do
			for _, way in ipairs(entry.ways) do
				local name, ready = entry.name, entry.known
				if way.item then name, ready = U.ItemLabel(way.item, ns.Changed) end
				local done = way.rank == "done"
				local followed = entry.map == ns.DB().road and not done
				local words, role = Roads.WayWord(way)
				list[#list + 1] = { area = Loot.Area(entry.map), map = entry.map, name = name, pending = not ready, icon = way.item and U.ItemIcon(way.item) or FINISH, item = way.item,
					where = way.item and entry.name or L.ACCESS_QUEST, state = followed and L.ACCESS_ON_SCREEN or words, stateRole = followed and "gold" or role,
					role = done and "good" or way.rank == "now" and "gold" or "muted", share = done and 1 or Roads.Share(way) or 0, done = done, followed = followed,
					index = #list + 1, rank = way.rank }
			end
		end
	end
	local order = { now = 1, soon = 2, later = 3, unknown = 4, done = 5 }
	table.sort(list, function(a, b)
		if a.followed ~= b.followed then return a.followed end
		if a.rank ~= b.rank then return order[a.rank] < order[b.rank] end
		return a.index < b.index
	end)
	return list
end

-- The card of the one thing to do now on a place's road; nil: nothing of it to tell. view: { sheet(id) (a quest's sheet), boss(map,
-- boss) (a boss of a place shown) }.
function Book.Now(road, view)
	local way = road.way
	if way.lost then return { caption = L.JOURNEY_NEXT, name = U.ItemLabel(way.item, ns.Changed), where = L.ACCESS_LOST, sign = Glyph("dot", "warn"), bright = true } end -- (bright: before the dungeon's quests)
	if way.rank == "done" then return nil end
	local current = way.current
	if current then
		local words, run, tip, who, where = Roads.Quests().StepAction(current.id)
		return { caption = current.state == "active" and L.JOURNEY_ACTIVE or L.JOURNEY_NEXT, name = current.name, where = who and (where and who .. ", " .. where or who) or nil, bright = true,
			sign = current.Sign, buttons = { words and { words, run, tip } or nil }, run = function() view.sheet(current.id) end, tip = { current.name, L.ACCESS_CLICK_QUEST } }
	end
	if way.boss then
		local name = ns.BOSS_NAMES and ns.BOSS_NAMES[way.boss]
		if not name then return nil end
		local near = way.rank == "now"
		local where = Roads.Name(way.at)
		if not near then where = where .. "\n" .. L.JOURNEY_BACK_AT:format(way.start) end
		local function Open() view.boss(way.at, way.boss) end
		return { caption = L.ACCESS_ROW_BOSS, name = name, where = where, bright = near, sign = Glyph("star", near and "gold" or "muted"),
			buttons = { { L.NEXT_BOSS, Open, L.NEXT_BOSS_DESC, quiet = not near } }, run = Open, tip = { name, L.ACCESS_CLICK_BOSS } }
	end
	local first = way.stages and way.stages[1]
	local step = first and first.steps[1]
	if not step then return nil end
	return { caption = L.JOURNEY_NEXT, name = first.open and step.name or L.JOURNEY_BACK_AT:format(first.level), where = first.open and L.JOURNEY_LATER or L.JOURNEY_WAITS:format(step.name),
		sign = Glyph("dot", "muted"), run = function() view.sheet(step.id) end, tip = { step.name, L.ACCESS_CLICK_QUEST } }
end

local function DrawSteps(story, entry, way, view)
	local number = {}
	for index, step in ipairs(way.steps) do number[step.id] = index end
	local function Level(step) return step.level > 0 and L.JOURNEY_LEVEL:format(step.level) or nil end
	local function Tip(step) return Level(step) and { step.name, Level(step), L.ACCESS_CLICK_QUEST } or { step.name, L.ACCESS_CLICK_QUEST } end
	story:Road()
	-- What is behind you: one line, opened by a click.
	local behind, open = #way.behind, passedOpen[entry.map]
	if behind > 0 and #way.stages > 0 then
		story:Fold(U.Plural(behind, L.JOURNEY_PASSED_ONE, L.JOURNEY_PASSED), open and L.JOURNEY_HIDE or L.JOURNEY_SHOW, function()
			passedOpen[entry.map] = not open or nil
			view.redraw()
		end)
	end
	if open or #way.stages == 0 then
		for _, step in ipairs(way.behind) do
			story:Step({ name = step.name, sign = Glyph("check", "good"), kind = "done", run = function() view.sheet(step.id) end, tip = Tip(step) })
		end
	end
	for _, stage in ipairs(way.stages) do
		local left = stage.level - ns.Level()
		story:Stage(stage.open and L.JOURNEY_NOW or left == 1 and L.JOURNEY_STAGE_NEXT:format(stage.level) or L.JOURNEY_STAGE:format(stage.level, left),
			stage.open and "good" or "kicker")
		local index = 1
		while index <= #stage.steps do
			local step, last = stage.steps[index], index
			local now = step == way.current
			-- (quests of one name in a row, one long quest for the player: one seal)
			while not now and stage.steps[last + 1] and stage.steps[last + 1].name == step.name and stage.steps[last + 1] ~= way.current do last = last + 1 end
			local count, words = last - index + 1, Level(step)
			if count > 1 then words = L.ACCESS_RUN:format(count) .. (words and " · " .. words or "") end
			if now then words = (step.state == "active" and L.JOURNEY_ACTIVE or L.JOURNEY_TAKE) .. (words and " · " .. words or "") end
			story:Step({ name = step.name, number = count > 1 and number[step.id] .. "+" or number[step.id], sign = now and step.Sign or nil,
				kind = now and "now" or stage.open and "open" or "far",
				state = words, run = function() view.sheet(step.id) end, tip = Tip(step) })
			index = last + 1
		end
	end
end

-- A place's roads: each key or door, how far you are, its steps; and the button that keeps the next one on the screen.
function Book.DrawRoads(story, road, view)
	local offered = false
	for index, way in ipairs(road.ways) do
		local done = way.rank == "done"
		local name, ready = L.ACCESS_REWARD_DOOR, true
		if way.item then name, ready = U.ItemLabel(way.item, ns.Changed) end
		local lines = {}
		if way.item and rawget(ns.LOCALES.enUS, "KEY_" .. way.item) then lines[1] = L["KEY_" .. way.item] elseif way.quest then lines[1] = done and L.ACCESS_QUEST_DONE or L.ACCESS_QUEST_DESC end
		if not done and way.boss then
			local boss = ns.BOSS_NAMES and ns.BOSS_NAMES[way.boss]
			if boss then lines[#lines + 1] = L.ACCESS_BY_BOSS:format(boss .. ", " .. Roads.Name(way.at)) end
		end
		if not done and way.pick then lines[#lines + 1] = L.ACCESS_PICK:format(way.pick) end
		local button
		if not done and not offered then
			offered = true
			local followed = ns.DB().road == road.map
			button = { followed and L.ACCESS_UNFOLLOW or L.ACCESS_FOLLOW, function()
				Roads.Follow(road.map)
				view.redraw()
			end, L.ACCESS_FOLLOW_DESC }
		end
		local words, role = Roads.WayWord(way)
		if index > 1 then story:Gap(10) end
		story:Line({ icon = way.item and U.ItemIcon(way.item) or FINISH, item = way.item, name = name, pending = not ready, nameRole = "gold", where = table.concat(lines, "\n"), state = words, stateRole = role,
			share = done and 1 or Roads.Share(way), button = button, rule = index > 1, run = not done and way.boss and function() view.boss(way.at, way.boss) end or nil })
		if way.steps and not done then DrawSteps(story, road, way, view) end
	end
end

-- The bosses ------------------------------------------------------------------------------------------------------------------

-- Two facts on one line, either of them possibly missing.
local function Both(one, other)
	if not (one and one ~= "") then return other or "" end
	return other and other ~= "" and one .. " · " .. other or one
end

-- Where an item goes and what it is made of: "Shoulder · Plate".
local function KindWords(id)
	local _, _, kind, slot = U.ItemInstant(id)
	local where = U.Clean(slot)
	local slotWord = type(where) == "string" and where ~= "" and U.Clean(rawget(_G, where)) or nil
	return Both(slotWord, U.Clean(kind))
end

local function Chance(item)
	return item.chance and L.CHANCE:format(item.chance < 1 and "< 1" or tostring(item.chance)) or nil
end

-- How much better, or that the place is empty or the item of use.
local function Better(judged)
	if judged.state == "better" then return L.BETTER_BY:format(math.max(1, math.floor((judged.percent or 0) + 0.5))) end
	return L.BETTER_NEW
end

local function OnlyBetter() return ns.DB().onlyBetter and true or false end

function Book.PickBoss(map, boss) picked[map] = boss end

-- (its picture as the game draws it; none yet: a skull, the picture asked for)
local function Face(boss)
	return function(texture)
		local draw = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
		if boss.face and draw and pcall(draw, texture, boss.face) then return end
		texture:SetTexture(SKULL)
		Loot.WantFace(boss)
	end
end

-- The place's bosses from left to right, the one chosen large on the place's picture, what it leaves. view: { window, redraw(), name
-- (the place's), Go() (the way to it, nil: none) }.
function Book.DrawBosses(story, map, view)
	local bosses, run, plan = Loot.Bosses(map), Access.Run({ map = map }), W.GearPlan()
	local down, beaten, chosen, first = {}, 0, nil, nil
	for _, one in ipairs(run and run.run.bosses or {}) do down[U.PlainName(one.name) or ""] = one.down end
	for _, boss in ipairs(bosses) do
		boss.judged, boss.better, boss.fetching = Loot.Items(boss)
		if boss.kills > 0 then beaten = beaten + 1 end
		if boss.id == picked[map] then chosen = boss end
		if not first and boss.better > 0 then first = boss end
	end
	chosen = chosen or first or bosses[1]
	if not chosen then return end
	story:Head(L.BOSSES_BEATEN:format(beaten, #bosses), 12)
	local steps = {}
	for index, boss in ipairs(bosses) do
		-- (a run under way: those down this time; else those you have ever beaten)
		local done
		if run then done = down[U.PlainName(boss.name) or ""] else done = boss.kills > 0 end
		local better = boss.better > 0 and U.Plural(boss.better, L.BOSS_BETTER_ONE, L.BOSS_BETTER) or nil
		steps[index] = { name = boss.name, state = better or done and L.BOSS_BEATEN or nil, stateRole = better and "good" or "muted", face = Face(boss), sign = done and Glyph("check", "good") or nil,
			kind = done and "done" or "open", chosen = boss == chosen, tip = { boss.name, L.BOSS_RANK:format(index, #bosses) }, run = function()
				picked[map] = boss.id
				view.redraw()
			end }
	end
	story:Path({ key = "bosses" .. map, steps = steps, at = chosen.index, redraw = view.redraw })
	story:Gap(6)
	-- The one chosen.
	local best = chosen.judged[1] and chosen.judged[1].judged.better and chosen.judged[1].judged or nil
	local buttons = {}
	if best and plan then
		local inside = plan.has(best.id)
		buttons[1] = { inside and L.PLAN_REMOVE or L.PLAN_ADD, function() plan.set(best.id, not inside, { from = view.name, note = chosen.name }) end, inside and L.PLAN_REMOVE_DESC or L.PLAN_ADD_DESC, quiet = inside }
	end
	local bestiary, maps = Addon("WandererBestiary"), Addon("WandererMaps")
	if chosen.npc and bestiary and bestiary.Known and bestiary.Known(chosen.npc) then
		buttons[#buttons + 1] = { L.SHEET, function()
			if bestiary.Shown and bestiary.Shown(view.window) == chosen.npc then return bestiary.Hide(view.window) end
			bestiary.Show(chosen.npc, view.window)
		end, L.SHEET_DESC, quiet = true }
	end
	if maps and maps.HasPlan and maps.HasPlan(map) then
		buttons[#buttons + 1] = { L.PLAN, function() if not maps.ShowPlan(map) then Skin.Play("refuse") end end, L.PLAN_DESC, quiet = true }
	end
	if view.Go then buttons[#buttons + 1] = { L.GO_THERE, view.Go, L.DOOR_GO_DESC, quiet = true } end
	local rank = L.BOSS_RANK:format(chosen.index, #bosses)
	if chosen.kills > 0 then rank = rank .. " · " .. U.Plural(chosen.kills, L.BOSS_KILLS_ONE, L.BOSS_KILLS) end
	story:Banner({ over = rank, name = chosen.name, art = { map = map, category = ns.CATEGORIES.dungeons }, buttons = buttons,
		story = best and Skin.Colorize(L.BOSS_BEST:format(best.name or "?", Better(best)), "good") or nil,
		figure = (chosen.face or chosen.npc) and { display = chosen.face, npc = chosen.npc, tip = chosen.name } or nil })
	-- What it leaves.
	story:Head(L.BOSS_LEAVES, 16)
	if chosen.better > 0 or OnlyBetter() then
		story:Check(L.ONLY_BETTER, OnlyBetter, function(on)
			ns.DB().onlyBetter = on or nil
			view.redraw()
		end, L.ONLY_BETTER_DESC)
	end
	local shown = 0
	for _, one in ipairs(chosen.judged) do
		local judged, item = one.judged, one.item
		if judged.better or not OnlyBetter() then
			shown = shown + 1
			local inside = plan and plan.has(judged.id)
			local where = KindWords(judged.id)
			if item.found then where = Both(where, L.SEEN_TIMES:format(item.found)) end
			if inside then where = Both(Skin.Colorize(L.PLAN_IN, "gold"), where) end
			local state = judged.better and Skin.Colorize(Better(judged), "good") or nil
			local chance = Chance(item)
			if chance then state = state and state .. "    " .. chance or chance end
			story:Line({ icon = judged.icon, quality = judged.quality, item = judged.link, name = judged.name, nameRole = "quality", where = where, state = state, stateRole = "text", rule = shown > 1,
				run = function()
					if U.ItemClick(judged.link) or not plan then return end
					plan.set(judged.id, not inside, { from = view.name, note = chosen.name })
				end, itemHint = plan and (inside and L.PLAN_CLICK_OUT or L.PLAN_CLICK) or nil })
		end
	end
	-- (on its way, none known, none better: said)
	if chosen.fetching > 0 then story:Words(L.LOADING_LOOT, "GameTooltipText", "soft", 12, true)
	elseif shown == 0 then story:Words(#chosen.items == 0 and L.LOOT_UNKNOWN or L.LOOT_NONE_BETTER, "GameTooltipText", "soft", 12) end
end

-- The sheets of the bestiary opened from the book, put away with it.
function Book.HideSheets(window)
	local bestiary = Addon("WandererBestiary")
	if bestiary and bestiary.Hide then bestiary.Hide(window) end
end

-- The book opened from here: a tab ("trip", "zones", "dungeons", "tales", "carnet"), a dungeon's area, what is looked at there
-- ("quests", "bosses"). False without the quests' part (or turned off): there is no book then.
function ns.OpenBook(page, area, view)
	local quests = Addon("WandererQuests")
	if not (quests and quests.OpenPage) or quests.IsOn and not quests.IsOn() then return false end
	quests.OpenPage(page, area, view)
	return true
end
_G.WandererAdventures.OpenBook = function(page, area, view) if not ns.OpenBook(page, area, view) then ns.Open() end end
