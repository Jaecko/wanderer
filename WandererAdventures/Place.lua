local _, ns = ...

-- What the place chosen holds, beside its groups: its bosses with their loot (Loot.lua), each item with its chance and whether
-- it is better for you; and its quests (the Quests module, when it is there). Two views under the place's banner, in
-- the room of the groups' list.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local L = ns.L

local Place = {}
ns.Place = Place
local GAP = 12
local FACE, BIG_FACE = 38, 52
local HEAD = 84 -- (the chosen boss's heading, over its items)
local MOST = 30 -- (rows made at most: as many as the greatest window shows)

local window, area, bosses, card, items, quests
local place, view -- what is shown: the place (an activity of the game's), "bosses" or "quests"
local bossList, itemList, questList = {}, {}, {}
local picked = {} -- map -> the boss chosen
local laidWidth, laidHeight = 0, 0

local function Addon(name)
	local addon = rawget(_G, name)
	return type(addon) == "table" and addon or nil
end

-- (the filter "better for me", kept for this character)
local function OnlyBetter() return ns.DB().onlyBetter and true or false end

-- What there is to show ----------------------------------------------------------------------------------------------------

function Place.HasBosses(activity) return activity ~= nil and ns.Loot.Has(activity.map) end

-- The place's quests for you, from the Quests module: nil without it (or an older one), or when it knows none there.
function Place.Quests(activity)
	local addon = Addon("WandererQuests")
	local where = activity and ns.Loot.Area(activity.map)
	if not (where and addon and addon.PlaceQuests) then return nil end
	local list = addon.PlaceQuests(where)
	return type(list) == "table" and list[1] and list or nil
end

-- Pieces ----------------------------------------------------------------------------------------------------------------------

-- A boss's round face: its picture as the game draws it, else a skull (its picture asked for: Loot.WantFace).
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local function Face(owner, size)
	local face = Skin.RoundPortrait(owner, size)
	face.ground = owner:CreateTexture(nil, "BORDER", nil, 1)
	face.ground:SetSize(size, size)
	face.ground:SetPoint("CENTER", face, "CENTER")
	face.ground:SetColorTexture(0.1, 0.09, 0.07, 1)
	Skin.RoundMask(owner, face.ground)
	face.skull = owner:CreateTexture(nil, "ARTWORK")
	face.skull:SetSize(size * 0.6, size * 0.6)
	face.skull:SetPoint("CENTER", face, "CENTER")
	face.skull:SetTexture(SKULL)
	function face:Draw(boss)
		local draw = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
		local drawn = boss.face and draw and pcall(draw, self, boss.face) or false
		self:SetShown(drawn)
		self.skull:SetShown(not drawn)
		if not drawn then ns.Loot.WantFace(boss) end
	end
	return face
end

local function DressBoss(row)
	row.face = Face(row, FACE)
	row.face:SetPoint("LEFT", row, "LEFT", 8, 0)
	row.sub = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.sub:SetJustifyH("LEFT")
	row.sub:SetWordWrap(false)
	-- (how many of its items are better for you: the family's green arrow)
	row.count = Skin.Text(row, "GameFontNormal", "good")
	row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
	row.arrow = Skin.Glyph(row, "up", 12, "OVERLAY")
	row.arrow:SetVertexColor(Skin.RGB("good"))
	row.arrow:SetPoint("RIGHT", row.count, "LEFT", -3, 0)
end

local function DressItem(row)
	row.sub = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.sub:SetJustifyH("LEFT")
	row.sub:SetWordWrap(false)
end

local function DressQuest(row)
	row.sign = row:CreateTexture(nil, "ARTWORK")
	row.sign:SetSize(18, 18)
	row.sign:SetPoint("LEFT", row, "LEFT", 10, 0)
	row.state = Skin.Chip(row)
	row.state:SetPoint("RIGHT", row, "RIGHT", -10, 0)
end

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

local function ChanceWords(item)
	if not item.chance then return "" end
	return L.CHANCE:format(item.chance < 1 and "< 1" or tostring(item.chance))
end

-- The words of the green chip: how much better, or that the place is empty or the item of use.
local function BetterWords(judged)
	if not judged.better then return nil end
	if judged.state == "better" then return L.BETTER_BY:format(math.max(1, math.floor((judged.percent or 0) + 0.5))) end
	return L.BETTER_NEW
end

-- A boss chosen from elsewhere (its encounter), for when its place is shown.
function Place.Pick(activity, boss) if activity and activity.map then picked[activity.map] = boss end end

-- Drawing ---------------------------------------------------------------------------------------------------------------------

local function Chosen()
	for _, boss in ipairs(bossList) do
		if boss.id == picked[place.map] then return boss end
	end
	return bossList[1]
end

local function PaintBosses()
	if not place or view ~= "bosses" then return end
	local chosen = Chosen()
	local offset = bosses:Clamp(#bossList)
	for index, row in ipairs(bosses.rows) do
		local boss = bossList[offset + index]
		row:Fill(boss and { boss = boss, name = boss.name, tip = boss.name, color = { Skin.RGB(boss == chosen and "gold" or "text") } }, boss ~= nil and boss == chosen)
		if boss then
			row.face:Draw(boss)
			local more = boss.better > 0
			row.count:SetText(more and tostring(boss.better) or "")
			row.arrow:SetShown(more)
			local lift = math.floor(Skin.LineHeight(row.sub) / 2 + 1)
			row.name:ClearAllPoints()
			row.name:SetPoint("LEFT", row, "LEFT", FACE + 20, lift)
			row.name:SetPoint("RIGHT", row, "RIGHT", more and -42 or -10, lift)
			row.sub:ClearAllPoints()
			row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
			row.sub:SetPoint("RIGHT", row.name, "RIGHT", 0, 0)
			row.sub:SetText(#boss.items > 0 and U.Plural(#boss.items, L.ITEMS_COUNT_ONE, L.ITEMS_COUNT) or L.LOOT_TO_FIND)
		end
	end
end

local function PaintItems()
	if not place or view ~= "bosses" then return end
	local offset = items:Clamp(#itemList)
	for index, row in ipairs(items.rows) do
		local one = itemList[offset + index]
		local judged = one and one.judged
		row:Fill(one and { id = judged.id, name = judged.name, link = judged.link, icon = judged.icon, quality = judged.quality }, false,
			one and { chance = ChanceWords(one.item) }, one and BetterWords(judged), "green")
		if one then
			local said = KindWords(judged.id)
			local plan = W.GearPlan()
			if plan and plan.has(judged.id) then said = Both(Skin.Colorize(L.PLAN_IN, "gold"), said) end
			if one.item.found then said = Both(said, L.SEEN_TIMES:format(one.item.found)) end
			row.sub:ClearAllPoints()
			local chip = row.chip:IsShown()
			-- (without a chip, the words stand under the name in its place)
			if not chip then
				local lift = math.floor(7 * math.max(1, Skin.TextScale()) + 0.5)
				row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, lift)
				row.name:SetPoint("RIGHT", row, "RIGHT", -(items.chanceRoom or 80), lift)
			end
			if chip then row.sub:SetPoint("LEFT", row.chip, "RIGHT", 8, 0) else row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2) end
			row.sub:SetWidth(math.max(40, row:GetWidth() - (items.chanceRoom or 80) - Skin.ROW.rich - 10 - (chip and row.chip:GetWidth() + 8 or 0)))
			row.sub:SetText(said)
		end
	end
end

local function PaintQuests()
	if not place or view ~= "quests" then return end
	local offset = quests:Clamp(#questList)
	local addon = Addon("WandererQuests")
	local open = addon and addon.SheetQuest and addon.SheetQuest(window)
	for index, row in ipairs(quests.rows) do
		local quest = questList[offset + index]
		local level = quest and tonumber(quest.level) or 0
		row:Fill(quest and { id = quest.id, name = quest.name, tip = quest.name,
			color = quest.finished and { Skin.RGB("muted") } or level > 0 and { W.QuestLevelColor(level) } or { Skin.RGB("text") } }, quest ~= nil and quest.id == open)
		if quest then
			quest.Sign(row.sign)
			row.state:Set(quest.chip or quest.words, quest.chip and quest.tone or "grey")
			row.name:ClearAllPoints()
			row.name:SetPoint("LEFT", row, "LEFT", 38, 0)
			row.name:SetPoint("RIGHT", row.state, "LEFT", -10, 0)
			row.name:SetText(level > 0 and ("[%d] %s"):format(level, quest.name) or quest.name)
		end
	end
end

-- The boss chosen: its heading, what its buttons can open, its items.
local function DrawCard(boss)
	card.face:Draw(boss)
	card.name:SetText(boss.name)
	local said = L.BOSS_RANK:format(boss.index, #bossList)
	if boss.kills > 0 then said = said .. "  ·  " .. U.Plural(boss.kills, L.BOSS_KILLS_ONE, L.BOSS_KILLS) end
	card.sub:SetText(said)
	local bestiary = Addon("WandererBestiary")
	card.sheet:SetShown(boss.npc ~= nil and bestiary ~= nil and bestiary.IsOn ~= nil and bestiary.IsOn() and bestiary.Known(boss.npc) and true or false)
	card.sheet.npc = boss.npc
	local maps = Addon("WandererMaps")
	card.plan:SetShown(maps ~= nil and maps.HasPlan ~= nil and maps.HasPlan(place.map) and true or false)
	-- (side by side from the right, whichever are there)
	card.sheet:ClearAllPoints()
	if card.plan:IsShown() then card.sheet:SetPoint("RIGHT", card.plan, "LEFT", -6, 0)
	else card.sheet:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -12) end
	local edge = card.sheet:IsShown() and card.sheet or card.plan:IsShown() and card.plan or nil
	card.name:SetPoint("RIGHT", edge or card, edge and "LEFT" or "RIGHT", -10, 0)
	-- (a long name in smaller words rather than cut)
	card.name:SetFontObject(Skin.FontFor("GameFontNormalLarge"))
	if card.name:IsTruncated() then card.name:SetFontObject(Skin.FontFor("GameFontNormal")) end
	local all = boss.judged
	card.better:SetShown(boss.better > 0 or OnlyBetter())
	card.better:SetLabel(L.ONLY_BETTER)
	card.better:Refresh()
	wipe(itemList)
	for _, one in ipairs(all) do
		if not OnlyBetter() or one.judged.better then itemList[#itemList + 1] = one end
	end
	PaintItems()
	-- (the items on their way, none here yet; no item known; none better for you)
	local fetching = boss.fetching > 0 and #all == 0
	if fetching then card.loading:Start(L.LOADING_LOOT) else card.loading:Stop() end
	local none = #itemList == 0 and not fetching
	card.none:SetShown(none)
	card.noneIcon:SetShown(none)
	if none then card.none:SetText(#boss.items == 0 and L.LOOT_UNKNOWN or L.LOOT_NONE_BETTER) end
end

-- Draws a view for a place: "bosses" or "quests".
function Place.Draw(activity, wanted)
	if not area then return end
	local another = place ~= activity or view ~= wanted
	if another then
		Place.HideSheets()
		bosses.offset, items.offset, quests.offset = 0, 0, 0
	end
	place, view = activity, wanted
	bosses:SetShown(view == "bosses")
	card:SetShown(view == "bosses")
	quests:SetShown(view == "quests")
	if view == "bosses" then
		bossList = ns.Loot.Bosses(place.map)
		for _, boss in ipairs(bossList) do boss.judged, boss.better, boss.fetching = ns.Loot.Items(boss) end
		PaintBosses()
		DrawCard(Chosen())
	else
		card.loading:Stop()
		questList = Place.Quests(place) or {}
		PaintQuests()
	end
end

-- The sheets of the other addons opened from here, put away with it.
function Place.HideSheets()
	if not window then return end
	local addon, bestiary = Addon("WandererQuests"), Addon("WandererBestiary")
	if addon and addon.HideSheet then addon.HideSheet(window) end
	if bestiary and bestiary.Hide then bestiary.Hide(window) end
end

-- Made once, its room given by the window (Place.Layout) -------------------------------------------------------------------------

function Place.Build(owner)
	window = owner
	area = CreateFrame("Frame", nil, owner)
	area:SetSize(600, 360)
	area:Hide()
	bosses = Skin.Table(area, { width = 230, rows = 6, most = MOST, rowHeight = Skin.ROW.rich, titles = false, icon = false, columns = {},
		onClick = function(entry)
			picked[place.map], items.offset = entry.boss.id, 0
			Place.HideSheets()
			PaintBosses()
			DrawCard(Chosen())
		end,
		onDraw = PaintBosses })
	bosses:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
	bosses:EachRow(DressBoss)
	card = Skin.Panel(area)
	card:SetSize(350, 360)
	card.face = Face(card, BIG_FACE)
	card.face:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -14)
	card.name = Skin.Text(card, "GameFontNormalLarge", "gold")
	card.name:SetPoint("TOPLEFT", card, "TOPLEFT", BIG_FACE + 28, -16)
	card.name:SetJustifyH("LEFT")
	card.name:SetWordWrap(false)
	card.sub = Skin.Text(card, "GameTooltipTextSmall", "soft")
	card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
	card.plan = Skin.SmallButton(card, L.PLAN, function()
		local maps = Addon("WandererMaps")
		if not (maps and maps.ShowPlan and maps.ShowPlan(place.map)) then Skin.Play("refuse") end
	end, L.PLAN_DESC, 24)
	card.plan:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -12)
	card.sheet = Skin.SmallButton(card, L.SHEET, function(self)
		local bestiary = Addon("WandererBestiary")
		if not (bestiary and self.npc) then return end
		if bestiary.Shown and bestiary.Shown(window) == self.npc then return bestiary.Hide(window) end
		bestiary.Show(self.npc, window)
	end, L.SHEET_DESC, 24)
	card.better = Skin.Check(card, L.ONLY_BETTER, OnlyBetter, function(on)
		ns.DB().onlyBetter = on or nil
		items.offset = 0
		DrawCard(Chosen())
	end, L.ONLY_BETTER_DESC)
	card.rule = Skin.Rule(card, false, 0.14)
	-- (a click: into the gear plan, or out of it)
	local function InPlan(entry)
		local plan = W.GearPlan()
		return plan, plan and plan.has(entry.id)
	end
	items = Skin.Table(card, { width = 330, rows = 4, most = MOST, rowHeight = Skin.ROW.rich, titles = false,
		columns = { { key = "chance", width = 62 } }, onClick = function(entry)
			local plan, inside = InPlan(entry)
			if not plan then return end
			local boss = Chosen()
			plan.set(entry.id, not inside, { from = place.name, note = boss and boss.name })
		end, linkTip = function(entry)
			local plan, inside = InPlan(entry)
			return plan and { inside and L.PLAN_CLICK_OUT or L.PLAN_CLICK } or nil
		end, onDraw = PaintItems })
	items:EachRow(DressItem)
	card.loading = Skin.Loading(card)
	card.loading:SetPoint("TOP", card, "TOP", 0, -(HEAD + 60))
	card.noneIcon = card:CreateTexture(nil, "ARTWORK")
	card.noneIcon:SetSize(44, 44)
	card.noneIcon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
	card.noneIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	card.noneIcon:SetDesaturated(true)
	card.noneIcon:SetAlpha(0.7)
	card.noneIcon:SetPoint("TOP", card, "TOP", 0, -(HEAD + 34))
	card.none = Skin.Text(card, "GameTooltipText", "soft")
	card.none:SetPoint("TOP", card.noneIcon, "BOTTOM", 0, -12)
	card.none:SetJustifyH("CENTER")
	quests = Skin.Table(area, { width = 600, rows = 6, most = MOST, rowHeight = Skin.ROW.normal, titles = false, icon = false, columns = {},
		onClick = function(entry)
			local addon = Addon("WandererQuests")
			if not addon then return end
			if addon.SheetQuest(window) == entry.id then addon.HideSheet(window) else addon.Sheet(entry.id, window) end
			PaintQuests()
		end,
		onDraw = PaintQuests })
	quests:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
	quests:EachRow(DressQuest)
	owner:HookScript("OnHide", Place.HideSheets)
	return area
end

-- (the bosses a third of the width; the chosen one's card the rest)
function Place.Layout(width, height)
	if not area then return end
	width, height = math.floor(width), math.floor(height)
	if width == laidWidth and height == laidHeight then return end
	laidWidth, laidHeight = width, height
	area:SetSize(width, height)
	local left = math.max(200, math.min(math.floor(320 * math.max(1, Skin.TextScale() / 1.3)), math.floor(width * 0.4)))
	bosses:Resize(left, height)
	card:SetSize(width - left - GAP, height)
	card:ClearAllPoints()
	card:SetPoint("TOPLEFT", area, "TOPLEFT", left + GAP, 0)
	local inner = width - left - GAP - 24
	card.rule:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -HEAD)
	card.rule:SetPoint("RIGHT", card, "RIGHT", -12, 0)
	card.better:ClearAllPoints()
	card.better:SetPoint("BOTTOMLEFT", card.rule, "TOPLEFT", BIG_FACE + 16, 6)
	items:ClearAllPoints()
	items:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -(HEAD + 8))
	items.chanceRoom = math.floor(74 * math.max(1, Skin.TextScale()))
	items:Resize(inner, height - HEAD - 16)
	card.none:SetWidth(math.min(340, inner - 20))
	card.loading:SetWidth(math.min(280, inner))
	quests:Resize(width, height)
end

function Place.SetShown(shown)
	if not area then return end
	area:SetShown(shown)
	if not shown then
		card.loading:Stop()
		if place then Place.HideSheets() end
		place, view = nil, nil
	end
end

-- (tests)
function Place.Frames() return { area = area, bosses = bosses, card = card, items = items, quests = quests } end
function Place.Lists() return bossList, itemList, questList end
