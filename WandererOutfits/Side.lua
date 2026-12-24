local _, ns = ...
local L = ns.L

-- The side pane of Wanderer's character sheet: the game's reputation, currency, skills, PvP and statistics pages in
-- Wanderer's own window beside the sheet (the sheet stays open), never through the game's frames. One page at a time
-- under tabs, the same way on each: a band of key figures, a search, the pinned lines first, the lines in groups
-- that fold, a bar and a value on each, and under them the detail of the line chosen with what can be done to it.
-- What the pane remembers is this character's (WandererOutfitsDB.side): the page, the pins, the folded groups, the
-- place in each list, the line chosen. Its data: SideData.lua.
--
-- How the sheet joins it (Sheet.lua):
--   ns.SideToggle(page) the sheet's foot links: the page, its link again closing it (page: a key of ours, or the
--     game's frame name, "ReputationFrame"); true when it is handled, false when the pane cannot be (the sheet is not
--     shown, Outfits is off, the game's character panel is turned off): the game's own page then, as before
--   ns.SideOpen(page), ns.SideClose(), ns.SideIsOpen(), ns.SidePage(), ns.SideAttach(sheetFrame)
-- The pane closes with the sheet by itself (a hook on its hiding, made at the first opening or by SideAttach).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local D = ns.SideData

local WIDTH, MIN_WIDTH, MAX_WIDTH = 440, 340, 640 -- the drawer, stuck to the sheet's edge: its width is yours (this character's)
local TAB_W, TAB_H = 44, 42 -- a bookmark on its outer edge
local SLIDE = 0.17 -- seconds to come out or go in
local ROW = Skin and Skin.ROW.rich -- a line of the list (larger words: read again in Build)
local VALUE = 112 -- its value, at the right
local EDGE = 8 -- (the air kept at a line's right end)
local DETAIL_BASE = 109 -- the detail under the list, with no action line and no other character (see DrawDetail)
local ACTION_ROW = 26 -- a line of its actions
local detailHeight = DETAIL_BASE
local fitting = false
local BAND = 38 -- the key figures
local PLACES, placesFrom = 3, 0 -- the places under a line chosen, seen at once; those passed
local NAME = "WandererOutfitsSide"

local side, owner, page, snapshot, picked
local search = ""
local flat = {} -- what the list shows now: headers and lines
local hooked = setmetatable({}, { __mode = "k" })
local soon, slowSoon, refresh
local On, PanelOff, retired, clip
-- The room the drawer slides in, past what it needs: its frame's edges, the game's title bar over its top, drawn outside its rect.
local CLIP_TOP, CLIP_BOTTOM, CLIP_OUT = 40, 24, 24
local told, broken = false, nil

local progress, going = 0, 0 -- how far out of the sheet's edge (0 to 1) and where it is going
local slider = CreateFrame("Frame")
local function Still()
	slider:SetScript("OnUpdate", nil)
	going = 0
end

-- The bookmarks ---------------------------------------------------------------------------------------------------------
-- One for each page, on the sheet's outer edge as long as the sheet is open (the drawer shut or not), on the drawer's
-- outer edge once it is out: the same side as the drawer, left when it comes out on the left. A click opens that page
-- (through the sheet's own link, which falls back to the game's page when the drawer cannot), the click on the page shown
-- shuts it. None is chosen with the drawer shut.
local tabs -- { order, byKey, look }
local leftSide = false -- the side the drawer comes out on (decided when it comes; guessed while it is shut)

-- The side with room for the drawer and its bookmarks, as Skin.Beside would choose it (without moving anything).
local function PickSide()
	if not owner then return false end
	local scale = owner:GetEffectiveScale() or 1
	local left, right = (owner:GetLeft() or 0) * scale, (owner:GetRight() or 0) * scale
	local screen = (UIParent:GetRight() or 0) * (UIParent:GetEffectiveScale() or 1)
	local need = (ns.SideWidth() + TAB_W) * scale
	return right + need > screen and left - need >= 0
end

local function Usable()
	return On() and not PanelOff()
end

-- Whether the drawer can open now (what SideOpen would not refuse before trying): else the bookmarks click the game's own page.
local function CanOpen() return Usable() and not broken end

function ns.SidePlaceTabs()
	if not (tabs and owner) then return end
	local drawer = side ~= nil and side:IsShown()
	local anchor = drawer and side or owner
	local left = drawer and side.onLeft or leftSide
	local shown = owner:IsShown() and Usable()
	local visible = 0
	local r, g, b, opacity = Skin.WindowColors()
	if tabs.look then r, g, b, opacity = 0, 0, 0, 0.6 end
	for _, tab in ipairs(tabs.order) do
		-- (a page the game does not have: no bookmark)
		local has = rawget(_G, D.pages[tab.key].frame) ~= nil
		tab:SetShown(shown and has)
		tab.ground:SetColorTexture(r, g, b, opacity)
		-- (after the tab is shown: what it does read for the tab as it is; in a fight as it was, the kit reads it again after)
		if tab.over and not InCombatLockdown() then tab.over:Refresh() end
		if shown and has then
			visible = visible + 1
			local out = tab.chosen and 5 or 0
			local drop = -(60 + (visible - 1) * (TAB_H + 6))
			tab:ClearAllPoints()
			tab.mark:ClearAllPoints()
			if left then
				tab:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -out, drop)
				tab.mark:SetPoint("TOPRIGHT", tab, "TOPRIGHT", 0, 0)
				tab.mark:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
			else
				tab:SetPoint("TOPLEFT", anchor, "TOPRIGHT", out, drop)
				tab.mark:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, 0)
				tab.mark:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
			end
		end
	end
end

local function MakeTabs()
	tabs = { order = {}, byKey = {}, look = Skin.GameWindows() and true or false }
	for index, key in ipairs(D.order) do
		-- (a secure button: when the drawer cannot open, its click is the game's own tab's, clean; else only our PostClick)
		local frame = D.pages[key].frame
		local function Clicked()
			Skin.Play("click")
			-- (the drawer, or the game's own tab clicked by this button before us when it cannot be: the drawer then refuses,
			-- and says why in the sheet's log)
			ns.SheetOpenPage(frame)
		end
		-- (our own button; the kit lays a secure one over it, from outside the sheet, when the game's tab must be the click)
		local tab = CreateFrame("Button", nil, owner)
		tab:SetScript("OnClick", Clicked)
		tab.over = Skin.SecureInside(tab, "WandererOutfitsBookmark" .. key, function()
			local game = (not CanOpen()) and ns.GameTab(frame) or nil
			return game and { "click", game } or nil
		end, Clicked, { sound = false })
		tab:SetSize(TAB_W, TAB_H)
		tab.key = key
		-- (never where the controller starts: the sheet's own pieces first)
		tab.padHeading, tab.padOutside = true, true -- (it stands beside the sheet)
		tab.ground = tab:CreateTexture(nil, "BACKGROUND")
		tab.ground:SetAllPoints()

		tab.icon = Skin.Icon(tab, 30)
		tab.icon:SetPoint("CENTER", tab, "CENTER", 0, 0)
		tab.icon:Set(D.TabIcon(key))
		tab.mark = tab:CreateTexture(nil, "OVERLAY")
		local gold = Skin.COLORS.gold
		tab.mark:SetColorTexture(gold[1], gold[2], gold[3], 1)
		tab.mark:SetWidth(3)
		tab.mark:Hide()
		tab:SetScript("OnEnter", function(self)
			Skin.ShowTip(self, { D.pages[key].title() }, ns.SideTipAnchor(self))
		end)
		tab:SetScript("OnLeave", function(self) Skin.HideTip(self, true) end)
		tabs.byKey[key] = tab
		tabs.order[index] = tab
	end
	function tabs:Select(key)
		self.chosen = key
		for _, tab in ipairs(self.order) do
			local on = key ~= nil and tab.key == key
			tab.chosen = on
			tab:SetAlpha(on and 1 or 0.72)
			tab.mark:SetShown(on)
			local c = on and Skin.COLORS.gold or Skin.COLORS.text
			tab.icon.edges.Color(c[1], c[2], c[3], on and 1 or 0.2)
		end
		ns.SidePlaceTabs()
	end
	tabs:Select(nil)
end

-- The controller back on a page's bookmark (the drawer shut by its button: the focus goes where it came from).
function ns.SideFocusTab(key)
	-- (a moment after the controller's own turn to the sheet, which comes with the drawer's hiding)
	C_Timer.After(0, function()
		C_Timer.After(0, function()
			local tab = tabs and tabs.byKey[key]
			if tab and tab:IsVisible() and owner then Skin.PadChoose(tab, owner) end
		end)
	end)
end
function ns.SideTabs() return tabs end

function On() return ns.On() end

-- (the game's rule that turns its character panel off: its pages are not ours to show either)
function PanelOff()
	local rules, enum = rawget(_G, "C_GameRules"), rawget(_G, "Enum")
	local rule = enum and enum.GameRule and enum.GameRule.CharacterPanelDisabled
	return rule and rules and rules.IsGameRuleActive and Clean(Safe(rules.IsGameRuleActive, rule)) == true or false
end

-- What the pane remembers, for this character.
local function Mem()
	local db = ns.DB()
	db.side = type(db.side) == "table" and db.side or {}
	for _, part in ipairs({ "pins", "fold", "scroll", "pick" }) do
		if type(db.side[part]) ~= "table" then db.side[part] = {} end
	end
	return db.side
end
local function PageMem(part, key)
	local all = Mem()[part]
	all[key] = type(all[key]) == "table" and all[key] or {}
	return all[key]
end

-- The drawer's width: the one you gave it with its corner (kept for this character), else its first.
function ns.SideWidth()
	if side then return side:GetWidth() end
	local kept = ns.DB().side and ns.DB().side.size
	return Skin.Within(tonumber(kept and kept[1]) or WIDTH, MIN_WIDTH, MAX_WIDTH)
end

-- Reading ----------------------------------------------------------------------------------------------------------

-- (reading opens the game's closed headers and shuts them again: the events that gives are ours, not a change to read again)
local reading = false
local function Read(key)
	if not reading then
		reading = true
		C_Timer.After(0, function() reading = false end)
	end
	local ok, snap = pcall(function() return D.pages[key].Read() end)
	if not ok or type(snap) ~= "table" then snap = { groups = {}, figures = {}, empty = L.SIDE_UNAVAILABLE } end
	snap.groups, snap.figures = snap.groups or {}, snap.figures or {}
	if snap.mine then D.Remember(key, snap.mine) end
	return snap
end

local function Find(id)
	if not (snapshot and id) then return nil end
	for _, group in ipairs(snapshot.groups) do
		for _, entry in ipairs(group.entries) do
			if entry.id == id then return entry, group end
		end
	end
end

-- The lines and headers for the list, from the page read: the pinned first, a group under its header unless folded;
-- a search shows every line it finds, folded or not, each saying its group.
local function Compose()
	flat = {}
	if not snapshot then return end
	local folds, pins = PageMem("fold", page), PageMem("pins", page)
	local query = U.Fold(search)
	local searching = query ~= ""
	local pinned, groups = {}, {}
	for _, group in ipairs(snapshot.groups) do
		local kept = {}
		for _, entry in ipairs(group.entries) do
			if not searching or U.Matches(entry.name .. " " .. group.title, query, true) then
				if pins[entry.id] then pinned[#pinned + 1] = entry else kept[#kept + 1] = entry end
			end
		end
		if kept[1] then groups[#groups + 1] = { key = group.key, title = group.title, entries = kept, folded = group.folded } end
	end
	local function Add(key, title, entries, folded)
		flat[#flat + 1] = { header = title .. " (" .. #entries .. ")", groupKey = key, folded = folded }
		if folded then return end
		for _, entry in ipairs(entries) do flat[#flat + 1] = entry end
	end
	if pinned[1] then Add("*pin", L.SIDE_PINNED, pinned, not searching and folds["*pin"] == true) end
	for _, group in ipairs(groups) do
		local folded = false
		if not searching then
			folded = folds[group.key]
			if folded == nil then folded = group.folded == true end
		end
		Add(group.key, group.title, group.entries, folded)
	end
	-- (the words under the name: what comes next; in a search, its group first)
	for _, entry in ipairs(flat) do
		if not entry.header then
			local _, group = Find(entry.id)
			local words = entry.nextRow or entry.next
			entry.shownNext = searching and group and words and (group.title .. " · " .. words) or (searching and group and group.title) or words
			entry.tipBase = entry.tipBase or entry.tip or {}
			local base = {}
			for _, line in ipairs(entry.tipBase) do base[#base + 1] = line end
			base[#base + 1] = pins[entry.id] and L.SIDE_UNPIN_HINT or L.SIDE_PIN_HINT
			entry.tipShown = base
			if entry.dim and not entry.color then entry.grey = true end
		end
	end
end

-- The list --------------------------------------------------------------------------------------------------------

local function ToggleFold(header)
	local folds = PageMem("fold", page)
	local now = header.folded
	folds[header.groupKey] = not now
	Compose()
	side.list.offset = math.min(side.list.offset, math.max(0, #flat - side.list.count))
	ns.SideDraw()
end

local function Pins() return PageMem("pins", page) end

local function TogglePin(entry)
	if not (entry and entry.id) then return end
	local pins = Pins()
	if pins[entry.id] then pins[entry.id] = nil else pins[entry.id] = true end
	Skin.Play("mark")
	Compose()
	ns.SideDraw()
end

local function Choose(entry)
	picked = entry and entry.id or nil
	placesFrom = 0
	Mem().pick[page] = picked
	ns.SideDraw()
end

-- (the value at a line's top right, so what comes next may run under it to the line's end; alone on its line, in the middle;
-- the kit's table puts its columns back as its width changes: said again then)
local function PlaceValue(row)
	local value = row.cells.value
	value:ClearAllPoints()
	if row.lone then value:SetPoint("RIGHT", row, "RIGHT", -EDGE, 0) else value:SetPoint("TOPRIGHT", row, "TOPRIGHT", -EDGE, -10) end
end

-- A line of the list drawn beyond what the kit's table does: its words under its name, its bar, a star when it is
-- pinned; a header with its fold sign.
local function Dress(row, entry)
	local header = entry and entry.header ~= nil
	-- (a header: its fold button is the controller's stop, not the line under it)
	row.padPass = header and true or nil
	row.fold:SetShown(header)
	row.sign:SetShown(header)
	row.pin:SetShown(not header and entry ~= nil and Pins()[entry.id] == true)
	row.bar:SetShown(false)
	row.next:SetShown(false)
	if not entry then return end
	if header then
		row.header:ClearAllPoints()
		row.header:SetPoint("LEFT", row, "LEFT", 28, 0)
		if not Skin.FoldSign(row.sign, entry.folded) then
			Skin.SetGlyph(row.sign, entry.folded and "chevron" or "down")
			row.sign:SetSize(10, 10)
			local c = Skin.COLORS.label
			row.sign:SetVertexColor(c[1], c[2], c[3])
		end
		return
	end
	local after = entry.shownNext ~= nil and entry.shownNext ~= ""
	row.lone = entry.share == nil and not after
	PlaceValue(row)
	-- (the name takes all the value shown leaves)
	local value = row.cells.value
	local right = -(EDGE + 12 + math.ceil(math.min(value:GetWidth() or VALUE, U.Measure(value, "GetStringWidth", VALUE) or VALUE)))
	row.name:ClearAllPoints()
	if row.lone then
		row.name:SetPoint("LEFT", row, "LEFT", ROW + 6, 0)
		row.name:SetPoint("RIGHT", row, "RIGHT", right, 0)
	else
		row.name:SetPoint("TOPLEFT", row, "TOPLEFT", ROW + 6, -10)
		row.name:SetPoint("TOPRIGHT", row, "TOPRIGHT", right, -10)
	end
	local color = entry.color or (entry.grey and Skin.COLORS.muted)
	if color then row.name:SetTextColor(color[1], color[2], color[3]) end
	color = color or Skin.COLORS.text
	value:SetTextColor(color[1], color[2], color[3])
	row.next:SetText(entry.shownNext or "")
	row.next:SetShown(after)
	if entry.share ~= nil then
		row.bar:Set(entry.share)
		local c = entry.share >= 1 and Skin.COLORS.good or Skin.COLORS.gold
		if entry.color == Skin.COLORS.bad then c = entry.color end
		row.bar.fill:SetColorTexture(c[1], c[2], c[3], 0.9)
		row.bar:SetShown(true)
	end
end

local function DrawList()
	local list = side.list
	list:Clamp(#flat)
	local offset = list.offset
	if search == "" then Mem().scroll[page] = offset end
	for index, row in ipairs(list.rows) do
		local entry = flat[offset + index]
		if entry and index <= list.count then
			if entry.header then
				row:Fill(entry, false)
			else
				entry.tip = entry.tipShown or entry.tip
				row:Fill(entry, entry.id == picked, { value = entry.value or "" })
			end
		else
			row:Fill(nil)
		end
		Dress(row, row.entry)
	end
	local empty = list.empty
	-- (what the game has yet to send: the kit's loading words, never an empty page that looks final)
	local waits = snapshot and snapshot.loading and not flat[1]
	if waits then list.loading:Start(snapshot.empty) else list.loading:Stop() end
	if flat[1] or waits then
		empty:Hide()
	else
		empty:SetText(snapshot and (search ~= "" and L.NOTHING_FOUND or snapshot.empty) or "")
		empty:Show()
	end
end

-- The key figures --------------------------------------------------------------------------------------------------

local function DrawBand()
	local figures = snapshot and snapshot.figures or {}
	-- (a pinned statistic joins the figures of its page: what you follow, at a glance; the first of the list, those without
	-- room in the last one's tip)
	local list, more = {}, {}
	for _, fig in ipairs(figures) do list[#list + 1] = fig end
	if snapshot and snapshot.pinsInBand then
		local pins = Pins()
		for _, group in ipairs(snapshot.groups) do
			for _, entry in ipairs(group.entries) do
				if pins[entry.id] then
					if #list < #side.figures then list[#list + 1] = { label = entry.name, value = entry.value, tip = entry.name }
					else more[#more + 1] = L.SIDE_PAIR:format(entry.name, entry.value) end
				end
			end
		end
	end
	local width = side.band:GetWidth() > 10 and side.band:GetWidth() or ns.SideWidth() - 40
	local count, used = math.min(#side.figures, #list), 0
	local soft = Skin.COLORS.soft
	for index, slot in ipairs(side.figures) do
		local fig = list[index]
		slot:SetShown(fig ~= nil)
		if fig then
			slot.label:SetText(Skin.GameWindows() and fig.label or U.Upper(fig.label))
			slot.value:SetText(fig.value or "")
			slot.need = math.min(width, math.ceil(math.max(U.Measure(slot.label, "GetStringWidth", 40), U.Measure(slot.value, "GetStringWidth", 40))) + 2)
			used = used + slot.need
			slot.tip = { fig.label, { fig.value or "", 1, 1, 1 }, fig.tip and { fig.tip, soft[1], soft[2], soft[3] } or nil }
			if index == count then
				for _, words in ipairs(more) do slot.tip[#slot.tip + 1] = { words, soft[1], soft[2], soft[3] } end
			end
		end
	end
	-- (each as wide as its words, the room left shared between them; too many for one line: on two)
	local spare = math.max(0, (width - used - 12 * (count - 1)) / math.max(1, count))
	for index = 1, count do side.figures[index]:SetSize(side.figures[index].need + spare, BAND) end
	side.band:SetHeight(math.max(BAND, Skin.Flow(side.band, side.figures, 0, 0, width + 1, 12, 4)))
end

-- The detail --------------------------------------------------------------------------------------------------------

local function Others(entry)
	local others = D.Others(page, entry.id)
	if not others[1] then return nil, nil end
	local parts, all = {}, {}
	for index, one in ipairs(others) do
		local line = L.SIDE_PAIR:format(one.name, one.text)
		all[#all + 1] = line
		if index <= 2 then parts[#parts + 1] = line end
	end
	local text = L.SIDE_OTHERS_LINE:format(table.concat(parts, " · ")) .. (#others > 2 and (" " .. L.SIDE_OTHERS_MORE:format(#others - 2)) or "")
	table.insert(all, 1, L.SIDE_OTHERS_TITLE)
	return text, all
end

-- Where a tip goes so that it stays on the screen: toward the side of the screen with the room (left of what is hovered when
-- it stands in the right half, right of it in the left half).
local function TipAnchor(frame)
	local x = frame.GetCenter and frame:GetCenter()
	local scale = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
	local screen = (UIParent:GetRight() or 0) * (UIParent:GetEffectiveScale() or 1)
	if type(x) == "number" and screen > 0 and x * scale > screen / 2 then return "ANCHOR_LEFT" end
	return "ANCHOR_RIGHT"
end
ns.SideTipAnchor = TipAnchor

-- A tip on a frame of the drawer, put on the side that has room (text or lines, or a function giving them).
local function Tip(frame, lines)
	frame:HookScript("OnEnter", function(self) Skin.ShowTip(self, type(lines) == "function" and lines(self) or lines, TipAnchor(self)) end)
	frame:HookScript("OnLeave", function(self) Skin.HideTip(self, true) end)
end

-- The actions of the line (the pin is the star beside the title).
local function Actions(entry)
	local list = {}
	for _, action in ipairs(entry.detail and entry.detail.actions or {}) do list[#list + 1] = action end
	return list
end


-- The list's rows for the room the detail leaves them.
local function FitList()
	if fitting or not (side and owner) then return end
	local margin = Skin.Margin() + 8
	local used = margin + 26 + 8 + side.band:GetHeight() + 6 + 22 + 6
	fitting = true
	side.list:Resize(side:GetWidth() - margin * 2, math.max(ROW, (owner:GetHeight() or 0) - used - detailHeight - margin - 8))
	for _, row in ipairs(side.list.rows) do PlaceValue(row) end
	fitting = false
end

-- The places of the line chosen (whose defeats raise a faction, Reputation.lua): three at a time, the others by a click on the line
-- under them. Drawn from `bottom` up; gives the height taken.
local function PlaceRow(detail, index)
	local row = detail.places[index]
	if row then return row end
	row = CreateFrame("Button", nil, detail)
	detail.places[index] = row
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	Skin.HoverTint(hover)
	row.padTip = true
	row.value = Skin.Text(row, "GameTooltipText", "text")
	row.value:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	row.value:SetJustifyH("RIGHT")
	row.title = Skin.Text(row, "GameTooltipText", "text")
	row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -3)
	row.title:SetPoint("RIGHT", row.value, "LEFT", -8, 0)
	row.title:SetWordWrap(false)
	row.note = Skin.Text(row, "GameTooltipTextSmall", "soft")
	row.note:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
	row.note:SetPoint("RIGHT", row.value, "LEFT", -8, 0)
	row.note:SetWordWrap(false)
	row:SetScript("OnClick", function(self) if self.run then self.run() end end)
	Tip(row, function(self) return self.lines end)
	return row
end
local function Paint(text, role) text:SetTextColor(Skin.RGB(role)) end
local function DrawPlaces(detail, entry, bottom)
	local places = entry and entry.detail and entry.detail.places
	local rows = places and places.rows or {}
	for _, row in ipairs(detail.places) do row:Hide() end
	detail.placesTitle:SetShown(places ~= nil)
	detail.placesMore:SetShown(rows[PLACES + 1] ~= nil)
	detail.placesNote:SetShown(places ~= nil)
	if not places then return 0 end
	if placesFrom >= #rows then placesFrom = 0 end
	local height = ROW - 6
	local shown = math.min(PLACES, #rows - placesFrom)
	-- (what they lower, said of those shown; nobody any more at your standing: said)
	local lowers = nil
	for index = 1, shown do lowers = lowers or rows[placesFrom + index].lowers end
	detail.placesNote:SetText(rows[1] == nil and places.none or lowers or "")
	Paint(detail.placesNote, rows[1] == nil and "soft" or "bad")
	local small = math.ceil(U.Measure(detail.next, "GetLineHeight", 12)) + 6
	local foot = (rows[1] == nil or lowers or rows[PLACES + 1]) and small or 0
	detail.placesNote:ClearAllPoints()
	detail.placesNote:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 4, bottom + 2)
	detail.placesMore:ClearAllPoints()
	detail.placesMore:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, bottom)
	if rows[PLACES + 1] then
		detail.placesMore:SetLabel(L.REP_MORE:format(placesFrom + 1, placesFrom + shown, #rows) .. " " .. Skin.GlyphText("chevron", "label"))
		detail.placesNote:SetPoint("RIGHT", detail.placesMore, "LEFT", -8, 0)
		foot = math.max(foot, detail.placesMore:GetHeight() + 4)
	else
		detail.placesNote:SetPoint("RIGHT", detail, "RIGHT", 0, 0)
	end
	-- (three lines of room kept even on a last page of one: the list above does not jump at each click)
	local kept = math.min(PLACES, #rows)
	for index = 1, shown do
		local row, one = PlaceRow(detail, index), rows[placesFrom + index]
		row:ClearAllPoints()
		row:SetHeight(height)
		row:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 0, bottom + foot + (kept - index) * height)
		row:SetPoint("RIGHT", detail, "RIGHT", 0, 0)
		row.title:SetText(one.title)
		row.note:SetText(one.note)
		row.value:SetText(one.value)
		Paint(row.title, one.role)
		Paint(row.note, one.noteRole)
		Paint(row.value, one.role)
		row.run, row.lines = one.run, one.tip
		row:Show()
	end
	detail.placesTitle:ClearAllPoints()
	detail.placesTitle:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 0, bottom + foot + kept * height + 4)
	detail.placesTitle:SetText(places.title)
	return foot + kept * height + 4 + small
end

local function DrawDetail()
	local detail = side.detail
	local entry = Find(picked)
	-- (nothing in the list: its own words alone, no detail to choose)
	local none = entry == nil and not flat[1]
	detail.empty:SetShown(entry == nil and not none)
	detail.rule:SetShown(not none)
	for _, part in ipairs({ detail.title, detail.value, detail.bar, detail.next, detail.text, detail.others, detail.pin }) do part:SetShown(entry ~= nil) end
	detail.othersTip:SetShown(false)
	detail.textTip:SetShown(false)
	for _, button in ipairs(detail.buttons) do
		button:Hide()
		if button.over and not InCombatLockdown() then button.over:Hide() end
	end
	if not entry then
		DrawPlaces(detail, nil, 0)
		detailHeight = none and 0 or DETAIL_BASE
		detail:SetHeight(math.max(1, detailHeight))
		return FitList()
	end
	detail.title:SetText("A")
	local oneLine = U.Measure(detail.title, "GetStringHeight", 14)
	detail.title:SetText(entry.name or "")
	if entry.color then detail.title:SetTextColor(entry.color[1], entry.color[2], entry.color[3]) else detail.title:SetTextColor(Skin.COLORS.gold[1], Skin.COLORS.gold[2], Skin.COLORS.gold[3]) end
	detail.value:SetText(entry.value or "")
	-- (the title takes what the value and the star leave of the line)
	local inner = detail:GetWidth() > 10 and detail:GetWidth() or (ns.SideWidth() - 40)
	local valueWidth = U.Measure(detail.value, "GetStringWidth", 60)
	detail.title:SetWidth(math.max(60, inner - 24 - 8 - valueWidth - 8))
	-- (a long name on two lines, whole: what stands under it goes down as much)
	local extra = math.max(0, math.ceil(U.Measure(detail.title, "GetStringHeight", 14) - oneLine))
	for _, part in ipairs({ detail.bar, detail.next, detail.text }) do
		part:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, part.top - extra)
		part:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, part.top - extra)
	end
	local pinned = Pins()[entry.id] == true
	detail.pin.role = pinned and "gold" or "label"
	detail.pin:Tint(detail.pin.role)
	detail.bar:SetShown(entry.share ~= nil)
	if entry.share ~= nil then
		detail.bar:Set(entry.share)
		local c = entry.share >= 1 and Skin.COLORS.good or Skin.COLORS.gold
		detail.bar.fill:SetColorTexture(c[1], c[2], c[3], 0.9)
	end
	detail.next:SetText(entry.next or "")
	-- (what a line of the description holds is the line's; the rest in a tip)
	local lines = entry.detail and entry.detail.lines or {}
	local text = table.concat(lines, "\n")
	detail.text:SetText(text)
	detail.textTip.lines = #text > 90 and { entry.name, { text, 1, 1, 1 } } or nil
	detail.textTip:SetShown(detail.textTip.lines ~= nil)
	local others, all = nil, nil
	if entry.detail and entry.detail.others then others, all = Others(entry) end
	detail.others:SetText(others or "")
	detail.others:SetShown(others ~= nil)
	detail.othersTip.lines = all
	detail.othersTip:SetShown(all ~= nil)
	-- The actions: each measured, set in lines that fit the width, as many lines as it takes (the detail grows, the list
	-- above shrinks): never anything under the drawer's edge. A button wider than a line is cut to the line.
	local actions = Actions(entry)
	local x, row = 0, 0
	local places = {}
	for index, action in ipairs(actions) do
		local button = detail.buttons[index]
		if not button then
			button = Skin.SmallButton(detail, "", function(self)
				local run = self.action and self.action.run
				if not run then return end
				run()
				-- (what the game did, read again once it has answered)
				C_Timer.After(0.1, refresh)
			end)
			Tip(button, function(self) return self.action and self.action.tip end)
			detail.buttons[index] = button
		end
		button.action = action
		local label = action.label
		if action.game then label = label .. " " .. Skin.GlyphText("chevron", "label") end
		button:SetLabel(label)
		if button:GetWidth() > inner then button:SetWidth(inner) end
		if x > 0 and x + button:GetWidth() > inner then x, row = 0, row + 1 end
		places[index] = { x = x, row = row }
		x = x + button:GetWidth() + 6
	end
	local rows = #actions > 0 and (row + 1) or 0
	-- (a line of actions as tall as its buttons: larger words make them taller)
	local lineHeight = ACTION_ROW
	for index = 1, #actions do lineHeight = math.max(lineHeight, (detail.buttons[index]:GetHeight() or 0) + 6) end
	local bottom = (others and 16 or 0) + rows * lineHeight
	detailHeight = DETAIL_BASE + extra + bottom + DrawPlaces(detail, entry, bottom + 4)
	detail:SetHeight(detailHeight)
	for index, action in ipairs(actions) do
		local button = detail.buttons[index]
		button:ClearAllPoints()
		-- (the first line at the top of the block, the last at the bottom)
		button:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", places[index].x, (rows - 1 - places[index].row) * lineHeight + 2)
		button:Show()
		-- (the game's page: a secure button over it clicks the game's tab; never made, moved or shown in a fight)
		if not InCombatLockdown() then
			if action.game and not button.over then
				button.over = Skin.SecureInside(button, "WandererOutfitsOver" .. index, function()
					local game = button.action and button.action.game and ns.GameTab(button.action.game)
					return game and { "click", game } or nil
				end)
			end
			if button.over then button.over:Refresh() end
		end
	end
	detail.others:ClearAllPoints()
	detail.others:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 0, rows * lineHeight + 4)
	detail.others:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, rows * lineHeight + 4)
	FitList()
end

-- Drawing everything, in order.
function ns.SideDraw()
	if not (side and snapshot) then return end
	DrawList()
	DrawBand()
	DrawDetail()
end

-- A page ---------------------------------------------------------------------------------------------------------------

local function Listen(key)
	side.events:UnregisterAllEvents()
	for _, event in ipairs(D.pages[key].events or {}) do pcall(side.events.RegisterEvent, side.events, event) end
end

local function FirstLine()
	for _, entry in ipairs(flat) do
		if not entry.header then return entry end
	end
end

local ticker
local function Tick(on)
	if ticker then ticker:Cancel() ticker = nil end
	if on then ticker = C_Timer.NewTicker(60, function() if side and side:IsVisible() then refresh() end end) end
end

local function ShowPage(key)
	if not (side and D.pages[key]) then return end
	if page and search == "" then Mem().scroll[page] = side.list.offset end
	page, search = key, ""
	Mem().page = key
	side.search:SetText("")
	if side.search.hint then
		side.search.hint:SetText(D.pages[key].search or "")
		side.search.hint:Show()
	end
	if tabs then tabs:Select(key) end
	Listen(key)
	Tick(D.pages[key].ticks)
	snapshot = Read(key)
	picked = Mem().pick[key]
	side.list.offset = tonumber(Mem().scroll[key]) or 0
	Compose()
	if not Find(picked) then
		local first = FirstLine()
		picked = first and first.id or nil
	end
	side.title:SetText(D.pages[key].title())
	if side.gameArt and side.gameArt.SetTitle then side.gameArt:SetTitle(D.pages[key].title()) end
	ns.SideDraw()
end

function refresh()
	if not (side and side:IsVisible() and page) then return end
	snapshot = Read(page)
	Compose()
	if picked and not Find(picked) then picked = nil end
	ns.SideDraw()
end

-- Group to group: the list put at the next (or previous) header, its first line chosen.
local function Jump(step)
	if not (side and side:IsShown()) then return end
	local offset = side.list.offset
	local target
	if step > 0 then
		for index = offset + 2, #flat do
			if flat[index].header then target = index break end
		end
	else
		for index = offset, 1, -1 do
			if flat[index].header then target = index break end
		end
	end
	if not target then return end
	side.list.offset = target - 1
	ns.SideDraw()
end

local function StepPage(step)
	-- (the pages the game has: those with a bookmark)
	local order = {}
	for _, key in ipairs(D.order) do
		if rawget(_G, D.pages[key].frame) ~= nil then order[#order + 1] = key end
	end
	if not order[1] then return end
	local at = 0
	if side and side:IsShown() and going >= 0 and page then
		for index, key in ipairs(order) do
			if key == page then at = index end
		end
	end
	if at == 0 then
		-- (from the sheet alone: RB opens the first page, LB the last)
		if owner and owner:IsShown() then ns.SideOpen(order[step > 0 and 1 or #order]) end
		return
	end
	ShowPage(order[(at - 1 + step) % #order + 1])
end

-- The pane --------------------------------------------------------------------------------------------------------------

-- Its pieces, made once: the maker has made the frame (the game's in the game look, Wanderer's otherwise, the look read now) and
-- the small cross; no heading of its own: the page's name is the drawer's first line, in the game's bar in its look.
local function Build(frame)
	side = frame
	side.padTakes = true
	ROW = Skin.ROW.rich
	local margin = frame.margin
	side.game = Skin.GameWindows() and true or false
	local title = Skin.Text(side, "GameFontNormalLarge", "gold")
	side.title = title
	if side.gameArt then title:SetAlpha(0) end
	title:SetPoint("TOPLEFT", side, "TOPLEFT", margin, -margin)
	title:SetPoint("TOPRIGHT", side, "TOPRIGHT", -(margin + 24), -margin)
	title:SetWordWrap(false)
	local inner = WIDTH - margin * 2
	local rule = Skin.Rule(side, false, 0.16)
	rule:SetPoint("TOPLEFT", side, "TOPLEFT", margin, -(margin + 26))
	rule:SetPoint("TOPRIGHT", side, "TOPRIGHT", -margin, -(margin + 26))

	-- The key figures.
	side.band = CreateFrame("Frame", nil, side)
	side.band:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -8)
	side.band:SetSize(inner, BAND)
	side.figures = {}
	for index = 1, 4 do
		local slot = CreateFrame("Frame", nil, side.band)
		slot:EnableMouse(true)
		slot.padTip = true
		slot.label = Skin.Caps(slot, "")
		slot.label:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
		slot.label:SetPoint("RIGHT", slot, "RIGHT", 0, 0)
		slot.label:SetWordWrap(false)
		slot.value = Skin.Text(slot, "GameFontNormalLarge", "text")
		slot.value:SetPoint("TOPLEFT", slot.label, "BOTTOMLEFT", 0, -3)
		slot.value:SetPoint("RIGHT", slot, "RIGHT", 0, 0)
		slot.value:SetWordWrap(false)
		Tip(slot, function(self) return self.tip end)
		slot:Hide()
		side.figures[index] = slot
	end

	-- The search.
	side.search = Skin.CreateInput(side, nil, 40, { hint = "", onChange = function(input)
		local text = input:GetText() or ""
		if text == search then return end
		search = text
		-- (a search lists from its top; the place kept comes back when it is cleared)
		side.list.offset = text == "" and (tonumber(Mem().scroll[page]) or 0) or 0
		Compose()
		ns.SideDraw()
	end })
	side.search:SetPoint("TOPLEFT", side.band, "BOTTOMLEFT", 0, -6)
	side.search:SetPoint("TOPRIGHT", side.band, "BOTTOMRIGHT", 0, -6)

	-- The list: a kit table (its rows made here: more than the pane holds, Fit takes those that fit).
	side.list = Skin.Table(side, { width = inner, rows = 16, most = 40, rowHeight = ROW, titles = false, nameTitle = "",
		columns = { { key = "value", width = VALUE, justify = "RIGHT" } }, padRight = true, padRightWord = "PIN",
		onClick = function(entry, mouse)
			if mouse == "RightButton" then return TogglePin(entry) end
			Choose(entry)
		end,
		onDraw = function() ns.SideDraw() end })
	side.list:SetPoint("TOPLEFT", side.search, "BOTTOMLEFT", 0, -6)
	side.list.loading = Skin.Loading(side.list)
	side.list.loading:SetPoint("TOP", side.list, "TOP", 0, -50)
	side.list:EachRow(function(row)
		PlaceValue(row)
		row.next = Skin.Text(row, "GameTooltipTextSmall", "muted")
		row.next:SetWordWrap(false)
		row.next:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
		row.next:SetPoint("RIGHT", row, "RIGHT", -EDGE, 0)
		row.bar = Skin.ProgressLine(row, 3)
		row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", ROW + 6, 4)
		row.bar:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -EDGE, 4)
		row.pin = Skin.Glyph(row, "star", 11, "OVERLAY")
		row.pin:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -2)
		local c = Skin.COLORS.gold
		row.pin:SetVertexColor(c[1], c[2], c[3])
		row.pin:Hide()
		row.sign = row:CreateTexture(nil, "OVERLAY")
		row.sign:SetPoint("LEFT", row, "LEFT", 8, 0)
		row.sign:SetSize(10, 10)
		row.fold = CreateFrame("Button", nil, row)
		row.fold:SetAllPoints(row)
		row.fold:SetFrameLevel(row:GetFrameLevel() + 2)
		row.fold:SetScript("OnClick", function()
			if row.entry and row.entry.header then
				Skin.Play("click")
				ToggleFold(row.entry)
			end
		end)
		row.fold:Hide()
		row.padTip = nil
		-- (the line's own tip, the kit's but put on the side of the screen with the room, never cut by its edge)
		row:SetScript("OnEnter", function(self)
			local entry = self.entry
			if not entry or entry.header then return end
			self.hover:SetShown(not self.chosen:IsShown())
			local tip = entry.tip
			if not tip and self.name:IsTruncated() then tip = self.name:GetText() end
			if not tip then return end
			local lines = tip
			if type(tip) == "table" then
				lines = {}
				for index, words in ipairs(tip) do lines[index] = { words, 1, 1, 1 } end
			end
			Skin.ShowTip(self, lines, TipAnchor(self))
		end)
	end)

	-- The detail.
	local detail = CreateFrame("Frame", nil, side)
	detail:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", margin, margin)
	detail:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -margin, margin)
	detail:SetHeight(detailHeight)
	side.detail = detail
	local line = Skin.Rule(detail, false, 0.16)
	line:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
	line:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, 0)
	detail.rule = line
	detail.empty = Skin.Empty(detail, L.SIDE_PICK)
	-- (the star at the end of the title's line pins the line; its value just before it)
	detail.pin = Skin.GlyphButton(detail, "star", 14, function()
		local entry = Find(picked)
		local pinned = entry and Pins()[entry.id] == true
		return { pinned and L.SIDE_UNPIN or L.PIN, { L.SIDE_PIN_TIP, 1, 1, 1 } }
	end, function()
		local entry = Find(picked)
		if entry then TogglePin(entry) end
	end)
	detail.pin:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, -6)
	detail.title = Skin.Text(detail, "GameFontNormal", "gold")
	detail.title:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -10)
	detail.title:SetWidth(200)
	detail.title:SetJustifyV("TOP")
	detail.title:SetMaxLines(2)
	detail.value = Skin.Text(detail, "GameTooltipText", "text")
	detail.value:SetPoint("TOPRIGHT", detail.pin, "TOPLEFT", -8, -2)
	detail.value:SetJustifyH("RIGHT")
	detail.bar = Skin.ProgressLine(detail, 5)
	detail.next = Skin.Text(detail, "GameTooltipTextSmall", "soft")
	detail.next:SetJustifyV("TOP")
	detail.next:SetHeight(28)
	detail.next:SetMaxLines(2)
	detail.text = Skin.Text(detail, "GameTooltipTextSmall", "muted")
	detail.bar.top, detail.next.top, detail.text.top = -30, -40, -72 -- (under the detail's edge: DrawDetail places them)
	detail.text:SetJustifyV("TOP")
	detail.text:SetHeight(26)
	detail.text:SetMaxLines(2)
	detail.textTip = CreateFrame("Frame", nil, detail)
	detail.textTip:SetAllPoints(detail.text)
	detail.textTip:EnableMouse(true)
	detail.textTip.padTip = true
	Tip(detail.textTip, function(self) return self.lines end)
	detail.others = Skin.Text(detail, "GameTooltipTextSmall", "soft")
	detail.others:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 0, 30)
	detail.others:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 30)
	detail.others:SetWordWrap(false)
	detail.othersTip = CreateFrame("Frame", nil, detail)
	detail.othersTip:SetAllPoints(detail.others)
	detail.othersTip:EnableMouse(true)
	detail.othersTip.padTip = true
	Tip(detail.othersTip, function(self) return self.lines end)
	detail.buttons, detail.places = {}, {}
	detail.placesTitle = Skin.Text(detail, "GameTooltipText", "gold")
	detail.placesNote = Skin.Text(detail, "GameTooltipTextSmall", "soft")
	detail.placesNote:SetWordWrap(false)
	detail.placesMore = Skin.SmallButton(detail, "", function()
		placesFrom = placesFrom + PLACES
		DrawDetail()
	end)
	Tip(detail.placesMore, function() return L.REP_MORE_TIP end)

	-- Events: only the page shown listens (registered at each page, gathered by a moment).
	soon = U.Debounce(0.3, refresh)
	slowSoon = U.Debounce(1.5, refresh)
	side.events = CreateFrame("Frame", nil, side)
	side.events:SetScript("OnEvent", function()
		if reading or not (page and side:IsVisible()) then return end
		if D.pages[page].slow then slowSoon() else soon() end
	end)

	-- (the search, the figures: read by the pointer, never where the controller starts)
	side.search.padHeading = true

	side:HookScript("OnHide", function(self)
		if self.retired then return end
		if page and search == "" then Mem().scroll[page] = self.list.offset end
		self.events:UnregisterAllEvents()
		Tick(false)
		search = ""
		progress = 0
		Still()
		Skin.HideTip(self, true)
		-- (the bookmarks stay, on the sheet's edge, none of them chosen)
		if tabs then
			tabs:Select(nil)
			ns.SidePlaceTabs()
		end
	end)
	if UISpecialFrames then table.insert(UISpecialFrames, side:GetName()) end
end


-- Its pieces laid for a width: the band, the list, the detail follow it (drawn again when it changed).
local function Lay(self, width)
	if not self.band then return end
	self.band:SetWidth(width - self.margin * 2)
	FitList()
	if self.laidWidth ~= width then
		self.laidWidth = width
		ns.SideDraw()
	end
end

-- The drawer: a sheet beside the character sheet, inside a zone that clips what it draws, stuck to the sheet's outer edge and
-- reaching outward: whatever the levels of its frames, nothing of it is ever drawn over the sheet (the zone never covers the
-- sheet). Its own ways: Place (the side with room, the zone), Open (slides out), Close (slides back), Resized.
local function Create()
	clip = CreateFrame("Frame", nil, owner)
	clip:SetClipsChildren(true)
	clip.clipsChildren = true
	Skin.Window({ name = retired > 0 and (NAME .. retired) or NAME, kind = "sheet", parent = clip, key = "outfitsSide", still = "height",
		width = WIDTH, height = 600, minWidth = MIN_WIDTH, maxWidth = MAX_WIDTH,
		-- (its width is this character's, kept with what the pane remembers)
		size = { get = function() return Mem().size end, set = function(width, height) Mem().size = { width, height } end },
		onClose = function() ns.SideClose() end,
		-- (the controller: B closes this pane only and gives the focus back to its bookmark; the keys of its own are ours (LB/RB
		-- pages, LT/RT groups), A chooses a line, Y pins it (the table's right button, said), every figure with a tip of its own)
		pad = { takes = true, close = function()
			local key = page
			ns.SideClose()
			ns.SideFocusTab(key)
		end, actions = {
			PADLSHOULDER = "CLICK WandererOutfitsSidePreviousPage:LeftButton", PADRSHOULDER = "CLICK WandererOutfitsSideNextPage:LeftButton",
			PADLTRIGGER = "CLICK WandererOutfitsSidePreviousGroup:LeftButton", PADRTRIGGER = "CLICK WandererOutfitsSideNextGroup:LeftButton" } },
		-- (no heading; it slides in its zone, never held to the screen's edge)
		head = false, clamp = false,
		Build = Build, Layout = Lay, Refresh = function() ns.SideDraw() end,
		Place = function(self, window) ns.SidePlace(self, window) end,
		Open = function(self, instant) ns.SideCome(self, instant) end,
		Close = function(self, instant) ns.SideShut(self, instant) end,
		-- (its corner let go: where it stands again, its width kept)
		Resized = function()
			ns.SideAnchor()
			ns.SidePlaceTabs()
		end })
	return side
end

-- Where the pane stands and how it comes -------------------------------------------------------------------------------

-- The zone: from the sheet's outer edge outward (the drawer's width and a little more), as tall as the sheet and the room of
-- the game's title bar over it.
local function PlaceClip()
	clip:ClearAllPoints()
	if side.onLeft then
		clip:SetPoint("TOPRIGHT", owner, "TOPLEFT", 0, CLIP_TOP)
		clip:SetPoint("BOTTOMRIGHT", owner, "BOTTOMLEFT", 0, -CLIP_BOTTOM)
	else
		clip:SetPoint("TOPLEFT", owner, "TOPRIGHT", 0, CLIP_TOP)
		clip:SetPoint("BOTTOMLEFT", owner, "BOTTOMRIGHT", 0, -CLIP_BOTTOM)
	end
	-- (as wide as the drawer can be dragged: it is never cut by its zone as it grows)
	clip:SetWidth(MAX_WIDTH + CLIP_OUT)
end

-- In its zone: wholly out of it, on the sheet's side, when the slide begins; as far out as the slide has gone.
local function Anchor()
	local width = side:GetWidth()
	local hidden = (1 - progress) * width
	side:ClearAllPoints()
	if side.onLeft then
		side:SetPoint("TOPRIGHT", clip, "TOPRIGHT", hidden, -CLIP_TOP)
		side:SetPoint("BOTTOMRIGHT", clip, "BOTTOMRIGHT", hidden, CLIP_BOTTOM)
	else
		side:SetPoint("TOPLEFT", clip, "TOPLEFT", -hidden, -CLIP_TOP)
		side:SetPoint("BOTTOMLEFT", clip, "BOTTOMLEFT", -hidden, CLIP_BOTTOM)
	end
	side:SetWidth(width)
end
-- (its corner let go: the zone and the drawer stand again as they should)
function ns.SideAnchor()
	if not (side and owner) then return end
	PlaceClip()
	Anchor()
	FitList()
end

local function Drive(_, elapsed)
	progress = math.max(0, math.min(1, progress + going * (elapsed or 0) / SLIDE))
	Anchor()
	if going > 0 and progress >= 1 then
		Still()
	elseif going < 0 and progress <= 0 then
		Still()
		side:Hide()
	end
end

-- Whether things move at all: not when the player asked for calm, nor when a controller or a key brought the sheet.
local function Instant(asked)
	if asked then return true end
	local world = W.Settings("world")
	if world and world.calmMotion then return true end
	return U.UsingPad() and true or false
end

local function Place()
	local height = owner:GetHeight() or 0
	-- (the room the drawer and its bookmarks need, on the side the screen leaves: Skin.Beside says which)
	side.onLeft = Skin.Beside(side, owner, side:GetWidth() + TAB_W, 0, height)
	-- (the sheet's word for it, and the corner it is dragged by: its outer edge)
	side.side = side.onLeft and "left" or "right"
	if side.grip then side.grip:Corner(side:Corner()) end
	FitList()
	ns.SidePlaceTabs()
end

-- Put beside its sheet: the side with room, its zone.
function ns.SidePlace(_, window)
	owner = window or owner
	if not (side and owner) then return end
	Place()
	PlaceClip()
end

-- Slides out of the sheet's edge (at once when asked, or when nothing moves).
local function Come(instant)
	local fresh = not side:IsShown()
	Place()
	PlaceClip()
	if instant then
		progress = 1
		Still()
	else
		if fresh then progress = 0 end
		going = 1
		slider:SetScript("OnUpdate", Drive)
	end
	Anchor()
	if fresh then side:Show() end
	ns.SidePlaceTabs()
end
function ns.SideCome(_, instant) Come(instant) end

-- API --------------------------------------------------------------------------------------------------------------------

-- A look chosen anew: the bookmarks and the drawer made again in it, as the core's windows are (a window keeps the look it
-- was made in).
retired = 0
local function CheckLook()
	local game = Skin.GameWindows() and true or false
	if tabs and tabs.look ~= game then
		for _, tab in ipairs(tabs.order) do tab:Hide() end
		tabs = nil
	end
	if side and side.game ~= game then
		ns.SideClose(true)
		side.retired = true
		side:Hide()
		if UISpecialFrames then
			for index = #UISpecialFrames, 1, -1 do
				if UISpecialFrames[index] == side:GetName() then table.remove(UISpecialFrames, index) end
			end
		end
		retired = retired + 1
		if clip then clip:Hide() end
		clip, side, page, snapshot = nil, nil, nil, nil
	end
	if not tabs and owner then MakeTabs() end
end

function ns.SideAttach(sheet)
	if not sheet then return end
	owner = sheet
	if not hooked[sheet] then
		hooked[sheet] = true
		-- (with the sheet: the drawer at once, nothing left to slide out of; the bookmarks come and go with it)
		sheet:HookScript("OnHide", function()
			ns.SideClose(true)
			ns.SidePlaceTabs()
			Skin.SecureRefresh()
		end)
		sheet:HookScript("OnShow", function()
			CheckLook()
			leftSide = PickSide()
			ns.SidePlaceTabs()
			Skin.SecureRefresh()
		end)
		-- (LB and RB from the sheet alone: its first page, its last; the drawer's own keys are its own)
		-- (B closes the sheet through the game's own key for it, bound by the pad: never a call of ours)
		Skin.PadWindow(sheet, { closeBinding = "TOGGLECHARACTER0", actions = { PADLSHOULDER = "CLICK WandererOutfitsSidePreviousPage:LeftButton",
			PADRSHOULDER = "CLICK WandererOutfitsSideNextPage:LeftButton" } })
	end
	CheckLook()
	leftSide = PickSide()
	ns.SidePlaceTabs()
end

local function KeyOf(name)
	if not name then return nil end
	if D.pages[name] then return name end
	return D.byFrame[name]
end

-- (open: shown and not on its way in again)
function ns.SideIsOpen() return side ~= nil and side:IsShown() and going >= 0 end
function ns.SidePage() return ns.SideIsOpen() and page or nil end
function ns.Side() return side end
function ns.SideClip() return clip end

-- Closed: slid back behind the sheet's edge (at once when asked, or when nothing moves: Instant).
function ns.SideShut(_, instant)
	if tabs then tabs:Select(nil) end
	if Instant(instant) or not (owner and owner:IsShown()) then
		Still()
		progress = 0
		side:Hide()
	elseif going >= 0 then
		going = -1
		slider:SetScript("OnUpdate", Drive)
	end
end
function ns.SideClose(instant)
	if not (side and side:IsShown()) then return end
	side:Close(instant)
end

-- Why the pane did not open, kept for the sheet's log (/wanderer fiche dump) and, once a session when the sheet is
-- there and the pane could have been, said in the chat (the game's own page opens then, as before).
local SAID = { ["unknown page"] = false, off = false, ["sheet hidden"] = false, ["panel rule"] = false }
local function Refuse(reason, kind)
	ns.sideWhy = reason
	U.SheetLog("side refused: " .. reason, true)
	local sheet = ns.Sheet()
	if SAID[kind] ~= false and not told and sheet and sheet:IsShown() then
		told = true
		W.Print(L.SIDE_CANNOT .. " (" .. reason .. ")")
	end
	return false
end

local function Open(key, sheet, instant)
	ns.SideAttach(sheet)
	if not side then Create() end
	if clip:GetParent() ~= owner then clip:SetParent(owner) end
	local fresh = not side:IsShown()
	ShowPage(key)
	side:Open(Instant(instant) or false)
	-- (a controller: its focus goes into the list of the drawer, never left on a piece of the sheet that is gone)
	if fresh and U.UsingPad() then
		-- (a moment after the controller's own turn to the drawer, which comes with its showing)
		C_Timer.After(0, function()
			C_Timer.After(0, function()
				for _, row in ipairs(side.list.rows) do
					if row:IsVisible() and row.entry and not row.entry.header then return Skin.PadChoose(row, side) end
				end
				-- (an empty page: its cross, a button of the drawer)
				if side.closeButton then Skin.PadChoose(side.closeButton, side) end
			end)
		end)
	end
	return fresh
end

function ns.SideOpen(name, instant)
	local key = KeyOf(name)
	if not key then return Refuse("unknown page: " .. tostring(name), "unknown page") end
	if broken then return Refuse(broken, "error") end
	if not On() then return Refuse("off", "off") end
	if PanelOff() then return Refuse("panel rule", "panel rule") end
	local sheet = ns.Sheet()
	if not (sheet and sheet:IsShown()) then return Refuse("sheet hidden", "sheet hidden") end
	local ok, problem = pcall(Open, key, sheet, instant)
	if not ok then
		-- (half made: put away, never tried again this session; the game's page opens instead)
		broken = "error: " .. tostring(problem)
		if side then side:Hide() end
		return Refuse(broken, "error")
	end
	ns.sideWhy = nil
	return true
end

-- The sheet's links: the page; its link again, closed.
function ns.SideToggle(name)
	local key = KeyOf(name)
	if not key then return Refuse("unknown page: " .. tostring(name), "unknown page") end
	if ns.SideIsOpen() and page == key then
		ns.SideClose()
		return true
	end
	return ns.SideOpen(key)
end

-- Whether the pane is wanted for the game's own keys (SideKeys.lua): Outfits on, the sheet on, the game's panel on.
function ns.SideWanted()
	return Usable() and ns.Settings().sheet ~= false
end

-- The controller's keys of the drawer (LB and RB the pages, LT and RT the groups), buttons of ours named for a binding.
local function Key(name, fn)
	local button = CreateFrame("Button", name, UIParent)
	button:SetScript("OnClick", fn)
	return button
end
Key("WandererOutfitsSidePreviousPage", function() StepPage(-1) end)
Key("WandererOutfitsSideNextPage", function() StepPage(1) end)
Key("WandererOutfitsSidePreviousGroup", function() Jump(-1) end)
Key("WandererOutfitsSideNextGroup", function() Jump(1) end)
