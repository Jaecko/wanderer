local _, ns = ...

-- The search of a window (the merchants' rare stock, the fishing book): a word typed keeps the cards whose item, place or
-- merchant holds it; items the game has not named yet are asked for, and the window drawn again once they are there.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local LOADS = 20 -- (redraws spent waiting for names, a quarter of a second each)

-- page(): the window (ns.Journey); hint: the field's words; others(offer): what else is searched, words or nil each.
-- search:Tool(panel) (the field), search:Keep(list) -> the cards kept, true once they are to be shown; search.active(): something typed.
function ns.CardSearch(page, hint, others)
	local search = {}
	local query, folded, loads = "", "", 0
	search.redraw = U.Debounce(0.25, function() if page() then page():Draw() end end)
	function search.active() return folded ~= "" end
	function search.Tool(_, panel)
		local field = Skin.CreateInput(panel, nil, 40, { hint = hint, onChange = function(self)
			local typed = (self:GetText() or ""):match("^%s*(.-)%s*$")
			if typed == query then return end
			query, folded, loads = typed, U.Fold(typed), 0
			page():Reset()
			page():Draw()
		end })
		field:SetWidth(210)
		return field
	end
	function search.Keep(_, list)
		if folded == "" then return list, true end
		local kept, unknown = {}, 0
		for _, offer in ipairs(list) do
			local name = U.ItemName(offer.id)
			if not name then
				unknown = unknown + 1
				name = U.ItemLabel(offer.id, search.redraw) -- (asked: drawn again once it is there)
			end
			local found = U.Matches(name, folded, true)
			for _, words in ipairs(others(offer)) do found = found or U.Matches(words, folded, true) end
			if found then kept[#kept + 1] = offer end
		end
		-- (nothing yet, and names still on their way: a moment more)
		local ready = kept[1] ~= nil or unknown == 0 or loads >= LOADS
		if not ready then
			loads = loads + 1
			search.redraw()
		end
		return kept, ready
	end
	return search
end

-- The page of the two windows told as a journey (the fishing book, the merchants' rare stock): a heading that answers what you come for,
-- tabs, a search, and under them what the kit's story writes (Skin.Story), beside a list on pictures when there are many places.
-- spec: { window (Skin.Window's: name, title, settings, help, helpPad, save, key), tool(window) (the search), tile(entry) and
--   pick(entry) (the list's), choose(key) (a tab clicked), onShow, onHide, read() -> { head, tabs = { { key, words } }, chosen, foot,
--   entries (nil: no list), picked (the entry lit), draw(story, page) } }.
-- page:Piece(kind, make): a piece of its own drawn in the story, used again; page:Used(kind) those shown.
local WIDTH, HEIGHT, LEAST_W, LEAST_H = 820, 640, 680, 460
local TOOL_W, LIST_LEAST, LIST_MOST, BETWEEN = 210, 200, 300, 12

function ns.Journey(spec)
	local page = { pools = {}, used = {} }
	local drawing, shownTab, shownEntry = false, nil, nil

	function page:Piece(kind, make)
		local pool = self.pools[kind] or {}
		self.pools[kind] = pool
		self.used[kind] = (self.used[kind] or 0) + 1
		local piece = pool[self.used[kind]]
		if not piece then
			piece = make(self.area.canvas)
			pool[self.used[kind]] = piece
		end
		piece:Show()
		return piece
	end
	function page:Used(kind)
		local list = {}
		for index = 1, self.used[kind] or 0 do list[index] = self.pools[kind][index] end
		return list
	end

	function page:Draw()
		local window = self.window
		if drawing or not (window and window:IsShown() and window.laidW) then return end
		drawing = true
		local state = spec.read()
		self.state = state
		local margin = Skin.Margin() + 8
		local width, height = window.laidW, window.laidH
		local room, y = width - 2 * margin, Skin.GameWindows() and 34 or math.max(60, window.bodyTop or 0)
		local head = self.heading
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
		head:SetWidth(room - (self.tool and TOOL_W + BETWEEN or 0))
		head:SetText(state.head or "")
		if self.tool then
			self.tool:ClearAllPoints()
			self.tool:SetPoint("TOPRIGHT", window, "TOPRIGHT", -margin, -y)
		end
		y = y + math.max(24, math.ceil(U.Measure(head, "GetStringHeight", 20))) + 6
		local tabs = self.tabs
		tabs.fit = room
		tabs:SetList(state.tabs)
		tabs:Select(state.chosen)
		tabs:ClearAllPoints()
		tabs:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
		y = y + 30
		self.rule:ClearAllPoints()
		self.rule:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
		self.rule:SetPoint("TOPRIGHT", window, "TOPRIGHT", -margin, -y)
		y = y + BETWEEN
		local foot, bottom = self.foot, margin
		foot:SetShown((state.foot or "") ~= "")
		if foot:IsShown() then
			foot:ClearAllPoints()
			foot:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", margin, margin)
			foot:SetWidth(room - 20)
			foot:SetText(state.foot)
			bottom = bottom + math.ceil(U.Measure(foot, "GetStringHeight", 14)) + 8
		end
		local tall, left = math.max(60, height - y - bottom), 0
		local list, entries = self.list, state.entries
		-- (its holder hidden with it: its scroll bar is its sibling)
		self.side:SetShown(entries ~= nil)
		if entries then
			left = math.max(LIST_LEAST, math.min(LIST_MOST, math.floor(room * 0.3)))
			list:ClearAllPoints()
			list:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
			list:SetSize(left, tall)
			list:Draw(entries, state.picked)
			left = left + BETWEEN
		else list:Rest() end
		local area, story = self.area, self.story
		area:ClearAllPoints()
		area:SetPoint("TOPLEFT", window, "TOPLEFT", margin + left, -y)
		area:SetSize(room - left, tall)
		-- (another page or another subject: read from its top)
		if state.chosen ~= shownTab or state.picked ~= shownEntry then area:ScrollTo(0) end
		shownTab, shownEntry = state.chosen, state.picked
		for kind in pairs(self.pools) do self.used[kind] = 0 end
		story:Begin()
		state.draw(story, self)
		story:End()
		for kind, pool in pairs(self.pools) do
			for index = (self.used[kind] or 0) + 1, #pool do pool[index]:Hide() end
		end
		drawing = false
	end

	local function Build(window)
		page.window = window
		page.heading = Skin.Text(window, "GameFontNormalHuge", "gold")
		page.heading:SetJustifyH("LEFT")
		page.heading:SetWordWrap(true)
		page.tool = spec.tool and spec.tool(window)
		page.tabs = Skin.Tabs(window, {}, function(key)
			spec.choose(key)
			page:Draw()
		end)
		page.rule = Skin.Rule(window, false, 0.14)
		page.foot = Skin.Text(window, "GameTooltipTextSmall", "muted")
		page.foot:SetJustifyH("LEFT")
		page.foot:SetWordWrap(true)
		page.side = CreateFrame("Frame", nil, window)
		page.side:SetAllPoints()
		page.list = Skin.PictureList(page.side, { tile = function(entry) return spec.tile(entry) end, onClick = function(entry)
			spec.pick(entry)
			page:Draw()
		end })
		page.area = Skin.Scroller(window, { inside = true })
		page.area:EnableMouse(true)
		page.area.padTip = true
		page.story = Skin.Story(page.area)
	end
	function page:Reset()
		shownTab, shownEntry = nil, nil
		if self.area then self.area:ScrollTo(0) end
	end
	function page:Open()
		if not self.window then
			local window = { point = { "CENTER", UIParent, "CENTER", 0, 20 }, width = WIDTH, height = HEIGHT, minWidth = LEAST_W,
				minHeight = LEAST_H, maxWidth = 1300, maxHeight = 1100, Build = Build,
				Layout = function(frame, width, height)
					frame.laidW, frame.laidH = width, height
					page:Draw()
				end, Refresh = function() page:Draw() end }
			for key, value in pairs(spec.window) do window[key] = value end
			Skin.Window(window)
			self.window:HookScript("OnShow", function()
				-- (a drawing cut short by an error never freezes the page: opened again, it draws again)
				drawing = false
				if spec.onShow then spec.onShow() end
				page:Draw()
			end)
			self.window:HookScript("OnHide", function()
				page.story:Rest()
				page.list:Rest()
				if spec.onHide then spec.onHide() end
			end)
		end
		self.window:Open()
	end
	function page:Close() if self.window then self.window:Hide() end end
	return page
end
