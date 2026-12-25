local _, ns = ...
local L = ns.L

-- The trainers' window, Wanderer's in place of the game's (an option, on): every trainer (class, weapons,
-- professions, pets, riding) in the same window. On the left, what the trainer teaches in sections (to learn now,
-- outside what you play, set aside, later, learned), a row's button under the mouse; on the right, for a class
-- trainer, what you play (the same choice as the spellbook's page), then one big button that learns what counts,
-- the cheapest first while your gold lasts, what it costs and what is left after, everything else in a smaller
-- button, the next level's sum. The game's own window stays one click away.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
-- (the game's modified clicks on a link: Shift links it in the chat, Ctrl tries an item on; the page's, Page.lua)
local ItemClick = ns.ItemClick

local WIDTH, HEIGHT = 900, 600
local GAME_RULE = 30 -- (the game look: the rule right under the line of the cog)
local LIST = 520 -- the list's width at first
local RIGHT_LEAST, RIGHT_MOST, RIGHT_SHARE = 280, 440, 0.353 -- the right column: a share of the width, between two bounds
local GAP = 30
local SEARCH_ROOM = 34 -- the field to look for a spell, over the list
local WAY = 30

local window, list, view = nil, nil, {}
local atTrainer, switching = false, false
local swap -- the game's window and ours (the kit's swap, made at the start)
local rows, services = {}, {}
local query = "" -- what is looked for (folded), "" for nothing
local learned -- what the last purchase brought: { keys (name|rank of each asked), before (your gold), heard (spells learned) }
local learnedHere = false -- something learned at this trainer (ours or the game's window)
local waiting -- until when the buttons stay off after a purchase (the trainer's answer ends it)
local filters -- the game's filters, put back when the trainer is left

local Settings = ns.Settings
local function Replaces() local settings = Settings() return settings ~= nil and settings.trainer ~= false end
local Money = U.Money

-- At a pet trainer (a hunter's pet skills) the prices are training points, never gold (the game's window shows them
-- apart and counts them against the pet's points left).
local function PointsLeft()
	if not (_G.C_PetInfo and _G.C_PetInfo.GetPetTrainingPoints) then return 0 end
	local total, used = U.Safe(_G.C_PetInfo.GetPetTrainingPoints)
	return math.max(0, (tonumber(U.Clean(total)) or 0) - (tonumber(U.Clean(used)) or 0))
end
local function Points(points) return (_G.TRAINING_POINTS_ABBREV or "%s TP"):format(tostring(points)) end

-- The trainer's services -------------------------------------------------------------------------------------

-- (a trainer's service read as Wanderer reads it: name, rank, state, header open)
local ServiceInfo = U.TrainerService

-- Every service shown (all filters on, every header open): the game's choices kept, put back after.
-- (called on arrival and when Wanderer's window comes back, never while drawing: each change makes the game send
-- TRAINER_UPDATE, which draws)
local FILTERS = { "available", "unavailable", "used" }
local function On(value) return value == true or value == 1 end
local unclosed -- header names to close again at the next visit
local function CloseHeaders(names)
	local left = false
	for index = (U.Clean(U.Safe(GetNumTrainerServices)) or 0), 1, -1 do
		local name, _, state, open = ServiceInfo(index)
		if state == "header" and open and names[name or ""] then
			U.Safe(CollapseTrainerSkillLine, index)
			left = true
		end
	end
	return left
end

local function ShowEverything()
	if filters or not GetTrainerServiceTypeFilter then return end
	filters = {}
	for _, kind in ipairs(FILTERS) do
		local on = On(U.Safe(GetTrainerServiceTypeFilter, kind))
		filters[kind] = on and 1 or 0
		if not on then U.Safe(SetTrainerServiceTypeFilter, kind, 1) end
	end
	filters.closed = unclosed or {}
	unclosed = nil
	for index = 1, (U.Clean(U.Safe(GetNumTrainerServices)) or 0) do
		local name, _, state, open = ServiceInfo(index)
		if state == "header" and not open then filters.closed[name or ""] = true end
	end
	if next(filters.closed) then U.Safe(ExpandTrainerSkillLine, 0) end
end

local function PutFiltersBack()
	if not filters then return end
	for _, kind in ipairs(FILTERS) do
		if filters[kind] == 0 then U.Safe(SetTrainerServiceTypeFilter, kind, 0) end
	end
	-- (the trainer already gone: nothing listed, closed at the next visit)
	if next(filters.closed) and (U.Clean(U.Safe(GetNumTrainerServices)) or 0) == 0 then
		unclosed = filters.closed
	else
		CloseHeaders(filters.closed)
	end
	filters = nil
end

-- The spells of the class known by the Training module, by name and rank (to know what counts).
local model
local function Entries()
	local byName, ranks = {}, {}
	model = ns.class and ns.Build() or nil
	if not model then return byName, false end
	local function Note(entry)
		if entry.kind == "spell" and entry.name then
			if entry.sub then byName[entry.name .. "|" .. entry.sub] = entry end
			-- (by its rank's number too: the game may not give a rank's words before it is known; a number two
			-- ranks share, a rank missing from the data, tells nothing)
			local number = ns.RankNumber(entry.id)
			local key = number and entry.name .. "#" .. number
			if key then byName[key] = byName[key] == nil and entry or false end
			ranks[entry.name] = (ranks[entry.name] or 0) + 1
			byName[entry.name .. "#count"] = ranks[entry.name]
			local loose = byName[entry.name .. "|"]
			if entry.status ~= "known" and (not loose or entry.level < loose.level) then
				byName[entry.name .. "|"] = entry
			end
		end
	end
	for _, entry in ipairs(model.entries) do Note(entry) end
	for _, entry in ipairs(model.unsure) do Note(entry) end
	return byName, true
end

-- { index, name, sub, icon, cost, state ("available", "unavailable", "used"), level, skill, skillName, earlier
-- (an earlier rank not known), entry }
local function Read()
	wipe(services)
	local prices = {}
	local byName = Entries()
	local mine = false
	local level = U.Clean(U.Safe(UnitLevel, "player")) or 1
	local pet = U.IsPetTrainer()
	for index = 1, (U.Clean(U.Safe(GetNumTrainerServices)) or 0) do
		local name, sub, state = ServiceInfo(index)
		if name and state and state ~= "header" then
			local service = {
				index = index, name = name, sub = sub ~= "" and sub or nil, state = state,
				icon = U.Clean(U.Safe(GetTrainerServiceIcon, index)),
				level = U.Clean(U.Safe(GetTrainerServiceLevelReq, index)) or 0,
			}
			local cost, profession = U.Safe(GetTrainerServiceCost, index)
			cost = tonumber(U.Clean(cost)) or 0
			-- (a pet's skill: training points, no gold; a new profession: asked first, as the game does)
			if pet then service.points, cost = cost, 0 end
			service.cost, service.profession = cost, U.Clean(profession) == true or nil
			local skillName, skillRank, hasSkill = U.Safe(GetTrainerServiceSkillReq, index)
			if U.Clean(skillName) and not U.Clean(hasSkill) then
				service.skill, service.skillName = U.Clean(skillRank), U.Clean(skillName)
			end
			-- (an earlier rank or another spell asked first, and not known: the game's own list of them)
			for need = 1, (U.Clean(U.Safe(_G.GetTrainerServiceNumAbilityReq, index)) or 0) do
				local _, met = U.Safe(_G.GetTrainerServiceAbilityReq, index, need)
				if not U.Clean(met) then service.earlier = true end
			end
			-- (the skill it asks, reached or not: a profession's list goes in that order)
			service.rank = U.Clean(skillName) and tonumber(U.Clean(skillRank)) or nil
			service.later = state == "unavailable" and service.level > level and service.level or nil
			-- (the very rank: its words, else its number, else the one spell of that name; the others matched by name
			-- only, for what counts)
			local number = service.sub and tonumber(service.sub:match("%d+"))
			local exact = service.sub and byName[name .. "|" .. service.sub] or number and byName[name .. "#" .. number]
				or not number and byName[name .. "#count"] == 1 and (byName[name .. "#1"] or byName[name .. "|"]) or nil
			service.entry, service.exact = exact or byName[name .. "|"], exact ~= nil
			if service.entry and service.entry.missing then service.earlier = true end
			if service.entry then
				mine = true
				if service.entry.status == "now" and state == "available" and not service.entry.unsure then prices[#prices + 1] = service end
			end
			services[#services + 1] = service
		end
	end
	ns.NoteDiscounts(prices)
	-- (every price it asks, kept: the sums use them from now on)
	ns.NotePrices(services)
	-- (and the level it asks for each: preferred to the data's from now on)
	ns.NoteLevels(services)
	return mine
end
ns.TrainerServices = function() Read() return services end -- (tests)

-- What a trainer teaches beyond your class's spells (a profession's recipe, a weapon, riding): set aside by you, it
-- is never bought with the others (kept per character, beside the class's spells set aside).
local function AsideKey(service) return "trainer:" .. (service.name or "") .. "|" .. (service.sub or "") end
local function Aside(service) return not service.entry and ns.DB().ignored[AsideKey(service)] == true end

-- What counts: on a class trainer, what the Training module counts (what you play, counted anyway; not set aside);
-- everything elsewhere, but what you set aside.
local function Counts(service)
	local entry = service.entry
	if not entry then return not Aside(service) end
	return entry.counts
end

-- The services to buy, the cheapest first while your gold lasts (Wanderer's plan): the chosen ones, their cost,
-- all of them, what all would cost.
local function Plan(onlyCounted)
	local wanted = {}
	for _, service in ipairs(services) do
		if service.state == "available" and (not onlyCounted or Counts(service)) then wanted[#wanted + 1] = service end
	end
	local chosen, spent, total = U.TrainerPlan(wanted)
	-- (at a pet trainer: as far as the pet's training points go, the cheapest first)
	if wanted[1] and wanted[1].points then
		local left, kept = PointsLeft(), {}
		table.sort(chosen, function(a, b) return (a.points or 0) < (b.points or 0) end)
		spent, total = 0, 0
		for _, service in ipairs(wanted) do total = total + (service.points or 0) end
		for _, service in ipairs(chosen) do
			if spent + (service.points or 0) <= left then
				kept[#kept + 1] = service
				spent = spent + (service.points or 0)
			end
		end
		chosen = kept
	end
	return chosen, spent, wanted, total
end

local function Key(service) return (service.name or "") .. "|" .. (service.sub or "") end

-- Bought one a moment after the other (Wanderer's U.LearnServices: highest index first, each found again, while
-- the trainer is there and the gold lasts).
local purchase = 0 -- one chain of purchases at a time
local buying = false -- a chain under way (the buttons stay off)
-- (a purchase answered late, or a chain still under way: no second one over it)
local function Waiting() return buying or (waiting ~= nil and GetTime() < waiting) end
local Learn -- (below: the purchase itself)
local asking -- the question of a new profession, while it is open
local function Buy(chosen)
	if not chosen[1] or buying then return end
	-- A new profession among them: asked first, in the game's own words (the game's window asks it too).
	local first, second = U.Safe(GetProfessions)
	if not U.Clean(second) then
		for _, service in ipairs(chosen) do
			local text = service.profession and (U.Clean(first) and _G.PROFESSION_CONFIRMATION2 or _G.PROFESSION_CONFIRMATION1)
			if text then
				local line = U.Clean(U.Safe(_G.GetTrainerServiceSkillLine, service.index)) or service.name
				asking = Skin.Ask(text:format(line), function() Learn(chosen) end)
				return
			end
		end
	end
	Learn(chosen)
end
Learn = function(chosen)
	if not chosen[1] or buying or not atTrainer then return end
	view.learn.plan, view.all.plan = nil, nil
	view.learn:SetEnabled(false)
	view.all:SetEnabled(false)
	for _, line in ipairs(list.rows) do
		if line.act then
			line.act.run = nil
			line.act:Hide()
			line.cells.price:SetAlpha(1)
		end
	end
	local spacing = U.LEARN_SPACING * #chosen
	learned = { keys = {}, before = Money(), heard = {}, till = GetTime() + 3 + spacing }
	for _, service in ipairs(chosen) do learned.keys[Key(service)] = true end
	learnedHere = true
	waiting = GetTime() + 2 + spacing
	-- (no answer from the trainer, every purchase refused: the buttons back all the same)
	C_Timer.After(2 + spacing + 0.1, ns.Changed)
	purchase = purchase + 1
	buying = true
	local mine = purchase
	U.LearnServices(chosen, function()
		if mine == purchase then buying = false end
		ns.Changed()
		C_Timer.After(1, ns.Changed)
	end, function() return mine == purchase and atTrainer end)
end

-- What the last purchase really brought: the services asked for now learned (or the spells the game said were
-- learned, whichever is more), and the gold it took.
local function Learned()
	if not learned then return 0, 0 end
	local count = 0
	for _, service in ipairs(services) do
		if learned.keys[Key(service)] and service.state == "used" then count = count + 1 end
	end
	local heard = 0
	for _, times in pairs(learned.heard) do heard = math.max(heard, times) end
	return math.max(count, heard), math.max(0, learned.before - Money())
end
ns.TrainerLearned = Learned -- (tests)

-- The list ------------------------------------------------------------------------------------------------------

local function Row(service)
	local name = service.name
	if service.sub then name = name .. "  " .. Skin.Colorize(service.sub, "muted") end
	-- (what the rank brings over the one before)
	local entry = service.entry
	local gain = entry and entry.kind == "spell" and service.state ~= "used"
		and ns.GainText(ns.RankGain(entry.id), Skin.COLORS.muted, Skin.COLORS.good)
	if gain then name = name .. "   " .. gain end
	local quiet = service.state ~= "available" or not Counts(service)
	return { name = name, icon = service.icon, service = service, color = quiet and Skin.COLORS.muted or nil }
end

-- A section (the page's own way, Page.lua): its title, count and sum, a few quiet words after (note).
local function ServiceName(service) return service.name end
local function ServicePrice(service) return service.state ~= "used" and service.cost or nil end
local function Section(title, group, note)
	ns.ListSection(rows, group, title, Row, ServiceName, ServicePrice, note, query)
end

local function Gather(class)
	wipe(rows)
	local groups = { now = {}, offSpec = {}, ignored = {}, later = {}, used = {} }
	for _, service in ipairs(services) do
		local entry = service.entry
		local into
		if service.state == "used" then
			into = ns.DB().showKnown and groups.used
		elseif service.state == "unavailable" then
			into = groups.later
		elseif (entry and entry.ignored) or Aside(service) then
			into = groups.ignored
		elseif class and not Counts(service) then
			into = groups.offSpec
		else
			into = groups.now
		end
		if into then into[#into + 1] = service end
	end
	-- (in the order you reach them: the skill a recipe asks at a profession's trainer, the level elsewhere; then the
	-- trainer's own order)
	local function Order(a, b)
		if (a.rank or 0) ~= (b.rank or 0) then return (a.rank or 0) < (b.rank or 0) end
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
		return a.index < b.index
	end
	for _, group in pairs(groups) do table.sort(group, Order) end
	Section(L.SECTION_NOW, groups.now)
	Section(L.SECTION_OFFSPEC, groups.offSpec, L.SECTION_OFFSPEC_NOTE)
	Section(L.SECTION_IGNORED, groups.ignored)
	Section(L.SECTION_LATER, groups.later)
	Section(L.SECTION_KNOWN, groups.used)
end

local function ActionOf(service)
	if service.state ~= "available" or Waiting() then return nil end
	return L.LEARN_ONE, function() Buy({ service }) end
end

local Menu -- (below)

-- A row's actions: the class's own (Page.lua), or for anything else it teaches, set aside or counted again.
local function Actions(service, learn)
	local actions = ns.EntryActions(service.entry, { learn = learn, noPin = true })
	if not service.entry and service.state ~= "used" then
		local key = AsideKey(service)
		if Aside(service) then
			actions[#actions + 1] = { text = L.COUNT_AGAIN, glyph = "undo", hint = L.COUNT_AGAIN_DESC, onClick = function() ns.Ignore(key, false) end }
		else
			actions[#actions + 1] = { text = L.IGNORE, glyph = "close", hint = L.IGNORE_DESC, onClick = function() ns.Ignore(key, true) end }
		end
	end
	return actions
end

local function Dress(line)
	if line.wandererDressed then return end
	line.wandererDressed = true
	-- Under the mouse: Learn (over the price), the "..." left of it (the same card as the right click).
	local act = Skin.SmallButton(line, "", function(self) if self.run then self.run() end end)
	act:SetPoint("RIGHT", line, "RIGHT", -4, 0)
	act:SetFrameLevel(line:GetFrameLevel() + 3)
	act:Hide()
	line.act = act
	act:HookScript("OnLeave", function() ns.HoverRow(line) end)
	ns.DressMore(line, function(self) if self.entry and self.entry.service then Menu(self.entry, self.menu) end end)
	line:HookScript("OnEnter", function(self)
		-- The game's own tooltip of the service.
		local service = self.entry and self.entry.service
		if service then
			Skin.ShowGameTip(self, function(tip)
				if not tip.SetTrainerService then return false end
				tip:SetTrainerService(service.index)
			end, "ANCHOR_LEFT")
		end
	end)
end

local function DrawList()
	if not list then return end
	local offset = list:Clamp(#rows)
	for index, line in ipairs(list.rows) do
		Dress(line)
		local row = rows[index + offset]
		local service = row and row.service
		local values, chip, tone, actionText, action
		if service then
			local price = service.state == "used" and "" or (service.points or 0) > 0 and Points(service.points)
				or service.cost > 0 and U.Coins(service.cost) or "-"
			values = { price = price }
			chip, tone = ns.EntryChip(service.entry, service)
			if not chip and Aside(service) then chip, tone = L.CHIP_IGNORED, "grey" end
			actionText, action = ActionOf(service)
		end
		line:Fill(row, false, values, chip, tone)
		-- (a title as written: its coins would not survive the capitals)
		if row and row.header then
			line.header:SetText((Skin.GameWindows() and row.title or U.Upper(row.title)) .. "   " .. row.count .. (row.price > 0 and ("   " .. U.Coins(row.price)) or "")
				.. (row.note and ("   " .. Skin.Colorize(row.note, "muted")) or ""))
			line.header:SetTextColor(Skin.RGB(Skin.GameWindows() and "label" or "kicker"))
		end
		line.act:SetLabel(actionText or "")
		line.act.run = row and action or nil
		-- Its "..." (left of the price, Learn showing over the price under the mouse).
		ns.ShowMore(line, service ~= nil and #Actions(service, action) > 0)
		ns.MarkFound(line, service ~= nil and query ~= "" and U.Matches(service.name, query, true))
		ns.HoverRow(line)
	end
	list.empty:SetText(query ~= "" and L.NOTHING_FOUND or L.TRAINER_NOTHING)
	list.empty:SetShown(#rows == 0)
end

-- A row's card (its "...", its right click): Learn, then set aside or counted anyway (a spell of the class); the
-- same card as on the page, without the way to a trainer (you are at one).
function Menu(row, owner)
	local service = row.service
	local _, learn = ActionOf(service)
	local actions = Actions(service, learn)
	if not actions[1] then return end
	return Skin.ActionCard(owner, { title = service.name, rows = actions, atCursor = owner == nil })
end

-- The right column ---------------------------------------------------------------------------------------------

local ON, OFF = Skin.COLORS.text, Skin.COLORS.muted
local function DrawWays(class)
	local shown = class and #view.ways.buttons > 0 or false
	view.waysTitle:SetShown(shown)
	view.ways:SetShown(shown)
	view.ways:Draw(ON, OFF)
end

-- The pieces shown follow each other from under the ways: one hidden, or without a word to say, leaves no hole.
-- { its name, the space over it, words that may be empty }
local COLUMN = { { "learn", 4 }, { "cost", 14 }, { "note", 6, true }, { "all", 16 }, { "nextLevel", 20 }, { "learned", 18, true }, { "ranks", 14 } }
local function PlaceColumn()
	local above = view.ways:IsShown() and view.ways or nil
	for _, step in ipairs(COLUMN) do
		local piece = view[step[1]]
		if piece:IsShown() and not (step[3] and (piece:GetText() or "") == "") then
			piece:ClearAllPoints()
			if above then piece:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -(above == view.ways and 22 or step[2]))
			else piece:SetPoint("TOPLEFT", view.right, "TOPLEFT", 0, -4) end
			above = piece
		end
	end
end

local function DrawRight(class)
	local mine = class and ns.Chosen() ~= nil
	local chosen, spent, wanted, total = Plan(true)
	local count = #wanted
	view.learn:SetText((mine and L.LEARN_MINE or L.LEARN_EVERYTHING):format(count))
	view.learn:SetEnabled(#chosen > 0 and not Waiting())
	view.learn.plan = chosen
	view.learn:SetShown(count > 0)
	view.cost:SetShown(count > 0)
	-- What it costs, and what is left after (or how far your gold goes).
	local pet = wanted[1] ~= nil and wanted[1].points ~= nil
	view.cost.value:SetText(total <= 0 and "-" or pet and Points(total) or U.Coins(total))
	local money = Money()
	if count == 0 then
		-- (already said by the list when it is empty)
		view.note:SetText(#rows > 0 and L.TRAINER_NOTHING or "")
	elseif #chosen < count then
		view.note:SetText(L.TRAINER_SHORT:format(#chosen, count))
	else
		view.note:SetText(L.TRAINER_LEFT:format(pet and Points(PointsLeft() - spent) or U.Coins(money - spent)))
	end
	-- Everything, outside what you play included.
	local all, _, everything = Plan(false)
	view.all:SetShown(mine and #everything > count)
	view.all:SetEnabled(#all > 0 and not Waiting())
	view.all:SetLabel(L.LEARN_EVERYTHING:format(#everything))
	view.all.plan = all
	-- The next level, on a class trainer.
	local nextLine = false
	if class and model then
		if model.next and model.sums.next.price > 0 then
			nextLine = true
			view.nextLevel.label:SetText(L.SUM_NEXT:format(model.next))
			view.nextLevel.value:SetText(U.Coins(model.sums.next.price))
		end
	end
	view.nextLevel:SetShown(nextLine)
	local got, paid = Learned()
	view.learned:SetText((paid > 0 and got > 0) and L.TRAINER_LEARNED:format(got, U.Coins(paid)) or "")
	view.known:Refresh()
	ns.DrawTrainerRanks()
end

-- The old ranks on your bars (after learning, most often): the line, its button.
function ns.DrawTrainerRanks()
	if not (window and window:IsShown()) then return end
	local text = ns.RanksText()
	view.ranks:SetShown(text ~= nil)
	view.ranksUpdate:SetShown(text ~= nil)
	if text then
		view.ranks:SetText(text)
		view.ranksUpdate:SetLabel(ns.RanksButtonText())
		view.ranksUpdate:SetEnabled(ns.CanUpdateRanks())
	end
	PlaceColumn()
end

local GiveBack -- (below: the game's window back when ours fails)
-- fn run safely: an error (an answer of the trainer this window does not know) is said as any addon's, and gives the
-- game's own window back, so a trainer is never out of reach.
local function Guarded(fn)
	if not U.Try(fn) then GiveBack() end
end
ns.GuardTrainer = Guarded -- (tests)

local function Draw()
	local class = Read()
	-- (at a profession's trainer, your rank in it after the name, as the game's window shows it over its list)
	local title = U.Clean(U.Safe(UnitName, "npc")) or L.TRAINER_TITLE
	local rank, top, bonus = U.Safe(_G.GetTrainerTradeskillRankValues)
	rank, top, bonus = tonumber(U.Clean(rank)), tonumber(U.Clean(top)), tonumber(U.Clean(bonus)) or 0
	if rank and top and rank > 0 and _G.TRADESKILL_RANK then
		local words = bonus > 0 and _G.TRADESKILL_RANK_WITH_MODIFIER and _G.TRADESKILL_RANK_WITH_MODIFIER:format(rank, bonus, top)
			or _G.TRADESKILL_RANK:format(rank, top)
		title = title .. "   " .. Skin.Colorize(words, "muted")
	end
	view.title:SetText(title)
	-- (at a pet trainer, the pet's training points left beside your gold, as the game's window shows them)
	view.money:SetText(U.Coins(Money()) .. (U.IsPetTrainer() and ("    " .. Points(PointsLeft())) or ""))
	Gather(class)
	DrawList()
	DrawWays(class)
	DrawRight(class)
end

function ns.DrawTrainer()
	if not (window and window:IsShown() and atTrainer) then return end
	Guarded(Draw)
end

-- Built once ----------------------------------------------------------------------------------------------------

-- The right column is a share of the width, between two bounds; each piece in it is as wide as it.
local function FitWidths(width)
	view.ways:Resize(width)
	view.learn:SetWidth(width)
	view.cost:SetWidth(width)
	view.note:SetWidth(width)
	view.nextLevel:SetWidth(width)
	view.learned:SetWidth(width)
	view.ranks:SetWidth(width)
end

local function Create()
	local margin = Skin.Margin() + 8
	local gameLook = Skin.GameWindows()
	-- (the game look: the name in the game's bar, the money and the game's window on the line of the cog, the rule
	-- right under it; the window as much less tall)
	local ruleTop = gameLook and GAME_RULE or (margin + 50)
	window = Skin.Window({ name = "WandererTrainingTrainer", title = L.TRAINER_TITLE,
		settings = "module:training",
		-- (the heading's "?": what this window offers at the trainer)
		help = L.TRAINER_HELP, point = { "TOPLEFT", UIParent, "TOPLEFT", 24, -110 }, save = "trainingTrainerPos",
		key = "trainingTrainer", width = WIDTH, height = HEIGHT - (margin + 50 - ruleTop), minWidth = 740, minHeight = 580, maxWidth = 1200, maxHeight = 820,
		Build = function(self)
			view.title = self.title
			-- Your money, and the game's own window, on the right (the cross after them).
			local game = Skin.SwapButton(self, swap, L.GAME_WINDOW_DESC)
			if gameLook and self.help then game:SetPoint("RIGHT", self.help, "LEFT", -8, 0)
			elseif gameLook then game:SetPoint("TOPRIGHT", self, "TOPRIGHT", -54, -3)
			else game:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(margin + 54), -margin + 2) end
			view.money = Skin.Text(self, "GameTooltipText", "soft")
			view.money:SetPoint("RIGHT", game, "LEFT", -18, 0)
			local rule = Skin.Rule(self)
			-- (the game look: the game's own divider)
			if gameLook then Skin.GameAtlas(rule, "Options_HorizontalDivider") end
			rule:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -ruleTop)
			rule:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			-- On the left, everything the trainer teaches.
			list = Skin.Table(self, {
				width = LIST, rows = 14, most = 60, rowHeight = ns.RowHeight(), titles = false, padRight = true,
				columns = { { key = "price", width = 140 } },
				onClick = function(row, mouse)
					-- (Shift: the spell or the recipe linked in the chat, as at the game's trainer)
					local service = row.service
					if mouse == "LeftButton" and service then
						local link = service.entry and service.entry.link or U.Clean(U.Safe(_G.GetTrainerServiceItemLink, service.index))
						if ItemClick(link) then return end
					end
					if mouse == "RightButton" and service then Menu(row) end
				end,
				onDraw = DrawList,
			})
			list:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -12 - SEARCH_ROOM)
			list:Fit(HEIGHT - (margin + 62) - margin - SEARCH_ROOM)
			list.empty:SetText(L.TRAINER_NOTHING)
			-- Over it, the field to look for a spell.
			view.search = ns.SearchField(self, function(folded)
				query = folded
				list.offset = 0
				ns.DrawTrainer()
			end, function()
				if ns.ShowFound(rows, list, query, function(row) return row.service and row.service.name end) then DrawList() end
			end)
			view.search:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -10)
			-- On the right: what you play, the buttons, the sums.
			local width = WIDTH - margin * 2 - LIST - GAP
			local right = CreateFrame("Frame", nil, self)
			right:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", LIST + GAP, -14)
			right:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
			view.right, view.rule = right, rule
			view.waysTitle = Skin.Caps(right, L.WAYS, "kicker")
			view.waysTitle:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
			view.ways = ns.WaysGrid(right, width, WAY)
			view.ways:SetPoint("TOPLEFT", view.waysTitle, "BOTTOMLEFT", 0, -12)
			-- The big button: what counts, the cheapest first while your gold lasts.
			view.learn = Skin.Button(right, "", function(btn) Buy(btn.plan or {}) end, "main", width)
			view.learn:SetWidth(width)
			Skin.Tooltip(view.learn, L.LEARN_DESC)
			view.cost = Skin.SummaryLine(right, nil, L.COL_COST, true)
			view.cost:ClearAllPoints()
			view.cost:SetWidth(width)
			view.note = Skin.Text(right, "GameTooltipTextSmall", "muted")
			view.note:SetWidth(width)
			view.note:SetJustifyH("LEFT")
			view.all = Skin.SmallButton(right, "", function(btn) Buy(btn.plan or {}) end, L.LEARN_EVERYTHING_DESC, Skin.BUTTON.normal)
			view.nextLevel = Skin.SummaryLine(right, nil, "")
			view.nextLevel:ClearAllPoints()
			view.nextLevel:SetWidth(width)
			view.learned = Skin.Text(right, "GameTooltipText", "good")
			view.learned:SetWidth(width)
			view.learned:SetJustifyH("LEFT")
			-- The old ranks on your bars, under it (a right click: a rank kept on purpose).
			view.ranks = Skin.Text(right, "GameTooltipText", "soft")
			view.ranks:SetWidth(width)
			view.ranks:SetJustifyH("LEFT")
			view.ranksUpdate = Skin.SmallButton(right, L.RANKS_UPDATE, function(btn, mouse) ns.RanksClick(btn, mouse) end,
				function() return ns.RanksTooltip() end, Skin.BUTTON.normal)
			view.ranksUpdate:RegisterForClicks("LeftButtonUp", "RightButtonUp") view.ranksUpdate.padRight = true
			view.ranksUpdate:SetPoint("TOPLEFT", view.ranks, "BOTTOMLEFT", 0, -8)
			view.ranks:Hide()
			view.ranksUpdate:Hide()
			ns.OnRanksChanged(ns.DrawTrainerRanks)
			-- At the foot: what is learned, shown or not.
			view.known = Skin.Check(right, L.SHOW_KNOWN, function() return ns.DB().showKnown end, function(value)
				ns.DB().showKnown = value or nil
				ns.Changed()
			end, L.SHOW_KNOWN_DESC)
			view.known:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 0, 0)
			self:HookScript("OnShow", function() ns.DrawTrainer() end)
			-- Closed by hand (its cross, Escape): the trainer with it, as the game's window does.
			self:HookScript("OnHide", function()
				-- (its question with it: a yes said later would buy from a trainer already left)
				if asking then Skin.CancelAsk(asking) end
				asking = nil
				if switching or not atTrainer or not swap:Wanderer() then return end
				-- (the game's filters and headers put back while the trainer still lists its services)
				PutFiltersBack()
				U.Safe(CloseTrainer)
			end)
		end,
		Layout = function(self, w, h)
			local wide = w - margin * 2
			local rightWide = math.max(RIGHT_LEAST, math.min(RIGHT_MOST, math.floor(wide * RIGHT_SHARE + 0.5)))
			FitWidths(rightWide)
			view.right:ClearAllPoints()
			view.right:SetPoint("TOPLEFT", view.rule, "BOTTOMLEFT", wide - rightWide, -14)
			view.right:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
			list:Resize(wide - rightWide - GAP, h - ruleTop - 12 - SEARCH_ROOM - margin)
		end })
end

-- The game's window --------------------------------------------------------------------------------------------

-- Out of sight while Wanderer's is used, back in its place otherwise: the kit's swap holds both sides, the link back
-- (this visit only, nothing remembered) and the button in our window. Kept off-screen, not tucked: the game shows its
-- trainer then asks ClassTrainerFrame:IsVisible() and closes the trainer when it is not (Blizzard_TrainerUI_Bootstrap,
-- ClassTrainerFrame_Show); the frame also exists only once its addon loaded.
local function GameFrame() return _G.ClassTrainerFrame end


-- Wanderer's window: the game's filters read first, then shown (shown, it draws itself).
local function OpenTrainer()
	ShowEverything()
	if not window then Create() end
	if window:IsShown() then ns.DrawTrainer() else window:Show() end
end

local function MakeSwap()
	swap = Skin.Swap({
		frame = GameFrame,
		wanted = function() return atTrainer and Replaces() end,
		choose = function() end,
		-- (the link back only while Wanderer's trainer window is the one chosen in the settings: nothing to come back to otherwise)
		linkWanted = function() return Replaces() end,
		link = W.ModuleName("training"),
		point = { "TOPLEFT", "TOPRIGHT", 6, -4 },
		onGame = function()
			if window and window:IsShown() then
				switching = true
				window:Hide()
				switching = false
			end
			PutFiltersBack()
		end,
		onWanderer = OpenTrainer,
	})
end

local function Arrive()
	atTrainer = true
	learned = nil
	learnedHere = false
	swap:Start()
	-- The game's window: the option off.
	if not swap:Wanderer() then
		if unclosed then
			CloseHeaders(unclosed)
			unclosed = nil
		end
		C_Timer.After(0.5, function()
			if atTrainer then Guarded(Read) end
		end)
		return
	end
	OpenTrainer()
end

-- Learned at the game's window, older ranks left on the bars: said once, the page updates them. Wanderer off: nothing said.
local function TellRanks()
	if not Settings() then return end
	-- (nothing old left: the buttons took their new rank by themselves, already said)
	local old = ns.OldRanks()
	if old.count == 0 and (old.macroCount or 0) == 0 then return end
	W.Toast(L.RANKS_TITLE, ns.RanksText() .. "\n" .. L.RANKS_TOAST,
		{ kicker = L.TITLE, duration = 8, kind = "trainingOldRanks", kindName = L.RANKS_TITLE, latest = true })
end

-- Something went wrong in our window: the game's trainer window back in its place, ours away, for this visit.
GiveBack = function()
	-- (the swap's game side: our window hidden, the filters back, the game's window in its place)
	if swap then pcall(swap.GameOnce, swap) end
	local frame = GameFrame()
	if frame then pcall(U.HideOffScreen, frame, false) end
	if atTrainer and frame and not frame:IsShown() then
		-- (a controller on: the frame's own Show, the game's panels opened by an addon cost it its interact target)
		if ShowUIPanel and not U.UsingPad() then pcall(ShowUIPanel, frame) else frame:Show() end
	end
end

-- Turned off at the trainer: the game's window back, for this visit too.
function ns.CloseTrainer() if window and window:IsShown() then GiveBack() end end

local function Leave()
	purchase = purchase + 1
	buying = false
	if learnedHere and not swap:Wanderer() then C_Timer.After(1, TellRanks) end
	learnedHere = false
	atTrainer = false
	switching = true
	if window then window:Hide() end
	switching = false
	swap:End()
	PutFiltersBack()
	U.HideOffScreen(GameFrame(), false)
end

function ns.InitTrainer()
	MakeSwap()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "TRAINER_SHOW", "TRAINER_CLOSED", "TRAINER_UPDATE", "LEARNED_SPELL_IN_SKILL_LINE", "LEARNED_SPELL_IN_TAB" }) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", function(_, event)
		if event == "TRAINER_SHOW" then
			Guarded(Arrive)
		elseif event == "TRAINER_CLOSED" then
			Leave()
		elseif event == "LEARNED_SPELL_IN_SKILL_LINE" or event == "LEARNED_SPELL_IN_TAB" then
			if atTrainer then learnedHere = true end
			-- (one spell may be told by both events: each counted apart, the larger kept)
			if atTrainer and learned and GetTime() <= learned.till then learned.heard[event] = (learned.heard[event] or 0) + 1 end
		elseif waiting and not buying then
			-- (the trainer answered: the buttons back; the drawing itself comes with Book.lua's refresh)
			waiting = nil
		end
	end)
end

