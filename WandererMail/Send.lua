local _, ns = ...
local L = ns.L

-- Wanderer's mailbox, the letter you write: to whom (the game's names completed as you type, your other
-- characters, the players you wrote to lately, your friends and your guild online, as round suggestions under the
-- field, one click away; a word when the name looks wrong), its subject, its words; on the right twelve squares for
-- what it carries (an item dropped on them, or right-clicked in your bags: the game's own letter stays open behind,
-- out of sight, and holds them), gold sent or asked on delivery, and the summary (postage, gold, what you pay) over
-- "Clear" and "Send"; "Send" asks first when gold goes or is asked. Enter in the words never sends.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local MAX_SEND = rawget(_G, "ATTACHMENTS_MAX_SEND") or 12
local MAX_COD = (rawget(_G, "MAX_COD_AMOUNT") or 10000) * 10000 -- copper: the most asked on delivery
local SQUARE, SQUARE_GAP, PER_ROW = 40, 6, 6
local MAX_SQUARE = 96 -- the squares grow with the column, as far as this
local FORM_SHARE = 0.545 -- of the page's width (less the gap), for the name, subject and words
local GAP = 18 -- between the two columns
local PAD, CARD_GAP = 10, 12 -- inside a card, between the cards
local BUTTONS = Skin and Skin.BUTTON and Skin.BUTTON.main or 36 -- "Clear" and "Send"
local STATUS = 32 -- under the words: the word on what happened
local PILL_HEIGHT, DOT, ROW, MORE_WIDTH = 22, 16, 28, 52 -- a suggestion, its disc, a line of them, room for "+N"
local POOL = 16 -- suggestions made at most (the list of recipients holds that many)
local CAPS = { recent = 6, mine = 6, friends = 6, guild = 4 } -- suggestions at most on the line of each kind (Mail.lua's)
local SEND_WAIT = 15 -- seconds: the game's answer to a letter sent, waited for

local page, form
local cod = false -- asked on delivery (else gold sent)
local sending -- the letter given to the game: { name, at }
local lastError -- the game's last refusal: { text, at }
local previousItem = "" -- the subject the first item wrote (the game's way: changed with it while you leave it)

local Settings = ns.Settings
local function Pad() return U.UsingPad() end
local function Postage() return tonumber(Clean(Safe(rawget(_G, "GetSendMailPrice")))) or 0 end

-- What the letter carries now, as the game holds it: { slot, name, id, icon, count, quality, link }.
local function Attached()
	local items = {}
	for slot = 1, MAX_SEND do
		local name, id, icon, count, quality = Safe(rawget(_G, "GetSendMailItem"), slot)
		name = Clean(name)
		if name then
			id = tonumber(Clean(id))
			items[#items + 1] = { slot = slot, name = name, id = id, icon = Clean(icon) or (id and U.ItemIcon(id)),
				count = tonumber(Clean(count)) or 1, quality = tonumber(Clean(quality)), link = Clean(Safe(rawget(_G, "GetSendMailItemLink"), slot)) }
		end
	end
	return items
end

-- The same, in one word to compare.
local function Carries(items)
	local words = {}
	for index, item in ipairs(items) do words[index] = item.slot .. ":" .. (item.id or item.name) .. ":" .. item.count .. ":" .. tostring(item.link) end
	return table.concat(words, " ")
end

local function Say(text, role)
	if form then form.status:SetText(text and Skin.Colorize(text, role or "muted") or "") end
end

-- The game's way: the subject is the first item's name (and its count) while you leave it so.
local function AutoSubject()
	if not form then return end
	local first = Attached()[1]
	local now = form.subject:GetText() or ""
	local title = first and (first.count > 1 and (first.name .. " (" .. first.count .. ")") or first.name) or ""
	if now == "" or now == previousItem then form.subject:SetText(title) end
	previousItem = title
	-- (nothing carried: nothing to ask on delivery)
	if not first and cod then
		cod = false
		form.choices:Refresh()
	end
end

-- An amount within what may be: never more than you have (the postage too) for gold sent, nor beyond the game's
-- limit on delivery.
local function Within(copper)
	copper = math.max(0, math.floor(tonumber(copper) or 0))
	if cod then return math.min(copper, MAX_COD) end
	return math.min(copper, math.max(0, U.Money() - Postage()))
end

local clamping = false
local function Clamp()
	if clamping or not form then return end
	local copper = form.money:Get()
	local within = Within(copper)
	if within ~= copper then
		clamping = true
		form.money:Set(within)
		clamping = false
	end
end

-- Recipients ------------------------------------------------------------------------------------------------------

-- Who to write to, read again every few seconds at most (a guild's roster is long; the field is drawn at each key).
local recipients, recipientsAt, recipientsLeft
local function Recipients()
	if not recipients or GetTime() - recipientsAt > 3 then
		local _
		recipients, _, recipientsLeft = ns.Recipients()
		recipientsAt = GetTime()
	end
	return recipients, recipientsLeft
end

-- A name written in the field (the subject next, as the game does; a keyboard's only).
local function Pick(name)
	form.name:SetText(name)
	if not Pad() then form.subject:SetFocus() end
	ns.DrawSend()
end

-- A name begun: the game's completion (its friends, guild, those met), else one of yours, finished in place, the
-- rest highlighted (typing on replaces it), as in the game's own field. Returns it and where its rest begins.
local function Suggest(text)
	-- (letters compared one for one, small and without accents: "elo" finds "Élodie", its first letter two bytes long)
	local count, begun = #U.Letters(text), U.Fold(text)
	local function Rest(name)
		local letters = type(name) == "string" and U.Letters(name) or {}
		if #letters <= count then return nil end
		local start = table.concat(letters, "", 1, count)
		return U.Fold(start) == begun and #start or nil
	end
	local auto = rawget(_G, "C_AutoComplete")
	local complete = auto and auto.GetAutoCompleteResults
	local lists = rawget(_G, "AUTOCOMPLETE_LIST")
	local mail = type(lists) == "table" and lists.MAIL
	if complete and mail then
		local results = Clean(Safe(complete, text, 5, #text, true, mail.include, mail.exclude))
		if type(results) == "table" then
			for _, result in ipairs(results) do
				local name = type(result) == "table" and Clean(result.name) or Clean(result)
				local rest = Rest(name)
				if rest then return name, rest end
			end
		end
	end
	for _, who in ipairs((Recipients())) do
		local rest = Rest(who.name)
		if rest then return who.name, rest end
	end
	return nil
end

-- (a letter typed only, as the game does: one erased stays erased)
local function Complete(box)
	local text = box:GetText() or ""
	if text == "" then return end
	local cursor = box.GetCursorPosition and box:GetCursorPosition()
	if cursor and cursor ~= #text then return end
	local name, rest = Suggest(text)
	if not name then return end
	box:SetText(name)
	if box.HighlightText then box:HighlightText(rest, #name) end
	if box.SetCursorPosition then box:SetCursorPosition(#name) end
end
ns.CompleteName = Complete -- (tests)

-- Sending ------------------------------------------------------------------------------------------------------------

-- The letter given to the game (asked first when gold goes or is asked: the click on yes).
local function Give(name, subject, body, copper)
	local setMoney, setCod = rawget(_G, "SetSendMailMoney"), rawget(_G, "SetSendMailCOD")
	Safe(setCod, 0)
	Safe(setMoney, 0)
	if copper > 0 and cod then
		Safe(setCod, copper)
	elseif copper > 0 then
		-- (SetSendMailMoney answers nothing: what the game kept is read back)
		Safe(setMoney, copper)
		local kept = Clean(Safe(rawget(_G, "GetSendMailMoney")))
		if type(kept) == "number" and kept ~= copper then
			Safe(setMoney, 0)
			return Say(L.SEND_NO_GOLD, "bad")
		end
	end
	sending = { name = name, at = GetTime() }
	lastError = nil
	Say(L.SENDING, "muted")
	-- (the game's own SendMail, looked up now: the Mail module remembers the name once the game has taken it)
	Safe(_G.SendMail, name, subject, body)
	ns.DrawSend()
end

-- Gold in plain words, the game's own ("12 Gold 5 Silver"): the subject of a letter sending only gold.
local function PlainCoins(copper)
	local words = {}
	for _, coin in ipairs({ { "GOLD_AMOUNT", 10000, "%dg" }, { "SILVER_AMOUNT", 100, "%ds" }, { "COPPER_AMOUNT", 1, "%dc" } }) do
		local count = math.floor(copper / coin[2])
		if coin[2] < 10000 then count = count % 100 end
		if count > 0 then words[#words + 1] = (rawget(_G, coin[1]) or coin[3]):format(count) end
	end
	return table.concat(words, " ")
end

function ns.SendLetter()
	if not form or (sending and not sending.stale) then return end
	local name = strtrim(form.name:GetText() or "")
	local subject = strtrim(form.subject:GetText() or "")
	local body = form.body:GetText() or ""
	local items = Attached()
	local copper = Within(form.money:Get())
	if name == "" then return Say(L.SEND_NEED_NAME, "bad") end
	-- (gold alone, no subject: the amount becomes it, as the game does)
	if subject == "" and copper > 0 and not cod then
		subject = PlainCoins(copper)
		form.subject:SetText(subject)
	end
	if subject == "" then return Say(L.SEND_NEED_SUBJECT, "bad") end
	if cod and not items[1] then return Say(L.COD_NEEDS_ITEM, "bad") end
	if cod and copper == 0 then return Say(L.COD_NEEDS_AMOUNT, "bad") end
	if Postage() > U.Money() then return Say(L.SEND_NO_POSTAGE, "bad") end
	if copper == 0 then return Give(name, subject, body, 0) end
	-- (what it carries and which way its gold goes, as asked: changed before the yes, nothing leaves)
	local asked, carried = cod, Carries(items)
	local question = cod and L.ASK_SEND_COD:format(name, U.Coins(copper)) or L.ASK_SEND_GOLD:format(U.Coins(copper), name)
	Skin.Ask(question, function()
		if not ns.WindowInUse() or (sending and not sending.stale) then return end
		if cod ~= asked or Carries(Attached()) ~= carried then return Say(L.SEND_CHANGED, "warn") end
		Give(name, subject, body, copper)
	end)
end

-- The letter written emptied: its name, subject, words and gold (what it carried stays with the game).
local function Empty()
	form.name:SetText("")
	form.subject:SetText("")
	form.body:SetText("")
	form.money:Set(0)
	cod, previousItem = false, ""
	form.choices:Refresh()
end

-- "Clear": emptied, what it carried back into your bags.
local function Clear()
	if not form then return end
	Empty()
	for _, item in ipairs(Attached()) do Safe(rawget(_G, "ClickSendMailItemButton"), item.slot, true) end
	Say(nil)
	ns.DrawSend()
end

-- An answer to a letter: to its sender, "RE: its subject".
function ns.Reply(sender, subject)
	if not form or not sender then return end
	ns.ShowTab("write")
	local prefix = (rawget(_G, "MAIL_REPLY_PREFIX") or "RE:") .. " "
	subject = subject or ""
	if subject:sub(1, #prefix) ~= prefix then subject = prefix .. subject end
	form.name:SetText(sender)
	form.subject:SetText(subject)
	Say(nil)
	if not Pad() then form.body:SetFocus() end
	ns.DrawSend()
end

-- The letter written handed to the game's window, or taken back from it (toGame false), as you switch: as it is, a field
-- emptied too (a letter sent there comes back empty), its gold sent or asked on delivery with it.
function ns.HandDraft(toGame)
	if not form then return end
	local boxes = { { form.name, _G.SendMailNameEditBox }, { form.subject, _G.SendMailSubjectEditBox }, { form.body, _G.SendMailBodyEditBox } }
	for _, pair in ipairs(boxes) do
		local mine, game = pair[1], pair[2]
		if game and game.SetText then
			if toGame then game:SetText(mine:GetText() or "") else mine:SetText(game:GetText() or "") end
		end
	end
	local setGold = rawget(_G, "MoneyInputFrame_SetCopper")
	if not (setGold and _G.SendMailMoney) then return end
	if toGame then
		Safe(rawget(_G, "SendMailRadioButton_OnClick"), cod and 2 or 1)
		Safe(setGold, _G.SendMailMoney, form.money:Get())
	else
		local gold, asked = ns.Carried()
		cod = asked > 0
		form.choices:Refresh()
		form.money:Set(cod and asked or gold)
	end
end

-- The game's answers about the letter sent.
function ns.OnSendEvent(event, ...)
	if event == "UI_ERROR_MESSAGE" then
		if sending then lastError = { text = Clean((select(2, ...))), at = GetTime() } end
	elseif event == "MAIL_SEND_INFO_UPDATE" then
		AutoSubject()
	elseif event == "MAIL_SEND_SUCCESS" and sending then
		local name = sending.name
		sending = nil
		Empty()
		Say(L.SENT:format(name), "good")
		-- (the game's own letter, out of sight, takes the keys as it empties itself: given back here)
		local gameBox = _G.SendMailNameEditBox
		if gameBox and gameBox.HasFocus and gameBox:HasFocus() then gameBox:ClearFocus() end
		if ns.CurrentTab() == "write" and not Pad() then form.name:SetFocus() end
	elseif event == "MAIL_FAILED" and sending then
		sending = nil
		local said = lastError and GetTime() - lastError.at < 3 and lastError.text
		Say(type(said) == "string" and said ~= "" and said or L.SEND_FAILED, "bad")
	elseif event == "PLAYER_MONEY" then
		Clamp()
	end
end

-- The visit over: nothing waits (the game empties its own letter as its window closes).
function ns.SendClosed()
	sending, lastError = nil, nil
	if not form then return end
	Empty()
	Say(nil)
end


-- The page -----------------------------------------------------------------------------------------------------------

-- With a controller: a field is written in a question of the kit (a keyboard's words), its button over it (over: what it
-- covers, when that is not the field itself).
local function PadType(input, prompt, letters, over)
	over = over or input
	local button = CreateFrame("Button", nil, page)
	button:SetAllPoints(over)
	button:SetFrameLevel((over:GetFrameLevel() or 1) + 5)
	button:SetScript("OnClick", function()
		Skin.AskText(prompt, input:GetText() or "", function(text)
			input:SetText(text or "")
			ns.DrawSend()
		end, letters, true)
	end)
	Skin.Tooltip(button, prompt, "ANCHOR_TOP")
	button:Hide()
	return button
end

local function Square(slot)
	local square = CreateFrame("Button", nil, page)
	square.slot = slot
	square:SetSize(SQUARE, SQUARE)
	square:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	square:RegisterForDrag("LeftButton")
	square.icon = Skin.Icon(square, SQUARE)
	square.icon:SetAllPoints()
	ns.DressSquare(square)
	square.plus = Skin.Glyph(square.icon, "plus", 12)
	square.plus:SetPoint("CENTER")
	square.plus:SetAlpha(0.35)
	square:SetScript("OnClick", function(self, mouse)
		local item = self.item
		if item and mouse ~= "RightButton" and U.ItemClick(item.link) then return end
		local click = rawget(_G, "ClickSendMailItemButton")
		-- (an item held: into this square; one here: back to the hand, or the bags with the right button or a
		-- controller)
		if Clean(Safe(rawget(_G, "CursorHasItem"))) then return Safe(click, self.slot) end
		if item then
			Skin.Play("click")
			Safe(click, self.slot, mouse == "RightButton" or Pad())
		end
	end)
	square:SetScript("OnReceiveDrag", function(self) Safe(rawget(_G, "ClickSendMailItemButton"), self.slot) end)
	square:SetScript("OnDragStart", function(self) if self.item then Safe(rawget(_G, "ClickSendMailItemButton"), self.slot) end end)
	square:SetScript("OnEnter", function(self)
		self.hover:Show()
		if self.item then
			Skin.ShowGameTip(self, function(tip)
				if tip.SetSendMailItem then
					Safe(tip.SetSendMailItem, tip, self.slot)
				elseif self.item.link then
					tip:SetHyperlink(self.item.link)
				end
			end, "ANCHOR_RIGHT", { { L.ATTACHED_TIP, Skin.RGB("muted") } })
		else
			Skin.ShowTip(self, { { Pad() and L.ATTACH_HINT_PAD or L.ATTACH_HINT, Skin.RGB("text") } }, "ANCHOR_RIGHT")
		end
	end)
	square:SetScript("OnLeave", function(self)
		self.hover:Hide()
		Skin.HideTip(self)
	end)
	return square
end

-- One step of gold up or down (a controller's cross): 1 silver under 1 gold, 10 silver under 10 gold, 1 gold above.
local function Step(now, direction)
	local measure = direction > 0 and now or now - 1
	local size = measure < 10000 and 100 or measure < 100000 and 1000 or 10000
	return math.max(0, now + direction * size)
end

-- (one line: its box is that of one line)
local function Caption(text, role)
	local caps = Skin.Caps(page, text, role)
	caps:SetWordWrap(false)
	return caps
end

-- A suggestion: a round disc with the name's first letter (in its class's colour when known), then the name; one click
-- writes it in "To". A button of the kit: the controller reaches it, its tooltip says who it is.
local function Pill()
	local pill = Skin.SmallButton(page, "", function(self) if self.who then Pick(self.who.name) end end,
		function(self) return self.who and self.who.tip or nil end, PILL_HEIGHT)
	pill.dot = ns.Avatar(pill, DOT)
	pill.dot:SetPoint("LEFT", pill, "LEFT", 5, 0)
	pill.initial = pill.dot.initial
	-- (the words off centre, to the right of the disc; kept so as the button is pressed and let go)
	local function Seat(self, down)
		self.caption:ClearAllPoints()
		self.caption:SetPoint("CENTER", self, "CENTER", 8 + (down and 1 or 0), down and -1 or 0)
	end
	pill:HookScript("OnMouseDown", function(self) Seat(self, true) end)
	pill:HookScript("OnMouseUp", function(self) Seat(self, false) end)
	pill.Seat = Seat
	return pill
end

-- The suggestion given who it is { name, label, class, tip }: its disc, its words, its width.
local function FillPill(pill, who)
	pill.who = who
	local label = who.label or who.name
	local r, g, b = U.ClassRGB(who.class, "muted")
	pill.dot:Set({ group = "players", sender = label, class = who.class })
	pill:SetLabel(who.class and (U.ColorCode(r, g, b) .. label .. "|r") or label)
	pill:SetWidth(U.Measure(pill.caption, "GetStringWidth", 50) + DOT + 20)
	pill:Seat()
end

function ns.BuildSend(frame)
	page = frame
	form = {}
	-- The three cards of the right column, and the sheet of the words, first (what they hold is drawn above them).
	form.attachCard, form.goldCard, form.recapCard = Skin.Panel(page), Skin.Panel(page), Skin.Panel(page)
	-- (the summary: a ground and an edge in gold)
	form.recapCard.ground:SetColorTexture(Skin.RGB("gold", 0.07))
	form.recapCard.edges.Color(Skin.RGB("gold", 0.55))
	-- To.
	form.toCaps = Caption(L.TO)
	form.name = Skin.CreateInput(page, nil, 77, {
		hint = L.TO_HINT,
		onChange = function() ns.DrawSend() end,
		onEnter = function() form.subject:SetFocus() end,
	})
	form.name:SetHeight(28)
	form.name:SetScript("OnTabPressed", function() form.subject:SetFocus() end)
	form.name:SetScript("OnChar", Complete)
	form.pick = Skin.GlyphButton(page, "down", 10, L.SEND_TO_TIP, function(self) ns.OpenRecipients(self, Pick) end)
	form.pick:SetPoint("RIGHT", form.name, "RIGHT", -4, 0)
	form.pick:SetFrameLevel((form.name:GetFrameLevel() or 1) + 2)
	form.guard = Skin.Text(page, "GameTooltipTextSmall", "warn")
	form.guard:SetPoint("RIGHT", form.pick, "LEFT", -4, 0)
	form.guard:SetJustifyH("RIGHT")
	if form.guard.SetWordWrap then form.guard:SetWordWrap(false) end
	-- The suggestions under the field: a word for each kind, then the names of that kind, "+N" for the rest.
	form.quick = {}
	for index = 1, POOL do form.quick[index] = Pill() end
	form.groupWords, form.mores = {}, {}
	for _, kind in ipairs(ns.RECIPIENT_KINDS) do
		local words = Skin.Text(page, "GameTooltipTextSmall", "muted")
		if words.SetWordWrap then words:SetWordWrap(false) end
		words:SetText(L[ns.RECIPIENT_WORDS[kind]])
		form.groupWords[kind] = words
		form.mores[kind] = Skin.SmallButton(page, "", function(self) ns.OpenRecipients(self, Pick) end, L.SEND_TO_TIP, PILL_HEIGHT)
	end
	-- Subject.
	form.subjectCaps = Caption(L.SUBJECT)
	form.subject = Skin.CreateInput(page, nil, 64, {
		hint = L.SUBJECT_HINT,
		onChange = function() ns.DrawSend() end,
		onEnter = function() form.body:SetFocus() end,
	})
	form.subject:SetHeight(28)
	form.subject:SetScript("OnTabPressed", function() form.body:SetFocus() end)
	-- Its words: a sheet that scrolls; a click anywhere on it writes there (an item held: put in the letter).
	form.bodyCaps = Caption(L.MESSAGE)
	form.paper = Skin.Panel(page)
	form.paper:EnableMouse(true)
	-- (a mouse's: a controller writes through the question over it, PadType)
	form.paper.padIgnored = true
	form.paper:SetScript("OnMouseUp", function()
		if Clean(Safe(rawget(_G, "CursorHasItem"))) then return Safe(rawget(_G, "ClickSendMailItemButton")) end
		if not Pad() then form.body:SetFocus() end
	end)
	form.scroll = Skin.Scroller(form.paper, { inside = true, step = 30, page = function(area)
		form.body = CreateFrame("EditBox", nil, area)
		form.body:SetMultiLine(true)
		form.body:SetAutoFocus(false)
		form.body:SetMaxLetters(500)
		form.body:SetFontObject(Skin.FontFor("ChatFontNormal"))
		form.body:SetTextInsets(8, 8, 8, 8)
		form.body:SetWidth(300)
		return form.body
	end })
	form.scroll:SetPoint("TOPLEFT", form.paper, "TOPLEFT", 1, -1)
	form.scroll:SetPoint("BOTTOMRIGHT", form.paper, "BOTTOMRIGHT", -1, 1)
	form.bodyHint = Skin.Text(form.paper, "GameTooltipTextSmall", "muted")
	form.bodyHint:SetPoint("TOPLEFT", form.paper, "TOPLEFT", 9, -9)
	form.bodyHint:SetText(L.MESSAGE_HINT)
	-- (Enter writes a new line, never sends; Escape lets go; Tab goes back to the name)
	form.body:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	form.body:SetScript("OnTabPressed", function() form.name:SetFocus() end)
	form.body:SetScript("OnTextChanged", function(self)
		form.bodyHint:SetShown((self:GetText() or "") == "" and not self:HasFocus())
		form.scroll:ScrollTo(form.scroll.offset)
	end)
	form.body:SetScript("OnEditFocusGained", function() form.bodyHint:Hide() end)
	form.body:SetScript("OnEditFocusLost", function(self) form.bodyHint:SetShown((self:GetText() or "") == "") end)
	-- (the line written stays in sight: followed a moment later, once the sheet has grown with it)
	form.body:SetScript("OnCursorChanged", function(_, _, y, _, height)
		form.cursor = { -(tonumber(y) or 0), tonumber(height) or 14 }
	end)
	form.body:SetScript("OnUpdate", function()
		local cursor = form.cursor
		if not cursor then return end
		form.cursor = nil
		form.scroll:ScrollTo(form.scroll.offset)
		form.scroll:Reveal(cursor[1], cursor[2] + 8)
	end)
	-- A word on what happened (sending, sent, the game's refusal), under the words.
	form.status = Skin.Text(page, "GameTooltipTextSmall", "muted")
	form.status:SetJustifyH("LEFT")
	form.status:SetJustifyV("TOP")
	if form.status.SetMaxLines then form.status:SetMaxLines(2) end
	-- What it carries: twelve squares (an item dropped anywhere on them, or right-clicked in your bags), then their names.
	form.attachCaps = Caption(L.ATTACHMENTS, "kicker")
	form.attachCount = Skin.Text(page, "GameTooltipTextSmall", "muted")
	form.attachCount:SetJustifyH("RIGHT")
	form.drop = CreateFrame("Frame", nil, page)
	form.drop:EnableMouse(true)
	form.drop.padIgnored = true
	form.drop:SetScript("OnReceiveDrag", function() Safe(rawget(_G, "ClickSendMailItemButton")) end)
	form.drop:SetScript("OnMouseUp", function()
		if Clean(Safe(rawget(_G, "CursorHasItem"))) then Safe(rawget(_G, "ClickSendMailItemButton")) end
	end)
	form.squares = {}
	for slot = 1, MAX_SEND do
		form.squares[slot] = Square(slot)
		-- (over the ground where an item is dropped, never beside it: a click on a square is the square's)
		form.squares[slot]:SetFrameLevel(form.drop:GetFrameLevel() + 2)
	end
	-- (the names of what is carried; the help while nothing is)
	form.attachNames = Skin.Text(page, "GameTooltipTextSmall", "muted")
	form.attachNames:SetJustifyH("LEFT")
	form.attachNames:SetJustifyV("TOP")
	-- Gold sent, or asked on delivery (only with an item: said when chosen without one).
	form.moneyCaps = Caption(L.COL_GOLD, "kicker")
	local ways = { { id = "send", label = L.SEND_GOLD }, { id = "cod", label = L.COD } }
	form.choices = Skin.Dropdown(page, function() return ways end, function() return cod and "cod" or "send" end, function(key)
		if key == "cod" and not Attached()[1] then return Say(L.COD_NEEDS_ITEM, "warn") end
		cod = key == "cod"
		Clamp()
		Say(nil)
		ns.DrawSend()
	end, nil, 140)
	form.choices:SetHeight(Skin.BUTTON.small)
	form.money = Skin.Money(page, function()
		Clamp()
		if form.postage then ns.DrawSend() end
	end)
	form.moneyNote = Skin.Text(page, "GameTooltipTextSmall", "muted")
	form.moneyNote:SetJustifyH("LEFT")
	form.moneyNote:SetJustifyV("TOP")
	-- (a controller: the cross's left and right step the amount, its button asks for it)
	form.padMoney = CreateFrame("Button", nil, page)
	form.padMoney:SetAllPoints(form.money)
	form.padMoney:SetFrameLevel((form.money:GetFrameLevel() or 1) + 5)
	form.padMoney.padAdjust = function(_, delta)
		form.money:Set(Within(Step(form.money:Get(), delta > 0 and 1 or -1)))
		ns.DrawSend()
	end
	form.padMoney:SetScript("OnClick", function()
		-- (silver and copper too, as parts of a gold: "12.5" or "12,5")
		Skin.AskText(L.GOLD_ASK, ("%.14g"):format(form.money:Get() / 10000), function(text)
			local gold = tonumber((tostring(text or ""):gsub(",", "."))) or 0
			form.money:Set(Within(math.floor(gold * 10000 + 0.5)))
			ns.DrawSend()
		end, 12, true)
	end)
	Skin.Tooltip(form.padMoney, L.GOLD_PAD_TIP, "ANCHOR_TOP")
	form.padMoney:Hide()
	form.padName = PadType(form.name, L.TO_HINT, 77)
	form.padSubject = PadType(form.subject, L.SUBJECT_HINT, 64)
	form.padBody = PadType(form.body, L.MESSAGE_HINT, 500, form.paper)
	-- (the list of names stays above the name's own button)
	form.pick:SetFrameLevel((form.padName:GetFrameLevel() or 1) + 1)
	-- The summary: the postage, the gold, what you pay, "Clear" and "Send".
	form.recapCaps = Caption(L.RECAP, "kicker")
	form.postageLabel = Skin.Text(page, "GameTooltipText", "soft")
	form.postageLabel:SetWordWrap(false)
	form.postage = Skin.Text(page, "GameTooltipText", "text")
	form.postage:SetJustifyH("RIGHT")
	form.goldLabel = Skin.Text(page, "GameTooltipText", "soft")
	form.goldLabel:SetWordWrap(false)
	form.goldLine = Skin.Text(page, "GameTooltipText", "text")
	form.goldLine:SetJustifyH("RIGHT")
	form.recapRule = Skin.Rule(page)
	form.totalLabel = Skin.Text(page, "GameTooltipText", "text")
	form.totalLabel:SetWordWrap(false)
	form.total = Skin.Text(page, "GameTooltipText", "gold")
	form.total:SetJustifyH("RIGHT")
	form.send = Skin.Button(page, L.SEND, function() ns.SendLetter() end, "main", 130)
	Skin.Tooltip(form.send, L.SEND_DESC, "ANCHOR_TOP")
	form.clear = Skin.Button(page, L.CLEAR, function() Clear() end, nil, 90)
	form.clear:SetHeight(form.send:GetHeight())
	Skin.Tooltip(form.clear, L.CLEAR_DESC, "ANCHOR_TOP")
	function page:Fit() ns.DrawSend() end
end

-- Placed from the page's size (the window's, our own numbers). rows: the lines of suggestions under the name.
local function Layout(width, height, rows)
	local formWidth = math.floor((width - GAP) * FORM_SHARE)
	local right = formWidth + GAP
	local rightWidth = width - right
	local inner = rightWidth - 2 * PAD
	-- (what holds a line of text grows with the text)
	local grow = math.max(1, Skin.TextScale())
	local step, statusHeight = math.floor(18 * grow + 0.5), math.floor(STATUS * grow + 0.5)
	local function Put(frame, x, top, w, h)
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", page, "TOPLEFT", x, -top)
		if w then frame:SetWidth(w) end
		if h then frame:SetHeight(h) end
	end
	-- The left column: the name and its suggestions, the subject, the words (as tall as the room left).
	local y = 0
	Put(form.toCaps, 0, y)
	Put(form.name, 0, y + 16, formWidth)
	y = y + 16 + 28 + 8
	form.quickTop, form.formWidth = y, formWidth
	y = y + rows * ROW + (rows > 0 and 6 or 0)
	Put(form.subjectCaps, 0, y)
	Put(form.subject, 0, y + 16, formWidth)
	y = y + 16 + 28 + 10
	Put(form.bodyCaps, 0, y)
	Put(form.paper, 0, y + 16, formWidth, math.max(80, height - statusHeight - (y + 16)))
	form.body:SetWidth(formWidth - Skin.SCROLL_WIDTH - 6)
	-- (as tall as the sheet at least: a click anywhere on it writes; longer words make it grow)
	form.body:SetHeight(math.max(60, (form.paper:GetHeight() or 80) - 4))
	form.status:ClearAllPoints()
	form.status:SetPoint("TOPLEFT", form.paper, "BOTTOMLEFT", 2, -4)
	form.status:SetWidth(formWidth - 4)
	-- The right column: three cards, the summary stuck to the bottom. The squares are as large as the width and the
	-- height allow; short of height, the small titles of the gold and the summary go (their cards say what they hold).
	local tight, recapHeight, goldHeight, hint, box = false, 0, 0, 14, 22
	form.moneyNote:SetWidth(inner)
	form.attachNames:SetWidth(inner)
	-- (the names of what is carried on two lines at most: the last ones left out say "+N"; nothing carried: the help)
	local list = form.nameList
	if list[1] then
		for last = #list, 1, -1 do
			form.attachNames:SetText(table.concat(list, ", ", 1, last) .. (last < #list and (", +" .. (#list - last)) or ""))
			if U.Measure(form.attachNames, "GetStringHeight", 14) <= 28 * grow then break end
		end
	else
		form.attachNames:SetText(form.help)
	end
	local recapLines = 2 * step + 10 + math.floor(20 * grow + 0.5) -- (the postage, the gold, the rule, what you pay)
	for pass = 1, 2 do
		tight = pass == 2
		local title = tight and 0 or step
		local note = cod and math.max(14, U.Measure(form.moneyNote, "GetStringHeight", 28)) + 8 or 0
		recapHeight = 2 * PAD + title + recapLines + 8 + BUTTONS
		goldHeight = 2 * PAD + title + Skin.BUTTON.small + 8 + 28 + note
		hint = Skin.Within(U.Measure(form.attachNames, "GetStringHeight", 14), 14, 42 * grow)
		local room = height - recapHeight - goldHeight - 2 * CARD_GAP - (2 * PAD + 16 + 8 + 8 + hint)
		box = math.floor(math.min((inner - (PER_ROW - 1) * SQUARE_GAP) / PER_ROW, (room - SQUARE_GAP) / 2))
		if box >= 34 then break end
	end
	box = Skin.Within(box, 22, MAX_SQUARE)
	local gap = SQUARE_GAP
	local rows2 = math.ceil(MAX_SEND / PER_ROW)
	local grid = rows2 * box + (rows2 - 1) * gap
	-- (the grid in the middle of its card when the height keeps the squares narrower than the column)
	local indent = math.floor((inner - (PER_ROW * box + (PER_ROW - 1) * gap)) / 2)
	-- What it carries.
	local attachHeight = 2 * PAD + 16 + 8 + grid + 8 + hint
	Put(form.attachCard, right, 0, rightWidth, attachHeight)
	Put(form.attachCaps, right + PAD, PAD)
	form.attachCount:ClearAllPoints()
	form.attachCount:SetPoint("TOPRIGHT", page, "TOPLEFT", right + rightWidth - PAD, -PAD)
	local gridTop = PAD + 16 + 8
	Put(form.drop, right + PAD + indent, gridTop, inner - 2 * indent, grid)
	for slot, square in ipairs(form.squares) do
		local column, row = (slot - 1) % PER_ROW, math.floor((slot - 1) / PER_ROW)
		square:SetSize(box, box)
		Put(square, right + PAD + indent + column * (box + gap), gridTop + row * (box + gap))
	end
	Put(form.attachNames, right + PAD, gridTop + grid + 8, inner, hint)
	-- The gold.
	local goldTop = attachHeight + CARD_GAP
	local title = tight and 0 or step
	Put(form.goldCard, right, goldTop, rightWidth, goldHeight)
	form.moneyCaps:ClearAllPoints()
	form.moneyCaps:SetPoint("TOPLEFT", page, "TOPLEFT", right + PAD, -(goldTop + PAD))
	form.moneyCaps:SetShown(not tight)
	Put(form.choices, right + PAD, goldTop + PAD + title)
	Put(form.money, right + PAD, goldTop + PAD + title + Skin.BUTTON.small + 8)
	Put(form.moneyNote, right + PAD, goldTop + PAD + title + Skin.BUTTON.small + 8 + 28 + 8, inner)
	-- The summary.
	local recapTop = math.max(goldTop + goldHeight + CARD_GAP, height - recapHeight)
	Put(form.recapCard, right, recapTop, rightWidth, recapHeight)
	form.recapCaps:ClearAllPoints()
	form.recapCaps:SetPoint("TOPLEFT", page, "TOPLEFT", right + PAD, -(recapTop + PAD))
	form.recapCaps:SetShown(not tight)
	local lines = recapTop + PAD + title
	local function Line(label, value, top)
		value:ClearAllPoints()
		value:SetPoint("TOPRIGHT", page, "TOPLEFT", right + PAD + inner, -top)
		label:ClearAllPoints()
		label:SetPoint("TOPLEFT", page, "TOPLEFT", right + PAD, -top)
		label:SetWidth(math.max(40, inner - U.Measure(value, "GetStringWidth", 70) - 8))
	end
	Line(form.postageLabel, form.postage, lines)
	Line(form.goldLabel, form.goldLine, lines + step)
	form.recapRule:ClearAllPoints()
	form.recapRule:SetPoint("TOPLEFT", page, "TOPLEFT", right + PAD, -(lines + 2 * step + 4))
	form.recapRule:SetPoint("TOPRIGHT", page, "TOPLEFT", right + PAD + inner, -(lines + 2 * step + 4))
	Line(form.totalLabel, form.total, lines + 2 * step + 10)
	local buttons = recapTop + recapHeight - PAD - BUTTONS
	form.clear:Fit()
	Put(form.clear, right + PAD, buttons)
	Put(form.send, right + PAD + form.clear:GetWidth() + 8, buttons, math.max(100, inner - form.clear:GetWidth() - 8))
end

-- The suggestions, a line for each kind that has any: its word, then as many names as fit, "+N" for the rest of that kind
-- (it opens the list): { { kind, list, left (those the list of recipients has no room for) } }.
local function Groups()
	local list, left = Recipients()
	local by, lines = {}, {}
	for _, who in ipairs(list) do
		by[who.kind] = by[who.kind] or {}
		by[who.kind][#by[who.kind] + 1] = who
	end
	for _, kind in ipairs(ns.RECIPIENT_KINDS) do
		if by[kind] then lines[#lines + 1] = { kind = kind, list = by[kind], left = left[kind] } end
	end
	return lines
end

local function DrawQuick(lines)
	local width = form.formWidth
	local labelWidth = 0
	for kind, words in pairs(form.groupWords) do
		labelWidth = math.max(labelWidth, U.Measure(words, "GetStringWidth", 60))
		words:Hide()
		form.mores[kind]:Hide()
	end
	labelWidth = math.min(labelWidth + 10, 150)
	for _, pill in ipairs(form.quick) do pill:Hide() end
	local used = 0
	for number, line in ipairs(lines) do
		local top = form.quickTop + (number - 1) * ROW
		local words, most = form.groupWords[line.kind], CAPS[line.kind]
		words:ClearAllPoints()
		words:SetPoint("LEFT", page, "TOPLEFT", 0, -(top + PILL_HEIGHT / 2))
		words:SetWidth(labelWidth - 6)
		words:Show()
		-- (reserve: the room kept for "+N", when something is left out)
		local function Place(reserve)
			local x, shown = labelWidth, 0
			for index, who in ipairs(line.list) do
				local pill = form.quick[used + index]
				if not pill or index > most then break end
				FillPill(pill, who)
				local fits = shown == index - 1 and x + pill:GetWidth() <= width - reserve
				if fits then
					pill:ClearAllPoints()
					pill:SetPoint("TOPLEFT", page, "TOPLEFT", x, -top)
					x = x + pill:GetWidth() + 6
					shown = shown + 1
				end
				pill:SetShown(fits)
			end
			return x, shown
		end
		local _, shown = Place(0)
		if shown < #line.list or line.left > 0 then
			local x
			x, shown = Place(MORE_WIDTH)
			local more = form.mores[line.kind]
			more:SetLabel("+" .. (#line.list - shown + line.left))
			more:ClearAllPoints()
			more:SetPoint("TOPLEFT", page, "TOPLEFT", x, -top)
			more:Show()
		end
		used = used + shown
	end
end

function ns.DrawSend()
	if not (page and form) then return end
	local window = ns.Window()
	if not window then return end
	local margin = window.margin or 20
	local width = (window:GetWidth() or 0) - margin * 2
	-- (the page lies under the window's heading and its tabs, Window.lua)
	local height = (window:GetHeight() or 0) - margin * 2 - ((window.ruleOffset or 76) + 12)
	-- (a letter given to the game and no answer for long, the game's own question about the gold still open
	-- perhaps: the button back to you, its answer still heard)
	if sending and not sending.stale and GetTime() - sending.at > SEND_WAIT then
		sending.stale = true
		Say(nil)
	end
	-- What it carries: its squares' contents, their names (or the help while nothing is carried).
	local items = Attached()
	local bySlot = {}
	for _, item in ipairs(items) do bySlot[item.slot] = item end
	for slot, square in ipairs(form.squares) do
		local item = bySlot[slot]
		square.item = item
		square.icon:Set(item and item.icon or nil, item and item.quality or nil)
		square.count:SetText(item and item.count > 1 and tostring(item.count) or "")
		square.plus:SetShown(item == nil)
	end
	form.attachCount:SetText(L.COUNT_OF:format(#items, MAX_SEND))
	local pad = Pad()
	local names = {}
	for _, item in ipairs(items) do names[#names + 1] = item.count > 1 and (item.name .. " ×" .. item.count) or item.name end
	form.nameList, form.help = names, pad and L.ATTACH_HINT_PAD or L.ATTACH_HINT
	-- The gold: the note on delivery only (what you have is in the window's heading).
	local copper = form.money:Get()
	form.moneyNote:SetText(cod and L.COD_NOTE or "")
	-- "Send to Gromm" (its words, then the layout gives the button its width)
	local name = form.name:GetText() or ""
	local who = strtrim(name):match("^([^%-]+)") or ""
	form.send:SetText(Skin.GlyphText("chevron", "onGold") .. " " .. (who ~= "" and L.SEND_TO_NAME:format(U.Short(who, 16)) or L.SEND))
	form.send:Fit()
	-- The suggestions, and the layout they give.
	local settings = Settings()
	local wanted = not (settings and settings.recipients == false)
	local lines = wanted and Groups() or {}
	form.pick:SetShown(wanted)
	Layout(width, height, #lines)
	DrawQuick(lines)
	-- The word on the name: gold or items to a name you do not know, your own character asked to pay.
	local guard = ns.GuardFor(name, cod and 0 or copper, cod and copper or 0, items[1] ~= nil)
	form.guard:SetText(guard or "")
	-- The summary: the postage (in red beyond what you have), the gold, what you pay.
	local postage = Postage()
	local count = #items
	form.postageLabel:SetText(count == 0 and L.POSTAGE_BASE or count == 1 and L.POSTAGE_ONE or L.POSTAGE_ITEMS:format(count))
	form.postage:SetText(Skin.Colorize(U.Coins(postage), postage > U.Money() and "bad" or "text"))
	form.goldLabel:SetText(cod and L.COD_PAYS or L.GOLD_SENT)
	form.goldLine:SetText(U.Coins(copper))
	local pay = postage + (cod and 0 or copper)
	form.totalLabel:SetText(L.YOU_PAY)
	form.total:SetText(U.Coins(pay, Skin.COLORS[pay > U.Money() and "bad" or "gold"]))
	form.send:SetEnabled(not sending or sending.stale == true)
	-- With a controller: the fields asked for in a question, the amount stepped.
	for _, button in ipairs({ form.padName, form.padSubject, form.padBody, form.padMoney }) do button:SetShown(pad) end
end
