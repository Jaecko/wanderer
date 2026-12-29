local _, ns = ...

-- The page of the ways in, told as a journey. On the left the closed places over their loading screens, by what you can do
-- today: within your reach, soon, later, open. On the right the chosen one: its banner (a word of its story, what waits at the
-- end), the one thing to do now with its button, then the road: a seal for each quest, joined by a line gilded as far as you
-- are, in stages by the level they ask. The roads themselves are AccessRoads.lua's. It listens only while shown; no alert.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local L = ns.L
local Roads = ns.Roads

local Page = {}
ns.AccessPage = Page

local GAP, PAD = 12, 14
local LIST_LEAST, LIST_MOST = 250, 340
local TILE, SEAL, SIGN, REWARD = 50, 24, 16, 34
local ART = 0.62 -- (the picture's share of the banner, from its right)
local DARK = Skin and Skin.Tint({ 0.05, 0.04, 0.03 }, { 0.027, 0.098, 0.106 })
local WHITE = "Interface\\Buttons\\WHITE8X8"
local FINISH = "Interface\\Icons\\INV_Misc_Key_13" -- (the end of a road that gives no item: the door opened)
-- (the quests' changes: the rest, Access.lua hears)
local EVENTS = { "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT" }

local window, page, list, panel, area
local places, picked, shownMap = {}, nil, nil -- (the list's lines; the map clicked; the map drawn on the right)
local passedOpen = {} -- map -> the quests behind you unfolded
local pools, used = { tile = {}, head = {}, text = {}, step = {}, stage = {}, now = {} }, {}
local waiting = {} -- (the words whose dots move)
local asked = {} -- quest -> its title asked of the game (false: the game has none)
local banner, rail
local y, wide, laid = 0, 100, false

local function HideSheet()
	local quests = rawget(_G, "WandererQuests")
	if window and type(quests) == "table" and quests.HideSheet then quests.HideSheet(window) end
end

local function ToggleSheet(id)
	local quests = Roads.Quests()
	if not quests then return end
	if quests.SheetQuest and quests.SheetQuest(window) == id then return quests.HideSheet(window) end
	if not quests.Sheet(id, window) then Skin.Play("refuse") end
end

local function Tall(text, least) return math.ceil(U.Measure(text, "GetStringHeight", least or 14)) end

-- The pieces, one under the other ------------------------------------------------------------------------------------

local function Piece(kind, make)
	used[kind] = (used[kind] or 0) + 1
	local piece = pools[kind][used[kind]]
	if not piece then
		piece = make()
		pools[kind][used[kind]] = piece
	end
	piece:Show()
	return piece
end
local function HideRest(...)
	for _, kind in ipairs({ ... }) do
		for index = (used[kind] or 0) + 1, #pools[kind] do pools[kind][index]:Hide() end
	end
end

local function Waiting(text, words, pending)
	if not pending then return end
	Skin.Waiting(text, words)
	waiting[#waiting + 1] = text
end

-- Words as wide as the page, wrapped; pending: the game has not given a name in them yet, their dots move.
local function Words(words, template, role, gap, pending)
	local text = Piece("text", function()
		local made = Skin.Text(area.canvas, "GameTooltipText", "text")
		made:SetJustifyH("LEFT")
		made:SetWordWrap(true)
		return made
	end)
	text:SetFontObject(Skin.FontFor(template))
	text:SetTextColor(Skin.RGB(role))
	text:ClearAllPoints()
	y = y + gap
	text:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -y)
	text:SetWidth(wide)
	text:SetText(words)
	y = y + Tall(text)
	Waiting(text, words, pending)
end

-- A picture fading into the dark on its left.
local function Art(owner)
	local ground = owner:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(DARK[1], DARK[2], DARK[3], 1)
	local art = owner:CreateTexture(nil, "BORDER")
	art:SetPoint("TOPRIGHT", -1, -1)
	art:SetPoint("BOTTOMRIGHT", -1, 1)
	local shade = owner:CreateTexture(nil, "ARTWORK")
	shade:SetAllPoints(art)
	shade:SetColorTexture(1, 1, 1, 1)
	shade:SetGradient("HORIZONTAL", CreateColor(DARK[1], DARK[2], DARK[3], 1), CreateColor(DARK[1], DARK[2], DARK[3], 0.25))
	owner.art = art
end

-- The list --------------------------------------------------------------------------------------------------------

local function Choose(entry)
	picked = entry.map
	Skin.Play("mark")
	Page.Draw()
end

local function MakeTile()
	local tile = CreateFrame("Button", nil, list.canvas)
	Art(tile)
	tile.edges = Skin.Edges(tile, 1, 1, 1, 0.1)
	local hover = tile:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	tile.name = Skin.Text(tile, "GameFontNormal", "text")
	tile.name:SetPoint("BOTTOMLEFT", tile, "LEFT", 10, 1)
	tile.name:SetPoint("RIGHT", tile, "RIGHT", -24, 0)
	tile.word = Skin.Text(tile, "GameTooltipTextSmall", "soft")
	tile.word:SetPoint("TOPLEFT", tile, "LEFT", 10, -3)
	tile.word:SetPoint("RIGHT", tile, "RIGHT", -8, 0)
	for _, text in ipairs({ tile.name, tile.word }) do
		text:SetJustifyH("LEFT")
		text:SetWordWrap(false)
	end
	-- (followed: a star; open: a check)
	tile.sign = Skin.Glyph(tile, "star", 13, "OVERLAY")
	tile.sign:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -7, -7)
	tile.line = Skin.ProgressLine(tile, 3)
	tile.line:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 1, 1)
	tile.line:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
	tile:SetScript("OnClick", function(self) Choose(self.entry) end)
	Skin.Tooltip(tile, function(self)
		local tip = { self.entry.name, { self.word:GetText() or "", Skin.RGB("text") } }
		if self.entry.map == ns.DB().road then tip[#tip + 1] = { L.ACCESS_FOLLOWED, Skin.RGB("gold") } end
		return tip
	end)
	return tile
end

local HEADS = { now = "ACCESS_GROUP_NOW", soon = "SOON", later = "ACCESS_STEP_LATER", unknown = "ACCESS_GROUP_TODO", done = "ACCESS_GROUP_DONE" }

local function DrawList(chosen)
	used.tile, used.head = 0, 0
	local width = math.max(80, list:GetWidth() - Skin.SCROLL_WIDTH - 4)
	local tall = math.floor(TILE * (1 + (math.max(1, Skin.TextScale()) - 1) * 0.8) + 0.5)
	local top = 0
	for _, entry in ipairs(places) do
		if entry.header then
			local head = Piece("head", function() return Skin.Caps(list.canvas, "", "kicker") end)
			head:SetText(U.Upper(L[HEADS[entry.header]]))
			if top > 0 then top = top + 10 end
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", list.canvas, "TOPLEFT", 2, -top)
			top = top + Tall(head, 12) + 6
		else
			local tile = Piece("tile", MakeTile)
			local on, far = entry == chosen, entry.rank == "soon" or entry.rank == "later"
			tile.entry = entry
			tile:SetSize(width, tall)
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", list.canvas, "TOPLEFT", 0, -top)
			tile.art:SetWidth(math.floor(width * 0.66))
			ns.PlaceArt(tile.art, { map = entry.map, category = ns.CATEGORIES.dungeons }, width * 0.66 / (tall - 2))
			tile.art:SetDesaturated(far)
			tile.art:SetAlpha(far and 0.45 or 1)
			tile.name:SetText(entry.name)
			tile.name:SetTextColor(Skin.RGB(on and "gold" or far and "soft" or "text"))
			Waiting(tile.name, entry.name, not entry.known)
			local word, role = Roads.Word(entry)
			tile.word:SetText(word)
			tile.word:SetTextColor(Skin.RGB(role))
			if on then tile.edges.Color(Skin.RGB("gold", 0.9)) else tile.edges.Color(1, 1, 1, 0.1) end
			local followed = entry.map == ns.DB().road
			tile.sign:SetShown(followed or entry.rank == "done")
			Skin.SetGlyph(tile.sign, entry.rank == "done" and "check" or "star")
			tile.sign:SetVertexColor(Skin.RGB(entry.rank == "done" and "good" or "gold"))
			local share = entry.rank ~= "done" and Roads.Share(entry.way) or 0
			tile.line:SetShown(share > 0)
			tile.line:Set(share)
			tile.top, top = top, top + tall + 4
		end
	end
	HideRest("tile", "head")
	list:SetTotal(top)
end

-- The banner ------------------------------------------------------------------------------------------------------

local function MakeBanner()
	banner = CreateFrame("Frame", nil, area.canvas)
	banner:SetPoint("TOPLEFT")
	Art(banner)
	Skin.Edges(banner, Skin.RGB("gold", 0.45))
	banner.name = Skin.Text(banner, "GameFontNormalHuge", "gold")
	banner.name:SetPoint("TOPLEFT", 16, -14)
	banner.story = Skin.Text(banner, "GameTooltipText", "text")
	banner.story:SetPoint("TOPLEFT", banner.name, "BOTTOMLEFT", 0, -6)
	banner.caption = Skin.Caps(banner, U.Upper(L.ACCESS_REWARD), "kicker")
	for _, text in ipairs({ banner.name, banner.story }) do
		text:SetJustifyH("LEFT")
		text:SetWordWrap(true)
	end
	banner.rewards = {}
end

-- What waits at the end: an item's square (its tooltip the game's) or the open door, its name beside.
local function Reward(index)
	local reward = banner.rewards[index]
	if reward then return reward end
	reward = Skin.Icon(banner, REWARD)
	reward:EnableMouse(true)
	reward.padTip = true
	reward.name = Skin.Text(reward, "GameFontNormal", "text")
	reward.name:SetPoint("BOTTOMLEFT", reward, "RIGHT", 9, 1)
	reward.state = Skin.Text(reward, "GameTooltipTextSmall", "soft")
	reward.state:SetPoint("TOPLEFT", reward, "RIGHT", 9, -2)
	reward.state:SetJustifyH("LEFT")
	Skin.ItemTooltip(reward, function(self) return self.item end, "ANCHOR_RIGHT")
	banner.rewards[index] = reward
	return reward
end

local function DrawBanner(entry)
	if not banner then MakeBanner() end
	local far = entry.rank == "soon" or entry.rank == "later"
	banner.name:SetWidth(wide - 32)
	banner.name:SetText(entry.name)
	Waiting(banner.name, entry.name, not entry.known)
	banner.story:SetWidth(math.floor(wide * 0.66))
	banner.story:SetText(L["ROAD_" .. entry.map])
	local top = 14 + Tall(banner.name, 26) + 6 + Tall(banner.story) + 14
	banner.caption:ClearAllPoints()
	banner.caption:SetPoint("TOPLEFT", 16, -top)
	top = top + Tall(banner.caption, 12) + 6
	-- (in the order the place gives them, whatever is nearest)
	local ways = {}
	for index, way in ipairs(entry.ways) do ways[way.index or index] = way end
	for index, way in ipairs(ways) do
		local reward = Reward(index)
		reward.item = way.item
		local name, ready = L.ACCESS_REWARD_DOOR, true
		if way.item then name, ready = U.ItemLabel(way.item, ns.Changed) end
		reward:Set(way.item and U.ItemIcon(way.item) or FINISH)
		reward.name:SetText(name)
		Waiting(reward.name, name, not ready)
		local use = way.item and L["KEY_" .. way.item] or nil
		local words, role = use or "", "soft"
		if way.held then words, role = way.held == "bag" and L.ACCESS_HELD or L.ACCESS_IN_BANK, way.held == "bag" and "good" or "warn"
		elseif way.rank == "done" then words, role = L.ACCESS_QUEST_DONE, "good" end
		reward.state:SetWidth(math.max(60, wide - REWARD - 50))
		reward.state:SetText(words)
		reward.state:SetTextColor(Skin.RGB(role))
		reward.texture:SetDesaturated(way.rank ~= "done")
		reward:ClearAllPoints()
		reward:SetPoint("TOPLEFT", 16, -top)
		reward:Show()
		top = top + math.max(REWARD, Tall(reward.name) + Tall(reward.state, 12) + 4) + 8
	end
	for index = #ways + 1, #banner.rewards do banner.rewards[index]:Hide() end
	local height = top + 6
	banner:SetSize(wide, height)
	banner.art:SetWidth(math.floor(wide * ART))
	ns.PlaceArt(banner.art, { map = entry.map, category = ns.CATEGORIES.dungeons }, wide * ART / (height - 2))
	banner.art:SetDesaturated(far)
	banner.art:SetAlpha(far and 0.7 or 1)
	banner:Show()
	y = height
end

-- What to do now --------------------------------------------------------------------------------------------------------

local function MakeNow()
	local card = CreateFrame("Button", nil, area.canvas)
	card.ground = card:CreateTexture(nil, "BACKGROUND")
	card.ground:SetAllPoints()
	card.edges = Skin.Edges(card, Skin.RGB("gold", 0.5))
	card.sign = card:CreateTexture(nil, "ARTWORK")
	card.sign:SetSize(28, 28)
	card.sign:SetPoint("TOPLEFT", 14, -16)
	card.caption = Skin.Caps(card, "", "kicker")
	card.caption:SetPoint("TOPLEFT", 56, -12)
	card.name = Skin.Text(card, "GameFontNormalLarge", "gold")
	card.name:SetPoint("TOPLEFT", card.caption, "BOTTOMLEFT", 0, -4)
	card.where = Skin.Text(card, "GameTooltipText", "soft")
	card.where:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
	for _, text in ipairs({ card.name, card.where }) do
		text:SetJustifyH("LEFT")
		text:SetWordWrap(true)
	end
	card.go = Skin.Button(card, "", function(self) if self.run then self.run() end end, "main", 150)
	Skin.Tooltip(card.go, function(self) return self.tip end)
	card.follow = Skin.SmallButton(card, "", function()
		Roads.Follow(card.map)
		Page.Draw()
	end, L.ACCESS_FOLLOW_DESC, card.go:GetHeight())
	card:SetScript("OnClick", function(self)
		Skin.Play("click")
		if self.run then self.run() end
	end)
	Skin.Tooltip(card, function(self) return self.tip end)
	return card
end

-- spec: { caption, name, where, sign (texture), bright, run, tip, go = { words, run, tip } }.
local function Now(entry, spec)
	local card = Piece("now", MakeNow)
	local bright, inner = spec.bright, wide - 56 - 14
	card.map, card.run, card.tip = entry.map, spec.run, spec.tip
	card:SetEnabled(spec.run ~= nil)
	card.ground:SetColorTexture(Skin.RGB(bright and "gold" or "text", bright and 0.11 or 0.04))
	card.edges.Color(Skin.RGB(bright and "gold" or "text", bright and 0.55 or 0.15))
	card.caption:SetText(U.Upper(spec.caption))
	card.name:SetWidth(inner)
	card.name:SetText(spec.name)
	card.name:SetTextColor(Skin.RGB(bright and "gold" or "text"))
	card.where:SetWidth(inner)
	card.where:SetText(spec.where or "")
	card.sign:SetTexCoord(0, 1, 0, 1)
	card.sign:SetVertexColor(1, 1, 1)
	card.sign:Show()
	spec.sign(card.sign)
	local top = 12 + Tall(card.caption, 12) + 4 + Tall(card.name, 16) + 3 + (spec.where and Tall(card.where) or 0) + 10
	card.go:SetShown(spec.go ~= nil)
	if spec.go then
		card.go:SetText(spec.go[1])
		card.go.run, card.go.tip = spec.go[2], spec.go[3]
		card.go:Fit()
	end
	-- (one road followed for the place, asked on its first card; its list on the screen is the Quests module's)
	local quests = Roads.Quests()
	card.follow:SetShown(used.now == 1 and quests ~= nil and quests.RefreshTracker ~= nil)
	card.follow:SetLabel(ns.DB().road == entry.map and L.ACCESS_UNFOLLOW or L.ACCESS_FOLLOW)
	local row = Skin.Flow(card, { card.go, card.follow }, 56, top, inner, 8, 6)
	y = y + 10
	card:ClearAllPoints()
	card:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -y)
	card:SetSize(wide, top + row + (row > 0 and 12 or 2))
	y = y + card:GetHeight()
end

local function Glyph(name, role)
	return function(texture)
		Skin.SetGlyph(texture, name)
		texture:SetVertexColor(Skin.RGB(role))
	end
end

-- The card of a way not done: the quest to do now, the boss who has the key, or the level to come back at.
local function DrawNow(entry, way)
	local current = way.current
	if current then
		local words, run, tip, who, where = Roads.Quests().StepAction(current.id)
		local from = who and (where and who .. ", " .. where or who) or nil
		return Now(entry, { caption = current.state == "active" and L.ACCESS_STEP_ACTIVE or L.ACCESS_NEXT, name = current.name, where = from, bright = true,
			sign = current.Sign, go = words and { words, run, tip } or nil, run = function() ToggleSheet(current.id) end, tip = { current.name, L.ACCESS_CLICK_QUEST } })
	end
	if way.boss then
		local name = ns.BOSS_NAMES and ns.BOSS_NAMES[way.boss]
		if not name then return end
		local activity, key = Roads.Activity(way.at)
		local function Open() ns.OpenPlace(key, activity.id, "bosses", way.boss) end
		local near = way.rank == "now"
		local where = Roads.Name(way.at)
		if not near then where = where .. "\n" .. L.ACCESS_BACK_AT:format(way.start) end
		if way.pick then where = where .. "\n" .. L.ACCESS_PICK:format(way.pick) end
		return Now(entry, { caption = L.ACCESS_ROW_BOSS, name = name, where = where, bright = near, sign = Glyph("star", near and "gold" or "muted"),
			go = activity and { L.NEXT_BOSS, Open, L.ACCESS_CLICK_BOSS } or nil, run = activity and Open, tip = activity and { name, L.ACCESS_CLICK_BOSS } or nil })
	end
	local first = way.stages and way.stages[1]
	local step = first and first.steps[1]
	if not step then return end
	local spec = { caption = L.ACCESS_NEXT, name = step.name, where = L.ACCESS_STEP_LATER, sign = Glyph("dot", "muted"),
		run = function() ToggleSheet(step.id) end, tip = { step.name, L.ACCESS_CLICK_QUEST } }
	if not first.open then spec.name, spec.where = L.ACCESS_BACK_AT:format(first.level), L.ACCESS_BACK_DESC:format(step.name) end
	Now(entry, spec)
end

-- The road ----------------------------------------------------------------------------------------------------------

local function MakeStep()
	local row = CreateFrame("Button", nil, area.canvas)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetPoint("TOPLEFT", SEAL + 10, 0)
	row.ground:SetPoint("BOTTOMRIGHT")
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints(row.ground)
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	row.seal = Skin.RoundPortrait(row, SEAL)
	row.seal:SetPoint("LEFT", 2, 0)
	row.number = Skin.Text(row, "GameTooltipTextSmall", "text")
	row.number:SetDrawLayer("OVERLAY")
	row.number:SetPoint("CENTER", row.seal, "CENTER")
	row.sign = row:CreateTexture(nil, "OVERLAY")
	row.sign:SetSize(SIGN, SIGN)
	row.sign:SetPoint("CENTER", row.seal, "CENTER")
	row.name = Skin.Text(row, "GameTooltipText", "text")
	row.name:SetPoint("LEFT", row.ground, "LEFT", 8, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(true)
	row.state = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.state:SetPoint("RIGHT", -8, 0)
	row:SetScript("OnClick", function(self)
		Skin.Play("click")
		self.run()
	end)
	Skin.Tooltip(row, function(self) return self.tip end)
	return row
end

-- One seal and its words. spec: { name, state, number, sign (texture), kind ("done", "now", "open", "far"), run, tip }.
local SEALS = { done = { "good", 0.55, "muted" }, now = { "gold", 1, "gold" }, open = { "gold", 0.45, "text" }, far = { "muted", 0.35, "muted" } }
local function Step(spec)
	local row, look = Piece("step", MakeStep), SEALS[spec.kind]
	row.run, row.tip, row.current, row.kind = spec.run, spec.tip, spec.kind == "now", spec.kind
	row.padFirst = row.current or nil
	row.seal:SetTexture(WHITE)
	row.seal:SetVertexColor(DARK[1], DARK[2], DARK[3])
	row.seal.ring:SetVertexColor(Skin.RGB(look[1], look[2]))
	row.number:SetText(spec.sign and "" or spec.number)
	row.number:SetTextColor(Skin.RGB(look[3]))
	row.sign:SetShown(spec.sign ~= nil)
	if spec.sign then
		row.sign:SetTexCoord(0, 1, 0, 1)
		row.sign:SetVertexColor(1, 1, 1)
		spec.sign(row.sign)
	end
	row.ground:SetColorTexture(Skin.RGB("gold", row.current and 0.12 or 0))
	row.state:SetText(spec.state or "")
	row.state:SetTextColor(Skin.RGB(row.current and "gold" or "muted"))
	local room = wide - SEAL - 26 - (spec.state and U.Measure(row.state, "GetStringWidth", 60) + 14 or 0)
	row.name:SetWidth(math.max(80, room))
	row.name:SetText(spec.name)
	row.name:SetTextColor(Skin.RGB(look[3]))
	local height = math.max(SEAL + 6, Tall(row.name) + 10)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -y)
	row:SetSize(wide, height)
	-- (the line from the first seal to the last, gilded as far as you are)
	rail.first = rail.first or y + height / 2
	rail.last = y + height / 2
	if spec.kind == "done" or spec.kind == "now" then rail.gilded = rail.last end
	y = y + height + 2
end

-- A stage: the level its quests ask, a rule to the edge.
local function Stage(stage)
	local head = Piece("stage", function()
		local made = CreateFrame("Frame", nil, area.canvas)
		made.text = Skin.Text(made, "GameFontNormal", "text")
		made.text:SetPoint("LEFT", SEAL + 18, 0)
		made.rule = made:CreateTexture(nil, "ARTWORK")
		made.rule:SetHeight(1)
		made.rule:SetPoint("LEFT", made.text, "RIGHT", 10, 0)
		made.rule:SetPoint("RIGHT")
		return made
	end)
	local left = stage.level - ns.Level()
	head.text:SetText(stage.open and L.ACCESS_GROUP_NOW or left == 1 and L.ACCESS_STAGE_NEXT:format(stage.level) or L.ACCESS_STAGE:format(stage.level, left))
	head.text:SetTextColor(Skin.RGB(stage.open and "good" or "kicker"))
	head.rule:SetColorTexture(Skin.RGB(stage.open and "good" or "kicker", 0.3))
	y = y + 8
	head:ClearAllPoints()
	head:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -y)
	head:SetSize(wide, Tall(head.text) + 6)
	y = y + head:GetHeight() + 2
end

-- The rails, one for each road drawn: a pale line, its gilded part over it.
local rails = {}
local function Rail(index)
	if not rails[index] then
		local made = { pale = area.canvas:CreateTexture(nil, "BACKGROUND", nil, 1), gold = area.canvas:CreateTexture(nil, "BACKGROUND", nil, 2) }
		made.pale:SetColorTexture(1, 1, 1, 0.14)
		made.gold:SetColorTexture(Skin.RGB("gold", 0.75))
		rails[index] = made
	end
	rail = rails[index]
	rail.first, rail.last, rail.gilded = nil, nil, nil
end
local function LayRail()
	for key, bottom in pairs({ pale = rail.last or false, gold = rail.gilded or false }) do
		local line = rail[key]
		local shown = bottom and bottom > rail.first
		line:SetShown(shown and true or false)
		if shown then
			line:ClearAllPoints()
			line:SetPoint("TOP", area.canvas, "TOPLEFT", 2 + SEAL / 2, -rail.first)
			line:SetSize(2, bottom - rail.first)
		end
	end
end

local CHECK = Glyph("check", "good")
local function DrawRoad(entry, way)
	local number = {}
	for index, step in ipairs(way.steps) do number[step.id] = index end
	local function Level(step) return step.level > 0 and L.ACCESS_AT:format(step.level) or nil end
	local function Tip(step) return Level(step) and { step.name, Level(step), L.ACCESS_CLICK_QUEST } or { step.name, L.ACCESS_CLICK_QUEST } end
	y = y + 12
	-- What is behind you: one line, opened by a click.
	local behind, open = #way.behind, passedOpen[entry.map]
	if behind > 0 and #way.stages > 0 then
		Step({ name = U.Plural(behind, L.ACCESS_PASSED_ONE, L.ACCESS_PASSED), sign = CHECK, kind = "done", state = open and L.ACCESS_FOLD or L.ACCESS_UNFOLD,
			run = function()
				passedOpen[entry.map] = not open or nil
				Page.Draw()
			end })
	end
	if open or #way.stages == 0 then
		for _, step in ipairs(way.behind) do
			Step({ name = step.name, sign = CHECK, kind = "done", run = function() ToggleSheet(step.id) end, tip = Tip(step) })
		end
	end
	for _, stage in ipairs(way.stages) do
		Stage(stage)
		local index = 1
		while index <= #stage.steps do
			local step, last = stage.steps[index], index
			local now = step == way.current
			-- (quests of one name in a row, one long quest for the player: one seal)
			while not now and stage.steps[last + 1] and stage.steps[last + 1].name == step.name and stage.steps[last + 1] ~= way.current do last = last + 1 end
			local count, words = last - index + 1, Level(step)
			if count > 1 then words = L.ACCESS_RUN:format(count) .. (words and " · " .. words or "") end
			if now then words = (step.state == "active" and L.ACCESS_STEP_ACTIVE or L.ACCESS_STEP_TAKE) .. (words and " · " .. words or "") end
			Step({ name = step.name, number = count > 1 and number[step.id] .. "+" or number[step.id], sign = now and step.Sign or nil,
				kind = now and "now" or stage.open and "open" or "far",
				state = words, run = function() ToggleSheet(step.id) end, tip = Tip(step) })
			index = last + 1
		end
	end
	LayRail()
end

-- A quest the game names (the Quests module not there): its title, asked for when the game does not have it yet.
local function QuestTitle(quest)
	local title = Clean(Safe(C_QuestLog and C_QuestLog.GetTitleForQuestID, quest))
	if title and title ~= "" then Words(L.QUEST_NAMED:format(title), "GameTooltipText", "text", 12)
	else
		if asked[quest] == nil then
			asked[quest] = true
			Safe(C_QuestLog and C_QuestLog.RequestLoadQuestByID, quest)
		end
		if asked[quest] then Words(L.ACCESS_LOADING, "GameTooltipText", "soft", 12, true) end
	end
	if not Roads.Quests() then Words(L.ACCESS_WITH_QUESTS, "GameTooltipTextSmall", "muted", 6) end
end

local function DrawDetails(entry)
	for _, kind in ipairs({ "text", "step", "stage", "now" }) do used[kind] = 0 end
	y = 0
	wide = math.max(120, area:GetWidth() - Skin.SCROLL_WIDTH - 6)
	for _, one in ipairs(rails) do one.pale:Hide() one.gold:Hide() end
	if entry then
		DrawBanner(entry)
		if entry.said.level then Words(L.ACCESS_LEVEL_DESC:format(entry.said.level, ns.Level()), "GameTooltipText", "warn", 10) end
		for index, way in ipairs(entry.ways) do
			-- (two keys: each under its own name)
			if #entry.ways > 1 and way.rank ~= "done" then
				local name, ready = U.ItemLabel(way.item, ns.Changed)
				Words(name, "GameFontNormalLarge", "label", 16, not ready)
			end
			if way.lost then Words(L.ACCESS_LOST, "GameTooltipText", "warn", 10)
			elseif way.rank ~= "done" then DrawNow(entry, way) end
			Rail(index)
			if way.steps and (way.rank ~= "done" or not way.item) then DrawRoad(entry, way)
			elseif way.quest and way.rank ~= "done" then QuestTitle(way.quest) end
		end
	elseif banner then
		banner:Hide()
	end
	HideRest("text", "step", "stage", "now")
	area:SetTotal(y + 6)
end

-- The page --------------------------------------------------------------------------------------------------------

local function Gather()
	wipe(places)
	for _, group in ipairs(Roads.All()) do
		places[#places + 1] = { header = group.key }
		for _, entry in ipairs(group.places) do places[#places + 1] = entry end
	end
end

-- The place clicked, else the road you follow, else the first of the list.
local function Chosen()
	local first, followed
	for _, entry in ipairs(places) do
		if not entry.header then
			if entry.map == picked then return entry end
			if entry.map == ns.DB().road then followed = entry end
			first = first or entry
		end
	end
	return followed or first
end

local function Paint()
	if not laid then return end
	for _, text in ipairs(waiting) do Skin.Waiting(text) end
	wipe(waiting)
	local chosen = Chosen()
	local map = chosen and chosen.map
	DrawList(chosen)
	if map ~= shownMap then
		HideSheet()
		area:ScrollTo(0)
		shownMap = map
		for index = 1, used.tile do
			local tile = pools.tile[index]
			if tile.entry == chosen then list:Reveal(tile.top, tile:GetHeight()) end
		end
	end
	DrawDetails(chosen)
end

function Page.Draw()
	if not page then return end
	Gather()
	Paint()
end

local function Listen(on)
	U.Hear(page, EVENTS, on)
end

function Page.Build(owner, anchor, width, height)
	window = owner
	page = CreateFrame("Frame", nil, owner)
	page:SetSize(width, height)
	page:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	page:Hide()
	page:SetScript("OnEvent", function(_, event, quest, success)
		if event == "QUEST_DATA_LOAD_RESULT" then
			quest = Clean(quest)
			if not (quest and asked[quest]) then return end
			if not Clean(success) then asked[quest] = false end
		end
		ns.Changed()
	end)
	list = Skin.Scroller(page, { inside = true })
	list:EnableMouse(true)
	panel = Skin.Panel(page)
	area = Skin.Scroller(panel, { inside = true })
	area:EnableMouse(true)
	area.padTip = true
	owner:HookScript("OnHide", function()
		Listen(false)
		HideSheet()
	end)
	owner:HookScript("OnShow", function() if page:IsShown() then Listen(true) end end)
end

function Page.Layout(width, height)
	if not page then return end
	width, height = math.floor(width), math.floor(height)
	page:SetSize(width, height)
	local left = math.max(LIST_LEAST, math.min(LIST_MOST, math.floor(width * 0.3)))
	laid = false
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	list:SetSize(left, height)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", page, "TOPLEFT", left + GAP, 0)
	panel:SetSize(width - left - GAP, height)
	area:ClearAllPoints()
	area:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
	area:SetSize(width - left - GAP - 2 * PAD, height - 2 * PAD)
	laid = true
	if page:IsShown() then Paint() end
end

function Page.SetShown(shown)
	if not page then return end
	local was = page:IsShown()
	page:SetShown(shown)
	if was == shown then return end
	Listen(shown)
	if not shown then
		HideSheet()
		shownMap = nil
		for _, text in ipairs(waiting) do Skin.Waiting(text) end
		wipe(waiting)
	end
end

-- (tests)
function Page.Frames() return { page = page, list = list, panel = panel, area = area, pools = pools, used = used, banner = banner } end
function Page.Places() return places end
function Page.Pick(map) picked = map Page.Draw() end
