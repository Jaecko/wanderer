local _, ns = ...
local L = ns.L

-- Your talents planned, on the game's own talent window. Over each talent: its place in your plan (#12), the
-- ranks the plan gives it (blue), a tick once you took them, a fixed blue frame on the next one to take.
-- "Simulate" puts the plan under your clicks (left: one more point, right: one less) without spending anything:
-- the game's talents are not touched. Beside the window, the calculator: what the talent under the mouse really
-- changes in your own numbers (now, with one more point, at its last rank), the whole plan against your talents,
-- your plans (notes, one per specialization, undo), the level seen, a search of the talents naming a word, a
-- comparison (your talents, another plan, a player inspected), the codes to share. A point you are about to
-- apply outside the plan is said over the game's Apply button. Nothing in a fight, never a point spent for you.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local PANEL_WIDTH = 380 -- (at first, and at the least)
local GUARD_NAMES = 3 -- the talents outside the plan named over the Apply button, the rest counted
local BLUE = Skin and Skin.COLORS.blue
-- (the game look drawn: the game's own rows and divider in the calculator)
local GOLD = Skin and Skin.COLORS.gold

local frame -- the game's talent window (PlayerSpellsFrame.TalentsFrame)
local overlay, badges, catchers = nil, {}, {}
local hooked = setmetatable({}, { __mode = "k" })
local panel, view
local simulating = false
local hovered -- the talent under the mouse
local searched = ""
local tab = "order"
local pointed -- the talent under the mouse in the order's list (framed in gold on the tree)
local ROW = 24
local compareWith = "yours"

local Settings = ns.Settings

local function Talents()
	local spells = _G.PlayerSpellsFrame
	local talents = type(spells) == "table" and spells.TalentsFrame
	if type(talents) == "table" and type(talents.HookScript) == "function" and type(talents.GetTalentButtonByNodeID) == "function" then return talents end
	return nil
end
local function InFight() return InCombatLockdown and InCombatLockdown() end
local function On() local settings = Settings() return settings ~= nil end

local function SpellName(node) return (ns.TalentSpell(node)) or "?" end
local function SpellIcon(node) return select(2, ns.TalentSpell(node)) or 134400 end

local function ButtonFor(node)
	if not frame then return nil end
	local button = Safe(frame.GetTalentButtonByNodeID, frame, node.id)
	if type(button) == "table" and button.IsShown and button:IsShown() then return button end
	return nil
end

local function ShowEdges(edges, on)
	for _, edge in ipairs(edges) do edge:SetShown(on and true or false) end
end

-- Over the game's talents ------------------------------------------------------------------------------------

local function Badge(node)
	local badge = badges[node.id]
	if badge then return badge end
	badge = CreateFrame("Frame", nil, overlay)
	badge.order = Skin.Text(badge, "NumberFontNormalSmall", "kicker")
	badge.order:SetPoint("TOPLEFT", badge, "TOPLEFT", -6, 6)
	badge.planned = Skin.CreateText(badge, "NumberFontNormal", BLUE[1], BLUE[2], BLUE[3])
	badge.planned:SetPoint("BOTTOMLEFT", badge, "BOTTOMLEFT", -6, -6)
	badge.done = Skin.Glyph(badge, "check", 14, "OVERLAY")
	badge.done:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
	badge.done:SetPoint("TOPRIGHT", badge, "TOPRIGHT", 6, 6)
	badge.next = Skin.Edges(badge, BLUE[1], BLUE[2], BLUE[3], 1)
	badge.nextFill = badge:CreateTexture(nil, "OVERLAY")
	badge.nextFill:SetAllPoints()
	badge.nextFill:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 0.28)
	badge.nextOuter = CreateFrame("Frame", nil, badge)
	badge.nextOuter:SetPoint("TOPLEFT", -3, 3)
	badge.nextOuter:SetPoint("BOTTOMRIGHT", 3, -3)
	badge.nextOuterEdges = Skin.Edges(badge.nextOuter, BLUE[1], BLUE[2], BLUE[3], 0.7)
	badge.nextLabel = Skin.CreateText(badge, "GameFontNormalSmall", BLUE[1], BLUE[2], BLUE[3])
	badge.nextLabel:SetPoint("BOTTOM", badge, "TOP", 0, 6)
	badge.nextLabel:SetText(L.NEXT_POINT)
	badge.found = Skin.Edges(badge, GOLD[1], GOLD[2], GOLD[3], 0.95)
	badges[node.id] = badge
	return badge
end

local function Catcher(node)
	local catcher = catchers[node.id]
	if catcher then return catcher end
	catcher = CreateFrame("Button", nil, overlay)
	catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	catcher.padRight, catcher.padRightWord = true, L.PAD_REMOVE_POINT
	local hover = catcher:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 0.18)
	catcher:SetScript("OnClick", function(self, mouse)
		if mouse == "RightButton" then
			if ns.PlanRemove(self.node) then Skin.Play("click") else Skin.Play("refuse") end
			return
		end
		local ok, why, need = ns.PlanAdd(self.node)
		if ok then return Skin.Play("click") end
		Skin.Play("refuse")
		ns.SayRefused(self.node, why, need)
	end)
	catcher:SetScript("OnEnter", function(self)
		ns.HoverTalent(self.node)
		local extra = { { L.SIM_TIP, BLUE[1], BLUE[2], BLUE[3] } }
		-- (the words of the rank the plan reaches, or yours; none yet: its first rank)
		if self.node.entry or self.node.spell then
			local ranks = ns.PlanRanks(ns.PlanStepsSeen())
			local rank = math.max(1, ranks[self.node.id] or 0, self.node.ranks or 0)
			Skin.ShowGameTip(self, { trait = self.node.entry, rank = rank, spell = self.node.spell }, "ANCHOR_RIGHT", extra)
		else
			Skin.ShowTip(self, extra, "ANCHOR_RIGHT")
		end
	end)
	catcher:SetScript("OnLeave", function(self)
		Skin.HideTip(self)
		ns.HoverTalent(nil)
	end)
	catchers[node.id] = catcher
	return catcher
end

-- The game's talent under the mouse, told to the calculator (its own clicks left alone).
local function Hook(button)
	if hooked[button] then return end
	hooked[button] = true
	button:HookScript("OnEnter", function(self)
		if simulating then return end
		local id = Clean(Safe(self.GetNodeID, self))
		local tree = ns.TalentTreeNow()
		if id and tree and tree.byId[id] then ns.HoverTalent(tree.byId[id]) end
	end)
	button:HookScript("OnLeave", function() if not simulating then ns.HoverTalent(nil) end end)
end

local function Found()
	local set = {}
	if searched ~= "" then
		for _, node in ipairs(ns.TalentsNaming(searched)) do set[node.id] = true end
	end
	return set
end

function ns.DrawOverlay()
	if not (overlay and frame and frame:IsShown()) then return end
	local tree = On() and ns.TalentTreeNow()
	if not tree then
		for _, badge in pairs(badges) do badge:Hide() end
		for _, catcher in pairs(catchers) do catcher:Hide() end
		return
	end
	local places = ns.PlanPlaces()
	local nextNode = ns.NextTalent()
	local found = Found()
	local settings = Settings() or {}
	local marks = settings.talentsMarks ~= false
	for _, node in ipairs(tree.order) do
		local button = ButtonFor(node)
		local badge, catcher = Badge(node), simulating and Catcher(node) or catchers[node.id]
		if button then
			Hook(button)
			local level = (button:GetFrameLevel() or 1) + 8
			badge:ClearAllPoints()
			badge:SetAllPoints(button)
			badge:SetFrameLevel(level)
			local place = places[node.id]
			local have = node.ranks or 0
			local planned = place and place.planned or 0
			badge.order:SetText(marks and place and place.first and ("#" .. place.first) or "")
			if (simulating or marks) and planned > have then
				badge.planned:SetText(planned .. "/" .. node.most)
			elseif simulating and planned > 0 then
				badge.planned:SetText(planned .. "/" .. node.most)
			else
				badge.planned:SetText("")
			end
			badge.done:SetShown(marks and planned > 0 and have >= planned)
			local isNext = marks and nextNode == node and not ns.viewLevel
			ShowEdges(badge.next, isNext)
			ShowEdges(badge.nextOuterEdges, isNext)
			badge.nextFill:SetShown(isNext)
			badge.nextLabel:SetShown(isNext)
			ShowEdges(badge.found, found[node.id] == true or pointed == node)
			badge:Show()
			if catcher then
				catcher:ClearAllPoints()
				catcher:SetAllPoints(button)
				catcher:SetFrameLevel(level + 1)
				catcher.node = node
				catcher:SetShown(simulating)
			end
		else
			badge:Hide()
			if catcher then catcher:Hide() end
		end
	end
end

-- The guard: what you are about to apply that the plan does not take, said over the game's Apply button.
local offPlan = {} -- (their names, for the tooltip of the guard)
local function Guard()
	if not (panel and frame and frame.ApplyButton) then return end
	local settings = Settings()
	local config = Clean(Safe(frame.GetConfigID, frame))
	local text
	wipe(offPlan)
	if settings and settings.talentsGuard ~= false and config and not simulating and ns.TalentTreeNow() and C_Traits then
		local staged = Clean(Safe(C_Traits.ConfigHasStagedChanges, config))
		if staged then
			-- (the rank about to be applied against the one in force: only the new points outside the plan)
			local ranks, applied = {}, {}
			for _, node in ipairs(ns.TalentTreeNow().nodes) do
				local info = Safe(C_Traits.GetNodeInfo, config, node.id)
				if type(info) == "table" then
					ranks[node.id] = Clean(info.currentRank) or Clean(info.ranksPurchased) or 0
					applied[node.id] = Clean(info.activeRank) or 0
				end
			end
			for _, entry in ipairs(ns.OffPlan(ranks) or {}) do
				if entry.have > (applied[entry.node.id] or 0) then offPlan[#offPlan + 1] = SpellName(entry.node) end
			end
			if #offPlan > 0 then
				local names = table.concat(offPlan, ", ", 1, math.min(#offPlan, GUARD_NAMES))
				if #offPlan > GUARD_NAMES then names = L.GUARD_MORE:format(names, #offPlan - GUARD_NAMES) end
				text = L.GUARD_OFF:format(names)
			end
		end
	end
	view.guard:SetText(text or "")
	view.guard:SetShown(text ~= nil)
	view.guardTip:SetShown(text ~= nil)
end

-- The calculator beside the window ----------------------------------------------------------------------------

local function Tag(tag)
	if tag == ns.TAG_READ then return Skin.Colorize(L.TAG_READ, "good") end
	if tag == ns.TAG_UNKNOWN then return Skin.Colorize(L.TAG_UNKNOWN, "muted") end
	return Skin.Colorize(L.TAG_CALC, "blue")
end

local function LineText(line)
	if line.now and line.after then
		return L.EFFECT_LINE:format(line.label, ns.FigureText(line.now, line.unit), Skin.Colorize(ns.FigureText(line.after, line.unit), "gold")) .. "  " .. Tag(line.tag)
	elseif line.after then
		local value = line.after[1] or 0
		return L.EFFECT_GAIN:format(line.label, Skin.Colorize((value >= 0 and "+" or "") .. ns.FigureText(line.after, line.unit), "gold")) .. "  " .. Tag(line.tag)
	end
	return line.label .. "  " .. Tag(ns.TAG_UNKNOWN)
end

-- What a talent does from one rank to another, as lines.
local function EffectLines(lines, node, from, to, caption)
	local effect = ns.TalentEffect(node, from, to)
	if not effect then return end
	lines[#lines + 1] = " "
	lines[#lines + 1] = Skin.Colorize(caption, "kicker")
	lines[#lines + 1] = effect.change.text .. "  " .. Tag(ns.TAG_READ)
	for _, spell in ipairs(effect.spells) do
		for _, line in ipairs(spell.lines) do lines[#lines + 1] = Skin.Colorize(spell.name, "text") .. U.SEPARATOR .. LineText(line) end
		if #spell.lines == 0 then lines[#lines + 1] = Skin.Colorize(spell.name, "text") .. U.SEPARATOR .. Skin.Colorize(L.EFFECT_NAMED, "muted") end
	end
end

-- Why a point cannot go to a talent, in words (rows: the plan's points by row).
local function RefusalText(node, why, need, rows)
	if why == "gate" then return L.GATE_NEED:format(ns.GateNeed(node, rows), (ns.TalentTreeNow().names[node.branch] or "")) end
	if why == "arrow" and need then return L.GATE_ARROW:format(SpellName(need)) end
	if why == "most" then return L.GATE_MOST end
	if why == "full" then return L.GATE_FULL end
	return nil
end

local function WhyClosed(node, ranks, rows, count)
	local ok, why, need = ns.PlanAllowed(node, ranks, rows, count)
	if ok or why == "full" then return nil end
	return RefusalText(node, why, need, rows)
end

local function DrawEffects(lines)
	local node = hovered
	local steps = ns.PlanStepsSeen()
	local planned = ns.PlanRanks(steps)
	if not node then
		local nextNode, rank, level = ns.NextTalent()
		-- (a controller never hovers the game's tree: no hint to hover it)
		if not nextNode then
			if not U.UsingPad() then lines[#lines + 1] = Skin.Colorize(L.EFFECTS_HINT, "soft") end
			return
		end
		lines[#lines + 1] = Skin.Colorize(L.EFFECTS_NEXT:format(level), "kicker")
		node = nextNode
		lines[#lines + 1] = ("|T%s:18|t  %s  %s"):format(SpellIcon(node), Skin.Colorize(SpellName(node), "gold"), Skin.Colorize(L.RANK_OF:format(rank, node.most), "muted"))
		EffectLines(lines, node, rank - 1, rank, L.EFFECTS_THIS_POINT)
		if not U.UsingPad() then
			lines[#lines + 1] = " "
			lines[#lines + 1] = Skin.Colorize(L.EFFECTS_HINT, "muted")
		end
		return
	end
	local have, plan = node.ranks or 0, planned[node.id] or 0
	lines[#lines + 1] = ("|T%s:18|t  %s"):format(SpellIcon(node), Skin.Colorize(SpellName(node), "gold"))
	local rankLine = L.RANK_YOURS:format(have, node.most)
	if plan ~= have then rankLine = rankLine .. U.SEPARATOR .. Skin.Colorize(L.RANK_PLAN:format(plan, node.most), "blue") end
	lines[#lines + 1] = Skin.Colorize(rankLine, "muted")
	if have < node.most then
		EffectLines(lines, node, have, have + 1, L.EFFECTS_ONE_MORE)
		if node.most > have + 1 then EffectLines(lines, node, have, node.most, L.EFFECTS_AT_MOST:format(node.most)) end
	else
		local words = ns.TalentText(node, node.most)
		if words then
			lines[#lines + 1] = " "
			lines[#lines + 1] = Skin.Colorize(L.EFFECTS_FULL, "kicker")
			lines[#lines + 1] = words
		end
	end
	if plan ~= have and plan ~= have + 1 and plan ~= node.most then EffectLines(lines, node, have, plan, L.EFFECTS_WITH_PLAN:format(plan)) end
	local ranks, rows = ns.PlanRanks(steps)
	local why = WhyClosed(node, ranks, rows, #steps)
	if why then
		lines[#lines + 1] = " "
		lines[#lines + 1] = Skin.Colorize(why, "warn")
	end
end

local function SheetLines(lines, fromRanks, toRanks, emptyText)
	local sheet = ns.BuildSheet(fromRanks, toRanks)
	if not sheet or (#sheet.spells == 0 and #sheet.talents == 0) then
		lines[#lines + 1] = Skin.Colorize(emptyText, "soft")
		return
	end
	if #sheet.spells > 0 then
		lines[#lines + 1] = Skin.Colorize(L.SHEET_SPELLS, "kicker")
		for _, spell in ipairs(sheet.spells) do
			lines[#lines + 1] = ("|T%s:16|t  %s"):format(U.SpellIcon(spell.id) or 134400, Skin.Colorize(spell.name, "gold"))
			for _, line in ipairs(spell.lines) do lines[#lines + 1] = "    " .. LineText(line) end
		end
		lines[#lines + 1] = " "
	end
	lines[#lines + 1] = Skin.Colorize(L.SHEET_TALENTS, "kicker")
	for _, entry in ipairs(sheet.talents) do
		local role = entry.to > entry.from and "good" or "bad"
		lines[#lines + 1] = Skin.Colorize(SpellName(entry.node), "text") .. "  " .. Skin.Colorize(entry.from .. " → " .. entry.to, role)
		if entry.change and not entry.named then lines[#lines + 1] = Skin.Colorize("    " .. entry.change.text, "soft") end
	end
end

local function DrawBuild(lines)
	local steps = ns.PlanStepsSeen()
	lines[#lines + 1] = Skin.Colorize(L.BUILD_HEAD:format(#steps, ns.viewLevel or ns.TALENT_LAST_LEVEL), "soft")
	lines[#lines + 1] = " "
	SheetLines(lines, ns.YourRanks(), (ns.PlanRanks(steps)), L.BUILD_SAME)
end

local function DrawCompare(lines)
	local chosen
	for _, choice in ipairs(ns.CompareChoices()) do
		if choice.key == compareWith then chosen = choice end
	end
	if not chosen then
		compareWith = "yours"
		return DrawCompare(lines)
	end
	local mine = ns.PlanRanks(ns.PlanStepsSeen())
	local list, back, add = ns.CompareRanks(chosen.ranks, mine)
	lines[#lines + 1] = Skin.Colorize(L.COMPARE_HEAD:format(chosen.label, ns.CurrentPlan().name), "soft")
	if #list == 0 then
		lines[#lines + 1] = " "
		lines[#lines + 1] = Skin.Colorize(L.COMPARE_SAME, "good")
		return
	end
	lines[#lines + 1] = Skin.Colorize(L.COMPARE_MOVES:format(back, add), "gold")
	lines[#lines + 1] = " "
	for _, entry in ipairs(list) do
		local role = entry.b > entry.a and "good" or "bad"
		lines[#lines + 1] = Skin.Colorize(SpellName(entry.node), "text") .. "  " .. Skin.Colorize(entry.a .. " → " .. entry.b, role)
	end
	lines[#lines + 1] = " "
	SheetLines(lines, chosen.ranks, mine, L.BUILD_SAME)
end

local function DrawPlans(lines)
	local plan = ns.CurrentPlan()
	lines[#lines + 1] = Skin.Colorize(plan.name, "gold")
	local tied = ns.PlanTiedTo()
	if tied then lines[#lines + 1] = Skin.Colorize(L.PLAN_TIED:format(tied), "blue") end
	lines[#lines + 1] = Skin.Colorize(L.PLAN_POINTS:format(#ns.PlanSteps(), ns.TALENT_MOST), "soft")
	lines[#lines + 1] = " "
	lines[#lines + 1] = plan.note ~= "" and plan.note or Skin.Colorize(L.PLAN_NO_NOTE, "muted")
end

local function DrawShare(lines)
	lines[#lines + 1] = Skin.Colorize(L.SHARE_HELP, "soft")
	if ns.inspected then
		lines[#lines + 1] = " "
		lines[#lines + 1] = Skin.Colorize(L.SHARE_INSPECTED:format(ns.inspected.name), "blue")
	end
end

-- A point moved in the order (a row dragged, or its arrows): refused in words when the rules would break.
local function MovePoint(from, to)
	local ok, node, why, need, rows = ns.PlanMove(from, to)
	if ok or not node then return ok end
	local reason = RefusalText(node, why, need, rows)
	ns.SayText(L.MOVE_REFUSED:format(SpellName(node), reason or ""))
	return false
end

-- The place a dragged row would go to, from the cursor's height (1 to the plan's points).
local function DropIndex()
	local scale = view.content:GetEffectiveScale()
	local _, y = GetCursorPosition()
	local top = view.content:GetTop()
	if not (top and scale and scale > 0) then return nil end
	local index = math.floor((top - y / scale) / ROW) + 1
	return math.max(1, math.min(#ns.PlanSteps(), index))
end

-- The arrows on the row under the mouse, or in the pad's focus (the row or one of its arrows: U.Hovered says both),
-- the rank and the tick meanwhile hidden.
local function Arrows(row, on)
	row.up:SetShown(on and row.index > 1)
	row.down:SetShown(on and row.index < #ns.PlanSteps())
	row.rank:SetShown(not on)
	if on then row.done:Hide() else row.done:SetShown(row.taken and true or false) end
end

local function OrderRow(index)
	local row = view.orderRows[index]
	if row then return row end
	row = CreateFrame("Button", nil, view.content)
	row:SetHeight(ROW - 2)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	row.bar = row:CreateTexture(nil, "ARTWORK")
	row.bar:SetPoint("TOPLEFT")
	row.bar:SetPoint("BOTTOMLEFT")
	row.bar:SetWidth(3)
	row.bar:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 1)
	row.level = Skin.Text(row, "GameFontHighlightSmall", "muted")
	row.level:SetPoint("LEFT", row, "LEFT", 8, 0)
	row.level:SetWidth(54)
	row.level:SetJustifyH("LEFT")
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(18, 18)
	row.icon:SetPoint("LEFT", row.level, "RIGHT", 4, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.name = Skin.Text(row, "GameFontHighlightSmall", "text")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
	row.name:SetPoint("RIGHT", row, "RIGHT", -46, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.rank = Skin.Text(row, "GameFontHighlightSmall", "soft")
	row.rank:SetPoint("RIGHT", row, "RIGHT", -22, 0)
	row.done = Skin.Glyph(row, "check", 12)
	row.done:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	row.done:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	if Skin.GameWindows() then Skin.HoverTint(hover) else hover:SetColorTexture(1, 1, 1, Skin.HOVER) end
	-- Moved: dragged to another place, or one place up or down with its arrows.
	row.up = Skin.GlyphButton(row, "up", 10, L.MOVE_UP, function(self) MovePoint(self:GetParent().index, self:GetParent().index - 1) end)
	row.up:SetPoint("RIGHT", row, "RIGHT", -22, 0)
	row.down = Skin.GlyphButton(row, "down", 10, L.MOVE_DOWN, function(self) MovePoint(self:GetParent().index, self:GetParent().index + 1) end)
	row.down:SetPoint("RIGHT", row, "RIGHT", -2, 0)
	for _, arrow in ipairs({ row.up, row.down }) do
		arrow:Hide()
		arrow:HookScript("OnLeave", function(self)
			local parent = self:GetParent()
			if not U.Hovered(parent) then Arrows(parent, false) end
		end)
	end
	row:RegisterForDrag("LeftButton")
	row:SetScript("OnDragStart", function(self)
		view.dragFrom = self.index
		view.dropLine:Show()
		view.dropLine:SetScript("OnUpdate", function(line)
			local to = DropIndex()
			if not to then return end
			line:ClearAllPoints()
			local edge = to > view.dragFrom and to or to - 1
			line:SetPoint("TOPLEFT", view.content, "TOPLEFT", 0, -edge * ROW + 1)
			line:SetPoint("RIGHT", view.content, "RIGHT", 0, 0)
		end)
	end)
	row:SetScript("OnDragStop", function()
		local from, to = view.dragFrom, DropIndex()
		view.dragFrom = nil
		view.dropLine:SetScript("OnUpdate", nil)
		view.dropLine:Hide()
		if from and to and from ~= to then MovePoint(from, to) end
	end)
	row:SetScript("OnEnter", function(self)
		pointed = self.node
		Arrows(self, true)
		ns.DrawOverlay()
		Skin.ShowTip(self, { U.UsingPad() and L.MOVE_HINT_PAD or L.MOVE_HINT }, "ANCHOR_RIGHT")
	end)
	row:SetScript("OnLeave", function(self)
		pointed = nil
		if not (U.Hovered(self.up) or U.Hovered(self.down)) then Arrows(self, false) end
		Skin.HideTip(self)
		ns.DrawOverlay()
	end)
	view.orderRows[index] = row
	return row
end

-- The plan's points in the order to take them: level, talent, rank; taken ticked and quiet, the next one lit.
local function DrawOrder()
	local tree = ns.TalentTreeNow()
	local steps = ns.PlanSteps()
	local _, _, _, nextIndex = ns.NextTalent()
	local seen = {}
	for index, id in ipairs(steps) do
		local node = tree.byId[id]
		local row = OrderRow(index)
		seen[id] = (seen[id] or 0) + 1
		local rank = seen[id]
		local taken = rank <= (node.ranks or 0)
		local isNext = index == nextIndex
		local beyond = ns.viewLevel and index > ns.PointsAt(ns.viewLevel)
		row.node, row.index, row.taken = node, index, taken
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", view.content, "TOPLEFT", 0, -(index - 1) * ROW)
		row:SetPoint("RIGHT", view.content, "RIGHT", 0, 0)
		row.level:SetText(L.ORDER_LEVEL:format(ns.TALENT_FIRST_LEVEL + index - 1))
		row.icon:SetTexture(SpellIcon(node))
		row.icon:SetDesaturated(taken)
		row.name:SetText(SpellName(node))
		row.rank:SetText(rank .. "/" .. node.most)
		row.done:SetShown(taken)
		Arrows(row, U.Hovered(row))
		-- (the game look: the next one on the game's chosen row, no bar of Wanderer's beside it, no stripes)
		local game = Skin.GameWindows()
		row.bar:SetShown(isNext and not game)
		if isNext then
			if game then Skin.ChosenTint(row.ground) else row.ground:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 0.16) end
			row.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		elseif game then
			row.ground:SetColorTexture(0, 0, 0, 0)
			local c = Skin.COLORS[taken and "muted" or "text"]
			row.name:SetTextColor(c[1], c[2], c[3])
		else
			row.ground:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.025 or 0)
			local c = Skin.COLORS[taken and "muted" or "text"]
			row.name:SetTextColor(c[1], c[2], c[3])
		end
		-- (beyond the viewed level: dimmed, still readable)
		row:SetAlpha(beyond and 0.6 or 1)
		row:Show()
	end
	for index = #steps + 1, #view.orderRows do view.orderRows[index]:Hide() end
	view.orderHeight = #steps * ROW
	-- (the next point brought into sight when the next one changed)
	if nextIndex and view.orderNext ~= nextIndex then
		view.orderNext = nextIndex
		view.scrollTo = math.max(0, (nextIndex - 3) * ROW)
	end
end

local TABS = { effects = DrawEffects, build = DrawBuild, compare = DrawCompare, plans = DrawPlans, share = DrawShare }

-- The page of the tab shown: its buttons on as many lines as they need at the foot, the page down to them, its words
-- measured for their width. inner: the panel's inner width, when it changed.
local function FitPage(inner)
	if not (view and view.body) then return end
	view.inner = inner or view.inner
	local row = view.rows[tab]
	if row.buttons then row:SetHeight(Skin.Flow(row, row.buttons, 0, 0, view.inner, 6, 6)) end
	view.scroll:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT", 0, 8)
	local words = view.body:IsShown()
	if words then view.body:SetHeight(math.max(20, U.Measure(view.body, "GetStringHeight", 20))) end
	view.scroll:SetTotal(words and view.body:GetHeight() or view.orderHeight or 0)
end

function ns.DrawTalentPanel()
	if not (panel and panel:IsShown()) then return end
	local lines = {}
	local rows = false
	if InFight() then
		lines[1] = Skin.Colorize(L.TALENTS_FIGHT, "muted")
	elseif not ns.TalentTreeNow() then
		lines[1] = Skin.Colorize(L.PLAN_NONE, "muted")
	elseif tab == "order" then
		if #ns.PlanSteps() == 0 then
			lines[1] = Skin.Colorize(L.ORDER_EMPTY, "soft")
		else
			rows = true
			DrawOrder()
		end
	else
		TABS[tab](lines)
	end
	if not rows then
		for _, row in ipairs(view.orderRows) do row:Hide() end
	end
	view.body:SetShown(not rows)
	view.body:SetText(rows and "" or table.concat(lines, "\n"))
	-- The rows over the tabs.
	view.plans:Refresh()
	view.undo:SetAlpha(ns.CanUndo() and 1 or 0.35)
	view.redo:SetAlpha(ns.CanRedo() and 1 or 0.35)
	local level = ns.viewLevel or ns.TALENT_LAST_LEVEL
	view.level:SetText(L.LEVEL_SEEN:format(level, ns.PointsAt(level)))
	view.sim:SetText(simulating and L.SIM_STOP or L.SIM_START)
	for key, row in pairs(view.rows) do row:SetShown(key == tab) end
	view.compareBox:Refresh()
	view.inspect:SetEnabled(ns.inspected ~= nil)
	view.tie:SetText(ns.PlanTiedTo() and L.PLAN_UNTIE or L.PLAN_TIE)
	view.honesty:SetText(L.DATA_HONESTY)
	FitPage()
	if rows and view.scrollTo then
		view.scroll:ScrollTo(view.scrollTo)
		view.scrollTo = nil
	end
end

-- (the guard with the rest: it stands on the game's window, the calculator open or not)
local function DrawAll()
	ns.DrawOverlay()
	ns.DrawTalentPanel()
	Guard()
end
ns.DrawTalentsEverywhere = DrawAll

function ns.HoverTalent(node)
	hovered = node
	if tab ~= "effects" and tab ~= "order" and node then
		tab = "effects"
		view.tabs:Select(tab)
	end
	ns.DrawTalentPanel()
	-- (the characteristics beside the tree, TalentStats.lua)
	if ns.StatsHover then ns.StatsHover(node) end
end

-- The level's row under another piece (the refusal said for a moment pushes it down, never written over it).
local function LevelUnder(piece, gap)
	view.levelRow:ClearAllPoints()
	view.levelRow:SetPoint("TOPLEFT", piece, "BOTTOMLEFT", 0, -gap)
	view.levelRow:SetPoint("RIGHT", panel, "RIGHT", -panel.margin, 0)
	FitPage()
end

-- A line said a few seconds under the button that simulates.
function ns.SayText(text)
	if not (view and text) then return end
	view.said:SetText(text)
	view.said:Show()
	LevelUnder(view.said, 6)
	C_Timer.After(4, function()
		if view.said:GetText() ~= text then return end
		view.said:Hide()
		LevelUnder(view.sim, 10)
	end)
end

function ns.SayRefused(node, why, need)
	if not view then return end
	if not ns.TalentTreeNow() then return end
	local _, rows = ns.PlanRanks(ns.PlanSteps())
	ns.SayText(RefusalText(node, why, need, rows))
end

local function SetSimulating(on)
	simulating = on and not InFight() or false
	if not simulating then hovered = nil end
	DrawAll()
end
ns.SetSimulating = SetSimulating

local function Import()
	-- (the plan shown when it was asked, never another spec's)
	local plan = ns.CurrentPlan()
	Skin.AskText(L.IMPORT_ASK, "", function(text)
		if ns.CurrentPlan() ~= plan then return end
		local steps, why = ns.ReadPlanCode(text)
		if not steps then
			W.Print(why == "class" and L.IMPORT_CLASS or L.IMPORT_BAD)
			return
		end
		ns.SetPlanSteps(steps)
		W.Print(L.IMPORT_DONE:format(#steps))
	end, 400)
end

-- (the game look, no game's bar over the game's talents: a panel beside them level with their top)
function ns.LevelWithTalents(window)
	if not window.gameArt then return end
	local points = U.Points(window)
	for _, point in ipairs(points) do
		if point[1]:find("^TOP") then point[5] = (point[5] or 0) - Skin.GAME_BAR end
	end
	U.PutPoints(window, points)
end

-- The panel opens beside the game's window, on the side the screen leaves room for.
local function ShowPanel() panel:Open(_G.PlayerSpellsFrame) end

local function MakePanel()
	panel = Skin.Window({ name = "WandererTrainingTalentPanel", kind = "sheet", parent = _G.PlayerSpellsFrame, title = L.CALC_TITLE,
		settings = "module:training#TRAINING_TALENTSPANEL", help = L.CALC_HELP, helpPad = L.CALC_HELP_PAD, sounds = false, gap = 6, beside = { still = true },
		-- (a controller: it starts on Simulate, and the right button closes the game's talents, this panel goes with them)
		pad = { takes = true, closeBinding = "TOGGLETALENTS" },
		key = "talentPanel", still = "height", width = PANEL_WIDTH, height = 600, minWidth = 380, maxWidth = 580,
		onClose = function(self)
			ns.KeepSetting("talentsPanel", false)
			SetSimulating(false)
			self:Hide()
		end,
		Place = function(self, owner)
			self.super.Place(self, owner)
			ns.LevelWithTalents(self)
		end,
		-- (a child of its window shows at its scale: none of its own)
		Resized = function(self)
			self:SetScale(1)
			self.super.Resized(self)
		end,
		Layout = function(self, width)
			if not (view and view.tabs) then return end
			local inner = width - self.margin * 2
			-- (six tabs in a narrow panel, in ten languages: they come closer, inside it)
			view.tabs.fit = inner
			view.tabs:Layout()
			view.body:SetWidth(inner)
			FitPage(inner)
		end,
		Build = function(self)
			local title, margin = self.title, self.margin
			-- (the game look beside the game's window, no game's bar over it: the cross in its corner, the cog left of it)
			if Skin.GameWindows() and not self.gameArt and self.cog and self.closeButton then
				self.cog:ClearAllPoints()
				self.cog:SetPoint("RIGHT", self.closeButton, "LEFT", -2, 0)
			end
			view = { inner = self:GetWidth() - margin * 2 }
			-- The plan shown, undo and done again.
			view.plans = Skin.Dropdown(self, function()
				local list = {}
				for index, plan in ipairs(ns.PlanStore().list) do list[#list + 1] = { id = index, label = plan.name } end
				return list
			end, function() return ns.PlanStore().chosen end, function(index) ns.ChoosePlan(index) end, nil, 150, Skin.GameWindows() and 200 or 270, L.PLAN_CHOOSE_DESC)
			-- (the game look: the name in the game's bar, the plan on the line of the cog)
			if Skin.GameWindows() then view.plans:SetPoint("LEFT", self, "TOPLEFT", margin, -14)
			else view.plans:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12) end
			view.undo = Skin.GlyphButton(self, "undo", 14, L.UNDO, function() ns.PlanUndo() end)
			view.undo:SetPoint("LEFT", view.plans, "RIGHT", 8, 0)
			view.redo = Skin.GlyphButton(self, "undo", 14, L.REDO, function() ns.PlanRedo() end)
			view.redo:SetPoint("LEFT", view.undo, "RIGHT", 2, 0)
			view.redo.glyph:SetTexCoord(2 / 16, 1 / 16, 0, 1)
			-- Simulate.
			-- (a controller cannot reach the game's tree under the overlay: Training's own planner instead)
			view.sim = Skin.Button(self, L.SIM_START, function()
				if U.UsingPad() then return ns.ShowOwnTalents() end
				SetSimulating(not simulating)
			end, "main")
			view.sim:SetPoint("TOPLEFT", view.plans, "BOTTOMLEFT", 0, -10)
			view.sim:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			view.sim.padFirst = true
			Skin.Tooltip(view.sim, function() return U.UsingPad() and L.SIM_DESC_PAD or L.SIM_DESC end)
			-- The level seen: arrows and the wheel.
			local levelRow = CreateFrame("Frame", nil, self)
			view.levelRow = levelRow
			levelRow:SetHeight(22)
			levelRow:SetPoint("TOPLEFT", view.sim, "BOTTOMLEFT", 0, -10)
			levelRow:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			local function Step(by) ns.SetViewLevel((ns.viewLevel or ns.TALENT_LAST_LEVEL) + by) end
			local down = Skin.GlyphButton(levelRow, "minus", 12, function() return U.UsingPad() and L.LEVEL_DOWN_PAD or L.LEVEL_DOWN end,
				function() Step(IsShiftKeyDown() and -10 or -1) end)
			down:SetPoint("LEFT")
			view.level = Skin.Text(levelRow, "GameFontHighlightSmall", "text")
			view.level:SetPoint("LEFT", down, "RIGHT", 6, 0)
			local up = Skin.GlyphButton(levelRow, "plus", 12, function() return U.UsingPad() and L.LEVEL_UP_PAD or L.LEVEL_UP end,
				function() Step(IsShiftKeyDown() and 10 or 1) end)
			up:SetPoint("LEFT", view.level, "RIGHT", 6, 0)
			-- (a controller has no Shift here: its left button jumps ten levels)
			down.padAlt, down.padAltWord = function() Step(-10) end, L.PAD_TEN_LEVELS
			up.padAlt, up.padAltWord = function() Step(10) end, L.PAD_TEN_LEVELS
			levelRow:EnableMouseWheel(true)
			levelRow:SetScript("OnMouseWheel", function(_, delta) Step(delta > 0 and 1 or -1) end)
			Skin.Tooltip(levelRow, L.LEVEL_DESC)
			-- The search.
			view.search = Skin.CreateInput(self, nil, 40, { hint = L.SEARCH_HINT, onChange = function(box)
				searched = box:GetText() or ""
				ns.DrawOverlay()
				ns.DrawTalentPanel()
			end })
			view.search:SetPoint("TOPLEFT", levelRow, "BOTTOMLEFT", 0, -8)
			view.search:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			-- The pages.
			view.tabs = Skin.Tabs(self, {
				{ "order", L.TAB_ORDER }, { "effects", L.TAB_EFFECTS }, { "build", L.TAB_BUILD }, { "compare", L.TAB_COMPARE }, { "plans", L.TAB_PLANS }, { "share", L.SHARE },
			}, function(key)
				tab = key
				ns.DrawTalentPanel()
			end)
			view.tabs:SetPoint("TOPLEFT", view.search, "BOTTOMLEFT", 0, -12)
			-- (six tabs in a narrow self, in ten languages: they come closer, inside it)
			view.tabs.fit = view.inner
			view.tabs:Layout()
			view.tabs:Select(tab)
			local rule = Skin.Rule(self)
			if Skin.GameWindows() then Skin.GameAtlas(rule, "Options_HorizontalDivider") end
			-- (the game look: the game's tabs stand on it)
			rule:SetPoint("TOPLEFT", view.tabs, "BOTTOMLEFT", 0, Skin.GameWindows() and 0 or -2)
			rule:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			-- Each page's buttons, at the foot, on as many lines as they need (FitPage).
			view.rows = {}
			local function Row(key)
				local row = CreateFrame("Frame", nil, self)
				row:SetHeight(1)
				row:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin + 18)
				row:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
				view.rows[key] = row
				return row
			end
			local build = Row("build")
			build.buttons = {
				Skin.SmallButton(build, L.PLAN_FROM_YOURS, function() ns.PlanFromYours() end, L.PLAN_FROM_YOURS_DESC),
				Skin.SmallButton(build, L.PLAN_CLEAR, function()
					local plan = ns.CurrentPlan()
					Skin.Ask(L.PLAN_CLEAR_ASK, function() ns.PlanClear(plan) end)
				end),
			}
			local compare = Row("compare")
			compare:SetHeight(24)
			view.compareBox = Skin.Dropdown(compare, function()
				local list = {}
				for _, choice in ipairs(ns.CompareChoices()) do list[#list + 1] = { id = choice.key, label = choice.label } end
				return list
			end, function() return compareWith end, function(key)
				compareWith = key
				ns.DrawTalentPanel()
			end, nil, 160, 260, L.COMPARE_DESC)
			view.compareBox:SetHeight(22)
			view.compareBox:SetPoint("LEFT", compare, "LEFT")
			local plans = Row("plans")
			view.tie = Skin.SmallButton(plans, L.PLAN_TIE, function() ns.TiePlanToSpec(not ns.PlanTiedTo()) end, L.PLAN_TIE_DESC)
			-- (each question keeps the plan it was asked about: another may be chosen before the answer)
			plans.buttons = {
				Skin.SmallButton(plans, L.PLAN_NEW, function() Skin.AskText(L.PLAN_NEW_ASK, "", function(name) ns.NewPlan(name, false) end, 40, true) end),
				Skin.SmallButton(plans, L.COPY, function() ns.NewPlan(L.PLAN_COPY_NAME:format(ns.CurrentPlan().name), true) end),
				Skin.SmallButton(plans, L.RENAME, function()
					local plan = ns.CurrentPlan()
					Skin.AskText(L.PLAN_RENAME_ASK, plan.name, function(name) ns.RenamePlan(name, plan) end, 40)
				end),
				Skin.SmallButton(plans, L.PLAN_NOTE, function()
					local plan = ns.CurrentPlan()
					Skin.AskText(L.PLAN_NOTE_ASK, plan.note, function(note) ns.SetPlanNote(note, plan) end, 200, true)
				end),
				view.tie,
				Skin.SmallButton(plans, L.DELETE, function()
					local plan = ns.CurrentPlan()
					Skin.Ask(L.PLAN_DELETE_ASK:format(plan.name), function() ns.DeletePlan(plan) end)
				end),
			}
			local share = Row("share")
			view.inspect = Skin.SmallButton(share, L.SHARE_COPY_INSPECTED, function()
				if not ns.inspected then return end
				ns.SetPlanSteps(ns.StepsFromRanks(ns.inspected.ranks))
			end, L.SHARE_COPY_INSPECTED_DESC)
			share.buttons = {
				Skin.SmallButton(share, L.SHARE_CODE, function() Skin.ShowCopy(L.SHARE_CODE_SAY, ns.PlanCode() or "") end),
				Skin.SmallButton(share, L.SHARE_WOWHEAD, function() Skin.ShowCopy(L.SHARE_WOWHEAD_SAY, ns.PlanWowhead() or "") end),
				Skin.SmallButton(share, L.IMPORT, Import, L.SHARE_IMPORT_DESC), view.inspect,
			}
			Row("effects")
			Row("order")
			-- Where the figures come from, at the very foot.
			view.honesty = Skin.Text(self, "GameTooltipTextSmall", "muted")
			view.honesty:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin)
			view.honesty:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			view.honesty:SetJustifyH("LEFT")
			-- The page itself, scrolled (a notch: two rows of the order).
			view.scroll = Skin.Scroller(self, { step = 2 * ROW })
			view.scroll:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -10)
			view.content = view.scroll.canvas
			view.body = Skin.Text(view.content, "GameTooltipText", "text")
			view.body:SetPoint("TOPLEFT")
			view.body:SetWidth(view.inner)
			view.body:SetJustifyH("LEFT")
			view.body:SetJustifyV("TOP")
			view.body:SetSpacing(3)
			view.orderRows = {}
			-- (where a dragged row would go: a thin blue line between two rows)
			view.dropLine = CreateFrame("Frame", nil, view.content)
			view.dropLine:SetHeight(2)
			view.dropLine:SetFrameLevel(view.content:GetFrameLevel() + 5)
			view.dropLine.fill = view.dropLine:CreateTexture(nil, "OVERLAY")
			view.dropLine.fill:SetAllPoints()
			view.dropLine.fill:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 0.9)
			view.dropLine:Hide()
			-- A refusal said for a moment, under the simulate button.
			view.said = Skin.Text(self, "GameFontHighlightSmall", "warn")
			view.said:SetPoint("TOPLEFT", view.sim, "BOTTOMLEFT", 0, -2)
			view.said:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			view.said:SetJustifyH("LEFT")
			view.said:Hide()
			-- The guard, over the game's Apply button.
			view.guard = Skin.Text(frame, "GameFontHighlightSmall", "warn")
			if frame.ApplyButton then view.guard:SetPoint("BOTTOM", frame.ApplyButton, "TOP", 0, 6) end
			view.guard:SetWidth(360)
			view.guard:Hide()
			-- (all of them, whole, under the mouse)
			view.guardTip = CreateFrame("Frame", nil, frame)
			view.guardTip:SetAllPoints(view.guard)
			view.guardTip:Hide()
			Skin.Tooltip(view.guardTip, function() return L.GUARD_OFF:format(table.concat(offPlan, ", ")) end, "ANCHOR_TOP")
			self:HookScript("OnShow", function() ns.DrawTalentPanel() end)
			self:HookScript("OnHide", function() if simulating then SetSimulating(false) end end)
		end })
	panel:HookScript("OnShow", function(self) self:SetScale(1) end)
end

-- The two buttons on the game's window: the calculator, simulate.
local function MakeButtons()
	local open = Skin.GameButton(frame, nil, L.CALC_BUTTON, function()
		ns.KeepSetting("talentsPanel", true)
		if panel:IsShown() then return Skin.Front(panel) end
		ShowPanel()
	end, L.CALC_BUTTON_DESC)
	if frame.SearchBox then
		open:SetPoint("RIGHT", frame.SearchBox, "LEFT", -18, 0)
	else
		open:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -20)
	end
	open:SetFrameLevel((frame.SearchBox and frame.SearchBox:GetFrameLevel() or frame:GetFrameLevel()) + 1)
	frame.wandererCalc = open
end

-- Training turned on or off while the game's window is there: its pieces follow.
local refreshPanel
function ns.RefreshTalentPanel() if refreshPanel then refreshPanel() end end

-- Attached once the game's talent window exists.
function ns.AttachTalents()
	if overlay then return end
	frame = Talents()
	if not frame then return end
	overlay = CreateFrame("Frame", nil, frame)
	overlay:SetAllPoints(frame)
	overlay:SetFrameLevel(frame:GetFrameLevel() + 1)
	MakePanel()
	MakeButtons()
	local function Shown()
		-- (turned off: nothing of Training on the game's window, its button neither)
		frame.wandererCalc:SetShown(On())
		if not On() then return panel:Hide() end
		local settings = Settings()
		if settings.talentsPanel ~= false then ShowPanel() end
		C_Timer.After(0, DrawAll)
	end
	frame:HookScript("OnShow", Shown)
	refreshPanel = function()
		if frame:IsShown() then Shown() end
		DrawAll()
	end
	frame:HookScript("OnHide", function()
		SetSimulating(false)
		panel:Hide()
	end)
	-- The game redraws its buttons (a point staged, a tab): ours follow.
	-- (the tree read again only when its ranks may have moved: a point staged, another specialization)
	for method, reread in pairs({ UpdateConfigButtonsState = true, SetConfigID = true, LoadTalentTreeInternal = false }) do
		if type(frame[method]) == "function" then
			hooksecurefunc(frame, method, function()
				if reread then ns.ForgetTalentTree() end
				C_Timer.After(0, DrawAll)
			end)
		end
	end
	ns.OnPlanChanged(DrawAll)
	if ns.AttachStats then ns.AttachStats(frame) end
	if frame:IsShown() then Shown() end
end

-- Opens the game's talent window with the calculator (out of a fight); false when it cannot.
-- (a controller on: never from here, the game's panels opened by an addon cost it its interact target)
function ns.OpenTalentCalculator()
	if InFight() or U.UsingPad() then return false end
	local util = _G.PlayerSpellsUtil
	if not (util and util.OpenToClassTalentsTab) then return false end
	local ok = pcall(util.OpenToClassTalentsTab)
	if not ok then return false end
	ns.AttachTalents()
	-- (the game may keep its talent window closed: too young a character; Training's own window then)
	if not (panel and frame and frame:IsVisible()) then return false end
	ns.KeepSetting("talentsPanel", true)
	ShowPanel()
	return true
end

function ns.TalentPanelEvent(event)
	if event == "PLAYER_REGEN_DISABLED" then
		if simulating then SetSimulating(false) end
		return DrawAll()
	end
	if event == "PLAYER_REGEN_ENABLED" then return DrawAll() end
	if event == "SPELLS_CHANGED" then ns.ForgetBook() end
	if frame and frame:IsShown() then C_Timer.After(0, DrawAll) end
end

-- What the calculator sees, written for a look after a /reload (/wtraining talents dump): the tree, each talent's
-- words and what they are read as, the game's window and its buttons.
function ns.TalentsDump()
	local dump = { when = date and date("%Y-%m-%d %H:%M") or "", build = Clean(Safe(_G.GetBuildInfo)), nodes = {} }
	ns.ForgetTalentTree()
	ns.ForgetTalentTexts()
	local tree = ns.TalentTreeNow()
	dump.tree = tree and #tree.order or 0
	dump.traitEntry = (C_TooltipInfo and C_TooltipInfo.GetTraitEntry) and true or false
	dump.window = Talents() ~= nil
	local found = 0
	for _, node in ipairs(tree and tree.order or {}) do
		local button = ButtonFor(node)
		if button then found = found + 1 end
		local words = ns.TalentText(node, node.most)
		local touched = {}
		for _, spell in ipairs(ns.SpellsTouched(node)) do touched[#touched + 1] = spell.name end
		dump.nodes[#dump.nodes + 1] = { id = node.id, entry = node.entry, spell = node.spell, name = SpellName(node), branch = node.branch,
			tier = node.tier, column = node.column, ranks = node.ranks, most = node.most, words = words, kind = words and ns.ChangeKind(words),
			touched = table.concat(touched, ", "), button = button ~= nil }
	end
	dump.buttons = found
	ns.DB().talentsDump = dump
	W.Print(L.DUMP_DONE:format(dump.tree, found))
end

-- A page of the calculator shown (its tab chosen).
function ns.ShowTalentTab(key)
	if not (view and (TABS[key] or key == "order")) then return end
	tab = key
	view.tabs:Select(key)
	ns.DrawTalentPanel()
end
