local _, ns = ...
local L = ns.L

-- The chat with a controller. The cross never goes into the game's chat, and the game's chat line wants a keyboard:
-- * the lines of a tab in a window of ours, one under the other: a line chosen gives its card (answer the person, greet
--   them, quote the line, what is known of them, invite them; its links read, tried on, said again);
-- * what opens the chat's line with a mouse (Reply on a card, a greeting, a quote) asks for the words instead, on
--   Wanderer's keyboard, and sends them on the press.
-- Reading only, nothing kept. Lines the game keeps secret are left out.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local WIDTH, ROWS = 620, 11
local ROWS_LEAST, ROWS_MOST = 5, 25 -- the lines the window holds at its least and its greatest
local MOST = 300 -- lines read, the newest
local LINKS_MOST = 6 -- links of one line told on its card
local WORDS_MOST = 255

local window, area
local rows = {}
local rowHeight = 36 -- (two lines of words at their size, once the window is made)
local fitted = ROWS -- the lines shown (as tall as the window)
local lines = {} -- { text, r, g, b }, the oldest first
local offset = 0 -- lines skipped from the newest
local source -- the chat window read, nil for a list given

-- Writing -----------------------------------------------------------------------------------------------------------

local KINDS = { ["/g"] = "GUILD", ["/o"] = "OFFICER", ["/p"] = "PARTY", ["/raid"] = "RAID", ["/i"] = "INSTANCE_CHAT", ["/s"] = "SAY" }

-- The words the chat's line would open with ("/g Re: ", "/w Name "): asked for, then sent there. False when that is no
-- line this can write.
function ns.PadWrite(text)
	local slash, rest = (text or ""):match("^(/%S+)%s*(.*)$")
	local kind, who = slash and KINDS[slash:lower()], nil
	if slash and slash:lower() == "/w" then
		who, rest = rest:match("^(%S+)%s*(.*)$")
		kind = who and "WHISPER"
	end
	if not kind then return false end
	local place = who and ns.Who(who) or _G[kind] or kind
	Skin.AskText(L.WRITE_TO:format(place), rest or "", function(words)
		words = strtrim(words or "")
		if words == "" then return end
		local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
		if send then Safe(send, words, kind, nil, who) end
	end, WORDS_MOST)
	return true
end

-- A line's card -----------------------------------------------------------------------------------------------------

-- The links of a line: { link, text (the whole of it, color and name), name }, a person's apart.
local function Links(text)
	local list, people = {}, {}
	for whole, link, name in text:gmatch("(|H([^|]+)|h(.-)|h)") do
		if link:find("^player:") then
			people[#people + 1] = link
		elseif not link:find("^channel:") and not link:find("^BNplayer") and #list < LINKS_MOST then
			-- (its color with it, when it has one: the game only takes back a link as it was made)
			local from = text:find(whole, 1, true)
			local color = from and text:sub(1, from - 1):match("(|c[^|]+)$")
			list[#list + 1] = { link = link, text = color and (color .. whole .. "|r") or whole, name = name }
		end
	end
	return list, people[1]
end
ns.LineLinks = Links -- (tests)

local function LinkRow(entry, owner)
	local kind = entry.link:match("^([^:]+)")
	return { text = entry.text, glyph = "chevron", onClick = function()
		if kind ~= "item" and kind ~= "spell" and kind ~= "enchant" then
			return ns.ClickLink(entry.link, entry.text, "LeftButton", owner)
		end
		local choices = { { text = L.LINES_READ, glyph = "chevron", onClick = function() ns.ClickLink(entry.link, entry.text, "LeftButton", owner) end } }
		for _, row in ipairs(Skin.PadLinkRows(entry.text, owner)) do choices[#choices + 1] = row end
		Skin.ActionCard(owner, { title = U.LinkName(entry.text), rows = choices })
	end }
end

-- What can be done with a line (its words as the chat shows them). False when there is nothing.
function ns.LineCard(owner, text)
	if type(text) ~= "string" or U.IsSecret(text) then return false end
	local links, person = Links(text)
	local who = person and ns.ParsePlayerLink and ns.ParsePlayerLink(person)
	if who and who.name == ns.Me() then who = nil end
	local list = {}
	if who then
		list[#list + 1] = { text = L.REPLY_TO:format(who.name), glyph = "chevron", onClick = function() ns.ReplyPerson(who) end }
		list[#list + 1] = { text = L.LINES_WHISPER:format(who.name), glyph = "chevron", onClick = function() ns.Whisper(who.full) end }
		list[#list + 1] = { text = L.REPLY_GREET:format(who.name), glyph = "star", onClick = function() ns.GreetPerson(who) end }
		if ns.LineByID(who.lineID) then
			list[#list + 1] = { text = L.REPLY_QUOTE, glyph = "chevron", onClick = function() ns.QuotePerson(who) end }
		end
	end
	for _, entry in ipairs(links) do list[#list + 1] = LinkRow(entry, owner) end
	if who and ns.PersonRows then
		for _, row in ipairs(ns.PersonRows(who)) do list[#list + 1] = row end
	end
	if not list[1] then return false end
	Skin.ActionCard(owner, { title = who and who.name or L.LINES_LINE, rows = list, width = 300 })
	return true
end

-- The window --------------------------------------------------------------------------------------------------------

local function Draw()
	if not window then return end
	offset = math.max(0, math.min(offset, math.max(0, #lines - fitted)))
	local last = #lines - offset
	for index, row in ipairs(rows) do
		-- (the newest at the foot, as in the chat)
		local line = index <= fitted and lines[last - fitted + index] or nil
		row.line = line
		row:SetShown(line ~= nil)
		if line then
			row.words:SetText(line.text)
			row.words:SetTextColor(line.r or 1, line.g or 1, line.b or 1)
		end
	end
	window.empty:SetShown(lines[1] == nil)
	-- (counted from the oldest, the newest at the foot)
	window.bar:Set(#lines, fitted, math.max(0, #lines - fitted - offset))
end

local function Read(frame)
	lines = U.ChatLines(frame, MOST)
	for _, line in ipairs(lines) do line.text = ns.Unpainted(line.text) end
end

local function TabName(frame)
	local id = frame and frame.GetID and frame:GetID()
	local name = id and GetChatWindowInfo and Clean(Safe(GetChatWindowInfo, id))
	return type(name) == "string" and name ~= "" and name or L.LINES_TAB
end

local function Tabs(owner)
	local list = {}
	for index = 1, NUM_CHAT_WINDOWS or 10 do
		local frame = _G["ChatFrame" .. index]
		local tab = _G["ChatFrame" .. index .. "Tab"]
		if frame and (frame:IsShown() or (tab and tab:IsShown())) and not ns.IsCombatLogFrame(frame) then
			list[#list + 1] = { text = TabName(frame), glyph = frame == source and "check" or false, onClick = function() ns.OpenLines(frame) end }
		end
	end
	Skin.ActionCard(owner, { title = L.LINES_TAB, rows = list })
end

local function NewRow(index)
	local row = CreateFrame("Button", nil, area)
	row:SetHeight(rowHeight)
	row:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -(index - 1) * rowHeight)
	row:SetPoint("RIGHT", area, "RIGHT", -Skin.SCROLL_WIDTH, 0)
	row.words = Skin.CreateText(row, "ChatFontNormal")
	row.words:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -3)
	row.words:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 3)
	row.words:SetJustifyH("LEFT")
	row.words:SetJustifyV("MIDDLE")
	if row.words.SetWordWrap then row.words:SetWordWrap(true) end
	if row.words.SetMaxLines then row.words:SetMaxLines(2) end
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	Skin.HoverTint(hover)
	row:SetScript("OnClick", function(self)
		if not self.line then return end
		Skin.Play("click")
		ns.LineCard(self, self.line.text)
	end)
	-- (cut after two lines: the whole of it beside)
	row:SetScript("OnEnter", function(self)
		if self.line and self.words.IsTruncated and self.words:IsTruncated() then Skin.ShowTip(self, self.line.text, "ANCHOR_RIGHT") end
	end)
	row:SetScript("OnLeave", function(self) Skin.HideTip(self) end)
	return row
end

local function Make()
	local m = Skin.Margin() + 8
	-- (the game look: the title in the game's bar, the lines just under the cog)
	local head = Skin.GameWindows() and 14 or 46
	rowHeight = math.max(rowHeight, 2 * Skin.LineHeight(Skin.FontFor("ChatFontNormal")) + 6)
	window = Skin.Window({
		name = "WandererChatLines", title = L.LINES_TITLE, settings = "module:chat",
		point = { "CENTER", UIParent, "CENTER", 0, 60 }, save = "chatLines", key = "chatLines",
		-- (as many lines as the height holds: made as they are needed)
		width = WIDTH, height = m + head + ROWS * rowHeight + 40 + m, minWidth = 420, minHeight = m + head + ROWS_LEAST * rowHeight + 40 + m,
		maxWidth = 1100, maxHeight = m + head + ROWS_MOST * rowHeight + 40 + m,
		Build = function(self)
			area = CreateFrame("Frame", nil, self)
			area:SetPoint("TOPLEFT", self, "TOPLEFT", self.margin, -(self.margin + head))
			area:SetPoint("RIGHT", self, "RIGHT", -self.margin, 0)
			area:SetHeight(ROWS * rowHeight)
			self.bar = Skin.RowScroller(area, function(above)
				offset = #lines - fitted - above
				Draw()
			end, { parent = self })
			self.bar:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, 0)
			self.bar:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 0)
			self.empty = Skin.Empty(area)
			self.tab = Skin.SmallButton(self, L.LINES_TAB, Tabs)
			self.tab:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", self.margin, self.margin)
			self.say = Skin.SmallButton(self, L.LINES_SAY, function(button)
				local choices = {}
				local function Add(slash, words) choices[#choices + 1] = { text = words, glyph = "chevron", onClick = function() ns.PadWrite(slash) end } end
				if IsInGroup and _G.LE_PARTY_CATEGORY_INSTANCE and Clean(Safe(IsInGroup, _G.LE_PARTY_CATEGORY_INSTANCE)) then Add("/i ", _G.INSTANCE_CHAT)
				elseif IsInRaid and Clean(Safe(IsInRaid)) then Add("/raid ", _G.RAID) elseif IsInGroup and Clean(Safe(IsInGroup)) then Add("/p ", _G.PARTY) end
				if IsInGuild and Clean(Safe(IsInGuild)) then Add("/g ", _G.GUILD) end
				Add("/s ", _G.SAY or "Say")
				Skin.ActionCard(button, { title = L.LINES_SAY, rows = choices })
			end)
			self.say:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -self.margin, self.margin)
			-- (a link read beside the lines goes with them)
			self:HookScript("OnHide", function()
				local tip = _G.ItemRefTooltip
				if tip and tip.wandererLink and tip:IsShown() then tip:Hide() end
			end)
		end,
		-- As many lines as the height holds (each made once, the newest at the foot).
		Layout = function(self, _, height)
			local fit = math.max(ROWS_LEAST, math.floor((height - self.margin * 2 - head - 40) / rowHeight))
			area:SetHeight(fit * rowHeight)
			for index = #rows + 1, fit do rows[index] = NewRow(index) end
			for index, row in ipairs(rows) do
				row.padFirst = index == fit or nil -- (the newest line first)
				if index > fit then row:Hide() end
			end
			if fit ~= fitted then
				fitted = fit
				Draw()
			end
		end,
	})
end

-- The lines of a chat window (else the tab in view), or a list given ({ words }: the lines kept out of the channels).
function ns.OpenLines(frame)
	if not window then Make() end
	source = nil
	if type(frame) == "table" and frame.GetNumMessages == nil then
		wipe(lines)
		for _, text in ipairs(frame) do lines[#lines + 1] = { text = text } end
	else
		source = type(frame) == "table" and frame or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
		Read(source)
	end
	window.tab:SetLabel(source and TabName(source) or L.QUIET_TITLE)
	window.empty:SetText(source and L.SEARCH_EMPTY or L.QUIET_EMPTY)
	offset = 0
	window:Open()
	Draw()
end
ns.LinesWindow = function() return window, rows end -- (tests)

-- The button of another window of the chat's, shown with a controller only.
function ns.LinesButton(parent, given)
	local button = Skin.SmallButton(parent, L.LINES_CHOOSE, function() ns.OpenLines(given()) end)
	local function Told() button:SetShown(U.UsingPad()) end
	parent:HookScript("OnShow", Told)
	Told()
	return button
end
