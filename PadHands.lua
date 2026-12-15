local _, ns = ...
local L = ns.L

-- What a mouse does with its drags, its Shift and its Ctrl, done with a controller: a window of ours moved or made
-- larger (the right stick pressed), a window of the game's moved, an item tried on or said in the chat (the left button
-- on whatever shows its tooltip), a spell put on one of the controller's bars. Pad.lua holds the keys and the stick.
--
-- Nothing of the game's is opened from here (its dressing room, its chat line, its spell book): opened by an addon,
-- they enter the game's controller state, which then blocks the game's own actions. Ours stand in for them.

local U = ns.Util
local Skin = ns.Skin
local Pad = ns.Pad
local Safe, Clean = U.Safe, U.Clean

-- The buttons the game lends as Shift, Ctrl and Alt ----------------------------------------------------------------

local LENT = { SHIFT = "GamePadEmulateShift", CTRL = "GamePadEmulateCtrl", ALT = "GamePadEmulateAlt" }
local function LentButton(modifier)
	local button = _G.GetCVar and Clean(Safe(_G.GetCVar, LENT[modifier]))
	if type(button) ~= "string" or button == "" or button == "NONE" then return nil end
	return button
end

function Pad.Lent(key)
	for modifier in pairs(LENT) do
		if LentButton(modifier) == key then return true end
	end
	return false
end

-- A shortcut drawn with the controller's own signs ("SHIFT-PADBACK"); nil when one is missing.
function Pad.KeyIcons(full)
	local parts = {}
	local key = full
	for modifier in full:gmatch("(%u+)%-") do
		local button = LentButton(modifier)
		local icon = button and Pad.Icon(button, 22)
		if not icon then return nil end
		parts[#parts + 1] = icon
		key = key:gsub("^" .. modifier .. "%-", "")
	end
	local icon = Pad.Icon(key, 22)
	if not icon then return nil end
	parts[#parts + 1] = icon
	return table.concat(parts, "+")
end

-- The buttons the game cannot do without (its bars, its jump, its windows), when pressed alone.
local KEPT = { PAD1 = true, PAD2 = true, PAD3 = true, PAD4 = true, PADDUP = true, PADDDOWN = true, PADDLEFT = true, PADDRIGHT = true,
	PADLSHOULDER = true, PADRSHOULDER = true, PADLTRIGGER = true, PADRTRIGGER = true, PADFORWARD = true, PADSOCIAL = true }
-- Whether a button may serve one of Wanderer's actions: true, or the words saying why not; then, true when the game's
-- bars use it too (a button of the bars held with Shift or Ctrl): asked first.
function ns.PadKeyFree(full)
	if KEPT[full] or full == "SHIFT-PADBACK" then return L.KEYS_PAD_KEPT, false end
	local key = full:match("([^-]+)$")
	return true, full ~= key and KEPT[key] == true
end

-- Windows -----------------------------------------------------------------------------------------------------------

local function Screen()
	local scale = UIParent:GetEffectiveScale() or 1
	return (UIParent:GetWidth() or 0) * scale, (UIParent:GetHeight() or 0) * scale, scale
end

local function Points(window)
	local points = {}
	for index = 1, window:GetNumPoints() or 0 do points[index] = { window:GetPoint(index) } end
	return points
end

local function PutBack(window, points)
	window:ClearAllPoints()
	for _, point in ipairs(points) do window:SetPoint(point[1], point[2], point[3], point[4], point[5]) end
end

-- A window carried: its top left corner followed, never off the screen. bar: what stands over its top edge.
local function Carry(window, holder, spec)
	local box = Skin.WindowBox(window)
	if not box then return false end
	local points = Points(window)
	local left, top, wide, tall = box[1], box[4], box[3] - box[1], box[4] - box[2]
	local bar = window.gameBar and (Skin.GAME_BAR or 0) * (window:GetEffectiveScale() or 1) or 0
	local held = Pad.Drive({ window = holder,
		move = function(dx, dy)
			local width, height, scale = Screen()
			left = math.max(0, math.min(math.max(0, width - wide), left + dx * scale))
			top = math.min(height - bar, math.max(math.min(tall, height - bar), top + dy * scale))
			Skin.MoveWindow(window, left, top)
		end,
		done = function()
			window.wandererDragging = false
			spec.done()
		end,
		cancel = function()
			window.wandererDragging = false
			PutBack(window, points)
			if spec.after then spec.after() end
		end,
		reset = spec.reset })
	-- (only once it is held: nothing left marked when it cannot be)
	if held then window.wandererDragging = true end
	return held
end

local function Move(window)
	local home = window.padMoves
	return Carry(window, window, {
		-- (as let go with the mouse: held against its neighbour, its place kept)
		done = function()
			local drop = window:GetScript("OnDragStop")
			if drop then drop(window) end
		end,
		reset = home and function()
			if home.save and ns.root then ns.Spots()[home.save] = nil end
			window:ClearAllPoints()
			window:SetPoint(unpack(home.point))
		end or nil })
end

local function Resize(window)
	local grip, box = window.padResize, Skin.WindowBox(window)
	if not (grip and box) then return false end
	local points, wide, tall = Points(window), window:GetWidth(), window:GetHeight()
	local firstWide, firstTall = wide, tall
	local scale = (window:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	local held = Pad.Drive({ window = window, word = "SIZE",
		move = function(dx, dy)
			grip.size(wide + dx / scale, tall - dy / scale)
			-- (its bounds said by the window itself)
			wide, tall = window:GetWidth(), window:GetHeight()
		end,
		done = grip.finish,
		cancel = function()
			-- (its place first: what the window keeps of it is then the true one)
			grip.size(firstWide, firstTall)
			PutBack(window, points)
			grip.finish()
		end })
	if not held then return false end
	-- (grown from its top left corner, as with its grip)
	Skin.MoveWindow(window, box[1], box[4])
	grip.begin()
	return true
end

-- The right stick pressed in a window of ours: what can be done with the window itself.
function ns.PadWindowCard(window)
	if InCombatLockdown() then return end
	local rows = {}
	-- (the card closed, the controller is back in the window first)
	local function Then(fn)
		return function()
			Pad.Take(window)
			fn(window)
		end
	end
	if window.padMoves then rows[#rows + 1] = { text = L.PAD_WINDOW_MOVE, glyph = "move", onClick = Then(Move) } end
	if window.padResize then rows[#rows + 1] = { text = L.PAD_WINDOW_SIZE, glyph = "plus", onClick = Then(Resize) } end
	if rows[1] then Skin.ActionCard(Pad.Current() or window, { title = L.PAD_WINDOW, rows = rows, followOwner = true }) end
end

-- A window of the game's, moved as its title bar does with a mouse (the option "move the game's windows"): the controller
-- is held meanwhile by a few words of ours, the game's window knowing nothing of it.
local mover
local function Mover()
	if mover then return mover end
	mover = Skin.CreateWindow("WandererPadMover", "FULLSCREEN_DIALOG")
	mover.quiet, mover.padTakes = true, true
	Skin.PadWindow(mover)
	mover:SetSize(320, 46)
	mover:SetPoint("TOP", UIParent, "TOP", 0, -60)
	mover.words = Skin.Text(mover, "GameTooltipText", "text")
	mover.words:SetPoint("CENTER")
	mover.words:SetText(L.PAD_GAME_WINDOW_MOVING)
	mover:Hide()
	return mover
end

function ns.PadMoveGame(window)
	if InCombatLockdown() or not (ns.CanMoveGameWindow and ns.CanMoveGameWindow(window)) then return false end
	local holder = Mover()
	holder:SetWidth(U.Measure(holder.words, "GetStringWidth", 260) + 40)
	holder:Show()
	Skin.Get(holder):Layout()
	local started = Carry(window, holder, {
		done = function()
			ns.GameWindowMoved(window)
			holder:Hide()
		end,
		after = function() holder:Hide() end,
		reset = function() ns.GameWindowHome(window) end })
	if not started then holder:Hide() end
	return started
end

-- Said in the chat --------------------------------------------------------------------------------------------------
-- What Shift + click puts in the chat's line (an item, a quest, a place): with a controller, who hears it is chosen, then
-- a few words may go before it. Sent on the press, never by itself.

local function Send(text, kind, who)
	local send = _G.C_ChatInfo and _G.C_ChatInfo.SendChatMessage or _G.SendChatMessage
	if send then Safe(send, text, kind, nil, who) end
end

local function Hearers()
	local list = {}
	local function Add(kind, words, who) list[#list + 1] = { kind = kind, words = words, who = who } end
	-- (a group the game made for a dungeon or a battleground has a chat of its own)
	if IsInGroup and _G.LE_PARTY_CATEGORY_INSTANCE and Clean(Safe(IsInGroup, _G.LE_PARTY_CATEGORY_INSTANCE)) then
		Add("INSTANCE_CHAT", _G.INSTANCE_CHAT or L.PAD_SAY_GROUP)
	elseif IsInRaid and Clean(Safe(IsInRaid)) then Add("RAID", _G.RAID or L.PAD_SAY_GROUP)
	elseif IsInGroup and Clean(Safe(IsInGroup)) then Add("PARTY", _G.PARTY or L.PAD_SAY_GROUP) end
	if IsInGuild and Clean(Safe(IsInGuild)) then Add("GUILD", _G.GUILD or "Guild") end
	local last = _G.ChatEdit_GetLastTellTarget or (_G.ChatFrameUtil and _G.ChatFrameUtil.GetLastTellTarget)
	local who = last and Clean(Safe(last))
	if type(who) == "string" and who ~= "" then Add("WHISPER", L.PAD_SAY_TO:format(who), who) end
	if UnitIsPlayer and Clean(Safe(UnitIsPlayer, "target")) and Clean(Safe(_G.UnitIsFriend, "player", "target")) then
		local name = _G.GetUnitName and Clean(Safe(_G.GetUnitName, "target", true))
		if type(name) == "string" and name ~= who then Add("WHISPER", L.PAD_SAY_TO:format(name), name) end
	end
	Add("SAY", _G.SAY or "Say")
	return list
end

function ns.PadSay(link, owner)
	if type(link) ~= "string" or link == "" then return false end
	local rows = {}
	for _, hearer in ipairs(Hearers()) do
		rows[#rows + 1] = { text = hearer.words, glyph = "chevron", onClick = function()
			Skin.AskText(L.PAD_SAY_WORDS:format(hearer.words), "", function(words)
				words = strtrim(words or "")
				Send(words ~= "" and (words .. " " .. link) or link, hearer.kind, hearer.who)
			end, 120, true)
		end }
	end
	Skin.ActionCard(owner or Pad.Current(), { title = L.PAD_SAY, rows = rows })
	return true
end

-- Tried on ----------------------------------------------------------------------------------------------------------
-- A fitting window of ours: what you wear, then each piece tried over it; the cross turns you round.

local fitting
local function Fitting()
	if fitting then return fitting end
	fitting = Skin.CreateWindow("WandererFitting", "HIGH")
	fitting:SetSize(300, 430)
	Skin.Dress(fitting, { "CENTER", UIParent, "CENTER", 260, 0 }, "fitting")
	local _, _, margin = Skin.Header(fitting, "Wanderer", L.PAD_TRY_ON)
	local holder = CreateFrame("Frame", nil, fitting)
	holder:SetPoint("TOPLEFT", fitting, "TOPLEFT", margin, -(margin + 36))
	holder:SetPoint("BOTTOMRIGHT", fitting, "BOTTOMRIGHT", -margin, margin + 34)
	local ok, model = pcall(CreateFrame, "DressUpModel", nil, holder)
	if not ok then model = CreateFrame("Frame", nil, holder) end
	model:SetAllPoints()
	model:EnableMouse(true)
	model.facing = 0
	model.padTip, model.padFirst = true, true
	model.padAdjust = function(self, delta)
		self.facing = self.facing + delta * 0.25
		if self.SetFacing then Safe(self.SetFacing, self, self.facing) end
	end
	Skin.Tooltip(model, function() return U.UsingPad() and L.PAD_TRY_TURN or nil end, "ANCHOR_TOP")
	fitting.model = model
	fitting.again = Skin.SmallButton(fitting, L.PAD_TRY_AGAIN, function() ns.ResetFitting() end)
	fitting.again:SetPoint("BOTTOMRIGHT", fitting, "BOTTOMRIGHT", -margin, margin)
	fitting:Hide()
	return fitting
end

function ns.ResetFitting()
	local model = fitting and fitting.model
	if not (model and model.SetUnit) then return end
	Safe(model.SetUnit, model, "player")
	if model.Dress then Safe(model.Dress, model) end
	if model.SetFacing then Safe(model.SetFacing, model, model.facing) end
end

function ns.TryOn(link)
	local window = Fitting()
	local fresh = not window:IsShown()
	window:SetScale(Skin.FitScale(window))
	window:Show()
	Skin.Get(window):Layout()
	if fresh then ns.ResetFitting() end
	-- (a moment for you to be drawn first)
	C_Timer.After(fresh and 0.1 or 0, function()
		if window:IsShown() and window.model.TryOn then Safe(window.model.TryOn, window.model, link) end
	end)
end

local function Wearable(link)
	local api = _G.C_Item
	local dressable = api and api.IsDressableItemByID or _G.IsDressableItem
	if dressable then return Clean(Safe(dressable, link)) and true or false end
	local slot = select(4, U.ItemInstant(link))
	return type(slot) == "string" and slot ~= "" and slot ~= "INVTYPE_NON_EQUIP_IGNORE" and slot ~= "INVTYPE_BAG"
end

-- The item or the spell whose tooltip the chosen button shows now: its link. Every square, every row of every addon
-- tells its item by its tooltip: nothing to add to each.
function Pad.LinkOf(button)
	local tip = _G.GameTooltip
	if not (tip and tip.IsOwned and Clean(Safe(tip.IsOwned, tip, button)) == true and tip:IsShown()) then return nil end
	local read = _G.TooltipUtil and _G.TooltipUtil.GetDisplayedItem
	local link
	if read then link = Clean((select(2, Safe(read, tip)))) elseif tip.GetItem then link = Clean((select(2, Safe(tip.GetItem, tip)))) end
	if type(link) == "string" and link ~= "" then return link, "item" end
	local spell
	local readSpell = _G.TooltipUtil and _G.TooltipUtil.GetDisplayedSpell
	if readSpell then spell = Clean((select(2, Safe(readSpell, tip)))) elseif tip.GetSpell then spell = Clean((select(2, Safe(tip.GetSpell, tip)))) end
	local made = type(spell) == "number" and _G.C_Spell and _G.C_Spell.GetSpellLink and Clean(Safe(_G.C_Spell.GetSpellLink, spell))
	if type(made) == "string" and made ~= "" then return made, "spell" end
	return nil
end

-- Its choices, for a card of any addon's: { text, glyph, onClick }.
function Skin.PadLinkRows(link, owner)
	local rows = {}
	if not link:find("spell:", 1, true) and Wearable(link) then
		rows[#rows + 1] = { text = L.PAD_TRY_ON, glyph = "star", onClick = function() ns.TryOn(link) end }
	end
	rows[#rows + 1] = { text = L.PAD_SAY, glyph = "chevron", onClick = function() ns.PadSay(link, owner) end }
	return rows
end

function Pad.LinkCard(owner, link)
	Skin.ActionCard(owner, { title = U.LinkName(link), rows = Skin.PadLinkRows(link, owner) })
end

-- A spell on one of the controller's bars ---------------------------------------------------------------------------
-- The bars as the game lays them: the cross and the four buttons alone, with the left trigger, the right one, both; three
-- pages. The four buttons alone are the game's own (jump, interact...): nothing is put there.

local BARS = { { }, { "PADLTRIGGER" }, { "PADRTRIGGER" }, { "PADLTRIGGER", "PADRTRIGGER" } }
local BUTTONS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" }
local CELL, CELL_GAP, LEAD = 38, 6, 76
local bars

-- The game's own number of that slot, nil where nothing can be put.
local function Slot(page, bar, button)
	local util = _G.GamepadActionBarBindingUtil
	local find = util and util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID
	return find and tonumber(Clean(Safe(find, page, (bar - 1) * #BUTTONS + button))) or nil
end
function ns.PadBarsKnown() return Slot(1, 2, 1) ~= nil and _G.PlaceAction ~= nil end

local function DrawBars()
	for _, cell in ipairs(bars.cells) do
		cell.slot = Slot(bars.page, cell.bar, cell.button)
		cell:SetShown(cell.slot ~= nil)
		local icon = cell.slot and _G.GetActionTexture and Clean(Safe(_G.GetActionTexture, cell.slot))
		cell.icon:Set(icon or nil)
		cell.key:SetText(Pad.Icon(BUTTONS[cell.button], 16) or "")
	end
	bars.pages:Select(bars.page)
end

local function Put(cell)
	local spell = bars.spell
	if not (spell and cell.slot) then return end
	if InCombatLockdown() then return ns.Print(L.PLACING_COMBAT) end
	local pick = _G.C_Spell and _G.C_Spell.PickupSpell or _G.PickupSpell
	if not pick then return end
	Safe(_G.ClearCursor)
	Safe(pick, spell.id)
	-- (nothing in hand, a passive spell: nothing is moved)
	if not Clean(Safe(_G.GetCursorInfo)) then return Skin.Play("refuse") end
	Safe(_G.PlaceAction, cell.slot)
	-- (what stood there is in hand now: let go, as the game's own screen does)
	Safe(_G.ClearCursor)
	Skin.Play("confirm")
	ns.Print(L.PAD_BAR_DONE:format(spell.name))
	bars:Hide()
end

local function Bars()
	if bars then return bars end
	bars = Skin.CreateWindow("WandererPadBars", "DIALOG")
	Skin.Dress(bars, { "CENTER", UIParent, "CENTER", 0, 60 })
	local _, title, margin = Skin.Header(bars, "Wanderer", L.PAD_BAR_TITLE)
	bars.title = title
	local top = margin + 44
	bars.words = Skin.Text(bars, "GameTooltipText", "soft")
	bars.words:SetPoint("TOPLEFT", bars, "TOPLEFT", margin, -top)
	bars.page = 1
	bars.pages = Skin.Choices(bars, { { 1, "1" }, { 2, "2" }, { 3, "3" } }, function(page)
		bars.page = page
		DrawBars()
	end, 26)
	bars.pages:SetPoint("TOPRIGHT", bars, "TOPRIGHT", -margin, -(top - 6))
	bars.cells = {}
	top = top + 34
	for bar, keys in ipairs(BARS) do
		local y = top + (bar - 1) * (CELL + CELL_GAP)
		local lead = Skin.Text(bars, "GameTooltipText", "muted")
		lead:SetPoint("LEFT", bars, "TOPLEFT", margin, -(y + CELL / 2))
		local words = {}
		for _, key in ipairs(keys) do words[#words + 1] = Pad.Icon(key, 22) or "" end
		lead:SetText(table.concat(words, "+"))
		for button = 1, #BUTTONS do
			local cell = CreateFrame("Button", nil, bars)
			cell:SetSize(CELL, CELL)
			cell:SetPoint("TOPLEFT", bars, "TOPLEFT", margin + LEAD + (button - 1) * (CELL + CELL_GAP), -y)
			cell.bar, cell.button = bar, button
			cell.icon = Skin.Icon(cell, CELL)
			cell.icon:SetAllPoints()
			cell.key = Skin.Text(cell.icon, "GameTooltipTextSmall", "text")
			cell.key:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", 2, -2)
			cell:SetScript("OnClick", Put)
			cell:SetScript("OnEnter", function(self)
				if not self.slot then return end
				Skin.ShowGameTip(self, function(tip) return tip.SetAction and tip:SetAction(self.slot) end, "ANCHOR_RIGHT", L.PAD_BAR_PUT)
			end)
			cell:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
			bars.cells[#bars.cells + 1] = cell
		end
	end
	bars:SetSize(margin * 2 + LEAD + #BUTTONS * (CELL + CELL_GAP) - CELL_GAP, top + #BARS * (CELL + CELL_GAP) + margin)
	bars:Hide()
	return bars
end

-- The bars shown for a spell ({ id, name }): a button chosen, the spell is on it. False when the game has no such bars.
function Skin.PadPlaceSpell(id, name)
	if InCombatLockdown() then
		ns.Print(L.PLACING_COMBAT)
		return false
	end
	if not (id and ns.PadBarsKnown()) then return false end
	local window = Bars()
	window.spell = { id = id, name = name or "" }
	window.words:SetText(Skin.Colorize(name or "", "gold"))
	-- (the page the game shows now)
	local main = _G.GamepadMainActionBarFrame
	local unit = main and main.PageUnit
	local page = unit and unit.GetCurrentPage and tonumber(Clean(Safe(unit.GetCurrentPage, unit)))
	window.page = page and page >= 1 and page <= 3 and page or 1
	DrawBars()
	window:SetScale(Skin.FitScale(window))
	window:Show()
	Skin.Get(window):Layout()
	return true
end

-- For the extensions (API 30).
if _G.Wanderer then
	_G.Wanderer.TryOn = function(link) return ns.TryOn(link) end
	_G.Wanderer.PadSay = function(link, owner) return ns.PadSay(link, owner) end
end
