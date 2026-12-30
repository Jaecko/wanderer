local _, ns = ...
local L = ns.L

-- Your talents planned, in Training's own window: the three branches of your class side by side as the game's
-- talent window draws them, read from the game itself (TalentPlan.lua has the rules and the plans). A click adds
-- the next point to a talent, a right click takes its last point back (and the points that needed it). Your own
-- talents in gold, the plan's in blue. This window comes when the game's talent window cannot (in a fight);
-- otherwise the game's window opens, with the calculator beside it (TalentPanel.lua). At a new level, the talent
-- to take is said once, after the fight if there is one (an option): a click opens the calculator.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local CELL, GAP = 36, 10 -- a talent's square, the room around it (at first; both follow the room after)
local STEP = CELL + GAP
local STEP_LEAST, STEP_MOST = 34, 76 -- the squares' pitch, at the least and the most
local BRANCH_GAP = 28
local CLASSIC_COLUMNS, CLASSIC_TIERS = { 4, 4, 4 }, 7 -- (the window's bounds before the game gives its tree)
local TOP_ROOM = 26 -- (the branches' names over the squares)
local FOOT_ROOM = 160 -- (what the window holds besides the branches: heading, plan line, buttons)
-- (very large words: the plan's line and the buttons take more)
local function FootRoom() return FOOT_ROOM + math.floor(40 * math.max(0, Skin.TextScale() - 1.3)) end
local GAME_TOP = 30 -- (the game look: the branches' names under the line of the "?" and the cog)
local PLANNED = Skin.COLORS.blue

local window, view

local Settings = ns.Settings

local SpellOf = ns.TalentSpell

-- The branches' size for a pitch of the squares.
local function TreeSize(columns, tiers, step)
	return (columns[1] + columns[2] + columns[3]) * step + 2 * BRANCH_GAP, TOP_ROOM + tiers * step
end

-- A window's size for a pitch: what its branches take and what it holds besides.
local function WindowSize(columns, tiers, step, shrink)
	local wide, tall = TreeSize(columns, tiers, step)
	return wide + Skin.Margin() * 2 + 16, tall + FootRoom() - shrink
end

-- Where each branch and each square stands for the room the window gives: squares and the room between them grow and
-- shrink together (CELL to STEP), the three branches centered.
local function Place()
	local tree = view and view.tree
	if not (tree and window) then return end
	local columns, tiers = U.TreeSpan(tree.nodes)
	local shrink = window.gameShrink or 0
	-- (the plan's line as wide as the window, wrapping: never past it)
	local function FootHeight(indent)
		view.footer:SetWidth(math.max(60, window:GetWidth() - window.margin * 2 - 8 - indent))
		return view.footer:IsShown() and U.Measure(view.footer, "GetStringHeight", 14) or 0
	end
	local footer = FootHeight(0)
	local roomW = window:GetWidth() - Skin.Margin() * 2 - 16
	local roomH = window:GetHeight() - FootRoom() + shrink - math.max(0, footer - Skin.LineHeight(Skin.FontFor("GameTooltipText")))
	local step = math.min((roomW - 2 * BRANCH_GAP) / math.max(1, columns[1] + columns[2] + columns[3]), (roomH - TOP_ROOM) / math.max(1, tiers))
	step = math.floor(math.max(STEP_LEAST, math.min(STEP_MOST, step)))
	local cell = math.floor(step * CELL / STEP + 0.5)
	local wide, tall = TreeSize(columns, tiers, step)
	view:SetSize(wide, tall)
	view:ClearAllPoints()
	view.footer:ClearAllPoints()
	local across = math.max(0, math.floor((roomW - wide) / 2))
	-- (the plan's line and the buttons follow the branches, unless the line would then take one line more)
	local indent = across
	if FootHeight(indent) > footer then
		indent = 0
		FootHeight(0)
	end
	if Skin.GameWindows() then
		view:SetPoint("TOPLEFT", window, "TOPLEFT", window.margin + 8 + across, -GAME_TOP)
	else
		view:SetPoint("TOPLEFT", window.title, "BOTTOMLEFT", 8 + across, -16)
	end
	view.footer:SetPoint("TOPLEFT", view, "BOTTOMLEFT", indent - across, -10)
	view.yours:ClearAllPoints()
	view.yours:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", window.margin + indent, window.margin)
	local left = { 0 }
	for branch = 2, 3 do left[branch] = left[branch - 1] + columns[branch - 1] * step + BRANCH_GAP end
	for branch = 1, 3 do
		view.titles[branch]:ClearAllPoints()
		view.titles[branch]:SetPoint("TOPLEFT", view, "TOPLEFT", left[branch], 0)
		-- (a branch's name, the game's own: never past its branch, the last one inside the window)
		view.titles[branch]:SetWidth(math.max(40, columns[branch] * step + (branch < 3 and BRANCH_GAP or 8) - 8))
	end
	for _, button in ipairs(view.buttons) do
		if button.node then
			button:SetSize(cell, cell)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", view, "TOPLEFT", left[button.node.branch] + (button.node.column - 1) * step, -(TOP_ROOM + (button.node.tier - 1) * step))
		end
	end
end

local function Draw()
	if not (window and window:IsShown()) then return end
	local tree = ns.TalentTreeNow()
	view.tree = tree
	-- (too young for talents: said; else the game is about to give them)
	local young = not tree and (UnitLevel("player") or 0) < ns.TALENT_FIRST_LEVEL
	view.empty:SetShown(young)
	if tree or young then view.loading:Stop() else view.loading:Start(L.PLAN_NONE) end
	if not tree then
		for _, button in ipairs(view.buttons) do button:Hide() end
		for branch = 1, 3 do view.titles[branch]:SetText("") end
		view.footer:SetText("")
		view.yours:ClearAllPoints()
		view.yours:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", window.margin, window.margin)
		return
	end
	local steps = ns.PlanStepsSeen()
	local ranks, rows = ns.PlanRanks(steps)
	for branch = 1, 3 do
		local points = 0
		for _, node in ipairs(tree.nodes) do if node.branch == branch then points = points + (ranks[node.id] or 0) end end
		view.titles[branch]:SetText((tree.names[branch] or tostring(branch)) .. "  " .. Skin.Colorize(points, "muted"))
	end
	for index, node in ipairs(tree.nodes) do
		local button = view.buttons[index] or view.MakeButton()
		view.buttons[index] = button
		button.node = node
		local _, icon = SpellOf(node)
		button.icon:SetTexture(icon or 134400)
		local have, plan = node.ranks or 0, ranks[node.id] or 0
		local open = ns.PlanAllowed(node, ranks, rows, #steps) or plan > 0 or have > 0
		button.icon:SetDesaturated(not open)
		button.icon:SetAlpha(open and 1 or 0.45)
		if have > 0 then
			button.edges.Color(Skin.COLORS.gold[1], Skin.COLORS.gold[2], Skin.COLORS.gold[3], 0.9)
		elseif plan > 0 then
			button.edges.Color(PLANNED[1], PLANNED[2], PLANNED[3], 0.9)
		else
			button.edges.Color(1, 1, 1, 0.15)
		end
		local shown = math.max(have, plan)
		button.shownRank = shown
		button.rank:SetText(shown > 0 and (shown .. "/" .. node.most) or "")
		if plan > have then button.rank:SetTextColor(PLANNED[1], PLANNED[2], PLANNED[3]) else button.rank:SetTextColor(Skin.COLORS.gold[1], Skin.COLORS.gold[2], Skin.COLORS.gold[3]) end
		button:Show()
	end
	for index = #tree.nodes + 1, #view.buttons do view.buttons[index]:Hide() end
	-- Under the branches: the plan's name and count, the next talent.
	local node, rank, level = ns.NextTalent()
	local parts = { ns.CurrentPlan().name, L.PLAN_POINTS:format(#ns.PlanSteps(), ns.TALENT_MOST) }
	if node then parts[#parts + 1] = L.PLAN_NEXT:format(SpellOf(node) or "?", rank, level) end
	view.footer:SetText(table.concat(parts, U.SEPARATOR))
	Place()
end

local function MakeButton()
	local button = CreateFrame("Button", nil, view)
	button:SetSize(CELL, CELL)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button.padRight, button.padRightWord = true, L.PAD_REMOVE_POINT
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", 1, -1)
	button.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	button.edges = Skin.Edges(button, 1, 1, 1, 0.15)
	button.rank = Skin.CreateText(button, "NumberFontNormalSmall")
	button.rank:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 4, -4)
	local hover = button:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints(button.icon)
	-- (the game look: the game's own light over an icon, as on its talent buttons)
	if Skin.GameWindows() then
		hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
		hover:SetBlendMode("ADD")
	else
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	end
	button:SetScript("OnClick", function(self, mouse)
		local ok
		if mouse == "RightButton" then ok = ns.PlanRemove(self.node) else ok = ns.PlanAdd(self.node) end
		Skin.Play(ok and "click" or "refuse")
	end)
	button:SetScript("OnEnter", function(self)
		local muted, blue = Skin.COLORS.muted, Skin.COLORS.blue
		local help = U.UsingPad() and L.PLAN_TIP_PAD or L.PLAN_TIP
		local extra = { { help, blue[1], blue[2], blue[3] } }
		-- (the words of the rank shown: yours or the plan's; none yet: its first rank)
		if self.node.entry or self.node.spell then
			Skin.ShowGameTip(self, { trait = self.node.entry, rank = math.max(1, self.shownRank or 0), spell = self.node.spell }, "ANCHOR_RIGHT", extra)
		else
			Skin.ShowTip(self, { { "\194\183", muted[1], muted[2], muted[3] }, extra[1] }, "ANCHOR_RIGHT")
		end
	end)
	button:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	return button
end

local function Create()
	local margin = Skin.Margin() + 8
	local game = Skin.GameWindows()
	-- (the game look: the name in the game's bar, the branches from the window's top; as much less tall as the heading
	-- was: its kicker and title, 45 under the margin, and the room under them)
	local shrink = game and margin + 45 - GAME_TOP or 0
	-- (its size at first, and its bounds, from the tree: the squares at their usual size, then their least and greatest)
	local columns, tiers = CLASSIC_COLUMNS, CLASSIC_TIERS
	local tree = ns.TalentTreeNow()
	if tree then columns, tiers = U.TreeSpan(tree.nodes) end
	local first = { WindowSize(columns, tiers, STEP, shrink) }
	local least = { WindowSize(columns, tiers, STEP_LEAST, shrink) }
	local most = { WindowSize(columns, tiers, STEP_MOST, shrink) }
	least[1], least[2] = math.max(least[1], 440), math.max(least[2], 360)
	most[1], most[2] = math.max(most[1], first[1]), math.max(most[2], first[2])
	window = Skin.Window({ name = "WandererTrainingTalents", title = L.PLAN_TITLE, settings = { "module:training", "TRAINING_TALENTSREMINDER", "TRAINING_TALENTSPANEL", "TRAINING_TALENTSMARKS", "TRAINING_TALENTSGUARD", "TRAINING_TALENTSSTATS" },
		-- (its foot full of buttons: the "?" in the heading)
		help = L.PLAN_HELP, point = { "CENTER", UIParent, "CENTER", 0, 40 }, save = "trainingTalentsPos",
		key = "trainingTalents", width = first[1], height = first[2], minWidth = least[1], minHeight = least[2], maxWidth = most[1], maxHeight = most[2],
		Build = function(self)
			self.gameShrink = shrink > 0 and shrink or nil
			view = CreateFrame("Frame", nil, self)
			view.titles, view.buttons = {}, {}
			for branch = 1, 3 do view.titles[branch] = Skin.Text(view, "GameFontNormal", "gold") view.titles[branch]:SetJustifyH("LEFT") view.titles[branch]:SetWordWrap(false) end
			view.MakeButton = MakeButton
			-- (under the heading)
			local top = -(self.bodyTop + Skin.EMPTY_TOP)
			view.empty = Skin.Empty(self, L.PLAN_NONE)
			view.empty:ClearAllPoints()
			view.empty:SetPoint("TOPLEFT", self, "TOPLEFT", self.margin, top)
			view.empty:SetPoint("TOPRIGHT", self, "TOPRIGHT", -self.margin, top)
			view.loading = Skin.Loading(self)
			view.loading:SetPoint("TOP", self, "TOP", 0, top)
			view.footer = Skin.Text(self, "GameTooltipText", "text")
			view.footer:SetJustifyH("LEFT")
			-- (the buttons keep to the window's foot)
			local yours = Skin.Button(self, L.PLAN_FROM_YOURS, function() ns.PlanFromYours() end)
			yours:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", self.margin, self.margin)
			view.yours = yours
			Skin.Tooltip(yours, L.PLAN_FROM_YOURS_DESC)
			local clear = Skin.Button(self, L.PLAN_CLEAR, function()
				local plan = ns.CurrentPlan()
				Skin.Ask(L.PLAN_CLEAR_ASK, function() ns.PlanClear(plan) end)
			end)
			clear:SetPoint("LEFT", yours, "RIGHT", 8, 0)
			self:HookScript("OnShow", Draw)
		end,
		Layout = function() Place() end })
	ns.OnPlanChanged(Draw)
end

-- The game's talent window with the calculator; Training's own window when the game's cannot open (a fight).
function ns.ToggleTalents()
	if window and window:IsShown() then return window:Hide() end
	if not Settings() then return ns.SayOff() end
	if ns.OpenTalentCalculator() then return end
	-- (a controller, out of a fight: the game's tree cannot be opened from here, said in a line; its own key opens
	-- it with the calculator beside it)
	if U.UsingPad() and not (InCombatLockdown and InCombatLockdown()) then W.Print(L.PLAN_PAD_KEY) end
	if not window then Create() end
	window:Open()
end

function ns.CloseTalents() if window then window:Hide() end end

-- Training's own window, shown and in front (a controller plans there: the game's tree is out of its reach).
function ns.ShowOwnTalents()
	if not Settings() then return ns.SayOff() end
	if not window then Create() end
	if window:IsShown() then return Skin.Front(window) end
	window:Open()
end

-- Your talents changed (a point spent, a reset, a specialization): read again and drawn again.
function ns.TalentsChanged()
	ns.ForgetTalentTree()
	Draw()
	ns.DrawTalentsEverywhere()
end

-- The talent your plan takes next at that level, a point to spend: its name, icon, rank and branch; nil else.
function ns.PlannedTalent(level)
	local settings = Settings()
	if not (settings and settings.talentsReminder and level and level >= ns.TALENT_FIRST_LEVEL) then return end
	local node, rank, at = ns.NextTalent()
	if not (node and at <= level) then return end
	-- (every point already spent elsewhere: nothing to take now)
	local free = U.Clean(U.Safe(UnitCharacterPoints, "player"))
	if free and free < 1 then return end
	local name, icon = SpellOf(node)
	local tree = ns.TalentTreeNow()
	return name or "?", icon, rank, tree and tree.names[node.branch] or ""
end

-- At a new level with a point to spend: the talent the plan takes next, said once (after the fight). The card of
-- the new level (Wanderer's) says it already when it is shown: no notice besides.
function ns.TalentsAtLevel(level)
	if W.LevelCardOn() then return end
	local name, icon, rank, branch = ns.PlannedTalent(level)
	if not name then return end
	W.Toast(L.PLAN_TOAST:format(name), L.PLAN_TOAST_TEXT:format(rank, branch),
		{ kicker = L.TITLE, duration = 8, icon = icon, wait = 120, latest = true, kind = "trainingTalents", kindName = L.PLAN_REMIND, onClick = function() ns.ToggleTalents() end, hint = L.PLAN_TOAST_HINT })
end
