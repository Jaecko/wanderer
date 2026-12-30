local _, ns = ...
local L = ns.L

-- A member's character sheet, beside the guild window: the character in 3D (the real one while the game sees them,
-- your target, your group, a nameplate; else rebuilt from the race, sex and gear they share: their face and hair are
-- then their race's own, the game gives no other player's), their gear piece by piece (level, the game's tooltip, a
-- link with Shift), and what they share: talents, roles, attunements and keys, resistances, trades and skills,
-- reputations. Useful to share loot in a raid: who wears what there. Nothing shared: said.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local WIDTH, LEFT, LEFT_MOST = 700, 250, 380
local SLOT_ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local SCHOOLS = { "RESISTANCE2_NAME", "RESISTANCE3_NAME", "RESISTANCE4_NAME", "RESISTANCE5_NAME", "RESISTANCE6_NAME" }

local sheet, gearList, infoList
local shown -- the full name of the member shown

function ns.SheetMember() return shown and ns.Member(shown) or nil end

-- The unit the game sees for that member (to show them as they are), or nil.
local function UnitOf(member) return U.UnitOf(member.full) end

-- Words ------------------------------------------------------------------------------------------------------------------


local STANDING_ROLES = { "bad", "bad", "warn", "muted", "soft", "good", "good", "gold" }
local function Standing(level)
	local words = rawget(_G, "FACTION_STANDING_LABEL" .. level) or tostring(level)
	return Skin.Colorize(words, STANDING_ROLES[level] or "soft")
end

-- The rows of the right column: headings and { name, value } lines.
local function InfoRows(_, card)
	local rows = {}
	local function Line(name, value, link) if name and value and value ~= "" then rows[#rows + 1] = { name = name, value = value, link = link } end end
	-- (a heading only over the lines it has)
	local function Section(words, fill)
		local at = #rows + 1
		rows[at] = { header = words }
		fill()
		if #rows == at then rows[at] = nil end
	end
	-- (nothing shared: no row, the table's own empty text says it, wrapped inside the column)
	if not card then return rows end
	Section(L.SECTION_SHEET_PLAY, function()
		Line(L.SHARED_ROLES, ns.RolesText(card.roles))
		Line(L.SHEET_ILVL, card.ilvl and card.ilvl > 0 and tostring(card.ilvl) or nil)
		Line(L.SHARED_RAIDS, card.raid and L.WANTS_RAIDS or nil)
	end)
	Section(L.SHARED_SPEC, function()
		for name, points in (card.spec or ""):gmatch("([^:;]+):(%d+)") do Line(name, points) end
	end)
	Section(L.SHARED_KEYS, function()
		for _, key in ipairs(card.att or {}) do Line(ns.AttuneWord(key), Skin.Colorize(L.SHEET_ATTUNED, "good")) end
		-- ("..." until the game knows a key's name, the sheet drawn again as it comes)
		for _, id in ipairs(card.keys or {}) do Line((U.ItemLabel(id, ns.DrawSheet)), Skin.Colorize(L.SHEET_CARRIED, "good"), "item:" .. id) end
	end)
	Section(L.SHEET_RESIST, function()
		if not card.resist then return end
		local values = {}
		for value in card.resist:gmatch("%d+") do values[#values + 1] = tonumber(value) end
		for index, word in ipairs(SCHOOLS) do Line(rawget(_G, word) or L["RESIST_" .. index], tostring(values[index] or 0)) end
	end)
	Section(L.SHEET_SKILLS, function()
		for name, rank, most in (card.skills or ""):gmatch("([^:;]+):(%d+):(%d+)") do Line(name, rank .. " / " .. most) end
	end)
	Section(L.SHEET_REPS, function()
		local reps = {}
		for id, level in (card.reps or ""):gmatch("(%d+):(%d+)") do
			local name = U.Faction(tonumber(id))
			if name then reps[#reps + 1] = { name = name, level = tonumber(level) } end
		end
		table.sort(reps, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.name < b.name end)
		for _, rep in ipairs(reps) do Line(rep.name, Standing(rep.level)) end
	end)
	return rows
end

-- Drawing ------------------------------------------------------------------------------------------------------------------

local gearRows, infoRows = {}, {}
local hasCard -- the member shown shares something

local function DrawGear()
	local offset = gearList:Clamp(#gearRows)
	for index, row in ipairs(gearList.rows) do
		local item = gearRows[offset + index]
		if item then
			local id = tonumber(item.item:match("^(%d+)"))
			local link = "item:" .. item.item
			local level = U.ItemLevel(link)
			row:Fill({ name = U.ItemLabel(id, ns.DrawSheet), icon = U.ItemIcon(id), quality = U.ItemQuality(id), link = link }, false,
				{ level = Skin.Colorize(level and tostring(level) or "", "soft") })
		else
			row:Fill(nil)
		end
	end
	-- (nothing shared at all: said once, on the right)
	gearList.empty:SetShown(gearRows[1] == nil and hasCard)
end

local function DrawInfo()
	local offset = infoList:Clamp(#infoRows)
	for index, row in ipairs(infoList.rows) do
		local item = infoRows[offset + index]
		if item and item.header then row:Fill({ header = item.header })
		elseif item then row:Fill({ name = item.name, color = Skin.COLORS.label, link = item.link }, false, { value = item.value })
		else row:Fill(nil) end
	end
	infoList.empty:SetText(L.SHEET_NOTHING)
	infoList.empty:SetShown(infoRows[1] == nil)
end

local function Draw()
	if not (sheet and sheet:IsShown()) then return end
	local member = ns.SheetMember()
	if not member then return sheet:Hide() end
	local card = ns.Card(member.full)
	if member.full == ns.MyFull() and ns.Sharing() then card = ns.MyCard() end
	hasCard = card ~= nil
	sheet.title:SetText(member.name)
	sheet.title:SetTextColor(U.ClassRGB(member.class, "gold"))
	sheet.sub:SetText(L.LEVEL_CLASS:format(member.level, member.className) .. "   " .. Skin.Colorize(member.rank, "label"))
	-- The character: the real one, else rebuilt, else nothing to show.
	local unit = UnitOf(member)
	local items = {}
	wipe(gearRows)
	for _, slot in ipairs(SLOT_ORDER) do
		local item = card and card.gear and card.gear[slot]
		if item then
			gearRows[#gearRows + 1] = { slot = slot, item = item }
			items[#items + 1] = "item:" .. item
		end
	end
	-- (the same character in the same clothes: not loaded again at each reading of the roster)
	local model = sheet.model
	if not model.watched then
		model.watched = true
		model:HookScript("OnHide", function() model.drawn = nil end)
	end
	local drawn = table.concat({ member.full, unit or "", card and card.race or "", card and card.sex or "",
		unit and tostring(U.Clean(U.Safe(UnitIsVisible, unit))) or table.concat(items, " ") }, "|")
	if model.drawn == drawn and model:IsShown() then drawn = nil end
	if unit then
		if drawn then model:ShowUnit(unit) end
		model:Show()
		sheet.how:SetText(Skin.Colorize(L.MODEL_LIVE, "good"))
	elseif card and card.race and (not drawn or model:ShowDressed(card.race, card.sex, items)) then
		model:Show()
		sheet.how:SetText(Skin.Colorize(L.MODEL_REBUILT, "muted"))
	else
		model:Clear()
		model:Hide()
		sheet.how:SetText(Skin.Colorize(L.MODEL_NONE, "muted"))
	end
	model.drawn = model:IsShown() and (drawn or model.drawn) or nil
	gearList.empty:SetText(L.SHEET_NO_GEAR)
	-- (no character to show: the words where it would stand, not under an empty space)
	sheet.how:ClearAllPoints()
	if model:IsShown() then sheet.how:SetPoint("TOPLEFT", model, "BOTTOMLEFT", 0, -4)
	else sheet.how:SetPoint("TOPLEFT", model, "TOPLEFT", 0, 0) end
	DrawGear()
	infoRows = InfoRows(member, card)
	DrawInfo()
end
ns.DrawSheet = Draw

-- A list's empty words at its top left, where its first row would be (the kit puts them in its middle, again as its
-- rows change).
local function EmptyOnTop(list)
	function list:PlaceEmpty()
		self.empty:ClearAllPoints()
		self.empty:SetPoint("TOPLEFT", self, "TOPLEFT", 6, -4)
	end
	list:PlaceEmpty()
	list.empty:SetJustifyH("LEFT")
end

-- A piece of gear or a key: the game's own clicks with Shift or Ctrl.
local function ItemClicked(entry) if entry.link then U.ItemClick(entry.link) end end

local function Create()
	sheet = Skin.Window({ name = "WandererGuildsSheet", kind = "sheet", kicker = L.SHEET_KICKER, title = "", sounds = false, gap = 8,
		key = "guildSheet", width = WIDTH, height = 600, minWidth = 640, maxWidth = 960, pad = {},
		onClose = function() ns.CloseSheet() end,
		Build = function(self)
			sheet = self
			local margin = self.margin
			self.sub = Skin.Text(self, "GameTooltipTextSmall", "soft")
			self.sub:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -(self.bodyTop or 60) + 4)
			self.model = Skin.Model3D(self, { dress = true, tip = L.MODEL_TIP, tipPad = L.MODEL_TIP })
			self.how = Skin.Text(self, "GameTooltipTextSmall", "muted")
			self.how:SetJustifyH("LEFT")
			gearList = Skin.Table(self, {
				width = LEFT, rows = 8, most = 20, rowHeight = Skin.ROW.compact, titles = false,
				columns = { { key = "level", title = "", width = 30 } },
				onClick = ItemClicked,
				onDraw = DrawGear,
			})
			infoList = Skin.Table(self, {
				width = WIDTH - LEFT - 40, rows = 12, most = 40, rowHeight = Skin.ROW.compact, icon = false, titles = false,
				nameLeast = 130, nameMost = 200, columns = { { key = "value", title = "", width = 120, grow = 1 } },
				onClick = ItemClicked,
				onDraw = DrawInfo,
			})
			EmptyOnTop(gearList)
			EmptyOnTop(infoList)
		end,
		Layout = function(self, width, height)
			local margin = self.margin
			local top = (self.bodyTop or 60) + 16
			local modelHeight = math.floor((height - top - margin) * 0.45)
			-- (the character and the gear: wider with the sheet and with the words, the pieces' names are long)
			local left = math.floor(Skin.Within(width * 0.38, LEFT, LEFT_MOST) * (1 + (math.max(1, Skin.TextScale()) - 1) * 0.6 - math.max(0, Skin.TextScale() - 1.3) * 0.4))
			self.model:ClearAllPoints()
			self.model:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -top)
			self.model:SetSize(left, modelHeight)
			self.how:ClearAllPoints()
			self.how:SetPoint("TOPLEFT", self.model, "BOTTOMLEFT", 0, -4)
			self.how:SetWidth(left)
			gearList:ClearAllPoints()
			gearList:SetPoint("TOPLEFT", self.how, "BOTTOMLEFT", 0, -6)
			gearList:Resize(left, height - top - modelHeight - 30 - margin)
			infoList:ClearAllPoints()
			infoList:SetPoint("TOPLEFT", self, "TOPLEFT", margin + left + 16, -top)
			infoList:Resize(width - left - 16 - margin * 2, height - top - margin)
			Draw()
		end,
	})
	Skin.ShareModel(sheet.model, sheet)
end

-- The window it is beside is gone: so is the sheet.
function ns.CloseSheet()
	shown = nil
	if sheet then sheet:Hide() end
end

-- Open for a member beside the guild window (the same again: closed).
function ns.OpenSheet(full)
	if not full then return end
	if not sheet then Create() end
	if sheet:IsShown() and shown == full then return ns.CloseSheet() end
	shown = full
	sheet:Open(ns.Window())
	Draw()
end
function ns.Sheet() return sheet end -- (tests)
function ns.SheetLists() return gearList, infoList end -- (tests)
