local _, ns = ...
local L = ns.L

-- The notices of the whole family, in Wanderer's look: a title and a line of text, shown a few seconds then faded,
-- one at a time, the others waiting their turn. Never during a fight: they wait for the end of it. A right click
-- closes the one shown (only that one: the next comes); Shift + right click offers to silence its kind, for good on
-- this character (taken back on the Every day page) or for the session. A left click does its action, if it has one.
-- Those of a same kind (or of a same title) are one notice: the same words again are counted ("x3"), other words are
-- each a line of it, with its own click. An item whose cause is gone when its turn comes is dropped. The last ones
-- shown are kept for this session only, in Wanderer's card.

local SHOW_TIME = 8
local LINE_TIME = 1.5 -- seconds more for each line gathered
local SHOW_MOST = 16
local FADE = 0.9
local CLOSING = 0.15 -- closed by you: gone at once
local LINE_GAP = 4
local ROW_GAP = 3
-- (its two places, the top and the corner over the bags: Place.lua, movable)
local QUEUE_MAX = 6 -- notices waiting at most (after a long fight: the oldest go)
local MAX_LINES = 5 -- lines of their own a notice may carry
local RECENT_MAX = 10 -- notices kept for the card (this session only)
local DONE_ALPHA = 0.55 -- a line whose action was taken
local ROW_COLOR, ROW_HOVER = ns.Skin.COLORS.text, ns.Skin.COLORS.gold
local MAX_WIDTH = 420 -- its words at most this wide: a longer line wraps (the title is cut, whole under the mouse)

local U = ns.Util

local slot -- the notice's frame: { frame, title, text, kicker, icon, tone, count, rows, notice, ... }
local queue = {}
local recent = {} -- the last notices shown, the newest first
local muted = {} -- kinds silenced for this session

local function LinesOf(notice)
	return notice and notice.lines or {}
end

-- The kinds silenced for good on this character: kind -> its words (the title it had).
local function Lasting()
	if not ns.root then return {} end
	local mine = ns.Mine()
	mine.mutedNotices = type(mine.mutedNotices) == "table" and mine.mutedNotices or {}
	return mine.mutedNotices
end

local function Muted(kind)
	return kind ~= nil and (muted[kind] or Lasting()[kind] ~= nil) or false
end

-- Whether it has something to click (the mouse over it holds it then).
local function Clickable(notice)
	if not notice then return false end
	if notice.onClick then return true end
	for _, line in ipairs(LinesOf(notice)) do
		if line.onClick then return true end
	end
	return false
end

local function Layout()
	local frame, title, text, kicker, icon = slot.frame, slot.title, slot.text, slot.kicker, slot.icon
	local margin = ns.Skin.Margin()
	local withIcon = icon:IsShown()
	local withKicker = (kicker:GetText() or "") ~= ""
	-- (a notice of one line: no room kept for a second)
	local withText = (text:GetText() or "") ~= ""
	local countWidth = slot.count:IsShown() and slot.count:GetWidth() + 6 or 0
	local titleWidth = U.Measure(title, "GetStringWidth", 120)
	local width = math.max(titleWidth + countWidth, withText and U.Measure(text, "GetStringWidth", 120) or 0,
		withKicker and U.Measure(kicker, "GetStringWidth", 60) or 0)
	for _, row in ipairs(slot.rows) do
		if row:IsShown() then width = math.max(width, U.Measure(row.text, "GetStringWidth", 120) + 2) end
	end
	-- (never wider than MAX_WIDTH: the text and the lines wrap, the title is cut)
	width = math.min(width, MAX_WIDTH)
	title:SetWidth(math.min(titleWidth, width - countWidth))
	-- (a title cut: whole under the mouse, the notice taking the mouse for it)
	slot.titleCut = titleWidth > width - countWidth + 0.5
	-- (nothing to do with a left click: it goes through, to the world under the notice)
	if slot.whole.SetPassThroughButtons and not InCombatLockdown() then
		if Clickable(slot.notice) then pcall(slot.whole.SetPassThroughButtons, slot.whole)
		else pcall(slot.whole.SetPassThroughButtons, slot.whole, "LeftButton") end
	end
	text:SetWidth(width)
	local height = U.Measure(title, "GetStringHeight", 14)
		+ (withText and (LINE_GAP + U.Measure(text, "GetStringHeight", 12)) or 0)
		+ (withKicker and (U.Measure(kicker, "GetStringHeight", 10) + 2) or 0)
	local shownRows = {}
	for _, row in ipairs(slot.rows) do
		if row:IsShown() then
			local rowWidth = math.min(width, U.Measure(row.text, "GetStringWidth", 120) + 2)
			row:SetWidth(rowWidth)
			-- (its words given their width now, so a line that wraps is measured wrapped)
			row.text:SetWidth(rowWidth - 2)
			local rowHeight = U.Measure(row.text, "GetStringHeight", 12) + 2
			row:SetHeight(rowHeight)
			height = height + (shownRows[1] and ROW_GAP or LINE_GAP) + rowHeight
			shownRows[#shownRows + 1] = row
		end
	end
	local left = margin + (withIcon and 24 + 10 or 0)
	frame:SetSize(width + left + margin + 4, math.max(height, withIcon and 24 or 0) + margin * 2)
	local justify = withIcon and "LEFT" or "CENTER"
	for _, piece in ipairs({ kicker, title, text }) do piece:SetJustifyH(justify) end
	kicker:ClearAllPoints()
	title:ClearAllPoints()
	text:ClearAllPoints()
	-- (centered with its count: the pair at the middle)
	local x = withIcon and left or -countWidth / 2
	local point = withIcon and "TOPLEFT" or "TOP"
	local below = withIcon and "BOTTOMLEFT" or "BOTTOM"
	if withKicker then
		kicker:SetPoint(point, frame, point, withIcon and left or 0, -margin)
		title:SetPoint(point, kicker, below, withIcon and 0 or x, -2)
	else
		title:SetPoint(point, frame, point, x, -margin)
	end
	slot.count:ClearAllPoints()
	slot.count:SetPoint("LEFT", title, "RIGHT", 6, 0)
	text:SetPoint(point, title, below, withIcon and 0 or -x, -LINE_GAP)
	-- The lines, one under the other, below the text (or the title).
	local above, gap = withText and text or title, LINE_GAP
	for index, row in ipairs(shownRows) do
		row.text:SetJustifyH(justify)
		row:ClearAllPoints()
		row:SetPoint(point, above, below, (index == 1 and not withText and not withIcon) and -x or 0, -gap)
		above, gap = row, ROW_GAP
	end
	icon:ClearAllPoints()
	icon:SetPoint("LEFT", frame, "LEFT", margin + 2, 0)
	ns.Skin.Get(frame):Layout()
end

-- Whether an item still has something to say, read just before it shows: its time past, its own check false (or
-- failing): dropped, nothing stale is said.
local function Still(item)
	if item.expires and GetTime() > item.expires then return false end
	if not item.still then return true end
	local ok, keep = pcall(item.still)
	return ok and keep ~= false
end

local function OneLine(text) return (tostring(text or ""):gsub("%s*\n%s*", " ")) end

-- What a notice says, from its items still true: one, as it was asked; several, a line each under their title (their
-- kind's name when their titles differ), the newest last. False when nothing is left.
local function Compose(notice)
	-- (asked again from the card: shown, its kind silenced or not)
	if notice.kind and Muted(notice.kind) and not notice.replayed then return false end
	for index = #notice.items, 1, -1 do
		if not Still(notice.items[index]) then table.remove(notice.items, index) end
	end
	local items = notice.items
	local last = items[#items]
	if not last then return false end
	for _, field in ipairs({ "corner", "icon", "tone", "kicker" }) do notice[field] = last[field] end
	notice.count, notice.duration, notice.alike = 0, SHOW_TIME, true
	for index, item in ipairs(items) do
		notice.count = notice.count + item.count
		notice.duration = math.max(index > 1 and notice.duration or 0, item.duration or SHOW_TIME)
		if item.title ~= last.title then notice.alike = false end
	end
	notice.from = 1
	if not items[2] then
		notice.title, notice.text, notice.lines, notice.onClick, notice.hint = last.title, last.text, last.lines, last.onClick, last.hint
		return true
	end
	notice.title, notice.text, notice.onClick, notice.hint = notice.alike and last.title or notice.kindName, nil, nil, nil
	-- (more than it can hold: the newest, then how many others)
	local from = #items > MAX_LINES and #items - MAX_LINES + 2 or 1
	notice.from, notice.lines = from, {}
	for index = from, #items do
		local item = items[index]
		local text = OneLine(item.text)
		if not notice.alike then text = item.title .. (text ~= "" and ": " .. text or "") end
		if item.count > 1 then text = text .. "  " .. L.TOAST_COUNT:format(item.count) end
		notice.lines[#notice.lines + 1] = { text = text, onClick = item.onClick, hint = item.hint, item = item }
	end
	if from > 1 then notice.lines[#notice.lines + 1] = { text = L.PLAY_MORE:format(from - 1) } end
	notice.duration = math.min(notice.duration + LINE_TIME * (#notice.lines - 1), math.max(SHOW_MOST, notice.duration))
	return true
end

local function Forget(notice)
	for index, known in ipairs(recent) do
		if known == notice then return table.remove(recent, index) end
	end
end

local function Remember(notice)
	Forget(notice)
	notice.at = time()
	table.insert(recent, 1, notice)
	while #recent > RECENT_MAX do table.remove(recent) end
end

local function Fill(notice)
	notice.replayed = nil
	slot.notice = notice
	local frame = slot.frame
	slot.title:SetText(notice.title)
	slot.text:SetText(notice.text or "")
	slot.kicker:SetText(notice.kicker and U.Upper(notice.kicker) or "")
	slot.icon:SetShown(notice.icon ~= nil)
	if notice.icon then slot.icon:SetTexture(notice.icon) end
	local c = ns.Skin.COLORS[notice.tone or "gold"] or ns.Skin.COLORS.gold
	slot.tone:SetColorTexture(c[1], c[2], c[3], 0.7)
	-- (a right click closes it, with a controller too; its left button there: silence the kind)
	local Silence = notice.kind and function() slot.Silence() end or nil
	local lines = LinesOf(notice)
	for index, row in ipairs(slot.rows) do
		local line = lines[index]
		row.line = line
		row:SetShown(line ~= nil)
		row:SetAlpha(line and (line.done or line.item and line.item.done) and DONE_ALPHA or 1)
		if line then
			row.text:SetText(line.text)
			row:EnableMouse(line.onClick ~= nil)
			row.padAlt = Silence
		end
	end
	slot.whole.padAlt = Silence
	-- (the same one came again, or several gathered: how many, beside the title)
	slot.count:Set(notice.count > 1 and L.TOAST_COUNT:format(notice.count) or nil, "gold")
	frame:SetScale(ns.Skin.Scale())
	Layout()
	-- (where you placed it: Place.lua's placing mode)
	frame:ClearAllPoints()
	ns.PlaceApply(notice.corner and "toastCorner" or "toastTop", frame)
	slot.shownFor, slot.targetAlpha, slot.fade = 0, 1, FADE
	slot.showTime = notice.duration
	-- Its items seen: their wait is over, each told so once (a sound, "said"; not those only counted).
	for index, item in ipairs(notice.items) do
		item.expires = nil
		if not item.seen and index >= notice.from then
			item.seen = true
			if item.onShow then item.onShow() end
		end
	end
end

local function ShowNext()
	if InCombatLockdown() or slot.frame:IsShown() then return end
	local notice = table.remove(queue, 1)
	while notice and not Compose(notice) do
		-- (nothing true left to say: no longer offered on the card either)
		if not notice.items[1] then Forget(notice) end
		notice = table.remove(queue, 1)
	end
	if not notice then return end
	slot.frame:SetAlpha(0)
	Fill(notice)
	Remember(notice)
	slot.frame:Show()
end

-- (a card of its choices open over it: it waits)
local function Held(frame)
	local card = _G.WandererActionCard
	return card and card:IsShown() and card.owner == frame or false
end

local function OnUpdate(elapsed)
	local frame = slot.frame
	-- (a notice under the mouse, or chosen by the controller, that takes a click: it waits for it)
	if not ((Clickable(slot.notice) and U.Hovered(frame)) or Held(frame)) then slot.shownFor = slot.shownFor + elapsed end
	if slot.shownFor >= slot.showTime then slot.targetAlpha = 0 end
	if ns.Skin.Fade(frame, slot.targetAlpha, elapsed, FADE, slot.fade) <= 0 and slot.targetAlpha == 0 then
		frame:Hide()
		slot.notice = nil
		ShowNext()
	end
end

-- The notice shown, let go now: the next one comes.
local function Dismiss()
	slot.shownFor, slot.targetAlpha, slot.fade = slot.showTime, 0, CLOSING
end

-- A kind silenced (for good: on this character, its words kept for the list): the ones shown go, those waiting
-- too.
local function Mute(kind, words, lasting)
	if lasting then Lasting()[kind] = tostring(words or kind) else muted[kind] = true end
	for index = #queue, 1, -1 do
		if queue[index].kind == kind then table.remove(queue, index) end
	end
	if slot.notice and slot.notice.kind == kind then Dismiss() end
end

-- The mouse over it: what a click does, how to close it, how to silence its kind.
-- (its tooltip under the whole notice, never over its other lines)
local function Hint(hint, hand)
	if not slot.notice then return end
	if hand and _G.SetCursor then _G.SetCursor("INTERACT_CURSOR") end
	local Skin = ns.Skin
	-- (its whole title in gold when it was cut)
	local lines = {}
	if slot.titleCut then lines[#lines + 1] = { slot.title:GetText() or "", Skin.RGB("gold") } end
	if hint then lines[#lines + 1] = { hint, Skin.RGB("text") } end
	-- (with a controller: its buttons, drawn, are said by the controller's own line)
	if not U.UsingPad() then
		lines[#lines + 1] = { L.TOAST_CLOSE_HINT, Skin.RGB("muted") }
		if slot.notice.kind then lines[#lines + 1] = { L.TOAST_MUTE_HINT, Skin.RGB("muted") } end
	end
	if not lines[1] or not Skin.ShowTip(slot.frame, lines, "ANCHOR_BOTTOM") then Skin.HideTip(slot.frame) end
end

local function Unhint()
	if _G.ResetCursor then _G.ResetCursor() end
	ns.Skin.HideTip(slot.frame)
end

-- Its kind silenced, for good on this character or for this session (a small card of both).
local function AskMute()
	local notice = slot.notice
	local kind = notice and notice.kind
	if not kind then return end
	local words = notice.kindName or notice.title
	ns.Skin.ActionCard(slot.frame, {
		atCursor = true,
		rows = {
			{ text = L.TOAST_MUTE_ALWAYS, glyph = "bell", onClick = function() Mute(kind, words, true) end },
			{ text = L.TOAST_MUTE_SESSION, onClick = function() Mute(kind) end },
		},
		foot = L.TOAST_MUTE_WHERE,
	})
end

-- A click: the action (out of a fight only). A right click closes this notice, at any time; with Shift, its kind.
local function OnClick(owner, button, line)
	if not slot.notice then return end
	if button == "RightButton" then
		Unhint()
		if IsShiftKeyDown() and slot.notice.kind and not InCombatLockdown() then return AskMute() end
		return Dismiss()
	end
	if InCombatLockdown() then return end
	-- (a line: the notice stays for the others, this one dimmed)
	if line then
		if not line.onClick then return end
		line.done = true
		if line.item then line.item.done = true end
		owner:SetAlpha(DONE_ALPHA)
		return line.onClick()
	end
	if not slot.notice.onClick then return end
	local action = slot.notice.onClick
	Unhint()
	Dismiss()
	action()
end

-- An item put in a notice of its kind: the same one again counted, one of the same thing (id) renewed, another added.
local function Gather(notice, item, latest)
	if latest or item.lines or notice.items[1].lines then
		-- (the newest says it all: the older ones go)
		local same = notice.items[1]
		if not latest and same.title == item.title then item.count = same.count + 1 end
		notice.items = { item }
		return
	end
	for index, known in ipairs(notice.items) do
		local same = known.title == item.title and (known.text or "") == (item.text or "")
		if same or (item.id ~= nil and known.id == item.id) then
			if same then item.count = known.count + 1 end
			item.onClick, item.hint = item.onClick or known.onClick, item.hint or known.hint
			notice.items[index] = item
			return
		end
	end
	notice.items[#notice.items + 1] = item
end

-- Whether they are one notice: the same kind (with a name to gather other titles under), or the same title.
local function Alike(notice, options, title)
	if notice.kind ~= options.kind then return false end
	if options.kind and (options.latest or options.kindName) then return true end
	return notice.items[1].title == title
end

-- options: duration (seconds shown), onShow (called when it appears, e.g. a
-- sound), corner (bottom right of the screen instead of the top), icon (a texture at its left), tone
-- ("gold", "good", "bad", "warn", "blue": the color of its left edge), kicker (who speaks: "Campfire"),
-- wait (seconds it may wait to be shown, e.g. after a fight; else dropped), onClick (a click on it does
-- this, out of a fight; hint: the words of its tooltip), still (read just before it shows: false drops it),
-- kind (what is gathered in one notice, and silenced as one; kindName: its name, the title of those gathered whose
-- titles differ, and its line in the list of silenced ones), id (what it speaks of: said again, its line is renewed),
-- latest (only the newest of its kind, or of its title, is worth saying), lines ({ { text, onClick, hint } }: lines
-- under its text, each with its own click).
function ns.Toast(noticeTitle, noticeText, options)
	if not slot then return end
	options = options or {}
	if options.kind and Muted(options.kind) then return end
	local lines
	for _, line in ipairs(type(options.lines) == "table" and options.lines or {}) do
		if type(line) == "table" and type(line.text) == "string" and line.text ~= "" and (not lines or #lines < MAX_LINES) then
			lines = lines or {}
			lines[#lines + 1] = { text = line.text, onClick = type(line.onClick) == "function" and line.onClick or nil, hint = line.hint }
		end
	end
	local item = { title = noticeTitle, text = noticeText, count = 1, duration = options.duration, onShow = options.onShow,
		corner = options.corner, icon = options.icon, tone = options.tone, kicker = options.kicker, id = options.id,
		expires = options.wait and GetTime() + options.wait,
		onClick = type(options.onClick) == "function" and options.onClick or nil, hint = options.hint,
		still = type(options.still) == "function" and options.still or nil, lines = lines }
	-- The one shown, not leaving yet: renewed in its place.
	local shown = slot.frame:IsShown() and slot.targetAlpha > 0 and slot.notice
	if shown and Alike(shown, options, noticeTitle) then
		local before = shown.items
		shown.items = { unpack(before) }
		Gather(shown, item, options.latest)
		if Compose(shown) then return Fill(shown) end
		-- (nothing true any more: it stays as it was, and ends)
		shown.items = before
		return
	end
	for _, queued in ipairs(queue) do
		if Alike(queued, options, noticeTitle) then return Gather(queued, item, options.latest) end
	end
	queue[#queue + 1] = { items = { item }, title = noticeTitle, kind = options.kind,
		kindName = type(options.kindName) == "string" and options.kindName or nil }
	while #queue > QUEUE_MAX do table.remove(queue, 1) end
	ShowNext()
end

-- A notice of this title on screen or still waiting its turn (one dropped from the queue: no longer).
function ns.ToastWaiting(noticeTitle)
	if not slot then return false end
	for _, item in ipairs(slot.notice and slot.frame:IsShown() and slot.notice.items or {}) do
		if item.title == noticeTitle then return true end
	end
	for _, queued in ipairs(queue) do
		for _, item in ipairs(queued.items) do
			if item.title == noticeTitle and Still(item) then return true end
		end
	end
	return false
end

-- Recent notices (this session only, nothing saved) --------------------------------------------------------

-- The last notices shown, the newest first: { title, text, lines, onClick, at }.
function ns.RecentNotices() return recent end

-- A notice of the list again: its action, else shown once more, the first (if still true to its cause).
function ns.ReplayNotice(notice)
	-- (none of its items true any more: nothing to show again)
	if not (notice and notice.items[1]) or InCombatLockdown() then return end
	if notice.onClick then return notice.onClick() end
	if slot.notice == notice and slot.frame:IsShown() then return Fill(notice) end
	for index, queued in ipairs(queue) do
		if queued == notice then
			table.remove(queue, index)
			break
		end
	end
	notice.replayed = true
	for _, item in ipairs(notice.items) do item.count, item.seen = 1, nil end
	table.insert(queue, 1, notice)
	ShowNext()
end

-- Silenced for good (this character) ----------------------------------------------------------------------------

-- The kinds silenced for good: { { kind, words } }, by their words.
function ns.SilencedNotices()
	local list = {}
	for kind, words in pairs(Lasting()) do list[#list + 1] = { kind = kind, words = tostring(words) } end
	table.sort(list, function(a, b) return a.words < b.words end)
	return list
end

function ns.UnsilenceNotice(kind)
	Lasting()[kind] = nil
	muted[kind] = nil
	if ns.RefreshSettingsWindow then ns.RefreshSettingsWindow() end
end

-- The list, beside its button (the Every day page): a click on one takes its silence back.
function ns.ShowSilencedNotices(owner)
	local rows = {}
	for _, entry in ipairs(ns.SilencedNotices()) do
		rows[#rows + 1] = { text = entry.words, right = L.RESTORE, glyph = "bell", hint = L.NOTICES_RESTORE_HINT,
			onClick = function() ns.UnsilenceNotice(entry.kind) end }
	end
	if not rows[1] then return nil end
	return ns.Skin.ActionCard(owner, { title = L.NOTICES_SILENCED, rows = rows, width = 280 })
end

-- The frames ----------------------------------------------------------------------------------------------------

function ns.InitToast()
	local Skin = ns.Skin
	local frame = Skin.CreateWindow("WandererToast", "DIALOG")
	slot = { frame = frame, rows = {}, shownFor = 0, targetAlpha = 0, showTime = SHOW_TIME, fade = FADE, Silence = AskMute }
	ns.PlaceApply("toastTop", frame)
	frame:EnableMouse(false)
	slot.title = Skin.CreateText(frame, "GameTooltipHeaderText", ns.Skin.RGB("gold"))
	slot.text = Skin.CreateText(frame, "GameTooltipText", Skin.RGB("text"))
	slot.kicker = Skin.CreateKicker(frame)
	slot.title:SetJustifyH("CENTER")
	if slot.title.SetWordWrap then slot.title:SetWordWrap(false) end
	slot.text:SetJustifyH("CENTER")
	slot.count = Skin.Chip(frame)
	slot.icon = frame:CreateTexture(nil, "ARTWORK")
	slot.icon:SetSize(24, 24)
	slot.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	slot.icon:Hide()
	slot.tone = frame:CreateTexture(nil, "ARTWORK")
	slot.tone:SetWidth(2)
	slot.tone:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -6)
	slot.tone:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 6)
	slot.tone:SetColorTexture(Skin.COLORS.gold[1], Skin.COLORS.gold[2], Skin.COLORS.gold[3], 0.7)
	-- The whole notice as one button (its click, its right click), under its own lines.
	slot.whole = CreateFrame("Button", nil, frame)
	slot.whole:SetAllPoints()
	slot.whole:SetFrameLevel(frame:GetFrameLevel() + 1)
	slot.whole:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	slot.whole:SetScript("OnClick", function(_, button) OnClick(frame, button) end)
	slot.whole:SetScript("OnEnter", function() if slot.notice then Hint(slot.notice.hint, slot.notice.onClick ~= nil) end end)
	slot.whole:SetScript("OnLeave", Unhint)
	-- (with a controller: its top button closes it, its left one silences its kind)
	slot.whole.padRight, slot.whole.padRightWord, slot.whole.padAltWord = true, "CLOSE", "SILENCE"
	-- The lines of their own: gold under the mouse when they take a click.
	for line = 1, MAX_LINES do
		local row = CreateFrame("Button", nil, frame)
		row:SetFrameLevel(frame:GetFrameLevel() + 2)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row.text = Skin.CreateText(row, "GameTooltipText", ROW_COLOR[1], ROW_COLOR[2], ROW_COLOR[3])
		row.text:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
		row:SetScript("OnClick", function(self, button) OnClick(self, button, self.line) end)
		row.padRight, row.padRightWord, row.padAltWord = true, "CLOSE", "SILENCE"
		row:SetScript("OnEnter", function(self)
			if self.line and self.line.onClick then self.text:SetTextColor(ROW_HOVER[1], ROW_HOVER[2], ROW_HOVER[3]) end
			Hint(self.line and self.line.hint, self.line and self.line.onClick ~= nil)
		end)
		row:SetScript("OnLeave", function(self)
			self.text:SetTextColor(ROW_COLOR[1], ROW_COLOR[2], ROW_COLOR[3])
			Unhint()
		end)
		row:Hide()
		slot.rows[line] = row
	end
	frame.noFadeIn = true
	frame:SetScript("OnUpdate", function(_, elapsed) OnUpdate(elapsed) end)
	-- (the controller's touchpad goes into a notice shown: Pad.lua)
	Skin.PadNotice(frame)
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:SetScript("OnEvent", ShowNext)
end
