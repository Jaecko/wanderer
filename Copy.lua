local _, ns = ...
local L = ns.L

-- Copy the chat: the game's chat can't be selected. This window shows the
-- last lines of the chat tab in view (or of the tab whose copy button was
-- clicked) as plain text (no colors, icons or link codes), already selected:
-- Ctrl+C copies them. Opened from the chat's copy button, Wanderer's menu or
-- /wanderer copy; Escape closes it. Lines the game keeps secret are left
-- out.

local U = ns.Util

local WIDTH, HEIGHT = 620, 420
local MAX_LINES = 300

local window, box, scroll, hint

local function ChatLines(frame)
	local lines = U.ChatLines(frame or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME or ChatFrame1, MAX_LINES)
	for index, line in ipairs(lines) do lines[index] = U.PlainText(line.text) end
	return lines
end

-- A box of words to select and copy, that scrolls, in a window (this one, the errors'): its area and the box. Escape closes
-- the window. Placed by its owner; the box as wide as the area.
function ns.CopyArea(owner, name)
	local made
	local area = ns.Skin.Scroller(owner, { name = name .. "Scroll", wheel = owner, page = function(parent)
		made = CreateFrame("EditBox", name .. "Box", parent)
		made:SetMultiLine(true)
		made:SetAutoFocus(false)
		made:SetFontObject(ns.Skin.FontFor("ChatFontNormal"))
		made:SetScript("OnEscapePressed", function() owner:Hide() end)
		return made
	end })
	return area, made
end

local function Build(self)
	local Skin = ns.Skin
	window = self
	local margin = window.margin
	local title = window.title
	title:SetPoint("RIGHT", window, "RIGHT", -36, 0)
	hint = Skin.Text(window, "GameTooltipTextSmall", "muted")
	if Skin.GameWindows() then
		-- (the game look: the title in the game's bar, the hint in its place)
		hint:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -8)
	else
		hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
	end
	hint:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
	hint:SetText(L.COPY_HINT)
	scroll, box = ns.CopyArea(window, "WandererCopy")
	scroll:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -8)
	scroll:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -margin - Skin.SCROLL_WIDTH - 4, margin)
end

-- The text takes the width the window leaves it (the lines wrap again), the scroll bar follows.
local function Layout(self, width)
	box:SetWidth(width - 2 * self.margin - ns.Skin.SCROLL_WIDTH - 4)
	scroll:ScrollTo(scroll.offset)
end

local function CreateWindow()
	ns.Skin.Window({ name = "WandererCopy", kind = "dialog", title = L.COPY_TITLE, key = "copy", width = WIDTH, height = HEIGHT,
		minWidth = 380, minHeight = 240, maxWidth = 1300, maxHeight = 900,
		sounds = { "IG_CHARACTER_INFO_OPEN", "IG_CHARACTER_INFO_CLOSE" },
		-- (a controller's right stick: nothing to choose in here, the window's own wheel)
		pad = { wheel = function(delta)
			scroll:Wheel(delta)
			return true
		end },
		Build = Build, Layout = Layout })
end

function ns.CopyChat(frame)
	if not window then CreateWindow() end
	box:SetText(table.concat(ChatLines(type(frame) == "table" and frame or nil), "\n"))
	window:Show()
	scroll:ScrollTo(0)
	-- (with a controller nothing is typed: no focus taken, the hint says copying needs a keyboard)
	hint:SetText(U.UsingPad() and L.COPY_HINT_PAD or L.COPY_HINT)
	if not U.UsingPad() then box:SetFocus() end
	box:HighlightText()
end
