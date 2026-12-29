local _, ns = ...

-- A page told as a journey, for every module (first made for the ways into the closed places, Adventures): places or subjects on
-- their pictures on the left, by what you can do now; on the right one of them: its banner (a word of its story, what waits at the
-- end), the one thing to do now with its button, then the road, a seal for each step on a line gilded as far as you are.
--   Skin.Picture(owner)            a picture fading into the dark on the owner's left (owner.art, owner:Paint(...))
--   Skin.PictureList(parent, spec) the tiles, under their headings
--   Skin.Story(area)               what is written down a scroller: words, banner, cards, stages, seals
-- They hold no text of their own: every word comes from the module, already in the client's language.

local Skin, U = ns.Skin, ns.Util

local DARK = Skin.Tint({ 0.05, 0.04, 0.03 }, { 0.027, 0.098, 0.106 })
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TILE, SIGN, REWARD = 50, 16, 34
local ART = 0.62 -- (the picture's share of a banner, from its right)

local function Tall(text, least) return math.ceil(U.Measure(text, "GetStringHeight", least or 14)) end

-- A glyph as a sign: what a card's or a seal's "sign" takes, painted on its texture in a role's color.
function Skin.GlyphSign(name, role)
	return function(texture)
		Skin.SetGlyph(texture, name)
		texture:SetVertexColor(Skin.RGB(role))
	end
end

-- (a sign's texture as new before it is painted: the one before may have cut or tinted it)
local function PaintSign(texture, sign)
	texture:SetShown(sign ~= nil)
	if not sign then return end
	texture:SetTexCoord(0, 1, 0, 1)
	texture:SetVertexColor(1, 1, 1)
	texture:SetDesaturated(false)
	sign(texture)
end

-- owner:Paint(art, width, height, far): art: Skin.PlaceArt's place, or a function(texture, aspect) painting something else;
-- far: greyed, not for now. The picture is width wide, on the owner's right.
function Skin.Picture(owner)
	local ground = owner:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(DARK[1], DARK[2], DARK[3], 1)
	owner.art = owner:CreateTexture(nil, "BORDER")
	owner.art:SetPoint("TOPRIGHT", -1, -1)
	owner.art:SetPoint("BOTTOMRIGHT", -1, 1)
	local shade = owner:CreateTexture(nil, "ARTWORK")
	shade:SetAllPoints(owner.art)
	shade:SetColorTexture(1, 1, 1, 1)
	shade:SetGradient("HORIZONTAL", CreateColor(DARK[1], DARK[2], DARK[3], 1), CreateColor(DARK[1], DARK[2], DARK[3], 0.25))
	function owner:Paint(art, width, height, far)
		self.art:SetWidth(math.max(1, math.floor(width)))
		local aspect = width / math.max(1, height)
		self.art:SetTexCoord(0, 1, 0, 1)
		self.art:SetVertexColor(1, 1, 1)
		if type(art) == "function" then
			self.art:Show()
			art(self.art, aspect)
		else Skin.PlaceArt(self.art, art, aspect) end
		self.art:SetDesaturated(far and true or false)
		self.art:SetAlpha(far and 0.5 or 1)
	end
end

-- The tiles ---------------------------------------------------------------------------------------------------------

-- spec: { tile(entry) -> { name, pending (its name not known yet), word, role, art, far, sign (a glyph), signRole, share (0 to 1),
-- tip, right (the right button, or a controller's top one, has something to do here) }, onClick(entry, mouse, tile) }.
--   list:Draw(entries, chosen)  entries: { header = words } or anything of yours; the chosen one lit
--   list:Seek(entry)            moved just enough for it to be seen
-- The list is a Skin.Scroller, placed and sized by its owner.
function Skin.PictureList(parent, spec)
	local list = Skin.Scroller(parent, { inside = true })
	list:EnableMouse(true)
	list.tiles, list.heads, list.used = {}, {}, { tile = 0, head = 0 }
	local waiting = {}
	local function Make()
		local tile = CreateFrame("Button", nil, list.canvas)
		Skin.Picture(tile)
		tile.edges = Skin.Edges(tile, 1, 1, 1, 0.1)
		local hover = tile:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
		tile.name = Skin.Text(tile, "GameFontNormal", "text")
		tile.name:SetPoint("BOTTOMLEFT", tile, "LEFT", 10, 1)
		tile.name:SetPoint("RIGHT", tile, "RIGHT", -24, 0)
		tile.word = Skin.Text(tile, "GameTooltipTextSmall", "soft")
		tile.word:SetPoint("TOPLEFT", tile, "LEFT", 10, -3)
		tile.word:SetPoint("RIGHT", tile, "RIGHT", -8, 0)
		for _, text in ipairs({ tile.name, tile.word }) do
			text:SetJustifyH("LEFT")
			text:SetWordWrap(false)
		end
		tile.sign = Skin.Glyph(tile, "star", 13, "OVERLAY")
		tile.sign:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -7, -7)
		tile.line = Skin.ProgressLine(tile, 3)
		tile.line:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 1, 1)
		tile.line:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
		tile:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		tile:SetScript("OnClick", function(self, mouse)
			if mouse == "RightButton" and not self.said.right then return end
			Skin.Play("mark")
			spec.onClick(self.entry, mouse, self)
		end)
		Skin.Tooltip(tile, function(self)
			local tip = { self.said.name, { self.said.word or "", Skin.RGB("text") } }
			if self.said.tip then tip[#tip + 1] = { self.said.tip, Skin.RGB("gold") } end
			return tip
		end)
		return tile
	end
	function list:Rest()
		for _, text in ipairs(waiting) do Skin.Waiting(text) end
		wipe(waiting)
	end
	function list:Draw(entries, chosen)
		self:Rest()
		local width = math.max(80, self:GetWidth() - Skin.SCROLL_WIDTH - 4)
		local tall = math.floor(TILE * (1 + (math.max(1, Skin.TextScale()) - 1) * 0.8) + 0.5)
		local top, tiles, heads = 0, 0, 0
		for _, entry in ipairs(entries) do
			if entry.header then
				heads = heads + 1
				local head = self.heads[heads] or Skin.Caps(self.canvas, "", "kicker")
				self.heads[heads] = head
				head:SetText(U.Upper(entry.header))
				head:Show()
				if top > 0 then top = top + 10 end
				head:ClearAllPoints()
				head:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 2, -top)
				top = top + Tall(head, 12) + 6
			else
				tiles = tiles + 1
				local tile = self.tiles[tiles] or Make()
				self.tiles[tiles] = tile
				local said, on = spec.tile(entry), entry == chosen
				tile.entry, tile.said, tile.top = entry, said, top
				tile.padFirst, tile.padRight = on or nil, said.right or nil
				tile:SetSize(width, tall)
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -top)
				tile:Paint(said.art, width * 0.66, tall - 2, said.far)
				tile.name:SetText(said.name)
				tile.name:SetTextColor(Skin.RGB(on and "gold" or said.far and "soft" or "text"))
				if said.pending then
					Skin.Waiting(tile.name, said.name)
					waiting[#waiting + 1] = tile.name
				end
				tile.word:SetText(said.word or "")
				tile.word:SetTextColor(Skin.RGB(said.role or "soft"))
				if on then tile.edges.Color(Skin.RGB("gold", 0.9)) else tile.edges.Color(1, 1, 1, 0.1) end
				tile.sign:SetShown(said.sign ~= nil)
				if said.sign then
					Skin.SetGlyph(tile.sign, said.sign)
					tile.sign:SetVertexColor(Skin.RGB(said.signRole or "gold"))
				end
				local share = said.share or 0
				tile.line:SetShown(share > 0)
				tile.line:Set(share)
				tile:Show()
				top = top + tall + 4
			end
		end
		for index = tiles + 1, #self.tiles do self.tiles[index]:Hide() end
		for index = heads + 1, #self.heads do self.heads[index]:Hide() end
		self.used.tile, self.used.head = tiles, heads
		self:SetTotal(top)
	end
	function list:Seek(entry)
		for index = 1, self.used.tile do
			local tile = self.tiles[index]
			if tile.entry == entry then return self:Reveal(tile.top, tile:GetHeight()) end
		end
	end
	return list
end

-- The story -----------------------------------------------------------------------------------------------------------

-- A seal's looks: { its ring's role and strength, its number's and words' role }.
local SEALS = { done = { "good", 0.55, "muted" }, now = { "gold", 1, "gold" }, open = { "gold", 0.45, "text" }, far = { "muted", 0.35, "muted" } }

-- Written from the top each time: story:Begin(), its pieces in order, story:End(). area: a Skin.Scroller of yours. opts: { seal (a
-- seal's size, 24) }. (story.pools, story.used, story.banner: tests)
--   story:Gap(height)
--   story:Words(words, template, role, gap, pending)
--   story:Head(words, gap)       a small heading in capitals
--   story:Banner(spec)           { art, far, name, pending, story, caption, rewards = { reward } }
--     reward: { icon or paint(texture), item (its tooltip the game's), tip, quality, name, pending, words, role, done, run }
--   story:Now(spec)              { caption, name, where, sign(texture), bright, run, tip, buttons = { { words, run, tip } } } (the first in gold)
--   story:Road()                 a line begins at the next seal
--   story:Stage(words, role)     a heading across the road
--   story:Step(spec)             { name, state, number or sign(texture) or face(texture) (it fills the seal), kind (done, now, open, far),
--                                chosen (its details are open), run(self, mouse button), tip, link (an item's: its tooltip the game's) }
--   story:Fold(words, state, run) what is behind you, in one line
--   story:Rest()                 the waiting dots stopped (the page put away)
function Skin.Story(area, opts)
	local SEAL = opts and opts.seal or 24
	local story = { pools = { text = {}, head = {}, now = {}, stage = {}, step = {} }, used = {}, y = 0, wide = 100 }
	local waiting, rails, rail, railCount = {}, {}, nil, 0

	local function Piece(kind, make)
		story.used[kind] = (story.used[kind] or 0) + 1
		local piece = story.pools[kind][story.used[kind]]
		if not piece then
			piece = make()
			story.pools[kind][story.used[kind]] = piece
		end
		piece:Show()
		return piece
	end
	local function Wait(text, words, pending)
		if not pending then return end
		Skin.Waiting(text, words)
		waiting[#waiting + 1] = text
	end
	local function LayRail()
		if not rail then return end
		for key, bottom in pairs({ pale = rail.last or false, gold = rail.gilded or false }) do
			local line = rail[key]
			local shown = bottom and bottom > rail.first
			line:SetShown(shown and true or false)
			if shown then
				line:ClearAllPoints()
				line:SetPoint("TOP", area.canvas, "TOPLEFT", 2 + SEAL / 2, -rail.first)
				line:SetSize(2, bottom - rail.first)
			end
		end
		rail = nil
	end

	function story:Rest()
		for _, text in ipairs(waiting) do Skin.Waiting(text) end
		wipe(waiting)
	end
	function story:Begin()
		self:Rest()
		for kind in pairs(self.pools) do self.used[kind] = 0 end
		self.y, railCount, rail = 0, 0, nil
		self.wide = math.max(120, area:GetWidth() - Skin.SCROLL_WIDTH - 6)
		for _, one in ipairs(rails) do
			one.pale:Hide()
			one.gold:Hide()
		end
		self.told = false
	end
	function story:End()
		LayRail()
		for kind, pool in pairs(self.pools) do
			for index = self.used[kind] + 1, #pool do pool[index]:Hide() end
		end
		if self.banner and not self.told then self.banner:Hide() end
		area:SetTotal(self.y + 6)
	end
	function story:Gap(height) self.y = self.y + height end

	function story:Words(words, template, role, gap, pending)
		local text = Piece("text", function()
			local made = Skin.Text(area.canvas, "GameTooltipText", "text")
			made:SetJustifyH("LEFT")
			made:SetWordWrap(true)
			return made
		end)
		text:SetFontObject(Skin.FontFor(template or "GameTooltipText"))
		text:SetTextColor(Skin.RGB(role or "text"))
		self.y = self.y + (gap or 0)
		text:ClearAllPoints()
		text:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -self.y)
		text:SetWidth(self.wide)
		text:SetText(words)
		self.y = self.y + Tall(text)
		Wait(text, words, pending)
		return text
	end
	function story:Head(words, gap)
		local head = Piece("head", function() return Skin.Caps(area.canvas, "", "kicker") end)
		head:SetText(U.Upper(words))
		self.y = self.y + (gap or 14)
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 2, -self.y)
		self.y = self.y + Tall(head, 12) + 6
	end

	-- The banner --------------------------------------------------------------------------------------------------
	local function MakeBanner()
		local banner = CreateFrame("Frame", nil, area.canvas)
		banner:SetPoint("TOPLEFT")
		Skin.Picture(banner)
		Skin.Edges(banner, Skin.RGB("gold", 0.45))
		banner.name = Skin.Text(banner, "GameFontNormalHuge", "gold")
		banner.name:SetPoint("TOPLEFT", 16, -14)
		banner.story = Skin.Text(banner, "GameTooltipText", "text")
		banner.story:SetPoint("TOPLEFT", banner.name, "BOTTOMLEFT", 0, -6)
		banner.caption = Skin.Caps(banner, "", "kicker")
		for _, text in ipairs({ banner.name, banner.story }) do
			text:SetJustifyH("LEFT")
			text:SetWordWrap(true)
		end
		banner.rewards = {}
		story.banner = banner
		return banner
	end
	local function Reward(index)
		local banner = story.banner
		local reward = banner.rewards[index]
		if reward then return reward end
		reward = Skin.Icon(banner, REWARD)
		reward:EnableMouse(true)
		reward.padTip = true
		reward.name = Skin.Text(reward, "GameFontNormal", "text")
		reward.name:SetPoint("BOTTOMLEFT", reward, "RIGHT", 9, 1)
		reward.name:SetJustifyH("LEFT")
		reward.name:SetWordWrap(false)
		reward.state = Skin.Text(reward, "GameTooltipTextSmall", "soft")
		reward.state:SetPoint("TOPLEFT", reward, "RIGHT", 9, -2)
		reward.state:SetJustifyH("LEFT")
		Skin.ItemTooltip(reward, function(self) return self.item end, "ANCHOR_RIGHT")
		Skin.Tooltip(reward, function(self) return not self.item and self.tip or nil end)
		reward:SetScript("OnMouseUp", function(self) if self.run then self.run() end end)
		banner.rewards[index] = reward
		return reward
	end
	function story:Banner(spec)
		local banner, wide = self.banner or MakeBanner(), self.wide
		self.told = true
		banner.name:SetWidth(wide - 32)
		banner.name:SetText(spec.name)
		Wait(banner.name, spec.name, spec.pending)
		banner.story:SetWidth(math.floor(wide * 0.66))
		banner.story:SetText(spec.story or "")
		local top = 14 + Tall(banner.name, 26) + (spec.story and 6 + Tall(banner.story) or 0) + 14
		local rewards = spec.rewards or {}
		banner.caption:SetShown(rewards[1] ~= nil and spec.caption ~= nil)
		if banner.caption:IsShown() then
			banner.caption:SetText(U.Upper(spec.caption))
			banner.caption:ClearAllPoints()
			banner.caption:SetPoint("TOPLEFT", 16, -top)
			top = top + Tall(banner.caption, 12) + 6
		end
		for index, one in ipairs(rewards) do
			local reward = Reward(index)
			reward.item, reward.tip, reward.run = one.item, one.tip, one.run
			reward:Set(one.icon or WHITE, one.quality)
			if one.paint then one.paint(reward.texture) end
			reward.texture:SetDesaturated(one.done == false)
			reward.name:SetWidth(math.max(60, wide - REWARD - 50))
			reward.name:SetText(one.name)
			Wait(reward.name, one.name, one.pending)
			reward.state:SetWidth(math.max(60, wide - REWARD - 50))
			reward.state:SetText(one.words or "")
			reward.state:SetTextColor(Skin.RGB(one.role or "soft"))
			reward:ClearAllPoints()
			reward:SetPoint("TOPLEFT", 16, -top)
			reward:Show()
			top = top + math.max(REWARD, Tall(reward.name) + Tall(reward.state, 12) + 4) + 8
		end
		for index = #rewards + 1, #banner.rewards do banner.rewards[index]:Hide() end
		local height = top + (rewards[1] and 6 or 0)
		banner:SetSize(wide, height)
		banner:Paint(spec.art, wide * ART, height - 2, spec.far)
		banner:Show()
		self.y = height
		return banner
	end

	-- What to do now -----------------------------------------------------------------------------------------------
	local function MakeNow()
		local card = CreateFrame("Button", nil, area.canvas)
		card.ground = card:CreateTexture(nil, "BACKGROUND")
		card.ground:SetAllPoints()
		card.edges = Skin.Edges(card, Skin.RGB("gold", 0.5))
		card.sign = card:CreateTexture(nil, "ARTWORK")
		card.sign:SetSize(28, 28)
		card.sign:SetPoint("TOPLEFT", 14, -16)
		card.caption = Skin.Caps(card, "", "kicker")
		card.caption:SetPoint("TOPLEFT", 56, -12)
		card.name = Skin.Text(card, "GameFontNormalLarge", "gold")
		card.name:SetPoint("TOPLEFT", card.caption, "BOTTOMLEFT", 0, -4)
		card.where = Skin.Text(card, "GameTooltipText", "soft")
		card.where:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
		for _, text in ipairs({ card.name, card.where }) do
			text:SetJustifyH("LEFT")
			text:SetWordWrap(true)
		end
		card.go = Skin.Button(card, "", function(self) if self.run then self.run() end end, "main", 150)
		Skin.Tooltip(card.go, function(self) return self.tip end)
		card.others = {}
		card:SetScript("OnClick", function(self)
			Skin.Play("click")
			if self.run then self.run() end
		end)
		Skin.Tooltip(card, function(self) return self.tip end)
		return card
	end
	local function Other(card, index)
		local button = card.others[index]
		if not button then
			button = Skin.SmallButton(card, "", function(self) if self.run then self.run() end end, nil, card.go:GetHeight())
			Skin.Tooltip(button, function(self) return self.tip end)
			card.others[index] = button
		end
		return button
	end
	function story:Now(spec)
		local card, bright, inner = Piece("now", MakeNow), spec.bright, self.wide - 56 - 14
		card.run, card.tip = spec.run, spec.tip
		card:SetEnabled(spec.run ~= nil)
		card.ground:SetColorTexture(Skin.RGB(bright and "gold" or "text", bright and 0.11 or 0.04))
		card.edges.Color(Skin.RGB(bright and "gold" or "text", bright and 0.55 or 0.15))
		card.caption:SetText(U.Upper(spec.caption))
		card.name:SetWidth(inner)
		card.name:SetText(spec.name)
		card.name:SetTextColor(Skin.RGB(bright and "gold" or "text"))
		card.where:SetWidth(inner)
		card.where:SetText(spec.where or "")
		PaintSign(card.sign, spec.sign)
		local top = 12 + Tall(card.caption, 12) + 4 + Tall(card.name, 16) + 3 + (spec.where and Tall(card.where) or 0) + 10
		-- (the first button in gold; the others quiet beside it)
		local main, pieces, count = spec.buttons and spec.buttons[1], { card.go }, 0
		card.go:SetShown(main and not main.quiet and true or false)
		for index, one in ipairs(spec.buttons or {}) do
			local button = card.go
			if index > 1 or one.quiet then
				count = count + 1
				button = Other(card, count)
				button:Show()
				pieces[#pieces + 1] = button
			end
			button:SetText(one[1])
			button.run, button.tip = one[2], one[3]
			button:Fit()
		end
		for index = count + 1, #card.others do card.others[index]:Hide() end
		local row = Skin.Flow(card, pieces, 56, top, inner, 8, 6)
		self.y = self.y + 10
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -self.y)
		card:SetSize(self.wide, top + row + (row > 0 and 12 or 2))
		self.y = self.y + card:GetHeight()
		return card
	end

	-- The road -----------------------------------------------------------------------------------------------------
	function story:Road()
		LayRail()
		railCount = railCount + 1
		if not rails[railCount] then
			local made = { pale = area.canvas:CreateTexture(nil, "BACKGROUND", nil, 1), gold = area.canvas:CreateTexture(nil, "BACKGROUND", nil, 2) }
			made.pale:SetColorTexture(1, 1, 1, 0.14)
			made.gold:SetColorTexture(Skin.RGB("gold", 0.75))
			rails[railCount] = made
		end
		rail = rails[railCount]
		rail.first, rail.last, rail.gilded = nil, nil, nil
		self.y = self.y + 12
	end
	function story:Stage(words, role)
		local head = Piece("stage", function()
			local made = CreateFrame("Frame", nil, area.canvas)
			made.text = Skin.Text(made, "GameFontNormal", "text")
			made.text:SetPoint("LEFT", SEAL + 18, 0)
			made.rule = made:CreateTexture(nil, "ARTWORK")
			made.rule:SetHeight(1)
			made.rule:SetPoint("LEFT", made.text, "RIGHT", 10, 0)
			made.rule:SetPoint("RIGHT")
			return made
		end)
		head.text:SetText(words)
		head.text:SetTextColor(Skin.RGB(role or "kicker"))
		head.rule:SetColorTexture(Skin.RGB(role or "kicker", 0.3))
		self.y = self.y + 8
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -self.y)
		head:SetSize(self.wide, Tall(head.text) + 6)
		self.y = self.y + head:GetHeight() + 2
	end
	local function MakeStep()
		local row = CreateFrame("Button", nil, area.canvas)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row.ground = row:CreateTexture(nil, "BACKGROUND")
		row.ground:SetPoint("TOPLEFT", SEAL + 10, 0)
		row.ground:SetPoint("BOTTOMRIGHT")
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints(row.ground)
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
		-- (the one whose details are open: a mark on its left, a lighter ground)
		row.chosen = row:CreateTexture(nil, "BORDER")
		row.chosen:SetPoint("TOPLEFT", row.ground, "TOPLEFT")
		row.chosen:SetPoint("BOTTOMLEFT", row.ground, "BOTTOMLEFT")
		row.chosen:SetWidth(2)
		row.chosen:SetColorTexture(Skin.RGB("gold"))
		row.seal = Skin.RoundPortrait(row, SEAL)
		row.seal:SetPoint("LEFT", 2, 0)
		row.number = Skin.Text(row, "GameTooltipTextSmall", "text")
		row.number:SetDrawLayer("OVERLAY")
		row.number:SetPoint("CENTER", row.seal, "CENTER")
		row.sign = row:CreateTexture(nil, "OVERLAY")
		row.sign:SetSize(SIGN, SIGN)
		row.sign:SetPoint("CENTER", row.seal, "CENTER")
		row.name = Skin.Text(row, "GameTooltipText", "text")
		row.name:SetPoint("LEFT", row.ground, "LEFT", 8, 0)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(true)
		row.state = Skin.Text(row, "GameTooltipTextSmall", "muted")
		row.state:SetPoint("RIGHT", -8, 0)
		row:SetScript("OnClick", function(self, button)
			if not self.run then return end
			Skin.Play("click")
			self.run(self, button)
		end)
		Skin.ItemTooltip(row, function(self) return self.link end, "ANCHOR_RIGHT")
		Skin.Tooltip(row, function(self) return not self.link and self.tip or nil end)
		return row
	end
	function story:Step(spec)
		if not rail then self:Road() end
		local row, look = Piece("step", MakeStep), SEALS[spec.kind]
		row.run, row.tip, row.link, row.kind = spec.run, spec.tip, spec.link, spec.kind
		row.current = spec.kind == "now"
		row.padFirst, row.padRight = row.current or nil, spec.padRight
		row.seal:SetTexCoord(0, 1, 0, 1)
		row.seal:SetDesaturated(false)
		if spec.face then
			row.seal:SetVertexColor(1, 1, 1)
			spec.face(row.seal)
			if spec.kind == "far" then
				row.seal:SetDesaturated(true)
				row.seal:SetVertexColor(0.65, 0.65, 0.65)
			end
		else
			row.seal:SetTexture(WHITE)
			row.seal:SetVertexColor(DARK[1], DARK[2], DARK[3])
		end
		row.seal.ring:SetVertexColor(Skin.RGB(look[1], look[2]))
		row.number:SetText(not (spec.sign or spec.face) and spec.number or "")
		row.number:SetTextColor(Skin.RGB(look[3]))
		PaintSign(row.sign, spec.sign)
		row.ground:SetColorTexture(Skin.RGB("gold", (row.current and 0.12 or 0) + (spec.chosen and 0.08 or 0)))
		row.chosen:SetShown(spec.chosen and true or false)
		row.state:SetText(spec.state or "")
		row.state:SetTextColor(Skin.RGB(spec.stateRole or row.current and "gold" or "muted"))
		local room = self.wide - SEAL - 26 - (spec.state and U.Measure(row.state, "GetStringWidth", 60) + 14 or 0)
		row.name:SetWidth(math.max(80, room))
		row.name:SetText(spec.name)
		row.name:SetTextColor(Skin.RGB(spec.role or look[3]))
		local height = math.max(SEAL + 6, Tall(row.name) + 10)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -self.y)
		row:SetSize(self.wide, height)
		row.top = self.y
		-- (the line from the first seal to the last, gilded as far as you are)
		rail.first = rail.first or self.y + height / 2
		rail.last = self.y + height / 2
		if spec.kind == "done" or spec.kind == "now" then rail.gilded = rail.last end
		self.y = self.y + height + 2
		return row
	end
	local CHECK = Skin.GlyphSign("check", "good")
	function story:Fold(words, state, run) return self:Step({ name = words, sign = CHECK, kind = "done", state = state, run = run }) end
	return story
end
