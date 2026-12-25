local _, ns = ...
local L = ns.L

-- The Professions module, the plan to a skill wanted: from where you stand, the crafts that take you there, each as
-- many times as it takes about, then what they ask in all (carried, in the bank, missing) and what it costs at the
-- prices the Auction module knows. The recipes you know come first; one to learn only where it changes the cost or
-- opens the way. Worked out when the sheet opens and when the target changes, never in a fight; nothing is made.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local EMPTY = {}

-- The chance of a skill point by colour (orange: sure, the others less): a guess, so always said "about".
local YIELD = { orange = 1, yellow = 0.75, green = 0.25 }
local WORTH_LEARNING = 0.8 -- a recipe to learn must bring the cost under this share of the plan without it
local STICK = 1.25 -- a recipe is kept while it costs no more than this times the best one
local TARGET_STEPS = { 1, 5 } -- what the buttons add to the target
local WIDTH, WIDTH_MOST, MADE_ROWS = 460, 760, 16
local NAME_LEAST = 150 -- (a name's room in the table; the rest of its width beside the words of a line: AROUND)
local AROUND = 190

-- What the paliers say a recipe gives at this skill: its colour, nil when it gives nothing (red or grey).
local function Tier(recipe, skill)
	if skill < recipe.orange then return nil end
	if skill < recipe.yellow then return "orange" end
	if skill < recipe.green then return "yellow" end
	return skill < recipe.grey and "green" or nil
end

-- A recipe a plan can use: its four paliers and its reagents known, no cooldown, no specialization you lack.
local function Usable(recipe)
	if not (recipe.orange and recipe.yellow and recipe.green and recipe.grey and recipe.reagents[1]) or recipe.cooldown then return false end
	return not (recipe.spec and not Clean(Safe(IsPlayerSpell, recipe.spec)))
end

-- One that can be learned from a trainer or a vendor.
local function Learnable(recipe) return not recipe.learned and (recipe.kind == "t" or recipe.kind == "v") end

local function Better(a, b)
	if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
	if a.cost and math.abs(a.cost - b.cost) > 0.5 then return a.cost < b.cost end
	if a.chance ~= b.chance then return a.chance > b.chance end
	if a.can ~= b.can then return a.can end
	return a.recipe.name < b.recipe.name
end

local function Sticks(kept, best)
	if kept.cost and best.cost then return kept.cost <= best.cost * STICK end
	return kept.cost == nil and best.cost == nil and kept.chance == best.chance
end

-- The crafts from `from` to `to`, one skill point at a time, joined where the same recipe goes on:
-- { { recipe, from, to, crafts, tier } }, and the skill reached (less than `to`: no recipe gives a point there).
local function Walk(list, from, to, allowLearn)
	local steps, costs, skill, last = {}, {}, from, nil
	while skill < to do
		local best, kept
		for _, recipe in ipairs(list) do
			if Usable(recipe) and (recipe.learned or (allowLearn and Learnable(recipe))) then
				local tier = Tier(recipe, skill)
				if tier then
					if costs[recipe] == nil then costs[recipe] = ns.Cost(recipe) or false end
					local chance = YIELD[tier]
					local found = { recipe = recipe, tier = tier, chance = chance, cost = costs[recipe] and costs[recipe] / chance or nil,
						can = ns.CanMake(recipe) > 0 }
					if not best or Better(found, best) then best = found end
					if recipe == last then kept = found end
				end
			end
		end
		if kept and best and kept ~= best and Sticks(kept, best) then best = kept end
		if not best then break end
		local step = steps[#steps]
		if step and step.recipe == best.recipe then
			step.to, step.sum = skill + 1, step.sum + 1 / best.chance
		else
			steps[#steps + 1] = { recipe = best.recipe, from = skill, to = skill + 1, sum = 1 / best.chance, tier = best.tier }
		end
		last = best.recipe
		skill = skill + 1
	end
	for _, step in ipairs(steps) do step.crafts = math.ceil(step.sum - 1e-9) end
	return steps, skill
end

-- A walk with what it asks: the reagents in all (carried, in the bank, missing), the cost when every price is known,
-- the recipes to learn.
local function Assemble(steps, from, to, reached)
	local plan = { from = from, to = to, reached = reached, steps = steps, parts = {}, crafts = 0, learn = {}, learnCost = 0, certain = true }
	local priced, byId = true, {}
	local cost = 0
	for _, step in ipairs(steps) do
		local recipe = step.recipe
		plan.crafts = plan.crafts + step.crafts
		local unit = ns.Cost(recipe)
		if unit then cost = cost + unit * step.crafts else priced = false end
		for _, reagent in ipairs(recipe.reagents) do
			local part = byId[reagent.id]
			if not part then
				part = { id = reagent.id, need = 0 }
				byId[reagent.id] = part
				plan.parts[#plan.parts + 1] = part
			end
			part.need = part.need + reagent.need * step.crafts
		end
		if not recipe.learned and not plan.learn[recipe] then
			plan.learn[recipe] = true
			plan.learn[#plan.learn + 1] = recipe
			plan.learnCost = plan.learnCost + (recipe.cost or 0)
			if not (recipe.kind == "t" and recipe.cost) then plan.certain = false end
		end
	end
	for _, part in ipairs(plan.parts) do
		part.bags, part.bank = ns.Owned(part.id)
		part.missing = math.max(0, part.need - part.bags - part.bank)
	end
	table.sort(plan.parts, function(a, b)
		if (a.missing > 0) ~= (b.missing > 0) then return a.missing > 0 end
		if a.need ~= b.need then return a.need > b.need end
		return a.id < b.id
	end)
	plan.cost = priced and steps[1] and cost or nil
	return plan
end

-- The plan from `from` to `to` among these recipes (as ns.Recipes gives them): the recipes you know, and those to
-- learn only where the known ones stop short or the cost falls clearly.
function ns.BuildPlan(list, from, to)
	local plan = Assemble(Walk(list, from, to, false), from, to, nil)
	plan.reached = plan.steps[#plan.steps] and plan.steps[#plan.steps].to or from
	local learnable = false
	for _, recipe in ipairs(list) do
		if Usable(recipe) and Learnable(recipe) then learnable = true end
	end
	if not learnable then return plan end
	local steps, reached = Walk(list, from, to, true)
	local richer = Assemble(steps, from, to, reached)
	if not richer.learn[1] then return plan end
	if richer.reached > plan.reached then return richer end
	if richer.reached == plan.reached and richer.certain and plan.cost and richer.cost
		and richer.cost + richer.learnCost < plan.cost * WORTH_LEARNING then
		return richer
	end
	return plan
end

-- The plan of a profession of yours to a skill (up to its present ceiling): nil when nothing is left to gain or
-- the recipes were never read.
function ns.Plan(line, to)
	local trade = ns.Profession(line, true)
	local list = trade and ns.Recipes(line)
	if not (list and trade.rank < trade.most) then return nil end
	to = math.max(trade.rank + 1, math.min(tonumber(to) or trade.most, trade.most))
	ns.ForgetCounts()
	return ns.BuildPlan(list, trade.rank, to)
end

-- The sheet ----------------------------------------------------------------------------------------------------

local sheet, list

local function Words(plan)
	if not plan then return L.PLAN_NONE end
	if not plan.steps[1] then return L.PLAN_GAP:format(plan.reached) end
	local words = { L.PLAN_CRAFTS:format(plan.crafts) }
	if plan.cost then words[#words + 1] = L.PLAN_COST:format(U.Coins(plan.cost)) end
	if plan.learnCost > 0 then words[#words + 1] = L.PLAN_LEARN_COST:format(U.Coins(plan.learnCost)) end
	if plan.reached < plan.to then words[#words + 1] = Skin.Colorize(L.PLAN_GAP:format(plan.reached), "warn") end
	return table.concat(words, U.SEPARATOR)
end

local function Entries(plan)
	local entries = {}
	if not (plan and plan.steps[1]) then return entries end
	entries[1] = { header = L.PLAN_STEPS }
	for _, step in ipairs(plan.steps) do
		local recipe = step.recipe
		entries[#entries + 1] = { name = recipe.name, icon = recipe.icon, color = ns.SKILL_COLORS[step.tier], step = step,
			values = { a = ("%d > %d"):format(step.from, step.to), b = L.PLAN_TIMES:format(step.crafts) } }
	end
	entries[#entries + 1] = { header = L.PLAN_PARTS }
	for _, part in ipairs(plan.parts) do
		local bank = part.bank > 0 and U.Colorize(L.PLAN_BANK:format(part.bank), Skin.RGB("blue")) or nil
		local missing = part.missing > 0 and Skin.Colorize(L.PLAN_MISSING:format(part.missing), "bad") or nil
		entries[#entries + 1] = { name = U.ItemName(part.id) or ("item:" .. part.id), icon = U.ItemIcon(part.id), quality = U.ItemQuality(part.id),
			part = part, values = { a = U.HaveNeed(part.bags, part.need), b = ns.Joined(bank, missing) } }
	end
	return entries
end

local entries = {}
local function Draw()
	if not (sheet and sheet:IsShown()) then return end
	local offset = list:Clamp(#entries)
	for index, row in ipairs(list.rows) do
		local entry = entries[offset + index]
		local chip = entry and entry.step and not entry.step.recipe.learned and L.PLAN_TO_LEARN or nil
		row:Fill(entry, false, entry and entry.values, chip, "gold")
	end
	list.empty:SetShown(entries[1] == nil)
end

-- Worked out now, drawn: the plan to the target. Never in a fight: nothing is shown of the former one, and it is worked
-- out as the fight ends.
local function Recalc()
	local fight = InCombatLockdown()
	local line = sheet.line
	local trade = ns.Profession(line, true)
	if not trade then return sheet:Hide() end
	sheet.target = math.max(trade.rank + 1, math.min(sheet.target or trade.most, trade.most))
	local plan = not fight and ns.Plan(line, sheet.target) or nil
	sheet.plan = plan
	sheet.range:SetText(L.PLAN_RANGE:format(trade.rank, sheet.target))
	sheet.cap:SetText(L.PLAN_CAP:format(trade.most))
	sheet.summary:SetText(fight and L.PLAN_FIGHT or Words(plan))
	list.empty:SetText(fight and "" or L.PLAN_NONE)
	entries = Entries(plan)
	list.offset = 0
	local missing = 0
	for _, part in ipairs(plan and plan.parts or EMPTY) do
		if part.missing > 0 then missing = missing + 1 end
	end
	sheet.shop:SetShown(ns.Auction() ~= nil)
	sheet.shop:SetEnabled(missing > 0 and ns.Auction() ~= nil)
	-- (the summary may take another line: the table takes the room)
	sheet.Adapt()
	Draw()
	if fight then U.AfterFight("professionsPlan", function() if sheet:IsShown() then Recalc() end end) end
end

local function Step(delta)
	sheet.target = (sheet.target or 0) + delta
	Skin.Play("click")
	Recalc()
end

-- What is missing, to the Auction module's list (a click: the whole need minus what waits in the bank).
local function ToShopping()
	local plan, auction = sheet.plan, ns.Auction()
	if not (plan and auction and auction.AddToShopping) then return end
	local trade = ns.Profession(sheet.line, true)
	local sent = 0
	for _, part in ipairs(plan.parts) do
		if part.missing > 0 and auction.AddToShopping(part.id, math.max(1, part.need - part.bank), L.PLAN_NOTE:format(trade and trade.name or "?"), true) then
			sent = sent + 1
		end
	end
	W.Print(L.TO_SHOPPING_DONE:format(sent))
end

local function Build(self)
	local margin = self.margin
	sheet = self
	self.range = Skin.Text(self, "GameTooltipHeaderText", "text")
	self.range:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -self.bodyTop)
	self.cap = Skin.Text(self, "GameTooltipTextSmall", "muted")
	self.cap:SetPoint("LEFT", self.range, "RIGHT", 10, -1)
	-- The target, less or more (a button each: no box to write in, the controller reaches them).
	local previous, first
	for _, delta in ipairs({ -TARGET_STEPS[2], -TARGET_STEPS[1], TARGET_STEPS[1], TARGET_STEPS[2] }) do
		local button = Skin.SmallButton(self, (delta > 0 and "+" or "-") .. math.abs(delta), function() Step(delta) end, L.PLAN_TARGET_DESC)
		if previous then button:SetPoint("LEFT", previous, "RIGHT", 4, 0) else button:SetPoint("TOPLEFT", self.range, "BOTTOMLEFT", 0, -8) first = button end
		previous = button
	end
	self.summary = Skin.Text(self, "GameTooltipTextSmall", "soft")
	self.summary:SetPoint("TOPLEFT", first, "BOTTOMLEFT", 0, -8)
	self.summary:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	self.summary:SetJustifyH("LEFT")
	list = Skin.Table(self, {
		width = self.spec.width - margin * 2, rows = MADE_ROWS, most = 40, rowHeight = Skin.ROW.normal, titles = false, nameLeast = NAME_LEAST,
		columns = { { key = "a", title = "", width = 70 }, { key = "b", title = "", width = self.spec.wordsWidth, grow = 1 } },
		onDraw = Draw,
		onClick = function(entry)
			-- (a step shows its recipe on the bench)
			if entry and entry.step then ns.GoToRecipe(entry.step.recipe.line, entry.step.recipe.id) end
		end,
	})
	list:SetPoint("TOPLEFT", self.summary, "BOTTOMLEFT", 0, -10)
	list.empty:SetText(L.PLAN_NONE)
	list:EachRow(function(row)
		row:HookScript("OnEnter", function(this)
			local entry = this.entry
			if not entry then return end
			if entry.part then
				Skin.ShowGameTip(this, entry.part.id)
			elseif entry.step and not entry.step.recipe.learned then
				Skin.ShowTip(this, { entry.step.recipe.name, { ns.SourceWords(entry.step.recipe), Skin.RGB("soft") } }, "ANCHOR_RIGHT")
			end
		end)
	end)
	self.shop = Skin.Button(self, L.TO_SHOPPING, ToShopping, "main", 220)
	self.shop:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
	Skin.Tooltip(self.shop, L.PLAN_SHOP_DESC, "ANCHOR_TOP")
end

-- The table takes the height between the summary (which may wrap) and the foot: more rows when taller, wider when wider.
local function Layout(self, width, height)
	local margin = self.margin
	self.summary:SetWidth(width - margin * 2)
	local top = self.bodyTop + U.Measure(self.range, "GetStringHeight", 18) + 8 + Skin.BUTTON.small + 8 + U.Measure(self.summary, "GetStringHeight", 12) + 10
	list:Resize(width - margin * 2, math.max(60, height - top - margin - (self.shop:IsShown() and Skin.BUTTON.main + 8 or 0)))
end

local function Refresh() Recalc() end

-- The room of a line's words ("bank 120 · 45 missing"), in this language and at this size of text.
local function WordsRoom(owner)
	local probe = Skin.Text(owner, "GameTooltipText", "text")
	local most = 110
	for _, words in ipairs({ ns.Joined(L.PLAN_BANK:format(888), L.PLAN_MISSING:format(888)), L.PLAN_TIMES:format(88) }) do
		probe:SetText(words)
		most = math.max(most, math.ceil(U.Measure(probe, "GetStringWidth", 110)) + 4)
	end
	probe:SetText("")
	probe:Hide()
	return most
end

local function Create(owner)
	local words = WordsRoom(owner)
	local least = math.min(WIDTH_MOST, AROUND + words + math.ceil(NAME_LEAST * math.max(1, Skin.TextScale())))
	Skin.Window({ name = "WandererProfessionsPlan", kind = "sheet", parent = owner, title = L.PLAN, key = "plan",
		width = math.max(WIDTH, least), height = 520, minWidth = least, maxWidth = WIDTH_MOST, still = "height", beside = { still = true },
		pad = { takes = true }, wordsWidth = words, Build = Build, Layout = Layout, Refresh = Refresh })
	sheet:Hide()
end

-- The button under "To progress": the sheet beside the workbench, for the profession shown (again: put away).
function ns.OpenPlan()
	local owner, line = ns.Window(), ns.CurrentLine()
	local trade = line and ns.Profession(line, true)
	if not (owner and trade and trade.rank < trade.most) then return end
	if not sheet then Create(owner) end
	if sheet:IsShown() and sheet.line == line then return sheet:Hide() end
	sheet.line, sheet.target = line, trade.most
	sheet:Open(owner)
end

-- Another profession shown (the bench asks at each drawing): the plan was for the former one.
function ns.PlanFollow()
	if sheet and sheet:IsShown() and sheet.line ~= ns.CurrentLine() then sheet:Hide() end
end

function ns.PlanSheet() return sheet end -- (tests)
