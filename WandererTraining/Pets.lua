local _, ns = ...
local L = ns.L

-- The abilities of a hunter's pets, in a window of their own (hunters only). On the left, every ability in three
-- sections (learned from beasts, taught by your class trainer, the others) with how many ranks your pet knows; on the
-- right, the one chosen: what your pet is and what it can learn, the pets that can learn it, then each rank (its
-- pet level, whether your pet knows it, whether you can teach it, its price at the class trainer) with the beasts
-- that teach it, their level and where they live. A click on a beast shows the way (the Maps module's arrow when it is
-- there, else the game's pin); its card opens its card in the Bestiary module when that is there. The data is
-- Data/Pets.lua and Data/PetBeasts.lua (built by a script from the game's tables, CMaNGOS and pfQuest).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local CONTENT_H = 600
local SEARCH_ROOM = 34
local LEFT_W = 270 -- (the abilities' width at first, a share of the width after)
local LEFT_SHARE, LEFT_LEAST, LEFT_MOST = 0.307, 270, 380
local RIGHT_X = 296
local RIGHT_W = 584
local ICON_BEAST = "Interface\\Icons\\Ability_Hunter_BeastTaming"
local PET = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet -- (nil when the game lacks it)

local window, left, right, view = nil, nil, nil, {}
local query = "" -- what is looked for (folded), "" for nothing
local selected -- the key of the ability shown
local leftRows, rightRows = {}, {}

-- Reading the game ------------------------------------------------------------------------------------------------

local function Hunter() return ns.class == "HUNTER" end

-- The other addons, asked each time (never kept): nil when they are not there or turned off.
local function Maps()
	local found = U.Sister("WandererMaps")
	return found and found.Go and found or nil
end
local function Bestiary(id)
	local found = _G.WandererBestiary
	if type(found) ~= "table" or not (found.Show and found.Known and found.IsOn and found.IsOn()) then return nil end
	return found.Known(id) and found or nil
end

local function SpellName(id)
	local name = U.SpellName(id)
	if not name and ns.Ask then ns.Ask(id) end
	return name
end
local function SpellIcon(id)
	return U.SpellIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Your pet: its family, level, and the training points left (nil: no pet of a hunter out).
local function PetNow()
	if not (UnitExists and U.Clean(U.Safe(UnitExists, "pet"))) then return nil end
	local family = _G.UnitCreatureFamily and U.Clean(U.Safe(_G.UnitCreatureFamily, "pet"))
	if type(family) ~= "string" or family == "" then return nil end
	local pet = { family = family, level = tonumber(U.Clean(U.Safe(UnitLevel, "pet"))) or 0 }
	if _G.C_PetInfo and _G.C_PetInfo.GetPetTrainingPoints then
		local total, used = U.Safe(_G.C_PetInfo.GetPetTrainingPoints)
		total, used = tonumber(U.Clean(total)), tonumber(U.Clean(used))
		if total and used then pet.total, pet.left = total, math.max(0, total - used) end
	end
	return pet
end

local function PetKnows(id)
	if PET ~= nil and C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, id, PET)
		if ok then return known and true or false end
	end
	return IsSpellKnown and U.Safe(IsSpellKnown, id, true) and true or false
end

-- A family's name in your language, kept once the game has answered (a failed answer is asked again next time).
local familyNames = {}
local function FamilyName(id)
	if familyNames[id] == nil then
		local info = C_CreatureInfo and C_CreatureInfo.GetCreatureFamilyInfo
		local family = info and U.Safe(info, id)
		local name = type(family) == "table" and U.Clean(family.name)
		if type(name) == "string" and name ~= "" then familyNames[id] = name end
	end
	return familyNames[id]
end

local function BeastName(id)
	local beast = ns.PET_BEASTS and ns.PET_BEASTS[id]
	return W.CreatureName(id) or (beast and beast[1]) or ("#" .. tostring(id))
end

-- The words after a beast's name: a rare, an elite, a boss (the game's own words).
local function KindWord(rank)
	if rank == 2 or rank == 4 then return _G.RARE end
	if rank == 1 then return _G.ELITE end
	if rank == 3 then return _G.BOSS end
	return nil
end

-- The beast's place: the game's map, x, y (0 to 1); nil, nil when it lives inside a dungeon.
local function Where(beast)
	local area, x, y, wx, wy, continent = beast[6], beast[7], beast[8], beast[9], beast[10], beast[11]
	if not (area and x and y) then return nil end
	local map = U.MapOfArea(area)
	if wx and wy and continent then
		local found, mx, my = U.WorldToMap(continent, wx, wy, map)
		if found and mx then return found, mx, my end
	end
	if map then return map, x / 100, y / 100 end
	return nil
end

-- The model ---------------------------------------------------------------------------------------------------------

local function SectionOf(ability)
	for _, rank in ipairs(ability.ranks) do
		if rank.beasts[1] then return 1 end
	end
	return ability.trainer and 2 or 3
end

-- What was worked out, kept until the game changes something: the trainer's lines (the whole class trainer model, the
-- dear part) and the list. Told stale by the events (Invalidate), whatever the window shows.
local soldCache, cache

local function Invalidate(trainer)
	cache = nil
	if trainer then soldCache = nil end
end

-- The class trainer's own lines by the pet spell they teach (price, the hunter's level): the page's entries.
local function Sold()
	if soldCache then return soldCache end
	local sold = {}
	local ok, model = pcall(ns.Build)
	for _, entry in ipairs(ok and model and model.entries or {}) do
		if entry.kind == "spell" then sold[entry.id] = entry end
	end
	soldCache = sold
	return sold
end

local function SamePet(a, b)
	if not a or not b then return a == b end
	return a.family == b.family and a.level == b.level and a.left == b.left and a.total == b.total
end

-- Every ability with what your pet (or you) knows of it, in its sections.
local function Gather()
	local pet = PetNow()
	if cache and SamePet(cache.pet, pet) then return cache.list, cache.pet end
	local sold = Sold()
	local list = {}
	for _, ability in ipairs(ns.PET_ABILITIES or {}) do
		local first = ability.ranks[1]
		local item = { ability = ability, name = SpellName(first.pet) or ability.key, icon = SpellIcon(first.pet), section = SectionOf(ability), ranks = {} }
		-- (a rank known makes the ones below it known: the game replaces them)
		local highest = 0
		for _, rank in ipairs(ability.ranks) do
			local recipe = ns.Learned(rank.teach) or ns.Learned(rank.pet)
			local knows = pet and PetKnows(rank.pet) or false
			local state = { rank = rank, recipe = recipe, knows = knows, entry = sold[rank.pet] or sold[rank.teach] }
			item.ranks[#item.ranks + 1] = state
			if knows and rank.rank > highest then highest = rank.rank end
		end
		local count = 0
		for _, state in ipairs(item.ranks) do
			if pet then
				state.knows = state.rank.rank <= highest
				if state.knows then count = count + 1 end
			elseif state.recipe then
				count = count + 1
			end
		end
		item.count, item.total = count, #item.ranks
		if pet then
			item.can = false
			for _, family in ipairs(ability.families) do
				if FamilyName(family) == pet.family then item.can = true end
			end
		end
		list[#list + 1] = item
	end
	table.sort(list, function(a, b)
		if a.section ~= b.section then return a.section < b.section end
		return a.name < b.name
	end)
	cache = { list = list, pet = pet }
	return list, pet
end

-- (looked for: the ability's name, or a beast that teaches it)
local function Matches(item)
	if query == "" or U.Matches(item.name, query, true) then return true end
	for _, state in ipairs(item.ranks) do
		for _, id in ipairs(state.rank.beasts) do
			if U.Matches(BeastName(id), query, true) then return true end
		end
	end
	return false
end

local SECTIONS = { "PETS_SECTION_BEASTS", "PETS_SECTION_TRAINER", "PETS_SECTION_OTHER" }

local function BuildLeft(list)
	wipe(leftRows)
	local section
	for _, item in ipairs(list) do
		if Matches(item) then
			if item.section ~= section then
				section = item.section
				leftRows[#leftRows + 1] = { header = L[SECTIONS[section]] }
			end
			local tone = item.count == 0 and "grey" or item.count == item.total and "green" or "gold"
			leftRows[#leftRows + 1] = { name = item.name, icon = item.icon, key = item.ability.key, item = item,
				chip = ("%d/%d"):format(item.count, item.total), tone = tone, color = item.count == item.total and item.total > 0 and Skin.COLORS.muted or nil }
		end
	end
end

local function Muted(text) return Skin.Colorize(text, "muted") end

local function BuildRight(item)
	wipe(rightRows)
	if not item then return end
	local sold = ns.PET_BEASTS or {}
	for _, state in ipairs(item.ranks) do
		local rank = state.rank
		local chip, tone
		if state.knows then chip, tone = L.PETS_KNOWN, "green"
		elseif state.recipe then chip, tone = L.PETS_TEACH, "gold"
		elseif rank.sold then chip, tone = L.PETS_SOLD, "blue"
		elseif rank.given then chip, tone = L.PETS_GIVEN, "grey" end
		local price = state.entry and state.entry.status ~= "known" and state.entry.price or 0
		local values = {}
		if rank.sold and not state.knows and not state.recipe and price > 0 then values.price = U.Coins(price) end
		local level = L.PETS_RANK_LEVEL:format(rank.level)
		rightRows[#rightRows + 1] = { name = L.PETS_RANK:format(rank.rank) .. "   " .. Muted(level), icon = SpellIcon(rank.pet),
			color = state.knows and Skin.COLORS.muted or nil, chip = chip, tone = tone, values = values, rank = rank, trainer = rank.sold and true or nil,
			link = C_Spell and C_Spell.GetSpellLink and C_Spell.GetSpellLink(rank.pet) or nil }
		for _, id in ipairs(rank.beasts) do
			local beast = sold[id]
			if beast then
				local name = BeastName(id)
				local kind = KindWord(beast[5])
				local zone = beast[6] and U.AreaName(beast[6]) or ""
				local levels = beast[2] == beast[3] and tostring(beast[2]) or (beast[2] .. "-" .. beast[3])
				local family = FamilyName(beast[4])
				rightRows[#rightRows + 1] = { name = name .. (kind and ("   " .. Muted(kind)) or ""), icon = ICON_BEAST, indent = 14, beast = id, title = name,
					chip = L.LEVEL_SOME:format(levels), tone = "grey", values = { price = zone }, plain = name,
					tip = { name, (family and (family .. (zone ~= "" and (U.SEPARATOR .. zone) or "")) or zone), L.PETS_TIP_BEAST } }
			end
		end
	end
end

-- Drawing -----------------------------------------------------------------------------------------------------------

local lastList, lastPet
local FitRight -- (below, with the window)

local function DrawLeft()
	if not left then return end
	local offset = left:Clamp(#leftRows)
	for index, line in ipairs(left.rows) do
		local row = leftRows[index + offset]
		line:Fill(row, row ~= nil and row.key == selected, nil, row and row.chip, row and row.tone)
		ns.MarkFound(line, row ~= nil and row.item ~= nil and query ~= "" and U.Matches(row.item.name, query, true))
	end
	left.empty:SetText(L.NOTHING_FOUND)
	left.empty:SetShown(#leftRows == 0)
end

local function DrawRight()
	if not right then return end
	local offset = right:Clamp(#rightRows)
	for index, line in ipairs(right.rows) do
		local row = rightRows[index + offset]
		line:Fill(row, false, row and row.values, row and row.chip, row and row.tone)
		ns.ShowMore(line, row ~= nil and row.beast ~= nil)
		ns.MarkFound(line, row ~= nil and row.beast ~= nil and query ~= "" and U.Matches(row.plain, query, true))
		ns.HoverRow(line)
	end
end

-- The words over the right table: the ability, your pet, who can learn it.
local function DrawHeader(item, pet)
	if not item then
		view.title:SetText("")
		view.icon:Hide()
		view.info:SetText("")
		view.families:SetText("")
		return
	end
	view.icon:Show()
	view.icon:Set(item.icon)
	view.title:SetText(item.name)
	local lines = {}
	if pet then
		local text = pet.left and L.PETS_PET_POINTS:format(pet.family, pet.level, pet.left, pet.total) or L.PETS_PET:format(pet.family, pet.level)
		lines[#lines + 1] = text
		lines[#lines + 1] = (item.can and L.PETS_CAN or L.PETS_CANNOT):format(pet.family)
	else
		lines[#lines + 1] = Muted(L.PETS_NO_PET)
	end
	view.info:SetText(table.concat(lines, "\n"))
	local names = {}
	for _, family in ipairs(item.ability.families) do names[#names + 1] = FamilyName(family) end
	local all = #item.ability.families >= #(ns.PET_FAMILIES or {}) and #names > 0
	if all then view.families:SetText(L.PETS_FAMILIES_ALL)
	elseif names[1] then view.families:SetText(L.PETS_FAMILIES:format(table.concat(names, ", ")))
	else view.families:SetText("") end
end

-- The right side (and the left's mark on the chosen one) from the rows already built.
local function DrawChosen()
	-- (the ability chosen, if the search leaves it; else the first one left)
	local item
	for _, row in ipairs(leftRows) do
		if row.item then
			if row.key == selected then
				item = row.item
				break
			end
			item = item or row.item
		end
	end
	selected = item and item.ability.key or nil
	BuildRight(item)
	DrawHeader(item, lastPet)
	FitRight()
	DrawLeft()
	DrawRight()
end

function ns.DrawPets()
	if not (window and window:IsShown()) then return end
	lastList, lastPet = Gather()
	BuildLeft(lastList)
	DrawChosen()
end

-- Choices on a beast -------------------------------------------------------------------------------------------------

local function GoTo(entry)
	local beast = ns.PET_BEASTS and ns.PET_BEASTS[entry.beast]
	local map, x, y
	if beast then map, x, y = Where(beast) end
	if not map then
		W.Print(L.PETS_NO_PLACE:format(entry.title or "?"))
		return false
	end
	if not U.Go(map, x, y, entry.title) then W.Print(L.PIN_FAILED) return false end
	return true
end

local function ToRoute(entry)
	local beast = ns.PET_BEASTS and ns.PET_BEASTS[entry.beast]
	local map, x, y
	if beast then map, x, y = Where(beast) end
	local maps = Maps()
	if not (map and maps and maps.AddStep) then return end
	local added, why = maps.AddStep(map, x, y, entry.title)
	if not added and why ~= "full" and why ~= "here" and why ~= "off" then W.Print(L.PIN_FAILED) end
end

-- (the card beside this window)
local function ShowCard(entry)
	local found = Bestiary(entry.beast)
	if found then found.Show(entry.beast, window) end
end

local function Actions(entry)
	local actions = {}
	local beast = ns.PET_BEASTS and ns.PET_BEASTS[entry.beast]
	if beast and Where(beast) then
		actions[#actions + 1] = { text = L.PETS_WAY, glyph = "chevron", hint = L.PETS_WAY_DESC, onClick = function() GoTo(entry) end }
		if Maps() and Maps().AddStep then
			actions[#actions + 1] = { text = L.PETS_ROUTE, glyph = "plus", hint = L.PETS_ROUTE_DESC, onClick = function() ToRoute(entry) end }
		end
	end
	if Bestiary(entry.beast) then
		actions[#actions + 1] = { text = L.PETS_CARD, glyph = "grid", hint = L.PETS_CARD_DESC, onClick = function() ShowCard(entry) end }
	end
	return actions
end

local function Menu(entry, owner)
	local actions = Actions(entry)
	if not actions[1] then return end
	Skin.ActionCard(owner, { title = entry.title or "", rows = actions, atCursor = owner == nil })
end

-- The window -----------------------------------------------------------------------------------------------------------

-- The panes share the width: the abilities take a share of it (between two bounds), the one chosen the rest; the ranks'
-- table takes the height left under the words of its head.
function FitRight()
	local height = view.icon:IsShown() and (U.Measure(view.info, "GetStringHeight", 16) + U.Measure(view.families, "GetStringHeight", 16)) or 0
	right:Resize(nil, view.height - 44 - 24 - height)
end

local function Create()
	local margin = Skin.Margin() + 8
	local top = Skin.GameWindows() and ns.GAME_TOP or (margin + 44)
	window = Skin.Window({ name = "WandererTrainingPets", title = L.PETS_TITLE, settings = "module:training", help = L.PETS_HELP,
		point = { "CENTER", UIParent, "CENTER", 0, 20 }, save = "trainingPetsPos",
		key = "trainingPets", width = RIGHT_X + RIGHT_W + margin * 2, height = CONTENT_H + top + margin,
		minWidth = 720, minHeight = 440, maxWidth = 1300, maxHeight = 900,
		Build = function(self)
			self.sub = Skin.Text(self, "GameFontHighlightSmall", "muted")
			self.sub:SetText(L.PETS_HEADING)
			local content = CreateFrame("Frame", nil, self)
			self.content = content
			-- (the words of a section's title measured: the abilities' pane is never narrower)
			self.probe = Skin.Text(content, "GameTooltipTextSmall", "label")
			self.probe:Hide()

			-- The abilities, under a field to look for one (or a beast).
			left = Skin.Table(content, {
				width = LEFT_W, rows = 30, most = 60, rowHeight = ns.RowHeight(), titles = false, padRight = false,
				columns = {},
				onClick = function(row)
					if row.key then
						selected = row.key
						right.offset = 0
						DrawChosen()
					end
				end,
				onDraw = DrawLeft,
			})
			left:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -SEARCH_ROOM)
			left:Fit(CONTENT_H - SEARCH_ROOM)
			local search = ns.SearchField(content, function(folded)
				query = folded
				left.offset, right.offset = 0, 0
				ns.DrawPets()
			end, function()
				-- (Enter: the first ability found)
				for _, row in ipairs(leftRows) do
					if row.item then
						selected = row.key
						break
					end
				end
				ns.DrawPets()
			end)
			search:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -2)

			-- The ability chosen.
			local area = CreateFrame("Frame", nil, content)
			area:SetPoint("TOPLEFT", content, "TOPLEFT", RIGHT_X, 0)
			area:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
			view.area = area
			view.icon = Skin.Icon(area, 32)
			view.icon:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -2)
			view.title = Skin.Text(area, "GameFontNormalLarge", "gold")
			view.title:SetPoint("LEFT", view.icon, "RIGHT", 10, 0)
			view.title:SetJustifyH("LEFT")
			if view.title.SetWordWrap then view.title:SetWordWrap(false) end
			view.info = Skin.Text(area, "GameTooltipText", "text")
			view.info:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -44)
			view.info:SetPoint("TOPRIGHT", area, "TOPRIGHT", -14, -44)
			view.info:SetJustifyH("LEFT")
			view.info:SetWordWrap(true)
			view.families = Skin.Text(area, "GameTooltipText", "soft")
			view.families:SetPoint("TOPLEFT", view.info, "BOTTOMLEFT", 0, -6)
			view.families:SetPoint("TOPRIGHT", view.info, "BOTTOMRIGHT", 0, -6)
			view.families:SetJustifyH("LEFT")
			view.families:SetWordWrap(true)

			-- Its ranks, and the beasts under each.
			right = Skin.Table(area, {
				width = RIGHT_W, rows = 30, most = 60, rowHeight = ns.RowHeight(), titles = false, nameLeast = 200, padRight = function(entry) return entry.beast ~= nil end,
				columns = { { key = "price", width = 170, justify = "RIGHT", drop = 1 } },
				onClick = function(row, mouse)
					if row.beast then
						if mouse == "RightButton" then return Menu(row) end
						if not GoTo(row) then Menu(row) end
					elseif row.trainer and mouse == "LeftButton" then
						ns.PinClassTrainer()
					end
				end,
				onDraw = DrawRight,
			})
			right:SetPoint("TOPLEFT", view.families, "BOTTOMLEFT", 0, -12)
			-- (a beast's own "...", as on the page's rows)
			right:EachRow(function(line)
				ns.DressMore(line, function(row) if row.entry and row.entry.beast then Menu(row.entry, row.menu) end end)
			end)
			right:Fit(CONTENT_H - 120)

			self:HookScript("OnShow", function()
				Invalidate(true) -- (nothing was heard while it was closed)
				ns.DrawPets()
			end)
			self:HookScript("OnHide", function(shown)
				local found = _G.WandererBestiary
				if type(found) == "table" and found.Hide then found.Hide(shown) end
			end)
		end,
		Layout = function(self, width, height)
			local spare = ns.PlaceHeading(self)
			local wide, tall = width - 2 * self.margin, height - spare - self.margin
			view.height = tall
			local least = LEFT_LEAST
			for _, key in ipairs(SECTIONS) do
				self.probe:SetText(U.Upper(L[key]))
				least = math.max(least, math.ceil(U.Measure(self.probe, "GetStringWidth", 0)) + 8 + 8 + Skin.SCROLL_WIDTH + 6)
			end
			local leftWide = math.max(least, math.min(LEFT_MOST, math.floor(wide * LEFT_SHARE + 0.5)))
			view.area:ClearAllPoints()
			view.area:SetPoint("TOPLEFT", self.content, "TOPLEFT", leftWide + RIGHT_X - LEFT_W, 0)
			view.area:SetPoint("BOTTOMRIGHT", self.content, "BOTTOMRIGHT", 0, 0)
			left:Resize(leftWide, tall - SEARCH_ROOM)
			local rightWide = wide - (leftWide + RIGHT_X - LEFT_W)
			view.title:SetWidth(math.max(40, rightWide - 42))
			right:Resize(rightWide)
			FitRight()
		end })

	-- Your pet came, learned something, grew: drawn again (many events come at once).
	local redraw = U.Debounce(0.2, function() ns.DrawPets() end)
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PET_BAR_UPDATE", "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "PET_UI_UPDATE", "PLAYER_MONEY" }) do
		pcall(events.RegisterEvent, events, event)
	end
	pcall(events.RegisterUnitEvent, events, "UNIT_PET", "player")
	pcall(events.RegisterUnitEvent, events, "UNIT_LEVEL", "player", "pet")
	events:SetScript("OnEvent", function(_, event, unit)
		if not window:IsShown() then return end -- (opened again: everything is read afresh)
		-- (the trainer's lines change with what you know, your money and your level; the pet is looked at each time)
		if event == "SPELLS_CHANGED" or event == "PLAYER_MONEY" or event == "PLAYER_LEVEL_UP" or (event == "UNIT_LEVEL" and unit == "player") then
			Invalidate(true)
		elseif event == "UNIT_PET" or event == "UNIT_LEVEL" or event == "PET_UI_UPDATE" then
			Invalidate(false)
		end
		redraw()
	end)
end

-- Opening ---------------------------------------------------------------------------------------------------------------

function ns.TogglePets()
	if window and window:IsShown() then return window:Hide() end
	if not ns.Settings() then return ns.SayOff() end
	-- (typed by another class)
	if not Hunter() then return W.Print(L.PETS_HUNTERS) end
	if not window then Create() end
	window:Open()
end

function ns.ClosePets() if window then window:Hide() end end

-- (read by the tests)
function ns.PetsState() return lastList, lastPet end
function ns.PetsRows() return leftRows, rightRows end
