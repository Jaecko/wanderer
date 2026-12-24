local _, ns = ...
local L = ns.L

-- Search the chat: the lines of a tab (the one whose search button was clicked, else the one in view) in a small
-- window, as plain words in their chat's color; what you type found in them in gold, accents and capitals aside.
-- The older and the newer one a click away (Enter: the older, Shift+Enter: the newer), the line found marked and
-- brought into view. Reading only: nothing is changed in the chat, nothing kept. A button opens the same lines in
-- Wanderer's copy window, for Ctrl+C. Lines the game keeps secret are left out.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local WIDTH, HEIGHT = 600, 400
local GAME_TOP = 3 -- (the game look: the words to find on the line of the cog)
local MOST = 500 -- lines read, the newest
local QUERY_MOST = 60
local UTF8_LETTER = "[%z\1-\127\194-\244][\128-\191]*"

local window
local source -- the chat window searched
local lines = {} -- { plain, folded, r, g, b }, the oldest first
local found = {} -- the lines holding the words (their numbers), the oldest first
local at = 0 -- the one marked, among found
local query = "" -- folded

-- The lines of a chat window, plain (the colors put by the chat taken away first).
local function Read(frame)
	wipe(lines)
	for _, line in ipairs(U.ChatLines(frame, MOST)) do
		local plain = U.PlainText(ns.Unpainted(line.text)):gsub("||", "|")
		lines[#lines + 1] = { plain = plain, folded = U.Fold(plain), r = line.r, g = line.g, b = line.b }
	end
end

-- Words to show as they are (a bar shown as a bar).
local function Escaped(text) return (text:gsub("|", "||")) end

-- A line with the words found in gold (your name's, Highlight.lua). Found letter by letter (folded each: "foret" finds "Forêt").
local function Marked(plain, words)
	local letters, folded, owner = {}, {}, {}
	for from, letter in plain:gmatch("()(" .. UTF8_LETTER .. ")") do
		letters[#letters + 1] = { from, from + #letter - 1 }
		local fold = U.Fold(letter)
		folded[#folded + 1] = fold
		for _ = 1, #fold do owner[#owner + 1] = #letters end
	end
	folded = table.concat(folded)
	local out, last, start = {}, 1, 1
	while true do
		local from, to = folded:find(words, start, true)
		if not from then break end
		local first, final = letters[owner[from]], letters[owner[to]]
		out[#out + 1] = Escaped(plain:sub(last, first[1] - 1))
		out[#out + 1] = ns.NAMED_COLOR .. Escaped(plain:sub(first[1], final[2])) .. "|r"
		last, start = final[2] + 1, to + 1
	end
	out[#out + 1] = Escaped(plain:sub(last))
	return table.concat(out)
end
ns.SearchMarked = Marked -- (tests)

-- The lines drawn again, the one marked brought into view.
local function Draw()
	local list = window.list
	list:Clear()
	local marked = found[at]
	for index, line in ipairs(lines) do
		local text = (query ~= "" and line.folded:find(query, 1, true)) and Marked(line.plain, query) or Escaped(line.plain)
		if index == marked then text = Skin.GlyphText("chevron", "gold") .. " " .. text end
		list:AddMessage(text, line.r or 1, line.g or 1, line.b or 1)
	end
	if marked and list.SetScrollOffset then
		local shown = list.GetNumVisibleLines and Clean(Safe(list.GetNumVisibleLines, list)) or 10
		list:SetScrollOffset(math.max(0, #lines - marked - math.floor(shown / 2)))
	end
	window.count:Set(query ~= "" and (found[1] and ("%d / %d"):format(at, #found) or L.NOTHING_FOUND) or nil,
		found[1] and "gold" or "grey")
	window.empty:SetShown(lines[1] == nil)
	for _, button in ipairs({ window.older, window.newer }) do button:SetAlpha(found[2] and 1 or 0.4) end
end

-- The words typed: the lines holding them, the newest marked.
local function Search()
	query = U.Fold(strtrim(window.input:GetText() or ""))
	wipe(found)
	if query ~= "" then
		for index, line in ipairs(lines) do
			if line.folded:find(query, 1, true) then found[#found + 1] = index end
		end
	end
	at = #found
	Draw()
end

-- The older one found (step -1) or the newer (step 1), going round.
local function Step(step)
	if not found[1] then return end
	at = (at - 1 + step) % #found + 1
	Draw()
end

local function Make()
	local game = Skin.GameWindows()
	-- (the game look: the name in the game's bar, the words to find in its place; the window as much less tall as they
	-- come higher, the kicker and title 29 under the margin)
	local height = game and HEIGHT - (Skin.Margin() + 8 + 29 + 10 - GAME_TOP) or HEIGHT
	window = Skin.Window({
		name = "WandererChatSearch", title = L.SEARCH_TITLE, settings = "module:chat", help = L.SEARCH_HELP, helpPad = L.SEARCH_HELP_PAD,
		point = { "CENTER", UIParent, "CENTER", 0, 60 }, save = "chatSearch", key = "chatSearch",
		width = WIDTH, height = height, minWidth = 440, minHeight = height - 140, maxWidth = 1100, maxHeight = 900,
		-- (a controller's stick scrolls the lines too, whichever button is chosen)
		pad = { wheel = function(delta) return window.list:Wheel(delta) end },
		Build = function(self)
			local m = self.margin
			self.title:SetPoint("RIGHT", self, "RIGHT", -(m + 60), 0)
			-- The words to find, the count, the older and the newer.
			self.newer = Skin.GlyphButton(self, "down", 14, function()
				return { L.SEARCH_NEWER, U.UsingPad() and L.SEARCH_NEWER_DESC_PAD or L.SEARCH_NEWER_DESC }
			end, function() Step(1) end)
			self.older = Skin.GlyphButton(self, "up", 14, function()
				return { L.SEARCH_OLDER, U.UsingPad() and L.SEARCH_OLDER_DESC_PAD or L.SEARCH_OLDER_DESC }
			end, function() Step(-1) end)
			self.input = Skin.CreateInput(self, "WandererChatSearchInput", QUERY_MOST, {
				hint = L.SEARCH_HINT,
				onChange = Search,
				onEnter = function() Step(IsShiftKeyDown() and 1 or -1) end,
				onEscape = function(input)
					if (input:GetText() or "") ~= "" then return input:SetText("") end
					input:ClearFocus()
					self:Hide()
				end,
			})
			if game then
				self.input:SetPoint("TOPLEFT", self, "TOPLEFT", m, -GAME_TOP)
			else
				self.input:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -10)
			end
			-- (room for the count at its longest, in every language)
			self.count = Skin.Chip(self)
			self.count:Set(L.NOTHING_FOUND, "grey")
			local room = self.count:GetWidth()
			self.count:Set(("%d / %d"):format(MOST, MOST), "gold")
			room = math.ceil(math.max(room, self.count:GetWidth()))
			self.count:Set(nil)
			-- (the game look: the "?", the cog and the cross are on this line, at the right: the count stops before them)
			self.input:SetPoint("RIGHT", self, "RIGHT", -(m + 54 + room + (game and 66 or 0)), 0)
			self.older:SetPoint("LEFT", self.input, "RIGHT", 6, 0)
			self.newer:SetPoint("LEFT", self.older, "RIGHT", 2, 0)
			self.count:SetPoint("LEFT", self.newer, "RIGHT", 6, 0)
			-- The lines, as in the chat, plain (the wheel scrolls); they take all the room the window gives.
			local list = ns.LineList(self, MOST, L.SEARCH_EMPTY)
			list:SetPoint("TOPLEFT", self.input, "BOTTOMLEFT", 0, -10)
			list:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -m, m + 32)
			-- At its foot: the same lines in the copy window.
			self.copy = Skin.SmallButton(self, L.QUIET_COPY, function() W.CopyChat(source) end, L.CHAT_COPY_BUTTON_TIP)
			self.copy:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -m, m)
			if ns.LinesButton then
				self.lines = ns.LinesButton(self, function() return source end)
				self.lines:SetPoint("RIGHT", self.copy, "LEFT", -6, 0)
			end
		end,
		-- (the line marked stays in view once the window is let go)
		Resized = function() if window then Draw() end end,
		Refresh = function() Search() end,
	})
end

-- The search over a chat window's lines (frame: that window, else the tab in view).
function ns.OpenSearch(frame)
	source = type(frame) == "table" and frame or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
	if not window then Make() end
	Read(source)
	window:Open()
	-- (with a controller nothing is typed: the field is not taken)
	if not U.UsingPad() then
		window.input:SetFocus()
		window.input:HighlightText()
	end
end
ns.SearchFound = function() return found, at, lines end -- (tests)
