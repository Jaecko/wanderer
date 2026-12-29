local _, ns = ...
local L = ns.L

-- A creature's card, beside the window that asked (the bestiary, the Quests module's sheet, the atlas), or in the
-- middle of the screen. At its top its name, its rank, its levels and its kind, then its model, turned by
-- dragging, brought closer by the wheel. Below, scrolled: where it lives (a click: the way there), its strength
-- and its spells, what it carries, and your hunting log with it. A creature you never met: its silhouette only,
-- where it lives; met but never killed: its strength and spells kept for your first kill.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local WIDTH = 380
local CARD_GROUND = Skin.Tint({ 0.05, 0.06, 0.09, 0.85 }, { 0.055, 0.19, 0.2, 0.85 })
local MODEL_HEIGHT = 210
local MODEL_SHARE, MODEL_LEAST, MODEL_MOST = 0.35, 150, 380 -- the model: a share of the card's height, between two bounds
local GAP = 4
local ALONE_HEIGHT = 600
local ITEM_SIZE = 28
local ZOOM_LEAST, ZOOM_MOST = 0.6, 2.2

local card, scroll, content, owner
local cardWide, drawnWide = 380, nil -- (its width now, the width the words were last drawn for)
local shown -- the creature shown
local texts, rows, rules, used = {}, {}, {}, { texts = 0, rows = 0, rules = 0 }
local items = {}

-- The pieces, made once and used again at each drawing --------------------------------------------------------

local function Text(template, role)
	used.texts = used.texts + 1
	local text = texts[used.texts]
	if not text then
		text = Skin.Text(content, template, role)
		texts[used.texts] = text
	end
	text:SetFontObject(Skin.FontFor(template))
	text:SetTextColor(Skin.RGB(role or "text"))
	text:SetJustifyH("LEFT") -- (it may have been a line's value, on the right)
	text:ClearAllPoints()
	text:SetWidth(cardWide - Skin.Margin() * 2 - 24)
	text:Show()
	return text
end

-- A line to click (a place, a spell): its icon, its words, its tooltip; onClick (nil: none).
local function Row()
	used.rows = used.rows + 1
	local row = rows[used.rows]
	if not row then
		row = CreateFrame("Button", nil, content)
		row.hover = row:CreateTexture(nil, "BACKGROUND")
		row.hover:SetAllPoints()
		Skin.HoverTint(row.hover)
		row.hover:Hide()
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", 2, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.text = Skin.Text(row, "GameTooltipText", "text")
		row.text:SetJustifyH("LEFT")
		row.text:SetWordWrap(false)
		row.more = Skin.Glyph(row, "chevron", 10)
		row.more:SetPoint("RIGHT", -4, 0)
		row:SetScript("OnEnter", function(self)
			if self.onClick then self.hover:Show() end
			if self.spell then
				Skin.ShowGameTip(self, { spell = self.spell }, "ANCHOR_LEFT")
			elseif self.tip then
				Skin.ShowTip(self, self.tip)
			end
		end)
		row:SetScript("OnLeave", function(self)
			self.hover:Hide()
			Skin.HideTip(self)
		end)
		row:SetScript("OnClick", function(self)
			if not self.onClick then return end
			Skin.Play("click")
			self.onClick()
		end)
		rows[used.rows] = row
	end
	row:SetHeight(Skin.ROW.compact)
	row:ClearAllPoints()
	row:SetPoint("LEFT", content, "LEFT", 0, 0)
	row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	row.onClick, row.spell, row.tip = nil, nil, nil
	row:Show()
	return row
end

local function Item(at)
	local square = items[at]
	if not square then
		square = Skin.Icon(content, ITEM_SIZE)
		square:EnableMouse(true)
		square.padTip = true -- (a controller stops on it to read it)
		square.count = Skin.Text(square, "NumberFontNormalSmall", "text")
		square.count:SetPoint("BOTTOMRIGHT", -2, 2)
		Skin.ItemTooltip(square, function(self) return self.item end)
		-- (a modified click, the game's way)
		square:SetScript("OnMouseUp", function(self, button)
			if button == "LeftButton" and self:IsMouseOver() and self.item then U.ItemClick(self.item) end
		end)
		items[at] = square
	end
	square:Show()
	return square
end

-- A place: the family's one grammar through the Maps module (Shift+click a map link in the chat, Ctrl+click a step of
-- the route, else followed); without it, the game's own pin.
local function Maps()
	local maps = U.Sister("WandererMaps")
	return maps and maps.Click and maps or nil
end
local function GoTo(map, x, y, name)
	local info = { kind = "creature", label = name }
	local maps = Maps()
	if maps then return maps.Click(map, x, y, name, info) end
	return U.Go(map, x, y, name, info)
end
local function PlaceTip()
	if Maps() and not U.UsingPad() then return { L.GO_THERE, Skin.Colorize(L.PLACE_KEYS, "blue") } end
	return L.GO_THERE
end

ns.GoTo, ns.PlaceTip = GoTo, PlaceTip -- (the page of the regions)

-- The drawing ----------------------------------------------------------------------------------------------------

local y
local function Place(region, height)
	region:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
	y = y + height
end

local function Kicker(words)
	y = y + 14
	-- (the game look: its gold section titles, written as they are, over the game's own divider)
	local game = Skin.GameWindows()
	local text = Text(game and "GameFontNormalSmall" or "GameTooltipTextSmall", "kicker")
	text:SetText(game and words or U.Upper(words))
	Place(text, 16)
	used.rules = used.rules + 1
	local rule = rules[used.rules]
	if not rule then
		rule = Skin.Rule(content, false, 0.35)
		if game then Skin.GameAtlas(rule, "Options_HorizontalDivider") end
		rules[used.rules] = rule
	end
	rule:ClearAllPoints()
	rule:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -3)
	rule:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	rule:Show()
	y = y + 6
end

-- A line: its words on the left, its value on the right.
local function Line(label, value)
	local left = Text("GameTooltipText", "soft")
	left:SetText(label)
	Place(left, 0)
	local right = Text("GameTooltipText", "text")
	right:SetJustifyH("RIGHT")
	right:SetText(value)
	right:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, -y) -- (a little air before the scroll bar)
	y = y + math.max(18, U.Measure(right, "GetStringHeight", 14) + 4)
end

local function Words(words, role)
	local text = Text("GameTooltipText", role or "muted")
	text:SetText(words)
	Place(text, U.Measure(text, "GetStringHeight", 14) + 6)
end

-- A creature that comes with it: its name (once you met it), how many, its own card.
local function Companion(one, db)
	local row, creature = Row(), ns.Creature(one.id)
	Place(row, Skin.ROW.compact)
	row.icon:Hide()
	row.text:ClearAllPoints()
	row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
	row.text:SetPoint("RIGHT", row.more, "LEFT", -6, 0)
	local met = db.seen[one.id] ~= nil or db.kills[one.id] ~= nil
	row.text:SetText((met and creature.name or L.UNKNOWN_NAME) .. (one.count > 1 and " " .. Skin.Colorize(L.TIMES_SHORT:format(one.count), "gold") or ""))
	row.more:Show()
	row.tip = L.OPEN_CARD
	row.onClick = function() ns.ShowCard(one.id, owner) end
end

local function Seconds(value)
	return (("%.1f"):format(value)):gsub("%.0$", "")
end

local function Draw()
	if not (card and shown) then return end
	for _, text in ipairs(texts) do text:Hide() end
	for _, row in ipairs(rows) do row:Hide() end
	for _, square in ipairs(items) do square:Hide() end
	for _, rule in ipairs(rules) do rule:Hide() end
	used.texts, used.rows, used.rules, y = 0, 0, 0, 0
	local creature = ns.Creature(shown)
	if not creature then return end
	local db = ns.Journal()
	local met, killed = db.seen[shown] ~= nil or db.kills[shown] ~= nil, db.kills[shown] ~= nil
	local margin = Skin.Margin() + 8
	-- The heading: its name (or "???"), its rank once met (as the list), its levels and kind, higher without a rank.
	card.title:SetText(met and creature.name or L.UNKNOWN_NAME)
	local rank = ns.RANKS[creature.rank]
	card.rank:Set(met and rank and L[rank] or nil, ns.RANK_TONES[creature.rank])
	local chip = card.rank:IsShown() and 20 or 0
	-- (in the game's frame the title is in its bar, unseen here: they are just under the bar)
	card.levels:ClearAllPoints()
	if card.gameArt then
		card.levels:SetPoint("TOPLEFT", card, "TOPLEFT", margin, -8 - chip)
	else
		card.levels:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -6 - chip)
	end
	local kind = ns.KindName(creature)
	local hidden = ns.Hidden and ns.Hidden(creature, met)
	card.levels:SetText(L.LEVEL_SOME:format(hidden and "?" or ns.Levels(creature)) .. (kind and (U.SEPARATOR .. kind) or ""))
	-- The model: drawn once met, else its place empty with a question mark.
	card.unknown:SetShown(not met)
	card.model:SetShown(met)
	if met and card.model.SetDisplayInfo and card.model.shownId ~= shown then
		card.model.shownId = shown
		pcall(card.model.SetDisplayInfo, card.model, creature.models[1])
		card.model.facing, card.model.zoom = 0.6, 1
		card.model:Frame()
	end
	local strip = {}
	if db.kills[shown] then strip[#strip + 1] = L.STRIP_KILLS:format(Skin.Colorize(U.Thousands(db.kills[shown]), "gold")) end
	if db.deaths[shown] then strip[#strip + 1] = L.STRIP_DEATHS:format(Skin.Colorize(U.Thousands(db.deaths[shown]), "bad")) end
	card.strip:SetText(met and (strip[1] and table.concat(strip, U.SEPARATOR) or L.STRIP_NONE) or "")
	-- Where it lives.
	Kicker(L.SEC_WHERE)
	if hidden then Words(L.SURPRISE_KEPT) end
	for index, area in ipairs(hidden and {} or creature.zones) do
		local row = Row()
		Place(row, Skin.ROW.compact)
		row.icon:SetShown(false)
		row.text:ClearAllPoints()
		row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
		row.text:SetPoint("RIGHT", row.more, "LEFT", -6, 0)
		row.text:SetText(U.AreaName(area) or ("#" .. area))
		local map, x, py = ns.PlaceOnMap(creature, index > 1 and area or nil)
		row.more:SetShown(map ~= nil and x ~= nil)
		if map and x then
			-- (the family's grammar for a place, with the Maps module: Shift a map link, Ctrl a step of the route)
			row.tip = PlaceTip()
			row.onClick = function() GoTo(map, x, py, creature.name) end
		end
	end
	if not met then
		y = y + 8
		Words(L.NOT_MET)
	else
		-- Its strength and its spells: once you killed it.
		Kicker(L.SEC_FIGHT)
		if not killed then
			Words(L.LOCKED)
		else
			Line(L.HEALTH, U.Thousands(creature.health))
			if creature.mana and creature.mana > 0 then Line(L.MANA, U.Thousands(creature.mana)) end
			if creature.hitHigh and creature.hitHigh > 0 then
				Line(L.BLOWS, L.BLOWS_VALUE:format(U.Thousands(creature.hitLow), U.Thousands(creature.hitHigh), Seconds(creature.swing)))
				local school = ns.BlowSchool(shown)
				if school then Line(L.BLOWS_SCHOOL, school) end
			end
			if creature.armor and creature.armor > 0 then Line(L.ARMOR, U.Thousands(creature.armor)) end
			local held = ns.HoldsBack(shown)
			if held then Words(L.HELD:format(held), "soft") end
			-- What does nothing to it, then its ways: who comes with it, whether it runs for help, its round.
			local shrugs = ns.Shrugs(shown)
			if shrugs[1] then
				Kicker(L.SEC_IMMUNE)
				Words(table.concat(shrugs, ", "), "warn")
			end
			local company, ways = ns.Company(shown), ns.Ways(shown)
			if ns.Rounds(shown) then ways[#ways + 1] = L.ROUND end
			if company[1] or ways[1] then
				Kicker(L.SEC_HABITS)
				if company[1] then Words(L.WITH, "soft") end
				for _, one in ipairs(company) do Companion(one, db) end
				if company[1] and ways[1] then y = y + 6 end
				for _, words in ipairs(ways) do Words(words, "soft") end
			end
			local spells = ns.Spells(creature)
			if spells[1] then
				Kicker(L.SEC_SPELLS)
				for _, spell in ipairs(spells) do
					local row = Row()
					Place(row, Skin.ROW.compact)
					row.icon:SetShown(true)
					row.icon:SetTexture(spell.icon)
					row.text:ClearAllPoints()
					row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
					row.text:SetPoint("RIGHT", row, "RIGHT", -6, 0)
					row.text:SetText(spell.name)
					row.more:Hide()
					row.spell = spell.id
				end
			end
			-- What it carries.
			local any = creature.goldHigh > 0 or creature.skinned or creature.pickpocket
			if any then
				Kicker(L.SEC_ON_IT)
				if creature.goldHigh > 0 then
					Line(L.GOLD, creature.goldLow == creature.goldHigh and U.Coins(creature.goldHigh)
						or (U.Coins(creature.goldLow) .. " \194\183 " .. U.Coins(creature.goldHigh)))
				end
				if creature.skinned then Words(L.SKINNABLE, "soft") end
				if creature.pickpocket then Words(L.PICKPOCKET, "soft") end
			end
		end
		-- Your hunting log.
		Kicker(L.SEC_YOURS)
		local now = time()
		if killed then
			Line(L.KILLED, ns.Times(db.kills[shown]))
			if db.first[shown] then Line(L.FIRST_TIME, U.AgoWords(now - db.first[shown])) end
			if db.last[shown] and db.kills[shown] > 1 then Line(L.LAST_TIME, U.AgoWords(now - db.last[shown])) end
		else
			Words(L.NOT_KILLED)
		end
		if db.deaths[shown] then Line(L.KILLED_YOU, ns.Times(db.deaths[shown])) end
		local loot = db.loot[shown]
		if loot and next(loot) then
			y = y + 6
			local game = Skin.GameWindows()
			local label = Text(game and "GameFontNormalSmall" or "GameTooltipTextSmall", game and "label" or "muted")
			label:SetText(game and L.LOOTED or U.Upper(L.LOOTED))
			Place(label, 18)
			local list = {}
			for item, count in pairs(loot) do list[#list + 1] = { item = item, count = count } end
			table.sort(list, function(a, b) return a.count > b.count end)
			local perRow = math.floor((cardWide - Skin.Margin() * 2 - 24) / (ITEM_SIZE + 4))
			for at, entry in ipairs(list) do
				local square = Item(at)
				square.item = entry.item
				square:Set(U.ItemIcon(entry.item), U.ItemQuality(entry.item))
				square.count:SetText(entry.count > 1 and entry.count or "")
				square:ClearAllPoints()
				square:SetPoint("TOPLEFT", content, "TOPLEFT", ((at - 1) % perRow) * (ITEM_SIZE + 4), -(y + math.floor((at - 1) / perRow) * (ITEM_SIZE + 4)))
			end
			y = y + math.ceil(#list / perRow) * (ITEM_SIZE + 4)
		end
	end
	-- The way there, at its foot.
	local map, x = ns.PlaceOnMap(creature)
	-- (the surprise kept: no way there either)
	card.go:SetShown(map ~= nil and x ~= nil and not hidden)
	-- (the Maps module there and its atlas on)
	local maps = U.Sister("WandererMaps")
	local atlas = maps and maps.ShowHabitat and maps.AtlasOn()
	local canShow = met and not hidden and atlas and ns.Habitat(shown)[1] ~= nil
	card.atlas:ClearAllPoints()
	if card.go:IsShown() then card.atlas:SetPoint("LEFT", card.go, "RIGHT", 8, 0) else card.atlas:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", margin, margin) end
	card.atlas:SetShown(canShow and true or false)
	-- The words scroll down to those buttons, or to the card's foot without any.
	local foot = card.go:IsShown() and card.go:GetHeight() or card.atlas:IsShown() and card.atlas:GetHeight() or nil
	scroll:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -margin, margin + (foot and foot + 10 or 0))
	scroll:SetTotal(y + 8)
end

-- The window ---------------------------------------------------------------------------------------------------

local function MakeModel(parent)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetHeight(MODEL_HEIGHT)
	holder.ground = holder:CreateTexture(nil, "BACKGROUND")
	holder.ground:SetAllPoints()
	holder.ground:SetColorTexture(unpack(CARD_GROUND))
	-- (the game look: a quiet grey edge, as the game's own model frames, no golden one)
	Skin.Edges(holder, Skin.RGB(Skin.GameWindows() and "muted" or "gold", 0.35))
	local model = Skin.Model3D(holder, { rotate = true, facing = 0.6, turnStep = 0.35, zoomLeast = ZOOM_LEAST, zoomMost = ZOOM_MOST, zoomStep = 0.15,
		tip = L.MODEL_TIP, tipPad = L.MODEL_TIP_PAD })
	model:SetPoint("TOPLEFT", 1, -1)
	model:SetPoint("BOTTOMRIGHT", -1, 1)
	holder.model = model
	-- Never met: a question mark in its place.
	holder.unknown = Skin.Text(holder, "GameFontNormalHuge", "muted")
	holder.unknown:SetPoint("CENTER")
	holder.unknown:SetText("?")
	return holder
end

-- The card is a sheet: the width yours (a share of its height goes to the model, the rest to the scrolled words).
local function Create()
	local margin = Skin.Margin() + 8
	card = Skin.Window({ name = "WandererBestiaryCard", kind = "sheet", kicker = L.TITLE, title = "", sounds = false, gap = GAP,
		key = "bestiaryCard", still = "height", width = WIDTH, height = ALONE_HEIGHT, minWidth = 340, maxWidth = 620,
		onClose = function() ns.HideCard() end,
		-- Where it stands: on the right of the window that asked when the screen has room, else on the left of it (and
		-- of the window it is itself beside: a sheet beside its window), never over them nor moving them; room on neither
		-- side: in the middle of the screen (Wanderer's own way, the same for every sheet of the family). As tall as that
		-- window when it is tall, else its own height from its top.
		Place = function(self)
			self:ClearAllPoints()
			if not (owner and owner:IsShown()) then
				if self:GetParent() ~= UIParent then self:SetParent(UIParent) end
				self:SetFrameStrata("MEDIUM")
				self:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
				self:SetHeight(ALONE_HEIGHT)
				-- (a card already open changes hands without being shown again: its scale said here too)
				self:SetScale(Skin.FitScale(self))
				self.side = "center"
			else
				if self:GetParent() ~= owner then
					self:SetParent(owner)
					self:SetFrameLevel(owner:GetFrameLevel() + 10)
				end
				self:SetScale(1) -- (it has its owner's)
				-- (the window it stands beside, when that one is further left: the card goes left of both)
				local holder = owner:GetParent()
				if not (holder and holder ~= UIParent and holder.GetLeft and (holder:GetLeft() or math.huge) < (owner:GetLeft() or 0)) then holder = nil end
				local tall = (owner:GetHeight() or 0) >= ALONE_HEIGHT - 40
				self.side = Skin.Beside(self, owner, self:GetWidth(), GAP, not tall and ALONE_HEIGHT or nil, { still = true, holder = holder })
				if self.side == "center" then
					self:ClearAllPoints()
					self:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
					self:SetHeight(ALONE_HEIGHT)
				end
			end
			if self.grip then self.grip:Corner(self:Corner()) end
		end,
		Layout = function(self, width, height)
			if not content then return end
			cardWide = width
			content:SetWidth(width - self.margin * 2)
			self.modelHolder:SetHeight(math.max(MODEL_LEAST, math.min(MODEL_MOST, math.floor(height * MODEL_SHARE + 0.5))))
			-- (the words wrap again for a new width)
			if width ~= drawnWide then
				drawnWide = width
				Draw()
			else
				scroll:ScrollTo(scroll.offset)
			end
		end,
		Build = function(self)
			card = self
			-- (Escape closes it, as every window; alone in the middle of the screen it can be dragged aside)
			if UISpecialFrames then table.insert(UISpecialFrames, "WandererBestiaryCard") end
			self:SetMovable(true)
			self:RegisterForDrag("LeftButton")
			self:SetScript("OnDragStart", function(frame) if not (owner and owner:IsShown()) then frame:StartMoving() end end)
			self:SetScript("OnDragStop", function(frame) frame:StopMovingOrSizing() end)
			-- (closed in any way: the list no longer shows its line as chosen)
			self:HookScript("OnHide", function() ns.CardClosed() end)
			-- (the creature's name in the title: the cross's room kept)
			local title = self.title
			title:SetPoint("RIGHT", self, "RIGHT", -margin - 18, 0)
			title:SetWordWrap(true)
			self.rank = Skin.Chip(self)
			self.levels = Skin.Text(self, "GameTooltipText", "soft")
			-- (the levels go under it, or in its place: Draw)
			if self.gameArt then
				self.rank:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -8)
			else
				self.rank:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
			end
			local model = MakeModel(self)
			model:SetPoint("TOPLEFT", self.levels, "BOTTOMLEFT", 0, -10)
			model:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
			self.model, self.unknown = model.model, model.unknown
			self.modelHolder = model
			-- The way there, at the foot.
			self.go = Skin.Button(self, L.GO_THERE, function()
				local creature = shown and ns.Creature(shown)
				local map, x, py = ns.PlaceOnMap(creature)
				if map and x then GoTo(map, x, py, creature.name) end
			end, "main")
			self.go:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", margin, margin)
			Skin.Tooltip(self.go, function() return PlaceTip() end)
			-- Its habitat drawn on the Maps module's atlas, point by point.
			self.atlas = Skin.SmallButton(self, L.ON_ATLAS, function()
				local maps = _G.WandererMaps
				local creature = shown and ns.Creature(shown)
				if not (creature and type(maps) == "table" and maps.ShowHabitat) then return end
				maps.ShowHabitat(shown, creature.name, ns.Habitat(shown))
			end, L.ON_ATLAS_DESC)
			self.atlas:SetPoint("LEFT", self.go, "RIGHT", 8, 0)
			-- What it says, scrolled by the wheel.
			scroll = Skin.Scroller(self)
			-- (under the model, your log with it in one line: kills, deaths)
			self.strip = Skin.Text(self, "GameTooltipTextSmall", "soft")
			self.strip:SetPoint("TOP", model, "BOTTOM", 0, -6)
			scroll:SetPoint("TOPLEFT", model, "BOTTOMLEFT", 0, -24)
			scroll:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -margin, margin)
			content = scroll.canvas
			content:SetSize(WIDTH - margin * 2, 1)
		end })
	card:Hide()
end

-- A creature's card (its id), beside a window (nil: alone). False when the bestiary does not know it.
function ns.ShowCard(id, beside)
	id = tonumber(id)
	if not (id and ns.Known(id)) then return false end
	if not card then Create() end
	owner = beside
	-- (alone, it takes the controller as a window of its own; beside another, it is that one's side sheet)
	Skin.PadWindow(card, { takes = beside == nil })
	local changed = shown ~= id
	shown = id
	card:Place()
	card:Show()
	if changed then scroll:ScrollTo(0) end
	Draw()
	Skin.Get(card):Layout()
	return true
end

function ns.HideCard()
	shown = nil
	if card then card:Hide() end
end

function ns.CardShown() return card ~= nil and card:IsShown() and shown or nil end
function ns.CardOwner() return card and card:IsShown() and owner or nil end
function ns.Card() return card end -- (tests)

ns.OnChanged(function()
	if ns.CardShown() then
		Draw()
		Skin.RefreshHover(card)
	end
end)
