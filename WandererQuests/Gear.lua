local _, ns = ...
local L = ns.L

-- The gear tab: two character sheets side by side. On the left what you wear, slot by slot as on the game's
-- character sheet, and your characteristics; on the right, for each slot, the best piece a quest gives you
-- (from 6 levels below yours to 3 above, Wanderer's comparison for your branch), its gain, and your
-- characteristics if you wore them all. A click on a piece opens its quest's sheet: what to do, where.

local W = Wanderer
local U = W.Util
local Skin = W.Skin
local ItemClick = ns.ItemClick

local SIDE_GAP = 30
local TITLE = 22 -- (a sheet's title, above its slots)
local ROW_LEAST, ROW_MOST = 30, 70 -- (a slot's height, as the window gives room)
local NOTE = 16 -- (the note at the foot)
local TWO_LINES = 46 -- (a slot's height from which its item's name may take two lines above its quest)
local WAIT_MOST = 5 -- (seconds: a reward the game never answers for, the sheet drawn without it)
-- The slots as on the character sheet: two columns (the game's slot ids, Data.lua's groups).
local COLUMNS = {
	{ { 1, "head" }, { 2, "neck" }, { 3, "shoulder" }, { 15, "back" }, { 5, "chest" }, { 9, "wrist" }, { 10, "hand" },
		{ 6, "waist" }, { 7, "legs" } },
	{ { 8, "feet" }, { 11, "finger", 1 }, { 12, "finger", 2 }, { 13, "trinket", 1 }, { 14, "trinket", 2 },
		{ 16, "weapons" }, { 17, "offhand" }, { 18, "ranged" } },
}
-- The characteristics said under each sheet: the game's own names, the item stats that change them.
local STATS = {
	{ "SPELL_STAT1_NAME", "ITEM_MOD_STRENGTH_SHORT", 1 }, { "SPELL_STAT2_NAME", "ITEM_MOD_AGILITY_SHORT", 2 },
	{ "SPELL_STAT3_NAME", "ITEM_MOD_STAMINA_SHORT", 3 }, { "SPELL_STAT4_NAME", "ITEM_MOD_INTELLECT_SHORT", 4 },
	{ "SPELL_STAT5_NAME", "ITEM_MOD_SPIRIT_SHORT", 5 }, { "ARMOR", "RESISTANCE0_NAME" },
}

local view

-- Your characteristics now: { stat key = value }.
local function Current()
	local values = {}
	for _, stat in ipairs(STATS) do
		if stat[3] then
			local _, value = U.Safe(UnitStat, "player", stat[3])
			values[stat[2]] = U.Clean(value) or 0
		else
			local _, value = U.Safe(UnitArmor, "player")
			values[stat[2]] = U.Clean(value) or 0
		end
	end
	return values
end

-- One slot's square: its item's icon in its quality's edge, its name, a line under it.
local function Slot(parent)
	local slot = CreateFrame("Button", nil, parent)
	slot:SetHeight(Skin.ROW.normal - 2)
	slot.icon = Skin.Icon(slot, Skin.ROW.normal - 6)
	slot.icon:SetPoint("LEFT")
	slot.name = Skin.Text(slot, "GameFontHighlightSmall", "text")
	slot.name:SetPoint("TOPLEFT", slot.icon, "TOPRIGHT", 7, -2)
	slot.name:SetPoint("RIGHT", slot, "RIGHT", -2, 0)
	slot.name:SetJustifyH("LEFT")
	slot.name:SetWordWrap(false)
	slot.under = Skin.Text(slot, "GameTooltipTextSmall", "muted")
	slot.under:SetPoint("TOPLEFT", slot.name, "BOTTOMLEFT", 0, -2)
	slot.under:SetPoint("RIGHT", slot, "RIGHT", -2, 0)
	slot.under:SetJustifyH("LEFT")
	slot.under:SetWordWrap(false)
	slot.mark = slot:CreateTexture(nil, "BACKGROUND")
	slot.mark:SetAllPoints()
	slot.mark:SetColorTexture(Skin.RGB("good", Skin.CHOSEN))
	slot.mark:Hide()
	-- (the quest that gives it, in whole under the item: its line may be cut by a narrow window)
	slot:HookScript("OnEnter", function(self)
		Skin.ShowGameTip(self, self.link, "ANCHOR_RIGHT", function(owner) return owner.questName end)
	end)
	slot:HookScript("OnLeave", function(self) Skin.HideTip(self) end)
	-- (a modified click first, the game's way; else what the sheet does with it)
	slot:SetScript("OnClick", function(self)
		if ItemClick(self.link) then return end
		if self.onPick then self.onPick(self) end
	end)
	return slot
end

-- A sheet: its title, its slots in two columns, its characteristics under them.
local function Sheet(parent, title, width)
	local sheet = CreateFrame("Frame", nil, parent)
	sheet:SetWidth(width)
	sheet.title = Skin.Caps(sheet, title, "kicker")
	sheet.title:SetPoint("TOPLEFT")
	sheet.slots = {}
	for index, list in ipairs(COLUMNS) do
		for _, spec in ipairs(list) do
			local slot = Slot(sheet)
			slot.spec, slot.column = spec, index
			sheet.slots[#sheet.slots + 1] = slot
		end
	end
	sheet.stats = {}
	for index, stat in ipairs(STATS) do
		local line = Skin.Text(sheet, "GameTooltipTextSmall", "soft")
		line.stat = stat
		sheet.stats[index] = line
	end
	-- Its pieces placed for a width and a row's height (again when the window changes), its characteristics on
	-- "across" columns.
	function sheet:Resize(newWidth, rowHeight, across)
		self.width, self.row = newWidth, rowHeight
		self:SetWidth(newWidth)
		local column = (newWidth - 12) / 2
		local rows = {}
		for _, slot in ipairs(self.slots) do
			rows[slot.column] = (rows[slot.column] or 0) + 1
			slot:SetHeight(rowHeight - 2)
			slot:SetWidth(column)
			slot:ClearAllPoints()
			slot:SetPoint("TOPLEFT", self, "TOPLEFT", (slot.column - 1) * (column + 12), -(TITLE + (rows[slot.column] - 1) * rowHeight))
			-- (a long name on two lines where nothing is said under it, or where the slot is tall enough)
			local two = (slot.under:GetText() or "") == "" or rowHeight - 2 >= TWO_LINES * math.max(1, Skin.TextScale())
			slot.name:SetWordWrap(two)
			slot.name:SetMaxLines(two and 2 or 1)
		end
		local top = -(TITLE + #COLUMNS[1] * rowHeight + 8)
		self.line = self.line or 16
		for index, line in ipairs(self.stats) do
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", self, "TOPLEFT", ((index - 1) % across) * (newWidth / across), top - math.floor((index - 1) / across) * self.line)
			line:SetWidth(newWidth / across - 6)
			line:SetJustifyH("LEFT")
			line:SetWordWrap(false)
		end
	end
	sheet:Resize(width, Skin.ROW.normal, 3)
	return sheet
end

-- The best quest pieces: slot group -> { the best, the second (rings, trinkets) }; none before you say what
-- you play.
local function Best()
	local best = {}
	if not W.PlayChoice() then return best end
	for _, place in ipairs(ns.Places("gear")) do
		local list = {}
		for _, id in ipairs(ns.GearQuestIds(place.id)) do
			local found = ns.GearGain(id)
			if found and #list < 2 then list[#list + 1] = { id = id, gain = found.gain, link = found.link } end
		end
		best[place.id] = list
	end
	return best
end

local function Fill(slot, link, under, chosen)
	slot.link = link
	if link then
		local name, _, quality = U.ItemInfo(U.ItemID(link) or 0)
		slot.icon:Set(U.ItemIcon(U.ItemID(link) or 0), quality or 1)
		slot.name:SetText(name or "")
		Skin.Quality(slot.name, quality or 1)
	else
		slot.icon:Set(nil, 0)
		slot.name:SetText("")
	end
	slot.under:SetText(under or "")
	-- (a place with no piece: its words alone, on two lines if they are long; else under the name, on one)
	local alone = link == nil
	slot.under:ClearAllPoints()
	if alone then
		slot.under:SetPoint("LEFT", slot.icon, "RIGHT", 7, 0)
	else
		slot.under:SetPoint("TOPLEFT", slot.name, "BOTTOMLEFT", 0, -2)
	end
	slot.under:SetPoint("RIGHT", slot, "RIGHT", -2, 0)
	slot.under:SetWordWrap(alone)
	slot.under:SetMaxLines(alone and 2 or 1)
	slot.mark:SetShown(chosen or false)
end

-- Some rewards still come from the game: said, rather than "no better piece" before they are read.
local function Waiting()
	if not ns.GearWaiting() then
		view.since = nil
		return false
	end
	if not view.since then
		view.since = GetTime()
		C_Timer.After(WAIT_MOST, function() if view.since and view:IsShown() then ns.DrawGear() end end)
	end
	return GetTime() - view.since < WAIT_MOST
end

function ns.DrawGear()
	if not view then return end
	view.chosen = W.PlayChoice() ~= nil
	view.play:Refresh()
	-- (Wanderer's comparison turned off: nothing is judged, said so)
	local compared = W.ComparisonOn()
	if not compared then view.chosen = false end
	view.pick:SetText(compared and L.GEAR_PICK or L.COMPARE_OFF)
	view.pick:SetShown(not view.chosen)
	view.judged = view.chosen and not Waiting()
	if view.chosen and not view.judged then view.loading:Start(L.LOADING_REWARDS) else view.loading:Stop() end
	for _, slot in ipairs(view.quests.slots) do slot:SetShown(view.judged) end
	for _, line in ipairs(view.quests.stats) do line:SetShown(view.judged) end
	local now = Current()
	local projected = {}
	for key, value in pairs(now) do projected[key] = value end
	local best = Best()
	for index, slot in ipairs(view.worn.slots) do
		local id, group, which = slot.spec[1], slot.spec[2], slot.spec[3] or 1
		local worn = U.Clean(U.Safe(GetInventoryItemLink, "player", id))
		Fill(slot, worn, worn and "" or Skin.Colorize(L.GEAR_EMPTY, "muted"))
		local target = view.quests.slots[index]
		local piece = best[group] and best[group][which]
		target.quest = piece and piece.id
		if piece then
			local quest = ns.Quest(piece.id)
			target.questName = quest and ns.QuestName(quest) or nil
			Fill(target, piece.link, Skin.Colorize(L.GEAR_GAIN:format(piece.gain), "good") .. "  " .. (target.questName or ""),
				true)
			-- (what it would change: its stats against what you wear there)
			local mine, theirs = U.ItemStats(piece.link), worn and U.ItemStats(worn) or {}
			for _, stat in ipairs(STATS) do
				projected[stat[2]] = projected[stat[2]] + (mine[stat[2]] or 0) - (theirs[stat[2]] or 0)
			end
		else
			target.questName = nil
			Fill(target, nil, Skin.Colorize(view.chosen and L.GEAR_NONE or "", "muted"))
		end
	end
	for index, stat in ipairs(STATS) do
		local label = _G[stat[1]] or stat[1]
		view.worn.stats[index]:SetText(L.GEAR_STAT:format(label, now[stat[2]]))
		local change = projected[stat[2]] - now[stat[2]]
		view.quests.stats[index]:SetText(L.GEAR_STAT:format(label, projected[stat[2]])
			.. (change > 0 and Skin.Colorize("  +" .. change, "good") or ""))
	end
	-- (the words are told: the columns of the characteristics chosen again)
	if view.width then view:Resize(view.width, view.height) end
end

-- Built once, in the window's right part and left list's place.
function ns.GearView(parent, width)
	view = CreateFrame("Frame", nil, parent)
	local half = math.floor((width - SIDE_GAP) / 2)
	-- What you play, on top: chosen by you, kept; the best pieces are judged for it.
	local label = Skin.Text(view, "GameTooltipTextSmall", "label")
	label:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -6)
	label:SetText(L.PLAY_CHOICE)
	view.play = Skin.Dropdown(view, W.PlayChoices, function() return W.PlayChoice() end, function(id)
		W.PlayChoice(id)
		ns.ForgetGear()
		ns.DrawGear()
	end, L.PLAY_CHOICE_PICK)
	view.play:SetPoint("LEFT", label, "RIGHT", 10, 0)
	Skin.Tooltip(view.play, L.PLAY_CHOICE_DESC)
	view.worn = Sheet(view, L.GEAR_WORN, half)
	view.worn:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -36)
	view.worn:SetPoint("BOTTOM")
	view.quests = Sheet(view, L.GEAR_BEST, half)
	view.quests:SetPoint("TOPLEFT", view.worn, "TOPRIGHT", SIDE_GAP, 0)
	view.quests:SetPoint("BOTTOM")
	-- (before a choice: what to do)
	view.pick = Skin.Text(view.quests, "GameTooltipText", "muted")
	view.pick:SetPoint("TOPLEFT", view.quests, "TOPLEFT", 0, -40)
	view.pick:SetWidth(half)
	view.pick:SetJustifyH("LEFT")
	view.loading = Skin.Loading(view.quests)
	view.loading:SetPoint("TOP", view.quests, "TOP", 0, -60)
	view:SetScript("OnHide", function(self) self.since = nil end)
	-- (taller: the slots take the room, up to a roomy row)
	function view:Resize(newWidth, height)
		self.width, self.height = newWidth, height
		local part = math.floor((newWidth - SIDE_GAP) / 2)
		-- (the characteristics' lines as tall as their words; three of them at most, then the note)
		local line = math.max(16, math.floor(U.Measure(self.worn.stats[1], "GetStringHeight", 12) + 4))
		self.worn.line, self.quests.line = line, line
		local row = height and Skin.Within(math.floor((height - 36 - TITLE - 8 - 3 * line - math.max(NOTE, U.Measure(self.note, "GetStringHeight", 12) + 6)) / #COLUMNS[1]), math.max(ROW_LEAST, 2 * (line - 4) + 10), ROW_MOST) or Skin.ROW.normal
		-- (the characteristics read across from one sheet to the other: the same columns on both, three when the longest
		-- line fits in one, else two)
		local need = 0
		for _, sheet in ipairs({ self.worn, self.judged and self.quests or nil }) do
			for _, stat in ipairs(sheet.stats) do need = math.max(need, U.Measure(stat, "GetStringWidth", 0)) end
		end
		local across = part / 3 - 6 >= need and 3 or 2
		self.worn:Resize(part, row, across)
		self.quests:Resize(part, row, across)
		self.pick:SetWidth(part)
		self.loading:SetWidth(math.min(280, part))
	end
	local rule = Skin.Rule(view, true, 0.2)
	-- (the game look: no line between the two sheets, the game draws none)
	if Skin.GameWindows() then rule:SetAlpha(0) end
	rule:SetPoint("TOPLEFT", view.worn, "TOPRIGHT", SIDE_GAP / 2, 0)
	rule:SetPoint("BOTTOM", view, "BOTTOM")
	-- A click on a piece: its quest's sheet.
	for _, slot in ipairs(view.quests.slots) do
		slot.onPick = function(self)
			local quest = self.quest and ns.Quest(self.quest)
			if quest then ns.ShowSheet(quest, ns.Window()) end
		end
	end
	view.note = Skin.Text(view, "GameTooltipTextSmall", "muted")
	view.note:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
	view.note:SetText(L.GEAR_NOTE)
	view:Hide()
	return view
end
