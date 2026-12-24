local _, ns = ...
local L = ns.L

-- Wanderer's character sheet, in place of the game's while it shows your equipment: your character large in the
-- middle (turned with a drag, a little closer with the wheel), your pieces in two columns on its sides and your
-- weapons under it (each with its name in its quality's color, its item level, a quiet word when it is broken or
-- nearly), your name, level, class and guild above with your item level; beside, three pages: your
-- characteristics as the game groups them (its own words under the mouse), your outfits (worn, chosen, made from
-- what you wear) and your titles. A piece works as the game's: a click or a drag takes it, an item dropped on it
-- (or on your character) is put on; a right click, or Alt under the mouse, shows the pieces of your bags that fit
-- there. The game's sheet stays open out of sight (Skin.AsideGameWindow): its other pages (reputation, currency...)
-- are a click away at the foot, and a link gives the game's whole sheet back for this character (another one above
-- it brings Wanderer's back). The game's key (C) and its window's life are untouched: closed by the game, this one
-- goes with it; closed here, the game's closes too. Inspecting another player stays the game's.
-- Its look follows the calm of the finest character sheets: your character alone in a soft light between two dark
-- sides, each piece a square with its words on a dark band fading toward your character (its item level next to
-- the square, its enchant beyond, mirrored on the right), an empty place only its outline, and a few slow breaths
-- (your character, a piece just changed, the pieces that fit) instead of anything that moves on its own.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local API = ns.API -- (a game function this client may lack: nil then)

local WIDTH, HEIGHT = 1120, 680 -- (at first; then as you leave it)
local MIN_WIDTH, MAX_WIDTH, MIN_HEIGHT, MAX_HEIGHT = 940, 1700, 616, 1000
local SIDE = 280 -- the pages beside
local SIDE_LEAST, SIDE_MOST = 240, 380 -- (they widen a little with the window)
local COLUMN = 236 -- a column of pieces
local COLUMN_LEAST, COLUMN_MOST = 180, 260 -- (narrower as the window narrows: your character keeps its room; wider as it widens)
local MODEL_LEAST = 264 -- (the room your character is given before the columns grow)
local SQUARE, SLOT_ROW, SLOT_GAP = 42, 50, 4
local TOP = 112 -- (under the heading and the tabs)
local GAME_TOP, GAME_RULE = 54, 7 -- (the game look: the heading in the game's bar, a line of its actions, the rule, the tabs)
local STAGE_GAP = 12 -- (between a column of pieces and your character)
local MORE_TABS = 32 -- (the side under the choice over the tabs)
local FACTS_BUTTONS = 110 -- (the game look: the heading's cross, cog and help, beside the game's window button)
local ZOOM_LEAST, ZOOM_MOST, ZOOM_STEP = 0.8, 1.2, 0.08 -- (a little closer or further, never a close-up)
local FACING = 0.35 -- (a little turned at first: three quarters read better than a full face)
local BAND = 0.5 -- the dark band under a piece's words, at its square
local SIDES, FLOOR, LIGHT = 0.42, 0.34, 0.07 -- the stage's dark sides and floor, the light behind your character
local EMPTY_ALPHA = 0.4 -- an empty place's outline
local BLACK = { 0, 0, 0 }
local LOW_WEAR = 25 -- percent: a piece this worn is said
local FIT_PER_ROW, FIT_SQUARE = 6, 34
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
local HAND_SLOTS = { 16, 17, 18 }
local FIGHT_SLOTS = { [0] = true, [16] = true, [17] = true, [18] = true } -- (what the game lets you change in a fight)
-- (pieces the kit's list of kinds leaves out: a shirt, a tabard, ammunition)
local MORE_KINDS = { INVTYPE_BODY = { 4 }, INVTYPE_TABARD = { 19 }, INVTYPE_AMMO = { 0 } }
-- The fields the game's characteristics write on their frame (read back for their own tooltip).
local FIELDS = { "tooltip", "tooltip2", "tooltip3", "tooltipLabel", "onEnterFunc", "UpdateTooltip", "numericValue", "damage",
	"attackSpeed", "offhandDamage", "offhandAttackSpeed", "bonusDamage", "dps", "minModifier", "speed", "runSpeed",
	"flightSpeed", "swimSpeed", "unit", "wasSwimming" }
local RESISTANCES = { "ARCANE_RESIST", "FIRE_RESIST", "FROST_RESIST", "NATURE_RESIST", "SHADOW_RESIST" }

local window, placeGame, reopen, probe, flyout
local hooked = false
local slots = {} -- the rows of the pieces
local pages = {} -- the pages beside: stats, outfits, titles
local stats -- the characteristics read last (kept through a fight)
local hovered -- the piece under the mouse (Alt: what fits there)
local drawSoon
local enchants, enchantCount = {}, 0 -- a piece's enchant words by its link (false: none)

local function DB() return ns.DB() end

-- Wanderer's sheet wanted: Outfits on, its setting on, and the game's not chosen for this character.
local function On() return ns.On() and ns.Settings().sheet ~= false end
local function GameChosen() return DB().sheetGame == true end
local function Game() return rawget(_G, "CharacterFrame") end
local function Doll() return rawget(_G, "PaperDollFrame") end
-- The game's sheet open on your equipment.
local function DollShown()
	local sheet, doll = Game(), Doll()
	return sheet ~= nil and type(sheet.IsShown) == "function" and sheet:IsShown() and doll ~= nil
		and type(doll.IsShown) == "function" and doll:IsShown() and true or false
end
local function Away() return On() and not GameChosen() and DollShown() end
-- (ours closed while the game's sheet stays open out of sight (in a fight it cannot be closed by us; out of one it may not
-- have followed): ours is not shown again over it until the game's closes, by its key or at its next opening)
local closedInFight = false
-- (and the other way: ours shown alone, the game's shut. The key of the sheet pressed after that cross shuts the game's, out of
-- sight: ours comes alone then, at once, so each press does what the player sees. Pressed again in the fight, the game's opens
-- out of sight and ours goes back to the state above; out of one, the key is ours while it lasts: it closes ours)
local lone = false
local closedAt, loneAt -- (when the game's closed under the first state, or opened under the second: read by the key's hook)
-- A line of the sheet's log (/wanderer fiche dump) when it is on.
local function Log(step) U.SheetLog(step) end

local function Fighting()
	return InCombatLockdown() or Clean(Safe(UnitAffectingCombat, "player")) and true or false
end

-- A few words at the foot of the sheet or the inspection (a refusal, a full bag), gone after a while.
function ns.SheetSay(owner, text, role)
	owner.saidAt = (owner.saidAt or 0) + 1
	local mine = owner.saidAt
	owner.said:SetText(Skin.Colorize(text, role or "bad"))
	owner.said:Show()
	C_Timer.After(6, function() if owner.saidAt == mine then owner.said:SetText("") end end)
end
local function Say(text, role)
	if window and text then ns.SheetSay(window, text, role) end
end
ns.SheetSaid = function() return window and window.said:GetText() or "" end -- (tests)

-- Slow breaths: a text, a square or your character comes up from nothing (after a delay), easing out. One driver,
-- asleep when nothing comes; everything shown at once when the window goes.
local breathing, breather = {}, nil
local function SetSeen(region, alpha)
	-- (a model's own alpha: the frame's does not reach the character on every client)
	if region.SetModelAlpha then pcall(region.SetModelAlpha, region, alpha) else region:SetAlpha(alpha) end
end
local function Breathe(_, elapsed)
	local any = false
	for region, breath in pairs(breathing) do
		breath.t = breath.t + elapsed
		if breath.t >= 0 then
			local share = math.min(1, breath.t / breath.long)
			SetSeen(region, 1 - (1 - share) * (1 - share))
			if share >= 1 then breathing[region] = nil end
		end
		any = any or breathing[region] ~= nil
	end
	if not any then breather:SetScript("OnUpdate", nil) end
end
local function BreatheIn(region, long, delay)
	if not region then return end
	SetSeen(region, 0)
	breathing[region] = { t = -(delay or 0), long = long }
	if not breather then breather = CreateFrame("Frame") end
	breather:SetScript("OnUpdate", Breathe)
end
local function BreatheAll()
	for region in pairs(breathing) do SetSeen(region, 1) end
	breathing = {}
	if breather then breather:SetScript("OnUpdate", nil) end
end
ns.SheetBreathing = function() return next(breathing) ~= nil end -- (tests)

-- A place's name, as the game says it.
local SlotName = U.SlotName

-- Pieces -----------------------------------------------------------------------------------------------------

-- The game's empty picture for a place (the outline of a helm, a ring...).
local function EmptyIcon(slot)
	local key = ns.SLOT_KEYS and ns.SLOT_KEYS[slot]
	if not (key and API("GetInventorySlotInfo")) then return nil end
	local _, icon = Safe(API("GetInventorySlotInfo"), key)
	return Clean(icon)
end
ns.EmptyIcon = EmptyIcon

-- Its wear in a few words: broken, or this worn (nil: nothing worth a word).
local function WearWords(slot)
	if Clean(Safe(API("GetInventoryItemBroken"), "player", slot)) then return L.SLOT_BROKEN end
	local current, most = Safe(GetInventoryItemDurability, slot)
	current, most = Clean(current), Clean(most)
	if not (current and most and most > 0) then return nil end
	if current <= 0 then return L.SLOT_BROKEN end
	local share = math.floor(current / most * 100)
	if share <= LOW_WEAR then return L.SLOT_WORN:format(share) end
end

-- Its enchant in the game's own words (its tooltip's enchant line, "Enchanted:" left out); nil: none, or not known
-- yet (asked again at the next drawing). Kept by link: a link carries its enchant. unit: whose piece (you unless said).
local function EnchantWords(slot, link, unit)
	local id = link and link:match("item:%d+:(%d*)")
	if not id or id == "" or id == "0" then return nil end
	if enchants[link] ~= nil then return enchants[link] or nil end
	local tips = rawget(_G, "C_TooltipInfo")
	local data = tips and tips.GetInventoryItem and Clean(Safe(tips.GetInventoryItem, unit or "player", slot))
	if type(data) ~= "table" then return nil end
	local kinds = rawget(_G, "Enum") and Enum.TooltipDataLineType
	local kind = kinds and kinds.ItemEnchantmentPermanent
	-- (the game's "Enchanted: %s", cut around its %s)
	local format = rawget(_G, "ENCHANTED_TOOLTIP_LINE")
	local before, after
	if type(format) == "string" then before, after = format:match("^(.-)%%s(.-)$") end
	local words
	for _, line in ipairs(U.TooltipLines(data.lines)) do
		local text = line.text
		local wrapped = before ~= nil and #text > #before + #after and text:sub(1, #before) == before
			and (after == "" or text:sub(-#after) == after)
		if wrapped then text = text:sub(#before + 1, #text - #after) end
		if (kind and line.type == kind) or wrapped then
			words = strtrim(text)
			break
		end
	end
	if enchantCount >= 200 then enchants, enchantCount = {}, 0 end
	enchants[link], enchantCount = words or false, enchantCount + 1
	return words
end
ns.EnchantWords = EnchantWords -- (tests)

-- The dark band under a piece's words: as wide as its words, from under its square toward your character.
local function FitBand(row)
	local widest = 0
	for _, text in ipairs({ row.name, row.line }) do
		widest = math.max(widest, math.min(row.textWidth, U.Measure(text, "GetStringWidth", 0) or 0))
	end
	row.band:SetWidth(SQUARE / 2 + 10 + widest + 36)
	row.band:Show()
end

-- An item aimed at some pieces only (an armor kit, a sharpening stone, an enchanting scroll): the places that take it
-- framed in gold, the others stepping back, the game judging; nothing aimed: as they are.
local function MarkFit(row)
	local fits
	if ItemLocation and ItemLocation.CreateFromEquipmentSlot then
		local ok, location = pcall(ItemLocation.CreateFromEquipmentSlot, ItemLocation, row.slot)
		if ok then fits = U.TargetFits(location) end
	end
	row:SetAlpha(fits == false and 0.3 or 1)
	if fits and not row.fit then
		row.fit = row:CreateTexture(nil, "OVERLAY", nil, 6)
		row.fit:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -3, 3)
		row.fit:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 3, -3)
		local gold = Skin.COLORS.gold
		row.fit:SetColorTexture(gold[1], gold[2], gold[3], 0.45)
	end
	if row.fit then row.fit:SetShown(fits == true) end
	ns.SheetAim(row)
end
-- While an item is aimed (an armor kit, a stone, a scroll): a click on a piece must reach the game as its own sheet
-- gives it, or the game blocks Wanderer. Over each place then, the game's own secure button (the kit's carrier, never a
-- child of the sheet), using that place as a /use would (the item aimed goes on the piece); put away once nothing is aimed.
local function Aiming() return Clean(Safe(API("SpellIsTargeting"))) and true or false end
function ns.SheetAim(row)
	-- (in a fight the carrier hides its buttons by itself: set again as it ends)
	if InCombatLockdown() then return end
	local aiming = Aiming()
	if aiming and not row.aim then
		row.aim = Skin.SecureOver(window, row, "WandererOutfitsAim" .. row.slot, function()
			return Aiming() and { "macro", "/use " .. row.slot } or nil
		end, nil, { sound = false })
	elseif row.aim then
		row.aim:Refresh()
	end
	-- (the row left out of the controller's list while its button lies over it: the choice moves to that button, as it
	-- goes back to the row when the aiming ends; Wanderer's Pad.lua, padIgnored)
	row.padIgnored = (aiming and row.aim) and true or nil
end
function ns.SheetMarkFits()
	for _, row in ipairs(slots) do MarkFit(row) end
	-- (the game says the aiming starts a moment before it counts it: looked at again just after)
	C_Timer.After(0.05, function() for _, row in ipairs(slots) do MarkFit(row) end end)
end

-- The line under a piece: its item level beside the square, its enchant beyond (in green), its wear last (in red); the
-- right column reads from its square too, so its words go the other way. Too long with a wear to say: the enchant leaves,
-- then the level (both in the piece's tooltip), the wear always whole.
local function FitLine(row)
	local parts = row.parts
	if not parts then return end
	local function Write(level, enchant)
		local list = {}
		if level then list[#list + 1] = parts.level end
		if enchant then list[#list + 1] = parts.enchant end
		list[#list + 1] = parts.wear
		if row.side == "right" then
			for index = 1, math.floor(#list / 2) do list[index], list[#list + 1 - index] = list[#list + 1 - index], list[index] end
		end
		row.line:SetText(table.concat(list, U.SEPARATOR))
		return not parts.wear or (U.Measure(row.line, "GetStringWidth", 0) or 0) <= row.textWidth
	end
	if not (Write(true, true) or Write(true, false)) then Write(false, false) end
end

-- A piece drawn at its place: its square, its name, the line under it (unit: whose piece; wear: its wear words, yours
-- only). False for an empty place: only its outline, quiet; its name under the mouse.
local function DrawPiece(row, link, icon, unit, wear)
	local slot = row.slot
	row.link = link
	row.icon.texture:SetVertexColor(1, 1, 1)
	if row.icon.texture.SetDesaturated then row.icon.texture:SetDesaturated(false) end
	if not (link or icon) then
		row.parts = nil
		row.icon:Set(EmptyIcon(slot), nil)
		row.icon:SetAlpha(EMPTY_ALPHA)
		row.name:SetText("")
		row.line:SetText("")
		row.band:Hide()
		return false
	end
	row.icon:SetAlpha(1)
	local quality = Clean(Safe(API("GetInventoryItemQuality"), unit, slot)) or (link and select(3, U.ItemInfo(link)))
	row.icon:Set(icon or (link and U.ItemIcon(U.ItemID(link))), quality)
	row.name:SetText(U.LinkName(link) or (link and U.ItemInfo(link)) or SlotName(slot))
	row.name:SetTextColor(U.QualityColor(quality or 1))
	local level, enchant = link and U.ItemLevel(link), EnchantWords(slot, link, unit)
	row.parts = { level = level and level > 0 and L.ITEM_LEVEL_LINE:format(level) or nil,
		enchant = enchant and Skin.Colorize(enchant, "good") or nil, wear = wear and Skin.Colorize(wear, "bad") or nil }
	FitLine(row)
	FitBand(row)
	return true
end

-- Another player's piece (the inspection sheet, InspectSheet.lua): read only, its link as the game gave it.
function ns.SheetFillPiece(row, link, unit) DrawPiece(row, link, nil, unit) end

-- A piece's place drawn. changed (a drawing while the window was already shown): words that changed come up slowly.
local function FillSlot(row, changed)
	local slot = row.slot
	local link = Clean(Safe(GetInventoryItemLink, "player", slot))
	local icon = Clean(Safe(GetInventoryItemTexture, "player", slot))
	local before = row.link
	local wear = (link or icon) and WearWords(slot) or nil
	if not DrawPiece(row, link, icon, "player", wear) then return end
	if changed and link ~= before then
		BreatheIn(row.name, 0.3)
		BreatheIn(row.line, 0.3, 0.05)
	end
	-- (as the game's own square: red when broken or of no use now, grey while it moves)
	if wear == L.SLOT_BROKEN or Clean(Safe(API("GetInventoryItemEquippedUnusable"), "player", slot)) then
		row.icon.texture:SetVertexColor(Skin.BarRGB("bad"))
	end
	if Clean(Safe(API("IsInventoryItemLocked"), slot)) and row.icon.texture.SetDesaturated then row.icon.texture:SetDesaturated(true) end
	MarkFit(row)
end

-- A piece taken (a click or a drag), or what the mouse holds put there: the game's own way. In a fight only what
-- the game allows then (your weapons).
local function Take(slot)
	-- (an item aimed: the piece is never taken, the aim belongs to the game's own button)
	if Aiming() then return end
	if Fighting() and not FIGHT_SLOTS[slot] then return Say(L.NOT_IN_FIGHT) end
	Safe(PickupInventoryItem, slot)
end
ns.SheetTake = Take -- (tests)

-- What fits a place among your bags: the game's own list when it has one, else the pieces of that kind. Best first.
local function Fitting(slot)
	local fits
	if API("GetInventoryItemsForSlot") then
		local found = {}
		if pcall(API("GetInventoryItemsForSlot"), slot, found) then
			fits = {}
			for _, id in pairs(found) do
				id = Clean(id)
				if id then fits[id] = true end
			end
		end
	end
	local list = {}
	U.EachBagItem(function(bag, place, info)
		local link, id = Clean(info.hyperlink), Clean(info.itemID)
		local ok = false
		if fits then
			ok = fits[id] == true
		else
			local kind = U.ItemEquipKind(id or link)
			for _, where in ipairs(kind and (U.EQUIP_SLOTS[kind] or MORE_KINDS[kind]) or {}) do
				if where == slot then ok = true end
			end
		end
		if ok then
			list[#list + 1] = { bag = bag, place = place, link = link, id = id, icon = Clean(info.iconFileID) or U.ItemIcon(id),
				quality = Clean(info.quality), level = link and U.ItemLevel(link) or 0, name = U.LinkName(link) or U.ItemName(id) or "" }
		end
	end)
	table.sort(list, function(a, b)
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
		return a.name < b.name
	end)
	return list
end
ns.SheetFitting = Fitting -- (tests)

-- A piece of your bags put on there (the game asks itself before binding it).
local function PutOn(slot, piece)
	if Fighting() and not FIGHT_SLOTS[slot] then return Say(L.NOT_IN_FIGHT) end
	if ns.CursorBusy() then return end
	Safe(C_Container and C_Container.PickupContainerItem, piece.bag, piece.place)
	if Clean(Safe(CursorHasItem)) then Safe(EquipCursorItem, slot) end
end
ns.SheetPutOn = PutOn -- (tests)

-- The piece of a place put away in your bags (the first with room), as the game's flyout does.
local function ToBags(slot)
	if Fighting() and not FIGHT_SLOTS[slot] then return Say(L.NOT_IN_FIGHT) end
	if ns.CursorBusy() then return end
	ns.TakeOff(slot, { fight = true, say = Say })
end
ns.SheetToBags = ToBags -- (tests)

-- What fits a place: a card beside it, your bag's pieces as squares (the game's tooltip on each, a click puts it
-- on), and the piece worn put away. Again on the same place: closed. byAlt: opened by Alt under the mouse (it goes
-- once Alt is let go, unless the mouse is on it).
local function FitSquare(card, index)
	local square = card.grid.squares[index]
	if square then return square end
	square = CreateFrame("Button", nil, card.grid)
	square:SetSize(FIT_SQUARE, FIT_SQUARE)
	square.icon = Skin.Icon(square, FIT_SQUARE)
	square.icon:SetAllPoints()
	-- (its item level at its foot, on a little dark: to compare at a glance with the piece worn)
	square.shade = square:CreateTexture(nil, "OVERLAY")
	square.shade:SetPoint("BOTTOMLEFT", square, "BOTTOMLEFT", 1, 1)
	square.shade:SetPoint("BOTTOMRIGHT", square, "BOTTOMRIGHT", -1, 1)
	square.shade:SetHeight(12)
	square.shade:SetColorTexture(1, 1, 1, 1)
	square.shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0.75), CreateColor(0, 0, 0, 0))
	square.level = Skin.Text(square, "GameTooltipTextSmall", "text")
	square.level:SetPoint("BOTTOM", square, "BOTTOM", 0, 2)
	square.level:SetJustifyH("CENTER")
	square:RegisterForClicks("LeftButtonUp")
	square:SetScript("OnEnter", function(self)
		if not self.piece then return end
		Skin.ShowGameTip(self, function(tip)
			local piece = self.piece
			if Safe(tip.SetBagItem, tip, piece.bag, piece.place) then return true end
			if piece.link then
				tip:SetHyperlink(piece.link)
				return true
			end
			return false
		end, "ANCHOR_RIGHT")
	end)
	square:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	square:SetScript("OnClick", function(self)
		if not self.piece then return end
		-- (Shift links it, Ctrl tries it on: never put on then)
		if U.ItemClick(self.piece.link) then return end
		Skin.Play("click")
		local slot = card.slot
		card:Hide()
		PutOn(slot, self.piece)
	end)
	card.grid.squares[index] = square
	return square
end

-- again: drawn again where it is (your bags changed), never closed.
function ns.ShowFitting(row, byAlt, again)
	if not (row and row.slot) then return end
	if not flyout then
		flyout = Skin.Card("WandererOutfitsFitting", true)
		flyout.grid = CreateFrame("Frame", nil, flyout)
		flyout.grid.squares = {}
		flyout.onHide = function(self) self.slot, self.byAlt = nil, nil end
	end
	local card = flyout
	if card:IsShown() and card.slot == row.slot and not again then
		if byAlt then return end
		Skin.Play("click")
		return card:Hide()
	end
	local slot = row.slot
	local pieces = Fitting(slot)
	for index, piece in ipairs(pieces) do
		local square = FitSquare(card, index)
		square.piece = piece
		square.icon:Set(piece.icon, piece.quality)
		local level = piece.level or 0
		square.level:SetText(level > 1 and tostring(level) or "")
		square.shade:SetShown(level > 1)
		square:ClearAllPoints()
		local column, line = (index - 1) % FIT_PER_ROW, math.floor((index - 1) / FIT_PER_ROW)
		square:SetPoint("TOPLEFT", card.grid, "TOPLEFT", column * (FIT_SQUARE + 4), -line * (FIT_SQUARE + 4))
		square:Show()
		-- (opened: the squares come one after the other, a breath each; drawn again: at once)
		if not again then BreatheIn(square, 0.2, (index - 1) * 0.025) end
	end
	for index = #pieces + 1, #card.grid.squares do
		card.grid.squares[index].piece = nil
		card.grid.squares[index]:Hide()
	end
	local lines = math.ceil(#pieces / FIT_PER_ROW)
	local width = FIT_PER_ROW * (FIT_SQUARE + 4) - 4
	card.grid:SetSize(width, math.max(1, lines * (FIT_SQUARE + 4) - 4))
	local rows = {}
	if row.link then rows[1] = { text = L.TO_BAGS, run = function() ToBags(slot) end } end
	local icon = Clean(Safe(GetInventoryItemTexture, "player", slot)) or EmptyIcon(slot)
	-- (as wide as its line of words, beside the title's square: the count is at its end)
	local words = pieces[1] and L.FITTING_COUNT:format(#pieces) or L.FITTING_NONE
	card.now:SetText(words)
	card:Fill({ title = SlotName(slot), icon = icon, quality = row.link and Clean(Safe(API("GetInventoryItemQuality"), "player", slot)) or nil,
		now = words, body = pieces[1] and card.grid or nil, bodyHeight = card.grid:GetHeight(),
		minWidth = math.max(width, math.ceil(U.Measure(card.now, "GetStringWidth", 0) or 0) + 46), rows = rows[1] and rows or nil })
	-- (its title in gold: the place, not an item)
	local gold = Skin.COLORS.gold
	card.name:SetTextColor(gold[1], gold[2], gold[3])
	card.slot = slot
	if not again then card.byAlt = byAlt and true or nil end
	card:Present(row)
	card.valid = function() return window ~= nil and window:IsShown() end
end
ns.Fitting = function() return flyout end -- (tests)

local function SlotEnter(self)
	hovered = self
	local anchor = self.side == "right" and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
	local shown = self.link and Skin.ShowGameTip(self, function(tip)
		return Clean(Safe(tip.SetInventoryItem, tip, "player", self.slot)) and true or false
	end, anchor)
	if not shown then Skin.ShowTip(self, { { SlotName(self.slot), 1, 1, 1 } }, anchor) end
	if IsAltKeyDown and IsAltKeyDown() then ns.ShowFitting(self, true) end
end

local function SlotLeave(self)
	if hovered == self then hovered = nil end
	Skin.HideTip(self)
	if API("ResetCursor") then API("ResetCursor")() end
end

local function SlotClick(self, mouse)
	if mouse == "RightButton" then
		-- (Shift and the right button: the game's socketing, when it has some)
		if self.link and IsModifiedClick and Clean(Safe(IsModifiedClick, "SOCKETITEM")) and API("SocketInventoryItem") then
			return Safe(API("SocketInventoryItem"), self.slot)
		end
		-- (the card plays its own sound as it opens)
		return ns.ShowFitting(self, false)
	end
	if self.link and U.ItemClick(self.link) then return end
	-- (an item aimed: putting it on a piece is the game's own action, through the secure button over the place;
	-- never taken from here then, or the game blocks Wanderer. In a fight, where that button cannot be set: said)
	if Aiming() then
		if InCombatLockdown() then Say(L.AIM_IN_FIGHT) end
		return
	end
	Take(self.slot)
end

-- A row of a piece's size: its words take what the square leaves of it.
function ns.SizeSlot(row, width, height)
	row:SetSize(width, height)
	row.textWidth = width - SQUARE - 12
	row.name:SetWidth(row.textWidth)
	row.line:SetWidth(row.textWidth)
end

-- Another player's piece: its tooltip compared with yours (what the mouse does on it said under), Shift+click links it;
-- nothing taken, worn nor dropped.
local function ReadOnlyEnter(self)
	local anchor = self.side == "right" and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
	local muted = Skin.COLORS.muted
	if not Skin.ShowGameTip(self, self.link, anchor, { { L.INSPECT_GEAR_HINT, muted[1], muted[2], muted[3] } }) then
		Skin.ShowTip(self, { { SlotName(self.slot), 1, 1, 1 } }, anchor)
	end
end

-- A row of a piece: its square, its name, a line under it, on a dark band fading toward your character; on the
-- right column the square is on the right and everything mirrored. readOnly: another player's (not one of yours).
local function MakeSlot(parent, slot, side, width, readOnly)
	local row = CreateFrame("Button", nil, parent)
	row.slot, row.side = slot, side
	row.icon = Skin.Icon(row, SQUARE)
	row.name = Skin.Text(row, "GameTooltipText", "text")
	row.line = Skin.Text(row, "GameTooltipTextSmall", "soft")
	for _, text in ipairs({ row.name, row.line }) do
		text:SetWordWrap(false)
	end
	ns.SizeSlot(row, width, SLOT_ROW)
	row.band = row:CreateTexture(nil, "BACKGROUND")
	row.band:SetHeight(SQUARE + 4)
	Skin.FadingRule(row.band, BAND, side == "right", BLACK)
	row.band:Hide()
	if side == "right" then
		row.icon:SetPoint("RIGHT", row, "RIGHT", 0, 0)
		row.band:SetPoint("RIGHT", row.icon, "CENTER", 0, 0)
		row.name:SetPoint("BOTTOMRIGHT", row.icon, "LEFT", -10, 1)
		row.line:SetPoint("TOPRIGHT", row.icon, "LEFT", -10, -3)
		row.name:SetJustifyH("RIGHT")
		row.line:SetJustifyH("RIGHT")
	else
		row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
		row.band:SetPoint("LEFT", row.icon, "CENTER", 0, 0)
		row.name:SetPoint("BOTTOMLEFT", row.icon, "RIGHT", 10, 1)
		row.line:SetPoint("TOPLEFT", row.icon, "RIGHT", 10, -3)
		row.name:SetJustifyH("LEFT")
		row.line:SetJustifyH("LEFT")
	end
	-- (under the mouse: the square lights a little, the band deepens; no box drawn over your character)
	row.hover = row.icon:CreateTexture(nil, "OVERLAY")
	if Skin.GameWindows() then
		-- (the game look: the light of the game's own item squares)
		row.hover:SetAllPoints(row.icon)
		row.hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
		row.hover:SetBlendMode("ADD")
	else
		row.hover:SetPoint("TOPLEFT", row.icon, "TOPLEFT", 1, -1)
		row.hover:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", -1, 1)
		row.hover:SetColorTexture(1, 1, 1, 0.12)
	end
	row.hover:Hide()
	local enter, leave = readOnly and ReadOnlyEnter or SlotEnter, readOnly and Skin.HideTip or SlotLeave
	row:SetScript("OnEnter", function(self)
		self.hover:Show()
		Skin.FadingRule(self.band, BAND + 0.2, self.side == "right", BLACK)
		enter(self)
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:Hide()
		Skin.FadingRule(self.band, BAND, self.side == "right", BLACK)
		leave(self)
	end)
	if readOnly then
		row:SetScript("OnClick", function(self) if self.link then U.ItemClick(self.link) end end)
		return row
	end
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:RegisterForDrag("LeftButton")
	row:SetScript("OnClick", SlotClick)
	row:SetScript("OnDragStart", function(self) Take(self.slot) end)
	row:SetScript("OnReceiveDrag", function(self) Take(self.slot) end)
	-- (a controller: its top button is the right click, what fits there)
	row.padRight, row.padRightWord = true, L.PAD_FITTING
	return row
end
ns.SheetSlots = function() return slots end -- (tests)

-- Your character ------------------------------------------------------------------------------------------------

-- (an item held by the mouse, dropped on your character: put on, as the game's sheet does)
local function Drop()
	if not Clean(Safe(CursorHasItem)) then return false end
	Safe(API("AutoEquipCursorItem"))
	return true
end

local function MakeModel(parent)
	return Skin.Model3D(parent, { onDrop = Drop, facing = FACING, zoomLeast = ZOOM_LEAST, zoomMost = ZOOM_MOST, zoomStep = ZOOM_STEP,
		tip = L.MODEL_TIP, tipPad = L.MODEL_TIP_PAD })
end

-- Characteristics -----------------------------------------------------------------------------------------------

-- The frame the game's own characteristics are written on, out of sight: each one read from it, as the game does
-- for its sheet.
local function Probe()
	if probe then return probe end
	probe = CreateFrame("Frame", nil, window)
	probe:SetSize(1, 1)
	probe:SetAlpha(0)
	probe:EnableMouse(false)
	probe:SetPoint("TOPLEFT", window, "TOPLEFT", 0, 0)
	probe.Label = probe:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	probe.Value = probe:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	probe.Background = probe:CreateTexture(nil, "BACKGROUND")
	probe.Icon = probe:CreateTexture(nil, "ARTWORK")
	return probe
end

-- One characteristic as the game writes it: its words, its value, what its tooltip needs (nil: the game hides it).
local function ReadStat(info, unit, hideAt, id)
	local frame = Probe()
	for _, key in ipairs(FIELDS) do frame[key] = nil end
	frame.Label:SetText("")
	frame.Value:SetText("")
	frame:Show()
	local ok, value = pcall(info.updateFunc, frame, unit, id)
	if not ok or not frame:IsShown() then return nil end
	if value == nil then value = frame.numericValue end
	if hideAt ~= nil and not U.IsSecret(value) and value == hideAt then return nil end
	local label = Clean(frame.Label:GetText())
	label = type(label) == "string" and label:gsub("%s*[:：]%s*$", "") or ""
	local entry = { name = label, value = frame.Value:GetText() or "", fields = {} }
	for _, key in ipairs(FIELDS) do entry.fields[key] = frame[key] end
	return entry
end

-- Whether a characteristic suits you, as the game decides (your specialization's main one, your role, its own test).
local function Suits(stat, spec, role)
	if stat.primary and spec then
		local primary = select(6, Safe(API("C_SpecializationInfo").GetSpecializationInfo, spec, false, false, nil, Clean(Safe(UnitSex, "player"))))
		if Clean(primary) and stat.primary ~= Clean(primary) then return false end
	end
	if stat.roles then
		local found = false
		for _, wanted in pairs(stat.roles) do if wanted == role then found = true end end
		if not found then return false end
	end
	if stat.showFunc then
		local ok, show = pcall(stat.showFunc)
		if ok and not show then return false end
	end
	return true
end

-- The game's groups of characteristics: your attributes first, then the others in its order, your pet's after
-- when you have one, then the resistances. Each a heading and its lines.
function ns.ReadStats()
	local list = {}
	local categories, infos = rawget(_G, "PAPERDOLL_STATCATEGORIES"), rawget(_G, "PAPERDOLL_STATINFO")
	if type(categories) == "table" and type(infos) == "table" then
		local spec, role
		if API("C_SpecializationInfo") and API("C_SpecializationInfo").GetSpecialization then
			spec = Clean(Safe(API("C_SpecializationInfo").GetSpecialization))
			if spec and API("GetSpecializationRoleEnum") then role = Clean(Safe(API("GetSpecializationRoleEnum"), spec)) end
		end
		local order = {}
		for _, category in ipairs(categories) do
			local primary = false
			for _, stat in ipairs(category.stats or {}) do if stat.stat == "STRENGTH" or stat.stat == "INTELLECT" then primary = true end end
			if primary and (category.unit or "player") == "player" then table.insert(order, 1, category) else order[#order + 1] = category end
		end
		local pet = Clean(Safe(UnitExists, "pet")) and (not API("HasPetUI") or Clean(Safe(API("HasPetUI")))) and true or false
		for _, category in ipairs(order) do
			local unit = category.unit or "player"
			if unit == "player" or (unit == "pet" and pet) then
				local lines = {}
				for _, stat in ipairs(category.stats or {}) do
					local info = infos[stat.stat]
					if info and info.updateFunc and Suits(stat, spec, role) then
						local entry = ReadStat(info, unit, stat.hideAt, stat.id)
						if entry then lines[#lines + 1] = entry end
					end
				end
				if lines[1] then
					local heading = category.categoryName or ""
					if unit == "pet" then heading = L.PET_STATS:format(heading) end
					list[#list + 1] = { header = heading }
					for _, entry in ipairs(lines) do list[#list + 1] = entry end
				end
			end
		end
		-- (the resistances, as the game's sheet adds them after its groups)
		local lines = {}
		for _, key in ipairs(RESISTANCES) do
			local info = infos[key]
			local entry = info and info.updateFunc and ReadStat(info, "player")
			if entry then lines[#lines + 1] = entry end
		end
		if lines[1] then
			list[#list + 1] = { header = rawget(_G, "STAT_CATEGORY_RESISTANCE") or L.RESISTANCES }
			for _, entry in ipairs(lines) do list[#list + 1] = entry end
		end
		return list
	end
	-- (a game without its sheet's lists: your attributes and your armor, from the game's own numbers)
	list[1] = { header = rawget(_G, "STAT_CATEGORY_ATTRIBUTES") or L.TAB_STATS }
	for index = 1, 5 do
		local _, effective = Safe(UnitStat, "player", index)
		local name = rawget(_G, "SPELL_STAT" .. index .. "_NAME")
		if name and Clean(effective) then list[#list + 1] = { name = name, value = tostring(Clean(effective)), fields = {} } end
	end
	local _, armor = Safe(UnitArmor, "player")
	if Clean(armor) then list[#list + 1] = { name = rawget(_G, "ARMOR") or "", value = tostring(Clean(armor)), fields = {} } end
	return list
end

-- A characteristic's tooltip: the game's own (its words and its numbers), shown from the row under the mouse.
local function StatTip(row)
	local entry = row.entry
	if not (entry and entry.fields) then return end
	for _, key in ipairs(FIELDS) do row[key] = entry.fields[key] end
	if type(row.onEnterFunc) == "function" and pcall(row.onEnterFunc, row) then return end
	local tip = rawget(_G, "PaperDollStatTooltip")
	if type(tip) == "function" and row.tooltip and pcall(tip, row) then return end
	if row.tooltip then Skin.ShowTip(row, { { row.tooltip, 1, 1, 1 }, row.tooltip2, row.tooltip3 }, "ANCHOR_RIGHT") end
end

-- Pages beside ---------------------------------------------------------------------------------------------------

-- The game look: a characteristic's row as the game's sheet draws it (its group's title on the game's bar, in
-- white as written; every other line of a group on the game's line ground). even: the line's place in its group.
local function GameStatRow(row, entry, even)
	if not row.gameBack then
		row.gameBack = row:CreateTexture(nil, "BACKGROUND", nil, -1)
		row.gameBack:SetAllPoints()
		if type(row.header) == "table" and row.header.SetFontObject then row.header:SetFontObject(Skin.FontFor("GameFontHighlight")) end
	end
	row.gameBack:Hide()
	if not entry then return end
	if entry.header then
		if Skin.GameAtlas(row.gameBack, "UI-Character-Info-Title") then row.gameBack:Show() end
		row.header:SetText(entry.header)
		row.header:SetTextColor(Skin.RGB("text"))
		row.header:ClearAllPoints()
		row.header:SetPoint("CENTER", row, "CENTER", 0, 0)
	elseif even and Skin.GameAtlas(row.gameBack, "UI-Character-Info-Line-Bounce") then
		row.gameBack:Show()
	end
end

local function DrawStats()
	local page = pages.stats
	if not (page and page:IsShown()) then return end
	-- (in a fight the numbers wait for its end: the game's own are hidden values then)
	if not Fighting() or not stats then stats = ns.ReadStats() end
	local list = page.list
	local offset = list:Clamp(#stats)
	local game = Skin.GameWindows()
	-- (the game look: each line's place in its group, for the game's ground on every other one)
	local even = {}
	if game then
		local count = 0
		for index, entry in ipairs(stats) do
			if entry.header then count = 0 else count = count + 1 end
			even[index] = count % 2 == 0
		end
	end
	for index, row in ipairs(list.rows) do
		local entry = stats[offset + index]
		row:Fill(entry, false, entry and { value = entry.value } or nil)
		if entry and not entry.header then
			local c, v = Skin.COLORS.label, Skin.COLORS.text
			row.name:SetTextColor(c[1], c[2], c[3])
			row.cells.value:SetTextColor(v[1], v[2], v[3])
		end
		if game then GameStatRow(row, entry, even[offset + index]) end
	end
	page.note:SetShown(Fighting())
end

-- Your titles: none first, then those you know (the game's own list and order), yours in gold.
function ns.Titles()
	local list = { { id = -1, name = rawget(_G, "PLAYER_TITLE_NONE") or L.NO_TITLE } }
	local known = {}
	for index = 1, Clean(Safe(API("GetNumTitles"))) or 0 do
		if Clean(Safe(API("IsTitleKnown"), index)) then
			local name = Clean(Safe(API("GetTitleName"), index))
			if type(name) == "string" and strtrim(name) ~= "" then known[#known + 1] = { id = index, name = strtrim(name) } end
		end
	end
	table.sort(known, function(a, b) return a.name < b.name end)
	for _, entry in ipairs(known) do list[#list + 1] = entry end
	return list
end

local function DrawTitles()
	local page = pages.titles
	if not (page and page:IsShown()) then return end
	local titles = ns.Titles()
	local current = Clean(Safe(API("GetCurrentTitle"))) or -1
	local list = page.list
	local offset = list:Clamp(#titles)
	for index, row in ipairs(list.rows) do
		local entry = titles[offset + index]
		local chosen = entry ~= nil and (entry.id == current or (entry.id == -1 and current <= 0))
		if entry then entry.color = chosen and Skin.COLORS.gold or Skin.COLORS.text end
		row:Fill(entry, chosen)
	end
	list.empty:SetShown(#titles == 1)
end

local function DrawOutfits()
	local page = pages.outfits
	if not (page and page:IsShown()) then return end
	local sets = ns.Sets()
	local list = page.list
	local offset = list:Clamp(#sets)
	for index, row in ipairs(list.rows) do
		local set = sets[offset + index]
		if set then
			-- (its tooltip: its name, when it goes on by itself, what a click does; never a hole in the list)
			local tip = { set.name }
			local whenWords = ns.WhenWords(set.name)
			if whenWords then tip[#tip + 1] = whenWords end
			tip[#tip + 1] = U.UsingPad() and L.ROW_TIP_PAD or L.ROW_TIP
			row:Fill({ id = set.id, name = set.name, icon = set.icon, equipped = set.equipped, color = set.equipped and Skin.COLORS.gold or nil, tip = tip },
				set.equipped, {}, set.equipped and L.CHIP_WORN or nil, "gold", not set.equipped and L.ACT_WEAR or nil, function() ns.WearSet(set.id) end)
		else
			row:Fill(nil)
		end
	end
	list.empty:SetShown(#sets == 0)
	-- (an outfit's card open: drawn again with it)
	local card = ns.OutfitCard and ns.OutfitCard()
	if card and card:IsShown() and card.mode ~= "rename" then ns.FillCard() end
end

local function DrawSide()
	DrawStats()
	DrawOutfits()
	DrawTitles()
	if window then ns.ProfileDraw(window) end
end

-- The page chosen (kept for this character).
local function ShowPage(key)
	if not pages[key] then key = "stats" end
	DB().sheetPage = key
	for name, page in pairs(pages) do page:SetShown(name == key) end
	if window and window.tabs then
		window.tabs:Select(key)
		window.moreTabs:Select(key)
	end
	DrawSide()
end
ns.SheetPage = ShowPage -- (tests)

-- An outfit's card beside its row on the outfits page (just made, its pieces to choose).
local function ShowOutfitHere(name)
	if not (window and window:IsShown()) then return ns.ShowOutfit(name) end
	ShowPage("outfits")
	local list = pages.outfits.list
	for index, set in ipairs(ns.Sets()) do
		if set.name == name then
			if list.offset > index - 1 or list.offset + list.count < index then
				list.offset = index - 1
				DrawOutfits()
			end
			for _, row in ipairs(list.rows) do
				if row.entry and row.entry.name == name then return ns.OpenCard(row, row.entry) end
			end
		end
	end
end

-- The heading ----------------------------------------------------------------------------------------------------

local function DrawHeading()
	local name = Clean(Safe(API("UnitPVPName"), "player")) or Clean(Safe(UnitName, "player")) or ""
	window.title:SetText(name)
	local guild = Clean(Safe(GetGuildInfo, "player"))
	window.kicker:SetText(U.Upper(guild or "Wanderer"))
	local level = Clean(Safe(UnitLevel, "player")) or 0
	local effective = Clean(Safe(UnitEffectiveLevel, "player"))
	local levelWords = tostring(level)
	if effective and effective ~= level and rawget(_G, "EFFECTIVE_LEVEL_FORMAT") then levelWords = API("EFFECTIVE_LEVEL_FORMAT"):format(effective, level) end
	local parts = { L.LEVEL_SOME:format(levelWords) }
	local race = Clean(Safe(UnitRace, "player"))
	if race then parts[#parts + 1] = race end
	local className, class = Safe(UnitClass, "player")
	className, class = Clean(className), Clean(class)
	if className then
		parts[#parts + 1] = U.ClassName(className, class)
	end
	window.who:SetText(table.concat(parts, U.SEPARATOR))
	-- Your item level, as the game shows it (from level 10, as the game does).
	local _, equipped = Safe(GetAverageItemLevel)
	equipped = Clean(equipped)
	local least = C_PaperDollInfo and C_PaperDollInfo.GetMinItemLevel and Clean(Safe(C_PaperDollInfo.GetMinItemLevel)) or 0
	local shown = equipped and level >= (rawget(_G, "MIN_PLAYER_LEVEL_FOR_ITEM_LEVEL_DISPLAY") or 10)
	window.itemLevel:SetShown(shown and true or false)
	if shown then window.itemLevel.number:SetText(tostring(math.floor(math.max(least, equipped)))) end
	ns.SheetFacts(window, ns.ProfileFacts("player"))
end

-- still: drawn as the window opens (it comes in a breath already: nothing more moves).
local function Draw(still)
	if not (window and window:IsShown()) then return end
	DrawHeading()
	for _, row in ipairs(slots) do FillSlot(row, still ~= true) end
	DrawSide()
end
ns.DrawSheet = Draw

-- The game's sheet ------------------------------------------------------------------------------------------------

-- Wanderer's sheet or the game's, as wanted now: called whenever the game's opens, closes or changes its page.
local function Sync()
	if not hooked then return end
	Log("sync")
	if placeGame then placeGame() end
	if not DollShown() and closedInFight then closedInFight, closedAt = false, GetTime() end
	if DollShown() and lone then lone, loneAt = false, GetTime() ns.SheetLoneKeys() end
	-- (the game's opened on another page: ours is no longer alone, and goes)
	if lone and Game() and Game():IsShown() then lone = false ns.SheetLoneKeys() end
	if lone and not (On() and not GameChosen()) then lone = false ns.SheetLoneKeys() end
	if Away() and closedInFight then
		if window and window:IsShown() then window.quiet = true window:Hide() end
	elseif Away() then
		if not window then ns.CreateSheet() end
		if window:IsShown() then
			Draw()
		else
			-- (the game's sheet plays its own sound as it opens)
			window.quiet = true
			window:Show()
			window.quiet = nil
		end
	elseif window and window:IsShown() and not lone then
		window.quiet = true
		window:Hide()
	end
	if reopen then reopen:SetShown(On() and GameChosen() and DollShown()) end
	Log("synced")
end
ns.SheetSync = Sync

-- The key of the sheet (or its micro button), after the game answered: see closedInFight and lone.
local function Toggled(tab)
	if tab ~= nil and tab ~= "PaperDollFrame" then return end
	local now = GetTime()
	if closedAt == now and not DollShown() and On() and not GameChosen() then
		closedAt = nil
		if not window then ns.CreateSheet() end
		lone = true
		window:Show()
		ns.SheetLoneKeys()
	elseif loneAt == now and DollShown() and InCombatLockdown() and window and window:IsShown() then
		loneAt = nil
		window.quiet = true
		window:Hide()
		window.quiet = nil
		closedInFight = true
	end
end

function ns.SheetLone() return lone end -- (tests)

-- Ours alone out of a fight: the key of the sheet closes it (the game's, shut, would open out of sight). A button of ours bound
-- in place of the game's action, out of a fight only, taken away as a fight starts or when ours is no longer alone. Escape
-- closes it too while it is alone (the game's, shut, cannot take ours with it).
local loneHolder, loneBound = nil, {}
-- (Escape's list: a table, changed in a fight too, a frame later: never while the game goes through it)
local function Special()
	if not (UISpecialFrames and window) then return end
	local alone = lone and window:IsShown()
	local name, at = window:GetName(), nil
	for index, entry in ipairs(UISpecialFrames) do if entry == name then at = index end end
	if alone and not at then table.insert(UISpecialFrames, name) elseif not alone and at then table.remove(UISpecialFrames, at) end
end
function ns.SheetLoneKeys(fightStarts)
	C_Timer.After(0, Special)
	-- (made at once, in a fight too: it waits for the fight's end to bind the key)
	if not loneHolder then
		loneHolder = CreateFrame("Frame", "WandererOutfitsLoneKeys", UIParent)
		local button = CreateFrame("Button", "WandererOutfitsLoneKey", UIParent)
		button:SetScript("OnClick", function() if window and window:IsShown() then window:Hide() end end)
		for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS" }) do pcall(loneHolder.RegisterEvent, loneHolder, event) end
		loneHolder:SetScript("OnEvent", function(_, event) ns.SheetLoneKeys(event == "PLAYER_REGEN_DISABLED") end)
	end
	if InCombatLockdown() then return end
	for key in pairs(loneBound) do Safe(SetOverrideBinding, loneHolder, true, key, nil) end
	loneBound = {}
	if not (lone and window and window:IsShown()) or fightStarts then return end
	for _, key in ipairs({ GetBindingKey("TOGGLECHARACTER0") }) do
		if type(key) == "string" and key ~= "" then
			Safe(SetOverrideBindingClick, loneHolder, true, key, "WandererOutfitsLoneKey", "LeftButton")
			loneBound[key] = true
		end
	end
end

-- The link above the game's sheet, back to Wanderer's.
local function Reopen()
	local sheet = Game()
	if reopen or not sheet then return end
	-- (held by a frame of its own, a side window for the controller: the triggers reach it from the game's sheet)
	local holder = CreateFrame("Frame", nil, UIParent)
	holder:SetFrameStrata("HIGH")
	holder:SetPoint("BOTTOMRIGHT", sheet, "TOPRIGHT", 0, 4)
	local button = Skin.SmallButton(holder, Skin.GlyphText("chevron", "label") .. " " .. L.SHEET_LINK, function() ns.SheetUseWanderer() end,
		L.SHEET_LINK_DESC)
	button:SetPoint("BOTTOMRIGHT")
	holder:SetSize(button:GetSize())
	button:HookScript("OnSizeChanged", function(self) holder:SetSize(self:GetSize()) end)
	holder:Hide()
	reopen = holder
	-- (anySize: the button fills its holder and is still a button, never its background)
	Skin.PadWindow(holder, { side = true, anySize = true })
end

local function Hook()
	local sheet, doll = Game(), Doll()
	if hooked or not (sheet and doll) then return end
	hooked = true
	-- Kept off-screen for now, not tucked: the sheet is also the game's own page for reputation, currency and the others, shown
	-- by its tabs and the micro button at any time (Away() only holds while ours is the one in use), and Sync below reads it.
	placeGame = Skin.AsideGameWindow(sheet, Away)
	sheet:HookScript("OnShow", Sync)
	sheet:HookScript("OnHide", Sync)
	doll:HookScript("OnShow", Sync)
	doll:HookScript("OnHide", Sync)
	Reopen()
	Sync()
end
ns.HookSheet = Hook -- (tests)

-- The game's whole sheet, for this character from now on (Wanderer's a link away above it).
function ns.SheetUseGame()
	DB().sheetGame = true
	Sync()
	ns.SideKeysApply()
end

-- Wanderer's sheet again, for this character: shown at once when the game's is open.
-- (the link is shown only over the game's sheet open on your equipment: nothing of the game's to call, never from our code)
function ns.SheetUseWanderer()
	DB().sheetGame = nil
	closedInFight = false -- (asked for now: an earlier cross no longer keeps it away)
	Sync()
	ns.SideKeysApply()
end

-- One of the game's pages (reputation, currency...), from a bookmark of the sheet's edge: the page in the side drawer, again the
-- same page shuts it. The game's own page, when the drawer cannot be (Side.lua says why), is the game's own click on its tab.
function ns.SheetOpenPage(page)
	Log("click " .. tostring(page))
	-- (the page in Wanderer's side pane, beside the sheet; the game's own window only when the pane cannot: Side.lua)
	-- (when it cannot, the bookmark itself was made a click on the game's own tab: Side.lua, SideKeys.lua; no call of ours)
	if ns.SideToggle(page) then return end
	Log("drawer refused")
	Sync()
end

-- The window -----------------------------------------------------------------------------------------------------

local EVENTS = { "PLAYER_EQUIPMENT_CHANGED", "UPDATE_INVENTORY_DURABILITY", "ITEM_LOCK_CHANGED", "KNOWN_TITLES_UPDATE",
	"PLAYER_GUILD_UPDATE", "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED", "MODIFIER_STATE_CHANGED", "PLAYER_REGEN_ENABLED",
	"PLAYER_REGEN_DISABLED", "COMBAT_RATING_UPDATE", "PLAYER_DAMAGE_DONE_MODS", "UNIT_PET", "BAG_UPDATE_DELAYED",
	"PLAYER_AVG_ITEM_LEVEL_UPDATE", "SPELL_POWER_CHANGED", "CURRENT_SPELL_CAST_CHANGED" }
local UNIT_EVENTS = { "UNIT_STATS", "UNIT_AURA", "UNIT_RESISTANCES", "UNIT_ATTACK_SPEED", "UNIT_DAMAGE", "UNIT_RANGEDDAMAGE",
	"UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_MAXHEALTH", "UNIT_MAXPOWER", "UNIT_NAME_UPDATE", "UNIT_MODEL_CHANGED",
	"UNIT_INVENTORY_CHANGED" }

local function Listen(on)
	local events = window.events
	U.Hear(events, EVENTS, on and true or false)
	for _, event in ipairs(UNIT_EVENTS) do
		if on then pcall(events.RegisterUnitEvent, events, event, "player", "pet") else pcall(events.UnregisterEvent, events, event) end
	end
end

local function OnEvent(_, event, unit)
	-- (an item aimed, or no more: only the places marked, nothing drawn again)
	if event == "CURRENT_SPELL_CAST_CHANGED" then return ns.SheetMarkFits() end
	if event == "PLAYER_REGEN_ENABLED" then ns.SheetMarkFits() end
	if event == "MODIFIER_STATE_CHANGED" then
		-- (Alt under a piece: what fits there; let go away from the card: it goes)
		local alt = IsAltKeyDown and IsAltKeyDown()
		if alt and hovered and hovered:IsVisible() then return ns.ShowFitting(hovered, true) end
		if not alt and flyout and flyout:IsShown() and flyout.byAlt and not U.IsMouseOver(flyout) then flyout:Hide() end
		return
	end
	-- (your pet's model or bags are not yours: only your own change dresses your character again)
	if event == "PLAYER_EQUIPMENT_CHANGED" or ((event == "UNIT_MODEL_CHANGED" or event == "UNIT_INVENTORY_CHANGED") and unit == "player") then
		window.model:ShowUnit("player")
	end
	-- A piece put on: the card of what fits goes; your bags changed: it is drawn again where it is.
	if flyout and flyout:IsShown() then
		if event == "PLAYER_EQUIPMENT_CHANGED" then
			flyout:Hide()
		elseif event == "BAG_UPDATE_DELAYED" and flyout.owner then
			ns.ShowFitting(flyout.owner, nil, true)
		end
	end
	drawSoon()
end

-- A page beside (owner: the sheet or the inspection): a table when spec says one, else an empty frame for its owner.
function ns.SheetMakePage(owner, key, spec)
	local page = CreateFrame("Frame", nil, owner)
	page:SetPoint("TOPLEFT", owner.side, "TOPLEFT", 0, 0)
	page:SetPoint("BOTTOMRIGHT", owner.side, "BOTTOMRIGHT", 0, 0)
	if spec then
		page.list = Skin.Table(page, spec)
		page.list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	end
	page:Hide()
	owner.sidePages[key] = page
	return page
end
local function MakePage(key, spec) return ns.SheetMakePage(window, key, spec) end

-- Where every piece goes for a size (Skin.Window calls it as the sheet is made, at each change, as it opens): the pages beside
-- and the columns of pieces take a little more as the window widens, your character the rest; the rows of pieces spread over
-- the height; the pages' lists hold as many lines as fit. Nothing here is a secure frame (the bookmarks and the crosses are
-- laid over, anchored to these: they follow by themselves, in a fight too).
local function PlaceSheet(self, width, height)
	if not self.stage then return end
	local margin = self.margin
	local top = self.top
	local side = Skin.Within(math.floor(SIDE + (width - WIDTH) * 0.15 + 0.5), SIDE_LEAST, SIDE_MOST)
	-- (never narrower than its tabs' words: larger words widen it. The game's tabs, wide of their rounded sides, only as far
	-- as the columns and your character keep their room: the kit draws them closer then)
	local words, least, gameTabs = 0, 0, self.tabs.order[1].gameTab
	for _, tab in ipairs(self.tabs.order) do
		local wide = U.Measure(tab.text, "GetStringWidth", 60)
		words, least = words + wide + (gameTabs and 44 or 8), least + wide + 10
	end
	if gameTabs then
		words = math.min(words, math.max(least, width - margin * 2 - 24 - (2 * (COLUMN_LEAST + STAGE_GAP) + MODEL_LEAST)))
	end
	side = math.max(side, math.min(SIDE_MOST + 120, math.ceil(words)))
	local area = width - margin * 2 - side - 24
	local column = Skin.Within(math.floor((area - MODEL_LEAST) / 2) - STAGE_GAP, COLUMN_LEAST, COLUMN_MOST)
	-- (the rows of pieces and the weapons' row share the height, down to the bottom margin: none closer than they touch)
	local avail = height - (margin + top) - margin - 16
	local pitch = math.floor((avail - 2 * SLOT_ROW) / 7)
	if pitch < SLOT_ROW + SLOT_GAP then pitch = math.floor((avail + SLOT_GAP * 2) / 9) end
	pitch = math.max(46, pitch)
	local rowHeight = Skin.Within(pitch - SLOT_GAP, 42, SLOT_ROW)
	local stage = self.stage
	stage:SetSize(area, 7 * pitch + rowHeight)
	for index, row in ipairs(self.columns.left) do
		ns.SizeSlot(row, column, rowHeight)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -(index - 1) * pitch)
	end
	for index, row in ipairs(self.columns.right) do
		ns.SizeSlot(row, column, rowHeight)
		row:ClearAllPoints()
		row:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, -(index - 1) * pitch)
	end
	-- Your weapons under the pieces, side by side: the first under the left column, the last under the right one.
	local hands = self.columns.hands
	local handWidth = math.min(column, math.floor((area - (#hands - 1) * STAGE_GAP) / #hands))
	for index, row in ipairs(hands) do
		ns.SizeSlot(row, handWidth, rowHeight)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", math.floor((index - 1) * (area - handWidth) / math.max(1, #hands - 1)), -16)
	end
	-- (a piece's words and their band by their new room)
	for _, row in ipairs(self.slotRows or slots) do
		if row.band:IsShown() then
			FitLine(row)
			FitBand(row)
		end
	end
	-- Your character between the columns, and the ground behind them.
	self.model:ClearAllPoints()
	self.model:SetPoint("TOPLEFT", stage, "TOPLEFT", column + STAGE_GAP, 0)
	self.model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -(column + STAGE_GAP), 0)
	local ground = self.ground
	local function Ground(texture, x, wide)
		texture:ClearAllPoints()
		texture:SetPoint("TOPLEFT", self, "TOPLEFT", x, -(margin + self.ruleTop + 1))
		texture:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, 1)
		texture:SetWidth(wide)
	end
	Ground(ground.left, 1, margin + column + STAGE_GAP - 1)
	Ground(ground.right, margin + area - column - STAGE_GAP, column + STAGE_GAP * 2)
	local middle, half = margin + math.floor(area / 2), math.floor((area - column * 2) / 2) + 60
	Ground(ground.glowLeft, middle - half, half)
	Ground(ground.glowRight, middle, half)
	ground.floor:ClearAllPoints()
	ground.floor:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", column - 40, -8)
	ground.floor:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -(column - 40), -8)
	-- The pages beside, their tabs, their lists.
	self.side:SetWidth(side)
	self.down:ClearAllPoints()
	self.down:SetPoint("TOPRIGHT", self.side, "TOPLEFT", -12, 26)
	self.down:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -(margin + side + 12), margin)
	self.said:ClearAllPoints()
	self.said:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -(margin + side + 24), margin + 4)
	if self.factValues then ns.SheetPlaceFacts(self, width) end
	local tabs = self.tabs
	tabs.fit = side
	tabs:Layout()
	-- (each page: its list as tall as the room leaves it, past what stands under it; or its own fitting)
	local room = height - (margin + top + (self.sideDown or 0)) - margin
	for _, page in pairs(self.sidePages or pages) do
		if page.list then page.list:Resize(side, room - (page.under or 0)) end
		if page.Fit then page:Fit(side, room) end
	end
end
ns.PlaceSheet = PlaceSheet

-- A fact of the heading beside the item level (an honor rank, achievement points): its value over its words in capitals.
local function Fact(owner, words)
	local fact = CreateFrame("Frame", nil, owner)
	fact:SetSize(150, Skin.GameWindows() and 24 or 44)
	fact.number = Skin.Text(fact, "GameFontNormalHuge", "gold")
	fact.caps = Skin.Caps(fact, words)
	if Skin.GameWindows() then
		fact.number:SetPoint("RIGHT", fact, "RIGHT", 0, 0)
		fact.caps:SetPoint("RIGHT", fact.number, "LEFT", -6, 0)
	else
		fact.number:SetPoint("TOPRIGHT", fact, "TOPRIGHT", 0, 0)
		fact.caps:SetPoint("TOPRIGHT", fact.number, "BOTTOMRIGHT", 0, -3)
	end
	return fact
end

-- A fact told (nil: hidden), its box as wide as its words; the facts side by side, right to left from the item level.
local function FitFact(fact)
	local number, caps = U.Measure(fact.number, "GetStringWidth", 40), U.Measure(fact.caps, "GetStringWidth", 80)
	fact:SetWidth(math.ceil(Skin.GameWindows() and (number + caps + 6) or math.max(number, caps)))
end
-- (only those the heading has room for beside its line of words: the last ones leave first)
local function PlaceFacts(owner, width)
	local previous = owner.itemLevel
	FitFact(previous)
	local game = Skin.GameWindows()
	-- (no item level told: the facts take its place)
	local level = previous:IsShown()
	local used = owner.margin * 2 + U.Measure(owner.who, "GetStringWidth", 200) + 24 + (level and previous:GetWidth() + 24 or 0)
		+ (game and (owner.game:GetWidth() + 16 + FACTS_BUTTONS) or 0)
	for index, fact in ipairs(owner.facts) do
		local value = owner.factValues and owner.factValues[index]
		if value ~= nil then
			fact.number:SetText(value)
			FitFact(fact)
			used = used + fact:GetWidth() + (index > 1 and 24 or 0)
		end
		local shown = value ~= nil and used <= width
		fact:SetShown(shown)
		if shown then
			fact:ClearAllPoints()
			if previous == owner.itemLevel and not level then fact:SetPoint("RIGHT", previous, "RIGHT", 0, 0)
			else fact:SetPoint("RIGHT", previous, "LEFT", -24, 0) end
			previous = fact
		end
	end
end
ns.SheetPlaceFacts = PlaceFacts
function ns.SheetFacts(owner, values)
	owner.factValues = values
	PlaceFacts(owner, owner:GetWidth() or 0)
end

-- Larger words: the heading's lines take more of its height, so all under it starts lower and the window grows as much
-- (the game look: they are in the game's bar).
function ns.SheetMore()
	return Skin.GameWindows() and 0 or math.ceil(50 * (math.max(1, Skin.TextScale()) - 1))
end

-- The pieces the sheet and the inspection (InspectSheet.lua) share, on a window Skin.Window has made with its heading:
-- the heading's line, the item level and its facts, the button of the game's window, the stage (two columns of pieces,
-- the character, the weapons), the side for the pages under their rule, the words said at the foot. window.sideDown: the
-- side that much lower (a choice over the tabs). spec: { readOnly (another player's pieces), onGame, gameDesc,
-- levelTip(owner), modelTip, modelTipPad }.
function ns.SheetBuildStage(owner, spec)
	owner.slotRows = owner.slotRows or {}
	-- (the game look: the heading in the game's bar, so all under it comes up, and the window as much shorter)
	local game = Skin.GameWindows()
	-- (window.topMore: the stage that much lower, a line of its own above it)
	local more = ns.SheetMore()
	local top, ruleTop = (game and GAME_TOP or TOP) + (owner.topMore or 0) + more, (game and GAME_RULE or 66) + more
	owner.top, owner.ruleTop = top, ruleTop
	local margin, title = owner.margin, owner.title
	owner.who = Skin.Text(owner, "GameTooltipText", "soft")
	-- (the game look: the title's place, level with the cog and the help)
	if game then owner.who:SetPoint("LEFT", owner, "TOPLEFT", margin, -14)
	else owner.who:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5) end
	-- Your item level, at the heading's right: the game's own words under the mouse.
	local level = CreateFrame("Frame", nil, owner)
	level:SetSize(150, 44)
	level:SetPoint("TOPRIGHT", owner, "TOPRIGHT", -margin, -(margin + 16))
	level.number = Skin.Text(level, "GameFontNormalHuge", "gold")
	level.number:SetPoint("TOPRIGHT", level, "TOPRIGHT", 0, 0)
	level.caps = Skin.Caps(level, L.ITEM_LEVEL)
	level.caps:SetPoint("TOPRIGHT", level.number, "BOTTOMRIGHT", 0, -3)
	level:EnableMouse(true)
	level.padTip = true
	-- (in the heading: reachable to read it, never where the controller starts)
	level.padHeading = true
	level:SetScript("OnEnter", function(self)
		if not (spec.levelTip and spec.levelTip(self)) then Skin.ShowTip(self, L.ITEM_LEVEL, "ANCHOR_BOTTOMLEFT") end
	end)
	level:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	owner.itemLevel = level
	-- The game's own sheet a click away (for this character from now on); the help is the heading's.
	local help = owner.help
	owner.game = Skin.SmallButton(owner, Skin.GlyphText("move", "label") .. " " .. L.GAME_WINDOW, spec.onGame, spec.gameDesc)
	owner.game:SetPoint("RIGHT", help or owner.cog or owner.closeButton, "LEFT", -8, 0)
	-- (the game look: the item level on the heading's line too, left of that button, its words before the number)
	if game then
		level:ClearAllPoints()
		level:SetSize(150, 24)
		level:SetPoint("RIGHT", owner.game, "LEFT", -16, 0)
		level.number:ClearAllPoints()
		level.number:SetPoint("RIGHT", level, "RIGHT", 0, 0)
		level.caps:ClearAllPoints()
		level.caps:SetPoint("RIGHT", level.number, "LEFT", -6, 0)
	end
	owner.facts = { Fact(owner, L.FACT_HONOR), Fact(owner, L.FACT_POINTS) }
	for _, fact in ipairs(owner.facts) do fact:Hide() end
	local rule = Skin.Rule(owner, false, 0.16)
	-- (the game look: the game's own divider, from its options' list)
	if game then Skin.GameAtlas(rule, "Options_HorizontalDivider") end
	rule:SetPoint("TOPLEFT", owner, "TOPLEFT", margin, -(margin + ruleTop))
	rule:SetPoint("TOPRIGHT", owner, "TOPRIGHT", -margin, -(margin + ruleTop))
	-- The pieces and your character.
	-- (their places are PlaceSheet's: the rows of pieces, the ground, the weapons, the pages)
	local stage = CreateFrame("Frame", nil, owner)
	stage:SetPoint("TOPLEFT", owner, "TOPLEFT", margin, -(margin + top))
	owner.stage = stage
	owner.columns = { left = {}, right = {}, hands = {} }
	for _, slot in ipairs(LEFT_SLOTS) do
		table.insert(owner.columns.left, MakeSlot(stage, slot, "left", COLUMN, spec.readOnly))
	end
	for _, slot in ipairs(RIGHT_SLOTS) do
		table.insert(owner.columns.right, MakeSlot(stage, slot, "right", COLUMN, spec.readOnly))
	end
	-- The stage's ground, inside this window only: its two sides darker behind your pieces, fading toward the
	-- middle, a soft floor under your character's feet and a faint warm light behind it. No frame, no box: your
	-- character stands in the window's own dark.
	-- (from the rule under the heading to the window's foot: no edge of their own to be seen; x: from the window's
	-- left)
	local function Ground(sub)
		return owner:CreateTexture(nil, "BACKGROUND", nil, sub)
	end
	-- (the game wipes whatever is drawn under a model: nothing reaches under your character, the two sides fade
	-- out right at its edges, else its frame shows as a lighter box)
	local left = Ground(1)
	Skin.FadingRule(left, SIDES, false, BLACK)
	local right = Ground(1)
	Skin.FadingRule(right, SIDES, true, BLACK)
	local glowLeft = Ground(2)
	Skin.FadingRule(glowLeft, LIGHT, true, Skin.COLORS.kicker)
	local glowRight = Ground(2)
	Skin.FadingRule(glowRight, LIGHT, false, Skin.COLORS.kicker)
	-- (the warm light and the floor stood under your character, where the game wipes them: put away)
	glowLeft:Hide()
	glowRight:Hide()
	local floor = owner:CreateTexture(nil, "BACKGROUND", nil, 3)
	floor:SetHeight(110)
	floor:SetColorTexture(1, 1, 1, 1)
	floor:SetGradient("VERTICAL", CreateColor(0, 0, 0, FLOOR), CreateColor(0, 0, 0, 0))
	floor:Hide()
	owner.ground = { left = left, right = right, glowLeft = glowLeft, glowRight = glowRight, floor = floor }
	owner.model = spec.readOnly and Skin.Model3D(stage, { dress = true, facing = FACING, zoomLeast = ZOOM_LEAST, zoomMost = ZOOM_MOST,
		zoomStep = ZOOM_STEP, tip = spec.modelTip, tipPad = spec.modelTipPad }) or MakeModel(stage)
	-- (another window in front over this one: your character put away meanwhile, never drawn over it)
	Skin.ShareModel(owner.model, owner)
	-- Your weapons under it (and the ammunition, when this game has its place).
	local hands = {}
	for _, slot in ipairs(HAND_SLOTS) do hands[#hands + 1] = slot end
	local ammo = API("GetInventorySlotInfo") and Clean(Safe(API("GetInventorySlotInfo"), "AMMOSLOT"))
	if ammo then hands[#hands + 1] = ammo end
	for _, slot in ipairs(hands) do
		table.insert(owner.columns.hands, MakeSlot(owner, slot, "left", COLUMN, spec.readOnly))
	end
	for _, column in ipairs({ owner.columns.left, owner.columns.right, owner.columns.hands }) do
		for _, row in ipairs(column) do owner.slotRows[#owner.slotRows + 1] = row end
	end
	-- The pages beside, under their tabs, past a thin rule.
	local side = CreateFrame("Frame", nil, owner)
	side:SetPoint("TOPRIGHT", owner, "TOPRIGHT", -margin, -(margin + top + (owner.sideDown or 0)))
	side:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -margin, margin)
	side:SetWidth(SIDE)
	owner.side = side
	owner.down = Skin.Rule(owner, true, 0.14)
	local tabRule = Skin.Rule(owner, false, 0.16)
	if game then Skin.GameAtlas(tabRule, "Options_HorizontalDivider") end
	tabRule:SetPoint("BOTTOMLEFT", side, "TOPLEFT", 0, 8)
	tabRule:SetPoint("BOTTOMRIGHT", side, "TOPRIGHT", 0, 8)
	owner.tabRule = tabRule
	-- What was said (the pages of the game: bookmarks on the sheet's edge, Side.lua).
	owner.said = Skin.Text(owner, "GameTooltipTextSmall", "muted")
	owner.said:SetJustifyH("RIGHT")
end

-- Its pieces, made once: Skin.Window has made the frame, the heading (your name, your guild), the cog and the "?".
local function BuildSheet(frame)
	window = frame
	-- (opened silently by the character key, yet by the player: the controller comes to it, Wanderer's Pad.lua)
	window.padTakes = true
	window.sidePages, window.slotRows = pages, slots
	-- (the pages the inspection shares as tabs, your outfits and titles as a choice over them)
	window.sideDown = MORE_TABS
	ns.SheetBuildStage(window, { onGame = function() ns.SheetUseGame() end, gameDesc = L.SHEET_GAME_DESC, levelTip = function(self)
		local infos = rawget(_G, "PAPERDOLL_STATINFO")
		local entry = infos and infos.ITEMLEVEL and ReadStat(infos.ITEMLEVEL, "player")
		if not (entry and entry.fields.tooltip) then return false end
		Skin.ShowTip(self, { { entry.fields.tooltip, 1, 1, 1 }, entry.fields.tooltip2 }, "ANCHOR_BOTTOMLEFT")
		return true
	end })
	window.tabs = Skin.Tabs(window, ns.ProfileTabs(), ShowPage)
	window.tabs:SetPoint("BOTTOMLEFT", window.tabRule, "TOPLEFT", 0, 0)
	window.moreTabs = Skin.Choices(window, { { "outfits", L.TITLE }, { "titles", L.TAB_TITLES } }, ShowPage, 26)
	window.moreTabs:SetPoint("BOTTOMLEFT", window.tabs, "TOPLEFT", 0, 4)
	-- (their lists: as many lines as the height holds, set by PlaceSheet)
	local statsPage = MakePage("stats", { width = SIDE, rows = 30, most = 60, rowHeight = Skin.ROW.compact, titles = false, icon = false,
		columns = { { key = "value", width = 96, justify = "RIGHT" } }, onClick = function() end, onDraw = DrawStats })
	-- (under the characteristics: the way to your next piece, NextPage.lua)
	statsPage.under = 46
	local nextPiece = Skin.SmallButton(statsPage, L.NEXT_TITLE .. " " .. Skin.GlyphText("chevron", "label"), function() ns.OpenNext() end, L.NEXT_OPEN_DESC)
	nextPiece:SetPoint("BOTTOMRIGHT", statsPage, "BOTTOMRIGHT", 0, 0)
	statsPage.note = Skin.Text(statsPage, "GameTooltipTextSmall", "muted")
	statsPage.note:SetPoint("TOPLEFT", statsPage.list, "BOTTOMLEFT", 6, -4)
	statsPage.note:SetText(L.STATS_AFTER_FIGHT)
	statsPage.note:Hide()
	statsPage.list:EachRow(function(row)
		row:HookScript("OnEnter", StatTip)
		-- (a characteristic is read, never clicked: no sound, nothing done)
		row:RegisterForClicks()
		row.padTip = true
	end)
	local outfitsPage = MakePage("outfits", { width = SIDE, rows = 12, most = 30, rowHeight = Skin.ROW.rich, titles = false, columns = {}, action = 62,
		padRight = true, padRightWord = L.ITS_CARD,
		onClick = function(entry, mouse)
			if mouse == "RightButton" then
				for _, row in ipairs(pages.outfits.list.rows) do
					if row.entry == entry then return ns.OpenCard(row, entry) end
				end
				return
			end
			ns.WearSet(entry.id)
		end,
		onDraw = DrawOutfits })
	outfitsPage.under = 30
	outfitsPage.list.empty:SetText(L.SHEET_NO_OUTFIT)
	local save = Skin.SmallButton(outfitsPage, L.SAVE, function() ns.AskSaveName(function(entry) ShowOutfitHere(entry.name) end) end, L.SAVE_DESC)
	save:SetPoint("BOTTOMLEFT", outfitsPage, "BOTTOMLEFT", 0, 0)
	local all = Skin.SmallButton(outfitsPage, L.TITLE .. " " .. Skin.GlyphText("chevron", "label"), function() ns.Open() end, L.OPEN_DESC)
	all:SetPoint("BOTTOMRIGHT", outfitsPage, "BOTTOMRIGHT", 0, 0)
	-- (long words, large text: one above the other, never one over the other)
	if save:GetWidth() + all:GetWidth() + 6 > SIDE then
		outfitsPage.under = 58
		save:ClearAllPoints()
		save:SetPoint("BOTTOMLEFT", outfitsPage, "BOTTOMLEFT", 0, 28)
	end
	MakePage("titles", { width = SIDE, rows = 20, most = 40, rowHeight = Skin.ROW.compact, titles = false, icon = false, columns = {},
		onClick = function(entry)
			Safe(API("SetCurrentTitle"), entry.id)
			C_Timer.After(0.2, DrawTitles)
		end,
		onDraw = DrawTitles })
	pages.titles.list.empty:SetText(L.SHEET_NO_TITLE)
	-- Your talents, your wealth, your statistics (Profile.lua).
	ns.ProfilePages(window)
end

function ns.CreateSheet()
	if window then return window end
	local game = Skin.GameWindows()
	-- (the choice over the tabs: as much taller, the pages keeping their room)
	local first = HEIGHT + MORE_TABS - (TOP - (game and GAME_TOP or TOP)) + ns.SheetMore()
	-- (never taller than the screen: its foot always in reach)
	local most = math.max(first, math.min(MAX_HEIGHT, (UIParent:GetHeight() or MAX_HEIGHT) - 48))
	-- (the game look: the heading in the game's bar, so all under it comes up, and the window as much shorter)
	Skin.Window({ name = "WandererOutfitsSheet", title = "", titleFont = "GameFontNormalHuge", settings = "module:outfits", help = L.SHEET_HELP, helpPad = L.SHEET_HELP_PAD,
		point = { "CENTER", UIParent, "CENTER", 0, 30 }, save = "outfitsSheetPos", key = "outfitsSheet",
		width = WIDTH, height = first, minWidth = MIN_WIDTH, minHeight = first - (HEIGHT - MIN_HEIGHT), maxWidth = MAX_WIDTH, maxHeight = most,
		Build = BuildSheet, Layout = PlaceSheet })
	window.events = CreateFrame("Frame", nil, window)
	window.events:SetScript("OnEvent", OnEvent)
	drawSoon = U.Debounce(0.1, Draw)
	window:HookScript("OnShow", function(self)
		Log("show")
		Listen(true)
		self.model:ShowUnit("player")
		-- (your character comes a little after the window, slowly: the time for its model to be dressed)
		BreatheIn(self.model, 0.45, 0.1)
		ShowPage(DB().sheetPage or "stats")
		Draw(true)
	end)
	window:HookScript("OnHide", function(self)
		-- (closed by you while the game's is still open, out of sight: see closedInFight. In a fight, or out of one when the
		-- game's did not follow (its micro button missing, another way of closing): never shown again by a mere refresh)
		if not self.quiet and Away() then closedInFight = true end
		if lone then lone = false ns.SheetLoneKeys() end
		Listen(false)
		BreatheAll()
		hovered = nil
		if flyout then flyout:Hide() end
		local card = ns.OutfitCard and ns.OutfitCard()
		if card and card:IsShown() and card.owner and pages.outfits and card.owner:GetParent() == pages.outfits.list then card:Hide() end
		-- Closed here, the game's sheet closes with it: by the game, never by a call of ours (what HideUIPanel or Hide of ours
		-- runs, its hide event, its controller focus, runs under our taint). Its key and Escape close it itself and this sheet
		-- follows; our cross is covered by a secure button clicking its micro button; the pad's right button is bound to its key.
	end)
	-- (Escape is the game's: it closes its own sheet and this one follows; the cross: a secure click on the game's micro button)
	if UISpecialFrames then
		for index = #UISpecialFrames, 1, -1 do
			if UISpecialFrames[index] == window:GetName() then table.remove(UISpecialFrames, index) end
		end
	end
	-- (made in a fight: the kit makes it as the fight ends)
	Skin.SecureInside(window.closeButton, "WandererOutfitsClose", function()
		local opener = window:IsShown() and Away() and ns.GameOpener()
		return opener and { "click", opener } or nil
	end, nil, { sound = false })
	-- (its bookmarks and drawer: Side.lua)
	ns.SideAttach(window)
	return window
end
ns.Sheet = function() return window end -- (tests)

-- (Init only, once Wanderer's check has passed)
function ns.InitSheet()
	Hook()
	-- (the game's sheet made later: hooked at its first opening)
	if not hooked and API("ToggleCharacter") then
		hooksecurefunc("ToggleCharacter", function() if not hooked then Hook() end end)
	end
	if API("ToggleCharacter") then hooksecurefunc("ToggleCharacter", function(tab) Toggled(tab) end) end
	-- (a setting changed, Outfits turned off: the sheet wanted now is the one shown)
	ns.OnChanged(function()
		Sync()
		if window and window:IsShown() then drawSoon() end
	end)
end
