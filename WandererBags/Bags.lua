local ADDON, ns = ...
local L = ns.L

-- Your bags in Wanderer's window, in place of the game's: its keys, its bag
-- buttons, the merchant or the mailbox open this window while it is on
-- (unless Wanderer keeps the bags closed there: the window follows).
-- Nothing of the game's is replaced: it opens and closes its own bags as
-- always, this window follows them, and the game's frames for your bags are
-- kept out of sight. Wanderer turned off, or this option: the game's bags,
-- as they were.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

-- (an older Wanderer, without the kit: this file still loads, Init says it)
local kit = W and W.ModuleKit and W.ModuleKit("bags") or {}
ns.Settings, ns.On = kit.Settings, kit.On
local function On() return ns.On() end

local function Bags() return U.BagIDs() end

-- A link's words after its sign (the banker's, the auctioneer's), drawn in the line.
local BANK_SIGN, SHOP_SIGN = "Interface\\Minimap\\Tracking\\Banker", "Interface\\Minimap\\Tracking\\Auctioneer"
ns.BANK_SIGN = BANK_SIGN
function ns.WithSign(sign, words) return ("|T%s:14:14|t %s"):format(sign, words) end

local bags = ns.NewInventory({
	name = "WandererBagsWindow",
	title = L.TITLE,
	on = On,
	containers = Bags,
	nameOf = function(bag) return Clean(Safe(C_Container and C_Container.GetBagName, bag)) or BAG_NAME_BACKPACK end,
	point = { "BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -80, 120 },
	sounds = { "IG_BACKPACK_OPEN", "IG_BACKPACK_CLOSE" },
	canSell = true,
	selectable = true,
	markHint = true,
	help = L.HELP_TIP,
	helpPad = L.HELP_TIP_PAD,
	settings = { "module:bags", "BAGS_NEWINPLACE", "TOOLTIPS_VERDICT", "TOOLTIPS_FRESH", "WORLD_BAGSFULL", "WORLD_ITEMGUARD" },
	-- The footer's Sort: the game's own sorting.
	sort = function() Safe(C_Container.SortBags) end,
	canSort = function() return C_Container ~= nil and C_Container.SortBags ~= nil end,
	-- In the heading, only what depends on where you are, each with its sign: the bank as you left it (away from
	-- the banker), the shopping list (with Wanderer Auction).
	actions = function(window, add)
		window.bank = W.Skin.SmallButton(window, ns.WithSign(BANK_SIGN, L.BANK_TITLE), function() ns.ToggleSavedBank() end, L.BANK_SEEN_DESC)
		add(window.bank)
		-- With Wanderer Auction: the shopping list, and how many items it still lacks.
		window.shop = W.Skin.SmallButton(window, ns.WithSign(SHOP_SIGN, L.SHOP_LINK), function()
			if type(WandererAuction) == "table" and WandererAuction.ToggleList then WandererAuction.ToggleList() end
		end, L.SHOP_LINK_DESC)
		add(window.shop)
	end,
	onRefresh = function(window)
		window.bank:SetShown(ns.HasSavedBank())
		ns.ShopLink(window)
	end,
	-- Opened or closed by itself (a link, its cross, Escape): the game's bags with it.
	-- (a controller: the right button is the game's own key for its bags, when they are open: this window follows them)
	padClose = function() return ns.GameBagsOpen() and "OPENALLBAGS" or nil end,
	onShow = function() ns.GameBagsFollow(true) end,
	onHide = function() ns.GameBagsFollow(false) end,
})
ns.Bags = bags

-- The shopping list's link: shown with Wanderer Auction, its count of items still missing.
local shopWindow
function ns.ShopLink(window)
	shopWindow = window or shopWindow
	local link = shopWindow and shopWindow.shop
	if not link then return end
	-- (Auction switched off: no link, as no list to open)
	local api = ns.Auction()
	if api and not api.ToggleList then api = nil end
	link:SetShown(api ~= nil)
	if not api then return end
	local lack = api.ShoppingLack and api.ShoppingLack() or 0
	link:SetLabel(ns.WithSign(SHOP_SIGN, lack > 0 and L.SHOP_LINK_COUNT:format(lack) or L.SHOP_LINK))
end

-- The list changed (Wanderer Auction says it): the link alone, the heading's links placed again.
function ns.ShopRefresh()
	if not (shopWindow and shopWindow:IsShown()) then return end
	ns.ShopLink()
	bags.ChainLinks()
end

-- Where an item may be sold (a merchant, the auction house): kept items are guarded there.
function ns.Guarding()
	return ns.auctionOpen or W.IsMerchantOpen() or false
end

-- The game's bags: Wanderer's window in their place --------------------------------------------

local function IsBag(id)
	id = tonumber(id)
	if not id then return false end
	for _, bag in ipairs(Bags()) do if bag == id then return true end end
	return false
end

-- The game's frames for your bags (all of them together, or one by one): kept under a hidden frame while the
-- window is on, back under their own parent when it is off (U.GameWindowAway, tucked). Another container stays the
-- game's.
local function Tuck(frame, unused)
	if type(frame) ~= "table" or not frame.SetParent then return end
	-- (never moved in a fight, the game's bags hold protected buttons: done as it ends, as last asked)
	if InCombatLockdown() then return U.AfterFight(frame, function() Tuck(frame, unused) end) end
	local object = U.GameWindowAway(frame, { method = "tuck", plain = true })
	if not object then return end
	-- (a numbered frame has no id before the game uses it, GetID() = 0 reads as the backpack: only one in use, or
	-- already kept, says which bag it holds; the game sets the id in ContainerFrame_GenerateFrame, hooked below)
	local combined = frame == _G.ContainerFrameCombinedBags
	local known = combined or object.Away() or (frame.IsShown and frame:IsShown())
	-- (unused: a numbered frame nobody uses yet is kept from the start, none stays on screen in a fight; the hook below
	-- gives it back if the game opens it for a bag that is not ours)
	local mine = On() and (unused and not known or known and (combined or IsBag(frame.GetID and frame:GetID())))
	if mine then
		object.Set(true)
	elseif object.Away() then
		object.Set(false)
	end
end

local function GameFrames()
	local frames = { _G.ContainerFrameCombinedBags }
	for index = 1, NUM_CONTAINER_FRAMES or 13 do frames[#frames + 1] = _G["ContainerFrame" .. index] end
	return frames
end

local GameOpen = U and U.GameBagsOpen

-- The game's bags closed with the window. Never by CloseAllBags nor OpenAllBags: called by an addon, the game writes
-- under its name what it reads again as the banker opens (FRAME_THAT_OPENED_BAGS), and the kind of bank it notes then
-- blocks every item used afterwards. A frame kept under the shelf is hidden alone: none of the game's code runs.
local function CloseGame()
	for _, frame in pairs(GameFrames()) do
		if U.IsOffScreen(frame) and frame:IsShown() then
			if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
				return U.AfterFight("bags closed", function() if not bags.IsShown() then CloseGame() end end)
			end
			pcall(frame.Hide, frame)
		end
	end
end

-- The window follows the game's bags; the game's close with the window (while one moves the other, nothing
-- answers back).
local following = false
-- The window opened by itself (a command, a link) with the game's bags closed: a merchant who opens then closes the
-- game's bags leaves it open.
local alone = false
local function FollowGame()
	if following or not On() then return end
	following = true
	if not GameOpen() then
		if not alone then bags.Close() end
	elseif not bags.IsShown() then
		bags.Open()
	else
		bags.Soon()
	end
	following = false
end

ns.GameBagsOpen = GameOpen

function ns.GameBagsFollow(shown)
	alone = shown and not GameOpen()
	-- (never with a controller: its own key closes the game's bags, padClose)
	if shown or following or U.UsingPad() or not On() then return end
	following = true
	CloseGame()
	following = false
end

-- What the window was when the game's bags began to move (the first call of a key press or a click): the game
-- opens and closes several bags in one call and the window follows each, so only this tells whether the key
-- was meant to close it. Forgotten at the next frame.
local before
local function Before()
	if before == nil then
		before = bags.IsShown()
		if C_Timer and C_Timer.After then C_Timer.After(0, function() before = nil end) else before = nil end
	end
	return before
end

-- The key of the bags (B), the backpack's, or a click on a bag's button: the game toggles by what is open of its
-- bags (one bag left open, as the components' bag, and it closes it then opens them all again), but the window is
-- all your bags: it was shown, they close; it was not, they open. (id: the bag toggled; one that is not yours, a
-- bank's, moves nothing here; the components' bag goes with yours)
local function Toggled(id)
	local reagents = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
	if type(id) == "number" and id ~= reagents and not IsBag(id) then return end
	local was = Before()
	if following or not On() then return end
	if was then
		-- (the game's first: it may have opened them all again with the window already closed. Never with a controller:
		-- its own key closes them)
		if not U.UsingPad() then CloseGame() end
		bags.Close()
	elseif not bags.IsShown() and not (ContainerFrame_AllowedToOpenBags and not ContainerFrame_AllowedToOpenBags()) then
		bags.Open()
	end
end

local function Moved()
	Before()
	FollowGame()
end

local function FollowBags()
	for _, name in ipairs({ "ToggleAllBags", "ToggleBackpack", "ToggleBag" }) do
		if type(_G[name]) == "function" then hooksecurefunc(name, Toggled) end
	end
	-- (closed for no window in particular: the one opened by itself closes too)
	if type(_G.CloseAllBags) == "function" then
		hooksecurefunc("CloseAllBags", function(owner)
			if not owner then alone = false end
			Moved()
		end)
	end
	for _, name in ipairs({ "OpenAllBags", "OpenBackpack", "CloseBackpack", "OpenBag", "CloseBag" }) do
		if type(_G[name]) == "function" then hooksecurefunc(name, Moved) end
	end
	for _, frame in pairs(GameFrames()) do
		Tuck(frame, true)
		frame:HookScript("OnShow", Tuck)
	end
	-- (the game reuses a frame for any bag: judged again once it has its id, a bag that is not ours is given back)
	if type(_G.ContainerFrame_GenerateFrame) == "function" then
		hooksecurefunc("ContainerFrame_GenerateFrame", function(frame) Tuck(frame) end)
	end
end

-- The option turned on or off: the game's frames tucked away or given back.
function ns.TuckGameBags()
	for _, frame in pairs(GameFrames()) do Tuck(frame, true) end
end

-- Init ---------------------------------------------------------------------------------------

function ns.Init()
	if not (W and W.RegisterModule) then return end
	-- An older Wanderer: said once, nothing taken.
	-- (a weight, what you play, your talents changed: the green arrows judged again at once)
	W.OnComparisonChanged(function() ns.RefreshAll() end)
	W.RegisterModule({
		key = "bags",
		addon = ADDON,
		slash = "/wbags",
		title = W.ModuleName("bags"),
		news = L.NEWS_LINES,
		defaults = { enabled = true, bank = true, guildBank = true, toBank = true, layout = "categories", byProfession = true, columns = 10, iconSize = 36, itemLevel = true,
			upgrade = true, junk = true, others = true, outfitSection = true, boe = true, newInPlace = false, questUse = true },
		ranges = { ["bags.columns"] = { 6, 16, 1 }, ["bags.iconSize"] = { 28, 44, 2 } },
		refresh = function()
			ns.TuckGameBags()
			ns.CoverJunk()
			ns.RefreshAll()
			-- (what your other characters will read of this one: counted again once it is wanted)
			ns.NoteCarriedSoon()
		end,
		-- (as every page: the switch, the essentials (the bank's window weighs as much as the bags'), the sorting, the
		-- look, what is done for you)
		options = function(o)
			local enabled = o.Checkbox("bags", "enabled", L.MODULE_SWITCH:format(W.ModuleName("bags")), L.ENABLE_DESC, ns.RefreshAll)
			-- (with a controller: the bottom button uses, the top one takes in hand)
			if type(enabled) == "table" then enabled.descPad = L.ENABLE_DESC_PAD end
			local on = o.IsOn("bags", "enabled")
			local function Sub(widget) o.Under(widget, enabled, on) end
			local function Check(key, label, desc)
				local row = o.Checkbox("bags", key, label, desc, ns.RefreshAll)
				Sub(row)
				return row
			end
			Sub(o.Button(L.OPEN_LABEL, L.OPEN, nil, function()
				o.CloseSettings()
				bags.Open()
			end))
			local bank = Check("bank", L.BANK, L.BANK_DESC)
			if type(bank) == "table" then bank.descPad = L.BANK_DESC_PAD end
			-- (a client with a guild bank only)
			if ns.HasGuildBank() then Check("guildBank", L.GUILD_OPTION, L.GUILD_OPTION_DESC) end

			o.Header(L.SECTION_SORTING)
			Sub(o.Dropdown("BAGS_LAYOUT", L.LAYOUT, L.LAYOUT_DESC, "categories",
				{ { "categories", L.MODE_CATEGORIES }, { "bags", L.MODE_BAGS } },
				function() return ns.Settings() and ns.Settings().layout or "categories" end,
				function(value) if ns.Settings() then ns.Settings().layout = value; ns.RefreshAll() end end))
			Check("byProfession", L.BY_PROFESSION, L.BY_PROFESSION_DESC)
			Check("outfitSection", L.OUTFIT_SECTION, L.OUTFIT_SECTION_DESC)
			Check("newInPlace", L.NEW_IN_PLACE, L.NEW_IN_PLACE_DESC)

			o.Header(L.SECTION_LOOK)
			Sub(o.Slider("BAGS_COLUMNS", L.COLUMNS, "bags.columns", "%d", ns.RefreshAll))
			Sub(o.Slider("BAGS_ICON_SIZE", L.ICON_SIZE, "bags.iconSize", "%d", ns.RefreshAll))
			Check("itemLevel", L.ITEM_LEVEL, L.ITEM_LEVEL_DESC)
			Check("boe", L.BOE_OPTION, L.BOE_OPTION_DESC)
			Check("questUse", L.QUEST_USE, L.QUEST_USE_DESC)
			-- (the green arrow is Wanderer's comparison: greyed while it is off, saying so)
			local upgrade = Check("upgrade", L.UPGRADE, L.UPGRADE_DESC)
			o.Needs(upgrade, function() return W.ComparisonOn() and true or false end, L.TOOLTIPS_UPGRADE)
			Check("junk", L.JUNK, L.JUNK_DESC)

			-- Over an item: your other characters.
			o.Header(L.SECTION_OVER_ITEMS)
			Check("others", L.OTHERS, L.OTHERS_DESC)

			-- (on: the mark itself is your choice; Shift held at the banker skips it once)
			o.Header(L.SECTION_AUTOMATIONS)
			local toBank = Check("toBank", L.TO_BANK, L.TO_BANK_DESC)
			-- (with a controller: the left button marks, its own Shift skips)
			if type(toBank) == "table" then toBank.descPad = L.TO_BANK_DESC_PAD end
		end,
	})
	-- (Wanderer's verdict on items: what Bags knows of their use)
	W.ItemVerdict(function(item) return On() and ns.Verdict(item) or nil end, "bags")
	SLASH_WANDERERBAGS1 = "/wbags"
	SlashCmdList.WANDERERBAGS = function()
		if bags.IsShown() then return bags.Close() end
		if On() then return bags.Open() end
		-- (never a silent key: the window is off)
		kit.SayOff()
	end
	FollowBags()
	ns.InitWords()
	ns.InitMarks()
	ns.InitBank()
	ns.InitGuildBank()
	ns.InitOthers()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "PLAYER_MONEY",
		"QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "MERCHANT_SHOW", "MERCHANT_CLOSED", "PLAYER_EQUIPMENT_CHANGED",
		"BAG_NEW_ITEMS_UPDATED", "BANK_TABS_CHANGED", "CURRENT_SPELL_CAST_CHANGED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "EQUIPMENT_SETS_CHANGED" }) do
		pcall(events.RegisterEvent, events, event)
	end
	-- (your quest log only, not every unit's)
	if events.RegisterUnitEvent then pcall(events.RegisterUnitEvent, events, "UNIT_QUEST_LOG_CHANGED", "player") end
	-- An item the game has not told about yet: asked once; the windows drawn again when its data comes.
	-- (the kit's U.ItemLabel asks the game once and calls back when the data comes)
	local function DrawSoon() for _, inventory in ipairs(ns.INVENTORIES) do inventory.Soon() end end
	function ns.AskItem(id) U.ItemLabel(id, DrawSoon) end
	-- The small events touch only what they change; the others draw the windows again.
	local LIGHT = {
		BAG_UPDATE_COOLDOWN = function(inventory) inventory.Cooldowns() end,
		ITEM_LOCK_CHANGED = function(inventory, bag, slot) inventory.Lock(bag, slot) end,
		PLAYER_MONEY = function(inventory) inventory.Money() end,
		-- (an item aimed at some pieces only, or no more: what does not take it steps back, or comes back)
		-- (the game counts the aiming a moment after saying it: looked at again just after, as the sheet does)
		CURRENT_SPELL_CAST_CHANGED = function(inventory)
			-- (every spell cast says it: nothing to do for a window closed)
			if not inventory.IsShown() then return end
			inventory.Search()
			C_Timer.After(0.05, inventory.Search)
		end,
	}
	events:SetScript("OnEvent", function(_, event, ...)
		if event == "AUCTION_HOUSE_SHOW" then
			ns.auctionOpen = true
			ns.SyncAuctionator()
		elseif event == "AUCTION_HOUSE_CLOSED" then ns.auctionOpen = false end
		if event == "BAG_UPDATE_DELAYED" then ns.NoteCarriedSoon() end
		-- (the game counts a quest as done a moment after saying it: looked at again then)
		if event == "QUEST_TURNED_IN" then C_Timer.After(1.5, ns.RefreshAll) end
		-- (the game's outfits changed: their pieces read again)
		if event == "EQUIPMENT_SETS_CHANGED" then return ns.OutfitsChanged() end
		local light = LIGHT[event]
		for _, inventory in ipairs(ns.INVENTORIES) do
			if light then light(inventory, ...) else inventory.Soon() end
		end
	end)
end

-- (an older Wanderer, without it: said once)
if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
