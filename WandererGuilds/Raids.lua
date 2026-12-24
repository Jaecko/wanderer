local _, ns = ...
local L = ns.L

-- Two pages fed by the guild's sharing (Share.lua).
-- Raids: on the left your own raid profile: "I want to raid" (off at first), your roles, and only when you want to raid,
--   the hours of the week you can (a grid, a click per hour, a day or an hour for all days at once). On the right the
--   members who want to raid: roles, gear level, attunements, and the hours most of them can.
-- Bank: the guild bank as a member saw it last (who, when), searched; only for a rank at least as high as theirs.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local DAYS, HOURS = 7, 24
local CELL_W, CELL_H, CELL_GAP = 13, 15, 1
local LEFT_W = 24 * (CELL_W + CELL_GAP) + 40

local raidsPage, raidList, bankPage, bankList, bankSearch
local bankQuery = ""

local function Settings() return ns.Settings() end

-- Words -------------------------------------------------------------------------------------------------------------------

local ROLE_WORDS = { T = "ROLE_TANK", H = "ROLE_HEAL", D = "ROLE_DAMAGE" }
function ns.RolesText(roles)
	local out = {}
	for letter in (roles or ""):gmatch("[THD]") do out[#out + 1] = L[ROLE_WORDS[letter]] end
	return out[1] and table.concat(out, ", ") or nil
end

-- An item's name (the kit's U.ItemLabel: asked of the game when unknown, the pages drawn again as it comes).
function ns.ItemName(id)
	local name, known = U.ItemLabel(id, ns.DrawSoon)
	return known and name or nil
end

-- Talents shared ("Feral:31;Restoration:20"): "Feral 31 / Restoration 20".
function ns.SpecText(spec)
	if type(spec) ~= "string" then return nil end
	local out = {}
	for name, points in spec:gmatch("([^:;]+):(%d+)") do out[#out + 1] = name .. " " .. points end
	return out[1] and table.concat(out, " / ") or nil
end

-- An attunement said ("mc": Molten Core), nil for one this version does not know.
local ATTUNE_WORDS = { mc = "ATTUNE_MC", bwl = "ATTUNE_BWL" }
function ns.AttuneWord(key) return ATTUNE_WORDS[key] and L[ATTUNE_WORDS[key]] or nil end

-- The way to the switch of the sharing, where a page is empty without it.
local function ShareButton(page)
	return Skin.SmallButton(page, L.SECTION_SHARE .. "...", function() W.OpenOptions("module:guild#GUILD_SHARE") end, L.SHARE_DESC)
end

-- Keys and attunements said: item names (as the game knows them), then attunements.
function ns.KeysText(card)
	local out = {}
	for _, id in ipairs(card.keys or {}) do
		local name = ns.ItemName(id)
		if name then out[#out + 1] = name end
	end
	for _, key in ipairs(card.att or {}) do out[#out + 1] = ns.AttuneWord(key) end
	return out[1] and table.concat(out, ", ") or nil
end

-- Raids --------------------------------------------------------------------------------------------------------------------

local function Grid()
	local settings = Settings()
	return settings and type(settings.grid) == "string" and #settings.grid == 42 and settings.grid or ("0"):rep(42)
end
local function SetGrid(grid)
	W.ChangeEverywhere(function() if Settings() then Settings().grid = grid end end)
	ns.CardChanged()
	ns.DrawSoon()
end

-- The hours most raiders can: { day, hour, count }, the best first.
local function BestHours(raiders)
	local out = {}
	for day = 1, DAYS do
		for hour = 0, HOURS - 1 do
			local count = 0
			for _, raider in ipairs(raiders) do
				if ns.GridHas(raider.card.grid, day, hour) then count = count + 1 end
			end
			if count > 0 then out[#out + 1] = { day = day, hour = hour, count = count } end
		end
	end
	table.sort(out, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		if a.day ~= b.day then return a.day < b.day end
		return a.hour < b.hour
	end)
	return out
end

local raidEntries = {}
local function DrawRaids()
	if not raidsPage then return end
	local page = raidsPage
	local settings = Settings() or {}
	local sharing = ns.Sharing()
	page.raid:Refresh()
	for _, check in pairs(page.roles) do check:Refresh() end
	local raid = settings.raid and true or false
	page.gridTitle:SetShown(raid)
	page.grid:SetShown(raid)
	-- (sharing off: the members' side has nothing to say, but how to turn it on)
	page.off:SetShown(not sharing)
	page.share:SetShown(not sharing)
	for _, piece in ipairs({ page.listTitle, page.best, raidList }) do piece:SetShown(sharing) end
	if raid then
		local grid = Grid()
		for day = 1, DAYS do
			for hour = 0, HOURS - 1 do
				local cell = page.cells[day][hour]
				local on = ns.GridHas(grid, day, hour)
				cell.ground:SetColorTexture(Skin.RGB(on and "gold" or "label", on and 0.85 or 0.12))
			end
		end
	end
	-- The raiders.
	raidEntries = ns.Raiders()
	local offset = raidList:Clamp(#raidEntries)
	for index, row in ipairs(raidList.rows) do
		local item = raidEntries[offset + index]
		if item then
			local member, card = item.member, item.card
			local keys = ns.KeysText(card)
			row:Fill({ name = member.name, color = { U.ClassRGB(member.class) }, member = member,
				tip = { member.name, { ns.RolesText(card.roles) or L.NO_ROLES, Skin.RGB("soft") }, { ns.SpecText(card.spec) or "", Skin.RGB("soft") },
					keys and { keys, Skin.RGB("soft") } or nil } }, false,
				{ roles = Skin.Colorize(ns.RolesText(card.roles) or "", "soft"), level = Skin.Colorize(card.ilvl and tostring(card.ilvl) or "", "label") },
				item.mine and L.YOU or nil, "gold")
		else
			row:Fill(nil)
		end
	end
	raidList.empty:SetText(L.RAIDERS_NONE)
	-- (members asked for their cards, their answers on the way: the loading screen, not "nobody")
	local waiting = raidEntries[1] == nil and sharing and ns.ShareWaiting("C")
	raidList.empty:SetShown(raidEntries[1] == nil and not waiting)
	if waiting then raidList.loading:Start(L.LOADING_SHARES) else raidList.loading:Stop() end
	local best = BestHours(raidEntries)
	local words = {}
	for at = 1, math.min(3, #best) do
		words[#words + 1] = L.BEST_SLOT:format(L["DAY_" .. best[at].day], best[at].hour, best[at].count)
	end
	-- (a line kept while the answers come: the list under it does not jump)
	page.best:SetText(words[1] and (L.BEST_SLOTS .. " " .. table.concat(words, "   ")) or waiting and " " or Skin.Colorize(L.BEST_NONE, "muted"))
end

local function Cell(parent, day, hour)
	local cell = CreateFrame("Button", nil, parent)
	cell:SetSize(CELL_W, CELL_H)
	cell:SetPoint("TOPLEFT", parent, "TOPLEFT", 40 + hour * (CELL_W + CELL_GAP), -16 - (day - 1) * (CELL_H + CELL_GAP))
	cell.ground = cell:CreateTexture(nil, "BACKGROUND")
	cell.ground:SetAllPoints()
	cell:SetScript("OnClick", function()
		Skin.Play("click")
		SetGrid(ns.GridSet(Grid(), day, hour, not ns.GridHas(Grid(), day, hour)))
	end)
	Skin.Tooltip(cell, function() return L.CELL_TIP:format(L["DAY_" .. day], hour, hour + 1) end)
	return cell
end

-- A whole day, or an hour of every day: on when any was off, else off.
local function Toggle(days, hours)
	local grid, any = Grid(), false
	for _, day in ipairs(days) do for _, hour in ipairs(hours) do if not ns.GridHas(grid, day, hour) then any = true end end end
	for _, day in ipairs(days) do for _, hour in ipairs(hours) do grid = ns.GridSet(grid, day, hour, any) end end
	SetGrid(grid)
end

function ns.BuildRaids(page)
	raidsPage = page
	page.title = Skin.Caps(page, L.SECTION_MY_RAIDS, "kicker")
	page.title:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.raid = Skin.Check(page, L.WANT_RAIDS, function() return Settings() and Settings().raid end, function(on)
		W.ChangeEverywhere(function() if Settings() then Settings().raid = on and true or false end end)
		ns.CardChanged()
		ns.DrawSoon()
	end, L.WANT_RAIDS_TIP)
	page.raid:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	page.roles = {}
	local previous
	for _, letter in ipairs({ "T", "H", "D" }) do
		local check = Skin.Check(page, L[ROLE_WORDS[letter]], function()
			return Settings() and (Settings().roles or ""):find(letter, 1, true) ~= nil
		end, function(on)
			W.ChangeEverywhere(function()
				local settings = Settings()
				if not settings then return end
				local roles = (settings.roles or ""):gsub(letter, "")
				settings.roles = on and (roles .. letter) or roles
			end)
			ns.CardChanged()
			ns.DrawSoon()
		end, L.ROLES_TIP)
		check:SetPoint("TOPLEFT", previous or page.raid, previous and "TOPRIGHT" or "BOTTOMLEFT", previous and 18 or 0, previous and 0 or -10)
		page.roles[letter] = check
		previous = check
	end
	page.gridTitle = Skin.Caps(page, L.SECTION_HOURS_FREE, "kicker")
	page.gridTitle:SetPoint("TOPLEFT", page.roles.T, "BOTTOMLEFT", 0, -16)
	page.grid = CreateFrame("Frame", nil, page)
	page.grid:SetPoint("TOPLEFT", page.gridTitle, "BOTTOMLEFT", 0, -6)
	page.grid:SetSize(LEFT_W, 16 + DAYS * (CELL_H + CELL_GAP))
	page.cells = {}
	for day = 1, DAYS do
		page.cells[day] = {}
		local label = Skin.SmallButton(page.grid, L["DAY_" .. day], function() Toggle({ day }, { 18, 19, 20, 21, 22, 23 }) end, L.DAY_TIP, CELL_H)
		label:SetPoint("TOPLEFT", page.grid, "TOPLEFT", 0, -16 - (day - 1) * (CELL_H + CELL_GAP))
		label:SetWidth(36)
		for hour = 0, HOURS - 1 do page.cells[day][hour] = Cell(page.grid, day, hour) end
	end
	for hour = 0, HOURS - 1, 3 do
		local head = Skin.SmallButton(page.grid, L.HOUR_SHORT:format(hour), function()
			local days = {}
			for day = 1, DAYS do days[#days + 1] = day end
			Toggle(days, { hour })
		end, L.HOUR_TIP, 14)
		-- (three hours wide: the cells under it)
		head:SetWidth(3 * (CELL_W + CELL_GAP) - 2)
		head:SetPoint("TOPLEFT", page.grid, "TOPLEFT", 40 + hour * (CELL_W + CELL_GAP), 0)
	end
	page.off = Skin.Text(page, "GameTooltipTextSmall", "warn")
	page.off:SetJustifyH("LEFT")
	page.off:SetText(L.SHARE_OFF_HINT)
	page.share = ShareButton(page)
	page.share:SetPoint("TOPLEFT", page.off, "BOTTOMLEFT", 0, -10)
	-- The raiders.
	page.listTitle = Skin.Caps(page, L.SECTION_RAIDERS, "kicker")
	page.best = Skin.Text(page, "GameTooltipTextSmall", "soft")
	page.best:SetJustifyH("LEFT")
	raidList = Skin.Table(page, {
		width = 360, rows = 10, most = 40, icon = false, nameTitle = L.COL_PLAYER, nameLeast = 100, rowHeight = Skin.ROW.normal + 4,
		columns = { { key = "roles", title = L.COL_ROLES, width = 146, justify = "LEFT", grow = 1, drop = 1 }, { key = "level", title = L.COL_ILVL, width = 50, drop = 2 } },
		-- (a click: the member's character sheet, their gear for the loot)
		onClick = function(entry) if entry.member then ns.OpenSheet(entry.member.full) end end,
		onDraw = DrawRaids,
	})
	raidList.loading = Skin.Loading(raidList)
	raidList.loading:SetPoint("TOP", raidList, "TOP", 0, -50)
	function page:Fit()
		local width, height = self:GetWidth() or 700, self:GetHeight() or 400
		local x = math.min(LEFT_W + 20, math.floor(width * 0.55))
		page.off:ClearAllPoints()
		page.off:SetPoint("TOPLEFT", page, "TOPLEFT", x, 0)
		page.off:SetWidth(width - x)
		page.listTitle:ClearAllPoints()
		page.listTitle:SetPoint("TOPLEFT", page, "TOPLEFT", x, 0)
		page.best:ClearAllPoints()
		page.best:SetPoint("TOPLEFT", page.listTitle, "BOTTOMLEFT", 0, -6)
		page.best:SetWidth(width - x)
		raidList:ClearAllPoints()
		raidList:SetPoint("TOPLEFT", page.best, "BOTTOMLEFT", 0, -10)
		raidList:Resize(width - x, height - 50)
		DrawRaids()
	end
end
ns.DrawRaids = DrawRaids

-- Bank ---------------------------------------------------------------------------------------------------------------------

local bankEntries = {}
local function DrawBank()
	if not bankPage then return end
	local items, bank, higher = ns.BankItems()
	local folded = U.Fold(bankQuery or "")
	wipe(bankEntries)
	for _, item in ipairs(items) do
		local name = ns.ItemName(item.id) or "..."
		if folded == "" or U.Fold(name):find(folded, 1, true) then
			item.name = name
			bankEntries[#bankEntries + 1] = item
		end
	end
	table.sort(bankEntries, function(a, b)
		if a.name ~= b.name then return a.name < b.name end
		return a.tab < b.tab
	end)
	local offset = bankList:Clamp(#bankEntries)
	for index, row in ipairs(bankList.rows) do
		local item = bankEntries[offset + index]
		if item then
			row:Fill({ name = item.name, icon = U.ItemIcon(item.id), quality = U.ItemQuality(item.id),
				link = "item:" .. item.id }, false,
				{ count = Skin.Colorize("×" .. item.count, "soft"), tab = Skin.Colorize(item.tabName ~= "" and item.tabName or L.TAB_NUMBER:format(item.tab), "label") })
		else
			row:Fill(nil)
		end
	end
	-- (a member asked for the bank they saw, its answer on the way: the loading screen; the search and the list only when
	-- there is something in them, or on its way)
	local sharing = ns.Sharing()
	local bankWaiting = not bank and sharing and ns.ShareWaiting("B")
	local seen = bank ~= nil and not higher
	bankSearch:SetShown(seen)
	bankList:SetShown(seen or bankWaiting)
	bankPage.share:SetShown(not bank and not sharing)
	if bankWaiting then bankList.loading:Start(L.LOADING_BANK) else bankList.loading:Stop() end
	local seenBy = bank and bank.by and U.ClassName(bank.by, ns.Member(bank.by) and ns.Member(bank.by).class)
	if higher then
		bankPage.head:SetText(Skin.Colorize(L.BANK_HIGHER, "muted"))
	elseif bank then
		bankPage.head:SetText(L.BANK_SEEN:format(seenBy or "?", U.AgoWords(math.max(60, (time and time() or 0) - (bank.t or 0)))))
	elseif bankWaiting then
		bankPage.head:SetText(" ")
	else
		bankPage.head:SetText(Skin.Colorize(sharing and L.BANK_NONE or L.BANK_OFF, "muted"))
	end
	bankList.empty:SetText(L.NOTHING_FOUND)
	bankList.empty:SetShown(bankEntries[1] == nil and seen)
end

function ns.BuildBank(page)
	bankPage = page
	page.head = Skin.Text(page, "GameTooltipText", "soft")
	page.head:SetJustifyH("LEFT")
	page.head:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.head:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	page.share = ShareButton(page)
	page.share:SetPoint("TOPLEFT", page.head, "BOTTOMLEFT", 0, -10)
	bankSearch = Skin.CreateInput(page, nil, 40, { hint = L.BANK_SEARCH_HINT, onChange = function(input)
		bankQuery = input:GetText() or ""
		bankList.offset = 0
		DrawBank()
	end })
	bankSearch:SetPoint("TOPLEFT", page.head, "BOTTOMLEFT", 0, -10)
	bankSearch:SetWidth(260)
	bankList = Skin.Table(page, {
		width = 600, rows = 10, most = 40, nameTitle = L.COL_ITEM,
		columns = { { key = "count", title = L.COL_COUNT, width = 60 }, { key = "tab", title = L.COL_TAB, width = 140, justify = "LEFT", grow = 1, drop = 1 } },
		onClick = function(entry) if entry.link then U.ItemClick(entry.link) end end,
		onDraw = DrawBank,
	})
	bankList:SetPoint("TOPLEFT", bankSearch, "BOTTOMLEFT", 0, -12)
	bankList.loading = Skin.Loading(bankList)
	bankList.loading:SetPoint("TOP", bankList, "TOP", 0, -50)
	function page:Fit()
		local width, height = self:GetWidth() or 600, self:GetHeight() or 400
		bankList:Resize(width, height - 24 - 10 - 24 - 12)
		DrawBank()
	end
end
ns.DrawBank = DrawBank
