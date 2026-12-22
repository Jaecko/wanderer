local _, ns = ...
local L = ns.L

-- What an item is still for, in one verdict at the foot of its tooltip: "To keep: for your quest Hogger's Head" or
-- "No use left for you: the recipe is known", its next reasons under it (all of them with Shift). Reasons come from
-- providers: Wanderer's own (your quests, your class's spell reagents and tools, your professions' tools and
-- reagents, locked boxes and their keys, your pet's food, the classes that may use it, a recipe already known, junk)
-- and the extensions' (W.ItemVerdict: Bags, Quests, Professions, Auction...). Every reason is the game's own fact:
-- nothing is guessed, an item nobody knows a use of gets no verdict, and an item new to WoW Forever is never called
-- useless while so little is known of it. The same reasons serve the bags-full card and the guard at a sale.
-- Items new to Forever (ItemData.lua) also get a line of their own and a blue outline where Wanderer draws items.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local MORE = 2 -- reasons shown under the verdict without Shift
local FOOD_GAP = 30 -- a pet leaves food this many levels below its own
-- The colour of what is new to Forever (its line, its ring), by the colour vision chosen.
local FRESH = { normal = { 0.36, 0.62, 0.95 }, redgreen = { 0.8, 0.82, 1 }, blueyellow = { 0.84, 0.72, 0.98 } }
local function FreshRGB() return unpack(ns.Skin.ModeSet(FRESH)) end
local CLASS_BITS = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }
-- The professions' skill lines, each with a spell carrying its name in the game's language.
local LINE_SPELLS = { [164] = 2018, [165] = 2108, [171] = 2259, [182] = 2366, [185] = 2550, [186] = 2575, [197] = 3908,
	[202] = 4036, [333] = 7411, [356] = 7620, [393] = 8613, [129] = 3273 }
local LOCKPICKING = 1804

local providers = {}
local D -- (ItemData.lua's tables)

local function Tooltips() local db = ns.db return db and db.enabled and db.tooltips or nil end
local function VerdictOn() local t = Tooltips() return t ~= nil and t.verdict ~= false end
-- The verdict drawn in the tooltips: the lines saying the same facts step aside (every fact said once).
function ns.VerdictShown() return VerdictOn() end
function ns.FreshOn() local t = Tooltips() return t ~= nil and t.fresh ~= false end

-- An item new to WoW Forever (not in the Classic Era client): false when the option is off.
function ns.ItemFresh(id)
	id = tonumber(id)
	return id ~= nil and ns.FreshOn() and D ~= nil and D.fresh[id] == true or false
end

-- fn(item) -> a reason, a list of reasons or nil; a reason: { keep = true (a use left) or false (none for you), text,
-- weight (the strongest first, 0 to 100) }. item: { id, link, data (the tooltip's, when there is one), bag, slot }.
-- key: one provider of that kind (a new one takes its place).
function ns.ItemVerdict(fn, key) U.Provide(providers, fn, key) end

local function MyClass()
	local _, class = Safe(UnitClass, "player")
	return Clean(class)
end

-- Your other characters of these classes (a class mask): their names, in their class's colour.
local function OthersOf(mask)
	local names = {}
	for _, character in ipairs(ns.Characters and ns.Characters(true) or {}) do
		local bit = CLASS_BITS[character.class or ""]
		if bit and math.floor(mask / bit) % 2 == 1 then names[#names + 1] = U.ClassName(character.name, character.class) end
	end
	return names
end
local function Has(mask, class) local bit = CLASS_BITS[class or ""] return bit ~= nil and math.floor(mask / bit) % 2 == 1 end

-- A profession's name in your language, by its skill line, yours or not (API 41).
local lineNames = {}
local function LineName(line)
	if lineNames[line] == nil then
		lineNames[line] = U.SpellName(LINE_SPELLS[line]) or false
	end
	return lineNames[line] or nil
end
U.LineName = LineName

-- Your professions' skill lines, and the professions (by name) your other characters have.
local function MyLines()
	local lines = {}
	for _, profession in ipairs(U.Professions()) do if profession.line then lines[profession.line] = profession end end
	return lines
end
local function OthersWith(professionName)
	local names = {}
	for key, entry in pairs(ns.root and ns.root.reagentsKnown or {}) do
		if key ~= ns.CharacterKey() and type(entry) == "table" and type(entry.professions) == "table" and entry.professions[professionName] then
			for _, character in ipairs(ns.Characters and ns.Characters(true) or {}) do
				if character.key == key then names[#names + 1] = U.ClassName(character.name, character.class) end
			end
		end
	end
	return names
end

local function Keep(text, weight) return { keep = true, text = text, weight = weight } end
local function Spare(text, weight) return { keep = false, text = text, weight = weight } end
-- (a fact the game or another of Wanderer's lines already writes in the tooltip: it counts, it is never said twice)
local function Quiet(reason) reason.quiet = true return reason end

-- The game's own words in the tooltip ("Already known"...).
local function Says(data, words)
	if not (words and type(data) == "table") then return false end
	for _, line in ipairs(type(data.lines) == "table" and data.lines or {}) do
		local text = Clean(line.leftText)
		if text == words then return true end
	end
	return false
end

-- Wanderer's own reasons ----------------------------------------------------------------------------------------

local function QuestReason(item)
	local need = ns.QuestNeed and ns.QuestNeed(item.id)
	if not need then return nil end
	if need.complete then return Keep(L.VERDICT_QUEST_DONE_ITEMS:format(need.quest), 70) end
	return Keep(L.VERDICT_QUEST:format(need.quest, need.have or 0, need.need or 0), 95)
end

local function SpellReagent(item)
	local mask = D.spellReagents[item.id]
	if not mask then return nil end
	if Has(mask, MyClass()) then return Keep(L.VERDICT_SPELL_REAGENT, 85) end
	local others = OthersOf(mask)
	if others[1] then return Keep(L.VERDICT_SPELL_REAGENT_OF:format(table.concat(others, ", ")), 45) end
	return nil
end

local function Tool(item)
	local reasons = {}
	local classes = D.toolClasses[item.id]
	if classes and Has(classes, MyClass()) then reasons[#reasons + 1] = Keep(L.VERDICT_CLASS_TOOL, 85) end
	local lines = D.toolLines[item.id]
	if lines then
		local mine = MyLines()
		for _, line in ipairs(lines) do
			local name = LineName(line)
			if mine[line] then
				reasons[#reasons + 1] = Keep(L.VERDICT_TOOL:format(name or mine[line].name), 85)
			elseif name then
				local others = OthersWith(name)
				if others[1] then reasons[#reasons + 1] = Keep(L.VERDICT_TOOL_OF:format(name, table.concat(others, ", ")), 45) end
			end
		end
	end
	return reasons
end

-- Your lockpicking rank (nil: not a rogue, or the game does not say).
local function Lockpicking()
	if MyClass() ~= "ROGUE" then return nil end
	local name = U.SpellName(LOCKPICKING)
	return name and U.SkillRank(name)
end

local function Locked(item)
	local need = D.lockpick[item.id]
	if need then
		local rank = Lockpicking()
		if rank and rank >= need then return Keep(L.VERDICT_LOCK_YOURS, 75) end
		if rank then return Keep(L.VERDICT_LOCK_LATER:format(need, rank), 60) end
		local rogues = OthersOf(CLASS_BITS.ROGUE)
		if rogues[1] then return Keep(L.VERDICT_LOCK_OF:format(table.concat(rogues, ", "), need), 50) end
		return Keep(L.VERDICT_LOCK:format(need), 35)
	end
	local opens = D.keys[item.id]
	if opens then
		local name = U.ItemName(opens[1])
		-- (a box the game has not told yet: asked for, its name there the next time)
		if not name then U.LoadItem(opens[1]) end
		return Keep(name and L.VERDICT_KEY:format(name) or L.VERDICT_KEY_UNNAMED, 65)
	end
	return nil
end

-- What your pet eats: the kinds its diet names, read from the game's words (nil: no pet, or words not matched).
local function PetDiet()
	if MyClass() ~= "HUNTER" or not (UnitExists and Clean(Safe(UnitExists, "pet"))) then return nil end
	local names = { Safe(_G.GetPetFoodTypes) }
	if not names[1] then return nil end
	local kinds, any = {}, false
	for _, name in ipairs(names) do
		name = Clean(name)
		for kind = 1, 8 do
			if type(name) == "string" and name:lower() == (L["VERDICT_FOOD_KIND_" .. kind] or ""):lower() then kinds[kind], any = true, true end
		end
	end
	return any and kinds or false
end

local function PetFood(item)
	local food = D.petFood[item.id]
	if not food then return nil end
	local diet = PetDiet()
	if diet == nil then return nil end
	-- (the words of the diet not known in this language: its level alone is judged)
	if diet ~= false and not diet[food[1]] then return nil end
	local level = tonumber(Clean(Safe(UnitLevel, "pet"))) or 0
	if food[2] > 0 and food[2] < level - FOOD_GAP then return Spare(L.VERDICT_FOOD_WEAK, 35) end
	return Keep(L.VERDICT_FOOD, 70)
end

local function Classes(item)
	local mask = D.classOnly[item.id]
	if not mask or Has(mask, MyClass()) then return nil end
	local others = OthersOf(mask)
	if others[1] then return Keep(L.VERDICT_FOR_OTHER:format(table.concat(others, ", ")), 45) end
	return Quiet(Spare(L.VERDICT_NOT_YOUR_CLASS, 40)) -- (the game: its classes in red)
end

local function Wear(item)
	if not (ns.CanWear and item.link) then return nil end
	if ns.CanWear(item.link) == false then return Quiet(Spare(L.VERDICT_CANNOT_WEAR, 25)) end -- (the game: its kind in red)
	return nil
end

local function Recipe(item)
	if Says(item.data, _G.ITEM_SPELL_KNOWN) then return Quiet(Spare(L.VERDICT_RECIPE_KNOWN, 40)) end -- (the game: "Already known")
	return nil
end

local function Reagent(item)
	local reasons = {}
	for _, use in ipairs(ns.ReagentUses and ns.ReagentUses(item.id) or {}) do
		if use.mine then
			reasons[#reasons + 1] = Keep(use.count > 0 and L.VERDICT_REAGENT_COUNT:format(use.name, use.count) or L.VERDICT_REAGENT:format(use.name), use.count > 0 and 65 or 55)
		elseif use.alt then
			reasons[#reasons + 1] = Keep(L.VERDICT_REAGENT_ALT:format(use.name), 40)
		end
	end
	return reasons
end

local function Junk(item)
	if Clean(U.ItemQuality(item.id)) ~= 0 then return nil end
	local price = U.SellPrice(item.id)
	if price and price > 0 then return Spare(L.VERDICT_JUNK, 15) end
	return nil
end

-- The reasons ----------------------------------------------------------------------------------------------------

-- Every reason known for an item, the uses left first and the strongest first. item: an id, a link, or { id, link,
-- data, bag, slot }.
function ns.ItemReasons(item)
	if type(item) ~= "table" then item = { id = item } end
	if type(item.id) == "string" then item.link, item.id = item.link or item.id, U.ItemID(item.id) end
	item.id = tonumber(item.id)
	if not (item.id and D) then return {} end
	local reasons = {}
	for _, provider in ipairs(providers) do
		local ok, got = pcall(provider.fn, item)
		if ok and type(got) == "table" then
			if got.text then got = { got } end
			for _, reason in ipairs(got) do
				if type(reason) == "table" and type(reason.text) == "string" and reason.text ~= "" then reasons[#reasons + 1] = reason end
			end
		end
	end
	table.sort(reasons, function(a, b)
		if a.keep ~= b.keep then return a.keep end
		return (a.weight or 0) > (b.weight or 0)
	end)
	return reasons
end

-- The verdict: true (a use left), false (none left for you, with a reason), nil (nothing known); its reasons.
-- An item new to Forever is never "no use left".
function ns.ItemUseful(item)
	-- (a table of its own: ItemReasons writes the id of a bare link in it)
	if type(item) ~= "table" then item = { id = item } end
	local reasons = ns.ItemReasons(item)
	local first = reasons[1]
	if not first then return nil, reasons end
	if first.keep then return true, reasons end
	if D and D.fresh[item.id or 0] then return nil, reasons end
	return false, reasons
end

-- How useful, 0 (let go first) to 100, for the bags-full card: no reason at all counts as 50.
function ns.ItemWorthKeeping(item)
	local useful, reasons = ns.ItemUseful(item)
	if useful == true then return 50 + (reasons[1].weight or 0) / 2, reasons end
	if useful == false then return 50 - (reasons[1].weight or 0), reasons end
	return 50, reasons
end

-- The tooltip ----------------------------------------------------------------------------------------------------

local function AddLines(tooltip, id, data)
	local added = false
	if ns.ItemFresh(id) then
		U.TooltipBlock(tooltip)
		tooltip:AddLine(L.VERDICT_FRESH, FreshRGB())
		added = true
	end
	if not VerdictOn() then return added end
	local link = tooltip.GetItem and select(2, Safe(tooltip.GetItem, tooltip))
	local useful, reasons = ns.ItemUseful({ id = id, link = Clean(link), data = data })
	if useful == nil then return added end
	-- (only what the tooltip does not say already: the game's own words, another line of Wanderer's; the verdict's
	-- side only, Shift adding the other side's)
	local all = U.PadShiftDown()
	local said = {}
	for _, reason in ipairs(reasons) do
		if not reason.quiet and (reason.keep == useful or all) then said[#said + 1] = reason end
	end
	local first = said[1]
	if not first or first.keep ~= useful then return added end
	local r, g, b = ns.Skin.RGB(useful and "good" or "warn")
	-- (one block with the Forever line above, when there is one)
	if not added then U.TooltipBlock(tooltip) end
	tooltip:AddLine((useful and L.VERDICT_KEEP or L.VERDICT_SPARE):format(first.text), r, g, b, true)
	local most = all and #said or math.min(#said, MORE + 1)
	r, g, b = ns.Skin.RGB("soft")
	for index = 2, most do tooltip:AddLine("  " .. said[index].text, r, g, b, true) end
	if not all and #said > most then tooltip:AddLine("  " .. L.VERDICT_MORE, ns.Skin.RGB("muted")) end
	return true
end

function ns.InitItemVerdict()
	D = ns.ITEM_DATA
	if not D then return end
	for key, fn in pairs({ quest = QuestReason, spellReagent = SpellReagent, tool = Tool, lock = Locked, petFood = PetFood,
		classes = Classes, wear = Wear, recipe = Recipe, reagent = Reagent, junk = Junk }) do
		ns.ItemVerdict(fn, key)
	end
	U.OnItemTooltip(AddLines)
end

-- The option of the items new to Forever changed: every window drawing items draws them again.
function ns.RefreshFresh() ns.RefreshAll() end

-- An item's square outlined in blue when the item is new to Forever: a ring inside its edge, so the quality's own
-- colour stays around it (any square: a Skin.Icon, a bag's button). item: a link or an id; nil: nothing.
local RING, INSET = 2, 2
function ns.Skin.FreshMark(square, item)
	if not square then return false end
	local id = type(item) == "string" and U.ItemID(item) or tonumber(item)
	local fresh = ns.ItemFresh(id)
	if not square.freshRing then
		if not fresh then return false end
		local ring = {}
		for index, points in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, -1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1 }, { "TOPLEFT", "BOTTOMLEFT", 1, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", -1, 0 } }) do
			local edge = square:CreateTexture(nil, "OVERLAY", nil, 2)
			if index <= 2 then
				edge:SetPoint(points[1], square, points[1], INSET, points[4] * INSET)
				edge:SetPoint(points[2], square, points[2], -INSET, points[4] * INSET)
				edge:SetHeight(RING)
			else
				edge:SetPoint(points[1], square, points[1], points[3] * INSET, -INSET)
				edge:SetPoint(points[2], square, points[2], points[3] * INSET, INSET)
				edge:SetWidth(RING)
			end
			ring[index] = edge
		end
		square.freshRing = ring
	end
	local r, g, b = FreshRGB()
	for _, edge in ipairs(square.freshRing) do
		edge:SetColorTexture(r, g, b, 0.95)
		edge:SetShown(fresh)
	end
	return fresh
end
